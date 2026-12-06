//! The trainer's own battery simulation, run beside FlyByWire's electrical network every step.
//!
//! FlyByWire decides what is connected to what (buses, contactors, charge limiters) and how much current
//! the aircraft draws. This model owns what happens inside each of the two batteries, which FlyByWire
//! keeps simple: each starts the day with its own charge, sags under load, accepts a large charging
//! current that tapers away, keeps a "surface charge" that settles after it is disconnected, and shares
//! a common load according to its own voltage. The result is handed back to FlyByWire, so its charge
//! limiters and the cockpit read the same battery.
//!
//! Figures taken from the A320 FCOM: 23 Ah each; above 25.5 V means more than half charged; the charging
//! current is below 60 A shortly after connection and falls; charging ends below 4 A. Resistance, charging
//! curve, settling times and parked drain are this model's own estimates.

use crate::Store;

const CAPACITY: f64 = 23.0;
/// Inside the battery, and in its own cable to the battery bus, in ohms. Voltage is read at the battery, so
/// two batteries sharing one bus still read slightly apart when one is giving more than the other.
const INTERNAL: f64 = 0.016;
const CABLE: f64 = 0.008;
/// What the DC battery bus holds while a transformer rectifier feeds it.
const CHARGING_BUS: f64 = 28.0;
const CHARGE_EFFICIENCY: f64 = 0.9;
/// Current drawn from each hot bus while the battery contactor is open.
const PARKED_DRAIN: [f64; 2] = [0.15, 0.10];

/// Resting voltage for a given charge in ampere hours (FlyByWire's curve, which puts 25.5 V at one half).
pub fn resting_volts(q: f64) -> f64 {
    if q <= 0.0 {
        0.0
    } else if q <= 3.488 {
        13.95303731988 * q - 2.0 * q * q
    } else if q < 22.449 {
        23.85 + 0.14 * q
    } else {
        // the last half ampere hour climbs steeply to just under 29 V
        let q = q.min(CAPACITY);
        26.993 + (q - 22.449) / (CAPACITY - 22.449) * 1.0
    }
}

fn charge_for(volts: f64) -> f64 {
    ((volts - 23.85) / 0.14).clamp(0.5, 22.4)
}

/// Current a battery takes from a 28 V bus: high when low, tapering towards full.
fn acceptance(charge: f64, surface: f64) -> f64 {
    let missing = (1.0 - charge / CAPACITY).clamp(0.0, 0.5) / 0.5;
    (55.0 * missing.powf(1.5) * (1.0 - 0.3 * surface.max(0.0))).max(0.6)
}

fn names(n: usize) -> [String; 3] {
    [format!("ELEC_BAT_{n}_MODEL_CHARGE"), format!("TRAINER_BAT_{n}_SURFACE"), format!("ELEC_BAT_{n}_MODEL_CURRENT")]
}

/// Sets the state the batteries are found in: the resting voltage of each, in volts.
pub fn init(store: &mut Store, volts: [f64; 2]) {
    for (i, v) in volts.iter().enumerate() {
        let [charge, surface, current] = names(i + 1);
        store.set(&charge, charge_for(*v));
        store.set(&surface, 0.0);
        store.set(&current, 0.0);
        store.set(&format!("ELEC_BAT_{}_MODEL_ACTIVE", i + 1), 1.0);
    }
}

/// Two batteries as found after a night at the gate: both healthy, never quite alike.
pub fn found_at_the_gate(seed: u64) -> [f64; 2] {
    let first = 26.15 + (seed % 61) as f64 * 0.01;
    let gap = 0.12 + ((seed / 61) % 25) as f64 * 0.01;
    let second = if (first + gap) <= 26.85 && (seed / 1525) % 2 == 0 { first + gap } else { first - gap };
    [first, second.max(25.8)]
}

