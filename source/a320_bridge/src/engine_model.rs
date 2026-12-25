//! The two LEAP-1A engines and their FADEC: physical state, starting, running, shutting down.
//!
//! Layers follow the LEAP-1A engineering reference (Section V): the physical engine (what the rotors, the gas
//! and the oil are really doing), the controller (what the FADEC commands and what it believes), and the
//! indication (what the cockpit is shown). Physical values go to `ENGINE_*`, `TURB ENG *` and the other names
//! FlyByWire's systems and screens read; the same values are kept apart as `TRAINER_PHYS_ENG{n}_*` so a later
//! indication layer can add sensor behaviour without touching the physics (R02, R06). A computer without
//! power does not change the physics: the screens show amber crosses through `FADEC_POWERED_ENG{n}` (R03).
//!
//! Sources, by tag (R08, R10), listed in `REGISTER` and printed with `a320_bridge --engine-register`:
//! * `Leap`        the LEAP-1A training manual (AEROK, ATA 71 and 72, 17 May 2017)
//! * `Fcom`        the A320 family FCOM (DSC-70-80-40 starting, PRO-ABN-ELEC, PRO-ABN-ENG)
//! * `Fbw`         FlyByWire's open-source A32NX FADEC and engine files (GPLv3): LEAP-1A26 idle tables, start and
//!                 shutdown curves, fuel flow, EGT and oil formulas
//! * `Provisional` the trainer's own estimate: not from a controlled document, to be replaced when one is supplied
//!
//! The reference itself supplies no numbers, laws or sequences (gaps G02, G04, G06, G07): where neither the
//! FCOM nor FlyByWire gives a value, it is `Provisional` and says so.

use crate::thrust;
use crate::Store;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Source {
    Leap,
    Fcom,
    Fbw,
    Provisional,
}

pub struct Param {
    pub id: &'static str,
    pub unit: &'static str,
    pub value: f64,
    pub source: Source,
    pub reference: &'static str,
}

// ---- parameters -------------------------------------------------------------------------------------------

/// Ignition starts on the ground when N2 is above this (FCOM DSC-70-80-40, second step).
const IGNITION_N2: f64 = 16.0;
/// The start valve closes and the ignition stops at this N2 (FCOM DSC-70-80-40, manual starting; the automatic
/// sequence is taken to cut out at the same speed).
const STARTER_CUTOUT_N2: f64 = 50.0;
/// During motoring and dry cranking the FADEC holds N2 about here (FCOM DSC-70-80-40, dry cranking).
const MOTORING_N2_LIMIT: f64 = 30.0;
/// Longest pre-start motoring (FCOM DSC-70-80-40, dry cranking).
const MOTORING_MAX_S: f64 = 60.0;
/// Both FADEC channels are self-powered above this N2 (FCOM PRO-ABN-ELEC, note h).
pub const FADEC_SELF_POWER_N2: f64 = 8.0;
/// Fuel is admitted at this fraction of idle N2 (FlyByWire `startFF`: no flow below 0.37).
const FUEL_ON_FRACTION: f64 = 0.37;
/// N2 for 100 per cent and the highest N2 (FlyByWire `leap_engine.rs`, type certificate data sheet, LEAP-1A26).
const N2_100_RPM: f64 = 16645.0;
const N2_MAX: f64 = 116.5;
/// Corrected N2 at idle (FlyByWire `Tables1502_A32NX::iCN2`).
const IDLE_CN2: f64 = 68.2;
/// The oil pressure below which ENG 1(2) OIL LO PR triggers (FCOM PRO-ABN-ENG, ENG 1(2) OIL LO PR).
const OIL_LOW_PSI: f64 = 13.0;
/// EGT amber and red marks on the engine and warning display (FlyByWire `EGT.tsx`, take-off and go-around).
const EGT_AMBER: f64 = 1025.0;
const EGT_RED: f64 = 1060.0;
/// Highest EGT in a ground start (LEAP-1A training manual, ATA 72 main characteristics; FlyByWire `EGT.tsx` agrees).
/// The FCOM's 725 degC belongs to its older-engine limits.
const START_EGT_LIMIT: f64 = 750.0;
/// N1 redline (LEAP-1A training manual: 3894 rpm, 101 per cent).
const N1_MAX: f64 = 101.0;
/// Seconds from fuel and ignition to a stable flame (a trainer estimate).
const LIGHT_UP_DELAY_S: f64 = 5.0;
/// The engine must start within this time of ignition, or it is an ignition fault (FCOM PRO-ABN-ENG, ENG 1(2) START FAULT).
const LIGHT_UP_TIMEOUT_S: f64 = 18.0;
/// Automatic restarts the FADEC attempts on the ground after a failed start. The FCOM says the FADEC can attempt
/// an additional start; it gives no count, so one is assumed.
const AUTO_RESTARTS: f64 = 1.0;
/// Starter-only drive: N2 is pulled toward `STARTER_ASYMPTOTE` with this time constant.
const STARTER_ASYMPTOTE: f64 = 70.0;
const STARTER_TAU_S: f64 = 22.0;
/// A start that has not gained 1 per cent N2 in this time is hung.
const HUNG_START_S: f64 = 20.0;
/// The FADEC flags low start air when the start valve is open but the duct is not pressurised for this long.
const LO_START_AIR_S: f64 = 3.0;
/// Below this N2 a lit engine cannot keep accelerating without the starter.
const SELF_SUSTAIN_N2: f64 = 40.0;
/// How long the starter keeps turning the engine after an aborted automatic start (vapour clearing).
const ABORT_CRANK_S: f64 = 30.0;
/// How long an engine runs on after only its LP fuel valve has closed. The FCOM gives the limit, 2 min 30 s, and says
/// it varies with airport altitude and fuel recirculation (PRO-ABN-ENG, engine not shutting down as expected).
const LP_STARVATION_S: f64 = 120.0;
/// Seconds after ENG MASTER OFF before the rotors begin to slow (FlyByWire `engineShutdownProcedure`).
const SHUTDOWN_DELAY_S: f64 = 1.8;
/// Slowest and fastest accelerations of N2 once lit, per cent per second, and the approach time constant.
const RUN_RATE_UP: f64 = 6.0;
const RUN_RATE_DOWN: f64 = 9.0;
const RUN_TAU_S: f64 = 2.5;
/// Oil quantity at the gate, per cent of the 24.25 quart gauge.
const OIL_QTY_GATE: f64 = 78.0;
/// Full scale of the oil quantity gauge, quarts (FlyByWire's ENG page for the LEAP-1A).
const OIL_GAUGE_QT: f64 = 24.25;
/// Oil used by a running engine, quarts per hour (FCOM PRO-NOR-SOP-04: about 0.5 qt/h).
const OIL_USE_QT_H: f64 = 0.5;
/// How fast the tank level follows the oil held in the running engine (gulping), and how slowly the oil drains back
/// after shutdown, seconds.
const OIL_GULP_TAU_S: f64 = 60.0;
const OIL_DRAIN_TAU_S: f64 = 600.0;
/// Vibration: slow natural variation around the level set by the rotor speeds (units), and its time constant.
const VIB_SPREAD: f64 = 0.04;
const VIB_TAU_S: f64 = 6.0;
/// Oil warms toward ambient plus this at idle speed, with this time constant.
const OIL_RISE_C: f64 = 55.0;
const OIL_TAU_S: f64 = 300.0;
/// N2 a windmilling engine reaches per unit of Mach number.
const WINDMILL_N2_PER_MACH: f64 = 28.0;

/// Where N1 and EGT start on a fresh start, and how the acceleration table runs: N2 per cent, rise in N2 per cent
/// per second once lit (Provisional: tuned so that the start takes about a minute).
const ACCEL_TABLE: [(f64, f64); 6] = [(0.0, 0.6), (20.0, 0.9), (30.0, 1.2), (40.0, 1.35), (50.0, 1.4), (62.0, 1.0)];

