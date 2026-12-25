//! The small part of Flight Simulator that the cockpit scripts rely on: sim events,
//! throttle detents, and a stand-in for the autopilot control panel logic.

use crate::breakers;
use crate::cockpit::Outbox;
use crate::rpn::Value;
use crate::Store;

fn toggle(store: &mut Store, name: &str) {
    let v = if store.value(name) > 0.5 { 0.0 } else { 1.0 };
    store.set(name, v);
}

fn flaps(store: &mut Store, step: f64) {
    let i = (store.value("FLAPS_HANDLE_INDEX") + step).clamp(0.0, 4.0);
    store.set("FLAPS_HANDLE_INDEX", i);
    store.set("FLAPS_HANDLE_PERCENT", i / 4.0);
}

/// Throttle lever detents: max reverse, reverse idle, idle, climb, FLX/MCT and TOGA (lever angle in degrees).
const DETENTS: [f64; 6] = [-20.0, -6.0, 0.0, 25.0, 35.0, 45.0];

/// How far one step of a held key, a drag or a scroll moves a thrust lever (degrees of lever angle).
const LEVER_STEP: f64 = 1.0;
/// Drag steps it takes to pull a lever out of a detent with the mouse.
const DETENT_BREAKOUT: f64 = 6.0;

fn at_detent(tla: f64) -> bool {
    DETENTS.iter().any(|d| (d - tla).abs() < 0.01)
}

/// One step of continuous travel from `tla`: it never passes a detent, so the lever stops in each one. Between
/// reverse idle and idle there is nowhere to rest: the latching lever takes it straight across (FCOM DSC-70-30).
fn travel(tla: f64, up: bool) -> f64 {
    let (reverse_idle, idle) = (DETENTS[1], DETENTS[2]);
    if up {
        if tla > reverse_idle + 0.01 && tla < idle - 0.01 || (tla - reverse_idle).abs() < 0.01 {
            return idle;
        }
        let stop = DETENTS.iter().copied().find(|d| *d > tla + 0.01).unwrap_or(DETENTS[DETENTS.len() - 1]);
        (tla + LEVER_STEP).min(stop)
    } else {
        if tla <= idle + 0.01 && tla > reverse_idle + 0.01 {
            return reverse_idle;
        }
        let stop = DETENTS.iter().rev().copied().find(|d| *d < tla - 0.01).unwrap_or(DETENTS[0]);
        (tla - LEVER_STEP).max(stop)
    }
}

fn set_lever(store: &mut Store, n: usize, tla: f64) {
    let (model, detent) = lever_positions(tla);
    store.set(&format!("AUTOTHRUST_TLA:{n}"), tla);
    store.set(&format!("3D_THROTTLE_LEVER_POSITION_{n}"), model);
    store.set(&format!("XMLVAR_Throttle{n}Position"), detent);
}

/// Moves one lever. `step` is a fresh key press and may leave a detent; `slide` is the key still held and never
/// does; `drag` leaves a detent only after a firm pull; `rest` forgets that pull.
fn move_lever(store: &mut Store, n: usize, action: &str) {
    let now = store.value(&format!("AUTOTHRUST_TLA:{n}"));
    let push = format!("TRAINER_THR_PUSH_{n}");
    let up = action.ends_with("up");
    let moves = match action {
        "step_up" | "step_down" => true,
        "slide_up" | "slide_down" => !at_detent(now),
        "drag_up" | "drag_down" => {
            if at_detent(now) {
                let sign = if up { 1.0 } else { -1.0 };
                let before = store.value(&push);
                let count = if before * sign > 0.0 { before + sign } else { sign };
                let free = count.abs() >= DETENT_BREAKOUT;
                store.set(&push, if free { 0.0 } else { count });
                free
            } else {
                store.set(&push, 0.0);
                true
            }
        }
        _ => {
            store.set(&push, 0.0);
            false
        }
    };
    if moves {
        let next = travel(now, up);
        if (next - now).abs() > 1e-9 {
            set_lever(store, n, next);
        }
    }
}

/// Both levers on one key. A lever already in a detent waits there for the other one to arrive.
pub fn levers_together(store: &mut Store, action: &str) {
    let tla = [store.value("AUTOTHRUST_TLA:1"), store.value("AUTOTHRUST_TLA:2")];
    let up = action.ends_with("up");
    for (i, now) in tla.iter().enumerate() {
        let other = tla[1 - i];
        let ahead = if up { *now > other + 0.01 } else { *now < other - 0.01 };
        if !(action.starts_with("step") && ahead && at_detent(*now)) {
            move_lever(store, i + 1, action);
        }
    }
}

