//! The overhead circuit breaker panel, 49VU: every breaker of the 3D model, and what is lost behind an open one.
//!
//! `breakers.json` lists the 114 breakers with their supply, rating and sources. The state is one number per
//! row, one bit per column (`CB_49VU_<row>_TRIPPED_0`), the names FlyByWire's flight warning computer watches
//! for its C/B TRIPPED caution. What FlyByWire's own systems draw from the panel is cut in
//! `a320_systems/src/electrical/breakers.rs`; this file does the rest: engines, computers, displays and radios.
//!
//! A breaker is trip-free: while its circuit is shorted (`TRAINER_CB_FAULT_<id>`) it pops again right after it
//! is pushed in, as long as its bus is powered.

use crate::Store;
use std::sync::OnceLock;

#[derive(serde::Deserialize, Clone, Copy, PartialEq, Eq, Debug)]
#[allow(non_camel_case_types)]
pub enum Supply {
    AC_1,
    AC_ESS,
    AC_ESS_SHED,
    DC_ESS,
    DC_ESS_SHED,
    HOT_1,
}

impl Supply {
    fn bus(self) -> &'static str {
        match self {
            Supply::AC_1 => "ELEC_AC_1_BUS_IS_POWERED",
            Supply::AC_ESS => "ELEC_AC_ESS_BUS_IS_POWERED",
            Supply::AC_ESS_SHED => "ELEC_AC_ESS_SHED_BUS_IS_POWERED",
            Supply::DC_ESS => "ELEC_DC_ESS_BUS_IS_POWERED",
            Supply::DC_ESS_SHED => "ELEC_DC_ESS_SHED_BUS_IS_POWERED",
            Supply::HOT_1 => "ELEC_DC_HOT_1_BUS_IS_POWERED",
        }
    }
}

#[derive(serde::Deserialize)]
pub struct Breaker {
    pub id: String,
    pub node: String,
    pub row: String,
    pub column: u32,
    /// green cap: watched by the ECAM
    #[cfg_attr(not(test), allow(dead_code))]
    pub monitored: bool,
    /// none for the four positions without a label, which no source explains
    #[serde(deserialize_with = "supply")]
    pub supply: Option<Supply>,
}

fn supply<'de, D: serde::Deserializer<'de>>(d: D) -> Result<Option<Supply>, D::Error> {
    let text: String = serde::Deserialize::deserialize(d)?;
    if text.is_empty() {
        return Ok(None);
    }
    serde::Deserialize::deserialize(serde::de::value::StrDeserializer::new(&text)).map(Some)
}

pub fn list() -> &'static [Breaker] {
    static LIST: OnceLock<Vec<Breaker>> = OnceLock::new();
    LIST.get_or_init(|| serde_json::from_str(include_str!("../breakers.json")).expect("breaker list is valid"))
}

pub const ROWS: [&str; 9] = ["A", "B", "C", "D", "E", "F", "G", "H", "HA"];

/// Seconds a shorted circuit takes to open its breaker again (a trainer estimate; a hard short is quicker).
const RETRIP_S: f64 = 0.35;
/// How long a dead display unit stays dark before its picture moves, so that a power-up does not shuffle them.
const TRANSFER_S: f64 = 1.0;
/// A system page key held down shows its page on the lower ECAM screen for this long at most (FCOM DSC-31-05-60).
const PAGE_KEY_S: f64 = 180.0;

fn row_name(row: &str) -> String {
    format!("CB_49VU_{row}_TRIPPED_0")
}

fn split(id: &str) -> (&str, u32) {
    let row = id.trim_end_matches(|c: char| c.is_ascii_digit());
    (row, id[row.len()..].parse().expect("a breaker has a column"))
}

/// Whether a breaker is in, by its place on the panel ("B08").
pub fn closed(store: &Store, id: &str) -> bool {
    let (row, column) = split(id);
    (store.value(&row_name(row)) as u32 >> (column - 1)) & 1 == 0
}

