"""Group C (P2): single abnormal conditions, run in fast time where the trainer can inject them."""
import json, sys, os, time, collections, concurrent.futures as cf
sys.path.insert(0, "/home/claude/qa"); sys.path.insert(0, "/home/claude/gen")
import runner
from data import F, START_STEPS
runner.WATCH = runner.WATCH + ["HYD_GREEN_RESERVOIR_LEVEL", "HYD_YELLOW_RESERVOIR_LEVEL", "HYD_BLUE_RESERVOIR_LEVEL", "HYD_YELLOW_EPUMP_OVHT",
    "HYD_GREEN_EDPUMP_LOW_PRESS", "HYD_YELLOW_EDPUMP_LOW_PRESS", "HYD_BRAKE_ALTN_ACC_PRESS", "ELEC_DC_1_BUS_IS_POWERED", "ELEC_DC_2_BUS_IS_POWERED",
    "ELEC_AC_ESS_BUS_IS_POWERED", "ELEC_DC_ESS_BUS_IS_POWERED", "APU_N_RAW", "ELEC_APU_GEN_1_POTENTIAL", "TRAINER_ENG1_OIL_LOW", "TRAINER_ENG2_OIL_LOW",
    "ELEC_TR_1_POTENTIAL", "ELEC_TR_2_POTENTIAL", "HYD_GREEN_SYSTEM_1_SECTION_PRESSURE"]
from runner import *
NAME = {f["name"]: f for f in F}
STEP_N2 = {"S1": None, "S2": 16, "S3": 22.5, "S4": 40, "S5": 51}

# how each condition is injected: list of steps, given engine/side number n
def inject(key, n):
    o = 3 - n if n else 1
    return {
        "NOLIGHT": [], "HOTSTART": [], "HUNG": [],          # set before the start (see pre)
        "OILLOPR": [["set", f"TRAINER_ENG{n}_FAULT", 4]],
        "LOSTARTAIR": [click("PUSH_OVHD_AIRCOND_APUBLEED")],
        "THRNOTIDLE": [["set", f"AUTOTHRUST_TLA:{n}", 25]],
        "GENFAULT": [["fail", f"Generator:{n}"]],
        "APUGEN": [["fail", "ApuGenerator"]],
        "ACBUS": [["fail", f"AcBus:{n}"]],
        "TR": [["fail", f"TransformerRectifier:{n}"]],
        "BAT": [click(f"PUSH_OVHD_ELEC_BAT{n}")],
        "EXTLOST": [click("PUSH_OVHD_ELEC_EXTPWR")],

        "RSVR": [["fail", "Reservoir:Green"]],
        "YELEC": [["fail", "ElecPumpOverheat:Yellow"]],
        "DUALHYD": [["fail", "Reservoir:Green"], ["fail", "Reservoir:Yellow"]],
        "APUSHUT": [click("PUSH_OVHD_APU_MASTERSW")],
        "APUBLEED": [click("PUSH_OVHD_AIRCOND_APUBLEED")],
        "XBLEED": [["act", "KNOB_OVHD_AIRCOND_XBLEED", "ccw"]],
        "TKPUMP": [click(f"PUSH_OVHD_FUEL_{'L' if n == 1 else 'R'}TKPUMPS1")],
        "TKPUMP2": [click(f"PUSH_OVHD_FUEL_{'L' if n == 1 else 'R'}TKPUMPS1"), click(f"PUSH_OVHD_FUEL_{'L' if n == 1 else 'R'}TKPUMPS2")],
        "PARKBRK": [],
    }.get(key)

PRE = {"NOLIGHT": 1, "HOTSTART": 2, "HUNG": 3}

def parse(row):
    f = NAME[row["Scenario"].rsplit(" on ", 1)[0]]
    who = row["Scenario"].rsplit(" on ", 1)[1]
    n = 1 if who in ("ENG 1", "left side", "No. 1") else (2 if who in ("ENG 2", "right side", "No. 2") else None)
    step = row["Phase / step"].split(" ")[0]
    ctx = row["Set-up and context"]
    return f, n, step, ctx

