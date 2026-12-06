import itertools, collections, json, sys
sys.path.insert(0, "/home/claude/gen")
from data import *

COLS = ["ID", "Group", "Scenario", "Phase / step", "Set-up and context", "What happens or is injected",
        "Expected aircraft response", "Expected ECAM alert or memo", "Lower ECAM page", "Values that must change",
        "Values that must hold or show XX", "Other systems affected", "ATA", "Source (FCOM unless stated)",
        "In trainer today", "Test in", "Priority"]
rows = []
def add(prefix, **k):
    n = sum(1 for r in rows if r["ID"].startswith(prefix + "-")) + 1
    r = {c: "" for c in COLS}
    r["ID"] = f"{prefix}-{n:04d}"
    r.update(k)
    rows.append(r)

def status(*xs):
    xs = [x for x in xs if x]
    if any(x.startswith("Not built") for x in xs): return "Not built"
    if any(x.startswith(("Partial", "Check", "CHECK", "PARTIAL", "NOT BUILT")) or "check" in x for x in xs): return "Partial / to check"
    return "Built"

def where(st):
    return {"Built": "Cloud (automated) + Mac", "Partial / to check": "Cloud (automated) + Mac", "Not built": "After it is built"}[st]

ENG = {1: "ENG 1", 2: "ENG 2"}
stops_start_keys = {"NOLIGHT", "HOTSTART", "HUNG", "STALL", "LOSTARTAIR", "SVCLOSED", "IGNAB", "STARTTIME", "THRNOTIDLE"}
def num(t, e, side=False):
    if not e: return t
    pairs = (("L (R)", "LR"[e-1]), ("L(R)", "LR"[e-1]), ("1(2)", "1 or 2")) if side else ((" x ", f" {e} "), ("1(2)", str(e)), ("L (R)", "LR"[e-1]), ("L(R)", "LR"[e-1]))
    for a, b in pairs:
        t = t.replace(a, b)
    return t
SIDE = {1: "left", 2: "right"}
STEP_TEXT = {s: f"{s} {PHASE_NAME[s]}" for s in PHASE_NAME}

