//! Thrust: FlyByWire's N1 limits, the thrust lever to N1 map, reverse thrust and the thrust the engines make.
//!
//! Scope: a parked aircraft. Airspeed and height stay at zero; nothing moves it.
//!
//! * Limits: FlyByWire `ThrustLimits_A32NX.hpp` and `EngineControlA32NX::updateThrustLimits` (GPLv3).
//! * Lever to N1, FLEX arming and the rating shown: FlyByWire `FadecComputer.cpp`.
//! * Reverse: FlyByWire's own reverser hydraulics move the sleeves (`REVERSER_n_POSITION`). The FADEC holds
//!   reverse idle until they are deployed (FCOM DSC-70-70).

use crate::engine_model::{Param, Source};
use crate::Store;

/// Rated static thrust at sea level (FlyByWire `engines.cfg`, the LEAP-1A26 of the A320-251N).
const RATED_THRUST_LBF: f64 = 27120.0;
/// Largest reverse N1 as a share of the take-off limit (FlyByWire `THRUST_LIMIT_REVERSE_PERCENTAGE_TOGA`).
const REVERSE_SHARE_OF_TOGA: f64 = 0.813;
/// Reverse idle sits this much N1 above forward idle (FlyByWire `FadecComputer`).
const REVERSE_IDLE_ABOVE_IDLE: f64 = 1.0;
/// Idle protection on a reverser that should be deployed: idle at or below the first position, the lever's demand
/// from the second (FCOM DSC-70-70, protection).
const DEPLOY_IDLE_AT: f64 = 0.78;
const DEPLOY_FULL_AT: f64 = 0.90;
/// The same for a reverser that should be stowed: demand starts to fall at the first, idle from the second.
const STOWED_FULL_AT: f64 = 0.10;
const STOWED_IDLE_AT: f64 = 0.15;
/// FLEX to CLB: wait, then raise the climb limit at this rate (FlyByWire `updateThrustLimits`).
const FLEX_TRANSITION_WAIT_S: f64 = 10.0;
const FLEX_TRANSITION_RATE: f64 = 0.2;

pub const REGISTER: &[Param] = &[
    Param { id: "THRUST_LIMIT_TABLES", unit: "table", value: 0.0, source: Source::Fbw, reference: "ThrustLimits_A32NX: TO, GA, CLB, MCT, FLEX and bleed corrections" },
    Param { id: "THRUST_LEVER_TO_N1", unit: "table", value: 0.0, source: Source::Fbw, reference: "FadecComputer: 0 idle, 25 CLB, 35 FLX/MCT, 45 TOGA, -6 reverse idle, -20 max reverse" },
    Param { id: "RATED_THRUST_LBF", unit: "lbf", value: RATED_THRUST_LBF, source: Source::Fbw, reference: "engines.cfg static_thrust; engine rating of this airframe unverified" },
    Param { id: "STATIC_THRUST_CURVE", unit: "table", value: 0.0, source: Source::Fbw, reference: "engines.cfg n1_and_mach_on_thrust_table, Mach 0 column (flight simulator data, not CFM)" },
    Param { id: "THRUST_PRESSURE_SCALING", unit: "table", value: 0.0, source: Source::Provisional, reference: "trainer assumption: thrust in proportion to air pressure" },
    Param { id: "REVERSE_SHARE_OF_TOGA", unit: "ratio", value: REVERSE_SHARE_OF_TOGA, source: Source::Fbw, reference: "THRUST_LIMIT_REVERSE_PERCENTAGE_TOGA" },
    Param { id: "REVERSE_IDLE_ABOVE_IDLE", unit: "% N1", value: REVERSE_IDLE_ABOVE_IDLE, source: Source::Fbw, reference: "FadecComputer; FCOM DSC-70-20: slightly above forward idle" },
    Param { id: "REVERSER_DEPLOY_IDLE_AT", unit: "ratio", value: DEPLOY_IDLE_AT, source: Source::Provisional, reference: "FCOM DSC-70-70 (CFM56/PW text); not confirmed for LEAP-1A" },
    Param { id: "REVERSER_DEPLOY_FULL_AT", unit: "ratio", value: DEPLOY_FULL_AT, source: Source::Provisional, reference: "FCOM DSC-70-70 (CFM56/PW text); not confirmed for LEAP-1A" },
    Param { id: "REVERSER_STOWED_FULL_AT", unit: "ratio", value: STOWED_FULL_AT, source: Source::Provisional, reference: "FCOM DSC-70-70 (CFM56/PW text); not confirmed for LEAP-1A" },
    Param { id: "REVERSER_STOWED_IDLE_AT", unit: "ratio", value: STOWED_IDLE_AT, source: Source::Provisional, reference: "FCOM DSC-70-70 (CFM56/PW text); not confirmed for LEAP-1A" },
    Param { id: "FLEX_TRANSITION_WAIT_S", unit: "s", value: FLEX_TRANSITION_WAIT_S, source: Source::Fbw, reference: "EngineControlA32NX" },
    Param { id: "FLEX_TRANSITION_RATE", unit: "% N1/s", value: FLEX_TRANSITION_RATE, source: Source::Fbw, reference: "EngineControlA32NX" },
];

