"""Group D: both engines combined. One condition per engine, both started in the given order, then checked
for independence: each engine shows its own figures and its own side's systems follow it."""
import json, os, sys, time, collections
import concurrent.futures as cf
sys.path.insert(0, "/home/claude/qa")
import runner
for n in (1, 2):
    runner.WATCH += [f"TRAINER_ENG{n}_OIL_LOW"]
from runner import *

NAMES = {
    "normal": "normal", "No light-up": "NOLIGHT", "Hot start (EGT over start limit)": "HOTSTART", "Hung start": "HUNG",
    "Low start air pressure": "LOSTARTAIR", "Oil low pressure": "OILLOPR", "Engine fire on ground": "FIRE",
    "Engine generator fault": "GENFAULT",
}
PRE = {"NOLIGHT": 1, "HOTSTART": 2, "HUNG": 3}
START_FAULTS = ("NOLIGHT", "HOTSTART", "HUNG", "LOSTARTAIR")
RES = "/home/claude/qa/res_d"


def parse(row):
    a, b = row["Scenario"].split(" + ")
    c = {}
    for part in (a, b):
        if part.endswith(" normal"):
            c[int(part.split()[1])] = "normal"
        else:
            name, who = part.rsplit(" on ", 1)
            c[int(who.split()[1])] = NAMES.get(name, name)
    order = (2, 1) if "ENG 2 then ENG 1" in row["Set-up and context"] else (1, 2)
    return c, order


def script(c, order):
    s = power_up("EXT", (15, 29.92, 0)) + [["act", "KNOB_ENGINES_MODE", "cw"], ["run", 2]]
    for n in order:
        k = c[n]
        if k in PRE:
            s += [["set", f"TRAINER_ENG{n}_FAULT", PRE[k]]]
        s += [["label", f"S ENG{n} start"], click(f"SWITCH_ENGINES_ENG{n}")]
        if k == "LOSTARTAIR":
            s += [["until", f"ENGINE_N2:{n}", ">=", 22.5, 120], click("PUSH_OVHD_AIRCOND_APUBLEED"), ["run", 60]]
        elif k in PRE:
            s += [["run", 160]]
        else:
            s += [["run", 75]]
        if k in START_FAULTS:
            # crew: ENG MASTER OFF on the failed engine, restore start air for the next start
            s += [["label", f"ENG{n} master off"], click(f"SWITCH_ENGINES_ENG{n}"), ["run", 35]]
            if k == "LOSTARTAIR":
                s += [click("PUSH_OVHD_AIRCOND_APUBLEED"), ["run", 20]]
        s += [["label", f"ENG{n} done"], ["run", 5]]
    s += [["act", "KNOB_ENGINES_MODE", "ccw"], ["run", 10], ["label", "post"]]
    for n in (1, 2):
        if c[n] == "OILLOPR":
            s += [["set", f"TRAINER_ENG{n}_FAULT", 4]]
        if c[n] == "GENFAULT":
            s += [["fail", f"Generator:{n}"]]
    s += [["run", 90], ["label", "end"], ["run", 5]]
    return s