# ======================================================= A. normal start runs, every valid combination
methods = ["Automatic start", "Manual start (MAN START)"]
airs = ["APU bleed", "Ground air cart (HP)", "Crossbleed from the running engine"]
powers = ["External power", "APU generator"]
orders = ["ENG 2 then ENG 1 (standard)", "ENG 1 then ENG 2", "ENG 1 only", "ENG 2 only"]
ambients = ["ISA, sea level", "Cold (-30 degC)", "Hot (+45 degC)", "Hot and high (+35 degC, 8000 ft)"]
thermal = ["Cold engines", "Warm engines (recent shutdown)"]
for m, a, p, o, amb, th in itertools.product(methods, airs, powers, orders, ambients, thermal):
    single = "only" in o
    if a.startswith("Crossbleed") and single: continue          # needs a running engine to supply air
    if a.startswith("Ground air") and p == "APU generator" and amb != "ISA, sea level": continue
    notes = []
    if a.startswith("Crossbleed"):
        notes.append("First engine started on APU bleed or cart; second engine on crossbleed: APU BLEED OFF, supplying ENG BLEED ON, receiving ENG BLEED OFF, X BLEED OPEN, supplying engine thrust raised for 30 psi before start and at least 25 psi during it (check above 40 % N1).")
    if a.startswith("Ground air"):
        notes.append("Packs OFF, APU BLEED OFF, ENG 1 and 2 BLEED OFF, X BLEED OPEN; minimum 30 psi with the start valve open; bleeds restored after start.")
    if m.startswith("Manual"):
        notes.append("Manual: MODE IGN/START, MAN START ON opens the start valve; ENG MASTER ON at 22 % N2 (or max motoring, 20 % minimum) opens fuel and both igniters; crew times light-up (15 s max after FF rise); FADEC aborts only for EGT limit before 50 % N2.")
        if a == "APU bleed": notes.append("If N2 does not reach 20 %: shed APU electrical loads (blue elec pump, fuel pumps except R TK PUMP 2, cabin fans) to raise bleed pressure.")
    if th.startswith("Warm"): notes.append("FADEC dry motoring near 30 % N2 for up to 60 s before ignition (bow-rotor protection).")
    if amb.startswith("Cold"): notes.append("Oil starts cold (minimum starting oil temperature -40 degC, -10 degC before take-off); slower start, higher oil pressure.")
    if amb.startswith("Hot"): notes.append("Higher EGT during start: closer to the start limit; slower acceleration; high-altitude start more prone to hot or hung start.")
    if o.startswith("ENG 1 then") or o == "ENG 1 only": notes.append("Engine 1 first: check brake accumulator pressure (yellow system is driven by engine 2).")
    if p == "APU generator": notes.append("APU GEN feeds the network until an engine generator comes online (GEN priority).")
    add("N", Group="A. Normal start runs", Scenario=f"{m}, {a}, {p}, {o}",
        **{"Phase / step": "P05 to P10 (full sequence)", "Set-up and context": f"{amb}; {th}",
           "What happens or is injected": "Normal start of each engine in the given order, then After Start actions.",
           "Expected aircraft response": "Each engine: S1 cranking, S2 ignition at 16 % N2, S3 fuel at 22 % N2 and light-up within 15 s, S4 acceleration, S5 start valve closes at 50-56 % N2, idle (ISA: N1 about 19.5 %, N2 about 58.5 %, EGT about 390 degC, FF about 275 kg/h for CFM56; LEAP-1A idle from FlyByWire). " + " ".join(notes),
           "Expected ECAM alert or memo": "No alert. IGNITION memo only with continuous ignition. AVAIL 10 s after each start. T.O memo later.",
           "Lower ECAM page": "ENG page from MODE IGN/START until 10 s after the last start ends with MODE NORM.",
           "Values that must change": "N1, N2, EGT, FF, oil pressure, oil temperature, VIB rise; F.USED resets and counts; OIL QT drops (gulping); start valve and igniter symbols follow the steps.",
           "Values that must hold or show XX": "Engine not yet started: zeros and held F.USED; no amber XX once FADEC is powered.",
           "Other systems affected": "Packs closed during starts and reopen 30 s after the second engine passes 50 % N2; GEN online at idle; G (ENG 1) / Y (ENG 2) pumps; PTU tested on the second start; centre pumps 2 min after each start.",
           "ATA": "21, 24, 28, 29, 36, 49, 70-80", "Source (FCOM unless stated)": "DSC-70-80-40; PRO-NOR-SOP-08/09; PRO-NOR-SUP-ENG; LIM-ENG",
           "In trainer today": "Built" if a == "APU bleed" else "Partial / to check",
           "Test in": "Cloud (automated) + Mac", "Priority": "High" if (o.startswith("ENG 2 then") and amb.startswith("ISA")) else "Medium"})

# ======================================================= B. step by step, every page
for pid, pname, what, src in PHASES:
    for page in SD_PAGES:
        exp = PAGE_EXPECT.get(pid, {})
        txt = exp.get(page) or exp.get("*") or "No change: values steady and live, no amber XX."
        auto = PAGE_EXPECT.get(pid, {}).get("*", "")
        add("V", Group="B. Step-by-step page checks", Scenario=f"{pname}: {page} page",
            **{"Phase / step": f"{pid} {pname}", "Set-up and context": "Standard sequence: EXT PWR, APU, ENG 2 then ENG 1, automatic start, ISA",
               "What happens or is injected": what + (" Page selected by hand on the ECAM control panel." if page not in ("ENG",) else ""),
               "Expected aircraft response": what, "Expected ECAM alert or memo": "None expected" if pid not in ("P15",) else "STS reminder if maintenance status",
               "Lower ECAM page": txt, "Values that must change": txt if any(w in txt for w in ("rise", "count", "drop", "fall", "open", "close")) else "-",
               "Values that must hold or show XX": "Display off" if pid in ("P00", "P01") else "-",
               "Other systems affected": auto, "ATA": "31 + page system", "Source (FCOM unless stated)": src + "; DSC-31-40",
               "In trainer today": "Partial / to check" if page == "ENG" and pid in ("S5", "P10", "P11", "P14", "P15") else "Partial / to check",
               "Test in": "Cloud (automated) + Mac", "Priority": "High" if page in ("ENG", "BLEED", "ELEC", "HYD", "FUEL", "APU") else "Medium"})