/// FlyByWire's limit table: altitude ft, corner point degC, limit point degC, CN1 flat, CN1 at the limit point,
/// CN1 at 100 degC (FLEX). Rows 0-20 take-off, 21-41 go-around, 42-58 climb, 59-71 maximum continuous.
const LIMITS: [[f64; 6]; 72] = [
    [-2000.0, 48.0, 55.0, 81.351, 79.37, 61.535],
    [-1000.0, 46.0, 55.0, 82.605, 80.12, 62.105],
    [0.0, 44.0, 55.0, 83.832, 80.776, 62.655],
    [500.0, 42.0, 52.0, 84.21, 81.618, 62.655],
    [1000.0, 42.0, 52.0, 84.579, 81.712, 62.655],
    [2000.0, 40.0, 50.0, 85.594, 82.72, 62.655],
    [3000.0, 36.0, 48.0, 86.657, 83.167, 61.96],
    [4000.0, 32.0, 46.0, 87.452, 83.332, 61.206],
    [5000.0, 29.0, 44.0, 88.833, 84.166, 61.206],
    [6000.0, 25.0, 42.0, 90.232, 84.815, 61.206],
    [7000.0, 21.0, 40.0, 91.711, 85.565, 61.258],
    [8000.0, 17.0, 38.0, 93.247, 86.225, 61.777],
    [9000.0, 15.0, 36.0, 94.031, 86.889, 60.968],
    [10000.0, 13.0, 34.0, 94.957, 88.044, 60.935],
    [11000.0, 12.0, 32.0, 95.295, 88.526, 59.955],
    [12000.0, 11.0, 30.0, 95.568, 88.818, 58.677],
    [13000.0, 10.0, 28.0, 95.355, 88.819, 59.323],
    [14000.0, 10.0, 26.0, 95.372, 89.311, 59.965],
    [15000.0, 8.0, 24.0, 95.686, 89.907, 58.723],
    [16000.0, 5.0, 22.0, 96.16, 89.816, 57.189],
    [16600.0, 5.0, 22.0, 96.56, 89.816, 57.189],
    [-2000.0, 47.751, 54.681, 84.117, 81.901, 63.498],
    [-1000.0, 45.771, 54.681, 85.255, 82.461, 63.92],
    [0.0, 43.791, 54.681, 86.411, 83.021, 64.397],
    [500.0, 42.801, 52.701, 86.978, 83.74, 64.401],
    [1000.0, 41.811, 52.701, 87.568, 83.928, 64.525],
    [2000.0, 38.841, 50.721, 88.753, 84.935, 64.489],
    [3000.0, 36.861, 48.741, 89.93, 85.29, 63.364],
    [4000.0, 32.901, 46.761, 91.004, 85.836, 62.875],
    [5000.0, 28.941, 44.781, 92.198, 86.293, 62.614],
    [6000.0, 24.981, 42.801, 93.253, 86.563, 62.29],
    [7000.0, 21.022, 40.821, 94.273, 86.835, 61.952],
    [8000.0, 17.062, 38.841, 94.919, 87.301, 62.714],
    [9000.0, 15.082, 36.861, 95.365, 87.676, 61.692],
    [10000.0, 13.102, 34.881, 95.914, 88.15, 60.906],
    [11000.0, 12.112, 32.901, 96.392, 88.627, 59.77],
    [12000.0, 11.122, 30.921, 96.64, 89.206, 58.933],
    [13000.0, 10.132, 28.941, 96.516, 89.789, 60.503],
    [14000.0, 9.142, 26.961, 96.516, 90.475, 62.072],
    [15000.0, 9.142, 24.981, 96.623, 90.677, 59.333],
    [16000.0, 7.162, 23.001, 96.845, 90.783, 58.045],
    [16600.0, 5.182, 21.022, 97.366, 91.384, 58.642],
    [-2000.0, 30.8, 56.87, 80.28, 72.0, 0.0],
    [2000.0, 20.99, 48.157, 82.58, 74.159, 0.0],
    [5000.0, 16.139, 43.216, 84.642, 75.737, 0.0],
    [8000.0, 7.342, 38.17, 86.835, 77.338, 0.0],
    [10000.0, 4.051, 34.518, 88.183, 77.999, 0.0],
    [10000.1, 4.051, 34.518, 87.453, 77.353, 0.0],
    [12000.0, 0.76, 30.865, 88.303, 78.66, 0.0],
    [15000.0, -4.859, 25.039, 89.748, 79.816, 0.0],
    [17000.0, -9.934, 19.813, 90.668, 80.895, 0.0],
    [20000.0, -15.822, 13.676, 92.106, 81.894, 0.0],
    [24000.0, -22.75, 6.371, 93.651, 82.716, 0.0],
    [27000.0, -29.105, -0.304, 93.838, 83.26, 0.0],
    [29314.0, -32.049, -3.377, 93.502, 82.962, 0.0],
    [31000.0, -34.98, -6.452, 95.392, 84.11, 0.0],
    [35000.0, -45.679, -17.15, 96.104, 85.248, 0.0],
    [39000.0, -45.679, -17.15, 96.205, 84.346, 0.0],
    [41500.0, -45.679, -17.15, 95.676, 83.745, 0.0],
    [-1000.0, 26.995, 54.356, 82.465, 74.086, 0.0],
    [3000.0, 18.17, 45.437, 86.271, 77.802, 0.0],
    [7000.0, 9.23, 40.266, 89.128, 79.604, 0.0],
    [11000.0, 4.019, 31.046, 92.194, 82.712, 0.0],
    [15000.0, -5.226, 21.649, 95.954, 85.622, 0.0],
    [17000.0, -9.913, 20.702, 97.52, 85.816, 0.0],
    [20000.0, -15.129, 15.321, 99.263, 86.77, 0.0],
    [22000.0, -19.947, 10.382, 98.977, 86.661, 0.0],
    [25000.0, -25.397, 4.731, 98.44, 85.765, 0.0],
    [27000.0, -30.369, -0.391, 97.279, 85.556, 0.0],
    [31000.0, -36.806, -7.165, 98.674, 86.65, 0.0],
    [35000.0, -43.628, -14.384, 98.386, 85.747, 0.0],
    [39000.0, -47.286, -18.508, 97.278, 85.545, 0.0],
];

