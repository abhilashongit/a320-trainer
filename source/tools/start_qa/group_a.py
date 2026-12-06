"""Group A: every normal start run of the catalogue, in fast time, with checks against the expected behaviour."""
import json, sys, statistics, concurrent.futures as cf
sys.path.insert(0, "/home/claude/qa")
from runner import *

AMB = {"ISA, sea level": (15, 29.92, 0), "Cold (-30 degC)": (-30, 29.92, 0), "Hot (+45 degC)": (45, 29.92, 0),
       "Hot and high (+35 degC, 8000 ft)": (35, 22.22, 8000)}

def parse(row):
    sc = row["Scenario"]; ctx = row["Set-up and context"]
    m = "manual" if "Manual" in sc else "auto"
    air = "apu" if "APU bleed" in sc else ("cart" if "Ground air" in sc else "xbleed")
    power = "EXT" if "External power" in sc else "APU"
    order = {"ENG 2 then ENG 1 (standard)": [2, 1], "ENG 1 then ENG 2": [1, 2], "ENG 1 only": [1], "ENG 2 only": [2]}[sc.split(", ")[3]]
    amb = ctx.split("; ")[0]; warm = "Warm" in ctx
    return m, air, power, order, amb, warm

def script(m, air, power, order, amb, warm):
    s = power_up(power, AMB[amb])
    s += [["label", "P05 before start"], ["run", 5], ["act", "KNOB_ENGINES_MODE", "cw"], ["run", 3]]
    if warm:   # a first start and shutdown so that the test start finds warm cores
        for n in order: s += start(n, False)
        s += [["run", 120]]
        for n in order: s += shutdown(n)
        s += [["run", 120]]
    s += [["label", "TEST P06"], ["run", 2]]
    for i, n in enumerate(order):
        if air == "xbleed" and i == 1:
            s += crossbleed_prep(order[0], n)
        s += start(n, m == "manual")
        if air == "xbleed" and i == 1:
            s += crossbleed_restore(order[0], n)
    s += [["label", "P09 after start"], ["act", "KNOB_ENGINES_MODE", "ccw"], ["run", 40], click("PUSH_OVHD_AIRCOND_APUBLEED"),
          ["run", 20], ["label", "P10 idle"], ["run", 600]]
    return s

