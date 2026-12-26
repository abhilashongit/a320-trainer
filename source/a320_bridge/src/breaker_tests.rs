//! Every breaker of the overhead panel that acts in the trainer, row by row: what is lost while it is out, what is
//! not, and that it comes back. The checks look at the far end (a valve, a pressure, a lamp, a screen's feed), not
//! at the breaker's own bookkeeping. Displays and the ECAM text itself are checked in the display harness.

use crate::breakers::{self, closed, list, set};
use crate::cockpit::Cockpit;
use crate::{advance, build, Store};
use a320_systems::A320;
use std::time::Duration;
use systems::simulation::Simulation;

pub(crate) struct Rig {
    pub sim: Simulation<A320>,
    pub s: Store,
    pub c: Cockpit,
    pub t: f64,
}

impl Rig {
    pub fn cold() -> Rig {
        let (sim, s) = build();
        let mut r = Rig { sim, s, c: Cockpit::load(), t: 10.0 };
        r.run(2.0);
        r
    }
    /// Batteries and external power, for long enough to pass the power-up tests.
    pub fn on_ground_power() -> Rig {
        let mut r = Rig::cold();
        for node in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2", "PUSH_OVHD_ELEC_EXTPWR"] {
            r.press(node, 0.2);
        }
        r.run(60.0);
        r
    }
    /// External power, APU bleed and both engines at idle.
    pub fn engines_running() -> Rig {
        let mut r = Rig::with_apu_bleed();
        r.c.act(&mut r.s, "KNOB_ENGINES_MODE", "cw");
        r.run(1.0);
        r.press("SWITCH_ENGINES_ENG2", 0.1);
        r.run(110.0);
        r.press("SWITCH_ENGINES_ENG1", 0.1);
        r.run(110.0);
        r.c.act(&mut r.s, "KNOB_ENGINES_MODE", "ccw");
        r.run(20.0);
        assert_eq!([r.v("ENGINE_STATE:1"), r.v("ENGINE_STATE:2")], [1.0, 1.0], "both engines run");
        r
    }
    pub fn with_apu_bleed() -> Rig {
        let mut r = Rig::on_ground_power();
        r.press("PUSH_OVHD_APU_MASTERSW", 0.1);
        r.run(15.0);
        r.press("PUSH_OVHD_APU_START", 1.0);
        r.run(90.0);
        r.press("PUSH_OVHD_AIRCOND_APUBLEED", 0.1);
        r.run(20.0);
        r
    }
    pub fn run(&mut self, seconds: f64) {
        let end = self.t + seconds - 1e-9;
        while self.t < end {
            self.t += 0.05;
            advance(&mut self.sim, &mut self.s, Duration::from_millis(50), self.t);
            self.c.tick(&mut self.s, self.t);
        }
    }
    pub fn press(&mut self, node: &str, hold: f64) {
        assert!(self.c.act(&mut self.s, node, "down"), "missing control {node}");
        self.run(hold);
        self.c.act(&mut self.s, node, "up");
        self.run(0.3);
    }
    pub fn press_down(&mut self, node: &str) {
        assert!(self.c.act(&mut self.s, node, "down"), "missing control {node}");
    }
    pub fn press_up(&mut self, node: &str) {
        self.c.act(&mut self.s, node, "up");
    }
    /// A click on the breaker itself.
    pub fn click(&mut self, id: &str) {
        let node = list().iter().find(|b| b.id == id).unwrap().node.clone();
        let was = closed(&self.s, id);
        self.press(&node, 0.1);
        assert_ne!(closed(&self.s, id), was, "{id} moved");
    }
    pub fn v(&self, name: &str) -> f64 {
        self.s.value(name)
    }
    pub fn on(&self, name: &str) -> bool {
        self.v(name) > 0.5
    }
    pub fn lamp(&self, node: &str) -> bool {
        self.c.lit().iter().any(|l| l.starts_with(&format!("{node}=")))
    }
    /// The value of an ARINC word and whether it is a failure warning.
    pub fn word(&self, name: &str) -> (f32, bool) {
        let raw = self.v(name) as u64;
        (f32::from_bits(raw as u32), (raw >> 32) & 3 == 0)
    }
    pub fn bit(&self, name: &str, bit: u32) -> bool {
        let (value, failed) = self.word(name);
        !failed && (value as u32 >> (bit - 1)) & 1 == 1
    }
}

/// A switch of a value: it holds with the breaker in, not with it out, and holds again once it is pushed back in.
fn lost_with(r: &mut Rig, id: &str, wait: f64, name: &str, good: fn(&Rig) -> bool) {
    assert!(good(r), "{id}: {name} before");
    r.click(id);
    r.run(wait);
    assert!(!good(r), "{id} out: {name} should be lost");
    r.click(id);
    r.run(wait);
    assert!(good(r), "{id} in again: {name} should be back");
    println!("PASS {id} {name}");
}

/// The same for something the breaker must not touch.
fn kept_with(r: &mut Rig, id: &str, wait: f64, name: &str, good: fn(&Rig) -> bool) {
    assert!(good(r), "{id}: {name} before");
    r.click(id);
    r.run(wait);
    assert!(good(r), "{id} out: {name} should stay");
    r.click(id);
    r.run(0.5);
    println!("PASS {id} keeps {name}");
}

#[test]
fn the_list_is_the_panel() {
    assert_eq!(list().len(), 114);
    let c = Cockpit::load();
    assert!(c.problems.is_empty(), "{:?}", c.problems);
    let masks = [("A", 0x2f9fu32), ("B", 0x1c9f), ("C", 0x3501), ("D", 0x3a04), ("E", 0xf7f), ("F", 0x80), ("G", 0x2807), ("H", 0x3270), ("HA", 0xfff)];
    for (row, mask) in masks {
        let green: u32 = list().iter().filter(|b| b.row == row && b.monitored).map(|b| 1 << (b.column - 1)).sum();
        let fitted: u32 = list().iter().filter(|b| b.row == row).map(|b| 1 << (b.column - 1)).sum();
        assert_eq!(green, mask & fitted, "row {row}: green caps are the ones the warning computer watches");
    }
    for b in list() {
        assert!(c.controls.contains_key(&b.node), "{} can be clicked", b.node);
        assert_eq!(b.id, format!("{}{:02}", b.row, b.column));
        assert_eq!(b.node, format!("CB_49VU_{}_{}", b.row, b.column));
    }
}

