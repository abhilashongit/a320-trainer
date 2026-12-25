//! Every clickable, annunciator and moving part, driven by FlyByWire's behaviour scripts.

use crate::rpn::{compile, run, Host, Op, Value};
use crate::{breakers, sim, Store};
use std::collections::{HashMap, HashSet};

type Script = Vec<Vec<Op>>;

#[derive(serde::Deserialize, Default)]
#[serde(default)]
struct RawState {
    code: String,
    test: String,
}

#[derive(serde::Deserialize, Default)]
#[serde(default)]
struct RawControl {
    node: String,
    anim: String,
    kind: String,
    press: Vec<String>,
    release: Vec<String>,
    cw: Vec<String>,
    ccw: Vec<String>,
    push: Vec<String>,
    pull: Vec<String>,
    states: Vec<RawState>,
    anim_code: String,
    down_state: String,
    sounds: Vec<String>,
    invert: bool,
}

#[derive(serde::Deserialize)]
struct RawLight {
    node: String,
    code: String,
    pot: Option<String>,
}

#[derive(serde::Deserialize)]
struct RawCode {
    node: Option<String>,
    code: String,
    #[serde(default)]
    once: bool,
}

#[derive(serde::Deserialize)]
struct Definition {
    controls: Vec<RawControl>,
    lights: Vec<RawLight>,
    visibility: Vec<RawCode>,
    updates: Vec<RawCode>,
}

pub struct Control {
    pub kind: String,
    anim: String,
    press: Script,
    release: Script,
    cw: Script,
    ccw: Script,
    push: Script,
    pull: Script,
    states: Vec<(Vec<Op>, Vec<Op>)>,
    anim_code: Option<Vec<Op>>,
    down_state: Option<Vec<Op>>,
    pub sounds: Vec<String>,
    invert: bool,
    /// Seconds the control must be held before it acts.
    hold: f64,
    /// Actions of a switch that has no readable position: forward, backward, centre.
    spring: Vec<Vec<Op>>,
}

/// Things produced by scripts that leave the systems process.
#[derive(Default)]
pub struct Outbox {
    pub lines: Vec<String>,
    pub unhandled: HashSet<String>,
}

impl Control {
    #[cfg(test)]
    pub fn hold_time(&self) -> f64 {
        self.hold
    }
}

pub struct Cockpit {
    pub controls: HashMap<String, Control>,
    lights: Vec<(String, Vec<Op>, Option<String>)>,
    visibility: Vec<(String, Vec<Op>)>,
    updates: Vec<(String, Vec<Op>, bool)>,
    locals: HashMap<String, Value>,
    /// node -> (time pressed, action already fired)
    pressed: HashMap<String, (f64, bool)>,
    sent: HashMap<(char, String), f64>,
    /// switches that return to centre: (when, part)
    springs: Vec<(f64, String)>,
    pub out: Outbox,
    pub time: f64,
    pub problems: Vec<String>,
}

struct Context<'a> {
    store: &'a mut Store,
    locals: &'a mut HashMap<String, Value>,
    out: &'a mut Outbox,
    node: &'a str,
    event: &'a str,
    time: f64,
}

pub fn local_name(name: &str) -> &str {
    name.strip_prefix("A32NX_").unwrap_or(name)
}