/// Where a lever angle puts the 3D lever (0 to 100, FlyByWire's table) and the model's detent number (1 is IDLE).
fn lever_positions(tla: f64) -> (f64, f64) {
    if tla < 0.0 {
        ((tla + 20.0) / 20.0 * 25.0, (tla + 20.0) / 20.0)
    } else if tla <= 25.0 {
        (25.0 + tla, tla / 25.0 + 1.0)
    } else {
        (50.0 + (tla - 25.0) * 2.5, tla / 10.0 - 0.5)
    }
}

/// Levers that are dragged in the simulator, stepped here by wheel or scroll.
/// Forward / up is "cw". Returns true when the part is one of these levers.
pub fn lever(store: &mut Store, node: &str, action: &str) -> bool {
    match node {
        "LEVER_THROTTLE_1" | "LEVER_THROTTLE_2" => {
            let n = if node.ends_with('2') { 2 } else { 1 };
            let now = store.value(&format!("AUTOTHRUST_TLA:{n}"));
            let next = match action {
                "cw" => DETENTS.iter().position(|d| *d > now + 0.1),
                "ccw" => DETENTS.iter().rposition(|d| *d < now - 0.1),
                _ => None,
            };
            match next {
                Some(i) => set_lever(store, n, DETENTS[i]),
                None => move_lever(store, n, action),
            }
            true
        }
        "LEVER_SPEEDBRAKE" => {
            let position = store.value("SPOILERS_HANDLE_POSITION");
            match action {
                // a click in the retracted position pulls the lever up to arm the ground spoilers
                "down" if position == 0.0 => toggle(store, "SPOILERS_ARMED"),
                "cw" => store.set("SPOILERS_HANDLE_POSITION", (position - 0.25).max(0.0)),
                "ccw" => {
                    store.set("SPOILERS_ARMED", 0.0);
                    store.set("SPOILERS_HANDLE_POSITION", (position + 0.25).min(1.0));
                }
                _ => {}
            }
            true
        }
        "LEVER_ELEVATORTRIM_1" | "LEVER_ELEVATORTRIM_2" => {
            let now = if store.value("TRAINER_TRIM_ACTIVE") > 0.5 {
                store.value("TRAINER_TRIM_TARGET")
            } else {
                store.value("HYD_TRIM_WHEEL_PERCENT")
            };
            let step = match action {
                "cw" => -1.0,
                "ccw" => 1.0,
                _ => return true,
            };
            store.set("TRAINER_TRIM_TARGET", (now + step).clamp(0.0, 100.0));
            store.set("TRAINER_TRIM_ACTIVE", 1.0);
            true
        }
        _ => false,
    }
}

/// An ARINC 429 word as the aircraft passes it around: float bits plus status.
fn word(value: f64, normal: bool) -> f64 {
    let ssm: u64 = if normal { 3 } else { 1 };
    ((value as f32).to_bits() as u64 + (ssm << 32)) as f64
}

fn bits(list: &[(u32, bool)]) -> f64 {
    let v: u32 = list.iter().filter(|(_, on)| *on).map(|(bit, _)| 1 << (bit - 1)).sum();
    word(v as f64, true)
}