pub const REGISTER: &[Param] = &[
    Param { id: "IGNITION_N2", unit: "% N2", value: IGNITION_N2, source: Source::Fcom, reference: "DSC-70-80-40 second step (ground)" },
    Param { id: "STARTER_CUTOUT_N2", unit: "% N2", value: STARTER_CUTOUT_N2, source: Source::Fcom, reference: "DSC-70-80-40 manual starting; automatic start assumed equal" },
    Param { id: "MOTORING_N2_LIMIT", unit: "% N2", value: MOTORING_N2_LIMIT, source: Source::Fcom, reference: "DSC-70-80-40 dry cranking" },
    Param { id: "MOTORING_MAX_S", unit: "s", value: MOTORING_MAX_S, source: Source::Fcom, reference: "DSC-70-80-40 dry cranking" },
    Param { id: "FADEC_SELF_POWER_N2", unit: "% N2", value: FADEC_SELF_POWER_N2, source: Source::Fcom, reference: "PRO-ABN-ELEC note h (LEAP-1A)" },
    Param { id: "FUEL_ON_FRACTION", unit: "of idle N2", value: FUEL_ON_FRACTION, source: Source::Fbw, reference: "Polynomials_A32NX::startFF" },
    Param { id: "N2_100_RPM", unit: "rpm", value: N2_100_RPM, source: Source::Fbw, reference: "leap_engine.rs (TCDS LEAP-1A26)" },
    Param { id: "N2_MAX", unit: "% N2", value: N2_MAX, source: Source::Fbw, reference: "leap_engine.rs (TCDS LEAP-1A26)" },
    Param { id: "IDLE_CN2", unit: "% CN2", value: IDLE_CN2, source: Source::Fbw, reference: "Tables1502_A32NX::iCN2" },
    Param { id: "OIL_LOW_PSI", unit: "psi", value: OIL_LOW_PSI, source: Source::Fcom, reference: "PRO-ABN-ENG ENG 1(2) OIL LO PR" },
    Param { id: "EGT_AMBER", unit: "degC", value: EGT_AMBER, source: Source::Fbw, reference: "EWD EGT.tsx" },
    Param { id: "EGT_RED", unit: "degC", value: EGT_RED, source: Source::Fbw, reference: "EWD EGT.tsx" },
    Param { id: "START_EGT_LIMIT", unit: "degC", value: START_EGT_LIMIT, source: Source::Leap, reference: "ATA 72 p.4 ground start (read from a low resolution scan); FlyByWire EGT.tsx agrees" },
    Param { id: "N1_MAX", unit: "% N1", value: N1_MAX, source: Source::Leap, reference: "ATA 72 p.4 N1 redline (read from a low resolution scan)" },
    Param { id: "LIGHT_UP_DELAY_S", unit: "s", value: LIGHT_UP_DELAY_S, source: Source::Provisional, reference: "trainer estimate" },
    Param { id: "LIGHT_UP_TIMEOUT_S", unit: "s", value: LIGHT_UP_TIMEOUT_S, source: Source::Fcom, reference: "PRO-ABN-ENG ENG 1(2) START FAULT (no start within 18 s of ignition)" },
    Param { id: "AUTO_RESTARTS", unit: "starts", value: AUTO_RESTARTS, source: Source::Provisional, reference: "FCOM: the FADEC can attempt an additional start; count not given" },
    Param { id: "STARTER_ASYMPTOTE", unit: "% N2", value: STARTER_ASYMPTOTE, source: Source::Provisional, reference: "trainer estimate of starter drive" },
    Param { id: "STARTER_TAU_S", unit: "s", value: STARTER_TAU_S, source: Source::Provisional, reference: "trainer estimate of starter drive" },
    Param { id: "HUNG_START_S", unit: "s", value: HUNG_START_S, source: Source::Provisional, reference: "trainer estimate" },
    Param { id: "LO_START_AIR_S", unit: "s", value: LO_START_AIR_S, source: Source::Provisional, reference: "trainer estimate; alert from FCOM PRO-ABN-ENG START FAULT (LO START AIR PRESS)" },
    Param { id: "SELF_SUSTAIN_N2", unit: "% N2", value: SELF_SUSTAIN_N2, source: Source::Provisional, reference: "trainer estimate; starter assists to cut-out at 50 % (FCOM DSC-70-80-40)" },
    Param { id: "ABORT_CRANK_S", unit: "s", value: ABORT_CRANK_S, source: Source::Provisional, reference: "FCOM says the FADEC cranks after an abort; duration is an estimate" },
    Param { id: "LP_STARVATION_S", unit: "s", value: LP_STARVATION_S, source: Source::Provisional, reference: "FCOM PRO-ABN-ENG gives only the limit, 150 s; the value is a trainer estimate" },
    Param { id: "SHUTDOWN_DELAY_S", unit: "s", value: SHUTDOWN_DELAY_S, source: Source::Fbw, reference: "EngineControlA32NX::engineShutdownProcedure" },
    Param { id: "RUN_RATE_UP", unit: "% N2/s", value: RUN_RATE_UP, source: Source::Provisional, reference: "trainer estimate of spool-up" },
    Param { id: "RUN_RATE_DOWN", unit: "% N2/s", value: RUN_RATE_DOWN, source: Source::Provisional, reference: "trainer estimate of spool-down" },
    Param { id: "RUN_TAU_S", unit: "s", value: RUN_TAU_S, source: Source::Provisional, reference: "trainer estimate" },
    Param { id: "OIL_QTY_GATE", unit: "% gauge", value: OIL_QTY_GATE, source: Source::Provisional, reference: "trainer estimate" },
    Param { id: "OIL_GAUGE_QT", unit: "qt", value: OIL_GAUGE_QT, source: Source::Fbw, reference: "SD Eng.tsx OIL_QTY_MAX" },
    Param { id: "OIL_GULP_CURVE", unit: "polynomial", value: 0.0, source: Source::Fbw, reference: "Polynomials_A32NX::oilGulpPct (share of the oil held in a running engine, by thrust)" },
    Param { id: "OIL_USE_QT_H", unit: "qt/h", value: OIL_USE_QT_H, source: Source::Fcom, reference: "PRO-NOR-SOP-04 ECAM: average consumption about 0.5 qt/h" },
    Param { id: "OIL_GULP_TAU_S", unit: "s", value: OIL_GULP_TAU_S, source: Source::Provisional, reference: "trainer estimate" },
    Param { id: "OIL_DRAIN_TAU_S", unit: "s", value: OIL_DRAIN_TAU_S, source: Source::Provisional, reference: "trainer estimate; LEAP-1A drain-back time not in the sources" },
    Param { id: "VIB_SPREAD", unit: "units", value: VIB_SPREAD, source: Source::Provisional, reference: "trainer estimate; LEAP-1A vibration levels not in the sources" },
    Param { id: "VIB_TAU_S", unit: "s", value: VIB_TAU_S, source: Source::Provisional, reference: "trainer estimate" },
    Param { id: "OIL_RISE_C", unit: "degC", value: OIL_RISE_C, source: Source::Provisional, reference: "trainer estimate" },
    Param { id: "OIL_TAU_S", unit: "s", value: OIL_TAU_S, source: Source::Provisional, reference: "trainer estimate" },
    Param { id: "WINDMILL_N2_PER_MACH", unit: "% N2", value: WINDMILL_N2_PER_MACH, source: Source::Provisional, reference: "trainer estimate; in-flight start not yet checked against a source" },
    Param { id: "START_N2_CURVE", unit: "table", value: 0.0, source: Source::Provisional, reference: "ACCEL_TABLE: spool acceleration once lit" },
    Param { id: "START_N1_EGT_FF_CURVES", unit: "polynomials", value: 0.0, source: Source::Fbw, reference: "Polynomials_A32NX::startN1/startEGT/startFF" },
    Param { id: "SHUTDOWN_CURVES", unit: "exponentials", value: 0.0, source: Source::Fbw, reference: "Polynomials_A32NX::shutdownN1/N2/EGT" },
    Param { id: "RUN_FF_EGT", unit: "polynomials", value: 0.0, source: Source::Fbw, reference: "Polynomials_A32NX::correctedFuelFlow/correctedEGT" },
    Param { id: "OIL_PRESSURE_CURVE", unit: "polynomial", value: 0.0, source: Source::Fbw, reference: "Polynomials_A32NX::oilPressure" },
];

/// The register as markdown: one line per parameter with its source (R08, R10).
pub fn register_report() -> String {
    let mut out = String::from("| parameter | value | unit | source | reference |\n|---|---|---|---|---|\n");
    for p in REGISTER.iter().chain(thrust::REGISTER) {
        let source = match p.source {
            Source::Leap => "LEAP-1A manual",
            Source::Fcom => "FCOM",
            Source::Fbw => "FlyByWire",
            Source::Provisional => "PROVISIONAL",
        };
        let value = if p.unit == "table" || p.unit == "polynomials" || p.unit == "polynomial" || p.unit == "exponentials" {
            "-".to_string()
        } else {
            format!("{}", p.value)
        };
        out.push_str(&format!("| {} | {} | {} | {} | {} |\n", p.id, value, p.unit, source, p.reference));
    }
    out
}

// ---- engine-ratio and idle-schedule helpers (FlyByWire EngineRatios.hpp, Tables1502_A32NX.hpp) ------------------

fn theta(temp_c: f64) -> f64 {
    (273.15 + temp_c) / 288.15
}
fn delta(hpa: f64) -> f64 {
    hpa / 1013.0
}
fn theta2(mach: f64, temp_c: f64) -> f64 {
    theta(temp_c) * (1.0 + 0.2 * mach * mach)
}
fn delta2(mach: f64, hpa: f64) -> f64 {
    delta(hpa) * (1.0 + 0.2 * mach * mach).powf(3.5)
}
fn interpolate(x: f64, x0: f64, x1: f64, y0: f64, y1: f64) -> f64 {
    if (x1 - x0).abs() < 1e-12 {
        return y0;
    }
    y0 + (x - x0) * (y1 - y0) / (x1 - x0)
}

/// CN2 against CN1: N2 per cent, CN1 at Mach 0.2, CN1 at Mach 0.9 (FlyByWire table 1502).
const TABLE_1502: [(f64, f64, f64); 13] = [
    (18.20, 0.00, 17.00),
    (22.00, 1.90, 17.40),
    (26.00, 2.50, 18.20),
    (57.00, 12.80, 27.00),
    (68.20, 19.60, 34.83),
    (77.00, 26.00, 40.84),
    (83.00, 31.42, 44.77),
    (89.00, 40.97, 50.09),
    (92.80, 51.00, 55.04),
    (97.00, 65.00, 65.00),
    (100.00, 77.00, 77.00),
    (104.00, 85.00, 85.50),
    (116.50, 101.00, 101.00),
];

fn idle_cn2(alt_ft: f64, mach: f64) -> f64 {
    IDLE_CN2 / (((288.15 - 1.98 * alt_ft / 1000.0) / 288.15).sqrt() * (1.0 + 0.2 * mach * mach).sqrt())
}

/// Corrected N1 for a corrected N2 (the Mach-0.2 column, blended to Mach 0.9 as FlyByWire does).
fn cn1_of_cn2(cn2: f64, mach: f64) -> f64 {
    let cn2 = cn2.clamp(TABLE_1502[0].0, TABLE_1502[12].0);
    let mut i = 1;
    while i < 12 && TABLE_1502[i].0 <= cn2 {
        i += 1;
    }
    let (lo, hi) = (TABLE_1502[i - 1], TABLE_1502[i]);
    let a = interpolate(cn2, lo.0, hi.0, lo.1, hi.1);
    let b = interpolate(cn2, lo.0, hi.0, lo.2, hi.2);
    // FlyByWire extrapolates below Mach 0.2, which lowers idle N1 on the ground to about 15 per cent; the table's own
    // Mach 0.2 column puts idle N1 near 19.6, so the trainer holds the blend inside the table's range (Provisional).
    interpolate(mach.clamp(0.2, 0.9), 0.2, 0.9, a, b)
}

fn cn2_of_cn1(cn1: f64, mach: f64) -> f64 {
    let mut lo = TABLE_1502[0].0;
    let mut hi = TABLE_1502[12].0;
    for _ in 0..40 {
        let mid = 0.5 * (lo + hi);
        if cn1_of_cn2(mid, mach) < cn1 {
            lo = mid;
        } else {
            hi = mid;
        }
    }
    0.5 * (lo + hi)
}

// ---- FlyByWire's engine curves (Polynomials_A32NX.hpp) ---------------------------------------------------------

fn poly(c: &[f64], x: f64) -> f64 {
    c.iter().rev().fold(0.0, |acc, k| acc * x + k)
}

fn start_n1(n2: f64, idle_n2: f64, idle_n1: f64) -> f64 {
    const C: [f64; 9] = [
        -2.2812156e-12,
        -5.9830374e+01,
        7.0629094e+02,
        -3.4580361e+03,
        9.1428923e+03,
        -1.4097740e+04,
        1.2704110e+04,
        -6.2099935e+03,
        1.2733071e+03,
    ];
    let x = n2 / idle_n2;
    let pre = -2.4698087 * x.powi(3) + 0.9662026 * x.powi(2) + 0.0701367 * x;
    let post = poly(&C, x);
    post.max(pre) * idle_n1
}

fn start_ff(n2: f64, idle_n2: f64, idle_ff: f64) -> f64 {
    const C: [f64; 9] = [
        3.1110282e-12,
        1.0804331e+02,
        -1.3972629e+03,
        7.4874131e+03,
        -2.1511983e+04,
        3.5957757e+04,
        -3.5093994e+04,
        1.8573033e+04,
        -4.1220062e+03,
    ];
    let x = n2 / idle_n2;
    if x <= FUEL_ON_FRACTION {
        return 0.0;
    }
    poly(&C, x).max(0.0) * idle_ff
}