# ======================================================= C. single conditions
start_steps = set(START_STEPS)
for f in F:
    engines = {"each": [1, 2], "side": [1, 2], "num": [1, 2], "eng1": [1], "eng2": [2], "none": [None]}[f["engines"]]
    for e in engines:
        for t in f["steps"]:
            contexts = []
            if t in start_steps:
                for order in ["first engine (other off)", "second engine (other running)"]:
                    for m in ["Automatic start", "Manual start"]:
                        for a in (["APU bleed", "Ground air cart"] + (["Crossbleed"] if order.startswith("second") else [])):
                            contexts.append(f"{m}; {a}; {order}")
            elif t in ("P07",):
                contexts = ["other engine off"]
            elif t in ("P10", "P11", "P12", "P13", "P14", "P15"):
                contexts = ["both engines running"] if t not in ("P14", "P15") else ["engine being shut down, other running", "last engine shut down"]
            else:
                contexts = ["engines off"]
            for c in contexts:
                who = ({"num": f"No. {e}", "side": f"{SIDE[e]} side"}.get(f["engines"], ENG[e])) if e else "aircraft"
                resp = f["response"]
                if t in start_steps and "Manual" in c and "Automatic:" in resp and "Manual:" in resp:
                    resp = resp[resp.index("Manual:"):]
                elif t in start_steps and "Automatic" in c and "Manual:" in resp:
                    resp = resp[:resp.index("Manual:")].strip()
                extra = ""
                if "second engine" in c and f["lost"] & {"engine"}:
                    extra = " The running engine keeps the aircraft powered."
                if "Crossbleed" in c and (f["key"] in stops_start_keys or "startair" in f["lost"]):
                    extra += " On a crossbleed start, the supplying engine's thrust must hold 25 psi or more."
                st = status(f["trainer"])
                add("F", Group="C. Single conditions", Scenario=f"{f['name']} on {who}",
                    **{"Phase / step": STEP_TEXT.get(t, t), "Set-up and context": c,
                       "What happens or is injected": f"{f['name']} on {who}: {f['trigger']}",
                       "Expected aircraft response": resp + extra, "Expected ECAM alert or memo": num(f["alert"], e, f["engines"] == "side"),
                       "Lower ECAM page": (f["page"] + " page called automatically") if f["page"] not in ("-", "") else "Flight-phase page unchanged",
                       "Values that must change": f["change"], "Values that must hold or show XX": f["hold"],
                       "Other systems affected": f["cross"], "ATA": f["ata"], "Source (FCOM unless stated)": f["source"],
                       "In trainer today": st, "Test in": where(st), "Priority": f["prio"]})