fn supplied(store: &Store, b: &Breaker) -> bool {
    b.supply.is_some_and(|s| store.value(s.bus()) > 0.5)
}

/// Whether what lies behind a breaker has power: its bus is live and the breaker is in.
pub fn fed(store: &Store, id: &str) -> bool {
    let b = list().iter().find(|b| b.id == id).unwrap_or_else(|| panic!("no breaker {id}"));
    supplied(store, b) && closed(store, id)
}

/// Pushes a breaker in or lets it out.
pub fn set(store: &mut Store, id: &str, out: bool) {
    let (row, column) = split(id);
    let name = row_name(row);
    let now = store.value(&name) as u32;
    let bit = 1 << (column - 1);
    store.set(&name, (if out { now | bit } else { now & !bit }) as f64);
}

pub fn toggle(store: &mut Store, id: &str) {
    let out = closed(store, id);
    set(store, id, out);
}

pub fn init(store: &mut Store) {
    for row in ROWS {
        store.set(&row_name(row), 0.0);
    }
    store.set("TRAINER_CREW_OXY_VALVE", store.value("PUSH_OVHD_OXYGEN_CREW"));
    store.set("TRAINER_RAM_AIR_VALVE", store.value("AIRCOND_RAMAIR_TOGGLE"));
    derive(store, 0.0);
}

pub fn update(store: &mut Store, dt: f64) {
    // the first steps have passed: the ram air turbine may answer its buttons
    store.set("TRAINER_SYSTEMS_READY", 1.0);
    commands(store, dt);
    derive(store, dt);
}

/// What the instructor panel asks for: trip a breaker once, short its circuit, push everything in.
fn commands(store: &mut Store, dt: f64) {
    if store.value("TRAINER_CB_ALL_IN") > 0.5 {
        store.set("TRAINER_CB_ALL_IN", 0.0);
        for b in list() {
            store.set(&format!("TRAINER_CB_FAULT_{}", b.id), 0.0);
        }
        for row in ROWS {
            store.set(&row_name(row), 0.0);
        }
    }
    for b in list() {
        let trip = format!("TRAINER_CB_TRIP_{}", b.id);
        if store.value(&trip) > 0.5 {
            store.set(&trip, 0.0);
            // a trip needs current: nothing flows from a dead bus
            if supplied(store, b) {
                set(store, &b.id, true);
            }
        }
        let overload = format!("TRAINER_CB_OVERLOAD_{}", b.id);
        let shorted = store.value(&format!("TRAINER_CB_FAULT_{}", b.id)) > 0.5;
        if shorted && supplied(store, b) && closed(store, &b.id) {
            let t = store.value(&overload) + dt;
            store.set(&overload, t);
            if t >= RETRIP_S {
                set(store, &b.id, true);
                store.set(&overload, 0.0);
            }
        } else if store.value(&overload) != 0.0 {
            store.set(&overload, 0.0);
        }
    }
    // the instructor's FWC 1 breaker is F01 of this panel: whichever moved last wins
    let (button, seen) = (store.value("TRAINER_FWC_1_CB_PULLED"), store.value("TRAINER_FWC_1_CB_SEEN"));
    if button != seen {
        set(store, "F01", button > 0.5);
    }
    let out = !closed(store, "F01") as i32 as f64;
    store.set("TRAINER_FWC_1_CB_PULLED", out);
    store.set("TRAINER_FWC_1_CB_SEEN", out);
}