impl Host for Context<'_> {
    fn read(&mut self, kind: char, name: &str, unit: &str) -> Value {
        Value::Num(match kind {
            'L' => {
                let name = local_name(name);
                self.store.value(breakers::bus_behind(self.node, name).unwrap_or(name))
            }
            'A' => {
                let v = self.store.value(name);
                if name.starts_with("LIGHT POTENTIOMETER")
                    && (unit.contains("over") || unit == "position" || unit == "number")
                {
                    v / 100.0
                } else {
                    v
                }
            }
            'E' => self.time,
            'O' | 'I' => {
                return self
                    .locals
                    .get(&format!("{}/{name}", if kind == 'O' { self.node } else { "" }))
                    .cloned()
                    .unwrap_or(Value::Num(0.0))
            }
            'M' => {
                return if name == "Event" {
                    Value::Str(self.event.to_owned())
                } else {
                    Value::Num(0.0)
                }
            }
            _ => self.store.value(&format!("{kind}:{name}")),
        })
    }

    fn write(&mut self, kind: char, name: &str, unit: &str, args: &[Value]) {
        let first = args.first().map(Value::num).unwrap_or(0.0);
        match kind {
            'L' => self.store.set(local_name(name), first),
            'A' => {
                let scaled = if name.starts_with("LIGHT POTENTIOMETER") && unit.contains("over") {
                    first * 100.0
                } else {
                    first
                };
                self.store.set(name, scaled)
            }
            'O' | 'I' => {
                let key = format!("{}/{name}", if kind == 'O' { self.node } else { "" });
                self.locals.insert(key, args[0].clone());
            }
            'K' => sim::event(self.store, name, args, self.out),
            'F' => {
                if let Some(Value::Str(event)) = args.first() {
                    sim::event(self.store, event, &[], self.out)
                }
            }
            'H' => {
                crate::mcdu::key(self.store, name);
                self.out.lines.push(format!("@H\t{name}"))
            }
            'B' => {
                if let Some(base) = name.strip_suffix("_Set") {
                    self.store.set(&format!("B:{base}"), first)
                } else {
                    self.store.set(&format!("B:{name}"), first)
                }
            }
            _ => {}
        }
    }
}