/// Share of rated static thrust against corrected N1 at Mach 0 (FlyByWire `engines.cfg`).
const STATIC_THRUST: [(f64, f64); 20] = [
    (0.0, 0.0), (20.0, 0.091741), (25.0, 0.142810), (30.0, 0.189837), (35.0, 0.262207), (40.0, 0.330230),
    (45.0, 0.393293), (50.0, 0.452337), (55.0, 0.509468), (60.0, 0.594614), (65.0, 0.660035), (70.0, 0.733601),
    (75.0, 0.818693), (80.0, 0.910344), (85.0, 1.025165), (90.0, 1.157049), (95.0, 1.281333), (100.0, 1.357935),
    (105.0, 1.378826), (110.0, 1.392754),
];

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Rating {
    TakeOff = 0,
    GoAround = 1,
    Climb = 2,
    MaxContinuous = 3,
}

/// The air around the aircraft.
#[derive(Clone, Copy)]
pub struct Air {
    pub temp_c: f64,
    pub hpa: f64,
    pub pressure_alt_ft: f64,
    pub mach: f64,
}

/// Engine bleed that lowers the limits.
#[derive(Clone, Copy, Default)]
pub struct Bleed {
    pub packs: bool,
    pub nacelle_anti_ice: bool,
    pub wing_anti_ice: bool,
}