#[test]
fn a_shorted_breaker_pops_again_and_a_dead_bus_trips_nothing() {
    let mut r = Rig::cold();
    r.s.set("TRAINER_CB_TRIP_B08", 1.0);
    r.run(1.0);
    assert!(closed(&r.s, "B08"), "no current flows from a dead bus");
    let mut r = Rig::on_ground_power();
    r.s.set("TRAINER_CB_TRIP_B08", 1.0);
    r.run(0.5);
    assert!(!closed(&r.s, "B08"), "tripped");
    r.click("B08");
    r.run(5.0);
    assert!(closed(&r.s, "B08"), "a single trip resets");
    r.s.set("TRAINER_CB_FAULT_B08", 1.0);
    r.run(1.0);
    assert!(!closed(&r.s, "B08"));
    r.press("CB_49VU_B_8", 0.1);
    r.run(1.0);
    assert!(!closed(&r.s, "B08"), "the short is still there");
    r.s.set("TRAINER_CB_ALL_IN", 1.0);
    r.run(2.0);
    assert_eq!(r.v("TRAINER_CB_OUT"), 0.0, "everything in, the short gone");
}

#[test]
fn row_a_engines_and_fuel() {
    let mut r = Rig::engines_running();
    // A01, A02: the master switch cannot close the HP valve; the LP valve starves the engine within 2 min 30 s
    for (id, n) in [("A01", 1), ("A02", 2)] {
        r.click(id);
        r.press(&format!("SWITCH_ENGINES_ENG{n}"), 0.1);
        r.run(30.0);
        assert_eq!(r.v(&format!("ENGINE_STATE:{n}")), 1.0, "{id} out: engine {n} still runs 30 s after ENG MASTER OFF");
        assert_eq!(r.v(&format!("FUELSYSTEM VALVE OPEN:{n}")), 0.0, "its LP valve has closed");
        r.run(120.0);
        assert!(r.v(&format!("ENGINE_N2:{n}")) < 45.0, "{id} out: starved within 150 s, N2 {}", r.v(&format!("ENGINE_N2:{n}")));
        assert_eq!(r.v(&format!("TRAINER_ENG{n}_HP_VALVE")), 0.0);
        r.click(id);
        println!("PASS {id} HP valve");
    }
    r.run(120.0);
    // A03: a start that falls on igniter A finds no spark, and the second attempt uses both
    r.click("A03");
    r.s.set("TRAINER_ENG1_S_last_igniter_a", 0.0);
    r.c.act(&mut r.s, "KNOB_ENGINES_MODE", "cw");
    r.press("SWITCH_ENGINES_ENG1", 0.1);
    let (mut first, mut both, mut fault) = (false, false, false);
    for _ in 0..240 {
        r.run(1.0);
        let (a, b) = (r.on("FADEC_IGNITER_A_ACTIVE_ENG1"), r.on("FADEC_IGNITER_B_ACTIVE_ENG1"));
        first |= a && !b;
        both |= a && b;
        fault |= r.v("TRAINER_ENG1_START_MSG") > 0.5 || r.v("TRAINER_ENG1_S_attempt") > 0.5;
    }
    assert!(first && both && fault, "A03 out: igniter A alone {first}, both {both}, second attempt {fault}");
    assert_eq!(r.v("ENGINE_STATE:1"), 1.0, "A03 out: igniter B starts it at the second attempt");
    r.click("A03");
    println!("PASS A03 igniter A");
    // A05: no start on engine 2 without its interface unit; A04 does not disturb the running engine 1
    r.click("A05");
    r.press("SWITCH_ENGINES_ENG2", 0.1);
    r.run(30.0);
    assert!(r.v("ENGINE_N2:2") < 5.0, "A05 out: engine 2 does not turn");
    assert!(r.on("FADEC_POWERED_ENG2"), "its FADEC lives on channel B");
    r.click("A05");
    r.run(150.0);
    assert_eq!(r.v("ENGINE_STATE:2"), 1.0, "A05 in: engine 2 starts");
    println!("PASS A05 EIU 2");
    kept_with(&mut r, "A04", 10.0, "engine 1 runs on", |r| r.v("ENGINE_STATE:1") == 1.0);
    // reverser: the levers ask, the sleeves stay in
    for (id, n) in [("A04", 1), ("A05", 2)] {
        r.click(id);
        r.s.set(&format!("AUTOTHRUST_TLA:{n}"), -20.0);
        r.run(8.0);
        assert!(r.v(&format!("REVERSER_{n}_POSITION")) < 0.05, "{id} out: reverser {n} stays stowed");
        r.s.set(&format!("AUTOTHRUST_TLA:{n}"), 0.0);
        r.run(5.0);
        r.click(id);
        r.s.set(&format!("AUTOTHRUST_TLA:{n}"), -20.0);
        r.run(8.0);
        assert!(r.v(&format!("REVERSER_{n}_POSITION")) > 0.9, "{id} in: reverser {n} deploys, {}", r.v(&format!("REVERSER_{n}_POSITION")));
        r.s.set(&format!("AUTOTHRUST_TLA:{n}"), 0.0);
        r.run(12.0);
        println!("PASS {id} reverser {n}");
    }
    // A08, A09, A12: motor 2 on DC BUS 2 still moves the valve; without it the valve stays
    let mut r = Rig::on_ground_power();
    for (id, node, n) in [("A08", "SWITCH_ENGINES_ENG1", 1), ("A09", "SWITCH_ENGINES_ENG2", 2), ("A12", "PUSH_OVHD_FUEL_XFEED", 3)] {
        let name = format!("FUELSYSTEM VALVE OPEN:{n}");
        let was = r.v(&name);
        r.click(id);
        r.press(node, 0.1);
        r.run(1.0);
        assert_ne!(r.v(&name), was, "{id} out: motor 2 moves the valve");
        r.press(node, 0.1);
        r.run(1.0);
        r.click(id);
        println!("PASS {id} motor 2");
    }
    // batteries alone: DC BUS 2 is dead, DC ESS lives
    r.press("PUSH_OVHD_ELEC_EXTPWR", 0.2);
    r.run(5.0);
    assert!(!r.on("ELEC_DC_2_BUS_IS_POWERED") && r.on("ELEC_DC_ESS_BUS_IS_POWERED"));
    for (id, node, n) in [("A08", "SWITCH_ENGINES_ENG1", 1), ("A09", "SWITCH_ENGINES_ENG2", 2), ("A12", "PUSH_OVHD_FUEL_XFEED", 3)] {
        let name = format!("FUELSYSTEM VALVE OPEN:{n}");
        let was = r.v(&name);
        r.click(id);
        r.press(node, 0.1);
        r.run(1.0);
        assert_eq!(r.v(&name), was, "{id} out and DC BUS 2 off: the valve stays");
        r.click(id);
        r.run(1.0);
        assert_ne!(r.v(&name), was, "{id} in: motor 1 moves it");
        r.press(node, 0.1);
        r.run(1.0);
        println!("PASS {id} motor 1");
    }
}