fn start_egt(n2: f64, idle_n2: f64, ambient: f64, idle_egt: f64) -> f64 {
    const C: [f64; 9] = [
        -6.8725167e+02,
        7.7548864e+03,
        -3.7507098e+04,
        1.0147016e+05,
        -1.6779273e+05,
        1.7357157e+05,
        -1.0960924e+05,
        3.8591956e+04,
        -5.7912600e+03,
    ];
    let x = n2 / idle_n2;
    let normal = if x < 0.17 {
        0.0
    } else if x <= 0.4 {
        0.04783 * x - 0.00813
    } else {
        poly(&C, x)
    };
    normal * (idle_egt - ambient) + ambient
}

fn corrected_egt(cn1: f64, cff_lbs_h: f64, mach: f64, alt: f64) -> f64 {
    const C: [f64; 16] = [
        3.2636e+02, 0.0, 9.2893e-01, 3.9505e-02, 3.9070e+02, -4.7911e-04, 7.7679e-03, 5.8361e-05, -2.5566e+00,
        5.1227e-06, 1.0178e-07, -7.4602e-03, 1.2106e-07, -5.1639e+01, -2.7356e-03, 1.9312e-08,
    ];
    C[0] + C[1]
        + C[2] * cn1
        + C[3] * cff_lbs_h
        + C[4] * mach
        + C[5] * alt
        + C[6] * cn1.powi(2)
        + C[7] * cn1 * cff_lbs_h
        + C[8] * cn1 * mach
        + C[9] * cn1 * alt
        + C[10] * cff_lbs_h.powi(2)
        + C[11] * mach * cff_lbs_h
        + C[12] * cff_lbs_h * alt
        + C[13] * mach.powi(2)
        + C[14] * mach * alt
        + C[15] * alt.powi(2)
}

fn corrected_ff_lbs_h(cn1: f64, mach: f64, alt: f64) -> f64 {
    const C: [f64; 21] = [
        -1.7630e+02, -2.1542e-01, 4.7119e+01, 6.1519e+02, 1.8047e-03, -4.4554e-01, -4.3940e+01, 4.0459e-05,
        -3.2912e+01, -6.2894e-03, -1.2544e-07, 1.0938e-02, 4.0936e-01, -5.5841e-06, -2.3829e+01, 9.3269e-04,
        2.0273e-11, -2.4100e+02, 1.4171e-02, -9.5581e-07, 1.2728e-11,
    ];
    C[0] + C[1]
        + C[2] * cn1
        + C[3] * mach
        + C[4] * alt
        + C[5] * cn1.powi(2)
        + C[6] * cn1 * mach
        + C[7] * cn1 * alt
        + C[8] * mach.powi(2)
        + C[9] * mach * alt
        + C[10] * alt.powi(2)
        + C[11] * cn1.powi(3)
        + C[12] * cn1.powi(2) * mach
        + C[13] * cn1.powi(2) * alt
        + C[14] * cn1 * mach.powi(2)
        + C[15] * cn1 * mach * alt
        + C[16] * cn1 * alt.powi(2)
        + C[17] * mach.powi(3)
        + C[18] * mach.powi(2) * alt
        + C[19] * mach * alt.powi(2)
        + C[20] * alt.powi(3)
}

fn shutdown_n2(prev: f64, dt: f64) -> f64 {
    prev * (if prev < 30.0 { -0.0515 } else { -0.08183 } * dt).exp()
}
fn shutdown_n1(prev: f64, dt: f64) -> f64 {
    prev * (if prev < 4.0 { -0.08 } else { -0.164 } * dt).exp()
}
/// Cooling of the exhaust gas after the flame is out: fast while very hot, then slowly down to the air temperature.
fn cool_egt(prev: f64, ambient: f64, dt: f64, airflow: bool) -> f64 {
    let hot = prev > ambient + 140.0;
    let rate = if hot { 0.0257743 } else { 0.00072756 } * if airflow { 3.0 } else { 1.0 };
    let steady = if hot { ambient + 135.0 } else { ambient };
    steady + (prev - steady) * (-rate * dt).exp()
}

fn oil_pressure_psi(n2: f64) -> f64 {
    (-0.88921 + 0.23711 * n2 + 0.00682 * n2 * n2).max(0.0)
}

// ---- state ---------------------------------------------------------------------------------------------------

/// What the engine is doing, as a trainer state (not FlyByWire's five-value state, which is derived from it).
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Phase {
    Off = 0,
    /// pre-start motoring or a dry crank: starter only, N2 held near 30 per cent
    Motoring = 1,
    /// starter turning, waiting for ignition and fuel
    Start = 2,
    /// fuel and ignition on, waiting for a flame
    Light = 3,
    /// flame established, rotors accelerating
    Accel = 4,
    Run = 5,
    /// automatic start aborted: fuel off, starter clearing vapour
    Abort = 6,
    /// flame out, rotors slowing
    Coast = 7,
}

impl Phase {
    fn from(v: f64) -> Phase {
        match v.round() as i32 {
            1 => Phase::Motoring,
            2 => Phase::Start,
            3 => Phase::Light,
            4 => Phase::Accel,
            5 => Phase::Run,
            6 => Phase::Abort,
            7 => Phase::Coast,
            _ => Phase::Off,
        }
    }
}

/// Why the FADEC stopped a start (shown as an E/WD message in a later step).
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Abort {
    None = 0,
    NoLightUp = 1,
    HotStart = 2,
    HungStart = 3,
    NoBleedPressure = 4,
    ThrottleNotIdle = 5,
}

/// Faults the instructor can introduce, by writing `TRAINER_ENG{n}_FAULT`.
pub const FAULT_NONE: f64 = 0.0;
pub const FAULT_NO_LIGHT_UP: f64 = 1.0;
pub const FAULT_HOT_START: f64 = 2.0;
pub const FAULT_HUNG_START: f64 = 3.0;
/// Oil pressure falls below the OIL LO PR limit.
pub const FAULT_LOW_OIL: f64 = 4.0;

#[derive(Clone, Debug)]
struct Engine {
    // physical
    n1: f64,
    n2: f64,
    egt: f64,
    ff: f64,
    fuel_used: f64,
    oil_temp: f64,
    oil_qty: f64,
    /// quarts: oil in the tank (shown) and in the whole system
    oil_tank_qt: f64,
    oil_total_qt: f64,
    /// slow vibration variation and the state of its random source
    vib_noise: f64,
    rng: f64,
    // controller
    phase: Phase,
    timer: f64,
    light_timer: f64,
    /// time since the igniters came on without a flame
    ign_timer: f64,
    /// automatic restarts used in this start
    attempt: f64,
    stall_timer: f64,
    air_timer: f64,
    motoring_s: f64,
    coast_timer: f64,
    abort: Abort,
    lit: bool,
    start_valve: bool,
    hp_valve: bool,
    igniter_a: bool,
    igniter_b: bool,
    auto_start: bool,
    restarting: bool,
    last_igniter_a: bool,
    /// an aborted start must be cleared by cycling ENG MASTER before the FADEC will start again
    latched: bool,
    /// the LP fuel valve, in the wing
    lp_valve: bool,
    /// time the engine has run on the fuel left between a closed LP valve and the nozzles
    starve_timer: f64,
    /// what the warning display shows for this engine's start: see `ecam_message`
    ecam: f64,
    ready: bool,
}

struct Inputs {
    powered: bool,
    master: bool,
    /// 0 CRANK, 1 NORM, 2 IGN/START
    mode: i32,
    man_start: bool,
    fire: bool,
    starter_air: bool,
    fuel_available: bool,
    fault: f64,
    on_ground: bool,
    tla: f64,
    /// the N1 the FADEC is to hold once running (`thrust`)
    n1_target: f64,
    // what the overhead circuit breakers take away (`breakers`)
    /// the HP fuel shut-off valve can be driven closed
    hp_closes: bool,
    /// a motor of the LP valve has power
    lp_moves: bool,
    /// igniter A has power
    igniter_a_fed: bool,
    igniter_b_fed: bool,
    /// the engine interface unit passes on the start commands
    eiu: bool,
}

struct Env {
    ambient: f64,
    hpa: f64,
    alt: f64,
    mach: f64,
}

impl Engine {
    fn new(ambient: f64) -> Engine {
        Engine {
            n1: 0.0,
            n2: 0.0,
            egt: ambient,
            ff: 0.0,
            fuel_used: 0.0,
            oil_temp: ambient,
            oil_qty: OIL_QTY_GATE,
            oil_tank_qt: OIL_QTY_GATE / 100.0 * OIL_GAUGE_QT,
            oil_total_qt: OIL_QTY_GATE / 100.0 * OIL_GAUGE_QT,
            vib_noise: 0.0,
            rng: 12345.0,
            phase: Phase::Off,
            timer: 0.0,
            light_timer: 0.0,
            ign_timer: 0.0,
            attempt: 0.0,
            stall_timer: 0.0,
            air_timer: 0.0,
            motoring_s: 0.0,
            coast_timer: 0.0,
            abort: Abort::None,
            lit: false,
            start_valve: false,
            hp_valve: false,
            igniter_a: false,
            igniter_b: false,
            auto_start: false,
            restarting: false,
            last_igniter_a: false,
            lp_valve: false,
            starve_timer: 0.0,
            latched: false,
            ecam: 0.0,
            ready: true,
        }
    }

    fn idle(&self, env: &Env) -> (f64, f64, f64, f64) {
        let cn2 = idle_cn2(env.alt, env.mach);
        let idle_n2 = cn2 * theta(env.ambient).sqrt();
        let cn1 = cn1_of_cn2(cn2, env.mach);
        let idle_n1 = cn1 * theta2(0.0, env.ambient).sqrt();
        let cff = corrected_ff_lbs_h(cn1, 0.0, env.alt);
        let idle_ff = cff * 0.45359237 * delta2(0.0, env.hpa) * theta2(0.0, env.ambient).sqrt();
        let idle_egt = corrected_egt(cn1, cff, 0.0, env.alt) * theta2(0.0, env.ambient);
        (idle_n1, idle_n2, idle_ff, idle_egt)
    }

    fn accel_rate(n2: f64) -> f64 {
        let mut i = 1;
        while i < ACCEL_TABLE.len() - 1 && ACCEL_TABLE[i].0 < n2 {
            i += 1;
        }
        interpolate(n2, ACCEL_TABLE[i - 1].0, ACCEL_TABLE[i].0, ACCEL_TABLE[i - 1].1, ACCEL_TABLE[i].1)
    }

    fn stop_fuel_and_ignition(&mut self) {
        self.hp_valve = false;
        self.igniter_a = false;
        self.igniter_b = false;
        self.lit = false;
    }