fn line(x: f64, x0: f64, x1: f64, y0: f64, y1: f64) -> f64 {
    if (x1 - x0).abs() < 1e-12 {
        y0
    } else {
        y0 + (x - x0) * (y1 - y0) / (x1 - x0)
    }
}

fn theta2(mach: f64, temp_c: f64) -> f64 {
    (273.15 + temp_c) / 288.15 * (1.0 + 0.2 * mach * mach)
}

fn cas_to_mach(cas: f64, hpa: f64) -> f64 {
    let delta = hpa / 1013.0;
    (5.0 * ((cas * cas / 2188648.141 + 1.0).powf(3.5) / delta - 1.0 / delta + 1.0).powf(0.285714286) - 5.0).sqrt()
}

fn bleed_correction(rating: Rating, altitude: f64, oat: f64, cp: f64, lp: f64, flex: f64, bleed: Bleed) -> f64 {
    let on = |b: bool| b as i32 as f64;
    let take_off = matches!(rating, Rating::TakeOff | Rating::GoAround);
    let (packs, nai, wai) = if flex > lp && take_off {
        (-0.6, -0.7, -0.7)
    } else {
        match (rating, altitude < 8000.0, oat < cp) {
            (Rating::TakeOff, true, true) => (-0.4, -0.6, -0.7),
            (Rating::TakeOff, true, false) => (-0.5, -0.6, -0.7),
            (Rating::TakeOff, false, true) => (-0.6, -0.8, -0.8),
            (Rating::TakeOff, false, false) => (-0.7, -0.8, -0.8),
            (Rating::GoAround, true, _) => (-0.4, -0.6, -0.6),
            (Rating::GoAround, false, _) => (-0.6, -0.7, -0.8),
            (Rating::Climb, true, false) => (-0.2, -0.8, -0.4),
            (Rating::Climb, false, false) => (-0.3, -0.8, -0.4),
            (Rating::MaxContinuous, _, false) => (-0.6, -0.9, -1.2),
            // FlyByWire's table has no entry for climb or MCT below the corner point: no correction
            _ => (0.0, 0.0, 0.0),
        }
    };
    on(bleed.packs) * packs + on(bleed.nacelle_anti_ice) * nai + on(bleed.wing_anti_ice) * wai
}