/// Outputs of the stand-in flight control unit: panel windows, button lights and data words.
fn fcu_outputs(store: &mut Store) {
    // bits 24 and 25 of word 2 below: each of the two channels is healthy. Channel 1 is on DC essential (FCOM
    // PRO-ABN-ELEC, DC ESS BUS FAULT lists FCU 1 as lost, DC ESS SHED does not), channel 2 on DC 2
    let channel = [
        breakers::fed(store, "B05"),
        store.value("ELEC_DC_2_BUS_IS_POWERED") > 0.5,
    ];
    let powered = channel[0] || channel[1];
    store.set("FCU_HEALTHY", powered as i32 as f64);
    let on = |store: &Store, name: &str| store.value(name) > 0.5;
    let trk = on(store, "TRK_FPA_MODE_ACTIVE");
    let spd_sel = on(store, "TRAINER_FCU_SPD_SELECTED");
    let hdg_sel = on(store, "TRAINER_FCU_HDG_SELECTED");
    let vs_sel = on(store, "TRAINER_FCU_VS_SELECTED");
    let (spd, hdg, alt, vs) = (
        store.value("TRAINER_FCU_SPD"),
        store.value("TRAINER_FCU_HDG"),
        store.value("TRAINER_FCU_ALT"),
        store.value("TRAINER_FCU_VS"),
    );
    let mach = on(store, "TRAINER_FCU_MACH");
    for (name, v) in [
        ("FCU_AFS_DISPLAY_TRK_FPA_MODE", trk as i32 as f64),
        ("FCU_AFS_DISPLAY_MACH_MODE", mach as i32 as f64),
        ("FCU_AFS_DISPLAY_SPD_MACH_VALUE", spd),
        ("FCU_AFS_DISPLAY_SPD_MACH_DASHES", (!spd_sel) as i32 as f64),
        ("FCU_AFS_DISPLAY_SPD_MACH_MANAGED", (!spd_sel) as i32 as f64),
        ("FCU_AFS_DISPLAY_HDG_TRK_VALUE", hdg),
        ("FCU_AFS_DISPLAY_HDG_TRK_DASHES", (!hdg_sel) as i32 as f64),
        ("FCU_AFS_DISPLAY_HDG_TRK_MANAGED", (!hdg_sel) as i32 as f64),
        ("FCU_AFS_DISPLAY_ALT_VALUE", alt),
        ("FCU_AFS_DISPLAY_LVL_CH_MANAGED", 0.0),
        ("FCU_AFS_DISPLAY_VS_FPA_VALUE", vs),
        ("FCU_AFS_DISPLAY_VS_FPA_DASHES", (!vs_sel) as i32 as f64),
        ("FCU_SELECTED_AIRSPEED", word(spd, powered && spd_sel)),
        ("FCU_SELECTED_HEADING", word(hdg, powered && hdg_sel && !trk)),
        ("FCU_SELECTED_TRACK", word(hdg, powered && hdg_sel && trk)),
        ("FCU_SELECTED_ALTITUDE", word(alt, powered)),
        ("FCU_SELECTED_VERTICAL_SPEED", word(vs, powered && vs_sel && !trk)),
        ("FCU_SELECTED_FPA", word(vs / 1000.0, powered && vs_sel && trk)),
        ("FCU_ATS_DISCRETE_WORD", word(0.0, powered)),
        ("FCU_ATS_FMA_DISCRETE_WORD", word(0.0, powered)),
    ] {
        store.set(name, v);
    }
    let metric = on(store, "METRIC_ALT_TOGGLE");
    let fd_off = [on(store, "TRAINER_EFIS_L_FD"), on(store, "TRAINER_EFIS_R_FD")];
    store.set("FCU_DISCRETE_WORD_1", bits(&[(20, metric), (24, !trk), (25, trk)]));
    store.set("FCU_DISCRETE_WORD_2", bits(&[(20, true), (24, channel[0]), (25, channel[1]), (26, fd_off[0]), (27, fd_off[1])]));
    for (i, (side, long)) in [("L", "LEFT"), ("R", "RIGHT")].iter().enumerate() {
        let trainer = |store: &Store, s: &str| store.value(&format!("TRAINER_EFIS_{side}_{s}"));
        let std = trainer(store, "BARO_STD") > 0.5;
        let inhg = on(store, &format!("FCU_EFIS_{side}_BARO_IS_INHG"));
        let hpa = trainer(store, "BARO_HPA");
        let ls = trainer(store, "LS") > 0.5;
        let option = trainer(store, "OPTION") as i64;
        let mode = store.value(&format!("FCU_EFIS_{side}_EFIS_MODE")) as i64;
        let range = store.value(&format!("FCU_EFIS_{side}_EFIS_RANGE")) as i64;
        let shown = if std { 29.92 * 33.8639 } else { hpa };
        // what the flight control unit tells the navigation display and the flight management system
        store.set(&format!("EFIS_{side}_ND_MODE"), mode as f64);
        store.set(&format!("EFIS_{side}_ND_RANGE"), range as f64);
        let filter = if option > 0 { (1_i64 << (option - 1)) as f64 } else { 0.0 };
        store.set(&format!("EFIS_{side}_OPTION"), filter);
        for n in 1..=2 {
            let selector = store.value(&format!("FCU_EFIS_{side}_NAVAID_{n}_MODE"));
            store.set(&format!("EFIS_{side}_NAVAID_{n}_MODE"), selector);
        }
        store.set(&format!("BTN_LS_{}_FILTER_ACTIVE", i + 1), ls as i32 as f64);
        store.set(&format!("FCU_EFIS_{side}_DISPLAY_BARO_MODE"), if std { 0.0 } else { 1.0 });
        store.set(&format!("FCU_EFIS_{side}_DISPLAY_BARO_VALUE_MODE"), if std { 0.0 } else if inhg { 2.0 } else { 1.0 });
        store.set(&format!("FCU_EFIS_{side}_DISPLAY_BARO_VALUE"), if inhg { hpa / 33.8639 } else { hpa });
        store.set(&format!("FCU_{long}_EIS_BARO"), word(shown / 33.8639, powered));
        store.set(&format!("FCU_{long}_EIS_BARO_HPA"), word(shown, powered));
        let mut first = vec![(11, inhg)];
        for r in 0..5 {
            first.push((25 + r, range == r as i64));
        }
        store.set(&format!("FCU_{long}_EIS_DISCRETE_WORD_1"), bits(&first));
        let second = [
            (11, mode == 4),
            (12, mode == 3),
            (13, mode == 2),
            (14, mode == 1),
            (15, mode == 0),
            (17, option == 1),
            (18, option == 3),
            (19, option == 2),
            (20, option == 4),
            (21, option == 5),
            (22, ls),
            (23, fd_off[i]),
            (28, std),
            (29, !std),
        ];
        store.set(&format!("FCU_{long}_EIS_DISCRETE_WORD_2"), bits(&second));
        for (light, lit) in [
            ("FD", !fd_off[i]),
            ("LS", ls),
            ("CSTR", option == 1),
            ("VORD", option == 2),
            ("WPT", option == 3),
            ("NDB", option == 4),
            ("ARPT", option == 5),
        ] {
            store.set(&format!("FCU_EFIS_{side}_{light}_LIGHT_ON"), (powered && lit) as i32 as f64);
        }
    }
}