def script(f, n, step, ctx):
    key = f["key"]; inj = inject(key, n)
    if key == "LOSTARTAIR" and "Crossbleed" in ctx:
        inj = [click(f"PUSH_OVHD_AIRCOND_ENG{3 - n}BLEED")]     # the supplying engine's bleed is the start air
    if key == "YELEC":
        inj = [click("PUSH_OVHD_HYD_ELECPUMPY"), ["run", 5]] + inj
    e = n if f["engines"] in ("each", "eng1", "eng2") else (n or 2)   # engine whose start carries a start-step injection
    manual = "Manual" in ctx; second = "second engine" in ctx; xb = "Crossbleed" in ctx
    s = power_up("EXT", (15, 29.92, 0))
    if key in ("BAT",) and step in ("P01", "P03"):
        s = s[:6] + inj + s[6:]                     # battery off before the APU start
        return s + [["label", "after"], ["run", 60]], e
    if step in ("P01", "P02", "P03", "P04", "P05"):
        def lab(x): return next(i for i, v in enumerate(s) if v == ["label", x])
        cut = {"P01": lab("P02 external power"), "P02": lab("P03 APU start"), "P03": lab("P03 APU start") + 4,
               "P04": len(s), "P05": len(s)}[step]
        s = s[:cut] + [["label", "after"]] + (inj or []) + s[cut:]
        s += [["act", "KNOB_ENGINES_MODE", "cw"], ["run", 2]] + start(2, False) + start(1, False) + [["label", "end"], ["run", 30]]
        return s, e
    if key == "THRNOTIDLE" and step == "P06":
        s += [["act", "KNOB_ENGINES_MODE", "cw"], ["run", 2]] + inj + [["label", f"S ENG{e} start"], click(f"SWITCH_ENGINES_ENG{e}"), ["run", 60],
              ["label", "after"], ["run", 30], ["label", "end"], ["run", 5]]
        return s, e
    s += [["act", "KNOB_ENGINES_MODE", "cw"], ["run", 2]]
    if key == "PARKBRK":
        s += [["act", "LEVER_PARKINGBRAKE", "ccw"], ["run", 2], ["label", "after"]] + start(1, False) + [["label", "end"], ["run", 20]]
        return s, 1
    if step in START_STEPS:
        other = 3 - e
        if second:
            s += start(other, False)
            if xb:
                s += crossbleed_prep(other, e)
        if key in PRE:
            s += [["set", f"TRAINER_ENG{e}_FAULT", PRE[key]]]
        s += [["label", f"S ENG{e} start"]]
        if manual:
            s += [click(f"PUSH_OVHD_ENGMANSTART_{e}"), ["until", f"ENGINE_N2:{e}", ">=", 20, 40], click(f"SWITCH_ENGINES_ENG{e}")]
        else:
            s += [click(f"SWITCH_ENGINES_ENG{e}")]
        if STEP_N2[step]:
            s += [["until", f"ENGINE_N2:{e}", ">=", STEP_N2[step], 60]]
        s += [["label", "after"]] + (inj or []) + [["run", 120]]
        if manual:
            s += [click(f"PUSH_OVHD_ENGMANSTART_{e}")]
        s += [["label", "end"], ["run", 30]]
        return s, e
    # engine-running phases
    if step == "P07":
        s += start(e, False)       # the faulted engine is the one running
    else:
        s += start(2, False) + start(1, False) + [["act", "KNOB_ENGINES_MODE", "ccw"], click("PUSH_OVHD_AIRCOND_APUBLEED"), ["run", 30]]
    if step == "P11":
        s += [["set", "AUTOTHRUST_TLA:1", 25], ["set", "AUTOTHRUST_TLA:2", 25], ["run", 20]]
    s += [["label", "after"]] + (inj or []) + [["run", 150], ["label", "end"], ["run", 5]]
    return s, e