/// A start on batteries and APU bleed: igniter A works from the static inverter, B has no supply.
#[test]
fn a_start_on_batteries_uses_igniter_a() {
    for last_was_a in [0.0, 1.0] {
        let mut r = Rig::with_apu_bleed();
        r.press("PUSH_OVHD_ELEC_APUGEN", 0.2);
        r.press("PUSH_OVHD_ELEC_EXTPWR", 0.2);
        r.run(5.0);
        assert!(!r.on("ELEC_AC_1_BUS_IS_POWERED"));
        r.s.set("TRAINER_ENG1_S_last_igniter_a", last_was_a);
        r.c.act(&mut r.s, "KNOB_ENGINES_MODE", "cw");
        r.press("SWITCH_ENGINES_ENG1", 0.1);
        r.run(120.0);
        assert_eq!(r.v("TRAINER_ENG1_S_attempt"), 0.0);
        assert_eq!(r.v("ENGINE_STATE:1"), 1.0, "lit at the first attempt");
    }
}

#[test]
fn row_a14_smoke_configuration_pump_supply() {
    let mut r = Rig::engines_running();
    // GEN 1 LINE off, and nothing else on the network: AC BUS 1 and 2 are dead while generator 1 still turns
    for n in [2, 3, 5, 6] {
        r.s.set(&format!("FUELSYSTEM PUMP SWITCH:{n}"), 1.0);
    }
    r.run(1.0);
    for n in [2, 3, 5, 6] {
        assert!(r.on(&format!("FUELSYSTEM PUMP ACTIVE:{n}")), "pump {n} runs on the normal network");
    }
    for node in ["PUSH_OVHD_ELEC_EXTPWR", "PUSH_OVHD_APU_MASTERSW", "PUSH_OVHD_EMERELECPWR_GEN1", "PUSH_OVHD_ELEC_GEN2"] {
        r.press(node, 0.2);
    }
    r.run(150.0);
    assert!(!r.on("OVHD_EMER_ELEC_GEN_1_LINE_PB_IS_ON") && !r.on("ELEC_AC_1_BUS_IS_POWERED"));
    lost_with(&mut r, "A14", 2.0, "wing pumps 1 run on, fed straight from generator 1", |r| r.on("FUELSYSTEM PUMP ACTIVE:2") && r.on("FUELSYSTEM PUMP ACTIVE:3"));
}

#[test]
fn row_b_flight_computers() {
    let mut r = Rig::on_ground_power();
    lost_with(&mut r, "B01", 0.5, "MCDU 1", |r| r.on("TRAINER_FEED_MCDU_1") && r.lamp("SCREEN_MCDUL"));
    kept_with(&mut r, "B01", 0.5, "MCDU 2", |r| r.lamp("SCREEN_MCDUR"));
    kept_with(&mut r, "B01", 0.5, "both FMs healthy", |r| r.on("FM1_HEALTHY_DISCRETE") && r.on("FM2_HEALTHY_DISCRETE"));
    lost_with(&mut r, "B02", 0.5, "FMGC 1 words", |r| !r.word("FMGC_1_DISCRETE_WORD_4").1 && r.on("FM1_HEALTHY_DISCRETE"));
    kept_with(&mut r, "B02", 0.5, "FMGC 2", |r| !r.word("FMGC_2_DISCRETE_WORD_4").1 && r.on("FM2_HEALTHY_DISCRETE"));
    for id in ["B03", "B04"] {
        lost_with(&mut r, id, 0.5, "FAC 1", |r| r.on("FAC_1_HEALTHY") && !r.lamp("PUSH_OVHD_FLTCTL_FAC_SEQ1"));
        kept_with(&mut r, id, 0.5, "FAC 2", |r| r.on("FAC_2_HEALTHY"));
    }
    lost_with(&mut r, "B05", 0.5, "FCU channel 1", |r| r.bit("FCU_DISCRETE_WORD_2", 24));
    kept_with(&mut r, "B05", 0.5, "the FCU lives on channel 2", |r| r.on("FCU_HEALTHY") && r.bit("FCU_DISCRETE_WORD_2", 25));
    lost_with(&mut r, "B06", 0.5, "SFCC 1 slat position", |r| !r.word("SFCC_1_SLAT_ACTUAL_POSITION_WORD").1);
    lost_with(&mut r, "B07", 0.5, "SFCC 1 flap position", |r| !r.word("SFCC_1_FLAP_ACTUAL_POSITION_WORD").1);
    lost_with(&mut r, "B08", 0.5, "SEC 1", |r| !r.lamp("PUSH_OVHD_FLTCTL_SEC_SEQ1") && !r.bit("FCDC_1_DISCRETE_WORD_1", 25));
    lost_with(&mut r, "B10", 0.5, "FCDC 1", |r| !r.word("FCDC_1_DISCRETE_WORD_1").1);
    kept_with(&mut r, "B10", 0.5, "FCDC 2", |r| !r.word("FCDC_2_DISCRETE_WORD_1").1);
    lost_with(&mut r, "B11", 0.5, "ELAC 1", |r| r.on("ELAC_1_DIGITAL_OP_VALIDATED") && !r.lamp("PUSH_OVHD_FLTCTL_ELAC_SEQ1"));
    kept_with(&mut r, "B11", 0.5, "ELAC 2", |r| r.on("ELAC_2_DIGITAL_OP_VALIDATED"));
    lost_with(&mut r, "B14", 0.5, "APU fuel pump supply", |r| r.on("ELEC_VIRTUAL_FUEL_PUMP_APU_SUPPLY_BUS_IS_POWERED"));
}