    /// Thermal motoring time before a start: the hotter the core, the longer, to level out the rotor bow (FCOM
    /// DSC-70-80-40; the schedule against temperature is Provisional).
    fn motoring_time(&self, env: &Env) -> f64 {
        MOTORING_MAX_S * ((self.egt - env.ambient - 20.0) / 180.0).clamp(0.0, 1.0)
    }

    fn step(&mut self, inp: &Inputs, env: &Env, dt: f64) {
        let (idle_n1, idle_n2, idle_ff, idle_egt) = self.idle(env);
        let controllable = inp.powered || self.n2 >= FADEC_SELF_POWER_N2;
        let lp_open = inp.master && !inp.fire && inp.fuel_available;
        // the LP valve follows ENG MASTER and the fire pushbutton as long as one of its two motors has power
        if inp.lp_moves {
            self.lp_valve = inp.master && !inp.fire;
        }
        // with the HP valve unable to close, the engine runs until the fuel behind the LP valve is burnt
        let shut_down = !inp.master || inp.fire;
        let burning_on = shut_down && !inp.hp_closes && self.lit;
        self.starve_timer = if burning_on && !self.lp_valve { self.starve_timer + dt } else { 0.0 };
        let starting_mode = inp.mode == 2;
        let cranking_mode = inp.mode == 0 && inp.man_start;

        // ---- controller ----
        // the master switch OFF, a fire push button, or no fuel stops combustion at once
        if self.lit || self.hp_valve {
            if (shut_down && !burning_on) || self.starve_timer >= LP_STARVATION_S || !inp.fuel_available || !controllable {
                self.stop_fuel_and_ignition();
                self.start_valve = false;
                self.coast_timer = 0.0;
                self.phase = if self.n2 > 0.5 { Phase::Coast } else { Phase::Off };
            }
        }

        match self.phase {
            Phase::Off | Phase::Coast => {
                if self.phase == Phase::Coast {
                    self.coast_timer += dt;
                    if self.n2 < 0.5 {
                        self.phase = Phase::Off;
                    }
                }
                if !inp.master {
                    self.latched = false;
                    self.attempt = 0.0;
                }
                let controllable = controllable && inp.eiu;
                let auto_request = controllable && lp_open && starting_mode && !inp.man_start && !self.latched;
                let manual_request = controllable && starting_mode && inp.man_start;
                let crank_request = controllable && cranking_mode;
                let relight = controllable && lp_open && !inp.on_ground && self.n2 > 8.0 && !self.latched;
                if (auto_request || manual_request) && inp.on_ground {
                    // FCOM DSC-70-90-40: fuel used resets on ground at the next engine start
                    self.fuel_used = 0.0;
                }
                if auto_request || relight {
                    self.auto_start = true;
                    self.restarting = self.n2 > 5.0;
                    self.timer = 0.0;
                    self.light_timer = 0.0;
                    self.ign_timer = 0.0;
                    self.attempt = 0.0;
                    self.stall_timer = 0.0;
                    self.abort = Abort::None;
                    self.start_valve = true;
                    self.motoring_s = if inp.on_ground { self.motoring_time(env) } else { 0.0 };
                    self.phase = if self.motoring_s > 0.0 { Phase::Motoring } else { Phase::Start };
                } else if manual_request || crank_request {
                    self.auto_start = false;
                    self.restarting = self.n2 > 5.0;
                    self.timer = 0.0;
                    self.light_timer = 0.0;
                    self.ign_timer = 0.0;
                    self.attempt = 0.0;
                    self.stall_timer = 0.0;
                    self.abort = Abort::None;
                    self.start_valve = true;
                    self.motoring_s = f64::INFINITY;
                    self.phase = Phase::Motoring;
                }
            }
            Phase::Motoring => {
                self.timer += dt;
                let manual_or_crank = !self.auto_start;
                // starting by hand: ENG MASTER ON admits fuel and lights both igniters
                if manual_or_crank && starting_mode && inp.man_start && lp_open && controllable {
                    self.phase = Phase::Start;
                    self.igniter_a = true;
                    self.igniter_b = true;
                }
                let stop_manual = manual_or_crank && !(inp.man_start && (starting_mode || inp.mode == 0));
                let stop_auto = self.auto_start && !inp.master;
                if stop_manual || stop_auto || !controllable {
                    self.start_valve = false;
                    self.phase = if self.n2 > 0.5 { Phase::Coast } else { Phase::Off };
                } else if self.auto_start && self.timer >= self.motoring_s {
                    self.phase = Phase::Start;
                }
                if self.auto_start && !inp.master {
                    self.start_valve = false;
                    self.phase = if self.n2 > 0.5 { Phase::Coast } else { Phase::Off };
                }
            }
            Phase::Start | Phase::Light => {
                self.timer += dt;
                if !inp.starter_air && self.n2 < 1.0 && self.timer > 90.0 {
                    self.abort_start(Abort::NoBleedPressure);
                }
                let ignition_n2 = if inp.on_ground { IGNITION_N2 } else { 0.0 };
                let fuel_n2 = FUEL_ON_FRACTION * idle_n2;
                let wants_fuel = inp.master && lp_open;
                if self.auto_start && wants_fuel && self.n2 >= ignition_n2 && !self.igniter_a && !self.igniter_b {
                    if self.attempt > 0.5 {
                        // a new attempt after a failed one uses both (FCOM DSC-70-80-30)
                        self.igniter_a = true;
                        self.igniter_b = true;
                    } else {
                        // one igniter per automatic start, alternating from start to start; with B's bus off it is
                        // always A ("A only", FCOM PRO-ABN-ELEC; that the FADEC chooses so is the trainer's reading)
                        self.igniter_a = !self.last_igniter_a || !inp.igniter_b_fed;
                        self.igniter_b = !self.igniter_a;
                        self.last_igniter_a = self.igniter_a;
                    }
                }
                if wants_fuel && self.n2 >= fuel_n2.min(if inp.on_ground { fuel_n2 } else { 1.0 }) && (self.igniter_a || self.igniter_b) {
                    self.hp_valve = true;
                    self.phase = Phase::Light;
                }
                if (self.igniter_a || self.igniter_b) && !self.lit {
                    self.ign_timer += dt;
                }
                if self.phase == Phase::Light {
                    self.light_timer += dt;
                    let spark = (self.igniter_b && inp.igniter_b_fed) || (self.igniter_a && inp.igniter_a_fed);
                    let can_light = inp.fault != FAULT_NO_LIGHT_UP && spark && self.lp_valve;
                    if can_light && self.light_timer >= LIGHT_UP_DELAY_S {
                        self.lit = true;
                        self.phase = Phase::Accel;
                        self.stall_timer = 0.0;
                    }
                }
                if !self.lit && self.ign_timer >= LIGHT_UP_TIMEOUT_S && self.phase != Phase::Abort && (self.auto_start || self.abort == Abort::None) {
                    self.start_fault(Abort::NoLightUp);
                }
                if inp.on_ground && inp.tla.abs() > 1.0 && self.phase != Phase::Abort && self.abort != Abort::ThrottleNotIdle {
                    self.start_fault(Abort::ThrottleNotIdle);
                }
                if self.phase != Phase::Abort {
                    self.watch_start_air(inp, dt);
                }
                if !inp.master && self.phase == Phase::Start && !self.auto_start && !inp.man_start {
                    self.start_valve = false;
                    self.phase = if self.n2 > 0.5 { Phase::Coast } else { Phase::Off };
                }
                if !inp.master && self.auto_start {
                    self.start_valve = false;
                    self.phase = if self.n2 > 0.5 { Phase::Coast } else { Phase::Off };
                }
            }
            Phase::Accel => {
                self.timer += dt;
                // the start valve and the ignition drop out at the cut-out speed
                if self.n2 >= STARTER_CUTOUT_N2 {
                    self.start_valve = false;
                    self.igniter_a = false;
                    self.igniter_b = false;
                }
                // automatic: the FADEC watches EGT throughout the start; by hand it may only stop a start whose EGT
                // passes the start limit before 50 per cent N2 (FCOM DSC-70-80-40)
                self.watch_start_air(inp, dt);
                if inp.on_ground && inp.tla.abs() > 1.0 && self.abort != Abort::ThrottleNotIdle && self.phase != Phase::Abort {
                    self.start_fault(Abort::ThrottleNotIdle);
                }
                if self.phase == Phase::Abort {
                } else if self.egt > START_EGT_LIMIT && (self.auto_start || self.n2 < STARTER_CUTOUT_N2) {
                    self.abort_start(Abort::HotStart);
                } else {
                    // hung start: no progress for too long
                    self.stall_timer = if inp.fault == FAULT_HUNG_START && self.n2 >= 45.0 { self.stall_timer + dt } else { 0.0 };
                    if self.stall_timer >= HUNG_START_S {
                        self.abort_start(Abort::HungStart);
                    } else if self.n2 >= idle_n2 - 0.1 {
                        self.phase = Phase::Run;
                        self.start_valve = false;
                        self.igniter_a = false;
                        self.igniter_b = false;
                        self.restarting = false;
                        self.abort = Abort::None;
                        self.attempt = 0.0;
                        self.latched = false;
                    }
                }
            }
            Phase::Run => {
                if self.egt > EGT_RED + 80.0 {
                    // an over-temperature this large is not recoverable by the controller: shut down
                    self.stop_fuel_and_ignition();
                    self.phase = Phase::Coast;
                }
            }
            Phase::Abort => {
                self.timer += dt;
                let ignition_fault = matches!(self.abort, Abort::NoLightUp | Abort::HungStart);
                if self.timer >= ABORT_CRANK_S {
                    if ignition_fault && self.attempt < AUTO_RESTARTS && inp.master && lp_open && controllable && inp.on_ground && inp.starter_air {
                        // the FADEC tries again: NEW START IN PROGRESS
                        self.attempt += 1.0;
                        self.timer = 0.0;
                        self.light_timer = 0.0;
                        self.ign_timer = 0.0;
                        self.stall_timer = 0.0;
                        self.phase = Phase::Start;
                    } else {
                        self.start_valve = false;
                        self.phase = if self.n2 > 0.5 { Phase::Coast } else { Phase::Off };
                    }
                }
            }
        }

        // ---- physical engine ----
        let starter_drive = self.start_valve && inp.starter_air;
        let motoring_cap = (matches!(self.phase, Phase::Motoring) && (self.auto_start || inp.mode == 0)) || matches!(self.phase, Phase::Abort);
        let mut dn2 = 0.0;
        if starter_drive {
            let ceiling = if motoring_cap { MOTORING_N2_LIMIT } else { N2_MAX };
            if self.n2 < ceiling {
                dn2 += ((STARTER_ASYMPTOTE - self.n2) / STARTER_TAU_S).min((ceiling - self.n2) / dt);
            }
        }
        if self.lit {
            let (rate, target) = match self.phase {
                Phase::Run => {
                    let tgt_cn1 = inp.n1_target.min(N1_MAX) / theta2(0.0, env.ambient).sqrt();
                    let tgt_cn2 = cn2_of_cn1(tgt_cn1, env.mach);
                    (RUN_RATE_UP.max(RUN_RATE_DOWN), (tgt_cn2 * theta(env.ambient).sqrt()).max(idle_n2).min(N2_MAX))
                }
                _ => (Self::accel_rate(self.n2), idle_n2),
            };
            if self.phase == Phase::Run {
                let want = ((target - self.n2) / RUN_TAU_S).clamp(-RUN_RATE_DOWN, RUN_RATE_UP);
                dn2 += want;
            } else {
                let approach = (target - self.n2).max(0.0) / 3.0;
                let hung_cap = (inp.fault == FAULT_HUNG_START && self.n2 >= 45.0) || (inp.on_ground && !starter_drive && self.n2 < SELF_SUSTAIN_N2);
                if !hung_cap {
                    dn2 += rate.min(approach.max(0.05));
                }
            }
        } else {
            // flame out: the rotors slow by the engine's own run-down, and a flying engine windmills
            let coast = shutdown_n2(self.n2, dt) - self.n2;
            let windmill = if env.mach > 0.05 && !inp.on_ground { WINDMILL_N2_PER_MACH * env.mach } else { 0.0 };
            let delay_ok = self.phase != Phase::Coast || self.coast_timer >= SHUTDOWN_DELAY_S;
            if delay_ok {
                if self.n2 > windmill {
                    dn2 += coast / dt;
                } else {
                    dn2 += (windmill - self.n2) / 6.0;
                }
            }
        }
        self.n2 = (self.n2 + dn2 * dt).clamp(0.0, N2_MAX);
        if !self.lit && !starter_drive && self.n2 < 0.05 {
            self.n2 = 0.0;
        }

        // N1 follows N2 through the engine's own relation, with a lag
        let target_n1 = if self.n2 <= idle_n2 {
            start_n1(self.n2, idle_n2, idle_n1)
        } else {
            let cn2 = self.n2 / theta(env.ambient).sqrt();
            cn1_of_cn2(cn2, env.mach) * theta2(0.0, env.ambient).sqrt()
        };
        if self.lit || starter_drive || self.n2 > 0.5 {
            let tau = if self.lit { 1.2 } else { 0.6 };
            self.n1 += (target_n1 - self.n1) * (1.0 - (-dt / tau).exp());
            if !self.lit && !starter_drive {
                // run-down of the fan follows FlyByWire's own decay
                let windmill_n1 = if env.mach > 0.05 && !inp.on_ground { 4.0 * env.mach.min(1.0) } else { 0.0 };
                self.n1 = shutdown_n1(self.n1, dt).max(windmill_n1.min(target_n1));
            }
        } else {
            self.n1 = 0.0;
        }

        // fuel flow
        let cn1_now = self.n1 / theta2(0.0, env.ambient).sqrt();
        self.ff = if self.hp_valve && self.lit {
            if self.n2 <= idle_n2 {
                start_ff(self.n2, idle_n2, idle_ff)
            } else {
                (corrected_ff_lbs_h(cn1_now, env.mach, env.alt) * 0.45359237 * delta2(env.mach, env.hpa) * theta2(env.mach, env.ambient).sqrt())
                    .max(idle_ff)
            }
        } else if self.hp_valve {
            // fuel admitted, not yet alight: a thin flow, as FlyByWire's start curve gives at light-off
            start_ff(self.n2.max(FUEL_ON_FRACTION * idle_n2 + 0.01), idle_n2, idle_ff)
        } else {
            0.0
        };
        self.fuel_used += self.ff / 3600.0 * dt;

        // exhaust gas temperature
        let airflow = starter_drive || self.n2 > 3.0;
        if self.lit {
            let mut target = if self.n2 <= idle_n2 {
                start_egt(self.n2, idle_n2, env.ambient, idle_egt)
            } else {
                corrected_egt(cn1_now, corrected_ff_lbs_h(cn1_now, env.mach, env.alt), env.mach, env.alt) * theta2(env.mach, env.ambient)
            };
            if inp.fault == FAULT_HOT_START && self.phase == Phase::Accel {
                target += 600.0;
            }
            let tau = if self.n2 <= idle_n2 { 1.5 } else { 10.0 };
            self.egt += (target - self.egt) * (1.0 - (-dt / tau).exp());
        } else {
            self.egt = cool_egt(self.egt, env.ambient, dt, airflow);
        }

        // oil: pressure follows the gearbox, temperature warms slowly with the core
        let warm = env.ambient + OIL_RISE_C * (self.n2 / idle_n2).clamp(0.0, 1.3).powi(2) * if self.lit { 1.0 } else { 0.0 };
        let target_oil = if self.lit { warm } else { env.ambient.max(self.oil_temp - 0.0) };
        let tau_oil = if self.lit { OIL_TAU_S } else { OIL_TAU_S * 4.0 };
        let cool_to = if self.lit { target_oil } else { env.ambient };
        self.oil_temp += (cool_to - self.oil_temp) * (1.0 - (-dt / tau_oil).exp());

        // oil quantity: a running engine holds part of the oil (more at high thrust), so the tank level drops after
        // start and rises after a power reduction; the oil drains back slowly after shutdown; a little is used.
        if self.lit {
            self.oil_total_qt = (self.oil_total_qt - OIL_USE_QT_H / 3600.0 * dt).max(0.0);
        }
        let held = if self.lit { oil_gulp_share(thrust::jet_thrust_lbf(self.n1, true, env.air())) } else { 0.0 };
        let tank_target = self.oil_total_qt * (1.0 - held);
        let tau = if tank_target < self.oil_tank_qt { OIL_GULP_TAU_S } else { OIL_DRAIN_TAU_S };
        self.oil_tank_qt += (tank_target - self.oil_tank_qt) * (1.0 - (-dt / tau).exp());
        self.oil_tank_qt = self.oil_tank_qt.min(self.oil_total_qt);
        self.oil_qty = self.oil_tank_qt / OIL_GAUGE_QT * 100.0;

        // vibration: a slowly wandering part, so the reading is never frozen while the rotors turn
        self.rng = (self.rng * 16807.0) % 2147483647.0;
        let u1 = (self.rng / 2147483647.0).max(1e-9);
        self.rng = (self.rng * 16807.0) % 2147483647.0;
        let u2 = self.rng / 2147483647.0;
        let gauss = (-2.0 * u1.ln()).sqrt() * (2.0 * std::f64::consts::PI * u2).cos();
        let a = (-dt / VIB_TAU_S).exp();
        self.vib_noise = self.vib_noise * a + VIB_SPREAD * (1.0 - a * a).sqrt() * gauss;
        self.ecam = self.ecam_message(inp.master);
    }