def judge(c, order, rows):
    res = []
    def add(name, ok, d=""): res.append((name, bool(ok), d))
    last = rows[-1]
    end = [r for r in rows if r["label"] == "end"] or rows[-3:]
    post = [r for r in rows if r["label"] in ("post", "end")]
    running = {n: c[n] in ("normal", "OILLOPR", "GENFAULT") for n in (1, 2)}
    for n in (1, 2):
        k = c[n]
        seg = [r for r in rows if r["label"] in (f"S ENG{n} start", f"ENG{n} master off")]
        code = max(r[f"TRAINER_ENG{n}_ECAM"] for r in seg)
        abort = max(r[f"TRAINER_ENG{n}_ABORT"] for r in seg)
        state = last[f"ENGINE_STATE:{n}"]
        if running[n]:
            add(f"ENG{n} ({k}) running at the end", state == 1, f"state {state:.0f}, N2 {last[f'ENGINE_N2:{n}']:.1f}")
            add(f"ENG{n} no start fault on its own start", code == 0 and abort == 0, f"code {code:.0f} abort {abort:.0f}")
            add(f"ENG{n} F.USED counts", last[f"FUEL_USED:{n}"] > 0, f"{last[f'FUEL_USED:{n}']:.1f} kg")
        else:
            add(f"ENG{n} ({k}) start fault raised", code > 0 or abort > 0, f"code {code:.0f} abort {abort:.0f}")
            add(f"ENG{n} not running at the end", state != 1 and last[f"ENGINE_N2:{n}"] < 10 and last[f"ENGINE_FF:{n}"] < 1,
                f"N2 {last[f'ENGINE_N2:{n}']:.1f}, FF {last[f'ENGINE_FF:{n}']:.0f}")
            fu = [r[f"FUEL_USED:{n}"] for r in post]
            add(f"ENG{n} F.USED frozen while the other engine runs", max(fu) - min(fu) < 0.5, f"{min(fu):.1f}-{max(fu):.1f} kg")
        # own side systems
        gen = last[f"ELEC_ENG_GEN_{n}_POTENTIAL"]
        if running[n] and k != "GENFAULT":
            add(f"GEN {n} online", gen > 100, f"{gen:.0f} V")
        elif k == "GENFAULT":
            add(f"GEN {n} off line after its fault", gen < 50, f"{gen:.0f} V")
        else:
            add(f"GEN {n} not online (engine off)", gen < 50, f"{gen:.0f} V")
        if k == "OILLOPR":
            add(f"ENG{n} OIL LO PR flagged", max(r[f"TRAINER_ENG{n}_OIL_LOW"] for r in post) > 0)
        elif running[n]:
            add(f"ENG{n} no OIL LO PR", max(r[f"TRAINER_ENG{n}_OIL_LOW"] for r in post) == 0)
    # own hydraulics: green on ENG 1, yellow on ENG 2 (the PTU may pressurise the other)
    if running[1]:
        add("green hydraulics pressurised (ENG 1 pump)", last["HYD_GREEN_SYSTEM_1_SECTION_PRESSURE"] > 2500, f"{last['HYD_GREEN_SYSTEM_1_SECTION_PRESSURE']:.0f} psi")
    if running[2]:
        add("yellow hydraulics pressurised (ENG 2 pump)", last["HYD_YELLOW_SYSTEM_1_SECTION_PRESSURE"] > 2500, f"{last['HYD_YELLOW_SYSTEM_1_SECTION_PRESSURE']:.0f} psi")
    if not running[1] and not running[2]:
        add("no engine hydraulics", last["HYD_GREEN_SYSTEM_1_SECTION_PRESSURE"] < 500 and last["HYD_YELLOW_SYSTEM_1_SECTION_PRESSURE"] < 500)
    # independence: the engine pages must not show one engine's figures on the other
    if running[1] != running[2]:
        same = sum(1 for r in end if abs(r["ENGINE_N2:1"] - r["ENGINE_N2:2"]) < 0.05 and abs(r["ENGINE_FF:1"] - r["ENGINE_FF:2"]) < 0.5)
        add("the two engines show their own N2 and FF", same == 0)
    if running[1] and running[2]:
        vib = [abs(r["TURB ENG VIBRATION:1"] - r["TURB ENG VIBRATION:2"]) for r in post]
        add("vibration traces are separate (not copied)", max(vib) > 0.0, f"max difference {max(vib):.2f}")
    # AC network kept
    add("AC buses powered at the end", last["ELEC_AC_1_BUS_IS_POWERED"] and last["ELEC_AC_2_BUS_IS_POWERED"])
    return res


def one(row):
    c, order = parse(row)
    if "FIRE" in c.values():
        return row["ID"], "NOT BUILT", [("condition", False, "engine fire detection is not modelled (FlyByWire has none)")]
    rows, err = run(script(c, order), every=1.0)
    if not rows:
        return row["ID"], "ERROR", [("run", False, err[-300:])]
    res = judge(c, order, rows)
    return row["ID"], "PASS" if all(o for _, o, _ in res) else "FAIL", res


if __name__ == "__main__":
    os.makedirs(RES, exist_ok=True)
    R = [r for r in json.load(open("/home/claude/gen/rows.json")) if r["ID"].startswith("E-")]
    if sys.argv[1:]: R = [r for r in R if r["ID"] in sys.argv[1:]]
    todo = [r for r in R if not os.path.exists(f"{RES}/{r['ID']}.json")]
    for r in todo:
        if r["In trainer today"] == "Not built":
            json.dump([r["ID"], "NOT BUILT", [["condition", False, "the trainer cannot inject this condition yet"]]], open(f"{RES}/{r['ID']}.json", "w"))
    todo = [r for r in todo if r["In trainer today"] != "Not built"]
    t0 = time.time()
    with cf.ProcessPoolExecutor(2) as ex:
        futs = {}
        it = iter(todo)
        for r in it:
            futs[ex.submit(one, r)] = r
            if len(futs) >= 2: break
        while futs:
            done, _ = cf.wait(futs, return_when=cf.FIRST_COMPLETED)
            for f in done:
                futs.pop(f)
                out = f.result()
                json.dump(out, open(f"{RES}/{out[0]}.json", "w"))
                if time.time() - t0 < 480:
                    nxt = next(it, None)
                    if nxt: futs[ex.submit(one, nxt)] = nxt
    allr = [json.load(open(f"{RES}/{f}")) for f in os.listdir(RES)]
    print(len(allr), "of", len([r for r in json.load(open('/home/claude/gen/rows.json')) if r['ID'].startswith('E-')]), collections.Counter(r[1] for r in allr))
