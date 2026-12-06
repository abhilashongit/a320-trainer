"""Builds bridge scenarios for the start-sequence catalogue and runs them in fast time."""
import json, subprocess, tempfile, os
BRIDGE = "/tmp/fbw_clone/aircraft/target/release/a320_bridge"

WATCH = []
for n in (1, 2):
    WATCH += [f"ENGINE_N1:{n}", f"ENGINE_N2:{n}", f"ENGINE_EGT:{n}", f"ENGINE_FF:{n}", f"FUEL_USED:{n}", f"ENG OIL QUANTITY:{n}",
              f"ENG OIL PRESSURE:{n}", f"GENERAL ENG OIL TEMPERATURE:{n}", f"TURB ENG VIBRATION:{n}", f"GENERAL ENG STARTER ACTIVE:{n}",
              f"FADEC_IGNITER_A_ACTIVE_ENG{n}", f"FADEC_IGNITER_B_ACTIVE_ENG{n}", f"ENGINE_STATE:{n}", f"TRAINER_ENG{n}_PHASE",
              f"TRAINER_ENG{n}_ECAM", f"TRAINER_ENG{n}_ABORT", f"ELEC_ENG_GEN_{n}_POTENTIAL", f"COND_PACK_FLOW_VALVE_{n}_IS_OPEN",
              f"PNEU_ENG_{n}_STARTER_VALVE_OPEN", f"PNEU_ENG_{n}_STARTER_CONTAINER_PRESSURE", f"PNEU_ENG_{n}_REGULATED_TRANSDUCER_PRESSURE",
              f"PNEU_ENG_{n}_PR_VALVE_OPEN", f"AUTOTHRUST_TLA:{n}", f"ELEC_ENG_GEN_{n}_IDG_OIL_OUTLET_TEMPERATURE", f"TRAINER_ENG{n}_DISPLAY_VALID"]
WATCH += ["APU_N", "APU_EGT", "APU_BLEED_AIR_VALVE_OPEN", "APU_BLEED_AIR_PRESSURE", "PNEU_XBLEED_VALVE_FULLY_OPEN",
          "HYD_GREEN_SYSTEM_1_SECTION_PRESSURE", "HYD_YELLOW_SYSTEM_1_SECTION_PRESSURE", "HYD_BLUE_SYSTEM_1_SECTION_PRESSURE",
          "HYD_PTU_SHAFT_RPM", "ELEC_AC_1_BUS_IS_POWERED", "ELEC_AC_2_BUS_IS_POWERED", "ELEC_EXT_PWR_POTENTIAL", "XMLVAR_ENG_MODE_SEL",
          "ENGINE_IDLE_N2", "FUEL TANK LEFT MAIN QUANTITY", "FUEL TANK RIGHT MAIN QUANTITY"]

def click(node, hold=0.2): return ["click", node, hold]

def power_up(power, ambient):
    s = []
    temp, inhg, alt = ambient
    s += [["set", "AMBIENT TEMPERATURE", temp], ["set", "TOTAL AIR TEMPERATURE", temp], ["set", "AMBIENT PRESSURE", inhg],
          ["set", "PRESSURE ALTITUDE", alt], ["run", 2], ["label", "P01 batteries"], click("PUSH_OVHD_ELEC_BAT1"), click("PUSH_OVHD_ELEC_BAT2"), ["run", 2]]
    if power == "EXT":
        s += [["label", "P02 external power"], click("PUSH_OVHD_ELEC_EXTPWR"), ["run", 5]]
    s += [["label", "P03 APU start"], click("PUSH_OVHD_APU_MASTERSW"), ["run", 20], click("PUSH_OVHD_APU_START", 1.0), ["run", 90],
          ["label", "P04 APU bleed"], click("PUSH_OVHD_AIRCOND_APUBLEED"), ["run", 20]]
    return s

def start(n, manual, wait=75):
    s = [["label", f"S ENG{n} start"]]
    if manual:
        s += [click(f"PUSH_OVHD_ENGMANSTART_{n}"), ["run", 30], click(f"SWITCH_ENGINES_ENG{n}"), ["run", wait], click(f"PUSH_OVHD_ENGMANSTART_{n}")]
    else:
        s += [click(f"SWITCH_ENGINES_ENG{n}"), ["run", wait]]
    s += [["label", f"P07 ENG{n} running"], ["run", 5]]
    return s

def crossbleed_prep(supplier, receiver):
    # APU BLEED OFF, supplying ENG BLEED stays ON, receiving ENG BLEED OFF, X BLEED OPEN, thrust up for bleed pressure
    s = [["label", "XB prep"], click("PUSH_OVHD_AIRCOND_APUBLEED"), click(f"PUSH_OVHD_AIRCOND_ENG{receiver}BLEED"),
         ["act", "KNOB_OVHD_AIRCOND_XBLEED", "cw"], ["run", 3]]
    s += [["act", f"LEVER_THROTTLE_{supplier}", "step_up"]] + [["act", f"LEVER_THROTTLE_{supplier}", "slide_up"]] * 7 + [["run", 15]]
    return s

def crossbleed_restore(supplier, receiver):
    return [["act", f"LEVER_THROTTLE_{supplier}", "step_down"]] + [["act", f"LEVER_THROTTLE_{supplier}", "slide_down"]] * 7 + [
        ["act", "KNOB_OVHD_AIRCOND_XBLEED", "ccw"], click(f"PUSH_OVHD_AIRCOND_ENG{receiver}BLEED"), ["run", 3]]

def shutdown(n):
    return [["label", f"P14 ENG{n} shutdown"], click(f"SWITCH_ENGINES_ENG{n}"), ["run", 60]]

def run(steps, every=0.5):
    with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as f:
        json.dump({"watch": WATCH, "every": every, "steps": steps}, f)
    out = subprocess.run([BRIDGE, "--scenario", f.name], capture_output=True, text=True, timeout=1800,
                         env={**os.environ, "A320_BAT": "25.6,25.6"})
    os.unlink(f.name)
    rows = [json.loads(l) for l in out.stdout.splitlines() if l.startswith("{")]
    return rows, out.stderr