/// Advances both batteries by `dt` seconds, from what FlyByWire's network is doing now.
pub fn update(store: &mut Store, dt: f64) {
    let on = |store: &Store, name: &str| store.value(name) > 0.5;
    let fed = on(store, "ELEC_DC_BAT_BUS_IS_POWERED")
        && (on(store, "ELEC_AC_1_BUS_IS_POWERED") || on(store, "ELEC_AC_2_BUS_IS_POWERED"));
    let closed = [on(store, "ELEC_CONTACTOR_6PB1_IS_CLOSED"), on(store, "ELEC_CONTACTOR_6PB2_IS_CLOSED")];
    let charge: [f64; 2] = [0, 1].map(|i| store.value(&names(i + 1)[0]));
    let surface: [f64; 2] = [0, 1].map(|i| store.value(&names(i + 1)[1]));
    let demand: [f64; 2] = [1, 2].map(|n| store.value(&format!("ELEC_BAT_{n}_LOAD_DEMAND")).max(0.0));
    // the voltage behind the internal resistance
    let inner: [f64; 2] = [0, 1].map(|i| resting_volts(charge[i]) + surface[i]);

    let mut current = [0.0; 2];
    let mut volts = [0.0; 2];
    let shared_load: f64 = (0..2).filter(|i| closed[*i]).map(|i| demand[i]).sum();
    for i in 0..2 {
        // a hot bus can also feed an essential bus directly, with the battery contactor open
        let hot_bus_load = on(store, ["ELEC_CONTACTOR_2XB1_IS_CLOSED", "ELEC_CONTACTOR_2XB2_IS_CLOSED"][i]);
        if closed[i] && fed {
            current[i] = if inner[i] < CHARGING_BUS { acceptance(charge[i], surface[i]) } else { 0.0 };
            volts[i] = CHARGING_BUS - 0.002 * current[i];
        } else if closed[i] {
            current[i] = if closed[0] && closed[1] {
                // in parallel the fuller battery gives more: both meet at one bus voltage
                let bus = (inner[0] + inner[1] - shared_load * (INTERNAL + CABLE)) / 2.0;
                (bus - inner[i]) / (INTERNAL + CABLE)
            } else {
                -shared_load
            };
            volts[i] = inner[i] + current[i] * INTERNAL;
        } else {
            current[i] = -if hot_bus_load { demand[i].max(PARKED_DRAIN[i]) } else { PARKED_DRAIN[i] };
            volts[i] = inner[i] + current[i] * INTERNAL;
        }
    }
    for i in 0..2 {
        let efficiency = if current[i] > 0.0 { CHARGE_EFFICIENCY } else { 1.0 };
        let q = (charge[i] + current[i] * efficiency * dt / 3600.0).clamp(0.0, CAPACITY);
        // surface charge builds in under a minute and settles over several
        let (target, seconds) = if current[i] > 1.0 {
            (0.8 * (current[i] / 8.0).min(1.0), 45.0)
        } else if current[i] < -1.0 {
            ((current[i] * 0.01).max(-0.6), 45.0)
        } else {
            (0.0, 300.0)
        };
        let settled = surface[i] + (target - surface[i]) * (1.0 - (-dt / seconds).exp());
        let n = i + 1;
        let [charge_name, surface_name, current_name] = names(n);
        store.set(&charge_name, q);
        store.set(&surface_name, settled);
        store.set(&current_name, current[i]);
        let shown = if q > 0.05 { volts[i].max(0.0) } else { 0.0 };
        store.set(&format!("ELEC_BAT_{n}_POTENTIAL"), shown);
        store.set(&format!("ELEC_BAT_{n}_POTENTIAL_NORMAL"), ((25.0..=31.0).contains(&shown)) as i32 as f64);
        store.set(&format!("ELEC_BAT_{n}_CURRENT"), current[i]);
        store.set(&format!("ELEC_BAT_{n}_CURRENT_NORMAL"), (current[i] >= -5.0) as i32 as f64);
    }
}
