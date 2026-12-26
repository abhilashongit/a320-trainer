//! Runs FlyByWire's A320 systems outside Flight Simulator and talks to the 3D app over local UDP.
//!
//! Protocol (text, one command per line):
//!   app -> bridge   act <down|up|cw|ccw|push|pull> <cockpit part>
//!                   set <value> <variable name>
//!                   sub <variable name>
//!                   key <value> <event> | h <event>     (raised by a display)
//!                   hello | snapshot | ping | quit
//!   bridge -> app   <value>\t<variable name>      (all subscribed variables, 20 Hz)
//!                   @L|@A|@V\t<part>\t<value>     (lights, positions, visibility, on change)
//!                   @S\t<sound>\t<part>  and  @H\t<instrument event>
//! displays also send  play <sound>  for a sound without a place in the cockpit
//! Modes: `--list` prints every variable name; `--port N` serves.

mod breakers;
#[cfg(test)]
mod breaker_tests;
#[cfg(test)]
mod flight_tests;
mod cockpit;
mod check;
mod elec;
mod engine_model;
mod thrust;
mod engines;
mod flight_controls;
mod fwc;
mod mcdu;
mod rpn;
mod sim;

use a320_systems::A320;
use cockpit::Cockpit;
use std::collections::{HashMap, HashSet};
use std::net::{SocketAddr, UdpSocket};
use std::time::{Duration, Instant};
use systems::simulation::{
    Simulation, SimulatorReaderWriter, StartState, VariableIdentifier, VariableRegistry,
};

#[derive(Default)]
struct Client {
    subscribed: HashSet<String>,
    /// wants lights, positions and sounds
    cockpit: bool,
    /// number of the last batch of changes this client sent, or 0
    mark: u64,
}

#[derive(Default)]
pub struct Store {
    ids: HashMap<String, VariableIdentifier>,
    values: HashMap<VariableIdentifier, f64>,
}

impl Store {
    fn id(&mut self, name: &str) -> VariableIdentifier {
        let next = self.ids.len();
        *self
            .ids
            .entry(name.to_ascii_uppercase())
            .or_insert_with(|| VariableIdentifier::new(next))
    }
    pub fn set(&mut self, name: &str, value: f64) {
        let id = self.id(name);
        self.values.insert(id, value);
    }
    #[cfg(test)]
    pub fn snapshot(&self) -> Vec<(VariableIdentifier, u64)> {
        let mut v: Vec<_> = self.values.iter().filter(|(_, v)| **v != 0.0).map(|(k, v)| (*k, v.to_bits())).collect();
        v.sort_by_key(|(k, _)| format!("{k:?}"));
        v
    }
    pub fn value(&self, name: &str) -> f64 {
        self.ids
            .get(&name.to_ascii_uppercase())
            .and_then(|id| self.values.get(id))
            .copied()
            .unwrap_or(0.0)
    }
}

impl VariableRegistry for Store {
    fn get(&mut self, name: String) -> VariableIdentifier {
        self.id(&name)
    }
    fn get_unprefixed(&mut self, name: String) -> VariableIdentifier {
        self.id(&name)
    }
}

impl SimulatorReaderWriter for Store {
    fn read(&mut self, id: &VariableIdentifier) -> f64 {
        self.values.get(id).copied().unwrap_or(0.0)
    }
    fn write(&mut self, id: &VariableIdentifier, value: f64) {
        self.values.insert(*id, value);
    }
}

/// The aircraft parked at a gate in Ljubljana on a mild day.
fn parked_environment(store: &mut Store) {
    for (name, value) in [
        ("IS_READY", 1.0),
        // the ambient light the tablet's sensor reads, until the app says otherwise
        ("GLASSCOCKPIT AUTOMATIC BRIGHTNESS", 72.0),
        ("SIM ON GROUND", 1.0),
        // what the engine sounds scale with: the aircraft is parked and nothing moves it
        ("AIRSPEED TRUE:1", 0.0),
        ("AIRSPEED INDICATED:1", 0.0),
        ("PLANE ALT ABOVE GROUND:1", 0.0),
        ("TURB ENG REVERSE NOZZLE PERCENT:1", 0.0),
        ("TURB ENG REVERSE NOZZLE PERCENT:2", 0.0),
        ("LEADING EDGE FLAPS LEFT PERCENT", 0.0),
        // the sound settings of the aircraft's own tablet: 0 is its default
        ("SOUND_INTERIOR_ENGINE", 0.0),
        ("SOUND_EXTERIOR_MASTER", 0.0),
        ("CRANK_PHASE_SKIPPED", 1.0), // FlyByWire's cold and dark flights start with it set; it picks the start-up "boom"
        ("AMBIENT TEMPERATURE", 12.0),
        ("TOTAL AIR TEMPERATURE", 12.0),
        ("AMBIENT PRESSURE", 28.6),
        ("AMBIENT DENSITY", 0.00228),
        ("PRESSURE ALTITUDE", 1273.0),
        ("PLANE LATITUDE", 46.224),
        ("PLANE LONGITUDE", 14.456),
        ("PLANE ALTITUDE", 1273.0),
        ("PLANE HEADING DEGREES TRUE", 34.0),
        ("PLANE HEADING DEGREES MAGNETIC", 29.0),
        ("MAGVAR", 5.0),
        ("GROUND ALTITUDE", 1273.0),
        ("INDICATED ALTITUDE", 1273.0),
        ("SEA LEVEL PRESSURE", 1013.0),
        ("TOTAL WEIGHT", 132000.0),
        // weight on all three wheels
        ("CONTACT POINT COMPRESSION", 40.0),
        ("CONTACT POINT COMPRESSION:1", 40.0),
        ("CONTACT POINT COMPRESSION:2", 40.0),
        ("FWC_FLIGHT_PHASE", 1.0),
        // gate setup: some fuel in the wings and ground power plugged in
        ("FUEL TANK LEFT MAIN QUANTITY", 900.0),
        ("FUEL TANK RIGHT MAIN QUANTITY", 900.0),
        ("EXT_PWR_AVAIL:1", 1.0),
        // jet fuel, in kilograms per US gallon (the displays and the warning computer ask for this)
        ("FUEL WEIGHT PER GALLON", 3.039),
        // normal cold-and-dark positions of the pushbuttons that are not wired yet
        ("OVHD_ELEC_BUS_TIE_PB_IS_AUTO", 1.0),
        ("OVHD_ELEC_AC_ESS_FEED_PB_IS_NORMAL", 1.0),
        ("OVHD_ELEC_ENG_GEN_1_PB_IS_ON", 1.0),
        ("OVHD_ELEC_ENG_GEN_2_PB_IS_ON", 1.0),
        ("OVHD_ELEC_APU_GEN_PB_IS_ON", 1.0),
        ("OVHD_ELEC_GALY_AND_CAB_PB_IS_AUTO", 1.0),
        ("OVHD_ELEC_COMMERCIAL_PB_IS_ON", 1.0),
        ("GEAR HANDLE POSITION", 1.0),
        ("GEAR_LEVER_POSITION_REQUEST", 1.0),
        ("GENERAL ENG MASTER ALTERNATOR:1", 1.0),
        ("GENERAL ENG MASTER ALTERNATOR:2", 1.0),
        ("APU GENERATOR SWITCH:1", 1.0),
        ("APU GENERATOR SWITCH", 1.0),
        ("TURB ENG IGNITION SWITCH EX1:1", 1.0),
        ("TURB ENG IGNITION SWITCH EX1:2", 1.0),
        ("ANTISKID BRAKES ACTIVE", 1.0),
        // no terrain picture: the ND shows its elevation figures only when they are zero or above
        ("EGPWC_ND_L_TERRAIN_MIN_ELEVATION", -1.0),
        ("EGPWC_ND_L_TERRAIN_MAX_ELEVATION", -1.0),
        ("EGPWC_ND_R_TERRAIN_MIN_ELEVATION", -1.0),
        ("EGPWC_ND_R_TERRAIN_MAX_ELEVATION", -1.0),
        // seen from inside the cockpit
        ("CAMERA STATE", 2.0),
        // exterior light switches as found on arrival: strobes automatic, others off, landing lights retracted
        ("LIGHTING_STROBE_0", 1.0),
        ("STROBE_0_AUTO", 1.0),
        ("LIGHTING_LANDING_1", 2.0),
        ("LIGHTING_LANDING_2", 2.0),
        ("LIGHTING_LANDING_3", 2.0),
        // radios and transponder as found on arrival
        ("COM ACTIVE FREQUENCY:1", 118_000_000.0),
        ("COM STANDBY FREQUENCY:1", 121_900_000.0),
        ("COM ACTIVE FREQUENCY:2", 121_500_000.0),
        ("COM STANDBY FREQUENCY:2", 124_000_000.0),
        ("TRANSPONDER CODE:1", 8192.0),
        // flight control unit and altimeter setting on arrival at the aircraft
        ("TRAINER_FCU_SPD", 100.0),
        ("TRAINER_FCU_ALT", 100.0),
        ("TRAINER_EFIS_L_BARO_HPA", 1013.0),
        ("TRAINER_EFIS_R_BARO_HPA", 1013.0),
    ] {
        store.set(name, value);
    }
    // FlyByWire's own cold-and-dark state at the gate
    let cold: HashMap<String, f64> =
        serde_json::from_str(include_str!("../coldstate.json")).expect("cold state is valid");
    for (name, value) in cold {
        store.set(cockpit::local_name(&name), value);
    }
    // thrust levers at IDLE (lever position 25 of 0..100 is the idle gate; 0 is full reverse)
    for n in 1..=2 {
        store.set(&format!("AUTOTHRUST_TLA:{n}"), 0.0);
        store.set(&format!("3D_THROTTLE_LEVER_POSITION_{n}"), 25.0);
        // detent number the model's reverse latch follows: 1 is IDLE
        store.set(&format!("XMLVAR_Throttle{n}Position"), 1.0);
    }
    store.set("ELEC_MAINT_BUS_SWITCH_IS_ON", 0.0);
    // display brightness knobs up, panel and flood lighting half way; the dome lamps (7) and the two
    // reading lamps (96, 97) off, as the switches show on arrival
    for i in 0..100 {
        let level = match i {
            7 | 96 | 97 => 0.0,
            88..=95 => 100.0,
            _ => 50.0,
        };
        store.set(&format!("LIGHT POTENTIOMETER:{i}"), level);
    }
}