/// The N1 limit of one rating. `flex` is the flexible temperature, or 0 for none.
pub fn limit_n1(rating: Rating, air: Air, flex: f64, bleed: Bleed) -> f64 {
    let (first, last) = match rating {
        Rating::TakeOff => (0, 20),
        Rating::GoAround => (21, 41),
        Rating::Climb => (42, 58),
        Rating::MaxContinuous => (59, 71),
    };
    let altitude = match rating {
        Rating::TakeOff | Rating::GoAround => air.pressure_alt_ft.min(16600.0),
        _ => air.pressure_alt_ft,
    };
    let mach = match rating {
        Rating::TakeOff => 0.0,
        Rating::GoAround => 0.225,
        Rating::Climb if altitude <= 10000.0 => cas_to_mach(250.0, air.hpa),
        Rating::Climb => cas_to_mach(300.0, air.hpa).min(0.78),
        Rating::MaxContinuous => cas_to_mach(230.0, air.hpa),
    };
    let (lo, hi) = if altitude <= LIMITS[first][0] {
        (first, first)
    } else if altitude >= LIMITS[last][0] {
        (last, last)
    } else {
        let mut i = first;
        while altitude >= LIMITS[i][0] {
            i += 1;
        }
        (i - 1, i)
    };
    let at = |k: usize| line(altitude, LIMITS[lo][0], LIMITS[hi][0], LIMITS[lo][k], LIMITS[hi][k]);
    let (cp, lp, flat, last_cn1, flex_cn1) = (at(1), at(2), at(3), at(4), at(5));
    let sloped = |t: f64| line(t, cp, lp, flat, last_cn1);
    let flexing = flex > 0.0 && matches!(rating, Rating::TakeOff | Rating::GoAround);
    let cn1 = if flexing {
        if flex <= cp {
            flat
        } else if flex > lp {
            line(flex, lp, 100.0, last_cn1, flex_cn1)
        } else {
            sloped(flex)
        }
    } else if air.temp_c <= cp {
        flat
    } else {
        sloped(air.temp_c)
    };
    cn1 * theta2(mach, air.temp_c).sqrt() + bleed_correction(rating, altitude, air.temp_c, cp, lp, flex, bleed)
}

#[derive(Clone, Copy, Debug)]
pub struct Limits {
    pub idle: f64,
    pub climb: f64,
    pub mct: f64,
    pub flex: f64,
    pub toga: f64,
    pub reverse: f64,
}