/// Outputs of stand-in flight control, guidance and traffic computers. The real ones are C++ and
/// TypeScript programs that are not run here, so each is "healthy" when it is powered and selected on.
fn computers(store: &mut Store) {
    let on = |store: &Store, name: &str| store.value(name) > 0.5;
    let ac1 = on(store, "ELEC_AC_1_BUS_IS_POWERED");
    let dc_ess = on(store, "ELEC_DC_ESS_BUS_IS_POWERED");
    let dc_shed = on(store, "ELEC_DC_ESS_SHED_BUS_IS_POWERED");
    let dc2 = on(store, "ELEC_DC_2_BUS_IS_POWERED");
    let normal = |v: f64| word(v, true);
    let no_data = word(0.0, false);

    let closed = |store: &Store, id: &str| breakers::closed(store, id);
    let elac = [
        dc_ess && closed(store, "B11") && on(store, "ELAC_1_PUSHBUTTON_PRESSED"),
        dc2 && on(store, "ELAC_2_PUSHBUTTON_PRESSED"),
    ];
    let fac = [
        dc_shed && closed(store, "B03") && closed(store, "B04") && on(store, "FAC_1_PUSHBUTTON_PRESSED"),
        dc2 && on(store, "FAC_2_PUSHBUTTON_PRESSED"),
    ];
    // computers that have lost their own supply, as the flight control data concentrators report them
    let elac_1_dead = dc_ess && !closed(store, "B11");
    let sec_1_dead = dc_ess && !closed(store, "B08");
    store.set("SEC_1_FAULT_LIGHT_ON", sec_1_dead as i32 as f64);
    let (elac_1_off, sec_1_off) = (!on(store, "ELAC_1_PUSHBUTTON_PRESSED"), !on(store, "SEC_1_PUSHBUTTON_PRESSED"));
    for i in 0..2 {
        let n = i + 1;
        let powered = [dc_shed && closed(store, "B02"), dc2][i];
        store.set(&format!("ELAC_{n}_DIGITAL_OP_VALIDATED"), elac[i] as i32 as f64);
        store.set(&format!("FAC_{n}_HEALTHY"), fac[i] as i32 as f64);
        let fac_value = if fac[i] { no_data } else { 0.0 };
        for name in [
            "V_3", "V_4", "V_MAN", "V_LS", "V_MAX", "V_FE_NEXT", "V_STALL_WARN", "V_ALPHA_LIM",
            "V_ALPHA_PROT", "SPEED_TREND", "SIDESLIP_TARGET",
        ] {
            store.set(&format!("FAC_{n}_{name}"), fac_value);
        }
        store.set(&format!("FAC_{n}_ESTIMATED_SIDESLIP"), if fac[i] { normal(0.0) } else { 0.0 });

        // guidance computer: flight directors engaged, no command bars while parked
        let fg = |v: f64| if powered { v } else { 0.0 };
        store.set(&format!("FMGC_{n}_DISCRETE_WORD_4"), fg(bits(&[(13, true)])));
        for name in ["DISCRETE_WORD_1", "DISCRETE_WORD_2", "DISCRETE_WORD_3", "DISCRETE_WORD_5", "DISCRETE_WORD_7", "ATS_DISCRETE_WORD"] {
            store.set(&format!("FMGC_{n}_{name}"), fg(normal(0.0)));
        }
        for name in [
            "ROLL_FD_COMMAND", "PITCH_FD_COMMAND", "YAW_FD_COMMAND", "PFD_SELECTED_SPEED", "PRESEL_SPEED",
            "PRESEL_MACH", "SPEED_MARGIN_HIGH", "SPEED_MARGIN_LOW", "FM_ALTITUDE_CONSTRAINT",
        ] {
            store.set(&format!("FMGC_{n}_{name}"), fg(no_data));
        }

        // flight control data concentrator: normal law while at least one ELAC works
        let concentrating = [dc_shed && closed(store, "B10"), dc2][i];
        let fcdc = |v: f64| if concentrating { v } else { 0.0 };
        let faults = bits(&[(11, elac[0] || elac[1]), (23, elac_1_dead), (25, sec_1_dead)]);
        store.set(&format!("FCDC_{n}_DISCRETE_WORD_1"), fcdc(faults));
        store.set(&format!("FCDC_{n}_DISCRETE_WORD_2"), fcdc(normal(0.0)));
        // word 3: which computers are switched off at their pushbuttons
        store.set(&format!("FCDC_{n}_DISCRETE_WORD_3"), fcdc(bits(&[(19, elac_1_off), (27, sec_1_off)])));
        for name in ["CAPT_PITCH_COMMAND", "CAPT_ROLL_COMMAND", "FO_PITCH_COMMAND", "FO_ROLL_COMMAND"] {
            store.set(&format!("FCDC_{n}_{name}"), fcdc(normal(0.0)));
        }
    }
    // traffic alert system in standby
    let tcas = |v: f64| if ac1 { v } else { 0.0 };
    store.set("TCAS_MODE_WORD", tcas(bits(&[(25, true)])));
    store.set("TCAS_FAULT_SUMMARY_WORD", tcas(normal(0.0)));
    store.set("TCAS_VERTICAL_RESOLUTION_ADVISORY_WORD", tcas(normal(0.0)));
}

