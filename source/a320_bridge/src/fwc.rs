//! The flight warning system as far as a parked aircraft needs it: two flight warning computers (FWC),
//! the two system data acquisition concentrators (SDAC) and the ECAM control panel (ECP), with the
//! FWCs' built-in test equipment (BITE).
//!
//! Power-up test: after its supply has been off for more than 1 s, and with the aircraft on the ground,
//! an FWC tests itself for 50 s before it takes any part. A shorter break is ridden through.
//! In-operation test: an FWC that passed keeps checking itself, the other FWC and the SDACs. A fault in
//! itself fails it at once, and it stays failed until its supply has been cut for more than 1 s.
//!
//! Sources: FCOM DSC-31-05-30 (architecture, attention getters), PRO-ABN-ELEC (bus supplies),
//! PRO-ABN-FWS (messages), PRO-ABN-RESET (wait 50 s); public fault verification guides (1 s, 50 s,
//! on ground). Faults exist only when the instructor panel injects them.

use crate::{breakers, Store};

pub const SELF_TEST_SECONDS: f64 = 50.0;
const HOLD_UP_SECONDS: f64 = 1.0;
/// Time after power returns before the landing gear computers' ground signal is read.
const GROUND_SIGNAL_SECONDS: f64 = 1.0;
/// FWC 1 and SDAC 1 are lost with the AC essential bus, FWC 2 and SDAC 2 with AC bus 2.
const BUS: [&str; 2] = ["ELEC_AC_ESS_BUS_IS_POWERED", "ELEC_AC_2_BUS_IS_POWERED"];

pub fn on_ground(store: &Store) -> bool {
    (1..=2).any(|n| store.value(&format!("LGCIU_{n}_LEFT_GEAR_COMPRESSED")) > 0.5)
}

pub fn update(store: &mut Store, dt: f64) {
    let ground = on_ground(store);
    let mut healthy = [false; 2];
    let mut testing = [false; 2];
    let mut remaining: f64 = 0.0;
    for (i, bus) in BUS.iter().enumerate() {
        let n = i + 1;
        let name = |what: &str| format!("TRAINER_FWC_{n}_{what}");
        // FWC 1 is behind breaker F01 of the overhead panel, FWC 2 behind Q07 of the rear one (the instructor's)
        let closed = if n == 1 { breakers::closed(store, "F01") } else { store.value(&name("CB_PULLED")) < 0.5 };
        let powered = store.value(bus) > 0.5 && closed;
        let fault = store.value(&format!("TRAINER_FWS_FAULT_FWC_{n}")) > 0.5;
        let mut ran = store.value(&name("RUN_S"));
        let mut off = store.value(&name("OFF_S"));
        let mut passed = store.value(&name("PASSED")) > 0.5;
        let mut failed = store.value(&name("FAILED")) > 0.5;
        if powered {
            off = 0.0;
            if passed && fault {
                // in-operation test
                (passed, failed) = (false, true);
            } else if !passed && !failed {
                // power-up test
                ran += dt;
                if ran >= GROUND_SIGNAL_SECONDS && !ground {
                    passed = true;
                } else if ran >= SELF_TEST_SECONDS - 1e-6 {
                    (passed, failed) = (!fault, fault);
                }
            }
        } else {
            off += dt;
            // a test cannot pause: any break in it starts it again once the break is long enough
            if off > HOLD_UP_SECONDS {
                (ran, passed, failed) = (0.0, false, false);
            }
        }
        healthy[i] = passed;
        testing[i] = powered && !passed && !failed;
        if testing[i] {
            remaining = remaining.max(SELF_TEST_SECONDS - ran);
        }
        for (what, v) in [
            ("RUN_S", ran),
            ("OFF_S", off),
            ("PASSED", passed as i32 as f64),
            ("FAILED", failed as i32 as f64),
            ("SELF_TEST", testing[i] as i32 as f64),
        ] {
            store.set(&name(what), v);
        }
        store.set(&format!("FWC_{n}_HEALTHY"), healthy[i] as i32 as f64);
    }
    let available = healthy[0] || healthy[1];
    store.set("TRAINER_FWS_AVAILABLE", available as i32 as f64);
    store.set("TRAINER_FWC_SELF_TEST_REMAINING", remaining.ceil());
    messages(store, healthy, testing);
}

/// Is SDAC `n` lost, through its supply or an injected fault?
pub fn sdac_lost(store: &Store, n: usize) -> bool {
    store.value(BUS[n - 1]) < 0.5 || (n == 1 && !breakers::closed(store, "F04")) || store.value(&format!("TRAINER_FWS_FAULT_SDAC_{n}")) > 0.5
}

/// What the engine/warning display would say: 0 nothing, 1 or 2 that unit, 3 both.
/// The upper ECAM display is not built yet, so the instructor panel shows these.
fn messages(store: &mut Store, healthy: [bool; 2], testing: [bool; 2]) {
    let supplied = BUS.iter().any(|b| store.value(b) > 0.5);
    let pair = |a: bool, b: bool| a as i32 + 2 * b as i32;
    let fwc = if healthy[0] || healthy[1] {
        pair(!healthy[0] && !testing[0], !healthy[1] && !testing[1])
    } else if supplied && !testing[0] && !testing[1] {
        3
    } else {
        0
    };
    // only a working FWC can report on the SDACs
    let sdac = if healthy[0] || healthy[1] { pair(sdac_lost(store, 1), sdac_lost(store, 2)) } else { 0 };
    store.set("TRAINER_FWS_MSG_FWC", fwc as f64);
    store.set("TRAINER_FWS_MSG_SDAC", sdac as f64);
}