def checks(rows, m, air, power, order, amb, warm):
    out = []   # (name, ok, detail)
    def add(name, ok, detail=""): out.append((name, bool(ok), detail))
    test = [r for r in rows if r["label"].startswith(("TEST", "S ENG", "P07", "XB", "P09", "P10"))]
    t0 = next(i for i, r in enumerate(rows) if r["label"] == "TEST P06")
    test = rows[t0:]
    for n in order:
        seg = [r for r in test if r["label"] == f"S ENG{n} start"]
        k = lambda r, v: r[f"{v}:{n}"] if f"{v}:{n}" in r else r[v.replace("#", str(n))]
        n2 = [r[f"ENGINE_N2:{n}"] for r in seg]
        ign = next((r for r in seg if r[f"FADEC_IGNITER_A_ACTIVE_ENG{n}"] or r[f"FADEC_IGNITER_B_ACTIVE_ENG{n}"]), None)
        ff = next((r for r in seg if r[f"ENGINE_FF:{n}"] > 1), None)
        st_on = [r for r in seg if r[f"PNEU_ENG_{n}_STARTER_VALVE_OPEN"] > 0.5]
        close = next((r for r in seg if st_on and r["t"] > st_on[0]["t"] and r[f"PNEU_ENG_{n}_STARTER_VALVE_OPEN"] < 0.5), None)
        run_ = [r for r in test if r["label"] in (f"P07 ENG{n} running",)]
        end = run_[-1] if run_ else seg[-1]
        idle = end["ENGINE_IDLE_N2"]
        add(f"ENG{n} reaches idle", end[f"ENGINE_STATE:{n}"] == 1 and abs(end[f"ENGINE_N2:{n}"] - idle) < 1.0,
            f"state {end[f'ENGINE_STATE:{n}']:.0f}, N2 {end[f'ENGINE_N2:{n}']:.1f} (idle {idle:.1f})")
        if m == "auto":
            lo, hi = (13, 31) if warm else (13, 19)
            add(f"ENG{n} ignition near 16 % N2 (after motoring if warm)", ign and lo <= ign[f"ENGINE_N2:{n}"] <= hi, f"N2 {ign[f'ENGINE_N2:{n}']:.1f}" if ign else "no ignition")
            both = [r for r in seg if r[f"FADEC_IGNITER_A_ACTIVE_ENG{n}"] and r[f"FADEC_IGNITER_B_ACTIVE_ENG{n}"]]
            add(f"ENG{n} one igniter on an automatic start", not both, f"{len(both)} samples with both")
            add(f"ENG{n} fuel on near 22 % N2 (LEAP-1A: FlyByWire 0.37 x idle)", ff and 20 <= ff[f"ENGINE_N2:{n}"] <= (31 if warm else 27), f"N2 {ff[f'ENGINE_N2:{n}']:.1f}" if ff else "no fuel")
        else:
            on = next((r for r in seg if r[f"FADEC_IGNITER_A_ACTIVE_ENG{n}"] and r[f"FADEC_IGNITER_B_ACTIVE_ENG{n}"]), None)
            add(f"ENG{n} both igniters on a manual start", on, "")
            pre = [r for r in seg if r["t"] < seg[0]["t"] + 29]
            add(f"ENG{n} manual: N2 reaches 20 % on the starter before MASTER ON", pre and max(r[f"ENGINE_N2:{n}"] for r in pre) >= 20,
                f"max N2 {max(r[f'ENGINE_N2:{n}'] for r in pre):.1f}" if pre else "")
        if ff:
            lit = next((r for r in seg if r["t"] >= ff["t"] and r[f"ENGINE_EGT:{n}"] > ff[f"ENGINE_EGT:{n}"] + 100), None)
            add(f"ENG{n} light-up within 15 s of fuel", lit and lit["t"] - ff["t"] <= 15, f"{lit['t']-ff['t']:.1f} s" if lit else "no light-up")
        add(f"ENG{n} start valve closes at 50-56 % N2", close and 48 <= close[f"ENGINE_N2:{n}"] <= 57, f"N2 {close[f'ENGINE_N2:{n}']:.1f}" if close else "did not close")
        peak = max([r[f"ENGINE_EGT:{n}"] for r in seg] or [0])
        add(f"ENG{n} start EGT below 750 degC", peak < 750, f"peak {peak:.0f}")
        add(f"ENG{n} no abort or fault", all(r[f"TRAINER_ENG{n}_ABORT"] == 0 and r[f"TRAINER_ENG{n}_ECAM"] == 0 for r in seg + run_), "")
        add(f"ENG{n} oil pressure rises above 13 psi", end[f"ENG OIL PRESSURE:{n}"] > 13, f"{end[f'ENG OIL PRESSURE:{n}']:.0f} psi")
        add(f"ENG{n} generator up", end[f"ELEC_ENG_GEN_{n}_POTENTIAL"] > 100, f"{end[f'ELEC_ENG_GEN_{n}_POTENTIAL']:.0f} V")
        sysn = "GREEN" if n == 1 else "YELLOW"
        add(f"ENG{n} pump pressurises {sysn.lower()}", end[f"HYD_{sysn}_SYSTEM_1_SECTION_PRESSURE"] > 2500, f"{end[f'HYD_{sysn}_SYSTEM_1_SECTION_PRESSURE']:.0f} psi")
        if air == "xbleed" and n == order[1]:
            p = min([r[f"PNEU_ENG_{n}_REGULATED_TRANSDUCER_PRESSURE"] for r in seg if r[f"PNEU_ENG_{n}_STARTER_VALVE_OPEN"]] or [0])
            add(f"ENG{n} crossbleed start air at least 25 psi", p >= 25, f"min {p:.1f} psi")
        else:
            p = min([r[f"PNEU_ENG_{n}_REGULATED_TRANSDUCER_PRESSURE"] for r in seg if r[f"PNEU_ENG_{n}_STARTER_VALVE_OPEN"] and r[f"ENGINE_N2:{n}"] >= 10] or [99])
            add(f"ENG{n} starter inlet pressure green (21 psi or more)", p >= 21, f"min {p:.1f} psi")
        f0 = seg[0][f"FUEL_USED:{n}"]
        add(f"ENG{n} F.USED resets at this start", min(r[f"FUEL_USED:{n}"] for r in seg) < 1.0, f"before {f0:.1f} kg")
        if warm:
            pre_ign = [r for r in seg if ign and r["t"] < ign["t"]]
            add(f"ENG{n} warm core: dry motoring before ignition", ign and ign["t"] - seg[0]["t"] > 25, f"ignition after {ign['t']-seg[0]['t']:.0f} s" if ign else "")
        # packs shut while this engine's start valve is open (APU bleed starts)
        if m == "auto":
            open_ = [r for r in seg if r[f"PNEU_ENG_{n}_STARTER_VALVE_OPEN"] and (r["COND_PACK_FLOW_VALVE_1_IS_OPEN"] or r["COND_PACK_FLOW_VALVE_2_IS_OPEN"])]
            add(f"ENG{n} packs closed during the start", not open_, f"{len(open_)} samples with a pack open")
    others = [n for n in (1, 2) if n not in order]
    for n in others:
        add(f"ENG{n} untouched", all(r[f"ENGINE_N2:{n}"] == 0 for r in test), "")
    idle = [r for r in test if r["label"] == "P10 idle"]
    if idle:
        a, b = idle[0], idle[-1]
        add("Packs open after start (MODE NORM, APU bleed off)", b["COND_PACK_FLOW_VALVE_1_IS_OPEN"] and b["COND_PACK_FLOW_VALVE_2_IS_OPEN"] if len(order) == 2 else True, "")
        for n in order:
            integ = sum(r[f"ENGINE_FF:{n}"] for r in idle[1:]) * 0.5 / 3600
            used = b[f"FUEL_USED:{n}"] - a[f"FUEL_USED:{n}"]
            add(f"ENG{n} F.USED counts with fuel flow", abs(used - integ) <= max(0.5, 0.03 * integ), f"{used:.1f} kg vs FF {integ:.1f} kg in 10 min")
            add(f"ENG{n} OIL QT lower after start than before", b[f"ENG OIL QUANTITY:{n}"] < test[0][f"ENG OIL QUANTITY:{n}"], f"{test[0][f'ENG OIL QUANTITY:{n}']:.1f} -> {b[f'ENG OIL QUANTITY:{n}']:.1f} %")
            add(f"ENG{n} OIL QT slowly falls at idle (consumption)", b[f"ENG OIL QUANTITY:{n}"] < a[f"ENG OIL QUANTITY:{n}"], "")
            add(f"ENG{n} OIL TEMP rises at idle", b[f"GENERAL ENG OIL TEMPERATURE:{n}"] > a[f"GENERAL ENG OIL TEMPERATURE:{n}"] + 3, f"{a[f'GENERAL ENG OIL TEMPERATURE:{n}']:.0f} -> {b[f'GENERAL ENG OIL TEMPERATURE:{n}']:.0f} degC")
            disp = lambda f, step: len(set(round(f(r) / step) for r in idle))
            add(f"ENG{n} shown F.USED changes at idle (10 kg steps)", disp(lambda r: r[f"FUEL_USED:{n}"], 10) >= 3, f"{disp(lambda r: r[f'FUEL_USED:{n}'], 10)} shown values in 10 min")
            add(f"ENG{n} shown OIL TEMP changes at idle (5 degC steps)", disp(lambda r: r[f"GENERAL ENG OIL TEMPERATURE:{n}"], 5) >= 2, "")
            add(f"ENG{n} shown OIL QT changes after start (0.5 qt steps)", len(set(round(r[f"ENG OIL QUANTITY:{n}"] / 100 * 24.25 / 0.5) for r in test)) >= 2, "")
            add(f"ENG{n} shown VIB changes at idle (0.1 steps)", disp(lambda r: r[f"TURB ENG VIBRATION:{n}"], 0.1) >= 2, "")
            v = [r[f"TURB ENG VIBRATION:{n}"] for r in idle]
            add(f"ENG{n} VIB not frozen at steady idle", statistics.pstdev(v) > 0.003, f"spread {statistics.pstdev(v):.4f}")
    if power == "APU":
        add("AC buses powered throughout (APU GEN)", all(r["ELEC_AC_1_BUS_IS_POWERED"] and r["ELEC_AC_2_BUS_IS_POWERED"] for r in test), "")
    if len(order) == 2:
        s1 = [r for r in test if r["label"] == f"S ENG{order[0]} start"]
        s2 = [r for r in test if r["label"] == f"S ENG{order[1]} start"]
        add("PTU quiet during the first engine start", max(r["HYD_PTU_SHAFT_RPM"] for r in s1) < 1, f"max {max(r['HYD_PTU_SHAFT_RPM'] for r in s1):.0f} rpm")
        add("PTU tested during the second engine start", max(r["HYD_PTU_SHAFT_RPM"] for r in s2) > 1, f"max {max(r['HYD_PTU_SHAFT_RPM'] for r in s2):.0f} rpm")
    return out