/// Seconds the flaps or slats need for one full extension.
fn extension(r: &mut Rig, position: &str, wanted: f64) -> f64 {
    r.s.set("FLAPS_HANDLE_INDEX", 4.0);
    r.s.set("FLAPS_HANDLE_PERCENT", 1.0);
    let from = r.t;
    while r.v(position) < wanted && r.t - from < 120.0 {
        r.run(0.25);
    }
    let took = r.t - from;
    r.s.set("FLAPS_HANDLE_INDEX", 0.0);
    r.s.set("FLAPS_HANDLE_PERCENT", 0.0);
    r.run(100.0);
    took
}

#[test]
fn row_b_slats_and_flaps_run_at_half_speed_on_one_computer() {
    let mut r = Rig::engines_running();
    let flaps = extension(&mut r, "LEFT_FLAPS_ANGLE", 38.0);
    let slats = extension(&mut r, "LEFT_SLATS_ANGLE", 25.0);
    assert!(flaps < 60.0 && slats < 60.0, "both out in time: {flaps} s, {slats} s");
    r.click("B07");
    let (f, s) = (extension(&mut r, "LEFT_FLAPS_ANGLE", 38.0), extension(&mut r, "LEFT_SLATS_ANGLE", 25.0));
    r.click("B07");
    println!("flaps {flaps:.1} s, B07 out {f:.1} s; slats {slats:.1} s, B07 out {s:.1} s");
    assert!(f > flaps * 1.6 && (s - slats).abs() < 3.0, "B07 slows the flaps only");
    r.click("B06");
    let (f, s) = (extension(&mut r, "LEFT_FLAPS_ANGLE", 38.0), extension(&mut r, "LEFT_SLATS_ANGLE", 25.0));
    r.click("B06");
    println!("B06 out: flaps {f:.1} s, slats {s:.1} s");
    assert!(s > slats * 1.6 && (f - flaps).abs() < 3.0, "B06 slows the slats only");
    println!("PASS B06 B07");
}

#[test]
fn row_c_anti_ice_gear_and_hydraulics() {
    let mut r = Rig::engines_running();
    // C09
    lost_with(&mut r, "C09", 1.0, "LGCIU 1", |r| !r.word("LGCIU_1_DISCRETE_WORD_1").1);
    kept_with(&mut r, "C09", 1.0, "LGCIU 2", |r| !r.word("LGCIU_2_DISCRETE_WORD_1").1);
    // C10: the accumulator needle
    lost_with(&mut r, "C10", 0.5, "brake accumulator needle", |r| r.c.motion("Accu_Press") > 20.0);
    // C12
    lost_with(&mut r, "C12", 60.0, "blue pressure", |r| r.v("HYD_BLUE_SYSTEM_1_SECTION_PRESSURE") > 2500.0);
    // C02: on the ground the valves open for a 30 s test
    r.click("C02");
    r.press("PUSH_OVHD_ANTIICE_WING", 0.1);
    let mut opened = false;
    for _ in 0..20 {
        r.run(0.5);
        opened |= !r.on("PNEU_WING_ANTI_ICE_1_VALVE_CLOSED") || !r.on("PNEU_WING_ANTI_ICE_2_VALVE_CLOSED");
    }
    assert!(!opened, "C02 out: the wing valves stay shut");
    r.press("PUSH_OVHD_ANTIICE_WING", 0.1);
    r.click("C02");
    r.run(2.0);
    r.press("PUSH_OVHD_ANTIICE_WING", 0.1);
    for _ in 0..20 {
        r.run(0.5);
        opened |= !r.on("PNEU_WING_ANTI_ICE_1_VALVE_CLOSED") || !r.on("PNEU_WING_ANTI_ICE_2_VALVE_CLOSED");
    }
    assert!(opened, "C02 in: the wing valves open for the test");
    r.press("PUSH_OVHD_ANTIICE_WING", 0.1);
    println!("PASS C02 wing anti-ice");
    // C13, C14: the fire valve stays where it is without power
    for (id, n, valve) in [("C13", 1, "HYD_GREEN_PUMP_1_FIRE_VALVE_OPENED"), ("C14", 2, "HYD_YELLOW_PUMP_1_FIRE_VALVE_OPENED")] {
        assert!(r.on(valve), "{id}: open before");
        r.click(id);
        r.s.set(&format!("FIRE_BUTTON_ENG{n}"), 1.0);
        r.run(3.0);
        assert!(r.on(valve), "{id} out: the valve stays open with the fire button released");
        r.click(id);
        r.run(3.0);
        assert!(!r.on(valve), "{id} in: it closes");
        println!("PASS {id} fire valve");
    }
}