fn derive(store: &mut Store, dt: f64) {
    let on = |store: &Store, name: &str| store.value(name) > 0.5;
    let put = |store: &mut Store, name: &str, v: bool| store.set(name, v as i32 as f64);

    // the displays ask for an indexed variable, whose name keeps its prefix on their side
    let mut count = 0;
    for row in ROWS {
        let v = store.value(&row_name(row));
        count += (v as u32).count_ones();
        store.set(&format!("1:A32NX_{}", row_name(row)), v);
    }
    store.set("TRAINER_CB_OUT", count as f64);

    let ac_1 = on(store, "ELEC_AC_1_BUS_IS_POWERED");
    let ac_2 = on(store, "ELEC_AC_2_BUS_IS_POWERED");
    let ac_ess = on(store, "ELEC_AC_ESS_BUS_IS_POWERED");
    let dc_2 = on(store, "ELEC_DC_2_BUS_IS_POWERED");

    // ---- engines and fuel ----
    // igniter A is on AC ESS, or on the static inverter once that runs (FCOM DSC-70-80-30); igniter B is on AC BUS 1
    // for engine 1 and AC BUS 2 for engine 2 (PRO-ABN-ELEC, AC BUS 1 and AC BUS 2 FAULT)
    let v = !closed(store, "A03") || !(ac_ess || on(store, "ELEC_AC_STAT_INV_BUS_IS_POWERED"));
    put(store, "TRAINER_IGNITER_A_LOST", v);
    put(store, "TRAINER_ENG1_IGNITER_B_LOST", !ac_1);
    put(store, "TRAINER_ENG2_IGNITER_B_LOST", !ac_2);
    for (n, hp, lp) in [(1, "A01", "A08"), (2, "A02", "A09")] {
        let v = !fed(store, hp);
        put(store, &format!("TRAINER_ENG{n}_HP_VALVE_STUCK"), v);
        // two motors on each valve: the overhead panel feeds the first, DC BUS 2 the second (FCOM DSC-28-10-30)
        let v = !fed(store, lp) && !dc_2;
        put(store, &format!("TRAINER_ENG{n}_LP_VALVE_STUCK"), v);
    }
    // FCOM PRO-ABN-ELEC, DC ESS BUS FAULT: EIU 2 is lost with the bus, EIU 1 is not named
    let v = !closed(store, "A04");
    put(store, "TRAINER_ENG1_EIU_LOST", v);
    let v = !fed(store, "A05");
    put(store, "TRAINER_ENG2_EIU_LOST", v);
    if fed(store, "A12") || dc_2 {
        let v = on(store, "FUELSYSTEM VALVE SWITCH:3");
        put(store, "FUELSYSTEM VALVE OPEN:3", v);
    }

    // the wing tank pumps run while they are switched on and supplied: pumps 1 can be fed around AC BUS 1 (A14)
    for (pump, supply) in [(2, 1), (3, 1), (5, 2), (6, 2)] {
        let v = on(store, &format!("FUELSYSTEM PUMP SWITCH:{pump}"))
            && on(store, &format!("ELEC_VIRTUAL_FUEL_PUMP_{supply}_SUPPLY_BUS_IS_POWERED"));
        put(store, &format!("FUELSYSTEM PUMP ACTIVE:{pump}"), v);
    }

    // ---- flight management: the two computers behind the one flight plan ----
    let v = fed(store, "B02");
    put(store, "FM1_HEALTHY_DISCRETE", v);
    put(store, "FM2_HEALTHY_DISCRETE", dc_2);

    // ---- displays (FCOM DSC-31-05-50 and -60) ----
    // each screen by itself, dark for a moment before its picture moves elsewhere
    let dead = |store: &mut Store, name: &str, live: bool| -> bool {
        let timer = format!("TRAINER_DU_{name}_DARK_S");
        let t = if live { 0.0 } else { (store.value(&timer) + dt).min(10.0) };
        store.set(&timer, t);
        t >= TRANSFER_S
    };
    let pfd = fed(store, "E03");
    let nd = fed(store, "E01");
    let upper = fed(store, "E05");
    let pfd_dead = dead(store, "PFD_L", pfd);
    let upper_dead = dead(store, "ECAM_EWD", upper);
    // which picture each screen shows: 0 dark, 1 its own, 2 the PFD, 3 the E/WD, 4 the system page
    let xfr = store.value("ECAM_ND_XFR_SWITCHING_KNOB").round() as i32;
    // the switching supply lets the captain's ND take a picture that is not its own
    let nd_switches = fed(store, "E02");
    let nd_shows = match () {
        _ if !nd => 0,
        _ if pfd_dead && nd_switches => 2,
        _ if xfr == 0 && nd_switches => 4,
        _ => 1,
    };
    let held = store.value("TRAINER_ECAM_PAGE_KEY_S");
    let page_asked = held > 0.0 && held < PAGE_KEY_S;
    let lower_shows = match () {
        _ if !ac_2 => 0,
        _ if upper_dead && !page_asked => 3,
        _ => 4,
    };
    // with both ECAM screens dark, ECAM/ND XFR brings the E/WD to the ND, and a held key the system page
    let nd_shows = if nd_shows == 4 && upper_dead && !ac_2 && !page_asked { 3 } else { nd_shows };
    let nd_r_shows = if !ac_2 { 0 } else if xfr == 2 { 4 } else { 1 };
    store.set("TRAINER_DU_PFD_L", pfd as i32 as f64);
    store.set("TRAINER_DU_ND_L", nd_shows as f64);
    store.set("TRAINER_DU_ND_R", nd_r_shows as f64);
    store.set("TRAINER_DU_ECAM_EWD", upper as i32 as f64);
    store.set("TRAINER_DU_ECAM_SD", lower_shows as f64);
    // a picture is drawn while any screen shows it
    put(store, "TRAINER_FEED_PFD_L", pfd || nd_shows == 2);
    put(store, "TRAINER_FEED_ND_L", nd);
    // (a page key held down hides the E/WD for a while, but its computer goes on drawing it)
    // The same holds while the captain's ND is alive to take either picture: a switch does not start a self-test
    put(store, "TRAINER_FEED_EWD", upper || (upper_dead && ac_2) || nd);
    put(store, "TRAINER_FEED_SD", ac_2 || nd);
    // computer 1 draws the captain's screens and the upper ECAM one, computer 3 stands in when selected; the
    // lower ECAM screen is computer 2's. The parts played by E07 and E09 are the trainer's reading of their labels
    let dmc_1 = fed(store, "E11");
    let dmc_3 = ac_1 || fed(store, "E10");
    let to_3 = store.value("EIS_DMC_SWITCHING_KNOB").round() as i32 == 0;
    let switched = to_3 && fed(store, "E07") && fed(store, "E09");
    let source = if switched { dmc_3 } else { dmc_1 };
    put(store, "TRAINER_DMC_CAPT_LOST", ac_ess && !source);
    put(store, "TRAINER_DMC_EWD_LOST", ac_ess && !source && !(upper_dead && ac_2));

    for (name, id) in [
        ("ISIS", "F12"),
        ("CLOCK", "F11"),
        ("RMP_L", "G10"),
        ("MCDU_1", "B01"),
        ("FCU_1", "B05"),
        ("NAV_1", "G12"),
        ("DME_1", "G14"),
        ("ADF_1", "H14"),
        ("RAM_AIR", "D10"),
        ("BRAKE_GAUGE", "C10"),
        ("DOME_R", "H08"),
        ("SPEAKER_L", "F10"),
    ] {
        let v = fed(store, id);
        put(store, &format!("TRAINER_FEED_{name}"), v);
    }
    let v = fed(store, "G11");
    put(store, "TRAINER_FEED_ATC_1", v);
    // transponder 1 or 2 behind the one control panel
    let v = if store.value("TRANSPONDER_SYSTEM") > 0.5 { ac_2 } else { fed(store, "G11") };
    put(store, "TRAINER_FEED_ATC", v);
    // the FAIL light: the selected transponder is lost while the panel itself has power (FCOM DSC-34-SURV)
    let v = !v && (on(store, "ELEC_AC_ESS_SHED_BUS_IS_POWERED") || ac_2);
    put(store, "TRAINER_ATC_FAIL", v);

    // ---- the rest ----
    // ADIRU 1 falls back on the battery without its AC supply; ADR 1 shows its fault
    let selected = store.value("OVHD_ADIRS_IR_1_MODE_SELECTOR_KNOB") > 0.5;
    if selected && !fed(store, "F06") {
        put(store, "OVHD_ADIRS_ON_BAT_IS_ILLUMINATED", true);
    }
    // (FlyByWire has no fault of its own for this light)
    let reference = closed(store, "F07") && (ac_ess || on(store, "ELEC_AC_STAT_INV_BUS_IS_POWERED"));
    let v = selected && !reference && on(store, "OVHD_ADIRS_ADR_1_PB_IS_ON");
    put(store, "OVHD_ADIRS_ADR_1_PB_HAS_FAULT", v);
    if fed(store, "D10") {
        let v = store.value("AIRCOND_RAMAIR_TOGGLE");
        store.set("TRAINER_RAM_AIR_VALVE", v);
    }
    if fed(store, "HA01") {
        let v = store.value("PUSH_OVHD_OXYGEN_CREW");
        store.set("TRAINER_CREW_OXY_VALVE", v);
    }
}

