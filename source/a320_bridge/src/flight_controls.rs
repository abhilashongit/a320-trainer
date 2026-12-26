//! Flight controls on the ground: from the pilots' sidesticks, pedals and speed brake lever, through a stand-in for
//! the ELACs and SECs, to FlyByWire's own hydraulic actuators, which move the surfaces. The displays read where the
//! surfaces really are. FlyByWire's flight control computers are C++ programs that are not run here; what they do on
//! the ground is a direct relation between stick and surface, worked out here with their own gains and rates
//! (LateralDirectLaw.cpp, PitchDirectLaw.cpp, SecComputer.cpp, Fcdc.cpp at the pinned commit).
//!
//! In: `TRAINER_STICK_{L,R}_PITCH` (degrees, pulled is positive, 16 at most) and `_ROLL` (right is positive, 20 at
//! most), `TRAINER_PEDALS` (-1 left to 1 right), `PRIORITY_TAKEOVER:1` and `:2`.

use crate::breakers::closed;
use crate::Store;

const PITCH_MOST: f64 = 16.0;
const ROLL_MOST: f64 = 20.0;
/// FCOM DSC-27-20-30: a stick counts as moved from 2 degrees off neutral, and priority latches after 40 s.
const MOVED: f64 = 2.0;
const LATCH: f64 = 40.0;
/// FCOM DSC-27-10-20: ailerons 25 degrees, 5 down as droop with the flaps out; spoilers 35 in roll.
const AILERON_MOST: f64 = 25.0;
const DROOP: f64 = 5.0;
const ROLL_SPOILER_MOST: f64 = 35.0;
/// Speed brakes: 25 degrees for spoilers 3 and 4, 17.5 for spoiler 2 (12.5 in configuration 3). Spoiler 1 comes out
/// too while the aircraft stands still; the FCOM does not say how far: provisional.
const BRAKE_34: f64 = 25.0;
const BRAKE_2: f64 = 17.5;
const BRAKE_2_CONF_3: f64 = 12.5;
const BRAKE_1_PROVISIONAL: f64 = 20.0;

fn word(value: f64, valid: bool) -> f64 {
    if !valid {
        return 0.0;
    }
    ((value as f32).to_bits() as u64 + (3u64 << 32)) as f64
}

fn bits(list: &[(u32, bool)]) -> f64 {
    let v: u32 = list.iter().filter(|(_, on)| *on).map(|(bit, _)| 1 << (bit - 1)).sum();
    word(v as f64, true)
}

fn flag(b: bool) -> f64 {
    b as i32 as f64
}

/// Moves a value kept in the store towards a target, no faster than `rate` a second.
fn follow(store: &mut Store, name: &str, target: f64, rate: f64, dt: f64) -> f64 {
    let now = store.value(name);
    let next = now + (target - now).clamp(-rate * dt, rate * dt);
    store.set(name, next);
    next
}

/// Who flies: 0 both, 1 the captain alone, 2 the first officer alone. Returns whether a side has just taken priority.
fn priority(store: &mut Store, dt: f64) -> f64 {
    let mut holder = store.value("TRAINER_STICK_PRIORITY");
    let mut held = store.value("TRAINER_STICK_HELD");
    let latched = store.value("TRAINER_STICK_LATCHED") > 0.5;
    let down = [store.value("PRIORITY_TAKEOVER:1") > 0.5, store.value("PRIORITY_TAKEOVER:2") > 0.5];
    let was = [store.value("TRAINER_STICK_PB_1") > 0.5, store.value("TRAINER_STICK_PB_2") > 0.5];
    let mut new_latched = latched;
    for side in 0..2 {
        let me = (side + 1) as f64;
        if down[side] && !was[side] {
            // the one that presses last has priority; a press on either stick also ends a latched one
            holder = me;
            held = 0.0;
            new_latched = false;
            store.set("TRAINER_STICK_CALLS", store.value("TRAINER_STICK_CALLS") + 1.0);
        }
        if !down[side] && was[side] && holder == me && !new_latched {
            let other = 1 - side;
            // the other pushbutton is still pressed: priority goes back to it
            holder = if down[other] { (other + 1) as f64 } else { 0.0 };
            held = 0.0;
        }
    }
    if holder > 0.0 && down[holder as usize - 1] {
        held += dt;
        new_latched = new_latched || held > LATCH;
    }
    store.set("TRAINER_STICK_PB_1", flag(down[0]));
    store.set("TRAINER_STICK_PB_2", flag(down[1]));
    store.set("TRAINER_STICK_HELD", held);
    store.set("TRAINER_STICK_LATCHED", flag(new_latched));
    store.set("TRAINER_STICK_PRIORITY", holder);
    holder
}