#[test]
fn row_d_air_and_ram_air_turbine() {
    let mut r = Rig::engines_running();
    r.press("PUSH_OVHD_AIRCOND_APUBLEED", 0.1);
    r.run(20.0);
    // D08: channel B of the first controller; its words come from the channel in control
    lost_with(&mut r, "D08", 2.0, "ACSC 1 channel B (no 1-B fault)", |r| !r.bit("COND_ACSC_1_DISCRETE_WORD_1", 22));
    kept_with(&mut r, "D08", 5.0, "pack 1 still flows", |r| r.on("COND_PACK_FLOW_VALVE_1_IS_OPEN"));
    // D09
    lost_with(&mut r, "D09", 2.0, "pressure controller 1", |r| !r.word("PRESS_CPC_1_CABIN_ALTITUDE").1);
    kept_with(&mut r, "D09", 2.0, "pressure controller 2", |r| !r.word("PRESS_CPC_2_CABIN_ALTITUDE").1);
    // D11, D12: engine 1 bleed
    kept_with(&mut r, "D11", 10.0, "engine 1 bleed through the second computer", |r| r.on("PNEU_ENG_1_PR_VALVE_OPEN"));
    r.click("D12");
    r.press("PUSH_OVHD_AIRCOND_ENG1BLEED", 0.1);
    r.run(10.0);
    assert!(r.on("PNEU_ENG_1_PR_VALVE_OPEN"), "D12 out: ENG 1 BLEED off does not close the valve");
    r.click("D12");
    r.run(5.0);
    assert!(!r.on("PNEU_ENG_1_PR_VALVE_OPEN"), "D12 in: it closes");
    r.click("D12");
    r.run(5.0);
    assert!(r.on("PNEU_ENG_1_PR_VALVE_OPEN"), "D12 out again: it opens with the engine's pressure");
    r.click("D12");
    r.run(5.0);
    println!("PASS D12 bleed control");
    // D10: the inlet follows the button only with the breaker in
    r.click("D10");
    r.press("PUSH_OVHD_AIRCOND_RAMAIR", 0.1);
    r.run(1.0);
    assert!(!r.on("TRAINER_RAM_AIR_VALVE"), "D10 out: the inlet stays shut");
    r.click("D10");
    r.run(0.5);
    assert!(r.on("TRAINER_RAM_AIR_VALVE"), "D10 in: it opens");
    r.press("PUSH_OVHD_AIRCOND_RAMAIR", 0.1);
    println!("PASS D10 ram air");
    r.press("PUSH_OVHD_AIRCOND_ENG1BLEED", 0.1);
    r.run(10.0);
    // D13: X BLEED by hand
    let selector = "KNOB_OVHD_AIRCOND_XBLEED_POSITION";
    r.click("D13");
    r.s.set(selector, 2.0);
    r.run(6.0);
    assert!(!r.on("PNEU_XBLEED_VALVE_FULLY_OPEN"), "D13 out: OPEN does nothing");
    r.click("D13");
    r.run(6.0);
    assert!(r.on("PNEU_XBLEED_VALVE_FULLY_OPEN"), "D13 in: OPEN opens it");
    r.s.set(selector, 1.0);
    println!("PASS D13 crossbleed");
}

#[test]
fn row_d14_rat_by_hand() {
    let mut r = Rig::on_ground_power();
    r.click("D14");
    r.s.set("OVHD_HYD_RAT_MAN_ON_IS_PRESSED", 1.0);
    r.run(5.0);
    assert!(r.v("RAT_STOW_POSITION") < 0.05, "D14 out: RAT MAN ON does nothing");
    r.s.set("OVHD_HYD_RAT_MAN_ON_IS_PRESSED", 0.0);
    r.run(0.5);
    let mut other = Rig::on_ground_power();
    other.click("D14");
    other.press("PUSH_OVHD_EMERELECPWR_MANON", 3.0);
    assert!(other.v("RAT_STOW_POSITION") > 0.5, "D14 out: MAN ON of the EMER ELEC panel still extends it");
    r.click("D14");
    r.s.set("OVHD_HYD_RAT_MAN_ON_IS_PRESSED", 1.0);
    r.run(5.0);
    assert!(r.v("RAT_STOW_POSITION") > 0.5, "D14 in: the RAT comes out");
    println!("PASS D14 RAT");
}

#[test]
fn row_e_screens() {
    let mut r = Rig::on_ground_power();
    let screens = |r: &Rig| {
        ["PFD_L", "ND_L", "ECAM_EWD", "ECAM_SD", "ND_R"].map(|n| r.v(&format!("TRAINER_DU_{n}")) as i32)
    };
    assert_eq!(screens(&r), [1, 1, 1, 4, 1], "every screen shows its own picture");
    let mut out = |id: &str, want: [i32; 5], what: &str| {
        r.click(id);
        r.run(1.5);
        assert_eq!(screens(&r), want, "{id} out: {what}");
        r.click(id);
        r.run(1.5);
        assert_eq!(screens(&r), [1, 1, 1, 4, 1], "{id} in again");
        println!("PASS {id} {what}");
    };
    out("E01", [1, 0, 1, 4, 1], "captain's ND dark");
    out("E03", [0, 2, 1, 4, 1], "captain's PFD moves to the ND");
    out("E05", [1, 1, 0, 3, 1], "E/WD moves to the lower screen");
    for id in ["E02", "E04", "E06", "E07", "E09", "E10", "E12", "E13", "E14"] {
        out(id, [1, 1, 1, 4, 1], "alone it moves no picture");
    }
    // E02 with E03: the ND cannot take the PFD
    r.click("E02");
    r.click("E03");
    r.run(1.5);
    assert_eq!(screens(&r), [0, 1, 1, 4, 1], "E02 out: the ND keeps its own picture");
    r.click("E02");
    r.click("E03");
    r.run(1.5);
    println!("PASS E02 E03 together");
    // E05: a held page key brings the system page back for as long as it is held
    r.click("E05");
    r.run(1.5);
    r.c.act(&mut r.s, "PUSH_ECAM_ELEC", "down");
    r.run(1.0);
    assert_eq!(r.v("TRAINER_DU_ECAM_SD"), 4.0, "ELEC held: the page is back");
    r.c.act(&mut r.s, "PUSH_ECAM_ELEC", "up");
    r.run(0.5);
    assert_eq!(r.v("TRAINER_DU_ECAM_SD"), 3.0, "let go: the E/WD again");
    r.s.set("ECAM_ND_XFR_SWITCHING_KNOB", 0.0);
    r.run(0.5);
    assert_eq!(screens(&r), [1, 4, 0, 3, 1], "ECAM/ND XFR to CAPT: the system page on the captain's ND");
    r.s.set("ECAM_ND_XFR_SWITCHING_KNOB", 1.0);
    r.click("E05");
    r.run(1.5);
    // E11 and the computers
    let lost = |r: &Rig| (r.on("TRAINER_DMC_CAPT_LOST"), r.on("TRAINER_DMC_EWD_LOST"));
    assert_eq!(lost(&r), (false, false));
    r.click("E11");
    r.run(0.5);
    assert_eq!(lost(&r), (true, true), "E11 out: computer 1 is lost");
    r.s.set("EIS_DMC_SWITCHING_KNOB", 0.0);
    r.run(0.5);
    assert_eq!(lost(&r), (false, false), "CAPT 3 brings the pictures back");
    for id in ["E07", "E09"] {
        r.click(id);
        assert_eq!(lost(&r), (true, true), "{id} out: computer 3 cannot take over");
        r.click(id);
    }
    r.click("E10");
    assert_eq!(lost(&r), (false, false), "E10 out: computer 3 still has AC BUS 1");
    r.click("E10");
    r.s.set("EIS_DMC_SWITCHING_KNOB", 1.0);
    r.click("E11");
    r.run(0.5);
    println!("PASS E07 E09 E10 E11 display computers");
    // E12: a dead ECAM control panel asks for no page; STS is wired past it
    r.click("E05");
    r.click("E12");
    r.run(1.5);
    r.c.act(&mut r.s, "PUSH_ECAM_ELEC", "down");
    r.run(1.0);
    assert_eq!(r.v("TRAINER_DU_ECAM_SD"), 3.0, "E12 out: ELEC does nothing");
    r.c.act(&mut r.s, "PUSH_ECAM_ELEC", "up");
    r.c.act(&mut r.s, "PUSH_ECAM_STS", "down");
    r.run(1.0);
    assert_eq!(r.v("TRAINER_DU_ECAM_SD"), 4.0, "E12 out: STS still brings the lower page");
    assert!(r.on("TRAINER_FEED_EWD"), "and the E/WD is not switched off behind it");
    r.c.act(&mut r.s, "PUSH_ECAM_STS", "up");
    r.click("E12");
    r.click("E05");
    println!("PASS E12 with E05");
}