/// What a lamp or a control asks of the buses, seen from behind the breaker that feeds its panel.
pub fn bus_behind(node: &str, name: &str) -> Option<&'static str> {
    match name {
        "ELEC_DC_ESS_BUS_IS_POWERED" if node.starts_with("PUSH_RADIOL_") => Some("TRAINER_FEED_RMP_L"),
        "ELEC_DC_ESS_BUS_IS_POWERED" if node == "LIGHTS_Overhead_R" => Some("TRAINER_FEED_DOME_R"),
        "ELEC_DC_ESS_BUS_IS_POWERED" if ["Press_Arc_L", "Press_Arc_R", "Accu_Press"].contains(&node) => Some("TRAINER_FEED_BRAKE_GAUGE"),
        "ELEC_AC_ESS_SHED_BUS_IS_POWERED" if node == "SCREEN_MCDUL" || node.starts_with("PUSH_MCDUL_") => Some("TRAINER_FEED_MCDU_1"),
        // FlyByWire lights the FCU's windows from DC ESS SHED; its first channel is on DC ESS (FCOM PRO-ABN-ELEC)
        "ELEC_DC_ESS_SHED_BUS_IS_POWERED" if node == "SCREEN_AUTOPILOT" => Some("TRAINER_FEED_FCU_1"),
        "ELEC_AC_ESS_SHED_BUS_IS_POWERED" if node.contains("_ATC_") && !node.contains("MCDU") && !node.contains("FAIL") => Some("TRAINER_FEED_ATC_1"),
        _ => None,
    }
}

/// The breaker without which none of an audio control panel's lamps light. Its lettering has another supply.
pub fn panel_breaker(node: &str, lettering: bool) -> Option<&'static str> {
    if lettering || node.ends_with("_EMIS") {
        return None;
    }
    if node.contains("_AUDIOL_") {
        Some("G06")
    } else if node.contains("_AUDIOR_") {
        Some("G07")
    } else {
        None
    }
}

/// The page keys of the ECAM control panel, for `TRAINER_ECAM_PAGE_KEY_S`. STS and ALL are wired straight to the
/// computers and work without the panel's own supply (E12); the others do not (FCOM DSC-31-30).
pub fn page_key(store: &Store, node: &str) -> bool {
    let Some(key) = node.strip_prefix("PUSH_ECAM_") else { return false };
    let panel = fed(store, "E12") && store.value("TRAINER_FWS_FAULT_ECP") < 0.5;
    match key {
        "STS" | "ALL" => true,
        "ENG" | "BLEED" | "APU" | "HYD" | "ELEC" | "COND" | "PRESS" | "FUEL" | "FTCL" | "DOOR" | "WHEEL" => panel,
        _ => false,
    }
}
