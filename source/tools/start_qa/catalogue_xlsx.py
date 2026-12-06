import json, collections, sys
sys.path.insert(0, "/home/claude/gen")
from data import *
from build import COLS
from openpyxl import Workbook
from openpyxl.styles import Font, Alignment, PatternFill
R = json.load(open("/home/claude/gen/rows.json"))
wb = Workbook()
def sheet(title, header, data, widths=None):
    ws = wb.create_sheet(title)
    ws.append(header)
    for c in ws[1]: c.font = Font(bold=True)
    for d in data: ws.append(list(d))
    ws.freeze_panes = "A2"
    for i, w in enumerate(widths or [], 1):
        ws.column_dimensions[ws.cell(1, i).column_letter].width = w
    return ws
cnt = collections.Counter(r["Group"] for r in R)
st = collections.Counter(r["In trainer today"] for r in R)
readme = [
 ["What this is", "Every start-sequence scenario for the A320 Trainer, for your approval before testing. Scope: engine start, stop and thrust lever changes on a parked aircraft, with every system that takes part (ATA 21, 24, 26, 28, 29, 30, 31, 32, 36, 49, 52, 70-80)."],
 ["Total scenarios", len(R)],
 *[[f"  {k}", v] for k, v in sorted(cnt.items())],
 ["In trainer today", ", ".join(f"{k}: {v}" for k, v in st.most_common())],
 ["How the list is built", "Groups A and B walk the normal sequence step by step on every page. C injects each of %d abnormal conditions on each engine or side, at each step where it can happen, with automatic and manual starts, first or second engine, and each air source. D pairs every engine condition on ENG 1 with every one on ENG 2. E pairs system faults that interact. F covers every thrust lever pair. G covers interruptions and out-of-order crew actions at each start step. H covers the lower ECAM control keys and display handling. I covers long runs where values must keep moving." % len(F)],
 ["Sources", "FCOM in docs/FCOM_A320_family.pdf (Airbus, GLG edition, revision Oct 2017, CFM56-5B engines): section references are given on every row. LEAP-1A training references in the project (QSA level 1; AEROK ATA 71/72 scan). Where the FCOM figure is for CFM56, the row says so; LEAP-1A figures that no source gives are listed in 'Gaps to source'."],
 ["Not in scope", "Taxi, take-off, flight, autothrust in flight, the CRUISE page (flight only), FMGS and the MCDU close-up (parked)."],
 ["Column 'In trainer today'", "Built: the trainer models it. Partial / to check: modelled by FlyByWire or partly by the trainer, to be confirmed by the tests. Not built: the scenario needs new modelling before it can pass."],
 ["Early findings", "1) OIL QT is a fixed number in the trainer: no drop after start, no change with thrust, no consumption. 2) VIB is worked out from N1 only, so it sits still at steady thrust. 3) F.USED does count, but in 10 kg steps it moves only about every 2 minutes at idle, so it can look frozen. 4) The FCOM allows up to three automatic start attempts in one cycle; the trainer allows one restart (provisional)."],
 ["What you approve", "The groups, the scenarios in them, and the expected behaviour. Mark any row you want changed, dropped or added; then the tests are built from this list."],
]
ws = wb.active; ws.title = "Read me"
for r in readme: ws.append(r)
ws.column_dimensions["A"].width = 26; ws.column_dimensions["B"].width = 140
for row in ws.iter_rows():
    row[0].font = Font(bold=True)
    for c in row: c.alignment = Alignment(wrap_text=True, vertical="top")
sheet("Scenarios", COLS, ([r[c] for c in COLS] for r in R), [9, 22, 40, 26, 34, 40, 60, 34, 34, 40, 30, 34, 18, 34, 16, 18, 9])
sheet("Value rules", ["Page", "Parameter", "Unit and display rule", "Unpowered or engine off", "During start", "Running", "After shutdown", "Source", "In trainer today"], VALUE_RULES,
      [8, 22, 30, 30, 34, 44, 30, 30, 36])
