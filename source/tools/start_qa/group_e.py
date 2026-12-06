"""Group E: two conditions from different systems, injected together during the second engine start
(ENG 2 running, ENG 1 at light-up, about 22 % N2), then checked at idle."""
import json, os, sys, time, collections
import concurrent.futures as cf
sys.path.insert(0, "/home/claude/qa")
import runner
runner.WATCH += ["ELEC_APU_GEN_1_POTENTIAL", "ELEC_DC_1_BUS_IS_POWERED", "ELEC_DC_2_BUS_IS_POWERED", "ELEC_DC_BAT_BUS_IS_POWERED", "APU_N_RAW"]
from runner import *

RES = "/home/claude/qa/res_e"
# condition name -> (key, injection)
INJ = {
    "External power lost": ("EXTLOST", [click("PUSH_OVHD_ELEC_EXTPWR")]),
    "APU generator fault": ("APUGEN", [["fail", "ApuGenerator"]]),
    "APU automatic shutdown during engine start": ("APUSHUT", [click("PUSH_OVHD_APU_MASTERSW")]),
    "APU bleed fault (valve disagrees)": ("APUBLEED", [click("PUSH_OVHD_AIRCOND_APUBLEED")]),
    "Crossbleed valve fault": ("XBLEED", [["act", "KNOB_OVHD_AIRCOND_XBLEED", "ccw"]]),
    "AC bus 1 (or 2) fault": ("ACBUS", [["fail", "AcBus:1"]]),
    "Engine generator fault": ("GENFAULT", [["fail", "Generator:2"]]),
    "Battery fault / off": ("BAT", [click("PUSH_OVHD_ELEC_BAT1")]),
}
WHY_NOT = {
    "Pack fault / pack valve does not close for start": "pack valve failure not injectable",
    "Engine bleed valve not closed": "bleed valve failure not injectable",
    "Green engine 1 pump low pressure": "FlyByWire has no engine pump low-pressure failure",
    "Yellow engine 2 pump low pressure": "FlyByWire has no engine pump low-pressure failure",
    "PTU fault": "PTU failure not injectable",
    "DMC failure": "display unit failures are not in the bridge",
}


def script(keys, injs):
    s = power_up("EXT", (15, 29.92, 0)) + [["act", "KNOB_ENGINES_MODE", "cw"], ["run", 2]]
    s += start(2, False)
    s += [["label", "S ENG1 start"], click("SWITCH_ENGINES_ENG1"), ["until", "ENGINE_N2:1", ">=", 22.5, 120], ["label", "after"]]
    for i in injs:
        s += i
    s += [["run", 90]]
    if "APUSHUT" in keys or "APUBLEED" in keys:
        s += [["label", "ENG1 master off"], click("SWITCH_ENGINES_ENG1"), ["run", 35]]
    s += [["act", "KNOB_ENGINES_MODE", "ccw"], ["run", 30], ["label", "end"], ["run", 5]]
    return s


def judge(keys, rows):
    res = []
    def add(name, ok, d=""): res.append((name, bool(ok), d))
    last = rows[-1]
    seg = [r for r in rows if r["label"] in ("after", "ENG1 master off", "end")]
    air_lost = bool({"APUSHUT", "APUBLEED"} & keys)
    code = max(r["TRAINER_ENG1_ECAM"] for r in seg)
    abort = max(r["TRAINER_ENG1_ABORT"] for r in seg)
    if air_lost:
        add("ENG 1 start stops: start air lost (LO START AIR)", last["ENGINE_STATE:1"] != 1 and (code > 0 or abort > 0),
            f"state {last['ENGINE_STATE:1']:.0f}, code {code:.0f}")
    else:
        add("ENG 1 start completes", last["ENGINE_STATE:1"] == 1, f"N2 {last['ENGINE_N2:1']:.1f}")
    add("ENG 2 unaffected (running)", last["ENGINE_STATE:2"] == 1, f"N2 {last['ENGINE_N2:2']:.1f}")
    # AC sources left after the injections
    sources = []
    if "EXTLOST" not in keys: sources.append("EXT")
    if not ({"APUGEN", "APUSHUT"} & keys): sources.append("APU GEN")
    if "GENFAULT" not in keys: sources.append("GEN 2")
    if not air_lost: sources.append("GEN 1")
    ac1, ac2 = last["ELEC_AC_1_BUS_IS_POWERED"], last["ELEC_AC_2_BUS_IS_POWERED"]
    if "ACBUS" in keys:
        add("AC BUS 1 lost, AC BUS 2 kept", (not ac1) and ac2)
    else:
        add(f"both AC buses kept ({', '.join(sources)} available)", ac1 and ac2)
    add("DC buses kept", last["ELEC_DC_1_BUS_IS_POWERED"] and last["ELEC_DC_2_BUS_IS_POWERED"] if "ACBUS" not in keys else last["ELEC_DC_2_BUS_IS_POWERED"])
    if "APUGEN" in keys or "APUSHUT" in keys:
        add("APU GEN off line", last["ELEC_APU_GEN_1_POTENTIAL"] < 50, f"{last['ELEC_APU_GEN_1_POTENTIAL']:.0f} V")
    if "APUSHUT" in keys:
        add("APU runs down", last["APU_N_RAW"] < 50, f"{last['APU_N_RAW']:.0f} %")
    if "GENFAULT" in keys:
        add("GEN 2 off line", last["ELEC_ENG_GEN_2_POTENTIAL"] < 50, f"{last['ELEC_ENG_GEN_2_POTENTIAL']:.0f} V")
    return res


def one(row):
    a, b = row["Scenario"].split(" + ")
    missing = [WHY_NOT.get(x, "not injectable") for x in (a, b) if x not in INJ]
    if missing:
        return row["ID"], "NOT BUILT", [("condition", False, "; ".join(missing))]
    keys = {INJ[a][0], INJ[b][0]}
    rows, err = run(script(keys, [INJ[a][1], INJ[b][1]]), every=1.0)
    if not rows:
        return row["ID"], "ERROR", [("run", False, err[-300:])]
    res = judge(keys, rows)
    st = "PASS" if all(o for _, o, _ in res) else "FAIL"
    if st == "PASS" and keys & {"XBLEED"}:
        st = "PASS with note"
        res.append(("note", True, "crossbleed fault approximated by selector closed"))
    return row["ID"], st, res


if __name__ == "__main__":
    os.makedirs(RES, exist_ok=True)
    R = [r for r in json.load(open("/home/claude/gen/rows.json")) if r["ID"].startswith("X-")]
    if sys.argv[1:]: R = [r for r in R if r["ID"] in sys.argv[1:]]
    todo = [r for r in R if not os.path.exists(f"{RES}/{r['ID']}.json")]
    for r in list(todo):
        if r["In trainer today"] == "Not built" or any(x not in INJ for x in r["Scenario"].split(" + ")):
            out = one(r) if r["In trainer today"] != "Not built" else (r["ID"], "NOT BUILT", [["condition", False, "the trainer cannot inject this condition yet"]])
            json.dump(out, open(f"{RES}/{r['ID']}.json", "w")); todo.remove(r)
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
    print(len(allr), "of", len([r for r in json.load(open('/home/claude/gen/rows.json')) if r['ID'].startswith('X-')]), collections.Counter(r[1] for r in allr))