/// An imported flight plan moves the aircraft to its departure airport: position, parked heading along the
/// departure runway, and the reported weather.
fn departure(store: &mut Store) {
    let sequence = store.value("TRAINER_DEP_SEQUENCE");
    if sequence == 0.0 {
        return;
    }
    // the variation arrives from the navigation database, possibly after the rest
    let heading = store.value("TRAINER_DEP_HDG").rem_euclid(360.0);
    store.set("PLANE HEADING DEGREES MAGNETIC", heading);
    store.set("PLANE HEADING DEGREES TRUE", (heading + store.value("TRAINER_DEP_MAGVAR")).rem_euclid(360.0));
    store.set("MAGVAR", store.value("TRAINER_DEP_MAGVAR"));
    if store.value("TRAINER_DEP_APPLIED") == sequence {
        return;
    }
    store.set("TRAINER_DEP_APPLIED", sequence);
    let elevation = store.value("TRAINER_DEP_ELEV");
    let qnh = store.value("TRAINER_DEP_QNH").clamp(900.0, 1070.0);
    let temperature = store.value("TRAINER_DEP_TEMP").clamp(-55.0, 55.0);
    // station pressure from QNH by the standard atmosphere
    let pressure = qnh * (1.0 - 6.8756e-6 * elevation).powf(5.2559);
    for (name, value) in [
        ("PLANE LATITUDE", store.value("TRAINER_DEP_LAT")),
        ("PLANE LONGITUDE", store.value("TRAINER_DEP_LON")),
        ("PLANE ALTITUDE", elevation),
        ("GROUND ALTITUDE", elevation),
        ("INDICATED ALTITUDE", elevation),
        ("PRESSURE ALTITUDE", elevation + (1013.25 - qnh) * 27.3),
        ("AMBIENT TEMPERATURE", temperature),
        ("TOTAL AIR TEMPERATURE", temperature),
        ("AMBIENT PRESSURE", pressure * 0.0295300),
        ("AMBIENT DENSITY", pressure * 100.0 / (287.05 * (temperature + 273.15)) / 515.379),
        ("SEA LEVEL PRESSURE", qnh),
        ("AMBIENT WIND DIRECTION", store.value("TRAINER_DEP_WIND_DIR")),
        ("AMBIENT WIND VELOCITY", store.value("TRAINER_DEP_WIND_KT")),
    ] {
        store.set(name, value);
    }
}