# ======================================================= D. two engines: every pairing of engine conditions
ENGKEYS = ["NONE", "NOLIGHT", "HOTSTART", "HUNG", "STALL", "LOSTARTAIR", "SVCLOSED", "SVOPEN", "IGNAB", "FUELCTL", "OILLOPR", "OILQTYLOW", "HIVIB", "LEAK", "FAIL", "FIRE", "GENFAULT"]
stops_start = {"NOLIGHT", "HOTSTART", "HUNG", "STALL", "LOSTARTAIR", "SVCLOSED", "IGNAB"}
stops_run = {"OILLOPR", "FAIL", "FIRE"}
for k1, k2 in itertools.product(ENGKEYS, ENGKEYS):
    if k1 == "NONE" and k2 == "NONE": continue
    for order in ["ENG 2 then ENG 1", "ENG 1 then ENG 2"]:
        f1 = FAULT_BY_KEY.get(k1); f2 = FAULT_BY_KEY.get(k2)
        def d(f, e): return f"{f['name']} on ENG {e}" if f else f"ENG {e} normal"
        run1 = k1 not in stops_start | stops_run; run2 = k2 not in stops_start | stops_run
        if run1 and run2: outcome = "Both engines end up running (with the caution or advisory shown)."
        elif run1: outcome = "Only ENG 1 running: GEN 1, green hydraulics and ENG 1 bleed only; ENG 2 can be re-tried (crossbleed start from ENG 1 is possible)."
        elif run2: outcome = "Only ENG 2 running: GEN 2, yellow hydraulics and ENG 2 bleed only; ENG 1 can be re-tried (crossbleed start from ENG 2 is possible)."
        else: outcome = "Neither engine running: APU (or ground power and air) stays the only source; starter limits apply to each engine (20 s pause, 15 min after four failed cycles)."
        inter = []
        if k1 == k2 and k1 != "NONE": inter.append("Same fault on both engines: check the common cause first (start air, fuel, power).")
        if "LOSTARTAIR" in (k1, k2): inter.append("Low start air on one engine and a start on the other: check whether the second start draws the same source.")
        if "FUELCTL" in (k1, k2) or "LEAK" in (k1, k2): inter.append("Fuel used and FF differ between the engines at matched levers: the ENG and FUEL pages must show each engine's own figures.")
        if "FIRE" in (k1, k2): inter.append("Fire procedure takes priority over the other engine's caution.")
        both_ecam = "; ".join(x for x in [num(f1["alert"], 1) if f1 else "", num(f2["alert"], 2) if f2 else ""] if x)
        st = status(f1["trainer"] if f1 else "", f2["trainer"] if f2 else "")
        add("E", Group="D. Both engines combined", Scenario=f"{d(f1,1)} + {d(f2,2)}",
            **{"Phase / step": "P05 to P11", "Set-up and context": f"Automatic start, APU bleed, external power, {order}",
               "What happens or is injected": f"ENG 1: {f1['name'] if f1 else 'normal'}; ENG 2: {f2['name'] if f2 else 'normal'}",
               "Expected aircraft response": outcome + (" " + " ".join(inter) if inter else ""),
               "Expected ECAM alert or memo": both_ecam or "None",
               "Lower ECAM page": "ENG page (highest priority alert first; then the other after CLR)",
               "Values that must change": "Each engine follows its own condition; neither engine's values copy the other's.",
               "Values that must hold or show XX": "Engine that does not start keeps its old F.USED until its own start begins; then resets.",
               "Other systems affected": "Generators, hydraulics and bleed follow which engines run.",
               "ATA": "70-80 (+24, 29, 36)", "Source (FCOM unless stated)": "PRO-ABN-ENG; DSC-70-80-40; LIM-ENG starter",
               "In trainer today": st, "Test in": where(st), "Priority": "High" if "NONE" in (k1, k2) or k1 == k2 else "Medium"})

# ======================================================= X. cross-system pairs
SYSKEYS = ["EXTLOST", "APUGEN", "APUSHUT", "APUBLEED", "XBLEED", "PACKFAULT", "BLEEDNOTCLSD", "TKPUMP2", "XFEED", "ACBUS", "GENFAULT", "GPUMP", "YPUMP", "PTU", "DMC", "SDAC", "FWC", "BAT"]
for a, b in itertools.combinations(SYSKEYS, 2):
    fa, fb = FAULT_BY_KEY[a], FAULT_BY_KEY[b]
    lost = fa["lost"] | fb["lost"]
    inter = []
    if {"acpower_ext", "acpower_apu"} <= lost: inter.append("No AC source before an engine generator is online: displays and FADEC aircraft supply lost; abort (MASTER OFF) and dry crank 30 s.")
    if "startair" in lost and "startair2" in lost: inter.append("No start air for engine 2 from any normal source: ground cart needed.")
    if "startair" in lost and ("acpower_ext" in lost or "acpower_apu" in lost): inter.append("Start air and power lost together (typical of an APU shutdown): abort and restore sources.")
    if a in ("DMC", "SDAC", "FWC") or b in ("DMC", "SDAC", "FWC"): inter.append("Check that the other alert is still shown or recoverable with the display fault present.")
    if {"GPUMP", "YPUMP"} <= {a, b}: inter.append("Both engine pumps low: PTU cannot help; HYD G+Y SYS LO PR expected.")
    if {"TKPUMP2", "XFEED"} <= {a, b}: inter.append("Tank pumps lost on one side and crossfeed stuck: that engine on suction feed only.")
    if not inter: inter.append("Independent effects: both alerts shown in priority order; each page called in turn after CLR.")
    st = status(fa["trainer"], fb["trainer"])
    add("X", Group="E. Cross-system pairs", Scenario=f"{fa['name']} + {fb['name']}",
        **{"Phase / step": "During the second engine start (S1 to S5) and at idle", "Set-up and context": "Automatic start, ENG 2 then ENG 1",
           "What happens or is injected": f"{fa['trigger']} AND {fb['trigger']}",
           "Expected aircraft response": " ".join(inter) + f" ({fa['name']}: {fa['response']} | {fb['name']}: {fb['response']})",
           "Expected ECAM alert or memo": f"{fa['alert']}; {fb['alert']}",
           "Lower ECAM page": f"{fa['page']} then {fb['page']} (alert priority)",
           "Values that must change": f"{fa['change']} | {fb['change']}", "Values that must hold or show XX": f"{fa['hold']} | {fb['hold']}",
           "Other systems affected": f"{fa['cross']} | {fb['cross']}", "ATA": f"{fa['ata']} + {fb['ata']}",
           "Source (FCOM unless stated)": f"{fa['source']}; {fb['source']}", "In trainer today": st, "Test in": where(st), "Priority": "Medium"})