impl Cockpit {
    pub fn load() -> Self {
        let def: Definition = serde_json::from_str(include_str!("../controls.json"))
            .expect("cockpit definition is valid");
        let mut problems = Vec::new();
        let mut one = |code: &str, node: &str| -> Option<Vec<Op>> {
            if code.is_empty() {
                return None;
            }
            match compile(code) {
                Ok(ops) => Some(ops),
                Err(e) => {
                    problems.push(format!("{node}: {e}"));
                    None
                }
            }
        };
        let mut controls = HashMap::new();
        for c in def.controls {
            let n = c.node.clone();
            let mut many = |list: &[String]| -> Script {
                list.iter().filter_map(|s| one(s, &n)).collect()
            };
            let mut control = Control {
                press: many(&c.press),
                release: many(&c.release),
                cw: many(&c.cw),
                ccw: many(&c.ccw),
                push: many(&c.push),
                pull: many(&c.pull),
                states: Vec::new(),
                anim_code: None,
                down_state: None,
                hold: 0.0,
                spring: Vec::new(),
                kind: c.kind,
                anim: c.anim,
                sounds: c.sounds,
                invert: c.invert,
            };
            for s in &c.states {
                if let (Some(test), Some(code)) = (one(&s.test, &n), one(&s.code, &n)) {
                    control.states.push((test, code));
                }
            }
            if control.states.is_empty() && !c.states.is_empty() {
                let codes: Vec<Vec<Op>> = c.states.iter().filter_map(|s| one(&s.code, &n)).collect();
                if codes.len() == 3 {
                    control.spring = vec![codes[2].clone(), codes[0].clone(), codes[1].clone()];
                } else if codes.len() == 2 {
                    control.spring = vec![codes[0].clone(), codes[1].clone()];
                }
            }
            if n == "KNOB_RUDDERTRIM" && control.states.len() == 3 {
                control.spring = vec![control.states[2].1.clone(), control.states[0].1.clone()];
                control.states.clear();
            }
            // a bare number is a template default, not a real position
            if c.anim_code.parse::<f64>().is_err() {
                control.anim_code = one(&c.anim_code, &n);
            }
            control.down_state = one(&c.down_state, &n);
            // guards over protected switches: click to open or close
            if n.starts_with("LOCK_") && control.press.is_empty() {
                control.kind = "guard".into();
                control.press = vec![compile(&format!("(L:GUARD_{n}) ! (>L:GUARD_{n})")).unwrap()];
                control.anim_code = Some(compile(&format!("(L:GUARD_{n}) 100 *")).unwrap());
            }
            // the APU START pushbutton needs a firm, held press
            if n == "PUSH_OVHD_APU_START" {
                control.hold = 0.8;
            }
            if let Some(i) = ["1", "2"].iter().position(|i| n == format!("LEVER_THROTTLE_{i}")) {
                control.kind = "lever".into();
                control.anim = format!("throttle_lever_{i}");
                control.anim_code =
                    Some(compile(&format!("(L:A32NX_3D_THROTTLE_LEVER_POSITION_{})", i + 1)).unwrap());
            }
            // the flap lever itself and its lift collar move on separate parts
            if n == "LEVER_FLAPS" {
                control.anim = "flaps_lever".into();
                control.anim_code = Some(compile("(L:A32NX_FLAPS_HANDLE_INDEX) 25 *").unwrap());
            }
            if n == "LEVER_ELEVATORTRIM_2" {
                control.anim = "lever_trimtab_elevator_key_pct_2".into();
                control.anim_code = Some(compile("(L:A32NX_HYD_TRIM_WHEEL_PERCENT)").unwrap());
            }
            if n == "LEVER_SPEEDBRAKE" {
                control.anim_code = Some(
                    compile("(L:A32NX_SPOILERS_ARMED) if{ 0 } els{ (L:A32NX_SPOILERS_HANDLE_POSITION) 66.67 * 33.33 + }")
                        .unwrap(),
                );
            }
            controls.insert(n, control);
        }
        // the overhead circuit breakers: a click pulls or pushes one, whatever it feeds
        for b in breakers::list() {
            let (row, place) = (&b.row, (1u32 << (b.column - 1)) as f64);
            controls.insert(
                b.node.clone(),
                Control {
                    kind: "breaker".into(),
                    anim: b.node.clone(),
                    press: Vec::new(),
                    release: Vec::new(),
                    cw: Vec::new(),
                    ccw: Vec::new(),
                    push: Vec::new(),
                    pull: Vec::new(),
                    states: Vec::new(),
                    anim_code: Some(
                        compile(&format!("(L:CB_49VU_{row}_TRIPPED_0) {place} / flr 2 % 100 *")).unwrap(),
                    ),
                    down_state: None,
                    sounds: vec!["mcdubuttons".into()],
                    invert: false,
                    hold: 0.0,
                    spring: Vec::new(),
                },
            );
        }
        // engine and APU fire pushbuttons sit under flip guards
        for unit in ["APU", "ENG1", "ENG2"] {
            let guard = compile(&format!("(L:A32NX_FIRE_GUARD_{unit}) 100 *")).unwrap();
            let click = controls
                .get(&format!("LOCK_OVHD_{unit}_MOUSE"))
                .map(|c| c.press.clone());
            if let (Some(click), Some(cover)) = (click, controls.get_mut(&format!("LOCK_OVHD_{unit}"))) {
                cover.kind = "guard".into();
                cover.press = click;
                cover.anim_code = Some(guard.clone());
            }
            if let Some(mouse) = controls.get_mut(&format!("LOCK_OVHD_{unit}_MOUSE")) {
                mouse.anim_code = Some(guard);
            }
            if let Some(button) = controls.get_mut(&format!("PUSH_OVHD_FIRE_{unit}")) {
                button.anim_code = Some(compile(&format!("(L:A32NX_FIRE_BUTTON_{unit}) 100 *")).unwrap());
            }
        }
        let lights = def
            .lights
            .into_iter()
            .filter_map(|l| one(&l.code, &l.node).map(|ops| (l.node, ops, l.pot)))
            .collect();
        let visibility = def
            .visibility
            .into_iter()
            .filter_map(|v| {
                let node = v.node.unwrap_or_default();
                one(&v.code, &node).map(|ops| (node, ops))
            })
            .collect();
        let updates = def
            .updates
            .into_iter()
            .filter_map(|u| {
                let node = u.node.unwrap_or_default();
                let once = u.once;
                one(&u.code, &node).map(|ops| (node, ops, once))
            })
            .collect();
        Cockpit {
            controls,
            lights,
            visibility,
            updates,
            locals: HashMap::new(),
            pressed: HashMap::new(),
            sent: HashMap::new(),
            springs: Vec::new(),
            out: Outbox::default(),
            time: 0.0,
            problems,
        }
    }

    fn exec(&mut self, store: &mut Store, node: &str, event: &str, ops: &[Op]) -> f64 {
        let mut context = Context {
            store,
            locals: &mut self.locals,
            out: &mut self.out,
            node,
            event,
            time: self.time,
        };
        run(ops, &mut context)
    }

    fn position(&mut self, store: &mut Store, node: &str, c: &Control) -> Option<usize> {
        c.states
            .iter()
            .position(|(test, _)| self.exec(store, node, "", test) != 0.0)
    }