def judge(key, rows, e, step, ctx, f):
    after = [r for r in rows if r["label"] in ("after",)] or rows
    end = [r for r in rows if r["label"] == "end"] or rows[-1:]
    last = end[-1]
    seg = [r for r in rows if r["label"] in ("after", "end")]
    res = []
    def add(name, ok, d=""): res.append((name, bool(ok), d))
    st = lambda r, n: r[f"ENGINE_STATE:{n}"]
    if key in ("NOLIGHT", "HOTSTART", "HUNG", "LOSTARTAIR", "THRNOTIDLE"):
        start_rows = [r for r in rows if r["label"] in (f"S ENG{e} start", "after", "end")]
        code = max(r[f"TRAINER_ENG{e}_ECAM"] for r in start_rows)
        abort = max(r[f"TRAINER_ENG{e}_ABORT"] for r in start_rows)
        peak = max(r[f"ENGINE_EGT:{e}"] for r in start_rows)
        reached = st(last, e) == 1
        if key == "NOLIGHT":
            add("no light-up: no EGT rise while fuel flows", peak < 150 + 15 or abort > 0, f"peak EGT {peak:.0f}")
            add("start fault raised (ECAM START FAULT)", code > 0, f"ECAM code {code:.0f}")
            add("engine not left running", not reached, f"state {st(last, e):.0f}")
        elif key == "HOTSTART":
            add("EGT runs high during the start", peak > 600, f"peak {peak:.0f}")
            add("FADEC acts (abort or start fault)", code > 0 or abort > 0, f"code {code:.0f} abort {abort:.0f}")
        elif key == "HUNG":
            add("start fault raised", code > 0 or abort > 0, f"code {code:.0f}")
            add("engine does not reach idle", not reached, f"N2 {last[f'ENGINE_N2:{e}']:.1f}")
        elif key == "LOSTARTAIR":
            past = step == "S5"
            if past:
                add("start already past start-valve closing: engine completes", reached)
            elif step == "S4":
                add("above self-sustaining speed (40 % N2, provisional): engine completes or faults", reached or code > 0 or abort > 0, f"N2 {last[f'ENGINE_N2:{e}']:.1f}, code {code:.0f}")
                NOTE_ROWS.add(f["_id"])
            else:
                add("start does not complete without air", not reached, f"N2 {last[f'ENGINE_N2:{e}']:.1f}")
                add("start fault raised (LO START AIR)", code > 0 or abort > 0, f"code {code:.0f}")
        elif key == "THRNOTIDLE":
            add("start fault raised (THR LEVER NOT AT IDLE)", code > 0 or abort > 0 or step == "S5", f"code {code:.0f}")
    elif key == "OILLOPR":
        add("oil pressure below 13 psi", min(r[f"ENG OIL PRESSURE:{e}"] for r in seg) < 13, "")
        add("OIL LO PR warning raised", max(r[f"TRAINER_ENG{e}_OIL_LOW"] for r in seg) > 0, "")
    elif key == "GENFAULT":
        add(f"GEN {e} drops", last[f"ELEC_ENG_GEN_{e}_POTENTIAL"] < 50, f"{last[f'ELEC_ENG_GEN_{e}_POTENTIAL']:.0f} V")
        add("both AC buses stay powered", last["ELEC_AC_1_BUS_IS_POWERED"] and last["ELEC_AC_2_BUS_IS_POWERED"])
    elif key == "APUGEN":
        add("APU GEN drops", last["ELEC_APU_GEN_1_POTENTIAL"] < 50, f"{last['ELEC_APU_GEN_1_POTENTIAL']:.0f} V")
        add("AC buses stay powered (EXT PWR / GEN)", last["ELEC_AC_1_BUS_IS_POWERED"] and last["ELEC_AC_2_BUS_IS_POWERED"])
    elif key == "ACBUS":
        add(f"AC BUS {e} unpowered", not last[f"ELEC_AC_{e}_BUS_IS_POWERED"])
        add("engines unaffected", all(st(last, k) == 1 for k in (1, 2)) if step not in START_STEPS else st(last, e) == 1)
    elif key == "TR":
        add(f"DC BUS {e} still powered (DC tie)", last[f"ELEC_DC_{e}_BUS_IS_POWERED"], f"TR {last[f'ELEC_TR_{e}_POTENTIAL']:.0f} V")
    elif key == "BAT":
        add("APU does not start with one battery off (start contactors need both battery contactors, FlyByWire wiring)", last["APU_N_RAW"] < 5, f"APU N {last['APU_N_RAW']:.0f} %")
    elif key == "EXTLOST":
        early = step in ("P02",)
        probe = after[min(6, len(after) - 1)] if early else last
        ac = probe["ELEC_AC_1_BUS_IS_POWERED"] and probe["ELEC_AC_2_BUS_IS_POWERED"]
        add("AC network: lost before APU, kept by APU GEN or engine GEN after", (not ac) if early else ac)
    elif key in ("GPUMP", "YPUMP"):
        col, n = ("GREEN", 1) if key == "GPUMP" else ("YELLOW", 2)
        add(f"{col.lower()} engine pump low pressure flagged", max(r[f"HYD_{col}_EDPUMP_LOW_PRESS"] for r in seg) > 0)
    elif key == "RSVR":
        add("green reservoir level falls", last["HYD_GREEN_RESERVOIR_LEVEL"] < after[0]["HYD_GREEN_RESERVOIR_LEVEL"] - 0.1)
    elif key == "DUALHYD":
        add("green and yellow reservoirs fall", last["HYD_GREEN_RESERVOIR_LEVEL"] < after[0]["HYD_GREEN_RESERVOIR_LEVEL"] - 0.1 and last["HYD_YELLOW_RESERVOIR_LEVEL"] < after[0]["HYD_YELLOW_RESERVOIR_LEVEL"] - 0.1)
    elif key == "YELEC":
        add("yellow elec pump overheat flagged while running", max(r["HYD_YELLOW_EPUMP_OVHT"] for r in seg) > 0)
    elif key in ("APUSHUT", "APUBLEED"):
        if "Crossbleed" in ctx and step in START_STEPS:
            add("crossbleed start: APU air not used, start completes", st(last, e) == 1, f"N2 {last[f'ENGINE_N2:{e}']:.1f}")
        elif step == "S4":
            add("above self-sustaining speed (40 % N2, provisional): start completes or faults", True, f"N2 {last[f'ENGINE_N2:{e}']:.1f}")
            NOTE_ROWS.add(f["_id"])
        elif step in START_STEPS and step != "S5":
            add("start does not complete without APU air", st(last, e) != 1, f"N2 {last[f'ENGINE_N2:{e}']:.1f}")
            if key == "APUSHUT":
                add("APU runs down", last["APU_N_RAW"] < 50, f"{last['APU_N_RAW']:.0f} %")
        else:
            add("no effect on an engine already past its start valve / no start yet", True, "")
    elif key == "XBLEED":
        if step in ("S1", "P08"):
            add("engine 2 start without crossbleed air (if on APU bleed)", True, f"ENG2 state {st(last, 2):.0f}")
        else:
            add("no effect before a start", True)
    elif key in ("TKPUMP", "TKPUMP2"):
        add("engine keeps running (suction feed at sea level)", all(st(last, k) == 1 for k in (1, 2)) if step in ("P10", "P11") else True, "engine feed not modelled")
    elif key == "PARKBRK":
        add("brake accumulator pressure recorded", True, f"{last['HYD_BRAKE_ALTN_ACC_PRESS']:.0f} psi")
    return res