# ======================================================= T. thrust lever grid
LEVERS = ["MAX REV", "REV IDLE", "IDLE", "CL", "FLX/MCT", "TOGA"]
for ctx in ["Both engines running", "ENG 1 running, ENG 2 off", "ENG 2 running, ENG 1 off"]:
    for l1, l2 in itertools.product(LEVERS, LEVERS):
        notes = []
        for e, l in ((1, l1), (2, l2)):
            off = (ctx.startswith("ENG 1 running") and e == 2) or (ctx.startswith("ENG 2 running") and e == 1)
            if off: notes.append(f"ENG {e} off: lever moves but nothing happens to the engine; E/WD shows the lever position only.")
            elif l == "MAX REV": notes.append(f"ENG {e}: reverser deploys (hydraulics), N1 to max reverse (MREV), REV green.")
            elif l == "REV IDLE": notes.append(f"ENG {e}: reverser deploys, reverse idle N1.")
            elif l == "IDLE": notes.append(f"ENG {e}: idle.")
            else: notes.append(f"ENG {e}: N1 to the {l} rating; FF, EGT, oil pressure, VIB, F.USED rate rise; OIL QT a little lower at high power.")
        cfg = ""
        if ("FLX/MCT" in (l1, l2) or "TOGA" in (l1, l2)): cfg = "T.O config test on take-off power: CONFIG PARK BRK ON expected (parked); ENG THR LEVERS NOT SET if levers not both in a take-off detent."
        asym = "Asymmetric thrust: E/WD and ENG page must show each engine's own values." if l1 != l2 else ""
        add("T", Group="F. Thrust lever grid", Scenario=f"ENG 1 {l1} / ENG 2 {l2}",
            **{"Phase / step": "P11 Thrust lever changes / P12 Reverse", "Set-up and context": ctx + "; aircraft parked, park brake ON",
               "What happens or is injected": f"Levers set with F4/F5 (both) or F6/F7 (one), clicking into each detent: ENG 1 {l1}, ENG 2 {l2}",
               "Expected aircraft response": " ".join(notes) + (" " + asym if asym else ""),
               "Expected ECAM alert or memo": cfg or "None", "Lower ECAM page": "Flight-phase page (ENG page by hand to check values)",
               "Values that must change": "N1, N2, EGT, FF, oil pressure, VIB, F.USED rate; OIL QT lower at high power and back after reduction",
               "Values that must hold or show XX": "Engine that is off: zeros", "Other systems affected": "Bleed pressure, reverser hydraulics (G for ENG 1, Y for ENG 2)",
               "ATA": "70, 76, 78 (+29, 36)", "Source (FCOM unless stated)": "DSC-70-30; DSC-70-70; PRO-ABN-CONFIG; LIM-ENG reverse",
               "In trainer today": "Partial / to check" if cfg or "REV" in l1 + l2 else "Built", "Test in": "Cloud (automated) + Mac",
               "Priority": "High" if l1 == l2 else "Medium"})