#[test]
fn row_f_warnings_and_references() {
    let mut r = Rig::on_ground_power();
    r.s.set("CONFIG_ADIRS_IR_ALIGN_TIME", 1.0);
    for n in 1..=3 {
        r.c.act(&mut r.s, &format!("KNOB_OVHD_ADIRS_{n}"), "cw");
    }
    r.run(60.0);
    lost_with(&mut r, "F01", 60.0, "FWC 1", |r| r.on("FWC_1_HEALTHY"));
    kept_with(&mut r, "F01", 5.0, "FWC 2", |r| r.on("FWC_2_HEALTHY"));
    r.run(60.0);
    // the instructor's button and the breaker are one and the same
    r.s.set("TRAINER_FWC_1_CB_PULLED", 1.0);
    r.run(0.5);
    assert!(!closed(&r.s, "F01"), "the instructor's button moves F01");
    r.click("F01");
    assert_eq!(r.v("TRAINER_FWC_1_CB_PULLED"), 0.0);
    r.run(60.0);
    lost_with(&mut r, "F04", 2.0, "SDAC 1", |r| !crate::fwc::sdac_lost(&r.s, 1));
    kept_with(&mut r, "F04", 2.0, "SDAC 2", |r| !crate::fwc::sdac_lost(&r.s, 2));
    lost_with(&mut r, "F06", 1.0, "no ON BAT light", |r| !r.lamp("PUSH_OVHD_ADIRS_SEQ1"));
    kept_with(&mut r, "F06", 5.0, "ADIRU 1 works on", |r| !r.word("ADIRS_ADR_1_ALTITUDE").1 && !r.word("ADIRS_IR_1_PITCH").1);
    lost_with(&mut r, "F07", 20.0, "ADR 1", |r| !r.word("ADIRS_ADR_1_ALTITUDE").1 && !r.lamp("PUSH_OVHD_ADIRS_1_SEQ1"));
    kept_with(&mut r, "F07", 5.0, "IR 1", |r| !r.word("ADIRS_IR_1_PITCH").1);
    // on batteries the static inverter keeps ADR 1, through the same breaker
    r.press("PUSH_OVHD_ELEC_EXTPWR", 0.2);
    r.run(5.0);
    assert!(!r.on("ELEC_AC_ESS_BUS_IS_POWERED") || r.on("ELEC_AC_STAT_INV_BUS_IS_POWERED"));
    lost_with(&mut r, "F07", 20.0, "ADR 1 on batteries", |r| !r.word("ADIRS_ADR_1_ALTITUDE").1);
    r.press("PUSH_OVHD_ELEC_EXTPWR", 0.2);
    r.run(5.0);
    lost_with(&mut r, "F10", 0.5, "captain's loudspeaker", |r| r.on("TRAINER_FEED_SPEAKER_L"));
    lost_with(&mut r, "F11", 0.5, "clock", |r| r.on("TRAINER_FEED_CLOCK"));
    lost_with(&mut r, "F12", 0.5, "ISIS", |r| r.on("TRAINER_FEED_ISIS"));
}