    fn sound(&mut self, c: &Control, which: usize, node: &str) {
        if let Some(name) = c.sounds.get(which).or_else(|| c.sounds.first()) {
            self.out.lines.push(format!("@S\t{name}\t{node}"));
        }
    }

    /// One user gesture on a control: down, up, cw, ccw, push or pull.
    pub fn act(&mut self, store: &mut Store, node: &str, action: &str) -> bool {
        // "flip": a click on a two-position switch moves it to the other position
        if action == "flip" {
            let Some(c) = self.controls.remove(node) else {
                return false;
            };
            let upper = self.position(store, node, &c) == Some(1);
            let two = c.states.len() == 2;
            self.controls.insert(node.to_owned(), c);
            if !two {
                self.act(store, node, "down");
                return self.act(store, node, "up");
            }
            return self.act(store, node, if upper { "ccw" } else { "cw" });
        }
        if node == "LEVER_THROTTLE_BOTH" {
            sim::levers_together(store, action);
            return true;
        }
        let Some(c) = self.controls.remove(node) else {
            return false;
        };
        match action {
            "down" => {
                self.pressed.insert(node.to_owned(), (self.time, c.hold == 0.0));
                if c.kind == "breaker" {
                    // it is heard when it moves (`tick`), by hand or by itself
                    if let Some(b) = breakers::list().iter().find(|b| b.node == node) {
                        breakers::toggle(store, &b.id);
                    }
                } else {
                    self.sound(&c, 0, node);
                }
                sim::lever(store, node, "down");
                if c.hold == 0.0 {
                    for s in &c.press {
                        self.exec(store, node, "LeftSingle", s);
                    }
                }
            }
            "up" => {
                if self.pressed.remove(node).is_some() {
                    if c.kind == "button" {
                        self.sound(&c, 1, node);
                    }
                    for s in &c.release {
                        self.exec(store, node, "LeftRelease", s);
                    }
                }
            }
            "cw" | "ccw" => {
                let up = action == "cw";
                let event = if up { "WheelUp" } else { "WheelDown" };
                if !c.spring.is_empty() {
                    self.sound(&c, 0, node);
                    let code = c.spring[if up { 0 } else { 1 }].clone();
                    self.exec(store, node, event, &code);
                    if c.spring.len() == 3 {
                        self.springs.push((self.time + 0.4, node.to_owned()));
                    }
                } else if sim::lever(store, node, action) {
                    self.sound(&c, 0, node);
                } else if !c.states.is_empty() {
                    let n = c.states.len();
                    let now = self.position(store, node, &c).unwrap_or(0);
                    let next = if up { (now + 1).min(n - 1) } else { now.saturating_sub(1) };
                    if next != now {
                        self.sound(&c, 0, node);
                        let code = c.states[next].1.clone();
                        self.exec(store, node, event, &code);
                    }
                } else {
                    let list = if up { &c.cw } else { &c.ccw };
                    self.sound(&c, 0, node);
                    for s in list {
                        self.exec(store, node, event, s);
                    }
                }
            }
            // continuous travel of the thrust levers
            "step_up" | "step_down" | "slide_up" | "slide_down" | "drag_up" | "drag_down" | "rest" => {
                sim::lever(store, node, action);
            }
            "push" | "pull" => {
                let list = if action == "push" { &c.push } else { &c.pull };
                self.sound(&c, 0, node);
                for s in list {
                    self.exec(store, node, action, s);
                }
            }
            _ => {}
        }
        self.controls.insert(node.to_owned(), c);
        true
    }

    fn change(&mut self, kind: char, node: &str, value: f64) {
        let value = (value * 1000.0).round() / 1000.0;
        if self.sent.get(&(kind, node.to_owned())) != Some(&value) {
            self.sent.insert((kind, node.to_owned()), value);
            self.out.lines.push(format!("@{kind}\t{node}\t{value}"));
        }
    }

    #[cfg(test)]
    pub fn snapshot(&self) -> Vec<String> {
        let mut v: Vec<String> = self.locals.iter().map(|(k, v)| format!("{k}={v:?}")).collect();
        v.sort();
        v
    }

    /// How far a part's animation stands, 0 to 100.
    #[cfg(test)]
    pub fn motion(&self, node: &str) -> f64 {
        self.sent.get(&('A', node.to_owned())).copied().unwrap_or(0.0)
    }