# ======================================================= I. interruptions and crew actions during a start
EVENTS = [
 ("Crew sets ENG MASTER OFF", "FADEC closes LP and HP fuel valves, ignition off, start valve closes; engine runs down; F.USED holds.", "None (crew action)", "Built"),
 ("ENG MODE selector back to NORM", "Automatic start sequence stops if not yet past 50 % N2 (start valve closes); pack logic restored.", "Possible START FAULT", "Check"),
 ("MAN START OFF during a manual start", "Start valve closes; manual start stops.", "None", "Check"),
 ("External power removed (no other source)", "AC lost: displays go; crew aborts and dry cranks 30 s once power is back.", "None (displays off)", "Check"),
 ("APU GEN tripped (EXT PWR off)", "AC lost unless an engine generator is already online; abort.", "ELEC APU GEN FAULT", "Check"),
 ("APU automatic shutdown", "Start air and APU GEN lost: LO START AIR PRESS, abort.", "APU AUTO SHUT DOWN; ENG START FAULT", "Check"),
 ("APU BLEED switched OFF", "Start air lost: starter slows, LO START AIR PRESS.", "ENG START FAULT", "Check"),
 ("Ground cart removed", "Start air lost: LO START AIR PRESS.", "ENG START FAULT", "Not built"),
 ("X BLEED selected SHUT (engine 2 on APU bleed)", "No air to engine 2 starter.", "ENG START FAULT", "Check"),
 ("PACK selected ON during the start", "Pack valve opens: start air pressure falls; slower start.", "Possibly LO START AIR PRESS", "Check"),
 ("ENG FIRE pb pushed", "LP valve, start valve, bleed and generator of that engine cut; engine runs down.", "None unless fire", "Partial"),
 ("Thrust lever moved above idle", "Start fault: THR LEVER NOT AT IDLE.", "ENG START FAULT", "Built"),
 ("Other engine's MASTER set ON at the same time", "Only one start at a time is expected: second start waits or air pressure insufficient for both.", "Possibly START FAULT", "Check"),
 ("Fuel pumps of that side switched OFF", "Engine fed by suction (gravity); start normally continues at sea level.", "FUEL TK PUMP 1+2 LO PR", "Not built"),
 ("APU MASTER OFF during the start", "APU bleed and power lost after cool-down sequence starts: abort.", "ENG START FAULT", "Check"),
]
for (ev, resp, alert, tr), step, order in itertools.product(EVENTS, START_STEPS, ["first engine", "second engine"]):
    if ev.startswith("MAN START") or ev.startswith("Ground cart"):
        pass
    st = status(tr)
    add("I", Group="G. Interruptions and crew actions", Scenario=f"{ev} at {step}",
        **{"Phase / step": STEP_TEXT[step], "Set-up and context": f"Automatic start (manual for MAN START events), {order}",
           "What happens or is injected": ev, "Expected aircraft response": resp + (" With the other engine running, its generator and bleed keep the aircraft supplied." if order == "second engine" and ("power" in ev or "APU" in ev) else ""),
           "Expected ECAM alert or memo": alert, "Lower ECAM page": "ENG page stays",
           "Values that must change": "N2 runs down if the start stops; start valve and igniter symbols close; FF to 0",
           "Values that must hold or show XX": "F.USED holds what was burned; displays XX or off if power lost",
           "Other systems affected": "Bleed, packs, generators as listed", "ATA": "24, 36, 49, 70-80",
           "Source (FCOM unless stated)": "DSC-70-80-40; PRO-NOR-SUP-ENG; PRO-ABN-ENG START FAULT",
           "In trainer today": st, "Test in": where(st), "Priority": "High" if step in ("S1", "S3", "S5") else "Medium"})