/// All limits for this instant. FlyByWire carries a little state between steps (the latched FLEX temperature and
/// the FLEX to CLB transition), kept in the store.
fn limits(store: &mut Store, air: Air, bleed: Bleed, idle: f64, dt: f64) -> Limits {
    // FlyByWire's thrust limit type: 1 CLB, 2 MCT, 3 FLX, 4 TOGA, 5 reverse
    let kind = store.value("AUTOTHRUST_THRUST_LIMIT_TYPE").round() as i32;
    let previous = store.value("TRAINER_THR_PREVIOUS_TYPE").round() as i32;
    let mut transition = store.value("TRAINER_THR_TRANSITION") > 0.5;
    let mut flex_was = store.value("TRAINER_THR_FLEX_WAS_ACTIVE") > 0.5;
    let mut since = store.value("TRAINER_THR_TRANSITION_S");
    if !transition && kind != 3 {
        store.set("TRAINER_THR_FLEX_TEMP", store.value("AIRLINER_TO_FLEX_TEMP"));
    }
    let flex_temp = store.value("TRAINER_THR_FLEX_TEMP");

    let to = limit_n1(Rating::TakeOff, air, 0.0, bleed);
    let ga = limit_n1(Rating::GoAround, air, 0.0, bleed);
    let (flex_to, flex_ga) = if flex_temp > 0.0 {
        (limit_n1(Rating::TakeOff, air, flex_temp, bleed), limit_n1(Rating::GoAround, air, flex_temp, bleed))
    } else {
        (0.0, 0.0)
    };
    let mut climb = limit_n1(Rating::Climb, air, 0.0, bleed);
    let mut mct = limit_n1(Rating::MaxContinuous, air, 0.0, bleed);
    let low_mach = ((air.mach - 0.04) / 0.04).clamp(0.0, 1.0);
    let mut toga = to + (ga - to) * low_mach;
    let flex = flex_to + (flex_ga - flex_to) * low_mach;

    if previous != 3 && kind == 3 {
        flex_was = true;
    } else if kind == 4 {
        flex_was = false;
    }
    if flex_was && !transition && kind == 1 {
        transition = true;
        since = 0.0;
    } else if !flex_was {
        transition = false;
        since = 0.0;
    }
    let mut raise = 0.0;
    if transition {
        since += dt;
        let t = (since - FLEX_TRANSITION_WAIT_S).max(0.0);
        if t > 0.0 && climb > flex {
            raise = (climb - flex).min(t * FLEX_TRANSITION_RATE);
        }
        if flex + raise >= climb {
            flex_was = false;
            transition = false;
        }
    }
    if flex_was {
        climb = climb.min(flex) + raise;
    }
    store.set("TRAINER_THR_PREVIOUS_TYPE", kind as f64);
    store.set("TRAINER_THR_TRANSITION", transition as i32 as f64);
    store.set("TRAINER_THR_FLEX_WAS_ACTIVE", flex_was as i32 as f64);
    store.set("TRAINER_THR_TRANSITION_S", since);

    let mach_factor = ((air.mach - 0.37) / 0.05).clamp(0.0, 1.0);
    let alt_low = ((air.pressure_alt_ft - 16600.0) / 500.0).clamp(0.0, 1.0);
    let alt_high = ((air.pressure_alt_ft - 25000.0) / 500.0).clamp(0.0, 1.0);
    if air.pressure_alt_ft >= 25000.0 {
        mct = climb.max(mct + (climb - mct) * alt_high);
        toga = mct;
    } else if mct > toga {
        mct = toga + (mct - toga) * (alt_low + mach_factor).min(1.0);
        toga = mct;
    } else {
        toga += (mct - toga) * (alt_low + mach_factor).min(1.0);
    }
    Limits { idle, climb, mct, flex, toga, reverse: toga * REVERSE_SHARE_OF_TOGA }
}

/// The N1 a thrust lever angle asks for (negative angles are the reverse range).
pub fn n1_for_lever(tla: f64, flex_armed: bool, l: &Limits) -> f64 {
    let detent35 = if flex_armed { l.flex } else { l.mct };
    if tla >= 0.0 {
        let t = tla.min(45.0);
        if t <= 25.0 {
            line(t, 0.0, 25.0, l.idle, l.climb)
        } else if t <= 35.0 {
            line(t, 25.0, 35.0, l.climb, detent35)
        } else {
            line(t, 35.0, 45.0, detent35, l.toga)
        }
    } else {
        let t = tla.abs().clamp(6.0, 20.0);
        line(t, 6.0, 20.0, l.idle + REVERSE_IDLE_ABOVE_IDLE, l.reverse)
    }
}

/// The rating shown on the engine and warning display for a lever angle: FlyByWire's type number and its limit.
fn rating_shown(tla: f64, on_ground: bool, running: bool, flex_armed: bool, l: &Limits) -> (i32, f64) {
    if tla < 0.0 && on_ground {
        return (5, l.reverse);
    }
    if on_ground && running {
        return if flex_armed && tla <= 35.0 { (3, l.flex) } else { (4, l.toga) };
    }
    if tla > 35.0 {
        (4, l.toga)
    } else if tla > 25.0 {
        if flex_armed {
            (3, l.flex)
        } else {
            (2, l.mct)
        }
    } else {
        (1, l.climb)
    }
}

/// What the FADEC asks each engine for, once the reverser has had its say.
fn with_reverser(tla: f64, on_ground: bool, position: f64, lever_n1: f64, l: &Limits) -> f64 {
    if tla < 0.0 && on_ground {
        let reverse_idle = l.idle + REVERSE_IDLE_ABOVE_IDLE;
        let k = ((position - DEPLOY_IDLE_AT) / (DEPLOY_FULL_AT - DEPLOY_IDLE_AT)).clamp(0.0, 1.0);
        reverse_idle + (lever_n1 - reverse_idle) * k
    } else {
        let k = ((position - STOWED_FULL_AT) / (STOWED_IDLE_AT - STOWED_FULL_AT)).clamp(0.0, 1.0);
        lever_n1 + (l.idle - lever_n1) * k
    }
}