    /// What the warning display shows for this engine's start, with ENG MASTER on:
    /// 0 nothing; 1 START FAULT with AUTO CRANK IN PROGRESS; 2 START FAULT with NEW START IN PROGRESS;
    /// 3 START FAULT, ENG MASTER OFF; 4 START FAULT, THR LEVER IDLE; 5 START FAULT in a manual start, ENG MASTER OFF
    /// and MAN START OFF; 6 START FAULT, BLEED AIR SUPPLY CHECK (LO START AIR PRESS) (FCOM PRO-ABN-ENG, ENG 1(2) START FAULT).
    fn ecam_message(&self, master: bool) -> f64 {
        if !master {
            return 0.0;
        }
        let ignition_fault = matches!(self.abort, Abort::NoLightUp | Abort::HungStart);
        if self.abort == Abort::None {
            return 0.0;
        }
        if self.abort == Abort::ThrottleNotIdle {
            return 4.0;
        }
        if self.abort == Abort::NoBleedPressure {
            return 6.0;
        }
        if !self.auto_start && self.phase != Phase::Abort {
            return 5.0;
        }
        if self.phase == Phase::Abort && ignition_fault {
            return 1.0;
        }
        if self.attempt > 0.5 && matches!(self.phase, Phase::Start | Phase::Light | Phase::Accel) {
            return 2.0;
        }
        3.0
    }

    /// A start fault: the FADEC stops an automatic start; in a manual start it has no authority to stop it and only
    /// shows the alert, so the crew stops the start (FCOM DSC-70-80-40, PRO-ABN-ENG START FAULT).
    fn start_fault(&mut self, why: Abort) {
        if self.auto_start {
            self.abort_start(why);
        } else {
            self.abort = why;
        }
    }

    /// Start valve commanded open but no pressure in the starter duct, below the cut-out speed.
    fn watch_start_air(&mut self, inp: &Inputs, dt: f64) {
        let low = self.start_valve && !inp.starter_air && inp.on_ground && self.n2 >= 1.0 && self.n2 < STARTER_CUTOUT_N2;
        self.air_timer = if low { self.air_timer + dt } else { 0.0 };
        if self.air_timer >= LO_START_AIR_S && (self.auto_start || self.abort == Abort::None) && self.phase != Phase::Abort {
            self.start_fault(Abort::NoBleedPressure);
        }
    }

    fn abort_start(&mut self, why: Abort) {
        self.stop_fuel_and_ignition();
        self.abort = why;
        self.latched = true;
        self.timer = 0.0;
        // an aborted automatic start keeps the starter turning to clear vapour; by hand the crew decides
        self.phase = if self.auto_start { Phase::Abort } else { Phase::Coast };
        if !self.auto_start {
            self.start_valve = false;
            self.coast_timer = 0.0;
        }
    }

    /// FlyByWire's engine state: 0 off, 1 on, 2 starting, 3 restarting, 4 shutting. Its pneumatics open the
    /// starter valve while the state is starting or restarting, so the state follows the start valve.
    fn fbw_state(&self) -> f64 {
        let starting = if self.restarting { 3.0 } else { 2.0 };
        match self.phase {
            Phase::Off => 0.0,
            Phase::Run => 1.0,
            Phase::Motoring | Phase::Start | Phase::Light => starting,
            Phase::Accel => {
                if self.start_valve {
                    starting
                } else {
                    1.0
                }
            }
            Phase::Abort => {
                if self.start_valve {
                    starting
                } else {
                    4.0
                }
            }
            Phase::Coast => 4.0,
        }
    }
}

// ---- storing the state between steps --------------------------------------------------------------------------

macro_rules! fields {
    ($m:ident) => {
        $m!(n1, n2, egt, ff, fuel_used, oil_temp, oil_qty, oil_tank_qt, oil_total_qt, vib_noise, rng, timer, light_timer, ign_timer, attempt, stall_timer, air_timer, motoring_s, coast_timer, starve_timer);
    };
}

fn key(n: usize, field: &str) -> String {
    format!("TRAINER_ENG{n}_S_{field}")
}