pub fn build() -> (Simulation<A320>, Store) {
    let mut store = Store::default();
    let sim = Simulation::new(StartState::Apron, A320::new, &mut store);
    parked_environment(&mut store);
    elec::init(&mut store, batteries_as_found());
    breakers::init(&mut store);
    (sim, store)
}

/// Resting voltages of the two batteries: A320_BAT="25.2,26.6" chooses them, otherwise they vary by the day.
fn batteries_as_found() -> [f64; 2] {
    if let Ok(text) = std::env::var("A320_BAT") {
        let v: Vec<f64> = text.split(',').filter_map(|p| p.trim().parse().ok()).collect();
        if v.len() == 2 {
            return [v[0], v[1]];
        }
    }
    let seed = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0);
    elec::found_at_the_gate(seed)
}

/// One step of the aircraft: FlyByWire's systems, then the trainer's own battery and warning computer models.
fn advance(sim: &mut Simulation<A320>, store: &mut Store, delta: Duration, time: f64) {
    sim.tick(delta, time, store);
    elec::update(store, delta.as_secs_f64());
    breakers::update(store, delta.as_secs_f64());
    engines::update(store, delta.as_secs_f64());
    flight_controls::update(store, delta.as_secs_f64());
    fwc::update(store, delta.as_secs_f64());
    mcdu::update(store);
}

/// The control panel computer samples its keys about twenty times a second, and a trackpad tap can press
/// and release inside one sample. A release is therefore passed on no sooner than this after its press.
const ECP_KEY_MIN_HOLD: f64 = 0.2;

#[derive(Default)]
struct KeyHold {
    pressed: HashMap<String, f64>,
    waiting: Vec<(f64, String)>,
}

impl KeyHold {
    fn pass(&mut self, events: Vec<String>, time: f64) -> Vec<String> {
        let mut out = Vec::with_capacity(events.len());
        for line in events {
            let ecp = line.strip_prefix("@H\tA32NX_ECP_").map(str::to_owned);
            if let Some(key) = ecp.as_deref().and_then(|k| k.strip_suffix("_PRESSED")) {
                // pressed again before the last release went out: the key simply stays down
                self.waiting.retain(|(_, l)| !l.ends_with(&format!("_ECP_{key}_RELEASED")));
                self.pressed.insert(key.to_owned(), time);
            } else if let Some(key) = ecp.as_deref().and_then(|k| k.strip_suffix("_RELEASED")) {
                if let Some(at) = self.pressed.remove(key) {
                    if time - at < ECP_KEY_MIN_HOLD {
                        self.waiting.push((at + ECP_KEY_MIN_HOLD, line));
                        continue;
                    }
                }
            }
            out.push(line);
        }
        self.waiting.retain(|(due, line)| {
            let wait = *due > time;
            if !wait {
                out.push(line.clone());
            }
            wait
        });
        out
    }
}

/// With the ECAM control panel failed, only the keys wired straight to the warning and display computers
/// still work: CLR, RCL, STS, EMER CANC and ALL (FCOM DSC-31-30).
fn lost_with_ecp(line: &str) -> bool {
    line.strip_prefix("@H\tA32NX_ECP_")
        .is_some_and(|key| !["CLR_", "RCL_", "STS_", "EMER_CANCEL_", "ALL_"].iter().any(|k| key.starts_with(k)))
}

/// A FlyByWire failure by name, for the test runner: "Generator:1", "ApuGenerator", "TransformerRectifier:2",
/// "AcBus:1", "DcBus:1", "Fire:Engine1", "Fire:Apu", "FireLoop:A:Engine1", "Reservoir:Green", "ReservoirAir:Yellow",
/// "EnginePumpOverheat:1", "ElecPumpOverheat:Yellow", "BrakeAccumulatorGas", "StaticInverter".
fn failure(name: &str) -> Option<systems::failures::FailureType> {
    use systems::failures::FailureType as F;
    use systems::shared::{AirbusElectricPumpId, AirbusEngineDrivenPumpId, ElectricalBusType, FireDetectionLoopID, FireDetectionZone, HydraulicColor};
    let p: Vec<&str> = name.split(':').collect();
    let n = |i: usize| p.get(i).and_then(|v| v.parse::<usize>().ok());
    let zone = |v: &str| match v { "Apu" => Some(FireDetectionZone::Apu), "Engine1" => Some(FireDetectionZone::Engine(1)), "Engine2" => Some(FireDetectionZone::Engine(2)), _ => None };
    let color = |v: &str| match v { "Green" => Some(HydraulicColor::Green), "Blue" => Some(HydraulicColor::Blue), "Yellow" => Some(HydraulicColor::Yellow), _ => None };
    Some(match p[0] {
        "Generator" => F::Generator(n(1)?),
        "ApuGenerator" => F::ApuGenerator(1),
        "TransformerRectifier" => F::TransformerRectifier(n(1)?),
        "StaticInverter" => F::StaticInverter,
        "AcBus" => F::ElectricalBus(ElectricalBusType::AlternatingCurrent(n(1)? as u8)),
        "DcBus" => F::ElectricalBus(ElectricalBusType::DirectCurrent(n(1)? as u8)),
        "Fire" => F::SetOnFire(zone(p.get(1)?)?),
        "FireLoop" => F::FireDetectionLoop(if *p.get(1)? == "A" { FireDetectionLoopID::A } else { FireDetectionLoopID::B }, zone(p.get(2)?)?),
        "Reservoir" => F::ReservoirLeak(color(p.get(1)?)?),
        "ReservoirAir" => F::ReservoirAirLeak(color(p.get(1)?)?),
        "EnginePumpOverheat" => F::EnginePumpOverheat(if n(1)? == 1 { AirbusEngineDrivenPumpId::Green } else { AirbusEngineDrivenPumpId::Yellow }),
        "ElecPumpOverheat" => F::ElecPumpOverheat(match *p.get(1)? { "Blue" => AirbusElectricPumpId::Blue, "Yellow" => AirbusElectricPumpId::Yellow, _ => AirbusElectricPumpId::Green }),
        "BrakeAccumulatorGas" => F::BrakeAccumulatorGasLeak,
        _ => return None,
    })
}