/// Computes the limits, publishes what the displays read and returns the N1 each engine is to hold.
pub fn update(store: &mut Store, dt: f64, air: Air, idle_n1: f64, running: [bool; 2]) -> [f64; 2] {
    let on = |store: &Store, name: &str| store.value(name) > 0.5;
    let bleed = Bleed {
        packs: on(store, "COND_PACK_FLOW_VALVE_1_IS_OPEN") || on(store, "COND_PACK_FLOW_VALVE_2_IS_OPEN"),
        nacelle_anti_ice: on(store, "BUTTON_OVHD_ANTI_ICE_ENG_1_POSITION") || on(store, "BUTTON_OVHD_ANTI_ICE_ENG_2_POSITION"),
        wing_anti_ice: on(store, "PNEU_WING_ANTI_ICE_SYSTEM_ON"),
    };
    let l = limits(store, air, bleed, idle_n1, dt);
    let on_ground = on(store, "SIM ON GROUND");
    // FLEX counts when the temperature entered on the MCDU is above the total air temperature
    let flex_temp = store.value("AIRLINER_TO_FLEX_TEMP");
    let flex_armed = on_ground && flex_temp > store.value("TOTAL AIR TEMPERATURE") && flex_temp > 0.0;

    let mut target = [idle_n1; 2];
    for (i, goal) in target.iter_mut().enumerate() {
        let n = i + 1;
        let tla = store.value(&format!("AUTOTHRUST_TLA:{n}"));
        let lever_n1 = n1_for_lever(if on_ground { tla } else { tla.max(0.0) }, flex_armed, &l);
        let position = store.value(&format!("REVERSER_{n}_POSITION"));
        *goal = with_reverser(tla, on_ground, position, lever_n1, &l);
        store.set(&format!("AUTOTHRUST_TLA_N1:{n}"), lever_n1);
        store.set(&format!("AUTOTHRUST_N1_COMMANDED:{n}"), lever_n1);
        store.set(&format!("AUTOTHRUST_REVERSE:{n}"), (tla < 0.0 && on_ground) as i32 as f64);
        store.set(&format!("TURB ENG REVERSE NOZZLE PERCENT:{n}"), position * 100.0);
    }
    let (kind, limit) = rating_shown(store.value("AUTOTHRUST_TLA:1"), on_ground, running[0], flex_armed, &l);
    for (name, v) in [
        ("AUTOTHRUST_THRUST_LIMIT_TYPE", kind as f64),
        ("AUTOTHRUST_THRUST_LIMIT", limit),
        ("AUTOTHRUST_THRUST_LIMIT_IDLE", l.idle),
        ("AUTOTHRUST_THRUST_LIMIT_CLB", l.climb),
        ("AUTOTHRUST_THRUST_LIMIT_MCT", l.mct),
        ("AUTOTHRUST_THRUST_LIMIT_FLX", l.flex),
        ("AUTOTHRUST_THRUST_LIMIT_TOGA", l.toga),
        ("AUTOTHRUST_THRUST_LIMIT_REV", l.reverse),
    ] {
        store.set(name, v);
    }
    // the slats the aircraft's own computers move, for the spool sounds
    store.set("LEADING EDGE FLAPS LEFT PERCENT", store.value("LEFT_SLATS_POSITION_PERCENT"));
    target
}