fn load(store: &Store, n: usize, ambient: f64) -> Engine {
    if store.value(&key(n, "ready")) < 0.5 {
        let mut e = Engine::new(ambient);
        e.rng = 12345.0 + 977.0 * n as f64;
        return e;
    }
    let mut e = Engine::new(ambient);
    macro_rules! get {
        ($($f:ident),*) => { $( e.$f = store.value(&key(n, stringify!($f))); )* };
    }
    fields!(get);
    if store.value(&key(n, "motoring_inf")) > 0.5 {
        e.motoring_s = f64::INFINITY;
    }
    if e.oil_total_qt <= 0.0 {
        e.oil_total_qt = OIL_QTY_GATE / 100.0 * OIL_GAUGE_QT;
        e.oil_tank_qt = e.oil_total_qt;
    }
    if e.rng < 1.0 {
        e.rng = 12345.0 + 977.0 * n as f64;
    }
    e.phase = Phase::from(store.value(&key(n, "phase")));
    e.abort = match store.value(&key(n, "abort")).round() as i32 {
        1 => Abort::NoLightUp,
        2 => Abort::HotStart,
        3 => Abort::HungStart,
        4 => Abort::NoBleedPressure,
        5 => Abort::ThrottleNotIdle,
        _ => Abort::None,
    };
    let flag = |name: &str| store.value(&key(n, name)) > 0.5;
    e.lit = flag("lit");
    e.start_valve = flag("start_valve");
    e.hp_valve = flag("hp_valve");
    e.igniter_a = flag("igniter_a");
    e.igniter_b = flag("igniter_b");
    e.auto_start = flag("auto_start");
    e.restarting = flag("restarting");
    e.last_igniter_a = flag("last_igniter_a");
    e.latched = flag("latched");
    e.lp_valve = flag("lp_valve");
    e
}

fn save(store: &mut Store, n: usize, e: &Engine) {
    macro_rules! put {
        ($($f:ident),*) => { $(
            let v = if e.$f.is_finite() { e.$f } else { 0.0 };
            store.set(&key(n, stringify!($f)), v);
        )* };
    }
    fields!(put);
    store.set(&key(n, "motoring_inf"), (!e.motoring_s.is_finite()) as i32 as f64);
    store.set(&key(n, "phase"), e.phase as i32 as f64);
    store.set(&key(n, "abort"), e.abort as i32 as f64);
    for (name, v) in [
        ("lit", e.lit),
        ("start_valve", e.start_valve),
        ("hp_valve", e.hp_valve),
        ("igniter_a", e.igniter_a),
        ("igniter_b", e.igniter_b),
        ("auto_start", e.auto_start),
        ("restarting", e.restarting),
        ("last_igniter_a", e.last_igniter_a),
        ("latched", e.latched),
        ("lp_valve", e.lp_valve),
        ("ready", true),
    ] {
        store.set(&key(n, name), v as i32 as f64);
    }
}

/// Share of the oil held in a running engine, by thrust in pounds (FlyByWire `Polynomials_A32NX::oilGulpPct`).
fn oil_gulp_share(thrust_lbf: f64) -> f64 {
    ((20.1968848 - 1.2270302e-4 * thrust_lbf + 1.78442e-8 * thrust_lbf * thrust_lbf) / 100.0).clamp(0.0, 0.5)
}

fn environment(store: &Store) -> Env {
    let p = store.value("AMBIENT PRESSURE");
    // the simulator reports pressure in inches of mercury; accept hectopascals too
    let hpa = if p > 200.0 { p } else if p > 1.0 { p * 33.8639 } else { 1013.25 };
    Env {
        ambient: store.value("AMBIENT TEMPERATURE"),
        hpa,
        alt: store.value("PRESSURE ALTITUDE"),
        mach: store.value("AIRSPEED MACH").max(0.0),
    }
}

impl Env {
    fn air(&self) -> thrust::Air {
        thrust::Air { temp_c: self.ambient, hpa: self.hpa, pressure_alt_ft: self.alt, mach: self.mach }
    }
}

/// One step of both engines. `powered` is whether each FADEC has supply (decided by the caller).
pub fn update(store: &mut Store, dt: f64, powered: [bool; 2]) {
    let env = environment(store);
    // the mode selector moves ENG MODE through the ignition events; the cockpit value follows it
    let ign = store.value("TURB ENG IGNITION SWITCH EX1:1");
    if (store.value("TRAINER_ENG_MODE_SEEN") - ign).abs() > 0.1 {
        store.set("TRAINER_ENG_MODE_SEEN", ign);
        store.set("XMLVAR_ENG_MODE_SEL", ign);
    }
    let mode = store.value("XMLVAR_ENG_MODE_SEL").round() as i32;
    let on_ground = store.value("SIM ON GROUND") > 0.5;
    let mut remaining = dt;
    let step = 0.05;
    let mut engines = [load(store, 1, env.ambient), load(store, 2, env.ambient)];
    let air = env.air();
    let running = [engines[0].phase == Phase::Run, engines[1].phase == Phase::Run];
    let idle_n1_now = engines[0].idle(&env).0;
    let n1_target = thrust::update(store, dt, air, idle_n1_now, running);
    while remaining > 1e-9 {
        let h = remaining.min(step);
        remaining -= h;
        for (i, engine) in engines.iter_mut().enumerate() {
            let n = i + 1;
            let tank = if n == 1 { "FUEL TANK LEFT MAIN QUANTITY" } else { "FUEL TANK RIGHT MAIN QUANTITY" };
            let inp = Inputs {
                powered: powered[i],
                master: store.value(&format!("FUELSYSTEM VALVE SWITCH:{n}")) > 0.5,
                mode,
                man_start: store.value(&format!("ENGMANSTART{n}_TOGGLE")) > 0.5,
                fire: store.value(&format!("FIRE_BUTTON_ENG{n}")) > 0.5,
                starter_air: store.value(&format!("PNEU_ENG_{n}_STARTER_PRESSURIZED")) > 0.5,
                fuel_available: store.value(tank) > 0.0,
                fault: store.value(&format!("TRAINER_ENG{n}_FAULT")),
                on_ground,
                tla: store.value(&format!("AUTOTHRUST_TLA:{n}")),
                n1_target: n1_target[i],
                hp_closes: store.value(&format!("TRAINER_ENG{n}_HP_VALVE_STUCK")) < 0.5,
                lp_moves: store.value(&format!("TRAINER_ENG{n}_LP_VALVE_STUCK")) < 0.5,
                igniter_a_fed: store.value("TRAINER_IGNITER_A_LOST") < 0.5,
                igniter_b_fed: store.value(&format!("TRAINER_ENG{n}_IGNITER_B_LOST")) < 0.5,
                eiu: store.value(&format!("TRAINER_ENG{n}_EIU_LOST")) < 0.5,
            };
            engine.step(&inp, &env, h);
            // burn from the wing tank on the engine's side
            if engine.ff > 0.0 {
                let gallons = engine.ff / 3600.0 * h / store.value("FUEL WEIGHT PER GALLON").max(1.0);
                let left = (store.value(tank) - gallons).max(0.0);
                store.set(tank, left);
            }
        }
    }
    for (i, e) in engines.iter().enumerate() {
        let n = i + 1;
        save(store, n, e);
        publish(store, n, e, &env, powered[i]);
    }
    // idle values every display and FlyByWire's systems expect
    let (idle_n1, idle_n2, idle_ff, idle_egt) = engines[0].idle(&env);
    store.set("ENGINE_IDLE_N1", idle_n1);
    store.set("ENGINE_IDLE_N2", idle_n2);
    store.set("ENGINE_IDLE_FF", idle_ff);
    store.set("ENGINE_IDLE_EGT", idle_egt);
}