# out-of-sequence actions (one row each)
OOS = [
 ("ENG MASTER ON with ENG MODE at NORM", "On ground no automatic start begins without IGN/START (check FlyByWire behaviour); no fuel or ignition.", "Check"),
 ("ENG MODE IGN/START and no MASTER for 30 s", "Pack valves reopen after 30 s; ENG page stays.", "Check"),
 ("Starting with no AC source (batteries only)", "Not possible: no displays, no FADEC aircraft supply; APU start needed first.", "Check"),
 ("Starting with no air source", "Start valve opens but no rotation; LO START AIR PRESS.", "Built"),
 ("Re-start within 20 s of an aborted cycle", "Starter limit: 20 s pause between cycles; 15 min after four failed cycles.", "Not built"),
 ("Starter engaged above 20 % N2 on a running-down engine", "Not permitted by the limits; start valve re-opens only below 20 % N2 for a dry crank.", "Not built"),
 ("Dry crank (MODE CRANK + MAN START ON, MASTER OFF)", "Start valve opens, N2 to about 30 %, no fuel or ignition; ENG page shown; stop with MAN START OFF.", "Built"),
 ("Wet crank (maintenance)", "Outside the FCOM: not in scope unless asked.", "Not built"),
 ("Start with a cargo door just operated", "PTU FAULT if the last engine starts within 40 s.", "Check"),
 ("Start with park brake OFF and engine 1 first", "Brake accumulator check required.", "Check"),
 ("Shutdown without 3 min cool-down", "Allowed but recommended against; engine values run down normally.", "Built"),
 ("Shutdown of the last engine with no EXT PWR and no APU", "Aircraft goes dark when GEN drops (batteries only, displays off).", "Check"),
 ("Second shutdown while first still running down", "Each engine runs down on its own curve.", "Built"),
 ("Restart right after shutdown (warm engine)", "Dry motoring up to 60 s before ignition; F.USED resets at this start.", "Built"),
 ("R R reset to cold and dark mid-run", "All engine values reset; no old F.USED or oil values left on any page.", "Check"),
 ("App relaunched with saved engine state", "Saved state restored consistently on E/WD and SD.", "Check"),
]
for ev, resp, tr in OOS:
    st = status(tr)
    add("I", Group="G. Interruptions and crew actions", Scenario=ev,
        **{"Phase / step": "Any", "Set-up and context": "As named", "What happens or is injected": ev, "Expected aircraft response": resp,
           "Expected ECAM alert or memo": "As per response", "Lower ECAM page": "ENG page where a start or crank is involved",
           "Values that must change": "As per response", "Values that must hold or show XX": "-", "Other systems affected": "-",
           "ATA": "70-80", "Source (FCOM unless stated)": "DSC-70-80-40; LIM-ENG starter; PRO-NOR-SUP-ENG; PRO-NOR-SOP-08/22",
           "In trainer today": st, "Test in": where(st), "Priority": "Medium"})

# ======================================================= D. display and ECAM control panel
ECP = SD_PAGES[:-1] + ["STS", "ALL", "CLR", "RCL", "EMER CANC", "T.O CONFIG"]
DPHASES = ["P02", "P06", "S3", "S5", "P08", "P10", "P11", "P14"]
for key, ph in itertools.product(ECP, DPHASES):
    if key in SD_PAGES:
        resp = f"{key} page shown; key lights. A failure or advisory page replaces it automatically. The ENG page still comes by itself at a start." if ph not in ("P02",) else f"{key} page shown; key lights."
    elif key == "STS": resp = "STATUS page shown."
    elif key == "ALL": resp = "Held: pages scroll one per second; released: stays on the page shown."
    elif key == "CLR": resp = "Clears the alert shown (if any) and returns towards the flight-phase page."
    elif key == "RCL": resp = "Recalls cleared alerts; 'NORMAL' if none."
    elif key == "EMER CANC": resp = "Cancels an aural or a caution for the rest of the flight (moves it to STATUS)."
    else: resp = "Simulates take-off power: config checks (CONFIG PARK BRK ON on a parked aircraft is not part of this test; T.O CONFIG NORMAL if all fine)."
    add("D", Group="H. Display and ECAM control panel", Scenario=f"{key} key at {PHASE_NAME[ph]}",
        **{"Phase / step": STEP_TEXT[ph], "Set-up and context": "Standard sequence", "What happens or is injected": f"Press {key}",
           "Expected aircraft response": resp, "Expected ECAM alert or memo": "-", "Lower ECAM page": resp,
           "Values that must change": "Values on the selected page stay live (keep updating)", "Values that must hold or show XX": "-",
           "Other systems affected": "-", "ATA": "31", "Source (FCOM unless stated)": "DSC-31-40; DSC-31-05",
           "In trainer today": "Partial / to check", "Test in": "Cloud (automated) + Mac", "Priority": "High" if key == "ENG" else "Low"})
DISP = [("SD brightness knob OFF", "SD blank; values continue in the background and are current when turned back on."),
        ("ECAM/ND XFR to CAPT or F/O", "SD page shown on that ND; values keep updating there."),
        ("EIS DMC switch to 3", "Displays fed by DMC 3; values continue."),
        ("Trainer window hidden then shown", "Values current on return (no frozen frame)."),
        ("Zoom out with sharp screens on", "Same live values on the sharp layer as underneath."),
        ("Graphics quality Fast / Balanced / High", "Same values, same refresh."),
        ("Time of day changed", "Same values; only the lighting changes."),
        ("Screen refresh after 30 min idle", "No freeze: values still moving."),
       ]