/// Net static thrust of a burning engine in pounds, for `TURB ENG JET THRUST`.
pub fn jet_thrust_lbf(n1: f64, lit: bool, air: Air) -> f64 {
    if !lit {
        return 0.0;
    }
    let cn1 = (n1 / theta2(0.0, air.temp_c).sqrt()).clamp(0.0, 110.0);
    let mut i = 1;
    while i < STATIC_THRUST.len() - 1 && STATIC_THRUST[i].0 < cn1 {
        i += 1;
    }
    let (a, b) = (STATIC_THRUST[i - 1], STATIC_THRUST[i]);
    line(cn1, a.0, b.0, a.1, b.1) * RATED_THRUST_LBF * air.hpa / 1013.25
}

#[cfg(test)]
mod tests {
    use super::*;

    const GATE: Air = Air { temp_c: 12.0, hpa: 968.5, pressure_alt_ft: 1273.0, mach: 0.0 };
    const PACKS: Bleed = Bleed { packs: true, nacelle_anti_ice: false, wing_anti_ice: false };

    fn close(a: f64, b: f64, tol: f64) {
        assert!((a - b).abs() <= tol, "{a} is not within {tol} of {b}");
    }

    #[test]
    fn the_limits_match_flybywires_table_rows() {
        // sea level, cold day: flat rating, CN1 83.832 times the temperature ratio, less 0.4 for the packs
        let air = Air { temp_c: 15.0, hpa: 1013.0, pressure_alt_ft: 0.0, mach: 0.0 };
        close(limit_n1(Rating::TakeOff, air, 0.0, PACKS), 83.832 - 0.4, 1e-6);
        close(limit_n1(Rating::TakeOff, air, 0.0, Bleed::default()), 83.832, 1e-6);
        // a FLEX temperature of 100 degC reaches the table's last column
        close(limit_n1(Rating::TakeOff, air, 100.0, Bleed::default()), 62.655, 1e-6);
    }

    #[test]
    fn the_gate_limits_are_in_order() {
        let to = limit_n1(Rating::TakeOff, GATE, 0.0, PACKS);
        let flex = limit_n1(Rating::TakeOff, GATE, 55.0, PACKS);
        let climb = limit_n1(Rating::Climb, GATE, 0.0, PACKS);
        println!("gate: TOGA {to:.2} FLX55 {flex:.2} CLB {climb:.2}");
        close(to, 84.0, 0.3);
        close(flex, 79.6, 0.3);
        assert!(climb < to && climb > 75.0);
    }

    #[test]
    fn the_lever_map_hits_every_detent() {
        let l = Limits { idle: 19.5, climb: 82.0, mct: 83.0, flex: 79.0, toga: 84.0, reverse: 68.0 };
        for (tla, flex, n1) in [(0.0, false, 19.5), (25.0, false, 82.0), (35.0, false, 83.0), (35.0, true, 79.0), (45.0, false, 84.0), (-6.0, false, 20.5), (-20.0, false, 68.0)] {
            close(n1_for_lever(tla, flex, &l), n1, 1e-9);
        }
    }

    #[test]
    fn reverse_holds_idle_until_the_sleeves_are_out() {
        let l = Limits { idle: 19.5, climb: 82.0, mct: 83.0, flex: 0.0, toga: 84.0, reverse: 68.0 };
        close(with_reverser(-20.0, true, 0.0, 68.0, &l), 20.5, 1e-9);
        close(with_reverser(-20.0, true, 1.0, 68.0, &l), 68.0, 1e-9);
        close(with_reverser(45.0, true, 0.0, 84.0, &l), 84.0, 1e-9);
        close(with_reverser(45.0, true, 0.5, 84.0, &l), 19.5, 1e-9);
    }

    #[test]
    fn static_thrust_at_take_off_is_near_the_rating() {
        let lbf = jet_thrust_lbf(limit_n1(Rating::TakeOff, GATE, 0.0, PACKS), true, GATE);
        println!("take-off thrust at the gate: {lbf:.0} lbf");
        assert!((24000.0..28000.0).contains(&lbf));
        assert_eq!(jet_thrust_lbf(80.0, false, GATE), 0.0);
    }
}