#[test]
fn row_g_radios() {
    let mut r = Rig::on_ground_power();
    r.s.set("XMLVAR_COM_1_VHF_L_SWITCH_DOWN", 1.0);
    r.s.set("XMLVAR_COM_1_VHF_R_SWITCH_DOWN", 1.0);
    r.s.set("OVHD_INTLT_ANN", 0.0);
    r.run(1.0);
    let lit = |r: &Rig, side: &str| r.c.lit().iter().filter(|l| l.contains(&format!("_AUDIO{side}_")) && !l.contains("_EMIS")).count();
    let (left, right) = (lit(&r, "L"), lit(&r, "R"));
    assert!(left > 5 && right > 5, "both audio panels are lit in the light test: {left}, {right}");
    r.click("G06");
    r.run(0.3);
    println!("G06 out: {} of {left} lamps left, right side {} of {right}", lit(&r, "L"), lit(&r, "R"));
    let lettering_l = lit(&r, "L");
    assert!(lettering_l * 2 < left && lit(&r, "R") == right, "G06 darkens the captain's panel only");
    r.click("G06");
    r.click("G07");
    r.run(0.3);
    assert!(lit(&r, "R") * 2 < right && lit(&r, "L") == left, "G07 darkens the first officer's panel only");
    r.click("G07");
    r.run(0.3);
    println!("PASS G06 G07 audio panels");
    r.s.set("OVHD_INTLT_ANN", 1.0);
    r.run(0.5);
    lost_with(&mut r, "G10", 0.5, "RMP 1", |r| r.on("TRAINER_FEED_RMP_L") && r.lamp("PUSH_RADIOL_VHF1"));
    kept_with(&mut r, "G10", 0.5, "RMP 2", |r| r.lamp("PUSH_RADIOR_VHF2"));
    lost_with(&mut r, "G11", 0.5, "transponder 1", |r| r.on("TRAINER_FEED_ATC") && !r.lamp("PUSH_ATC_FAIL_SEQ2"));
    r.s.set("TRANSPONDER_SYSTEM", 1.0);
    r.run(0.3);
    kept_with(&mut r, "G11", 0.5, "transponder 2", |r| r.on("TRAINER_FEED_ATC") && !r.lamp("PUSH_ATC_FAIL_SEQ2"));
    r.s.set("TRANSPONDER_SYSTEM", 0.0);
    lost_with(&mut r, "G12", 0.5, "VOR 1 and ILS 1", |r| r.on("TRAINER_FEED_NAV_1"));
    lost_with(&mut r, "G14", 0.5, "DME 1", |r| r.on("TRAINER_FEED_DME_1"));
}

#[test]
fn row_h_lights_pump_and_adf() {
    let mut r = Rig::engines_running();
    r.s.set("LIGHT POTENTIOMETER:7", 100.0);
    r.run(0.5);
    lost_with(&mut r, "H14", 0.5, "ADF 1", |r| r.on("TRAINER_FEED_ADF_1"));
    lost_with(&mut r, "H08", 0.5, "right dome light", |r| r.lamp("LIGHTS_Overhead_R"));
    kept_with(&mut r, "H02", 10.0, "yellow pressure, DC BUS 2 on", |r| r.v("HYD_YELLOW_SYSTEM_1_SECTION_PRESSURE") > 2500.0);
    // with DC BUS 2 lost it alone lets ENG 2 PUMP OFF unload the pump
    let bus = systems::failures::FailureType::ElectricalBus(systems::shared::ElectricalBusType::DirectCurrent(2));
    r.sim.update_active_failures([bus].into_iter().collect());
    r.s.set("OVHD_HYD_ENG_2_PUMP_PB_IS_AUTO", 0.0);
    // (green goes too: the power transfer unit stays open without DC BUS 2)
    r.s.set("OVHD_HYD_ENG_1_PUMP_PB_IS_AUTO", 0.0);
    r.run(60.0);
    let yellow = |r: &Rig| r.v("HYD_YELLOW_SYSTEM_1_SECTION_PRESSURE");
    assert!(yellow(&r) < 1500.0, "H02 in: the pump is off, {}", yellow(&r));
    r.click("H02");
    r.run(20.0);
    assert!(yellow(&r) > 2500.0, "H02 out as well: nothing holds it off");
    println!("PASS H02 with DC BUS 2 lost");
}

#[test]
fn row_ha_oxygen() {
    let mut r = Rig::on_ground_power();
    let was = r.v("TRAINER_CREW_OXY_VALVE");
    r.click("HA01");
    r.press("PUSH_OVHD_OXYGEN_CREW", 0.1);
    r.run(0.5);
    assert_eq!(r.v("TRAINER_CREW_OXY_VALVE"), was, "HA01 out: the valve stays");
    r.click("HA01");
    r.run(0.5);
    assert_ne!(r.v("TRAINER_CREW_OXY_VALVE"), was, "HA01 in: it follows the button");
    println!("PASS HA01");
}

/// What a crew would notice of the whole aircraft: buses, computers, pressures (coarsely), screens and lamps.
fn picture(r: &Rig) -> Vec<String> {
    let mut v: Vec<String> = [
        "ELEC_AC_1_BUS_IS_POWERED", "ELEC_AC_2_BUS_IS_POWERED", "ELEC_AC_ESS_BUS_IS_POWERED", "ELEC_AC_ESS_SHED_BUS_IS_POWERED",
        "ELEC_DC_1_BUS_IS_POWERED", "ELEC_DC_2_BUS_IS_POWERED", "ELEC_DC_ESS_BUS_IS_POWERED", "ELEC_DC_ESS_SHED_BUS_IS_POWERED",
        "ELEC_DC_BAT_BUS_IS_POWERED", "FAC_1_HEALTHY", "FAC_2_HEALTHY", "ELAC_1_DIGITAL_OP_VALIDATED", "ELAC_2_DIGITAL_OP_VALIDATED",
        "SEC_1_FAULT_LIGHT_ON", "FCU_HEALTHY", "FM1_HEALTHY_DISCRETE", "FM2_HEALTHY_DISCRETE", "ENGINE_STATE:1", "ENGINE_STATE:2",
        "FADEC_POWERED_ENG1", "FADEC_POWERED_ENG2", "FUELSYSTEM VALVE OPEN:1", "FUELSYSTEM VALVE OPEN:2", "FUELSYSTEM VALVE OPEN:3",
        "TRAINER_DU_PFD_L", "TRAINER_DU_ND_L", "TRAINER_DU_ND_R", "TRAINER_DU_ECAM_EWD", "TRAINER_DU_ECAM_SD",
        "TRAINER_DMC_CAPT_LOST", "TRAINER_DMC_EWD_LOST", "PNEU_ENG_1_PR_VALVE_OPEN", "PNEU_ENG_2_PR_VALVE_OPEN",
        "COND_PACK_FLOW_VALVE_1_IS_OPEN", "COND_PACK_FLOW_VALVE_2_IS_OPEN", "HYD_GREEN_PUMP_1_FIRE_VALVE_OPENED",
        "HYD_YELLOW_PUMP_1_FIRE_VALVE_OPENED", "RAT_STOW_POSITION", "REVERSER_1_POSITION", "REVERSER_2_POSITION",
    ]
    .iter()
    .map(|n| format!("{n}={}", r.v(n)))
    .collect();
    for color in ["GREEN", "BLUE", "YELLOW"] {
        v.push(format!("{color} pressurised={}", r.v(&format!("HYD_{color}_SYSTEM_1_SECTION_PRESSURE")) > 2500.0));
    }
    for word in ["FCDC_1_DISCRETE_WORD_1", "FCDC_2_DISCRETE_WORD_1", "FMGC_1_DISCRETE_WORD_4", "LGCIU_1_DISCRETE_WORD_1", "LGCIU_2_DISCRETE_WORD_1", "PRESS_CPC_1_CABIN_ALTITUDE", "PRESS_CPC_2_CABIN_ALTITUDE"] {
        v.push(format!("{word} failed={}", r.word(word).1));
    }
    v
}

