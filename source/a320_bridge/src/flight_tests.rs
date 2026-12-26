//! The flight controls, end to end: stick, pedals and speed brake lever in, hydraulic surfaces and display words out.

use crate::breaker_tests::Rig;

fn stick(r: &mut Rig, side: &str, pitch: f64, roll: f64, seconds: f64) {
    r.s.set(&format!("TRAINER_STICK_{side}_PITCH"), pitch);
    r.s.set(&format!("TRAINER_STICK_{side}_ROLL"), roll);
    r.run(seconds);
}

/// Left and right aileron, left and right elevator in degrees (trailing edge down positive), as the F/CTL page reads them.
fn surfaces(r: &Rig) -> [f32; 4] {
    ["AILERON_LEFT_POS", "AILERON_RIGHT_POS", "ELEVATOR_LEFT_POS", "ELEVATOR_RIGHT_POS"].map(|n| r.word(&format!("FCDC_1_{n}")).0)
}

fn near(got: f32, want: f32, by: f32, what: &str) {
    assert!((got - want).abs() <= by, "{what}: {got:.1}, wanted {want} within {by}");
}

#[test]
fn the_flight_control_check_moves_every_surface_with_the_engines_running() {
    let mut r = Rig::engines_running();
    println!("neutral {:?}", surfaces(&r));
    for (i, v) in surfaces(&r).iter().enumerate() {
        near(*v, 0.0, 1.5, &format!("neutral {i}"));
    }
    // full right: left aileron down, right one up, right spoilers 2 to 5 out
    stick(&mut r, "L", 0.0, 20.0, 3.0);
    let s = surfaces(&r);
    println!("full right {s:?}, spoilers R {:?} L {:?}", spoilers(&r, "RIGHT"), spoilers(&r, "LEFT"));
    near(s[0], 25.0, 2.0, "left aileron down");
    near(s[1], -25.0, 2.0, "right aileron up");
    assert_eq!(out(&r, "RIGHT"), [false, true, true, true, true]);
    assert_eq!(out(&r, "LEFT"), [false; 5]);
    assert_eq!(r.word("FCDC_1_CAPT_ROLL_COMMAND").0, 20.0);
    stick(&mut r, "L", 0.0, -20.0, 3.0);
    let s = surfaces(&r);
    near(s[0], -25.0, 2.0, "left aileron up");
    near(s[1], 25.0, 2.0, "right aileron down");
    assert_eq!(out(&r, "LEFT"), [false, true, true, true, true]);
    // full back: elevators up; full forward: down
    stick(&mut r, "L", 16.0, 0.0, 3.0);
    let s = surfaces(&r);
    println!("full back {s:?}");
    near(s[2], -30.0, 2.0, "left elevator up");
    near(s[3], -30.0, 2.0, "right elevator up");
    stick(&mut r, "L", -16.0, 0.0, 3.0);
    let s = surfaces(&r);
    println!("full forward {s:?}");
    near(s[2], 17.0, 2.0, "left elevator down");
    near(s[3], 17.0, 2.0, "right elevator down");
    stick(&mut r, "L", 0.0, 0.0, 3.0);
    for (i, v) in surfaces(&r).iter().enumerate() {
        near(*v, 0.0, 1.5, &format!("back to neutral {i}"));
    }
    // rudder both ways, and the pedals themselves
    r.s.set("TRAINER_PEDALS", 1.0);
    r.run(3.0);
    let right = r.v("HYD_RUDDER_DEFLECTION");
    println!("rudder right {right:.1}, pedals {:.1}", r.v("RUDDER_PEDAL_ANIMATION_POSITION"));
    r.s.set("TRAINER_PEDALS", -1.0);
    r.run(3.0);
    let left = r.v("HYD_RUDDER_DEFLECTION");
    println!("rudder left {left:.1}, pedals {:.1}", r.v("RUDDER_PEDAL_ANIMATION_POSITION"));
    assert!(right > 90.0 && left < -90.0, "full rudder travel either way");
}

fn spoilers(r: &Rig, side: &str) -> Vec<f64> {
    (1..=5).map(|n| (r.v(&format!("HYD_SPOILER_{n}_{side}_DEFLECTION")) * 500.0).round() / 10.0).collect()
}

fn out(r: &Rig, side: &str) -> [bool; 5] {
    [1, 2, 3, 4, 5].map(|n| r.bit("FCDC_1_DISCRETE_WORD_4", 9 + 2 * n + (side == "RIGHT") as u32))
}

#[test]
fn without_hydraulics_the_surfaces_stay_and_without_power_the_page_loses_them() {
    let mut r = Rig::cold();
    assert!(r.word("FCDC_1_AILERON_LEFT_POS").1, "cold and dark: no position");
    let mut r2 = Rig::on_ground_power();
    assert!(!r2.word("FCDC_1_AILERON_LEFT_POS").1, "powered: the position is known");
    let before = surfaces(&r2);
    stick(&mut r2, "L", 0.0, 20.0, 3.0);
    let after = surfaces(&r2);
    println!("no hydraulics: before {before:?} after {after:?}");
    for i in 0..2 {
        assert!((before[i] - after[i]).abs() < 3.0, "no pressure, no movement");
    }
    assert!(!r2.bit("FCDC_1_DISCRETE_WORD_3", 11), "aileron jack shown as not available");
    r.run(0.1);
}