def one(row):
    p = parse(row)
    if p[1] == "cart":
        return row["ID"], "NOT AVAILABLE", [("Ground air cart", False, "The trainer has no external pneumatic (HP ground air) source")], {}
    rows, err = run(script(*p))
    if not rows:
        return row["ID"], "ERROR", [("run", False, err[-300:])], {}
    res = checks(rows, *p)
    peak = {f"EGT{n}": round(max(r[f"ENGINE_EGT:{n}"] for r in rows if r["label"] == f"S ENG{n} start")) for n in p[3]}
    return row["ID"], ("PASS" if all(o for _, o, _ in res) else "FAIL"), res, peak

if __name__ == "__main__":
    import os, time, collections
    os.makedirs("/home/claude/qa/res_a", exist_ok=True)
    R = [r for r in json.load(open("/home/claude/gen/rows.json")) if r["ID"].startswith("N-")]
    if sys.argv[1:] and sys.argv[1] != "report": R = [r for r in R if r["ID"] in sys.argv[1:]]
    if sys.argv[1:] != ["report"]:
        todo = [r for r in R if not os.path.exists(f"/home/claude/qa/res_a/{r['ID']}.json")]
        t_begin = time.time()
        with cf.ProcessPoolExecutor(2) as ex:
            futs = {}
            it = iter(todo)
            for r in it:
                futs[ex.submit(one, r)] = r
                if len(futs) >= 2: break
            while futs:
                done, _ = cf.wait(futs, return_when=cf.FIRST_COMPLETED)
                for f in done:
                    res = f.result(); futs.pop(f)
                    json.dump(res, open(f"/home/claude/qa/res_a/{res[0]}.json", "w"))
                    if time.time() - t_begin < 480:
                        nxt = next(it, None)
                        if nxt: futs[ex.submit(one, nxt)] = nxt
    res = [json.load(open(f"/home/claude/qa/res_a/{f}")) for f in sorted(os.listdir("/home/claude/qa/res_a"))]
    print(len(res), "done;", collections.Counter(r[1] for r in res))