for ev, resp in DISP:
    for ph in ["P06", "S3", "P10", "P11"]:
        add("D", Group="H. Display and ECAM control panel", Scenario=f"{ev} at {PHASE_NAME[ph]}",
            **{"Phase / step": STEP_TEXT[ph], "Set-up and context": "Standard sequence", "What happens or is injected": ev,
               "Expected aircraft response": resp, "Expected ECAM alert or memo": "-", "Lower ECAM page": resp,
               "Values that must change": "All live values keep updating", "Values that must hold or show XX": "-", "Other systems affected": "-",
               "ATA": "31 (trainer)", "Source (FCOM unless stated)": "DSC-31-05; trainer behaviour",
               "In trainer today": "Partial / to check", "Test in": "Mac", "Priority": "High" if "30 min" in ev or "hidden" in ev else "Medium"})

# ======================================================= L. time-based (soak) checks
SOAK = [
 ("F.USED counting at idle", "P10", "10 min", "Each engine's F.USED goes up in 10 kg steps, about one step every 2 min (CFM56 idle FF about 275 kg/h); matches FF integrated over time; FUEL page equal to ENG page."),
 ("F.USED counting at TOGA", "P11", "2 min", "Steps every few seconds; rate follows FF."),
 ("F.USED reset at next start", "P16", "one cycle", "Holds after shutdown; resets to 0 when that engine starts again on ground; other engine's value untouched."),
 ("OIL QT after start (gulping)", "P10", "10 min", "Falls after start, then steady; LEAP-1A amount to be sourced (provisional)."),
 ("OIL QT with thrust", "P11", "5 min", "Lower at high power, rises after power reduction."),
 ("OIL QT consumption", "P10", "60 min", "Slow fall of about 0.5 qt per hour."),
 ("OIL QT after shutdown", "P15", "20 min", "Recovers towards the pre-start level."),
 ("OIL TEMP warm-up", "P10", "15 min", "Rises then levels off; never frozen at one figure while power changes."),
 ("OIL TEMP after shutdown", "P15", "30 min", "Decays slowly towards ambient."),
 ("VIB at steady idle", "P10", "10 min", "Small natural variation, not a fixed number."),
 ("VIB with thrust", "P11", "5 min", "N1 and N2 vibration rise and fall with the rotors."),
 ("FOB plus F.USED", "P10", "30 min", "FOB + F.USED of both engines equals the fuel at start (within FQI accuracy)."),
 ("APU EGT and N over a long ground run", "P04", "30 min", "Steady and live."),
 ("IDG temperature over a long ground run", "P10", "30 min", "Rises and settles; ELEC page live."),
 ("Brake temperatures", "P10", "30 min", "Stay steady on a parked aircraft (no braking)."),
 ("Hydraulic pressures over a long run", "P10", "30 min", "Steady about 3000 psi; no drift."),
]
for name, ph, dur, exp in SOAK:
    tr = "Not built" if "OIL QT" in name or "VIB" in name else ("Partial / to check")
    st = status(tr)
    add("L", Group="I. Time-based checks", Scenario=name,
        **{"Phase / step": STEP_TEXT[ph], "Set-up and context": f"Hold for {dur}", "What happens or is injected": "Time passes; values sampled every 5 s",
           "Expected aircraft response": exp, "Expected ECAM alert or memo": "None", "Lower ECAM page": "ENG / FUEL / ELEC / HYD as named",
           "Values that must change": exp, "Values that must hold or show XX": "-", "Other systems affected": "-",
           "ATA": "28, 29, 49, 70-79", "Source (FCOM unless stated)": "DSC-70-90-40; PRO-ABN-ABN-ADV; PRO-NOR-SOP-04/22; LIM-ENG",
           "In trainer today": st, "Test in": where(st), "Priority": "High"})

json.dump(rows, open("/home/claude/gen/rows.json", "w"))
c = collections.Counter(r["Group"] for r in rows)
print(len(rows)); [print(k, v) for k, v in sorted(c.items())]
print(collections.Counter(r["In trainer today"] for r in rows))