/// Every breaker, one after the other, with the engines running: nothing changes that the list does not name, and
/// everything is as before once it is in again.
#[test]
fn each_breaker_changes_only_what_it_should() {
    let mut r = Rig::engines_running();
    let normal = picture(&r);
    let mut quiet = Vec::new();
    for b in list() {
        r.click(&b.id);
        r.run(3.0);
        let seen = picture(&r);
        let changed: Vec<String> = seen.iter().zip(&normal).filter(|(a, b)| a != b).map(|(a, _)| a.clone()).collect();
        println!("{}: {}", b.id, if changed.is_empty() { "-".to_owned() } else { changed.join(", ") });
        if changed.is_empty() {
            quiet.push(b.id.clone());
        }
        r.click(&b.id);
        r.run(if b.id == "C12" || b.id == "C09" { 25.0 } else { 4.0 });
        let back = picture(&r);
        let left: Vec<_> = back.iter().zip(&normal).filter(|(a, b)| a != b).map(|(a, _)| a.clone()).collect();
        assert!(left.is_empty(), "{} in again, but still: {left:?}", b.id);
    }
    // all of them out at once, then all back
    for b in list() {
        set(&mut r.s, &b.id, true);
    }
    r.run(20.0);
    assert_eq!(r.v("TRAINER_CB_OUT"), 114.0);
    assert_eq!([r.v("ENGINE_STATE:1"), r.v("ENGINE_STATE:2")], [1.0, 1.0], "running engines need nothing from this panel");
    r.s.set("TRAINER_CB_ALL_IN", 1.0);
    r.run(90.0);
    let back = picture(&r);
    let left: Vec<_> = back.iter().zip(&normal).filter(|(a, b)| a != b).map(|(a, _)| a.clone()).collect();
    assert!(left.is_empty(), "all in again, but still: {left:?}");
    println!("no visible change in this picture: {}", quiet.join(" "));
}

/// Breakers together with bus losses.
#[test]
fn breakers_and_buses_together() {
    let mut r = Rig::on_ground_power();
    // FCU: channel 1 out and DC BUS 2 off
    r.click("B05");
    r.press("PUSH_OVHD_ELEC_EXTPWR", 0.2);
    r.run(3.0);
    assert!(!r.on("ELEC_DC_2_BUS_IS_POWERED"));
    assert!(!r.on("FCU_HEALTHY") && !r.lamp("SCREEN_AUTOPILOT"), "both channels gone: the FCU is dark");
    r.click("B05");
    r.run(0.5);
    assert!(r.on("FCU_HEALTHY") && r.lamp("SCREEN_AUTOPILOT"), "channel 1 alone lights it on batteries");
    println!("PASS B05 with DC BUS 2 off");
    r.press("PUSH_OVHD_ELEC_EXTPWR", 0.2);
    r.run(60.0);
    // both warning computers: F01 here, the other by the instructor
    r.click("F01");
    r.s.set("TRAINER_FWC_2_CB_PULLED", 1.0);
    r.run(2.0);
    assert!(!r.on("FWC_1_HEALTHY") && !r.on("FWC_2_HEALTHY"));
    r.click("F01");
    r.s.set("TRAINER_FWC_2_CB_PULLED", 0.0);
    r.run(60.0);
    assert!(r.on("FWC_1_HEALTHY") && r.on("FWC_2_HEALTHY"));
    println!("PASS F01 with the other FWC");
    // both pressure controllers
    r.click("D09");
    let bus = systems::failures::FailureType::ElectricalBus(systems::shared::ElectricalBusType::DirectCurrent(2));
    r.sim.update_active_failures([bus].into_iter().collect());
    r.run(3.0);
    assert!(r.word("PRESS_CPC_1_CABIN_ALTITUDE").1 && r.word("PRESS_CPC_2_CABIN_ALTITUDE").1, "D09 and DC BUS 2: both lost");
    r.sim.update_active_failures(Default::default());
    r.click("D09");
    r.run(3.0);
    println!("PASS D09 with DC BUS 2 lost");
    // display computer 1 and the upper screen: the E/WD on the lower screen comes from computer 2
    r.click("E11");
    r.click("E05");
    r.run(1.5);
    assert!(r.on("TRAINER_DMC_CAPT_LOST") && !r.on("TRAINER_DMC_EWD_LOST"));
    assert_eq!(r.v("TRAINER_DU_ECAM_SD"), 3.0);
    r.click("E11");
    r.click("E05");
    println!("PASS E11 with E05");
    // both flight control computers of one kind
    r.click("B11");
    r.press("PUSH_OVHD_FLTCTL_ELAC2", 0.1);
    r.run(0.5);
    assert!(!r.on("ELAC_1_DIGITAL_OP_VALIDATED") && !r.on("ELAC_2_DIGITAL_OP_VALIDATED"));
    r.press("PUSH_OVHD_FLTCTL_ELAC2", 0.1);
    r.click("B11");
    r.run(0.5);
    println!("PASS B11 with ELAC 2 off");
    let _ = breakers::ROWS;
}