/// Test runner: `--scenario <file.json>` plays a script of cockpit actions in fast time and prints sampled
/// values as JSON lines. Steps: ["set", name, value], ["act", node, action], ["click", node, hold_s],
/// ["run", seconds], ["label", text], ["sample"]. "watch" lists the values to print, "every" the period in s.
fn scenario(path: &str) {
    let text = std::fs::read_to_string(path).expect("cannot read the scenario file");
    let spec: serde_json::Value = serde_json::from_str(&text).expect("the scenario is not valid JSON");
    let (mut sim, mut store) = build();
    let mut cockpit = Cockpit::load();
    let mut check = check::Check::default();
    let watch: Vec<String> = spec["watch"].as_array().map(|a| a.iter().filter_map(|v| v.as_str().map(str::to_owned)).collect()).unwrap_or_default();
    let every = spec["every"].as_f64().unwrap_or(1.0);
    let mut t = 10.0;
    let mut clock = 0.0;
    let mut next = 0.0;
    let mut label = String::new();
    let mut failures: rustc_hash::FxHashSet<systems::failures::FailureType> = Default::default();
    let print = |store: &mut Store, clock: f64, label: &str| {
        let mut row = serde_json::Map::new();
        row.insert("t".into(), serde_json::json!((clock * 100.0f64).round() / 100.0));
        row.insert("label".into(), serde_json::json!(label));
        for name in &watch {
            row.insert(name.clone(), serde_json::json!(store.value(name)));
        }
        println!("{}", serde_json::Value::Object(row));
    };
    let mut tick = |sim: &mut Simulation<A320>, store: &mut Store, cockpit: &mut Cockpit, check: &mut check::Check, t: &mut f64| {
        *t += 0.05;
        advance(sim, store, Duration::from_millis(50), *t);
        check.update(store, 0.05, &mut cockpit.out.lines);
        cockpit.tick(store, *t);
        cockpit.out.lines.clear();
    };
    for step in spec["steps"].as_array().cloned().unwrap_or_default() {
        let word = step[0].as_str().unwrap_or("");
        match word {
            "set" => store.set(step[1].as_str().unwrap_or(""), step[2].as_f64().unwrap_or(0.0)),
            "act" => {
                cockpit.act(&mut store, step[1].as_str().unwrap_or(""), step[2].as_str().unwrap_or(""));
            }
            "label" => label = step[1].as_str().unwrap_or("").to_owned(),
            "fail" | "clear" => match failure(step[1].as_str().unwrap_or("")) {
                Some(f) => {
                    if word == "fail" { failures.insert(f); } else { failures.remove(&f); }
                    sim.update_active_failures(failures.clone());
                }
                None => eprintln!("unknown failure {step}"),
            },
            "sample" => print(&mut store, clock, &label),
            "until" => {
                // ["until", name, ">=" or "<=", value, timeout_s]: run until the value crosses, or the time runs out
                let name = step[1].as_str().unwrap_or("").to_owned();
                let above = step[2].as_str() != Some("<=");
                let goal = step[3].as_f64().unwrap_or(0.0);
                let end = clock + step[4].as_f64().unwrap_or(60.0);
                while clock < end - 1e-9 {
                    let v = store.value(&name);
                    if (above && v >= goal) || (!above && v <= goal) {
                        break;
                    }
                    tick(&mut sim, &mut store, &mut cockpit, &mut check, &mut t);
                    clock += 0.05;
                    if clock >= next - 1e-9 {
                        print(&mut store, clock, &label);
                        next = clock + every;
                    }
                }
            }
            "click" | "run" => {
                let (seconds, node) = if word == "click" { (step[2].as_f64().unwrap_or(0.2), step[1].as_str()) } else { (step[1].as_f64().unwrap_or(0.0), None) };
                if let Some(node) = node {
                    cockpit.act(&mut store, node, "down");
                }
                let end = clock + seconds;
                while clock < end - 1e-9 {
                    tick(&mut sim, &mut store, &mut cockpit, &mut check, &mut t);
                    clock += 0.05;
                    if clock >= next - 1e-9 {
                        print(&mut store, clock, &label);
                        next = clock + every;
                    }
                }
                if let Some(node) = node {
                    cockpit.act(&mut store, node, "up");
                }
            }
            _ => eprintln!("unknown step {step}"),
        }
    }
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.iter().any(|a| a == "--engine-register") {
        print!("{}", engine_model::register_report());
        return;
    }
    if let Some(i) = args.iter().position(|a| a == "--scenario") {
        scenario(args.get(i + 1).expect("--scenario needs a file"));
        return;
    }
    let (mut sim, mut store) = build();
    if args.iter().any(|a| a == "--list") {
        let mut names: Vec<_> = store.ids.keys().cloned().collect();
        names.sort();
        println!("{}", names.join("\n"));
        return;
    }
    let port: u16 = args
        .iter()
        .position(|a| a == "--port")
        .and_then(|i| args.get(i + 1))
        .and_then(|p| p.parse().ok())
        .unwrap_or(47320);
    let socket = UdpSocket::bind(("127.0.0.1", port)).expect("cannot open local port");
    socket.set_nonblocking(true).expect("non-blocking socket");

    let mut cockpit = Cockpit::load();
    let step = Duration::from_millis(50);
    let start = Instant::now();
    let mut last = Instant::now();
    let mut last_heard = Instant::now();
    // every client (3D app, display renderer) keeps its own subscriptions
    let mut check = check::Check::default();
    let mut keys = KeyHold::default();
    let mut clients: HashMap<SocketAddr, Client> = HashMap::new();
    let mut buffer = [0u8; 65_507];

    loop {
        while let Ok((len, from)) = socket.recv_from(&mut buffer) {
            last_heard = Instant::now();
            let client = clients.entry(from).or_default();
            for line in String::from_utf8_lossy(&buffer[..len]).lines() {
                let (word, rest) = line.split_once(' ').unwrap_or((line, ""));
                match word {
                    "act" => {
                        if let Some((action, node)) = rest.split_once(' ') {
                            cockpit.act(&mut store, node, action);
                        }
                    }
                    "hello" => {
                        client.cockpit = true;
                        cockpit.resend();
                    }
                    "set" => {
                        if let Some((value, name)) = rest.split_once(' ') {
                            if let Ok(value) = value.parse::<f64>() {
                                if value.is_finite() {
                                    store.set(name, value);
                                }
                            }
                        }
                    }
                    // key <value> <event>: a simulator event raised by a display
                    "key" => {
                        if let Some((value, name)) = rest.split_once(' ') {
                            let value = rpn::Value::Num(value.parse().unwrap_or(0.0));
                            sim::event(&mut store, name, &[value], &mut cockpit.out);
                        }
                    }
                    "h" => cockpit.out.lines.push(format!("@H\t{rest}")),
                    // a sound asked for by a computer or a display, heard in the cockpit
                    "play" => cockpit.out.lines.push(format!("@S\t{rest}\t")),
                    // a display numbers its changes; sending the number back says they have been read
                    "mark" => client.mark = rest.parse().unwrap_or(0),
                    "sub" => {
                        client.subscribed.insert(rest.to_owned());
                    }
                    // every value held so far, so a display starts with the real state
                    "snapshot" => {
                        let mut packet = String::new();
                        for (name, id) in &store.ids {
                            if let Some(value) = store.values.get(id) {
                                packet.push_str(&format!("{value}\t{name}\n"));
                                if packet.len() > 8_000 {
                                    let _ = socket.send_to(packet.as_bytes(), from);
                                    packet.clear();
                                }
                            }
                        }
                        packet.push_str("@R\tsnapshot\n");
                        let _ = socket.send_to(packet.as_bytes(), from);
                    }
                    "quit" => return,
                    _ => {}
                }
            }
        }
        // never outlive the app
        if last_heard.elapsed() > Duration::from_secs(60) {
            return;
        }
        let now = Instant::now();
        let delta = (now - last).min(Duration::from_millis(250));
        last = now;
        let time = start.elapsed().as_secs_f64();
        advance(&mut sim, &mut store, delta, time);
        check.update(&mut store, delta.as_secs_f64(), &mut cockpit.out.lines);
        cockpit.tick(&mut store, time);

        let mut events: Vec<String> = cockpit.out.lines.drain(..).collect();
        if store.value("TRAINER_FWS_FAULT_ECP") > 0.5 {
            events.retain(|line| !lost_with_ecp(line));
        }
        let events = keys.pass(events, time);
        for (to, client) in &clients {
            let mut packet = String::new();
            let mut send = |packet: &mut String, limit: usize| {
                if packet.len() > limit {
                    let _ = socket.send_to(packet.as_bytes(), to);
                    packet.clear();
                }
            };
            if client.mark > 0 {
                packet.push_str(&format!("@K\t{}\n", client.mark));
            }
            for name in &client.subscribed {
                packet.push_str(&format!("{}\t{}\n", store.value(name), name));
                send(&mut packet, 8_000);
            }
            for line in &events {
                if client.cockpit || line.starts_with("@H") {
                    packet.push_str(line);
                    packet.push('\n');
                    send(&mut packet, 8_000);
                }
            }
            send(&mut packet, 0);
        }
        std::thread::sleep(step.saturating_sub(now.elapsed()));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn run(sim: &mut Simulation<A320>, store: &mut Store, seconds: f64) {
        let mut t = 0.0;
        while t < seconds {
            advance(sim, store, Duration::from_millis(50), 10.0 + t);
            t += 0.05;
        }
    }

    fn frame(sim: &mut Simulation<A320>, store: &mut Store, c: &mut Cockpit, t: &mut f64, seconds: f64) {
        let end = *t + seconds;
        while *t < end {
            *t += 0.05;
            advance(sim, store, Duration::from_millis(50), *t);
            c.tick(store, *t);
        }
    }

    fn click(sim: &mut Simulation<A320>, store: &mut Store, c: &mut Cockpit, t: &mut f64, node: &str, hold: f64) {
        assert!(c.act(store, node, "down"), "missing control {node}");
        frame(sim, store, c, t, hold);
        c.act(store, node, "up");
        frame(sim, store, c, t, 0.5);
    }

    #[test]
    fn every_script_compiles_and_every_control_can_be_operated() {
        let (mut sim, mut store) = build();
        let mut c = Cockpit::load();
        assert!(c.problems.is_empty(), "{:#?}", c.problems);
        let mut t = 10.0;
        let mut nodes: Vec<String> = c.controls.keys().cloned().collect();
        nodes.sort();
        for node in &nodes {
            for action in ["down", "up", "cw", "ccw", "push", "pull"] {
                c.act(&mut store, node, action);
            }
            frame(&mut sim, &mut store, &mut c, &mut t, 0.05);
        }
        println!("{} controls operated, unhandled events: {:?}", nodes.len(), c.out.unhandled);
    }

    #[test]
    fn an_engine_started_from_the_apu_runs_the_aircraft_systems() {
        let (mut sim, mut store) = build();
        let mut c = Cockpit::load();
        let t = &mut 10.0;
        frame(&mut sim, &mut store, &mut c, t, 2.0);
        for node in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2", "PUSH_OVHD_APU_MASTERSW"] {
            click(&mut sim, &mut store, &mut c, t, node, 0.1);
            frame(&mut sim, &mut store, &mut c, t, 1.0);
        }
        frame(&mut sim, &mut store, &mut c, t, 20.0);
        click(&mut sim, &mut store, &mut c, t, "PUSH_OVHD_APU_START", 1.0);
        frame(&mut sim, &mut store, &mut c, t, 90.0);
        click(&mut sim, &mut store, &mut c, t, "PUSH_OVHD_AIRCOND_APUBLEED", 0.1);
        frame(&mut sim, &mut store, &mut c, t, 40.0);
        assert_eq!(store.value("ENGINE_N2:1"), 0.0, "stopped engine");
        assert!(store.value("HYD_GREEN_SYSTEM_1_SECTION_PRESSURE") < 200.0, "no green pressure yet");
        // mode selector to IGN/START, then ENG MASTER 1 on
        c.act(&mut store, "KNOB_ENGINES_MODE", "cw");
        frame(&mut sim, &mut store, &mut c, t, 1.0);
        assert_eq!(store.value("XMLVAR_ENG_MODE_SEL"), 2.0, "the knob moves the mode the FADEC reads");
        click(&mut sim, &mut store, &mut c, t, "SWITCH_ENGINES_ENG1", 0.1);
        let mut peak_egt: f64 = 0.0;
        for _ in 0..140 {
            frame(&mut sim, &mut store, &mut c, t, 1.0);
            peak_egt = peak_egt.max(store.value("ENGINE_EGT:1"));
        }
        println!(
            "after 140 s: state {} N1 {:.1} N2 {:.1} EGT {:.0} (peak {peak_egt:.0}) FF {:.0} oil {:.0} psi, green {:.0} psi, gen1 {} V, idle N2 {:.1}",
            store.value("ENGINE_STATE:1"), store.value("ENGINE_N1:1"), store.value("ENGINE_N2:1"), store.value("ENGINE_EGT:1"),
            store.value("ENGINE_FF:1"), store.value("ENG OIL PRESSURE:1"), store.value("HYD_GREEN_SYSTEM_1_SECTION_PRESSURE"),
            store.value("ELEC_ENG_GEN_1_POTENTIAL_NORMAL"), store.value("ENGINE_IDLE_N2"),
        );
        assert_eq!(store.value("ENGINE_STATE:1"), 1.0, "engine 1 is running");
        assert!((store.value("ENGINE_N2:1") - store.value("ENGINE_IDLE_N2")).abs() < 0.5);
        assert!(store.value("HYD_GREEN_SYSTEM_1_SECTION_PRESSURE") > 2000.0, "the engine pump now makes green pressure");
        assert_eq!(store.value("ELEC_ENG_GEN_1_POTENTIAL_NORMAL"), 1.0, "and generator 1 is up to voltage");
        assert_eq!(store.value("ENGINE_N2:2"), 0.0, "engine 2 untouched");
    }

    #[test]
    fn the_thrust_levers_drive_a_running_engine_through_every_detent_and_into_reverse() {
        let (mut sim, mut store) = build();
        let mut c = Cockpit::load();
        let t = &mut 10.0;
        frame(&mut sim, &mut store, &mut c, t, 2.0);
        for node in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2", "PUSH_OVHD_APU_MASTERSW"] {
            click(&mut sim, &mut store, &mut c, t, node, 0.1);
            frame(&mut sim, &mut store, &mut c, t, 1.0);
        }
        frame(&mut sim, &mut store, &mut c, t, 20.0);
        click(&mut sim, &mut store, &mut c, t, "PUSH_OVHD_APU_START", 1.0);
        frame(&mut sim, &mut store, &mut c, t, 90.0);
        click(&mut sim, &mut store, &mut c, t, "PUSH_OVHD_AIRCOND_APUBLEED", 0.1);
        frame(&mut sim, &mut store, &mut c, t, 40.0);
        c.act(&mut store, "KNOB_ENGINES_MODE", "cw");
        frame(&mut sim, &mut store, &mut c, t, 1.0);
        for n in 1..=2 {
            click(&mut sim, &mut store, &mut c, t, &format!("SWITCH_ENGINES_ENG{n}"), 0.1);
            frame(&mut sim, &mut store, &mut c, t, 100.0);
            assert_eq!(store.value(&format!("ENGINE_STATE:{n}")), 1.0, "engine {n} running");
        }
        c.act(&mut store, "KNOB_ENGINES_MODE", "ccw");
        frame(&mut sim, &mut store, &mut c, t, 10.0);
        let report = |s: &Store, label: &str| {
            println!(
                "{label}: type {} lim {:.1} | TLA {} N1 {:.2}/{:.2} N2 {:.1} EGT {:.0} FF {:.0} thrust {:.0} lbf | rev pos {:.2}/{:.2} deployed {} | slats {:.0} | hyd G {:.0} Y {:.0}",
                s.value("AUTOTHRUST_THRUST_LIMIT_TYPE"), s.value("AUTOTHRUST_THRUST_LIMIT"), s.value("AUTOTHRUST_TLA:1"),
                s.value("ENGINE_N1:1"), s.value("ENGINE_N1:2"), s.value("ENGINE_N2:1"), s.value("ENGINE_EGT:1"), s.value("ENGINE_FF:1"),
                s.value("TURB ENG JET THRUST:1"), s.value("REVERSER_1_POSITION"), s.value("REVERSER_2_POSITION"),
                s.value("REVERSER_1_DEPLOYED"), s.value("LEADING EDGE FLAPS LEFT PERCENT"),
                s.value("HYD_GREEN_SYSTEM_1_SECTION_PRESSURE"), s.value("HYD_YELLOW_SYSTEM_1_SECTION_PRESSURE"),
            );
        };
        let mut levers = |sim: &mut Simulation<A320>, store: &mut Store, c: &mut Cockpit, t: &mut f64, dir: &str, seconds: f64| {
            c.act(store, "LEVER_THROTTLE_1", dir);
            c.act(store, "LEVER_THROTTLE_2", dir);
            frame(sim, store, c, t, seconds);
        };
        report(&store, "idle");
        let idle = store.value("ENGINE_N1:1");
        assert_eq!(store.value("AUTOTHRUST_THRUST_LIMIT_TYPE"), 4.0, "running on the ground shows TOGA");
        for (label, key) in [("CL", "AUTOTHRUST_THRUST_LIMIT_CLB"), ("MCT", "AUTOTHRUST_THRUST_LIMIT_MCT"), ("TOGA", "AUTOTHRUST_THRUST_LIMIT_TOGA")] {
            levers(&mut sim, &mut store, &mut c, t, "cw", 20.0);
            report(&store, label);
            for n in 1..=2 {
                let n1 = store.value(&format!("ENGINE_N1:{n}"));
                assert!((n1 - store.value(key)).abs() < 0.5, "{label}: N1 {n1} against {}", store.value(key));
            }
            assert!(store.value("ENGINE_EGT:1") < 1060.0, "EGT in range");
        }
        assert!(store.value("TURB ENG JET THRUST:1") > 20000.0);
        for _ in 0..3 {
            levers(&mut sim, &mut store, &mut c, t, "ccw", 0.5);
        }
        frame(&mut sim, &mut store, &mut c, t, 20.0);
        assert!((store.value("ENGINE_N1:1") - idle).abs() < 0.5, "back to idle");
        // FLEX, as the MCDU would enter it
        store.set("AIRLINER_TO_FLEX_TEMP", 55.0);
        levers(&mut sim, &mut store, &mut c, t, "cw", 0.5);
        levers(&mut sim, &mut store, &mut c, t, "cw", 20.0);
        report(&store, "FLX 55");
        assert_eq!(store.value("AUTOTHRUST_THRUST_LIMIT_TYPE"), 3.0);
        assert!((store.value("ENGINE_N1:1") - store.value("AUTOTHRUST_THRUST_LIMIT_FLX")).abs() < 0.5);
        assert!(store.value("AUTOTHRUST_THRUST_LIMIT_FLX") < store.value("AUTOTHRUST_THRUST_LIMIT_TOGA") - 2.0);
        levers(&mut sim, &mut store, &mut c, t, "ccw", 0.5);
        levers(&mut sim, &mut store, &mut c, t, "ccw", 20.0);
        // reverse idle, then max reverse
        levers(&mut sim, &mut store, &mut c, t, "ccw", 10.0);
        report(&store, "REV IDLE");
        assert_eq!(store.value("AUTOTHRUST_TLA:1"), -6.0);
        assert_eq!(store.value("AUTOTHRUST_THRUST_LIMIT_TYPE"), 5.0);
        for n in 1..=2 {
            assert_eq!(store.value(&format!("REVERSER_{n}_DEPLOYED")), 1.0, "reverser {n} out");
            assert!(store.value(&format!("TURB ENG REVERSE NOZZLE PERCENT:{n}")) > 95.0);
        }
        levers(&mut sim, &mut store, &mut c, t, "ccw", 20.0);
        report(&store, "MAX REV");
        assert!((store.value("ENGINE_N1:1") - store.value("AUTOTHRUST_THRUST_LIMIT_REV")).abs() < 0.5);
        levers(&mut sim, &mut store, &mut c, t, "cw", 0.5);
        levers(&mut sim, &mut store, &mut c, t, "cw", 20.0);
        report(&store, "stowed");
        assert_eq!(store.value("AUTOTHRUST_TLA:1"), 0.0);
        assert!(store.value("REVERSER_1_POSITION") < 0.05 && store.value("REVERSER_2_POSITION") < 0.05);
        assert!((store.value("ENGINE_N1:1") - idle).abs() < 0.5);
        // shut down from idle
        for n in 1..=2 {
            click(&mut sim, &mut store, &mut c, t, &format!("SWITCH_ENGINES_ENG{n}"), 0.1);
        }
        frame(&mut sim, &mut store, &mut c, t, 180.0);
        report(&store, "shut down");
        assert_eq!(store.value("ENGINE_STATE:1"), 0.0);
        assert_eq!(store.value("TURB ENG JET THRUST:1"), 0.0);
    }

    #[test]
    fn thrust_levers_travel_smoothly_and_lock_in_every_detent() {
        let (mut sim, mut store) = build();
        let mut c = Cockpit::load();
        let t = &mut 10.0;
        frame(&mut sim, &mut store, &mut c, t, 2.0);
        let tla = |s: &Store, n: usize| s.value(&format!("AUTOTHRUST_TLA:{n}"));
        // a key press and then held for a long time
        let hold = |c: &mut Cockpit, s: &mut Store, node: &str, up: &str| {
            c.act(s, node, &format!("step_{up}"));
            for _ in 0..100 {
                c.act(s, node, &format!("slide_{up}"));
            }
        };
        // a tap moves one degree
        c.act(&mut store, "LEVER_THROTTLE_BOTH", "step_up");
        assert_eq!((tla(&store, 1), tla(&store, 2)), (1.0, 1.0));
        for expected in [25.0, 35.0, 45.0, 45.0] {
            hold(&mut c, &mut store, "LEVER_THROTTLE_BOTH", "up");
            assert_eq!((tla(&store, 1), tla(&store, 2)), (expected, expected));
        }
        for expected in [35.0, 25.0, 0.0, -6.0, -20.0, -20.0] {
            hold(&mut c, &mut store, "LEVER_THROTTLE_BOTH", "down");
            assert_eq!((tla(&store, 1), tla(&store, 2)), (expected, expected));
        }
        assert_eq!(store.value("3D_THROTTLE_LEVER_POSITION_1"), 0.0);
        for expected in [-6.0, 0.0] {
            hold(&mut c, &mut store, "LEVER_THROTTLE_BOTH", "up");
            assert_eq!(tla(&store, 2), expected);
        }
        // one lever alone, stopped part way
        c.act(&mut store, "LEVER_THROTTLE_1", "step_up");
        for _ in 0..9 {
            c.act(&mut store, "LEVER_THROTTLE_1", "slide_up");
        }
        assert_eq!((tla(&store, 1), tla(&store, 2)), (10.0, 0.0));
        assert_eq!(store.value("3D_THROTTLE_LEVER_POSITION_1"), 35.0);
        // together again: the one behind catches the one that is waiting in a detent
        hold(&mut c, &mut store, "LEVER_THROTTLE_1", "up");
        assert_eq!((tla(&store, 1), tla(&store, 2)), (25.0, 0.0));
        hold(&mut c, &mut store, "LEVER_THROTTLE_BOTH", "up");
        assert_eq!((tla(&store, 1), tla(&store, 2)), (25.0, 25.0));
        // the mouse needs a firm pull to leave a detent, and letting go forgets a gentle one
        for _ in 0..5 {
            c.act(&mut store, "LEVER_THROTTLE_2", "drag_up");
        }
        assert_eq!(tla(&store, 2), 25.0);
        c.act(&mut store, "LEVER_THROTTLE_2", "rest");
        c.act(&mut store, "LEVER_THROTTLE_2", "drag_up");
        assert_eq!(tla(&store, 2), 25.0);
        for _ in 0..5 {
            c.act(&mut store, "LEVER_THROTTLE_2", "drag_up");
        }
        assert_eq!(tla(&store, 2), 26.0);
        // the old detent-to-detent jump still works for a right click
        c.act(&mut store, "LEVER_THROTTLE_2", "cw");
        assert_eq!(tla(&store, 2), 35.0);
    }

    #[test]
    fn apu_start_needs_a_held_press_and_cools_down_after_bleed() {
        let (mut sim, mut store) = build();
        let mut c = Cockpit::load();
        let t = &mut 10.0;
        frame(&mut sim, &mut store, &mut c, t, 2.0);
        for node in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2", "PUSH_OVHD_ELEC_EXTPWR", "PUSH_OVHD_APU_MASTERSW"] {
            click(&mut sim, &mut store, &mut c, t, node, 0.1);
            frame(&mut sim, &mut store, &mut c, t, 1.0);
        }
        assert_eq!(store.value("OVHD_APU_MASTER_SW_PB_IS_ON"), 1.0);
        assert_eq!(store.value("ELEC_AC_1_BUS_IS_POWERED"), 1.0);
        click(&mut sim, &mut store, &mut c, t, "PUSH_OVHD_APU_START", 0.2);
        assert_eq!(store.value("OVHD_APU_START_PB_IS_ON"), 0.0, "a tap must not start the APU");
        click(&mut sim, &mut store, &mut c, t, "PUSH_OVHD_APU_START", 1.0);
        assert_eq!(store.value("OVHD_APU_START_PB_IS_ON"), 1.0);
        frame(&mut sim, &mut store, &mut c, t, 90.0);
        assert_eq!(store.value("OVHD_APU_START_PB_IS_AVAILABLE"), 1.0);
        // without bleed use the APU shuts down at once
        let shut_down_after = |sim: &mut Simulation<A320>, store: &mut Store, c: &mut Cockpit, t: &mut f64| {
            click(sim, store, c, t, "PUSH_OVHD_APU_MASTERSW", 0.1);
            let start = *t;
            while store.value("APU_N_RAW") > 95.0 && *t - start < 200.0 {
                frame(sim, store, c, t, 1.0);
            }
            *t - start
        };
        click(&mut sim, &mut store, &mut c, t, "PUSH_OVHD_AIRCOND_APUBLEED", 0.1);
        frame(&mut sim, &mut store, &mut c, t, 20.0);
        println!("bleed on: {}", store.value("OVHD_PNEU_APU_BLEED_PB_IS_ON"));
        let delay = shut_down_after(&mut sim, &mut store, &mut c, t);
        println!("APU kept running {delay:.0} s after master off with bleed used");
    }

    /// Reports parts that change nothing when operated on a powered aircraft.
    #[test]
    fn audit_dead_controls() {
        let (mut sim, mut store) = build();
        let mut c = Cockpit::load();
        let t = &mut 10.0;
        frame(&mut sim, &mut store, &mut c, t, 1.0);
        for node in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2", "PUSH_OVHD_ELEC_EXTPWR"] {
            click(&mut sim, &mut store, &mut c, t, node, 0.1);
        }
        frame(&mut sim, &mut store, &mut c, t, 20.0);
        let mut nodes: Vec<String> = c.controls.keys().cloned().collect();
        nodes.sort();
        let mut dead = Vec::new();
        let total = nodes.len();
        for node in &nodes {
            if c.controls[node].kind == "display" {
                continue;
            }
            let mut alive = false;
            // twice round so that guarded and end-stop positions get a chance
            for action in ["down", "up", "cw", "cw", "ccw", "ccw", "ccw", "push", "pull", "down", "up"] {
                let before = (store.snapshot(), c.snapshot());
                c.out.lines.clear();
                c.act(&mut store, node, action);
                if c.controls[node].hold_time() > 0.0 && action == "down" {
                    c.tick(&mut store, *t + 2.0);
                }
                if store.snapshot() != before.0 || c.snapshot() != before.1 || c.out.lines.iter().any(|l| l.starts_with("@H")) {
                    alive = true;
                }
            }
            if !alive {
                dead.push(node.clone());
            }
        }
        println!("{} of {total} parts do nothing: {dead:?}", dead.len());
        println!("unhandled: {:?}", c.out.unhandled);
    }

    #[test]
    fn an_imported_plan_moves_the_aircraft_to_its_departure() {
        let (mut sim, mut store) = build();
        let mut c = Cockpit::load();
        let t = &mut 10.0;
        frame(&mut sim, &mut store, &mut c, t, 1.0);
        for (name, value) in [
            ("TRAINER_DEP_LAT", 18.582),
            ("TRAINER_DEP_LON", 73.920),
            ("TRAINER_DEP_ELEV", 1942.0),
            ("TRAINER_DEP_HDG", 280.0),
            ("TRAINER_DEP_TEMP", 28.0),
            ("TRAINER_DEP_QNH", 1011.0),
            ("TRAINER_DEP_SEQUENCE", 7.0),
        ] {
            store.set(name, value);
        }
        frame(&mut sim, &mut store, &mut c, t, 1.0);
        assert_eq!(store.value("PLANE LATITUDE"), 18.582);
        assert_eq!(store.value("AMBIENT TEMPERATURE"), 28.0);
        assert!((store.value("AMBIENT PRESSURE") - 27.82).abs() < 0.05, "{}", store.value("AMBIENT PRESSURE"));
        assert_eq!(store.value("PLANE HEADING DEGREES MAGNETIC"), 280.0);
    }

    #[test]
    fn the_efis_panel_drives_the_navigation_display() {
        let (mut sim, mut store, mut c, mut t) = powered_for(2.0);
        for node in ["PUSH_AUTOPILOT_CSTR_L", "PUSH_AUTOPILOT_CSTR_R"] {
            c.act(&mut store, &format!("A32NX_{node}"), "down");
            c.act(&mut store, &format!("A32NX_{node}"), "up");
        }
        c.act(&mut store, "A32NX_KNOB_AUTOPILOT_L1", "cw");
        c.act(&mut store, "A32NX_KNOB_AUTOPILOT_ROSE_L", "cw");
        frame(&mut sim, &mut store, &mut c, &mut t, 0.5);
        assert_eq!(store.value("EFIS_L_ND_RANGE"), store.value("FCU_EFIS_L_EFIS_RANGE"));
        assert_eq!(store.value("EFIS_L_ND_RANGE"), 1.0);
        assert_eq!(store.value("EFIS_L_ND_MODE"), 4.0);
        assert_eq!(store.value("EFIS_L_OPTION"), 1.0);
    }

    #[test]
    fn annunciators_follow_power() {
        let (mut sim, mut store) = build();
        let mut c = Cockpit::load();
        let t = &mut 10.0;
        frame(&mut sim, &mut store, &mut c, t, 3.0);
        println!("lit when cold and dark: {:?}", c.lit());
        for node in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2"] {
            click(&mut sim, &mut store, &mut c, t, node, 0.1);
        }
        frame(&mut sim, &mut store, &mut c, t, 3.0);
        println!("lit on batteries: {:?}", c.lit());
        println!("battery volts {:.1} {:.1}", store.value("ELEC_BAT_1_POTENTIAL"), store.value("ELEC_BAT_2_POTENTIAL"));
        click(&mut sim, &mut store, &mut c, t, "PUSH_OVHD_ELEC_EXTPWR", 0.1);
        frame(&mut sim, &mut store, &mut c, t, 15.0);
        println!("lit on external power: {:?}", c.lit());
    }

    #[test]
    fn apu_shutdown_without_bleed_and_power_during_cooldown() {
        for bleed in [false, true] {
            let (mut sim, mut store) = build();
            let mut c = Cockpit::load();
            let t = &mut 10.0;
            frame(&mut sim, &mut store, &mut c, t, 2.0);
            for node in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2", "PUSH_OVHD_APU_MASTERSW"] {
                click(&mut sim, &mut store, &mut c, t, node, 0.1);
                frame(&mut sim, &mut store, &mut c, t, 1.0);
            }
            frame(&mut sim, &mut store, &mut c, t, 20.0);
            click(&mut sim, &mut store, &mut c, t, "PUSH_OVHD_APU_START", 1.0);
            frame(&mut sim, &mut store, &mut c, t, 90.0);
            assert_eq!(store.value("ELEC_AC_1_BUS_IS_POWERED"), 1.0, "APU generator feeds the aircraft");
            if bleed {
                click(&mut sim, &mut store, &mut c, t, "PUSH_OVHD_AIRCOND_APUBLEED", 0.1);
                frame(&mut sim, &mut store, &mut c, t, 150.0);
            }
            click(&mut sim, &mut store, &mut c, t, "PUSH_OVHD_APU_MASTERSW", 0.1);
            let start = *t;
            let (mut avail, mut power, mut n95) = (None, None, None);
            while *t - start < 200.0 && power.is_none() {
                frame(&mut sim, &mut store, &mut c, t, 0.5);
                let s = *t - start;
                if avail.is_none() && store.value("OVHD_APU_START_PB_IS_AVAILABLE") == 0.0 { avail = Some(s) }
                if power.is_none() && store.value("ELEC_AC_1_BUS_IS_POWERED") == 0.0 { power = Some(s) }
                if n95.is_none() && store.value("APU_N_RAW") < 95.0 { n95 = Some(s) }
            }
            println!("bleed {bleed}: AVAIL off after {avail:?} s, AC power lost after {power:?} s, N below 95% after {n95:?} s");
        }
    }

    #[test]
    fn cold_and_dark_has_no_dc_power() {
        let (mut sim, mut store) = build();
        run(&mut sim, &mut store, 5.0);
        assert_eq!(store.value("ELEC_DC_BAT_BUS_IS_POWERED"), 0.0);
        assert_eq!(store.value("ELEC_AC_1_BUS_IS_POWERED"), 0.0);
    }

    #[test]
    fn batteries_auto_power_the_dc_battery_bus() {
        let (mut sim, mut store) = build();
        run(&mut sim, &mut store, 2.0);
        store.set("OVHD_ELEC_BAT_1_PB_IS_AUTO", 1.0);
        store.set("OVHD_ELEC_BAT_2_PB_IS_AUTO", 1.0);
        run(&mut sim, &mut store, 5.0);
        assert_eq!(store.value("ELEC_DC_BAT_BUS_IS_POWERED"), 1.0);
        assert!(store.value("ELEC_BAT_1_POTENTIAL") > 22.0);
    }

    #[test]
    fn external_power_feeds_the_ac_buses() {
        let (mut sim, mut store) = build();
        store.set("OVHD_ELEC_BAT_1_PB_IS_AUTO", 1.0);
        store.set("OVHD_ELEC_BAT_2_PB_IS_AUTO", 1.0);
        store.set("OVHD_ELEC_BUS_TIE_PB_IS_AUTO", 1.0);
        run(&mut sim, &mut store, 3.0);
        store.set("OVHD_ELEC_EXT_PWR_PB_IS_ON", 1.0);
        run(&mut sim, &mut store, 3.0);
        assert_eq!(store.value("ELEC_AC_1_BUS_IS_POWERED"), 1.0);
    }

    #[test]
    fn apu_starts_and_reports_available() {
        let (mut sim, mut store) = build();
        for v in ["OVHD_ELEC_BAT_1_PB_IS_AUTO", "OVHD_ELEC_BAT_2_PB_IS_AUTO", "OVHD_ELEC_EXT_PWR_PB_IS_ON"] {
            store.set(v, 1.0);
        }
        run(&mut sim, &mut store, 3.0);
        store.set("OVHD_APU_MASTER_SW_PB_IS_ON", 1.0);
        run(&mut sim, &mut store, 20.0);
        assert_eq!(store.value("OVHD_APU_START_PB_IS_AVAILABLE"), 0.0);
        store.set("OVHD_APU_START_PB_IS_ON", 1.0);
        run(&mut sim, &mut store, 90.0);
        assert_eq!(store.value("OVHD_APU_START_PB_IS_AVAILABLE"), 1.0);
        assert_eq!(store.value("OVHD_APU_START_PB_IS_ON"), 0.0);
        assert!(store.value("APU_N_RAW") > 99.0);
    }

    #[test]
    fn report_lights_lit_on_external_power() {
        let (mut sim, mut store) = build();
        let mut c = Cockpit::load();
        let t = &mut 10.0;
        frame(&mut sim, &mut store, &mut c, t, 2.0);
        for node in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2", "PUSH_OVHD_ELEC_EXTPWR"] {
            click(&mut sim, &mut store, &mut c, t, node, 0.2);
        }
        frame(&mut sim, &mut store, &mut c, t, 30.0);
        c.resend();
        c.out.lines.clear();
        frame(&mut sim, &mut store, &mut c, t, 0.2);
        let mut lit: Vec<&str> = c.out.lines.iter().filter(|l| l.starts_with("@L") && !l.ends_with("\t0")).map(|l| l.as_str()).collect();
        lit.sort();
        println!("{}", lit.join("\n"));
        assert_eq!(store.value("ELAC_1_DIGITAL_OP_VALIDATED"), 1.0);
        assert_eq!(store.value("LGCIU_1_LEFT_GEAR_COMPRESSED"), 1.0);
    }

    /// Batteries and external power on, then wait.
    fn powered_for(seconds: f64) -> (Simulation<A320>, Store, Cockpit, f64) {
        let (mut sim, mut store) = build();
        let mut c = Cockpit::load();
        let mut t = 10.0;
        frame(&mut sim, &mut store, &mut c, &mut t, 2.0);
        for node in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2", "PUSH_OVHD_ELEC_EXTPWR"] {
            click(&mut sim, &mut store, &mut c, &mut t, node, 0.2);
        }
        frame(&mut sim, &mut store, &mut c, &mut t, seconds);
        (sim, store, c, t)
    }

    fn fwcs(s: &Store) -> [f64; 2] {
        [s.value("FWC_1_HEALTHY"), s.value("FWC_2_HEALTHY")]
    }

    #[test]
    fn fwc_power_up_test_takes_50_seconds_and_rides_through_a_short_break() {
        let (mut sim, mut store, mut c, mut t) = powered_for(45.0);
        assert!(fwc::on_ground(&store));
        assert_eq!(fwcs(&store), [0.0, 0.0]);
        assert_eq!(store.value("TRAINER_FWC_1_SELF_TEST"), 1.0);
        assert_eq!(store.value("TRAINER_FWS_MSG_FWC"), 0.0, "no fault while testing");
        frame(&mut sim, &mut store, &mut c, &mut t, 8.0);
        assert_eq!(fwcs(&store), [1.0, 1.0]);
        // half a second without supply: nothing happens
        store.set("TRAINER_FWC_1_CB_PULLED", 1.0);
        frame(&mut sim, &mut store, &mut c, &mut t, 0.5);
        store.set("TRAINER_FWC_1_CB_PULLED", 0.0);
        frame(&mut sim, &mut store, &mut c, &mut t, 0.5);
        assert_eq!(fwcs(&store), [1.0, 1.0]);
        // two seconds without supply: the whole test again
        store.set("TRAINER_FWC_1_CB_PULLED", 1.0);
        frame(&mut sim, &mut store, &mut c, &mut t, 2.0);
        assert_eq!(fwcs(&store), [0.0, 1.0]);
        assert_eq!(store.value("TRAINER_FWS_MSG_FWC"), 1.0);
        store.set("TRAINER_FWC_1_CB_PULLED", 0.0);
        frame(&mut sim, &mut store, &mut c, &mut t, 45.0);
        assert_eq!(fwcs(&store), [0.0, 1.0]);
        frame(&mut sim, &mut store, &mut c, &mut t, 7.0);
        assert_eq!(fwcs(&store), [1.0, 1.0]);
        assert_eq!(store.value("TRAINER_FWS_MSG_FWC"), 0.0);
    }

    #[test]
    fn fwc_in_flight_has_no_power_up_test() {
        let (mut sim, mut store, mut c, mut t) = powered_for(60.0);
        for name in ["CONTACT POINT COMPRESSION", "CONTACT POINT COMPRESSION:1", "CONTACT POINT COMPRESSION:2"] {
            store.set(name, 0.0);
        }
        frame(&mut sim, &mut store, &mut c, &mut t, 3.0);
        assert!(!fwc::on_ground(&store));
        store.set("TRAINER_FWC_2_CB_PULLED", 1.0);
        frame(&mut sim, &mut store, &mut c, &mut t, 2.0);
        store.set("TRAINER_FWC_2_CB_PULLED", 0.0);
        frame(&mut sim, &mut store, &mut c, &mut t, 2.0);
        assert_eq!(fwcs(&store), [1.0, 1.0]);
    }

    #[test]
    fn fwc_failures_are_found_by_both_tests_and_latch_until_a_reset() {
        // a fault present at power-up is declared when the test ends
        let (mut sim, mut store, mut c, mut t) = powered_for(2.0);
        store.set("TRAINER_FWS_FAULT_FWC_2", 1.0);
        frame(&mut sim, &mut store, &mut c, &mut t, 30.0);
        assert_eq!(store.value("TRAINER_FWC_2_FAILED"), 0.0);
        frame(&mut sim, &mut store, &mut c, &mut t, 22.0);
        assert_eq!(store.value("TRAINER_FWC_2_FAILED"), 1.0);
        assert_eq!(fwcs(&store), [1.0, 0.0]);
        assert_eq!(store.value("TRAINER_FWS_MSG_FWC"), 2.0);
        // in operation: found at once
        store.set("TRAINER_FWS_FAULT_FWC_1", 1.0);
        frame(&mut sim, &mut store, &mut c, &mut t, 0.2);
        assert_eq!(fwcs(&store), [0.0, 0.0]);
        assert_eq!(store.value("TRAINER_FWS_MSG_FWC"), 3.0);
        // the fault going away is not enough
        store.set("TRAINER_FWS_FAULT_FWC_1", 0.0);
        frame(&mut sim, &mut store, &mut c, &mut t, 5.0);
        assert_eq!(fwcs(&store), [0.0, 0.0]);
        // pull, push, wait 50 s
        store.set("TRAINER_FWC_1_CB_PULLED", 1.0);
        frame(&mut sim, &mut store, &mut c, &mut t, 2.0);
        store.set("TRAINER_FWC_1_CB_PULLED", 0.0);
        frame(&mut sim, &mut store, &mut c, &mut t, 51.0);
        assert_eq!(fwcs(&store), [1.0, 0.0]);
    }

    #[test]
    fn sdac_faults_are_reported_by_a_working_fwc() {
        let (mut sim, mut store, mut c, mut t) = powered_for(55.0);
        assert_eq!(store.value("TRAINER_FWS_MSG_SDAC"), 0.0);
        store.set("TRAINER_FWS_FAULT_SDAC_2", 1.0);
        frame(&mut sim, &mut store, &mut c, &mut t, 0.2);
        assert_eq!(store.value("TRAINER_FWS_MSG_SDAC"), 2.0);
        store.set("TRAINER_FWS_FAULT_SDAC_1", 1.0);
        frame(&mut sim, &mut store, &mut c, &mut t, 0.2);
        assert_eq!(store.value("TRAINER_FWS_MSG_SDAC"), 3.0);
        assert_eq!(fwcs(&store), [1.0, 1.0]);
    }

    fn master_halves(c: &Cockpit) -> Vec<String> {
        let mut halves: Vec<String> = c
            .lit()
            .iter()
            .filter(|l| l.starts_with("A32NX_PUSH_WARN_") && l.contains("_SEQ"))
            .map(|l| l.split('=').next().unwrap().trim_start_matches("A32NX_PUSH_WARN_").to_owned())
            .collect();
        halves.sort();
        halves
    }

    #[test]
    fn each_fwc_lights_half_of_each_master_warning_light() {
        for (failed, expected) in [
            (0, vec!["L_SEQ1", "L_SEQ2", "R_SEQ1", "R_SEQ2"]),
            (2, vec!["L_SEQ2", "R_SEQ1"]),
            (1, vec!["L_SEQ1", "R_SEQ2"]),
        ] {
            let (mut sim, mut store, mut c, mut t) = powered_for(55.0);
            if failed > 0 {
                store.set(&format!("TRAINER_FWS_FAULT_FWC_{failed}"), 1.0);
            }
            store.set("MASTER_WARNING", 1.0);
            // look at several moments: the lights may flash
            let mut seen: Vec<String> = Vec::new();
            for _ in 0..20 {
                frame(&mut sim, &mut store, &mut c, &mut t, 0.1);
                seen.extend(master_halves(&c));
            }
            seen.sort();
            seen.dedup();
            assert_eq!(seen, expected, "FWC {failed} failed");
        }
    }

    #[test]
    fn with_both_fwcs_failed_the_master_lights_cannot_light() {
        let (mut sim, mut store, mut c, mut t) = powered_for(55.0);
        store.set("TRAINER_FWS_FAULT_FWC_1", 1.0);
        store.set("TRAINER_FWS_FAULT_FWC_2", 1.0);
        c.act(&mut store, "PUSH_FIRE_APU_TEST", "down");
        store.set("MASTER_WARNING", 1.0);
        frame(&mut sim, &mut store, &mut c, &mut t, 2.0);
        assert!(master_halves(&c).is_empty());
        assert!(c.lit().iter().any(|l| l.contains("FIRE")), "the panel still answers the test");
    }

    #[test]
    fn ecam_ground_scanning_reports_what_each_fwc_finds() {
        let (mut sim, mut store, mut c, mut t) = powered_for(5.0);
        store.set("TRAINER_MCDU_1_ECAM", 1.0);
        store.set("TRAINER_FWC_1_SELF_TEST", 1.0);
        frame(&mut sim, &mut store, &mut c, &mut t, 0.2);
        assert_eq!(store.value("TRAINER_MCDU_1_RESULT") as i32, mcdu::NO_RESPONSE, "FWC 1 is still testing");
        let mut later = 200.0;
        frame(&mut sim, &mut store, &mut c, &mut later, 55.0);
        assert_eq!(store.value("TRAINER_MCDU_1_RESULT"), 0.0, "no failure");
        store.set("TRAINER_FWS_FAULT_ECP", 1.0);
        store.set("TRAINER_FWS_FAULT_SDAC_1", 1.0);
        frame(&mut sim, &mut store, &mut c, &mut later, 0.2);
        assert_eq!(store.value("TRAINER_MCDU_1_RESULT") as i32, mcdu::FOUND_SDAC | mcdu::FOUND_ECP);
    }

    #[test]
    fn mcdu_brightness_keys_work() {
        let (mut sim, mut store, mut c, mut t) = powered_for(2.0);
        let before = store.value("MCDU_L_BRIGHTNESS");
        assert!(before > 0.0);
        let mut seen = vec![before];
        for action in ["cw", "ccw", "ccw"] {
            c.act(&mut store, "PUSH_MCDUL_BRT", action);
            frame(&mut sim, &mut store, &mut c, &mut t, 0.2);
            seen.push(store.value("MCDU_L_BRIGHTNESS"));
        }
        println!("brightness {seen:?}");
        assert!(seen.iter().any(|v| (v - before).abs() > 0.05));
    }

    #[test]
    fn fire_test_on_batteries_lights_the_panel_but_raises_no_warning() {
        let (mut sim, mut store) = build();
        let mut c = Cockpit::load();
        let t = &mut 10.0;
        frame(&mut sim, &mut store, &mut c, t, 2.0);
        for node in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2"] {
            click(&mut sim, &mut store, &mut c, t, node, 0.2);
        }
        frame(&mut sim, &mut store, &mut c, t, 120.0);
        // FCOM: on batteries only, fire bottle 1 of each engine and the APU squib A have power
        for (test, lit_nodes, dark_nodes) in [
            ("PUSH_FIRE_APU_TEST", ["PUSH_OVHD_FIRE_AGENT_SEQ1", "PUSH_OVHD_FIRE_AGENT_SEQ2", "PUSH_OVHD_FIRE_APU_SEQ2"], "APU_SEQ1"),
            ("PUSH_FIRE_ENG1_TEST", ["PUSH_OVHD_FIRE_ENG1_AGENT1_SEQ1", "PUSH_OVHD_FIRE_ENG1_AGENT1_SEQ2", "PUSH_OVHD_FIRE_ENG1_SEQ2"], "ENG1_AGENT2"),
            ("PUSH_FIRE_ENG2_TEST", ["PUSH_OVHD_FIRE_ENG2_AGENT1_SEQ1", "PUSH_OVHD_FIRE_ENG2_AGENT1_SEQ2", "PUSH_OVHD_FIRE_ENG2_SEQ3"], "ENG2_AGENT2"),
        ] {
            assert!(c.act(&mut store, test, "down"));
            frame(&mut sim, &mut store, &mut c, t, 1.0);
            let lit = c.lit().join(" ");
            for node in lit_nodes {
                assert!(lit.contains(node), "{test}: {node} should be lit: {lit}");
            }
            assert!(!lit.contains(dark_nodes), "{test}: {dark_nodes} has no power: {lit}");
            c.act(&mut store, test, "up");
            frame(&mut sim, &mut store, &mut c, t, 1.0);
        }
    }

    #[test]
    fn engine_computers_are_supplied_for_five_minutes_after_power_up() {
        let (mut sim, mut store) = build();
        let mut c = Cockpit::load();
        let t = &mut 10.0;
        frame(&mut sim, &mut store, &mut c, t, 2.0);
        let fadec = |s: &Store| [s.value("FADEC_POWERED_ENG1"), s.value("FADEC_POWERED_ENG2")];
        assert_eq!(fadec(&store), [0.0, 0.0], "cold and dark");
        for node in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2", "PUSH_OVHD_ELEC_EXTPWR"] {
            click(&mut sim, &mut store, &mut c, t, node, 0.2);
        }
        frame(&mut sim, &mut store, &mut c, t, 30.0);
        assert_eq!(fadec(&store), [1.0, 1.0]);
        assert_eq!(store.value("ENGINE_EGT:1"), 12.0, "a stopped engine reads the air temperature");
        frame(&mut sim, &mut store, &mut c, t, 280.0);
        assert_eq!(fadec(&store), [0.0, 0.0], "five minutes later");
        // FADEC GND PWR brings one back
        c.act(&mut store, "PUSH_OVHD_ENG_FADEC1", "down");
        c.act(&mut store, "PUSH_OVHD_ENG_FADEC1", "up");
        frame(&mut sim, &mut store, &mut c, t, 0.5);
        assert_eq!(fadec(&store), [1.0, 0.0]);
        // and so does the mode selector, for both, with 30 s of supply after NORM is selected again
        store.set("XMLVAR_ENG_MODE_SEL", 2.0);
        frame(&mut sim, &mut store, &mut c, t, 0.5);
        assert_eq!(fadec(&store), [1.0, 1.0]);
        store.set("XMLVAR_ENG_MODE_SEL", 1.0);
        frame(&mut sim, &mut store, &mut c, t, 20.0);
        assert_eq!(fadec(&store), [1.0, 1.0]);
        frame(&mut sim, &mut store, &mut c, t, 15.0);
        assert_eq!(fadec(&store), [1.0, 0.0]);
    }

    #[test]
    fn sound_check_plays_every_part_and_gives_back_what_it_borrowed() {
        let (mut sim, mut store, mut c, mut t) = powered_for(55.0);
        let mut check = check::Check::default();
        let ann = store.value("OVHD_INTLT_ANN");
        store.set("TRAINER_CHECK_RUN", 1.0);
        let (mut steps, mut sounds, mut crc, mut lights) = (Vec::new(), Vec::new(), false, 0);
        for _ in 0..1200 {
            let mut lines = Vec::new();
            check.update(&mut store, 0.1, &mut lines);
            frame(&mut sim, &mut store, &mut c, &mut t, 0.1);
            sounds.extend(lines);
            if store.value("TRAINER_CHECK_RUN") < 0.5 {
                break;
            }
            steps.push(store.value("TRAINER_CHECK_STEP") as u8);
            crc |= store.value("FWC_CRC") > 0.5;
            lights = lights.max(master_halves(&c).len());
        }
        steps.dedup();
        assert_eq!(steps, (1..=11).collect::<Vec<u8>>());
        assert!(crc && lights == 4);
        assert_eq!(sounds.len(), 12, "{sounds:?}");
        assert_eq!(store.value("TRAINER_CHECK_STEP"), 0.0);
        assert_eq!(store.value("OVHD_INTLT_ANN"), ann);
        for name in ["FWC_CRC", "FWC_SC", "MASTER_WARNING", "MASTER_CAUTION", "AUDIO_STALL_WARNING"] {
            assert_eq!(store.value(name), 0.0, "{name}");
        }
    }

    #[test]
    fn a_failed_ecam_control_panel_keeps_only_the_hard_wired_keys() {
        for key in ["ENG", "ELEC", "TO_CONF_TEST"] {
            assert!(lost_with_ecp(&format!("@H\tA32NX_ECP_{key}_PRESSED")), "{key}");
        }
        for key in ["CLR_1", "CLR_2", "RCL", "STS", "EMER_CANCEL", "ALL"] {
            assert!(!lost_with_ecp(&format!("@H\tA32NX_ECP_{key}_PRESSED")), "{key}");
        }
    }

    #[test]
    fn batteries_are_independent_and_charge_like_the_manual_says() {
        std::env::set_var("A320_BAT", "25.2,26.6");
        let (mut sim, mut store) = build();
        std::env::remove_var("A320_BAT");
        let mut c = Cockpit::load();
        let t = &mut 10.0;
        let volts = |s: &Store| [s.value("ELEC_BAT_1_POTENTIAL"), s.value("ELEC_BAT_2_POTENTIAL")];
        frame(&mut sim, &mut store, &mut c, t, 3.0);
        let [a, b] = volts(&store);
        assert!((a - 25.2).abs() < 0.05 && (b - 26.6).abs() < 0.05, "resting {a} {b}");
        for node in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2", "PUSH_OVHD_ELEC_EXTPWR"] {
            click(&mut sim, &mut store, &mut c, t, node, 0.2);
        }
        frame(&mut sim, &mut store, &mut c, t, 4.0);
        let early = store.value("ELEC_BAT_1_CURRENT");
        println!("charging: {:?} V, {early:.1} A / {:.1} A", volts(&store), store.value("ELEC_BAT_2_CURRENT"));
        assert!(early > 10.0 && early < 60.0);
        frame(&mut sim, &mut store, &mut c, t, 30.0);
        assert!(store.value("ELEC_BAT_1_CURRENT") < early, "the current falls");
        // FCOM: a charging cycle of about 20 minutes brings a low battery back above 25.5 V
        frame(&mut sim, &mut store, &mut c, t, 1200.0);
        println!("after 20 min: {:?} V, {:.1} A / {:.1} A, contactors {} {}", volts(&store), store.value("ELEC_BAT_1_CURRENT"), store.value("ELEC_BAT_2_CURRENT"), store.value("ELEC_CONTACTOR_6PB1_IS_CLOSED"), store.value("ELEC_CONTACTOR_6PB2_IS_CLOSED"));
        assert_eq!(store.value("ELEC_CONTACTOR_6PB2_IS_CLOSED"), 0.0, "the full battery is disconnected");
        for node in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2"] {
            click(&mut sim, &mut store, &mut c, t, node, 0.2);
        }
        frame(&mut sim, &mut store, &mut c, t, 600.0);
        let [a2, b2] = volts(&store);
        println!("ten minutes after BAT OFF: {a2:.2} {b2:.2}");
        assert!(a2 > 25.5 && b2 > 25.5 && (a2 - b2).abs() > 0.02);
    }

    #[test]
    fn batteries_sag_during_an_apu_start_on_batteries() {
        std::env::set_var("A320_BAT", "26.6,26.3");
        let (mut sim, mut store) = build();
        std::env::remove_var("A320_BAT");
        let mut c = Cockpit::load();
        let t = &mut 10.0;
        frame(&mut sim, &mut store, &mut c, t, 2.0);
        for node in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2", "PUSH_OVHD_APU_MASTERSW"] {
            click(&mut sim, &mut store, &mut c, t, node, 0.1);
        }
        frame(&mut sim, &mut store, &mut c, t, 20.0);
        let before = store.value("ELEC_BAT_1_POTENTIAL");
        println!("on batteries {before:.2} V, {:.1} A / {:.1} A", store.value("ELEC_BAT_1_CURRENT"), store.value("ELEC_BAT_2_CURRENT"));
        click(&mut sim, &mut store, &mut c, t, "PUSH_OVHD_APU_START", 1.0);
        let mut lowest = 99.0_f64;
        for _ in 0..90 {
            frame(&mut sim, &mut store, &mut c, t, 1.0);
            lowest = lowest.min(store.value("ELEC_BAT_1_POTENTIAL"));
        }
        println!("lowest during start {lowest:.2} V");
        assert_eq!(store.value("OVHD_APU_START_PB_IS_AVAILABLE"), 1.0);
        assert!(lowest < before - 2.0 && lowest > 20.0);
    }

    /// FCOM DSC-24-10-30-40 and DSC-24-10-30-20: which buses live on a parked aircraft.
    #[test]
    fn buses_follow_the_manual_on_the_ground() {
        let (mut sim, mut store) = build();
        let mut c = Cockpit::load();
        let t = &mut 10.0;
        frame(&mut sim, &mut store, &mut c, t, 3.0);
        let live = |s: &Store, bus: &str| s.value(&format!("ELEC_{bus}_BUS_IS_POWERED"));
        for bus in ["AC_1", "AC_2", "DC_BAT", "DC_ESS", "DC_GND_FLT_SVC"] {
            assert_eq!(live(&store, bus), 0.0, "cold and dark: {bus}");
        }
        assert_eq!(live(&store, "DC_HOT_1") + live(&store, "DC_HOT_2"), 2.0);
        for node in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2"] {
            click(&mut sim, &mut store, &mut c, t, node, 0.1);
        }
        frame(&mut sim, &mut store, &mut c, t, 5.0);
        for (bus, on) in [("AC_1", 0.0), ("AC_2", 0.0), ("AC_ESS", 0.0), ("AC_ESS_SHED", 0.0), ("AC_STAT_INV", 1.0),
            ("DC_1", 0.0), ("DC_2", 0.0), ("DC_BAT", 1.0), ("DC_ESS", 1.0), ("DC_ESS_SHED", 0.0), ("DC_GND_FLT_SVC", 0.0)] {
            assert_eq!(live(&store, bus), on, "batteries only: {bus}");
        }
        click(&mut sim, &mut store, &mut c, t, "PUSH_OVHD_ELEC_EXTPWR", 0.1);
        frame(&mut sim, &mut store, &mut c, t, 8.0);
        for bus in ["AC_1", "AC_2", "AC_ESS", "AC_ESS_SHED", "DC_1", "DC_2", "DC_BAT", "DC_ESS", "DC_GND_FLT_SVC"] {
            assert_eq!(live(&store, bus), 1.0, "external power: {bus}");
        }
    }

    #[test]
    fn thrust_levers_are_found_at_idle() {
        let (mut sim, mut store) = build();
        let mut c = Cockpit::load();
        let t = &mut 10.0;
        frame(&mut sim, &mut store, &mut c, t, 2.0);
        for n in 1..=2 {
            assert_eq!(store.value(&format!("AUTOTHRUST_TLA:{n}")), 0.0);
            assert_eq!(store.value(&format!("3D_THROTTLE_LEVER_POSITION_{n}")), 25.0);
            assert_eq!(store.value(&format!("XMLVAR_Throttle{n}Position")), 1.0);
        }
        c.resend();
        c.out.lines.clear();
        frame(&mut sim, &mut store, &mut c, t, 0.2);
        for line in c.out.lines.iter().filter(|l| l.contains("THROTTLE")) {
            println!("{line}");
        }
    }

    #[test]
    fn guarded_buttons_and_new_switches_respond() {
        let (mut sim, mut store) = build();
        let mut c = Cockpit::load();
        let t = &mut 10.0;
        frame(&mut sim, &mut store, &mut c, t, 2.0);
        for node in ["PUSH_OVHD_ELEC_BAT1", "PUSH_OVHD_ELEC_BAT2", "PUSH_OVHD_ELEC_EXTPWR"] {
            click(&mut sim, &mut store, &mut c, t, node, 0.2);
        }
        for (guard, button, var) in [
            ("LOCK_OVHD_APU_MOUSE", "PUSH_OVHD_FIRE_APU", "FIRE_BUTTON_APU"),
            ("LOCK_OVHD_ENG1_MOUSE", "PUSH_OVHD_FIRE_ENG1", "FIRE_BUTTON_ENG1"),
        ] {
            click(&mut sim, &mut store, &mut c, t, button, 0.2);
            assert_eq!(store.value(var), 0.0, "the first click lifts the guard and leaves {button} in");
            click(&mut sim, &mut store, &mut c, t, guard, 0.2);
            click(&mut sim, &mut store, &mut c, t, guard, 0.2);
            click(&mut sim, &mut store, &mut c, t, button, 0.2);
            println!("{button}: {var}={}", store.value(var));
        }
        let mut step = |node: &str, action: &str, c: &mut Cockpit, sim: &mut Simulation<A320>, store: &mut Store, t: &mut f64, vars: &[&str]| {
            assert!(c.act(store, node, action), "missing {node}");
            c.act(store, node, "up");
            frame(sim, store, c, t, 0.5);
            println!("{node} {action}: {:?}", vars.iter().map(|v| (*v, store.value(v))).collect::<Vec<_>>());
        };
        for (node, action, vars) in [
            ("SWITCH_OVHD_EXTLT_BEACON", "down", vec!["LIGHT BEACON"]),
            ("SWITCH_OVHD_EXTLT_WING", "down", vec!["LIGHT WING:0", "LIGHT WING:1"]),
            ("SWITCH_OVHD_EXTLT_RWY", "down", vec!["LIGHT TAXI:2", "LIGHT TAXI:3"]),
            ("SWITCH_OVHD_EXTLT_NOSE", "cw", vec!["LIGHTING_LANDING_1"]),
            ("SWITCH_OVHD_EXTLT_NOSE", "cw", vec!["LIGHTING_LANDING_1", "CIRCUIT SWITCH ON:17"]),
            ("SWITCH_OVHD_EXTLT_LANDL", "cw", vec!["LIGHTING_LANDING_2", "LANDING_2_RETRACTED"]),
            ("SWITCH_OVHD_EXTLT_STROBE", "cw", vec!["LIGHTING_STROBE_0", "LIGHT STROBE"]),
            ("SWITCH_OVHD_INTLT_SEATBELT", "down", vec!["CABIN SEATBELTS ALERT SWITCH"]),
            ("SWITCH_AUTOBKR_ASKID", "down", vec!["ANTISKID BRAKES ACTIVE"]),
            ("SWITCH_RADIOL_1", "down", vec!["RMP_L_TOGGLE_SWITCH"]),
            ("KNOB_OVHD_AIRCOND_XBLEED", "cw", vec!["KNOB_OVHD_AIRCOND_XBLEED_POSITION"]),
            ("KNOB_SWITCHING_1", "cw", vec!["ATT_HDG_SWITCHING_KNOB"]),
            ("KNOB_ATC_STBY", "cw", vec!["TRANSPONDER_MODE", "TRANSPONDER STATE:1"]),
            ("PUSH_AUDIOL_VHF1", "down", vec!["XMLVAR_COM_1_VHF_L_SWITCH_DOWN"]),
            ("A32NX_KNOB_SELECTOR_ALT", "down", vec!["FCU_ALT_INCREMENT_1000"]),
            ("PUSH_ECAM_APU", "down", vec!["ECAM_SD_CURRENT_PAGE_INDEX"]),
            ("KNOB_ENGINES_MODE", "cw", vec!["TURB ENG IGNITION SWITCH EX1:1"]),
            ("SWITCH_ENGINES_ENG1", "flip", vec!["GENERAL ENG STARTER:1", "FUELSYSTEM VALVE SWITCH:1"]),
            ("SWITCH_ENGINES_ENG1", "flip", vec!["GENERAL ENG STARTER:1", "FUELSYSTEM VALVE SWITCH:1"]),
            ("LEVER_PARKINGBRAKE", "down", vec!["PARK_BRAKE_LEVER_POS", "BRAKE PARKING POSITION"]),
            ("LEVER_FLAPS", "ccw", vec!["FLAPS_HANDLE_INDEX", "FLAPS HANDLE INDEX"]),
            ("LEVER_THROTTLE_1", "cw", vec!["AUTOTHRUST_TLA:1"]),
        ] {
            step(node, action, &mut c, &mut sim, &mut store, t, &vars);
        }
    }


    #[test]
    fn a_quick_tap_on_an_ecam_key_is_held_long_enough_to_be_seen() {
        let mut keys = KeyHold::default();
        let down = "@H\tA32NX_ECP_DOOR_PRESSED".to_owned();
        let up = "@H\tA32NX_ECP_DOOR_RELEASED".to_owned();
        assert_eq!(keys.pass(vec![down.clone(), up.clone()], 1.0), vec![down.clone()]);
        assert!(keys.pass(vec![], 1.1).is_empty());
        assert_eq!(keys.pass(vec![], 1.25), vec![up.clone()]);
        // a key held by hand is released at once
        assert_eq!(keys.pass(vec![down.clone()], 2.0), vec![down.clone()]);
        assert_eq!(keys.pass(vec![up.clone()], 2.5), vec![up]);
        let other = "@H\tA32NX_FCU_PUSH".to_owned();
        assert_eq!(keys.pass(vec![other.clone()], 3.0), vec![other]);
    }
}