sheet("Phases", ["Step", "Name", "What happens", "Source"], PHASES, [7, 34, 100, 40])
FACT = [
 ("Phase / step", "P00 to P16 and S1 to S5 (see Phases)", "Every group"),
 ("Start method", "Automatic; manual (MAN START); dry crank; crossbleed; external air cart; manual start valve operation", "DSC-70-80-40; PRO-NOR-SUP-ENG"),
 ("Air source for start", "APU bleed; ground HP air cart; crossbleed from the running engine; none", "DSC-36-10; PRO-NOR-SUP-ENG"),
 ("Electrical source", "Batteries only; external power; APU generator; GEN 1; GEN 2; both", "DSC-24-10"),
 ("Engine order", "ENG 2 then ENG 1 (standard); ENG 1 then ENG 2; one engine only", "PRO-NOR-SOP-08"),
 ("Engine thermal state", "Cold; warm (recent shutdown, dry motoring for bow-rotor)", "DSC-70-80-40"),
 ("Ambient", "ISA sea level; cold -30 degC; hot +45 degC; hot and high", "LIM-ENG; PRO-NOR-SOP-08"),
 ("Thrust lever per engine", "MAX REV; REV IDLE; IDLE; CL; FLX/MCT; TOGA", "DSC-70-30"),
 ("Pedestal and overhead switches", "ENG MASTER 1/2; ENG MODE CRANK/NORM/IGN-START; MAN START 1/2; ENG FIRE pb 1/2; APU MASTER/START; APU BLEED; ENG BLEED 1/2; X BLEED; PACK 1/2; fuel pumps, X FEED, MODE SEL; hydraulic pumps and PTU; GEN 1/2, APU GEN, EXT PWR, BAT 1/2", "DSC-70-90; DSC-36; DSC-21; DSC-28; DSC-29; DSC-24"),
 ("Abnormal conditions", "%d conditions (see Faults), each on ENG 1 / ENG 2 / left / right where it applies" % len(F), "PRO-ABN"),
 ("Lower ECAM page and keys", ", ".join(SD_PAGES) + "; ALL, CLR, RCL, STS, EMER CANC, T.O CONFIG", "DSC-31-40"),
 ("Display handling", "Brightness, ECAM/ND XFR, DMC switching, window hidden, zoom with sharp screens, graphics quality, time of day", "DSC-31-05; trainer"),
 ("Time", "Snapshot; 2, 5, 10, 15, 30, 60 min holds", "Group I"),
]
sheet("Factors", ["Factor", "States", "Source"], FACT, [28, 120, 40])
sheet("Faults", ["Key", "ATA", "Condition", "ECAM alert", "Trigger", "Steps where injected", "Engine/side", "Expected response", "Page", "Source", "In trainer today", "Priority"],
      ([f["key"], f["ata"], f["name"], f["alert"], f["trigger"], ", ".join(f["steps"]), f["engines"], f["response"], f["page"], f["source"], f["trainer"], f["prio"]] for f in F),
      [11, 20, 34, 40, 44, 18, 10, 70, 10, 34, 24, 9])
GAPS = [
 ("Oil quantity drop after start and recovery after shutdown (LEAP-1A)", "FCOM gives the behaviour (lower at high power, ~0.5 qt/h use) but no LEAP-1A amounts", "Build as provisional and flag in the register, or you supply a figure"),
 ("Vibration units and normal levels (LEAP-1A)", "FCOM advisory thresholds are for CFM56 (N1 6, N2 4.3 units)", "Provisional"),
 ("Start EGT limit", "FCOM (CFM56) 725 degC; trainer uses 750 degC from the LEAP-1A scan", "Keep 750, flagged"),
 ("Idle figures (LEAP-1A)", "FCOM idle values are CFM56; trainer uses FlyByWire LEAP-1A curves", "Keep, flagged"),
 ("Moment F.USED resets", "FCOM: 'at the next engine start' on ground; exact trigger (master ON or fuel on) not stated", "Proposed: at fuel on (S3); please confirm"),
 ("Number of automatic start attempts", "LIM-ENG: up to three attempts in one cycle; trainer allows one restart", "Proposed: up to three, as the FCOM says"),
 ("Starter duty limits (LEAP-1A)", "FCOM: 20 s pause between cycles, 15 min after four failed cycles, no starter above 20 % N2", "Use FCOM figures"),
 ("Nacelle temperature (LEAP-1A)", "FCOM advisory 240 degC; no normal value given", "Hidden unless advisory"),
 ("ENG MASTER ON with MODE NORM on ground", "FCOM describes the start only via IGN/START", "Check FlyByWire behaviour"),
 ("Engine feed with tank pumps off at start", "FCOM: suction valves allow gravity feed from inner tanks, not from centre", "Model suction feed limits as provisional"),
 ("NEO-specific ECAM alert set", "Your FCOM is the CEO (CFM56) edition; a few LEAP-1A alerts or thresholds may differ", "A NEO FCOM extract would settle these"),
]
sheet("Gaps to source", ["Item", "What the sources say", "Proposal"], GAPS, [50, 80, 50])
by_ata = collections.Counter()
for r in R:
    for a in str(r["ATA"]).replace("+", ",").split(","):
        a = a.strip().split(" ")[0]
        if a: by_ata[a] += 1
cov = [("Group", k, v) for k, v in sorted(cnt.items())] + [("In trainer today", k, v) for k, v in st.most_common()] + [("ATA (rows touching)", k, v) for k, v in sorted(by_ata.items())]
sheet("Coverage", ["View", "Item", "Scenarios"], cov, [22, 40, 12])
for ws in wb.worksheets[1:]:
    for row in ws.iter_rows(min_row=2):
        for c in row: c.alignment = Alignment(wrap_text=False, vertical="top")
wb.save("/mnt/user-data/outputs/A320_Start_Scenario_Catalogue.xlsx")
print("saved", len(R))