/// Drives the pitch trim actuator towards the position selected on the trim wheel.
pub fn tick(store: &mut Store) {
    departure(store);
    fcu_outputs(store);
    computers(store);
    let active = store.value("TRAINER_TRIM_ACTIVE") > 0.5;
    let error = (store.value("TRAINER_TRIM_TARGET") - store.value("HYD_TRIM_WHEEL_PERCENT")) / 100.0;
    let moving = active && error.abs() > 0.001;
    let speed = if moving { (1000.0 * error).clamp(-45.0, 45.0) } else { 0.0 };
    store.set("THS_MANUAL_CONTROL_ACTIVE", moving as i32 as f64);
    store.set("THS_MANUAL_CONTROL_SPEED", speed);
}

pub fn event(store: &mut Store, name: &str, args: &[Value], out: &mut Outbox) {
    // for two-value events the index is on top of the stack, the value below it
    let a = args.first().map(Value::num).unwrap_or(0.0);
    let b = args.get(1).map(Value::num);
    let index = a as i64;
    if let Some(rest) = name.strip_prefix("A32NX.FCU_") {
        fcu(store, rest, out);
        return;
    }
    match name {
        "LIGHT_POTENTIOMETER_SET" => {
            store.set(&format!("LIGHT POTENTIOMETER:{index}"), b.unwrap_or(0.0))
        }
        "LIGHT_POTENTIOMETER_7_SET" => store.set("LIGHT POTENTIOMETER:7", a),
        "LIGHT_POTENTIOMETER_8_SET" => store.set("LIGHT POTENTIOMETER:8", a),
        "LIGHT_POTENTIOMETER_9_SET" => store.set("LIGHT POTENTIOMETER:9", a),
        "CABIN_LIGHTS_SET" => store.set("LIGHT CABIN", b.unwrap_or(a)),
        "BEACON_LIGHTS_SET" => {
            store.set("LIGHT BEACON", a);
            store.set("LIGHT BEACON ON", a);
        }
        // here the light number is pushed first and the wanted state last
        "TAXI_LIGHTS_SET" | "WING_LIGHTS_SET" => {
            let kind = if name.starts_with("TAXI") { "TAXI" } else { "WING" };
            store.set(&format!("LIGHT {kind}:{}", b.unwrap_or(0.0) as i64), a);
        }
        "FUELSYSTEM_PUMP_TOGGLE" => {
            toggle(store, &format!("FUELSYSTEM PUMP SWITCH:{index}"));
            // whether it runs is a matter of its supply too (`breakers`)
        }
        "FUELSYSTEM_VALVE_OPEN" | "FUELSYSTEM_VALVE_CLOSE" | "FUELSYSTEM_VALVE_TOGGLE" => {
            let switch = format!("FUELSYSTEM VALVE SWITCH:{index}");
            let v = match name {
                "FUELSYSTEM_VALVE_OPEN" => 1.0,
                "FUELSYSTEM_VALVE_CLOSE" => 0.0,
                _ => 1.0 - store.value(&switch).min(1.0),
            };
            store.set(&switch, v);
            // the engines' LP valves and the crossfeed valve are moved by motors (`engine_model`, `breakers`)
            if index > 3 {
                store.set(&format!("FUELSYSTEM VALVE OPEN:{index}"), v);
            }
        }
        "FUELSYSTEM_JUNCTION_SET" => {
            store.set(&format!("FUELSYSTEM JUNCTION SETTING:{index}"), b.unwrap_or(0.0))
        }
        "ELECTRICAL_CIRCUIT_TOGGLE" => {
            toggle(store, &format!("CIRCUIT SWITCH ON:{index}"));
            let v = store.value(&format!("CIRCUIT SWITCH ON:{index}"));
            store.set(&format!("CIRCUIT ON:{index}"), v);
        }
        "ELECTRICAL_CIRCUIT_POWER_SETTING_SET" => {
            store.set(&format!("CIRCUIT POWER SETTING:{index}"), b.unwrap_or(0.0))
        }
        "APU_GENERATOR_SWITCH_TOGGLE" => {
            toggle(store, "OVHD_ELEC_APU_GEN_PB_IS_ON");
            let v = store.value("OVHD_ELEC_APU_GEN_PB_IS_ON");
            store.set("APU GENERATOR SWITCH:1", v);
            // the APU page reads it without an index
            store.set("APU GENERATOR SWITCH", v);
        }
        "TOGGLE_ALTERNATOR1" | "TOGGLE_ALTERNATOR2" => {
            let n = if name.ends_with('1') { 1 } else { 2 };
            toggle(store, &format!("OVHD_ELEC_ENG_GEN_{n}_PB_IS_ON"));
            let v = store.value(&format!("OVHD_ELEC_ENG_GEN_{n}_PB_IS_ON"));
            store.set(&format!("GENERAL ENG MASTER ALTERNATOR:{n}"), v);
        }
        "PARKING_BRAKES" => toggle(store, "PARK_BRAKE_LEVER_POS"),
        "FLAPS_INCR" => flaps(store, 1.0),
        "FLAPS_DECR" => flaps(store, -1.0),
        "SPOILERS_ARM_ON" => store.set("SPOILERS_ARMED", 1.0),
        "SPOILERS_ARM_OFF" => store.set("SPOILERS_ARMED", 0.0),
        "SPOILERS_SET" => store.set("SPOILERS_HANDLE_POSITION", (a / 16383.0).clamp(0.0, 1.0)),
        // the landing gear lever is locked down while the aircraft is on the ground
        "GEAR_UP" => {}
        "GEAR_DOWN" => store.set("GEAR HANDLE POSITION", 1.0),
        "PITOT_HEAT_ON" => store.set("PITOT HEAT", 1.0),
        "PITOT_HEAT_OFF" => store.set("PITOT HEAT", 0.0),
        "WINDSHIELD_DEICE_ON" => store.set("WINDSHIELD DEICE SWITCH", 1.0),
        "WINDSHIELD_DEICE_OFF" => store.set("WINDSHIELD DEICE SWITCH", 0.0),
        "TURBINE_IGNITION_SWITCH_SET1" => store.set("TURB ENG IGNITION SWITCH EX1:1", a),
        "TURBINE_IGNITION_SWITCH_SET2" => store.set("TURB ENG IGNITION SWITCH EX1:2", a),
        "ANTISKID_BRAKES_TOGGLE" => toggle(store, "ANTISKID BRAKES ACTIVE"),
        "CABIN_SEATBELTS_ALERT_SWITCH_TOGGLE" => toggle(store, "CABIN SEATBELTS ALERT SWITCH"),
        "MIXTURE1_RICH" => store.set("GENERAL ENG MIXTURE LEVER POSITION:1", 100.0),
        "MIXTURE2_RICH" => store.set("GENERAL ENG MIXTURE LEVER POSITION:2", 100.0),
        "KOHLSMAN_SET" => store.set(&format!("KOHLSMAN SETTING MB:{index}"), b.unwrap_or(0.0) / 16.0),
        "KOHLSMAN_INC" | "KOHLSMAN_DEC" => {
            let key = format!("KOHLSMAN SETTING MB:{index}");
            let d = if name.ends_with("INC") { 1.0 } else { -1.0 };
            store.set(&key, (store.value(&key) + d).clamp(745.0, 1100.0));
        }
        "RUDDER_TRIM_LEFT" | "RUDDER_TRIM_RIGHT" => {
            let d = if name.ends_with("LEFT") { -0.1 } else { 0.1 };
            let v = (store.value("RUDDER TRIM PCT") + d / 20.0).clamp(-1.0, 1.0);
            store.set("RUDDER TRIM PCT", v);
        }
        "RUDDER_TRIM_RESET" => store.set("RUDDER TRIM PCT", 0.0),
        "AXIS_ELEV_TRIM_SET" => store.set("ELEVATOR TRIM POSITION", a),
        "TURBINE_IGNITION_SWITCH_SET" => {
            for n in 1..=2 {
                store.set(&format!("TURB ENG IGNITION SWITCH EX1:{n}"), a);
            }
        }
        "COM_RADIO_SET_HZ" => store.set("COM ACTIVE FREQUENCY:1", a),
        "COM2_RADIO_SET_HZ" => store.set("COM ACTIVE FREQUENCY:2", a),
        "COM3_RADIO_SET_HZ" => store.set("COM ACTIVE FREQUENCY:3", a),
        "COM_STBY_RADIO_SET_HZ" => store.set("COM STANDBY FREQUENCY:1", a),
        "COM2_STBY_RADIO_SET_HZ" => store.set("COM STANDBY FREQUENCY:2", a),
        "COM3_STBY_RADIO_SET_HZ" => store.set("COM STANDBY FREQUENCY:3", a),
        "STROBES_ON" => store.set("LIGHT STROBE", 1.0),
        "STROBES_OFF" => store.set("LIGHT STROBE", 0.0),
        "XPNDR_SET" => store.set("TRANSPONDER CODE:1", a),
        "PILOT_TRANSMITTER_SET" => store.set("PILOT TRANSMITTER TYPE", a),
        "COPILOT_TRANSMITTER_SET" => store.set("COPILOT TRANSMITTER TYPE", a),
        // audio panel: knobs and listen selections are remembered, there is no radio traffic
        _ if name.contains("_VOLUME_") || name.contains("_IDENT_") || name.ends_with("_RECEIVE_SELECT") => {
            let key = format!("K:{name}:{index}");
            toggle(store, &key);
        }
        _ => {
            store.set(&format!("K:{name}"), a);
            out.unhandled.insert(name.to_owned());
        }
    }
}