#[test]
fn sticks_add_up_and_the_takeover_button_gives_priority() {
    let mut r = Rig::on_ground_power();
    stick(&mut r, "L", 10.0, 0.0, 0.2);
    stick(&mut r, "R", 10.0, 0.0, 0.3);
    assert_eq!(r.v("TRAINER_DUAL_INPUT"), 1.0);
    assert_eq!(r.v("SIDESTICK_POSITION_Y"), -1.0, "the sum is limited to one full stick");
    // the captain takes over
    r.press_down("PUSH_YOKE_LEFT");
    r.run(0.5);
    assert_eq!(r.v("TRAINER_STICK_PRIORITY"), 1.0);
    assert_eq!(r.v("TRAINER_DUAL_INPUT"), 0.0);
    assert!((r.v("SIDESTICK_POSITION_Y") + 10.0 / 16.0).abs() < 1e-6, "only the captain's order counts");
    assert!(r.bit("FCDC_1_DISCRETE_WORD_2", 29), "first officer's stick off");
    assert_eq!((r.v("FCDC_1_PRIORITY_LIGHT_FO_RED_ON"), r.v("FCDC_1_PRIORITY_LIGHT_CAPT_GREEN_ON")), (1.0, 1.0));
    stick(&mut r, "R", 0.0, 0.0, 0.2);
    assert_eq!(r.v("FCDC_1_PRIORITY_LIGHT_CAPT_GREEN_ON"), 0.0, "green goes out with the other stick at neutral");
    r.press_up("PUSH_YOKE_LEFT");
    r.run(0.2);
    assert_eq!(r.v("TRAINER_STICK_PRIORITY"), 0.0, "released before 40 s: both again");
    // held for more than 40 s it latches, and a short press on the other stick ends that
    r.press_down("PUSH_YOKE_RIGHT");
    r.run(41.0);
    r.press_up("PUSH_YOKE_RIGHT");
    r.run(0.2);
    assert_eq!(r.v("TRAINER_STICK_PRIORITY"), 2.0, "latched");
    r.press("PUSH_YOKE_LEFT", 0.3);
    assert_eq!(r.v("TRAINER_STICK_PRIORITY"), 0.0, "cancelled");
}

#[test]
fn speed_brakes_and_failed_computers() {
    let mut r = Rig::engines_running();
    r.s.set("SPOILERS_HANDLE_POSITION", 1.0);
    r.run(5.0);
    let l = spoilers(&r, "LEFT");
    println!("speed brakes {l:?}");
    assert!((l[2] - 25.0).abs() < 1.5 && (l[3] - 25.0).abs() < 1.5 && (l[1] - 17.5).abs() < 1.5 && l[4] < 1.0);
    r.s.set("SPOILERS_HANDLE_POSITION", 0.0);
    r.run(5.0);
    assert_eq!(out(&r, "LEFT"), [false; 5]);
    // ELAC 1 off: ELAC 2 takes the ailerons
    r.press("PUSH_OVHD_FLTCTL_ELAC", 0.1);
    stick(&mut r, "L", 0.0, 20.0, 3.0);
    near(surfaces(&r)[0], 25.0, 2.0, "ELAC 2 alone");
    // both off: ailerons only damped, the SECs keep the elevators
    r.press("PUSH_OVHD_FLTCTL_ELAC2", 0.1);
    stick(&mut r, "L", 0.0, 0.0, 4.0);
    stick(&mut r, "L", 16.0, -20.0, 3.0);
    let s = surfaces(&r);
    println!("both ELACs off {s:?}");
    // the jacks only damp now: the left aileron should go up but sags where it was
    assert!(s[0] > 15.0, "no aileron control");
    near(s[2], -30.0, 2.0, "SEC keeps the elevator");
    assert!(out(&r, "LEFT")[3], "and the roll spoilers");
}

#[test]
fn toe_brakes_press_with_the_parking_brake_off() {
    let mut r = Rig::engines_running();
    r.s.set("PARK_BRAKE_LEVER_POS", 0.0);
    r.run(6.0);
    let off = r.v("HYD_BRAKE_NORM_LEFT_PRESS");
    r.s.set("LEFT_BRAKE_PEDAL_INPUT", 100.0);
    r.run(3.0);
    let (left, right) = (r.v("HYD_BRAKE_NORM_LEFT_PRESS"), r.v("HYD_BRAKE_NORM_RIGHT_PRESS"));
    println!("green brakes: off {off:.0}, left pedal down: left {left:.0} right {right:.0} psi");
    assert!(left > 1000.0 && right < 300.0);
}