fn publish(store: &mut Store, n: usize, e: &Engine, env: &Env, powered: bool) {
    let cn1 = e.n1 / theta2(0.0, env.ambient).sqrt();
    let cn2 = e.n2 / theta(env.ambient).sqrt();
    let oil_fault = store.value(&format!("TRAINER_ENG{n}_FAULT")) == FAULT_LOW_OIL;
    let oil_psi = if oil_fault && e.n2 > 5.0 { oil_pressure_psi(e.n2).min(8.0) } else { oil_pressure_psi(e.n2) };
    let vib = if e.n1 > 3.0 { (0.05 + 0.35 * (e.n1 / 100.0).min(1.2) + e.vib_noise * (e.n1 / 20.0).min(1.0)).max(0.0) } else { 0.0 };
    // FlyByWire's hydraulics read this as the ENG MASTER switch (PTU logic); the start valve has its own value
    let master = store.value(&format!("FUELSYSTEM VALVE SWITCH:{n}")) > 0.5;
    let values: [(String, f64); 34] = [
        (format!("TURB ENG JET THRUST:{n}"), thrust::jet_thrust_lbf(e.n1, e.lit, env.air())),
        (format!("ENGINE_N1:{n}"), e.n1),
        (format!("ENGINE_N2:{n}"), e.n2),
        (format!("ENGINE_EGT:{n}"), e.egt),
        (format!("ENGINE_FF:{n}"), e.ff),
        (format!("FUEL_USED:{n}"), e.fuel_used),
        (format!("ENGINE_STATE:{n}"), e.fbw_state()),
        (format!("TURB ENG N1:{n}"), e.n1),
        (format!("TURB ENG N2:{n}"), e.n2),
        (format!("ENG N2 RPM:{n}"), e.n2),
        (format!("TURB ENG CORRECTED N1:{n}"), cn1),
        (format!("TURB ENG CORRECTED N2:{n}"), cn2),
        (format!("TURB ENG VIBRATION:{n}"), vib),
        (format!("ENG OIL PRESSURE:{n}"), oil_psi),
        (format!("GENERAL ENG OIL TEMPERATURE:{n}"), e.oil_temp),
        (format!("ENG OIL QUANTITY:{n}"), e.oil_qty),
        (format!("GENERAL ENG COMBUSTION:{n}"), e.lit as i32 as f64),
        // the simulator's own names, read by FlyByWire's warning computer (flight phases) and the WHEEL page
        (format!("ENG N1 RPM:{n}"), e.n1),
        (format!("ENG COMBUSTION:{n}"), e.lit as i32 as f64),
        (format!("GENERAL ENG STARTER ACTIVE:{n}"), master as i32 as f64),
        (format!("TRAINER_ENG{n}_START_VALVE"), e.start_valve as i32 as f64),
        (format!("FADEC_IGNITER_A_ACTIVE_ENG{n}"), e.igniter_a as i32 as f64),
        (format!("FADEC_IGNITER_B_ACTIVE_ENG{n}"), e.igniter_b as i32 as f64),
        (format!("TRAINER_ENG{n}_PHASE"), e.phase as i32 as f64),
        (format!("TRAINER_ENG{n}_ABORT"), e.abort as i32 as f64),
        (format!("TRAINER_ENG{n}_HP_VALVE"), e.hp_valve as i32 as f64),
        (format!("FUELSYSTEM VALVE OPEN:{n}"), e.lp_valve as i32 as f64),
        (format!("TRAINER_ENG{n}_OIL_LOW"), (oil_psi < OIL_LOW_PSI && e.phase == Phase::Run) as i32 as f64),
        (format!("TRAINER_ENG{n}_ECAM"), e.ecam),
        (format!("TRAINER_PHYS_ENG{n}_N1"), e.n1),
        (format!("TRAINER_PHYS_ENG{n}_N2"), e.n2),
        (format!("TRAINER_PHYS_ENG{n}_EGT"), e.egt),
        (format!("TRAINER_PHYS_ENG{n}_FF"), e.ff),
        (format!("TRAINER_ENG{n}_DISPLAY_VALID"), powered as i32 as f64),
    ];
    for (name, v) in values {
        store.set(&name, v);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn gate() -> Store {
        let mut s = Store::default();
        for (k, v) in [
            ("AMBIENT TEMPERATURE", 12.0),
            ("AMBIENT PRESSURE", 28.6),
            ("PRESSURE ALTITUDE", 1273.0),
            ("SIM ON GROUND", 1.0),
            ("FUEL TANK LEFT MAIN QUANTITY", 900.0),
            ("FUEL TANK RIGHT MAIN QUANTITY", 900.0),
            ("FUEL WEIGHT PER GALLON", 3.039),
            ("XMLVAR_ENG_MODE_SEL", 1.0),
            ("TURB ENG IGNITION SWITCH EX1:1", 1.0),
            ("TRAINER_ENG_MODE_SEEN", 1.0),
            ("PNEU_ENG_1_STARTER_PRESSURIZED", 1.0),
            ("PNEU_ENG_2_STARTER_PRESSURIZED", 1.0),
        ] {
            s.set(k, v);
        }
        s
    }

    fn run(s: &mut Store, seconds: f64, powered: bool) {
        let mut t = 0.0;
        while t < seconds {
            update(s, 0.05, [powered, powered]);
            t += 0.05;
        }
    }

    fn phase(s: &Store, n: usize) -> Phase {
        Phase::from(s.value(&format!("TRAINER_ENG{n}_PHASE")))
    }

    fn auto_start(s: &mut Store, n: usize) {
        s.set("XMLVAR_ENG_MODE_SEL", 2.0);
        s.set("TURB ENG IGNITION SWITCH EX1:1", 2.0);
        s.set(&format!("FUELSYSTEM VALVE SWITCH:{n}"), 1.0);
    }

    #[test]
    fn idle_figures_for_the_gate_are_close_to_a_leap_1a() {
        let s = gate();
        let env = environment(&s);
        let e = Engine::new(12.0);
        let (n1, n2, ff, egt) = e.idle(&env);
        println!("idle at the gate: N1 {n1:.1} N2 {n2:.1} FF {ff:.0} kg/h EGT {egt:.0}");
        assert!((67.0..69.5).contains(&n2), "idle N2 {n2}");
        assert!((18.5..21.0).contains(&n1), "idle N1 {n1}");
        assert!((150.0..450.0).contains(&ff), "idle fuel flow {ff}");
        assert!((300.0..650.0).contains(&egt), "idle EGT {egt}");
    }

    #[test]
    fn a_stopped_engine_reads_the_air_temperature_and_no_speed() {
        let mut s = gate();
        run(&mut s, 5.0, true);
        assert_eq!(s.value("ENGINE_EGT:1"), 12.0);
        assert_eq!(s.value("ENGINE_N2:1"), 0.0);
        assert_eq!(s.value("ENGINE_STATE:1"), 0.0);
    }

    #[test]
    fn an_automatic_start_follows_the_fcom_sequence() {
        let mut s = gate();
        auto_start(&mut s, 1);
        let (mut ign_at, mut fuel_at, mut lit_at, mut cut_at, mut idle_at) = (None, None, None, None, None);
        let mut peak_egt: f64 = 0.0;
        let mut t = 0.0;
        update(&mut s, 0.05, [true, true]);
        let idle_n2 = s.value("ENGINE_IDLE_N2");
        while t < 120.0 {
            update(&mut s, 0.05, [true, true]);
            t += 0.05;
            let n2 = s.value("ENGINE_N2:1");
            peak_egt = peak_egt.max(s.value("ENGINE_EGT:1"));
            if ign_at.is_none() && s.value("FADEC_IGNITER_A_ACTIVE_ENG1") + s.value("FADEC_IGNITER_B_ACTIVE_ENG1") > 0.5 {
                ign_at = Some((t, n2));
            }
            if fuel_at.is_none() && s.value("TRAINER_ENG1_HP_VALVE") > 0.5 {
                fuel_at = Some((t, n2));
            }
            if lit_at.is_none() && s.value("GENERAL ENG COMBUSTION:1") > 0.5 {
                lit_at = Some((t, n2));
            }
            if cut_at.is_none() && lit_at.is_some() && s.value("TRAINER_ENG1_START_VALVE") < 0.5 {
                cut_at = Some((t, n2));
            }
            if idle_at.is_none() && s.value("ENGINE_STATE:1") == 1.0 && (n2 - idle_n2).abs() < 0.3 {
                idle_at = Some((t, n2));
            }
        }
        let (ti, ni) = ign_at.expect("ignition");
        let (tf, nf) = fuel_at.expect("fuel");
        let (tl, _) = lit_at.expect("light-up");
        let (tc, nc) = cut_at.expect("starter cut-out");
        let (tr, _) = idle_at.expect("idle");
        println!("ignition {ti:.1}s N2 {ni:.1} | fuel {tf:.1}s N2 {nf:.1} | lit {tl:.1}s | cut-out {tc:.1}s N2 {nc:.1} | idle {tr:.1}s | peak EGT {peak_egt:.0}");
        assert!(ni >= IGNITION_N2 - 0.01 && ni < IGNITION_N2 + 2.0, "ignition near 16 % N2, was {ni}");
        assert!(nf >= FUEL_ON_FRACTION * idle_n2 - 0.01);
        assert!(ti <= tf && tf < tl && tl < tc && tc < tr);
        assert!((STARTER_CUTOUT_N2 - 0.01..STARTER_CUTOUT_N2 + 2.0).contains(&nc), "cut-out near 50 %, was {nc}");
        assert!((40.0..100.0).contains(&tr), "start takes about a minute, took {tr}");
        assert!(peak_egt < START_EGT_LIMIT, "start EGT {peak_egt}");
        assert!((s.value("ENGINE_N2:1") - idle_n2).abs() < 0.3);
        assert_eq!(s.value("ENGINE_STATE:1"), 1.0);
        assert!(s.value("ENGINE_FF:1") > 100.0);
        assert!(s.value("ENG OIL PRESSURE:1") > OIL_LOW_PSI);
        assert!(s.value("FUEL TANK LEFT MAIN QUANTITY") < 900.0, "burn comes from the engine's own tank");
        assert_eq!(s.value("FUEL TANK RIGHT MAIN QUANTITY"), 900.0);
        assert_eq!(phase(&s, 2), Phase::Off, "the other engine is untouched");
    }

    #[test]
    fn nothing_turns_without_air_for_the_starter() {
        let mut s = gate();
        s.set("PNEU_ENG_1_STARTER_PRESSURIZED", 0.0);
        auto_start(&mut s, 1);
        run(&mut s, 60.0, true);
        assert!(s.value("ENGINE_N2:1") < 0.5);
        assert_eq!(s.value("GENERAL ENG COMBUSTION:1"), 0.0);
    }

    #[test]
    fn nothing_starts_with_the_computer_unpowered() {
        let mut s = gate();
        auto_start(&mut s, 1);
        run(&mut s, 30.0, false);
        assert_eq!(s.value("ENGINE_N2:1"), 0.0);
    }

    #[test]
    fn shutting_down_runs_the_rotors_down_but_keeps_the_heat() {
        let mut s = gate();
        auto_start(&mut s, 1);
        run(&mut s, 100.0, true);
        assert_eq!(s.value("ENGINE_STATE:1"), 1.0);
        let hot = s.value("ENGINE_EGT:1");
        s.set("FUELSYSTEM VALVE SWITCH:1", 0.0);
        run(&mut s, 1.0, true);
        assert_eq!(s.value("ENGINE_STATE:1"), 4.0);
        assert_eq!(s.value("GENERAL ENG COMBUSTION:1"), 0.0);
        assert!(s.value("ENGINE_FF:1") == 0.0);
        run(&mut s, 60.0, true);
        assert!(s.value("ENGINE_N2:1") < 40.0 && s.value("ENGINE_N2:1") > 0.0);
        let egt_after_a_minute = s.value("ENGINE_EGT:1");
        assert!(egt_after_a_minute > 12.0 + 100.0, "residual heat after a minute: {egt_after_a_minute} from {hot}");
        run(&mut s, 120.0, true);
        assert!(s.value("ENGINE_N2:1") < 2.0, "rotors nearly stopped after three minutes: {}", s.value("ENGINE_N2:1"));
        assert_eq!(s.value("ENGINE_STATE:1"), 0.0);
        assert!(s.value("ENGINE_EGT:1") > 12.0 + 20.0, "the core is still warm");
    }

    #[test]
    fn a_warm_engine_is_motored_before_the_next_start() {
        let mut s = gate();
        auto_start(&mut s, 1);
        run(&mut s, 100.0, true);
        s.set("FUELSYSTEM VALVE SWITCH:1", 0.0);
        run(&mut s, 200.0, true);
        assert!(s.value("ENGINE_N2:1") < 1.0);
        s.set("FUELSYSTEM VALVE SWITCH:1", 1.0);
        run(&mut s, 5.0, true);
        assert_eq!(phase(&s, 1), Phase::Motoring, "pre-start motoring on a warm core");
        run(&mut s, 25.0, true);
        assert!(s.value("ENGINE_N2:1") <= MOTORING_N2_LIMIT + 0.5, "held near 30 %: {}", s.value("ENGINE_N2:1"));
        assert_eq!(s.value("GENERAL ENG COMBUSTION:1"), 0.0);
        run(&mut s, 90.0, true);
        assert_eq!(s.value("ENGINE_STATE:1"), 1.0, "and then the start goes ahead");
    }

    #[test]
    fn dry_crank_turns_the_engine_slowly_with_no_fuel_and_no_heat() {
        let mut s = gate();
        s.set("XMLVAR_ENG_MODE_SEL", 0.0);
        s.set("TURB ENG IGNITION SWITCH EX1:1", 0.0);
        s.set("ENGMANSTART1_TOGGLE", 1.0);
        run(&mut s, 60.0, true);
        let n2 = s.value("ENGINE_N2:1");
        assert!((26.0..=30.5).contains(&n2), "dry crank N2 {n2}");
        assert_eq!(s.value("ENGINE_FF:1"), 0.0);
        assert_eq!(s.value("ENGINE_EGT:1"), 12.0);
        s.set("ENGMANSTART1_TOGGLE", 0.0);
        run(&mut s, 150.0, true);
        assert!(s.value("ENGINE_N2:1") < 1.0);
    }

    #[test]
    fn a_manual_start_lights_both_igniters_and_cuts_out_at_fifty() {
        let mut s = gate();
        s.set("XMLVAR_ENG_MODE_SEL", 2.0);
        s.set("TURB ENG IGNITION SWITCH EX1:1", 2.0);
        s.set("ENGMANSTART1_TOGGLE", 1.0);
        run(&mut s, 25.0, true);
        assert!(s.value("TRAINER_ENG1_START_VALVE") > 0.5, "start valve opens with MAN START");
        assert!(s.value("ENGINE_N2:1") > 10.0);
        assert_eq!(s.value("TRAINER_ENG1_HP_VALVE"), 0.0, "no fuel before the master is on");
        s.set("FUELSYSTEM VALVE SWITCH:1", 1.0);
        run(&mut s, 2.0, true);
        assert_eq!(s.value("FADEC_IGNITER_A_ACTIVE_ENG1") + s.value("FADEC_IGNITER_B_ACTIVE_ENG1"), 2.0);
        assert_eq!(s.value("TRAINER_ENG1_HP_VALVE"), 1.0);
        run(&mut s, 100.0, true);
        assert_eq!(s.value("ENGINE_STATE:1"), 1.0);
        assert_eq!(s.value("TRAINER_ENG1_START_VALVE"), 0.0);
    }

    #[test]
    fn the_fadec_aborts_an_automatic_start_that_does_not_light() {
        let mut s = gate();
        s.set("TRAINER_ENG1_FAULT", FAULT_NO_LIGHT_UP);
        auto_start(&mut s, 1);
        run(&mut s, 50.0, true);
        assert_eq!(s.value("TRAINER_ENG1_ABORT"), Abort::NoLightUp as i32 as f64);
        assert_eq!(s.value("TRAINER_ENG1_HP_VALVE"), 0.0);
        assert_eq!(s.value("GENERAL ENG COMBUSTION:1"), 0.0);
        assert_ne!(s.value("ENGINE_STATE:1"), 1.0);
    }

    #[test]
    fn a_start_that_never_lights_is_retried_once_then_reported() {
        let mut s = gate();
        s.set("TRAINER_ENG1_FAULT", FAULT_NO_LIGHT_UP);
        auto_start(&mut s, 1);
        let mut seen: Vec<f64> = vec![];
        let mut first_abort_at = None;
        let mut t = 0.0;
        while t < 170.0 {
            run(&mut s, 0.5, true);
            t += 0.5;
            let m = s.value("TRAINER_ENG1_ECAM");
            if seen.last() != Some(&m) {
                seen.push(m);
            }
            if first_abort_at.is_none() && m == 1.0 {
                first_abort_at = Some(t);
            }
        }
        println!("ECAM states {seen:?}, first abort at {first_abort_at:?}");
        assert_eq!(seen, vec![0.0, 1.0, 2.0, 1.0, 3.0], "crank, new start, crank, then ENG MASTER OFF");
        // ignition comes on at 16 % N2 and the FADEC waits 18 s from there
        let t0 = first_abort_at.unwrap();
        assert!((20.0..32.0).contains(&t0), "first abort at {t0}");
        assert_eq!(s.value("TRAINER_ENG1_ABORT"), Abort::NoLightUp as i32 as f64);
        // the ECAM message goes with ENG MASTER OFF
        s.set("FUELSYSTEM VALVE SWITCH:1", 0.0);
        run(&mut s, 1.0, true);
        assert_eq!(s.value("TRAINER_ENG1_ECAM"), 0.0);
    }

    #[test]
    fn a_manual_start_that_never_lights_shows_the_alert_but_is_not_stopped() {
        let mut s = gate();
        s.set("TRAINER_ENG1_FAULT", FAULT_NO_LIGHT_UP);
        s.set("XMLVAR_ENG_MODE_SEL", 2.0);
        s.set("ENGMANSTART1_TOGGLE", 1.0);
        run(&mut s, 20.0, true);
        s.set("FUELSYSTEM VALVE SWITCH:1", 1.0);
        run(&mut s, 40.0, true);
        assert!(s.value("TRAINER_ENG1_ECAM") > 0.0, "START FAULT shown");
        assert!(s.value("TRAINER_ENG1_START_VALVE") > 0.5, "the FADEC has no authority to stop a manual start");
    }

    #[test]
    fn losing_start_air_before_cut_out_is_a_start_fault() {
        let mut s = gate();
        auto_start(&mut s, 1);
        let mut t = 0.0;
        while s.value("ENGINE_N2:1") < 25.0 && t < 120.0 {
            run(&mut s, 0.5, true);
            t += 0.5;
        }
        s.set("PNEU_ENG_1_STARTER_PRESSURIZED", 0.0);
        run(&mut s, 30.0, true);
        assert_eq!(s.value("TRAINER_ENG1_ABORT"), Abort::NoBleedPressure as i32 as f64);
        assert!(s.value("ECAM") >= 0.0);
        assert!(s.value("TRAINER_ENG1_ECAM") > 0.0, "START FAULT shown");
        assert!(s.value("ENGINE_N2:1") < 40.0, "no start without air, N2 {}", s.value("ENGINE_N2:1"));
    }

    #[test]
    fn an_automatic_start_with_the_thrust_lever_forward_is_a_start_fault() {
        let mut s = gate();
        s.set("AUTOTHRUST_TLA:1", 10.0);
        auto_start(&mut s, 1);
        run(&mut s, 40.0, true);
        assert_eq!(s.value("TRAINER_ENG1_ABORT"), Abort::ThrottleNotIdle as i32 as f64);
        assert_eq!(s.value("TRAINER_ENG1_ECAM"), 4.0, "THR LEVER IDLE");
        assert_eq!(s.value("GENERAL ENG COMBUSTION:1"), 0.0);
    }

    #[test]
    fn oil_low_pressure_is_reported_only_on_a_running_engine() {
        let mut s = gate();
        auto_start(&mut s, 1);
        let mut during_start = 0.0f64;
        let mut t = 0.0;
        while t < 100.0 {
            run(&mut s, 0.5, true);
            t += 0.5;
            during_start = during_start.max(s.value("TRAINER_ENG1_OIL_LOW"));
        }
        assert_eq!(during_start, 0.0, "pressure builds during the start without a warning");
        assert_eq!(s.value("ENGINE_STATE:1"), 1.0);
        s.set("TRAINER_ENG1_FAULT", FAULT_LOW_OIL);
        run(&mut s, 2.0, true);
        assert!(s.value("ENG OIL PRESSURE:1") < OIL_LOW_PSI);
        assert_eq!(s.value("TRAINER_ENG1_OIL_LOW"), 1.0);
    }

    #[test]
    fn the_fadec_aborts_a_hot_start() {
        let mut s = gate();
        s.set("TRAINER_ENG1_FAULT", FAULT_HOT_START);
        auto_start(&mut s, 1);
        run(&mut s, 60.0, true);
        assert_eq!(s.value("TRAINER_ENG1_ABORT"), Abort::HotStart as i32 as f64);
        assert_eq!(s.value("TRAINER_ENG1_HP_VALVE"), 0.0);
        assert!(s.value("ENGINE_EGT:1") < START_EGT_LIMIT + 200.0);
    }

    #[test]
    fn the_fadec_aborts_a_hung_start() {
        let mut s = gate();
        s.set("TRAINER_ENG1_FAULT", FAULT_HUNG_START);
        auto_start(&mut s, 1);
        run(&mut s, 120.0, true);
        assert_eq!(s.value("TRAINER_ENG1_ABORT"), Abort::HungStart as i32 as f64);
    }

    #[test]
    fn the_fire_button_stops_a_running_engine() {
        let mut s = gate();
        auto_start(&mut s, 1);
        run(&mut s, 100.0, true);
        s.set("FIRE_BUTTON_ENG1", 1.0);
        run(&mut s, 2.0, true);
        assert_eq!(s.value("GENERAL ENG COMBUSTION:1"), 0.0);
        assert_eq!(s.value("ENGINE_FF:1"), 0.0);
    }

    #[test]
    fn thrust_lever_demands_n1_and_the_spool_follows_with_inertia() {
        let mut s = gate();
        auto_start(&mut s, 1);
        run(&mut s, 100.0, true);
        let idle = s.value("ENGINE_N1:1");
        s.set("AUTOTHRUST_TLA:1", 45.0);
        run(&mut s, 1.0, true);
        let after_one_second = s.value("ENGINE_N1:1");
        assert!(after_one_second > idle && after_one_second < 60.0, "the spool takes time: {after_one_second}");
        run(&mut s, 15.0, true);
        let toga = s.value("ENGINE_N1:1");
        let ff = s.value("ENGINE_FF:1");
        println!("TOGA stand-in: N1 {toga:.1} N2 {:.1} FF {ff:.0} kg/h EGT {:.0}", s.value("ENGINE_N2:1"), s.value("ENGINE_EGT:1"));
        assert!(toga > 80.0 && toga < 105.0);
        // FlyByWire's fuel-flow polynomial gives this figure; it has not been checked against a controlled source
        assert!(ff > 800.0 && ff < 4500.0, "full-power fuel flow {ff}");
        assert!(s.value("ENGINE_EGT:1") < EGT_RED + 100.0);
        s.set("AUTOTHRUST_TLA:1", 0.0);
        run(&mut s, 20.0, true);
        assert!((s.value("ENGINE_N1:1") - idle).abs() < 1.0, "back to idle");
    }

    #[test]
    fn a_flying_engine_relights_by_itself() {
        let mut s = gate();
        s.set("SIM ON GROUND", 0.0);
        s.set("AIRSPEED MACH", 0.5);
        s.set("PRESSURE ALTITUDE", 20000.0);
        s.set("AMBIENT TEMPERATURE", -25.0);
        s.set("AMBIENT PRESSURE", 465.0);
        s.set("FUELSYSTEM VALVE SWITCH:1", 1.0);
        s.set("XMLVAR_ENG_MODE_SEL", 2.0);
        s.set("TURB ENG IGNITION SWITCH EX1:1", 2.0);
        s.set("PNEU_ENG_1_STARTER_PRESSURIZED", 0.0);
        run(&mut s, 40.0, true);
        assert!(s.value("ENGINE_N2:1") > 8.0, "windmilling {}", s.value("ENGINE_N2:1"));
    }

    #[test]
    fn the_register_lists_every_source() {
        let report = register_report();
        assert!(report.contains("PROVISIONAL") && report.contains("FCOM") && report.contains("FlyByWire"));
        assert!(REGISTER.iter().any(|p| p.source == Source::Provisional));
    }
}