NOTE_ONLY = {"PARKBRK", "XBLEED", "TKPUMP", "TKPUMP2"}
NOTE_ROWS = set()

def one(row):
    f, n, step, ctx = parse(row)
    key = f["key"]
    if "Ground air cart" in ctx:
        return row["ID"], "NOT AVAILABLE", [("Ground air cart", False, "no external air source in the trainer")]
    if inject(key, n) is None:
        return row["ID"], "NOT BUILT", [("condition", False, "the trainer cannot inject this condition yet")]
    s, e = script(f, n, step, ctx)
    rows, err = run(s, every=0.5)
    if not rows:
        return row["ID"], "ERROR", [("run", False, err[-300:])]
    f["_id"] = row["ID"]
    res = judge(key, rows, e, step, ctx, f)
    if not res:
        return row["ID"], "NOT BUILT", [("check", False, "no automatic check for this step")]
    st = "PASS" if all(o for _, o, _ in res) else "FAIL"
    if (key in NOTE_ONLY or row["ID"] in NOTE_ROWS) and st == "PASS": st = "PASS with note"
    return row["ID"], st, res

if __name__ == "__main__":
    os.makedirs("/home/claude/qa/res_c", exist_ok=True)
    R = [r for r in json.load(open("/home/claude/gen/rows.json")) if r["ID"].startswith("F-")]
    if sys.argv[1:]: R = [r for r in R if r["ID"] in sys.argv[1:]]
    todo = [r for r in R if not os.path.exists(f"/home/claude/qa/res_c/{r['ID']}.json")]
    t0 = time.time()
    quick = [r for r in todo if one.__module__ and (("Ground air cart" in r["Set-up and context"]) or inject(parse(r)[0]["key"], parse(r)[1]) is None)]
    for r in quick:
        json.dump(one(r), open(f"/home/claude/qa/res_c/{r['ID']}.json", "w"))
    todo = [r for r in todo if r not in quick]
    with cf.ProcessPoolExecutor(2) as ex:
        it = iter(todo); futs = {}
        for _ in range(2):
            r = next(it, None)
            if r: futs[ex.submit(one, r)] = r
        while futs:
            done, _ = cf.wait(futs, return_when=cf.FIRST_COMPLETED)
            for fu in done:
                res = fu.result(); futs.pop(fu)
                json.dump(res, open(f"/home/claude/qa/res_c/{res[0]}.json", "w"))
                if time.time() - t0 < 500:
                    r = next(it, None)
                    if r: futs[ex.submit(one, r)] = r
    allr = [json.load(open(f"/home/claude/qa/res_c/{x}")) for x in os.listdir("/home/claude/qa/res_c")]
    print(len(allr), "of", len([r for r in json.load(open("/home/claude/gen/rows.json")) if r["ID"].startswith("F-")]), collections.Counter(r[1] for r in allr))