pub fn update(store: &mut Store, dt: f64) {
    let on = |store: &Store, name: &str| store.value(name) > 0.5;
    let dc_ess = on(store, "ELEC_DC_ESS_BUS_IS_POWERED");
    let dc_shed = on(store, "ELEC_DC_ESS_SHED_BUS_IS_POWERED");
    let dc2 = on(store, "ELEC_DC_2_BUS_IS_POWERED");

    // computers: supplied, and working (supplied and selected on)
    let elac_fed = [dc_ess && closed(store, "B11"), dc2];
    let sec_fed = [dc_ess && closed(store, "B08"), dc2, dc2];
    let elac_pb = [on(store, "ELAC_1_PUSHBUTTON_PRESSED"), on(store, "ELAC_2_PUSHBUTTON_PRESSED")];
    let sec_pb = [
        on(store, "SEC_1_PUSHBUTTON_PRESSED"),
        on(store, "SEC_2_PUSHBUTTON_PRESSED"),
        on(store, "SEC_3_PUSHBUTTON_PRESSED"),
    ];
    let elac = [elac_fed[0] && elac_pb[0], elac_fed[1] && elac_pb[1]];
    let sec = [sec_fed[0] && sec_pb[0], sec_fed[1] && sec_pb[1], sec_fed[2] && sec_pb[2]];
    let green = on(store, "HYD_GREEN_SYSTEM_1_SECTION_PRESSURE_SWITCH");
    let blue = on(store, "HYD_BLUE_SYSTEM_1_SECTION_PRESSURE_SWITCH");
    let yellow = on(store, "HYD_YELLOW_SYSTEM_1_SECTION_PRESSURE_SWITCH");

    // the sticks
    let side = |store: &Store, s: &str| {
        (
            store.value(&format!("TRAINER_STICK_{s}_PITCH")).clamp(-PITCH_MOST, PITCH_MOST),
            store.value(&format!("TRAINER_STICK_{s}_ROLL")).clamp(-ROLL_MOST, ROLL_MOST),
        )
    };
    let (left, right) = (side(store, "L"), side(store, "R"));
    let moved = |s: (f64, f64)| s.0.abs() > MOVED || s.1.abs() > MOVED;
    let holder = priority(store, dt);
    let (left_off, right_off) = (holder == 2.0, holder == 1.0);
    let sum = |l: f64, r: f64, most: f64| {
        ((if left_off { 0.0 } else { l }) + (if right_off { 0.0 } else { r })).clamp(-most, most)
    };
    let pitch = sum(left.0, right.0, PITCH_MOST) / PITCH_MOST;
    let roll = sum(left.1, right.1, ROLL_MOST) / ROLL_MOST;
    // what FlyByWire's page logic watches to bring up the F/CTL page (its own sign: pushed is positive)
    store.set("SIDESTICK_POSITION_X", roll);
    store.set("SIDESTICK_POSITION_Y", -pitch);

    let powered_any = elac_fed[0] || elac_fed[1] || sec_fed.iter().any(|x| *x);
    let dual = holder == 0.0 && moved(left) && moved(right) && powered_any;
    store.set("TRAINER_DUAL_INPUT", flag(dual));
    let clock = store.value("TRAINER_STICK_CLOCK") + dt;
    store.set("TRAINER_STICK_CLOCK", clock % 1.0);
    let flash = dual && clock % 1.0 < 0.5;      // the flashing rate is provisional

    // the laws on the ground: direct, at the gains and rates of FlyByWire's direct laws
    let xi = follow(store, "TRAINER_LAW_ROLL", AILERON_MOST * roll, 50.0, dt);
    let eta = follow(store, "TRAINER_LAW_PITCH", (-30.0 * pitch).clamp(-30.0, 17.0), 45.0, dt);

    // ailerons, trailing edge down positive
    let flaps_out = store.value("LEFT_FLAPS_POSITION_PERCENT") > 1.0;
    let droop = follow(store, "TRAINER_LAW_DROOP", if flaps_out { DROOP } else { 0.0 }, 2.5, dt);
    let (down_left, down_right) = (
        (xi + droop).clamp(-AILERON_MOST, AILERON_MOST),
        (-xi + droop).clamp(-AILERON_MOST, AILERON_MOST),
    );
    // ELAC 1 works the blue jack on the left and the green one on the right; ELAC 2 the other two. One at a time.
    let by_1 = elac[0] && blue && green || elac[0] && !elac[1];
    let left_blue = elac[0] && blue && by_1 || elac[0] && blue && !(elac[1] && green);
    let left_green = elac[1] && green && !left_blue;
    let right_green = elac[0] && green && by_1 || elac[0] && green && !(elac[1] && blue);
    let right_blue = elac[1] && blue && !right_green;
    for (name, active, angle) in [
        ("LEFT_AIL_BLUE", left_blue, down_left),
        ("LEFT_AIL_GREEN", left_green, down_left),
        ("RIGHT_AIL_BLUE", right_blue, -down_right),
        ("RIGHT_AIL_GREEN", right_green, -down_right),
    ] {
        store.set(&format!("{name}_SERVO_SOLENOID_ENERGIZED"), flag(active));
        store.set(&format!("{name}_COMMANDED_POSITION"), if active { angle } else { 0.0 });
    }

    // elevators: ELAC 2 with green and yellow, else ELAC 1 with blue, else the SECs the same way. A solenoid that is
    // energised puts its jack into damping, the opposite of the ailerons.
    let two = elac[1] || sec[1];
    let one = elac[0] || sec[0];
    let by_two = two && green && yellow;
    let left_green_e = two && green && (by_two || !(one && blue));
    let left_blue_e = one && blue && !left_green_e;
    let right_yellow_e = two && yellow && (by_two || !(one && blue));
    let right_blue_e = one && blue && !right_yellow_e;
    for (name, active) in [
        ("LEFT_ELEV_BLUE", left_blue_e),
        ("LEFT_ELEV_GREEN", left_green_e),
        ("RIGHT_ELEV_BLUE", right_blue_e),
        ("RIGHT_ELEV_YELLOW", right_yellow_e),
    ] {
        store.set(&format!("{name}_SERVO_SOLENOID_ENERGIZED"), flag(!active));
        store.set(&format!("{name}_COMMANDED_POSITION"), if active { eta } else { 0.0 });
    }

    // spoilers: 2 to 5 help the aileron that goes up; 2, 3 and 4 (and 1 at a standstill) are speed brakes
    let handle = store.value("SPOILERS_HANDLE_POSITION").clamp(0.0, 1.0);
    let flaps_index = store.value("FLAPS_HANDLE_INDEX");
    let above_mct = store.value("AUTOTHRUST_TLA:1").max(store.value("AUTOTHRUST_TLA:2")) > 35.5;
    let inhibited = flaps_index > 3.5 || above_mct || !(sec[0] || sec[2]);
    let handle = if store.value("SPOILERS_ARMED") > 0.5 { 0.0 } else { handle };
    let brake = follow(store, "TRAINER_LAW_BRAKE", if inhibited { 0.0 } else { handle }, 0.5, dt);
    let maintenance = follow(store, "TRAINER_LAW_BRAKE_1", handle, 0.5, dt);
    let brake_2 = if flaps_index > 2.5 { BRAKE_2_CONF_3 } else { BRAKE_2 };
    let turn = (xi * ROLL_SPOILER_MOST / AILERON_MOST).clamp(-ROLL_SPOILER_MOST, ROLL_SPOILER_MOST);
    // which computer and which hydraulic system each spoiler has
    let owner = [2usize, 2, 0, 0, 1];
    let supply = [green, yellow, blue, yellow, green];
    let most = [0.0, brake_2, BRAKE_34, BRAKE_34, 0.0];
    let mut out4: Vec<(u32, bool)> = vec![(26, false), (27, on(store, "SPOILERS_ARMED")), (28, handle * 40.0 > 1.5)];
    let mut out3: Vec<(u32, bool)> = vec![(19, !elac_pb[0]), (20, !elac_pb[1]), (27, !sec_pb[0]), (28, !sec_pb[1]), (29, !sec_pb[2])];
    for i in 0..5usize {
        let n = i as u32 + 1;
        let healthy = sec[owner[i]];
        let base = if n == 1 { BRAKE_1_PROVISIONAL * maintenance } else { most[i] * brake };
        let (mut l, mut r) = (base, base);
        if n > 1 {
            // the roll order comes first: what one side cannot add, the other side gives up
            let (up, dn) = if turn < 0.0 { (&mut l, &mut r) } else { (&mut r, &mut l) };
            let wanted = *up + turn.abs();
            let over = (wanted - ROLL_SPOILER_MOST).max(0.0);
            *up = wanted - over;
            *dn = (*dn - over).max(0.0);
        }
        for (name, angle, bit) in [("LEFT", l, 9 + 2 * n), ("RIGHT", r, 10 + 2 * n)] {
            store.set(&format!("{name}_SPOILER_{n}_COMMANDED_POSITION"), if healthy { angle } else { 0.0 });
            let at = store.value(&format!("HYD_SPOILER_{n}_{name}_DEFLECTION")) * 50.0;
            out4.push((bit, at > 2.5));
        }
        out4.push((20 + n, sec_fed[owner[i]]));
        out3.push((20 + n, healthy && supply[i]));
    }

    // rudder: the pedals work the actuators mechanically; the steering and the page logic read them too
    let pedals = store.value("TRAINER_PEDALS").clamp(-1.0, 1.0);
    store.set("RUDDER_PEDAL_POSITION", pedals * 100.0);
    store.set("RUDDER_PEDAL_POSITION_RATIO", pedals);
    store.set("RUDDER PEDAL POSITION", pedals);
    // the page's rudder, in percent, as FlyByWire's simulator link works it out (a320_systems_wasm/src/rudder.rs)
    store.set("HYD_RUDDER_DEFLECTION", 100.0 * (store.value("HYD_RUD_DEFLECTION") * 2.0 - 1.0));

    // where the surfaces are, as the flight control data concentrators report it
    let aileron = |r: f64| (0.5 - r) * 50.0;
    let elevator = |r: f64| 17.0 - 47.0 * r;
    let ailerons = [
        aileron(store.value("HYD_AIL_LEFT_DEFLECTION")),
        aileron(store.value("HYD_AIL_RIGHT_DEFLECTION")),
    ];
    let elevators = [
        elevator(store.value("HYD_ELEV_LEFT_DEFLECTION")),
        elevator(store.value("HYD_ELEV_RIGHT_DEFLECTION")),
    ];
    let ths = -store.value("HYD_FINAL_THS_DEFLECTION");
    let elac_any = elac_fed[0] || elac_fed[1];
    let pitch_any = elac_any || sec_fed[0] || sec_fed[1];
    out3.extend([
        (11, elac[0] && blue),
        (12, elac[1] && green),
        (13, elac[0] && green),
        (14, elac[1] && blue),
        (15, one && blue),
        (16, two && green),
        (17, one && blue),
        (18, two && yellow),
    ]);
    let out2 = [
        (11, !elac[0]),
        (12, !elac[1]),
        (13, !elac[0]),
        (14, !elac[1]),
        (15, !one),
        (16, !two),
        (17, !one),
        (18, !two),
        (28, left_off),
        (29, right_off),
    ];
    let concentrating = [dc_shed && closed(store, "B10"), dc2];
    for i in 0..2 {
        let n = i + 1;
        let works = concentrating[i];
        let give = |v: f64| if works { v } else { 0.0 };
        store.set(&format!("FCDC_{n}_DISCRETE_WORD_2"), give(bits(&out2)));
        store.set(&format!("FCDC_{n}_DISCRETE_WORD_3"), give(bits(&out3)));
        store.set(&format!("FCDC_{n}_DISCRETE_WORD_4"), give(bits(&out4)));
        for (name, value, valid) in [
            ("CAPT_PITCH_COMMAND", left.0, pitch_any),
            ("CAPT_ROLL_COMMAND", left.1, pitch_any),
            ("FO_PITCH_COMMAND", right.0, pitch_any),
            ("FO_ROLL_COMMAND", right.1, pitch_any),
            ("RUDDER_PEDAL_POS", pedals * 25.0, true),
            ("AILERON_LEFT_POS", ailerons[0], elac_any),
            ("AILERON_RIGHT_POS", ailerons[1], elac_any),
            ("ELEVATOR_LEFT_POS", elevators[0], pitch_any),
            ("ELEVATOR_RIGHT_POS", elevators[1], pitch_any),
            ("ELEVATOR_TRIM_POS", ths, pitch_any),
        ] {
            store.set(&format!("FCDC_{n}_{name}"), give(word(value, valid)));
        }
        // SIDE STICK PRIORITY lights (FCOM DSC-27-20-30)
        let green_l = flash || holder == 1.0 && moved(right);
        let green_r = flash || holder == 2.0 && moved(left);
        for (name, lit) in [
            ("CAPT_GREEN", green_l),
            ("FO_GREEN", green_r),
            ("CAPT_RED", left_off),
            ("FO_RED", right_off),
        ] {
            store.set(&format!("FCDC_{n}_PRIORITY_LIGHT_{name}_ON"), flag(works && lit));
        }
    }
}