    #[cfg(test)]
    pub fn lit(&self) -> Vec<String> {
        let mut v: Vec<String> = self
            .sent
            .iter()
            .filter(|((kind, _), value)| *kind == 'L' && **value > 0.2)
            .map(|((_, node), value)| format!("{node}={value}"))
            .collect();
        v.sort();
        v
    }

    /// Sends everything again on the next tick (used when an app connects).
    pub fn resend(&mut self) {
        self.sent.clear();
    }

    pub fn tick(&mut self, store: &mut Store, time: f64) {
        self.time = time;
        // held pushbuttons that act only after a moment
        let due: Vec<String> = self
            .pressed
            .iter()
            .filter(|(node, (since, fired))| {
                !*fired && self.controls.get(*node).is_some_and(|c| time - since >= c.hold)
            })
            .map(|(node, _)| node.clone())
            .collect();
        for node in due {
            if let Some(p) = self.pressed.get_mut(&node) {
                p.1 = true;
            }
            if let Some(c) = self.controls.remove(&node) {
                for s in &c.press {
                    self.exec(store, &node, "LeftSingle", s);
                }
                self.controls.insert(node, c);
            }
        }

        let back: Vec<String> = self.springs.iter().filter(|s| s.0 <= time).map(|s| s.1.clone()).collect();
        self.springs.retain(|s| s.0 > time);
        for node in back {
            if let Some(c) = self.controls.remove(&node) {
                if let Some(centre) = c.spring.get(2) {
                    self.exec(store, &node, "", centre);
                }
                self.controls.insert(node, c);
            }
        }
        sim::tick(store);
        let page_key = self.pressed.iter().filter(|(n, _)| breakers::page_key(store, n)).map(|(_, p)| time - p.0 + 0.05).fold(0.0, f64::max);
        store.set("TRAINER_ECAM_PAGE_KEY_S", page_key);

        let mut updates = std::mem::take(&mut self.updates);
        for (node, ops, _) in &updates {
            self.exec(store, node, "", ops);
        }
        updates.retain(|(_, _, once)| !once);
        self.updates = updates;

        let lights = std::mem::take(&mut self.lights);
        for (node, ops, pot) in &lights {
            let mut v = self.exec(store, node, "", ops).clamp(0.0, 1.0);
            if breakers::panel_breaker(node, pot.is_some()).is_some_and(|id| !breakers::closed(store, id)) {
                v = 0.0;
            }
            if node == "PUSH_ATC_FAIL_SEQ2" && store.value("TRAINER_ATC_FAIL") > 0.5 {
                v = 1.0;
            }
            if let Some(index) = pot {
                v *= store.value(&format!("LIGHT POTENTIOMETER:{index}")) / 100.0;
            }
            self.change('L', node, v);
        }
        self.lights = lights;

        let visibility = std::mem::take(&mut self.visibility);
        for (node, ops) in &visibility {
            let v = (self.exec(store, node, "", ops) != 0.0) as i32 as f64;
            self.change('V', node, v);
        }
        self.visibility = visibility;

        let controls = std::mem::take(&mut self.controls);
        let mut anims = Vec::new();
        for (node, c) in &controls {
            if c.anim.is_empty() {
                continue;
            }
            let held = c.kind == "button" && self.pressed.contains_key(node);
            let value = if held {
                100.0
            } else if let Some(code) = &c.anim_code {
                self.exec(store, node, "", code)
            } else if !c.states.is_empty() {
                let n = c.states.len().max(2) - 1;
                let p = self.position(store, node, c).unwrap_or(0) as f64 * 100.0 / n as f64;
                if c.invert {
                    100.0 - p
                } else {
                    p
                }
            } else if let Some(code) = &c.down_state {
                if self.exec(store, node, "", code) != 0.0 {
                    70.0
                } else {
                    0.0
                }
            } else {
                0.0
            };
            anims.push((node.clone(), value.clamp(0.0, 100.0)));
        }
        self.controls = controls;
        for (node, v) in anims {
            let breaker = node.starts_with("CB_49VU_");
            let was = self.sent.get(&('A', node.clone())).copied();
            if breaker && was.is_some_and(|was| was != v) {
                self.out.lines.push(format!("@S\tmcdubuttons\t{node}"));
            }
            self.change('A', &node, v);
        }
    }
}
