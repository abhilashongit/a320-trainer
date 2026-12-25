//! The engine computers (FADEC): their supply, and the engines they run (`engine_model`).
//!
//! Supply, as in FlyByWire's A32NX_FADEC: the aircraft network feeds each FADEC for five minutes after
//! DC essential is first energised and for five minutes after that engine begins to shut down, and for as long as the engine mode selector is away from NORM or the
//! FADEC GND PWR pushbutton is on; never with that engine's fire pushbutton released. Without a powered
//! FADEC the displays show amber crosses for the engine (FCOM DSC-70-90-30).

use crate::breakers;
use crate::engine_model;
use crate::Store;

const GROUND_SUPPLY_SECONDS: f64 = 300.0;
const AFTER_SELECTOR_SECONDS: f64 = 30.0;

pub fn update(store: &mut Store, dt: f64) {
    let dc_ess = store.value("ELEC_DC_ESS_BUS_IS_POWERED") > 0.5;
    let dc_2 = store.value("ELEC_DC_2_BUS_IS_POWERED") > 0.5;
    let rising = dc_ess && store.value("TRAINER_FADEC_SUPPLY_SEEN") < 0.5;
    store.set("TRAINER_FADEC_SUPPLY_SEEN", dc_ess as i32 as f64);
    // mode selector: 0 CRANK, 1 NORM, 2 IGN/START
    let norm = (store.value("XMLVAR_ENG_MODE_SEL") - 1.0).abs() < 0.5;
    let was_away = store.value("TRAINER_FADEC_SELECTOR_AWAY") > 0.5;
    store.set("TRAINER_FADEC_SELECTOR_AWAY", (!norm) as i32 as f64);
    let mut powered_now = [false; 2];
    for n in 1..=2 {
        let timer_name = format!("TRAINER_FADEC_{n}_TIMER_S");
        let mut timer = store.value(&timer_name);
        if rising {
            timer = GROUND_SUPPLY_SECONDS;
        }
        if was_away && norm {
            timer = timer.max(AFTER_SELECTOR_SECONDS);
        }
        // FlyByWire A32NX_FADEC: five more minutes of supply when the engine begins to shut down (state 4)
        let state = store.value(&format!("ENGINE_STATE:{n}"));
        let last_name = format!("TRAINER_FADEC_{n}_LAST_STATE");
        if state == 4.0 && store.value(&last_name) != 4.0 {
            timer = GROUND_SUPPLY_SECONDS;
        }
        store.set(&last_name, state);
        timer = (timer - dt).max(0.0);
        store.set(&timer_name, timer);
        // a turning engine powers its own computer (FCOM PRO-ABN-ELEC), but never with the fire button released
        let self_powered = store.value(&format!("ENGINE_N2:{n}")) >= engine_model::FADEC_SELF_POWER_N2;
        let fire = store.value(&format!("FIRE_BUTTON_ENG{n}")) >= 0.5;
        // channel A through its overhead breaker, channel B from DC BUS 2 through the rear panel
        let network = (dc_ess && breakers::closed(store, ["A04", "A05"][n - 1])) || dc_2;
        let aircraft_supply = dc_ess && network && (!norm || store.value(&format!("OVHD_FADEC_{n}")) > 0.5 || timer > 0.0);
        let powered = !fire && (aircraft_supply || self_powered);
        powered_now[n - 1] = powered;
        store.set(&format!("FADEC_POWERED_ENG{n}"), powered as i32 as f64);
    }
    engine_model::update(store, dt, powered_now);
}
