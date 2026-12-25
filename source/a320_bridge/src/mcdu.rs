//! What the systems process does for the two MCDUs: the brightness keys, and the answer of the FWCs'
//! ground scanning. The pages themselves are FlyByWire's flight management system, in the display process.

use crate::{breakers, fwc, Store};

// ground scanning result, as bits
pub const FOUND_FWC: i32 = 1;
pub const FOUND_SDAC: i32 = 2;
pub const FOUND_ECP: i32 = 4;
pub const NO_RESPONSE: i32 = 8;

const BUS: [&str; 2] = ["ELEC_AC_ESS_SHED_BUS_IS_POWERED", "ELEC_AC_2_BUS_IS_POWERED"];

fn on(store: &Store, name: &str) -> bool {
    store.value(name) > 0.5
}

/// A key press, named as the cockpit model sends it: `A320_Neo_CDU_<1|2>_BTN_<key>`.
pub fn key(store: &mut Store, event: &str) {
    let Some(rest) = event.strip_prefix("A320_Neo_CDU_") else { return };
    let Some((unit, key)) = rest.split_once("_BTN_") else { return };
    let (n, side) = match unit {
        "1" => (1, "L"),
        "2" => (2, "R"),
        _ => return,
    };
    if on(store, BUS[n - 1]) && (n == 2 || breakers::closed(store, "B01")) && (key == "BRT" || key == "DIM") {
        let name = format!("MCDU_{side}_BRIGHTNESS");
        let step = if key == "BRT" { 0.1 } else { -0.1 };
        let level = ((store.value(&name) + step) * 10.0).round() / 10.0;
        store.set(&name, level.clamp(0.1, 1.0));
    }
}

/// What the tests find on ECAM-`n`: FWC n, SDAC n (both answer through that FWC) and the ECP.
fn scan(store: &Store, n: usize) -> i32 {
    let supplied = on(store, ["ELEC_AC_ESS_BUS_IS_POWERED", "ELEC_AC_2_BUS_IS_POWERED"][n - 1])
        && !on(store, &format!("TRAINER_FWC_{n}_CB_PULLED"));
    if !supplied || on(store, &format!("TRAINER_FWC_{n}_SELF_TEST")) {
        return NO_RESPONSE;
    }
    let mut found = 0;
    if on(store, &format!("TRAINER_FWC_{n}_FAILED")) {
        found |= FOUND_FWC;
    }
    if fwc::sdac_lost(store, n) {
        found |= FOUND_SDAC;
    }
    if on(store, "TRAINER_FWS_FAULT_ECP") {
        found |= FOUND_ECP;
    }
    found
}

pub fn update(store: &mut Store) {
    for n in 1..=2 {
        let unit = if store.value(&format!("TRAINER_MCDU_{n}_ECAM")) > 1.5 { 2 } else { 1 };
        let found = scan(store, unit);
        store.set(&format!("TRAINER_MCDU_{n}_RESULT"), found as f64);
    }
}