/// Stand-in for the flight control unit computer, which FlyByWire ships as C++.
/// It covers what the panel and the PFD show on the ground.
fn fcu(store: &mut Store, command: &str, out: &mut Outbox) {
    let step = |store: &mut Store, name: &str, delta: f64, low: f64, high: f64| {
        let v = (store.value(name) + delta).clamp(low, high);
        store.set(name, v);
    };
    match command {
        "SPD_INC" => step(store, "TRAINER_FCU_SPD", 1.0, 100.0, 399.0),
        "SPD_DEC" => step(store, "TRAINER_FCU_SPD", -1.0, 100.0, 399.0),
        "SPD_PULL" => store.set("TRAINER_FCU_SPD_SELECTED", 1.0),
        "SPD_PUSH" => store.set("TRAINER_FCU_SPD_SELECTED", 0.0),
        "HDG_INC" | "HDG_DEC" => {
            let d = if command == "HDG_INC" { 1.0 } else { -1.0 };
            let v = (store.value("TRAINER_FCU_HDG") + d).rem_euclid(360.0);
            store.set("TRAINER_FCU_HDG", v);
        }
        "HDG_PULL" => store.set("TRAINER_FCU_HDG_SELECTED", 1.0),
        "HDG_PUSH" => store.set("TRAINER_FCU_HDG_SELECTED", 0.0),
        "ALT_INC" | "ALT_DEC" => {
            let size = if store.value("FCU_ALT_INCREMENT_1000") > 0.5 { 1000.0 } else { 100.0 };
            let d = if command == "ALT_INC" { size } else { -size };
            step(store, "TRAINER_FCU_ALT", d, 100.0, 49_000.0);
        }
        "ALT_PULL" | "ALT_PUSH" => {}
        "VS_INC" => step(store, "TRAINER_FCU_VS", 100.0, -6000.0, 6000.0),
        "VS_DEC" => step(store, "TRAINER_FCU_VS", -100.0, -6000.0, 6000.0),
        "VS_PULL" => store.set("TRAINER_FCU_VS_SELECTED", 1.0),
        "VS_PUSH" => {
            store.set("TRAINER_FCU_VS", 0.0);
            store.set("TRAINER_FCU_VS_SELECTED", 1.0);
        }
        "TRK_FPA_TOGGLE_PUSH" => toggle(store, "TRK_FPA_MODE_ACTIVE"),
        "SPD_MACH_TOGGLE_PUSH" => toggle(store, "TRAINER_FCU_MACH"),
        "METRIC_ALT_TOGGLE_PUSH" => toggle(store, "METRIC_ALT_TOGGLE"),
        _ => {
            if let Some(rest) = command.strip_prefix("EFIS_") {
                efis(store, rest, out);
            } else {
                out.unhandled.insert(format!("A32NX.FCU_{command}"));
            }
        }
    }
}

fn efis(store: &mut Store, command: &str, out: &mut Outbox) {
    let Some((side, action)) = command.split_once('_') else {
        return;
    };
    let name = |suffix: &str| format!("TRAINER_EFIS_{side}_{suffix}");
    match action {
        "FD_PUSH" => toggle(store, &name("FD")),
        "LS_PUSH" => toggle(store, &name("LS")),
        // the option buttons are exclusive: pressing the active one clears it
        "CSTR_PUSH" | "WPT_PUSH" | "VORD_PUSH" | "NDB_PUSH" | "ARPT_PUSH" => {
            let code = match action {
                "CSTR_PUSH" => 1.0,
                "VORD_PUSH" => 2.0,
                "WPT_PUSH" => 3.0,
                "NDB_PUSH" => 4.0,
                _ => 5.0,
            };
            let v = if store.value(&name("OPTION")) == code { 0.0 } else { code };
            store.set(&name("OPTION"), v);
        }
        "BARO_PUSH" => store.set(&name("BARO_STD"), 0.0),
        "BARO_PULL" => store.set(&name("BARO_STD"), 1.0),
        "BARO_INC" | "BARO_DEC" => {
            if store.value(&name("BARO_STD")) < 0.5 {
                let d = if action == "BARO_INC" { 1.0 } else { -1.0 };
                let v = (store.value(&name("BARO_HPA")) + d).clamp(745.0, 1100.0);
                store.set(&name("BARO_HPA"), v);
            }
        }
        _ => {
            out.unhandled.insert(format!("A32NX.FCU_EFIS_{command}"));
        }
    }
}
