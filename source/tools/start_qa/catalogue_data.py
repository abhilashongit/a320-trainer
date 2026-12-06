# Source data for the A320 start-sequence scenario catalogue.
# FCOM = the user's FCOM (GLG, CFM56-5B edition, Oct 2017). LEAP = LEAP-1A references in the project.
# The trainer models an A320neo with LEAP-1A engines, so CFM56-only figures are marked.

# ---------------------------------------------------------------- phases and steps
# id, name, what happens, source
PHASES = [
    ("P00", "Cold and dark", "Everything off. No displays.", "PRO-NOR-SOP-04"),
    ("P01", "Batteries only", "BAT 1+2 ON. On ground below 50 kt the AC ESS bus is shed, so every display unit stays off.", "DSC-24-10 (ESS buses on ground)"),
    ("P02", "External power", "EXT PWR ON. AC network powered, displays come on, FADECs can be powered for checks.", "DSC-24-10; PRO-NOR-SOP-04"),
    ("P03", "APU start", "APU MASTER ON then START. APU page appears by itself; disappears 10 s after APU N > 95 %.", "DSC-31-40 (SD automatic pages); DSC-49"),
    ("P04", "APU available, APU bleed on", "APU BLEED ON: X BLEED opens (AUTO), engine bleed valves close, APU GEN can take the network if EXT PWR is off.", "DSC-36-10; DSC-24-10 (priorities)"),
    ("P05", "Before start set-up", "Fuel pumps on, beacon on, park brake set, doors closed, thrust levers at idle, ENG MASTERs off, ENG MODE NORM.", "PRO-NOR-SOP-06/07; DSC-70-80-40 initial configuration"),
    ("P06", "ENG MODE to IGN/START", "ENG page appears on the SD, engine parameters become available, pack valves close (reopen after 30 s if no ENG MASTER goes ON).", "DSC-70-80-40 first step"),
    ("S1", "Master ON: start valve open, cranking", "LP valve and start valve open, N2 rises on the starter. Warm core: dry motoring to about 30 % N2 for up to 60 s (bow-rotor protection).", "DSC-70-80-40 second step and dry cranking"),
    ("S2", "Ignition (N2 16 %)", "One igniter (A or B, alternating) on ground automatic start; both on manual start.", "DSC-70-80-40 second step; DSC-70-90-40 ignition indication"),
    ("S3", "Fuel on and light-up (N2 22 %)", "HP fuel valve opens, FF rises, EGT and N1 rise within 15 s (no light-up fault after 18 s from ignition).", "DSC-70-80-40; PRO-NOR-SOP-08; PRO-ABN-ENG START FAULT"),
    ("S4", "Acceleration to 50 % N2", "Starter plus combustion accelerate the core; EGT is watched against the start limit.", "PRO-NOR-SOP-08"),
    ("S5", "Start valve closes, idle", "At 50 % N2 the start valve closes (fully by 56 %), ignition off, N2 grey box goes, AVAIL shows 10 s, idle reached.", "DSC-70-80-40; DSC-70-90-40; PRO-NOR-SOP-08"),
    ("P07", "One engine running, other off", "Running engine drives its generator, hydraulic pump (ENG 1 green, ENG 2 yellow) and can supply bleed.", "DSC-24-10; DSC-29-10; DSC-36-10"),
    ("P08", "Second engine start", "Steps S1 to S5 again. PTU inhibited on the first start and tested on the second. Packs reopen 30 s after the second engine passes 50 % N2.", "DSC-29-20 PTU; PRO-NOR-SOP-08"),
    ("P09", "After start", "ENG MODE NORM (ENG page goes 10 s after start ends), APU BLEED OFF, APU off if not needed, centre tank pumps run 2 min after each start (AUTO).", "PRO-NOR-SOP-09; DSC-31-40; DSC-28-10 MODE SEL"),
    ("P10", "Idle, steady", "Both engines at idle. Oil temperature rises, fuel used counts up, oil quantity settles.", "PRO-NOR-SOP-09; LIM-ENG oil"),
    ("P11", "Thrust lever changes", "Levers moved through CL, FLX/MCT, TOGA and back; parked aircraft, no motion.", "DSC-70-30; user scope"),
    ("P12", "Reverse on ground", "REV IDLE and MAX REV with the aircraft parked (reversers deploy on hydraulics).", "DSC-70-70; LIM-ENG reverse"),
    ("P13", "Cool-down", "About 3 min near idle before shutdown.", "PRO-NOR-SOP-22"),
    ("P14", "Shutdown", "ENG MASTER OFF: LP and HP fuel valves close, ignition off, run-down; generators and pumps drop off.", "DSC-70-80-40 interruption; PRO-NOR-SOP-22"),
    ("P15", "After shutdown", "Values hold or decay; fuel used holds until the next start on ground; maintenance status may show.", "DSC-70-90-40 fuel used; DSC-31-40 STATUS"),
    ("P16", "Restart of a warm engine", "New start soon after shutdown: FADEC dry motoring for bow-rotor protection before ignition.", "DSC-70-80-40 dry cranking"),
]
PHASE_NAME = {p[0]: p[1] for p in PHASES}
START_STEPS = ["S1", "S2", "S3", "S4", "S5"]

SD_PAGES = ["ENG", "BLEED", "PRESS", "ELEC", "HYD", "FUEL", "APU", "COND", "DOOR/OXY", "WHEEL", "F/CTL", "STATUS"]

# expected SD page content per phase and page. Missing = "No change; values steady and live."
PAGE_EXPECT = {
 "P00": {"*": "Display unit off (no power)."},
 "P01": {"*": "Display unit off: AC ESS shed below 50 kt on batteries."},
 "P02": {"*": "Page available on manual selection; live values, no amber XX except where a system is unpowered by design.",
         "ENG": "Secondary parameters: XX or last value until FADEC powered; F.USED shows the last flight's value; OIL QT shows the parked level (check at or above 9.5 qt + consumption).",
         "ELEC": "EXT PWR feeding both AC buses, 115 V / 400 Hz; GEN 1/2 and APU GEN off.",
         "APU": "APU off: N and EGT at zero, flap closed.",
         "HYD": "G/B/Y pressures near zero unless Y elec pump ON; PTU not running.",
         "FUEL": "FOB and tank quantities live; pumps shown as selected; LP valves closed."},
 "P03": {"*": "APU page appears by itself while the APU starts.",
         "APU": "N and EGT rise; flap open; after N > 95 % for 10 s the page goes back to the flight-phase page.",
         "ELEC": "APU GEN comes online at speed if EXT PWR is off (EXT PWR keeps priority when ON).",
         "FUEL": "APU fed from the left line; APU fuel pump runs if no tank pump is on."},
 "P04": {"BLEED": "APU bleed valve open, X BLEED open (AUTO), engine bleed valves closed, duct pressure about 30-40 psi.",
         "COND": "Packs supplied by APU bleed; pack valves open.",
         "APU": "Bleed psi shown, APU EGT rises with bleed load."},
 "P05": {"FUEL": "All tank pumps on; X FEED closed; centre pumps per AUTO logic.",
         "WHEEL": "Park brake on; brake accumulator pressure shown.",
         "DOOR/OXY": "All doors closed and slides as set."},
 "P06": {"*": "ENG page appears by itself.",
         "ENG": "All engine parameters valid (FADEC powered); start valve closed line; no ignition symbol yet.",
         "BLEED": "Pack valves closed (they reopen after 30 s if no ENG MASTER goes ON).",
         "COND": "Pack flow zero while pack valves are closed."},
 "S1": {"ENG": "Start valve symbol open; starter inlet pressure green (amber below 21 psi with N2 > 10 %); N2 in grey box rising; oil pressure starts rising.",
        "BLEED": "Air flows to the starter; duct pressure drops a little.",
        "FUEL": "LP valve of the engine opens."},
 "S2": {"ENG": "Igniter A or B shown (automatic start); both on manual start."},
 "S3": {"ENG": "FF rises, F.USED resets to 0 at this start on ground and starts counting; EGT starts to rise (upper ECAM)."},
 "S4": {"ENG": "Oil pressure rises with N2; oil temperature starts to rise; vibration readings appear and rise with N1/N2."},
 "S5": {"ENG": "Start valve closes between 50 and 56 % N2; igniter symbol off; grey N2 box goes; AVAIL 10 s on upper ECAM; oil quantity starts to drop as oil goes into the engine (gulping).",
        "ELEC": "GEN of that engine comes online and takes priority over EXT PWR and APU GEN.",
        "HYD": "That engine's pump pressurises its system to about 3000 psi (ENG 1 green, ENG 2 yellow). Blue elec pump runs once the first engine is running.",
        "F/CTL": "Hydraulic indications of the pressurised system turn green."},
 "P07": {"ENG": "Running engine: values live and moving; off engine: values zero or held; F.USED of the off engine keeps its old value.",
         "HYD": "Running engine's system at about 3000 psi; PTU inhibited during the first engine start."},
 "P08": {"HYD": "PTU tested during the second engine start (short run, then quiet); a PTU FAULT can trigger if cargo doors moved less than 40 s before.",
         "BLEED": "Packs reopen 30 s after the second engine passes 50 % N2.",
         "ELEC": "Both generators online after the second start; EXT PWR/APU GEN drop to standby."},
 "P09": {"*": "ENG page goes away 10 s after the start sequence ends with ENG MODE at NORM; the flight-phase page returns.",
         "BLEED": "APU BLEED OFF: engine bleed valves open, X BLEED closes (AUTO).",
         "APU": "If APU MASTER OFF: cool-down, then stop; page shows run-down.",
         "FUEL": "Centre tank pumps run 2 min after each engine start (AUTO), then follow the slat logic."},
 "P10": {"ENG": "F.USED counts up in 10 kg steps (about one step every 2 min at idle); OIL TEMP rises towards a steady value; OIL QT a little lower than before start and drifting down slowly (about 0.5 qt/h consumption); VIB small and steady with small changes.",
         "FUEL": "FOB counts down; each engine's F.USED matches the ENG page."},
 "P11": {"ENG": "F.USED counts faster at high thrust (10 kg every few seconds at TOGA); OIL PSI follows N2; OIL QT lower at high power, recovers after power reduction; OIL TEMP changes with power; VIB rises with N1/N2.",
         "BLEED": "Engine bleed pressure and temperature follow N2; precooler regulation.",
         "ELEC": "Generator frequency stays 400 Hz (IDG) whatever the thrust."},
 "P12": {"ENG": "Same as thrust change; reverse uses reverse idle then MAX REV N1.",
         "HYD": "Reverser actuation draws on the green (ENG 1) and yellow (ENG 2) systems; pressure dips then recovers."},
 "P13": {"ENG": "Oil temperature settles; F.USED keeps counting slowly."},
 "P14": {"ENG": "N1/N2 run down; oil pressure falls with N2; F.USED stops and holds; OIL QT starts to recover as oil drains back.",
         "ELEC": "Generator drops off; EXT PWR or APU GEN takes the network if available, otherwise displays go.",
         "HYD": "That engine's pump pressure falls."},
 "P15": {"ENG": "F.USED holds until the next start on ground; OIL QT back near the pre-start level after drain-back; OIL TEMP decays slowly; VIB zero.",
         "STATUS": "Maintenance status may show after engines shutdown (STS reminder on E/WD)."},
 "P16": {"ENG": "Start runs a longer dry motoring phase first (N2 held near 30 %, up to 60 s) before ignition; F.USED resets at this new start."},
}

# ---------------------------------------------------------------- value rules
# page, parameter, unit and resolution, unpowered/off, start, running, after shutdown, source, trainer status
VALUE_RULES = [
 ("ENG", "F.USED (per engine)", "kg, shown in 10 kg steps", "Holds last value; amber XX if not available",
  "Resets to 0 at the next engine start on ground, then counts from fuel on",
  "Integral of FF: about 10 kg every 2 min at idle, every few seconds at TOGA. Dashed amber if FF invalid in flight > 1 min",
  "Holds the value until the next start on ground", "DSC-70-90-40 Fuel used indication",
  "Built (counts from FF); check the reset point and the 10 kg display step"),
 ("ENG", "OIL QT", "qt, 0-22 scale, advisory pulse below 3.25 qt (until 4.75)", "Parked level (SOP: at or above 9.5 qt + 0.5 qt/h)",
  "Drops as oil fills the engine (gulping)", "Lower at high power, rises after power reduction; consumption about 0.5 qt/h",
  "Recovers towards the parked level as oil drains back", "DSC-70-90-40; PRO-ABN-ABN-ADV oil qty; PRO-NOR-SOP-04 ECAM",
  "NOT BUILT: fixed value today (cause of frozen OIL QT)"),
 ("ENG", "OIL PSI", "psi, 0-100; red 0-13; advisory pulses", "0", "Rises with N2 during the start (checked by the crew)",
  "Follows N2; pulses above 90, or 13-16 when N2 > 75 %", "Falls with N2 to 0", "DSC-70-90-40; PRO-ABN-ENG OIL LO PR", "Built"),
 ("ENG", "OIL TEMP", "degC; pulses 140-155 under 15 min; amber above", "Ambient, slowly settling",
  "Starts to rise", "Rises towards a steady value that depends on power and IDG load", "Decays slowly", "DSC-70-90-40; LIM-ENG oil",
  "Built (provisional rise and time constant)"),
 ("ENG", "VIB N1 / VIB N2", "units; advisory N1 >= 6, N2 >= 4.3 (CFM56)", "0", "Appear and rise as rotors spin up",
  "Change with N1 and N2 and with transients; small natural variation", "Fall to 0", "DSC-70-90-40; PRO-ABN-ABN-ADV vibration",
  "PARTIAL: one value from N1 only, steady at constant thrust (cause of frozen VIB); LEAP-1A values not in sources"),
 ("ENG", "IGN A / B", "symbol", "Off", "A or B on automatic ground start (alternating); A and B on manual start", "Off unless continuous ignition (IGNITION memo)",
  "Off", "DSC-70-90-40; DSC-70-80-30", "Built"),
 ("ENG", "START VALVE", "in line / cross line", "Closed", "Open from master ON until 50-56 % N2", "Closed", "Closed", "DSC-70-90-40; PRO-NOR-SOP-08", "Built"),
 ("ENG", "STARTER INLET PSI", "psi; amber below 21 psi when N2 > 10 % and valve not closed", "Duct pressure", "Shown while the valve is open",
  "Not shown when the start valve is closed", "-", "DSC-70-90-40", "PARTIAL: from FlyByWire pneumatics, amber rule to check"),
 ("ENG", "NAC TEMP", "degC; shown only above 240 advisory, not during start", "Hidden", "Hidden", "Hidden unless above 240", "Hidden",
  "DSC-70-90-40", "CHECK: not modelled by the trainer engine model"),
 ("ENG", "FUEL / OIL FILTER CLOG", "label", "Hidden", "Hidden", "Shown on clog", "Hidden", "DSC-70-90-40", "NOT BUILT"),
 ("E/WD", "N1, N2, EGT, FF", "%, degC, kg/h", "XX amber until FADEC powered", "N2 in grey box during start; EGT start limit mark (725 CFM56 / 750 LEAP-1A)",
  "Live; CHECK amber if FADEC-DMC discrepancy", "Run down to 0", "DSC-70-90-40", "Built"),
 ("E/WD", "AVAIL", "label", "-", "Green 10 s after a successful ground start", "Goes when the lever leaves idle", "-", "DSC-70-90-40", "Built (check timing)"),
 ("E/WD", "FOB", "kg", "Live", "Counts down from fuel on", "Counts down; FOB + F.USED consistent with departure fuel", "Holds", "PRO-NOR-SOP-22 fuel quantity", "CHECK"),
 ("BLEED", "Starter / duct pressure, valves", "psi", "Per source", "APU bleed, X BLEED open, engine bleeds closed, packs closed", "Engine bleeds open after APU BLEED OFF", "-",
  "DSC-36-10", "FlyByWire native (check against start)"),
 ("ELEC", "GEN 1/2, APU GEN, EXT PWR", "V, Hz, % load", "-", "Generator of the starting engine comes online near idle", "GEN 1/2 have priority over EXT PWR and APU GEN", "GEN drops, other source takes over",
  "DSC-24-10", "FlyByWire native (check the hand-over during start)"),
 ("HYD", "G / Y / B pressure, PTU", "psi", "About 0 (Y up if elec pump ON)", "PTU inhibited on first start, tested on second", "About 3000 psi from engine pumps", "Falls",
  "DSC-29-10/20", "FlyByWire native (check PTU on second start)"),
 ("FUEL", "LP valves, pumps, F.USED, FOB", "kg", "LP closed", "LP opens with ENG MASTER ON", "F.USED same as ENG page; centre pumps 2 min after start", "LP closes at master OFF",
  "DSC-28-10; DSC-70-80-40", "PARTIAL: engine feed not gated by pumps/crossfeed"),
 ("APU", "N, EGT, bleed, gen", "%, degC, psi", "0", "Page by itself during APU start; bleed load during engine start", "-", "Cool-down then off", "DSC-49; DSC-31-40", "FlyByWire native"),
]

# ---------------------------------------------------------------- faults and abnormal conditions
# key, ATA, name, ECAM alert, trigger (source text), timings, engines, response, SD page, values change, values hold/XX, cross-system, source, trainer, priority, resources lost
# timings use phase ids; "START" expands to S1..S5 where it applies via 'steps' field
F = []
def fault(key, ata, name, alert, trigger, steps, engines, response, page, change, hold, cross, source, trainer, prio="High", lost=()):
    F.append(dict(key=key, ata=ata, name=name, alert=alert, trigger=trigger, steps=steps, engines=engines, response=response,
                  page=page, change=change, hold=hold, cross=cross, source=source, trainer=trainer, prio=prio, lost=set(lost)))

ENG_START_AUTO = "automatic"
# --- engine start faults (ATA 72/73/74/80)
fault("NOLIGHT", "74/80 Ignition, starting", "No light-up", "ENG x START FAULT (IGNITION FAULT); AUTO CRANK IN PROGRESS; NEW START IN PROGRESS",
      "Engine does not light within 18 s of ignition", ["S3"], "each",
      "Automatic: FADEC cuts fuel and ignition, dry cranks, makes another attempt (up to three attempts in one cycle); if all fail, crew sets ENG MASTER OFF. Manual: crew sets MASTER OFF, MAN START OFF, MODE CRANK, MAN START ON for a 30 s dry crank.",
      "ENG", "N2 on starter only; FF briefly then 0; EGT stays low; igniter alternates on the new attempt; F.USED tiny or 0",
      "N1 near 0; EGT no rise", "Pack valves stay closed; bleed keeps feeding the starter; starter limits (20 s pause between cycles, 15 min after four failed cycles)",
      "PRO-ABN-ENG START FAULT; LIM-ENG starter", "Built (fault 1); attempt count provisional")
fault("HOTSTART", "72/73 Engine, fuel control", "Hot start (EGT over start limit)", "ENG x START FAULT (EGT OVERLIMIT); NEW START IN PROGRESS; AUTO CRANK IN PROGRESS",
      "EGT above the start limit (725 degC CFM56; 750 degC LEAP-1A) before idle", ["S3", "S4"], "each",
      "Automatic: FADEC reduces the fuel schedule in stages; if that fails it cuts fuel and ignition and dry cranks; crew sets MASTER OFF. Manual: FADEC aborts only if the limit is passed before 50 % N2; otherwise crew aborts.",
      "ENG", "EGT climbs fast, turns amber/red; red EGT exceedance mark kept until next ground start; F.USED counts while fuel flows",
      "N2 stops accelerating", "Possible tailpipe fire risk after abort (QRH)", "PRO-ABN-ENG START FAULT; DSC-70-90-40 EGT; LEAP ATA 72", "Built (fault 2); EGT OVERLIMIT line not built")
fault("HUNG", "72/73 Engine, fuel control", "Hung start", "ENG x START FAULT",
      "N2 stops accelerating below idle after light-up", ["S4"], "each",
      "Automatic: FADEC aborts (fuel and ignition off) and dry cranks; crew sets MASTER OFF. Manual: crew aborts.",
      "ENG", "N2 stagnates; EGT rises slowly; FF steady", "N2 below idle", "-", "PRO-ABN-ENG START FAULT; DSC-70-80-40 protection", "Built (fault 3)")
fault("STALL", "72 Engine", "Compressor stall during start", "ENG x START FAULT (ENG STALL) or ENG x STALL",
      "Stall detected by FADEC", ["S3", "S4", "S5"], "each",
      "Automatic: FADEC reduces fuel schedule and retries (NEW START IN PROGRESS); if not possible cuts fuel and dry cranks. Consider a crossbleed start if start air pressure is low.",
      "ENG", "N2 hesitates or drops; EGT spikes; FF steps down", "-", "Low start pressure is a common cause: check bleed source", "PRO-ABN-ENG START FAULT; ENG STALL", "Not built")
fault("STARTTIME", "80 Starting", "Starter time exceeded", "ENG x START FAULT (STARTER TIME EXCEEDED)",
      "Starter running beyond its limit", ["S1", "S4"], "each",
      "Crew sets MAN START OFF (if manual) and ENG MASTER OFF; starter cooling rules apply.",
      "ENG", "Start valve symbol closes after crew action", "-", "Starter limits: no starter above 20 % N2 re-engagement; 15 min cooling after four failed cycles",
      "PRO-ABN-ENG START FAULT; LIM-ENG starter", "Not built")
fault("LOSTARTAIR", "36 Pneumatic / 80 Starting", "Low start air pressure", "ENG x START FAULT (LO START AIR PRESS)",
      "Starter inlet pressure too low", ["S1", "S2", "S3", "S4"], "each",
      "FADEC aborts the automatic start; crew checks the bleed air supply (APU bleed, ground cart, crossbleed).",
      "ENG", "Starter inlet psi amber (below 21 psi with N2 > 10 %); N2 accelerates slowly or stops", "-", "APU bleed load, packs open or electrical load reduce pressure (shed loads on manual start)",
      "PRO-ABN-ENG START FAULT; DSC-70-90-40; PRO-NOR-SUP-ENG manual start", "Built (no start air)", lost=("startair",))
fault("THRNOTIDLE", "76 Engine controls", "Thrust lever not at idle at start", "ENG x START FAULT (THR LEVER NOT AT IDLE)",
      "Lever above idle during the start", ["P06", "S1", "S3", "S5"], "each",
      "Start does not proceed (or aborts); crew sets THR LEVER IDLE.", "ENG", "-", "N2 does not rise or start stops", "-",
      "PRO-ABN-ENG START FAULT", "Built")
fault("SVCLOSED", "80 Starting", "Start valve stuck closed", "ENG x START VALVE FAULT",
      "Start valve stays closed on command", ["S1"], "each",
      "No rotation; crew aborts; manual valve operation by ground crew is possible (supplementary procedure).",
      "ENG", "Start valve symbol stays closed (amber); N2 stays 0", "N2, oil pressure", "-", "PRO-ABN-ENG START VALVE FAULT; PRO-NOR-SUP-ENG manual valve", "Not built")
fault("SVOPEN", "80 Starting", "Start valve stuck open", "ENG x START VALVE FAULT (START VALVE NOT CLOSED)",
      "Start valve stays open above 50 % N2", ["S5", "P07", "P10"], "each",
      "Crew removes every bleed source feeding that valve: APU BLEED OFF (if engine 1), X BLEED SHUT, ENG BLEED OFF as asked; starter overspeed risk.",
      "ENG", "Start valve symbol open (amber) after 50 % N2", "-", "Bleed configuration changes, packs affected", "PRO-ABN-ENG START VALVE FAULT", "Not built")
fault("IGNA", "74 Ignition", "Igniter A (or B) fault", "ENG x IGN FAULT (IGN A or B)",
      "One ignition circuit failed", ["P06", "S2"], "each",
      "Start continues on the other igniter; status page shows the loss.", "ENG", "Igniter symbol of the good circuit only", "-", "-",
      "PRO-ABN-ENG IGN FAULT", "Not built", "Medium")
fault("IGNAB", "74 Ignition", "Both igniters failed", "ENG x IGN FAULT (IGN A+B)", "Both ignition circuits failed", ["S2", "S3"], "each",
      "No light-up possible: leads to START FAULT (no light-up) and abort.", "ENG", "No igniter symbol; FF without EGT rise", "EGT", "-",
      "PRO-ABN-ENG IGN FAULT", "Not built")
fault("HPVALVE", "73 Fuel control", "HP fuel valve fault", "ENG x HP FUEL VALVE", "HP fuel valve failed closed or open", ["S3", "P14"], "each",
      "Failed closed: no fuel, no light-up. Failed open at shutdown: engine may keep running after MASTER OFF (QRH non-shutdown procedure: FIRE pb).",
      "ENG", "Closed: FF 0 at 22 % N2. Open: N2/FF keep running after master OFF", "-", "Fire pb closes LP valve as the backup", "PRO-ABN-ENG HP FUEL VALVE; QRH non ENG shutdown", "Not built")
fault("LPVALVE", "28 Fuel", "LP fuel valve stays open", "FUEL ENG x LP VALVE OPEN", "LP valve stays open when commanded closed", ["P14", "P15"], "each",
      "Caution after shutdown; fire pb is the backup isolation.", "FUEL", "LP valve symbol amber/open", "-", "-", "PRO-ABN-FUEL LP VALVE OPEN", "Not built", "Medium")
fault("FUELCTL", "73 Fuel control", "Fuel metering valve fault (lower fuel flow)", "ENG x FUEL CTL FAULT",
      "FMV position or command failed", ["S3", "P10", "P11"], "each",
      "Start may hang or engine may not follow the lever; thrust limited.", "ENG", "FF lower than the other engine for the same lever; EGT/N1 lower", "-",
      "Thrust asymmetry when levers are matched", "PRO-ABN-ENG FUEL CTL FAULT", "Not built")
fault("FUELCLOG", "73 Fuel", "Fuel filter clog", "ENG x FUEL FILTER CLOG", "Pressure loss across the fuel filter", ["P10", "P11"], "each",
      "Caution; monitor engine; possible fuel contamination.", "ENG", "FUEL CLOG label on ENG page", "-", "-", "PRO-ABN-ENG FUEL FILTER CLOG", "Not built", "Medium")
fault("FFDISC", "73/77 Indicating", "N1/N2/EGT/FF discrepancy", "ENG x N1 or N2 or EGT or FF DISCREPANCY",
      "FADEC and DMC values disagree", ["S3", "P10", "P11"], "each",
      "Amber CHECK under the affected parameter; cross-check with the other engine.", "ENG", "CHECK label on E/WD", "-", "-",
      "PRO-ABN-ENG DISCREPANCY; DSC-70-90-40 note", "Not built", "Medium")
fault("OVERLIMIT", "77 Indicating", "N1/N2/EGT over limit", "ENG x N1/N2/EGT OVER LIMIT",
      "N1 > 104 %, N2 > 105 %, EGT > start limit, > 950 TOGA/FLX/MCT, > 915 otherwise (CFM56)", ["S4", "P11"], "each",
      "Crew reduces thrust or shuts down as the procedure asks; red exceedance marks kept until next ground start.",
      "ENG", "Red value, exceedance mark", "-", "-", "PRO-ABN-ENG OVER LIMIT; DSC-70-90-40", "Partial (limits shown, alert not built)")
fault("OILLOPR", "79 Oil", "Oil low pressure", "ENG x OIL LO PR (red)", "Oil pressure below 13 psi on a running engine", ["S5", "P07", "P10", "P11"], "each",
      "Warning; crew shuts the engine down after confirmation.", "ENG", "OIL PSI red; oil temperature may rise", "-",
      "Shutdown removes that engine's generator, hydraulic pump and bleed", "PRO-ABN-ENG OIL LO PR", "Built (fault 4)", lost=("engine",))
fault("OILHITEMP", "79 Oil", "Oil high temperature", "ENG x OIL HI TEMP", "Oil temperature 140-155 degC for 15 min or above 155 degC",
      ["P10", "P11"], "each", "Caution; reduce thrust; IDG load can be the cause.", "ENG", "OIL TEMP pulsing then amber", "-",
      "IDG cooling linked to fuel flow", "PRO-ABN-ENG OIL HI TEMP; PRO-ABN-ABN-ADV", "Not built")
fault("OILCLOG", "79 Oil", "Oil filter clog", "ENG x OIL FILTER CLOG", "Pressure loss across the oil filter", ["P10", "P11"], "each",
      "Caution; monitor.", "ENG", "OIL CLOG label", "-", "-", "PRO-ABN-ENG OIL FILTER CLOG", "Not built", "Low")
fault("OILQTYLOW", "79 Oil", "Low oil quantity", "Advisory (OIL QT pulses)", "Oil quantity below 3.25 qt (pulses until above 4.75)", ["P10", "P11"], "each",
      "Advisory: ENG page called; if pressure and temperature stay normal continue; expect increase after power reduction.",
      "ENG", "OIL QT pulsing green; drops further at high power", "-", "-", "DSC-70-90-40; PRO-ABN-ABN-ADV", "Not built")
fault("OILLEAK", "79 Oil", "Oil leak (quantity falling)", "Advisory then OIL LO PR", "Quantity falls, then pressure falls", ["P10", "P11"], "each",
      "Advisory first, then red OIL LO PR and shutdown.", "ENG", "OIL QT falls steadily, then OIL PSI drops", "-", "-", "PRO-ABN-ABN-ADV; PRO-ABN-ENG OIL LO PR", "Not built")
fault("HIVIB", "77 Indicating", "High engine vibration", "Advisory (VIB pulses); QRH HIGH ENGINE VIBRATION",
      "N1 vib >= 6 or N2 vib >= 4.3 units (CFM56)", ["S4", "P10", "P11"], "each",
      "Advisory: ENG page called; QRH procedure (reduce thrust, monitor).", "ENG", "VIB pulsing green, changes with thrust", "-", "-",
      "PRO-ABN-ABN-ADV; QRH HIGH ENGINE VIBRATION", "Not built")
fault("VIBSYS", "77 Indicating", "Vibration system fault", "ENG VIB SYS FAULT", "Vibration detection failed", ["P06", "P10"], "each",
      "Caution; VIB values not available.", "ENG", "-", "VIB shows amber XX", "-", "PRO-ABN-ENG VIB SYS FAULT", "Not built", "Low")
fault("NACTEMP", "71 Power plant", "Nacelle temperature high", "Advisory (NAC TEMP pulses)", "Nacelle temperature >= 240 degC, not during start",
      ["P10", "P11"], "each", "Advisory: monitor and cross-check with the other engine.", "ENG", "NAC temperature shown and pulsing", "-", "-",
      "DSC-70-90-40; PRO-ABN-ABN-ADV", "Not built", "Low")
fault("FADECA", "73 FADEC", "FADEC channel A (or B) fault", "ENG x FADEC A(B) FAULT", "One channel lost", ["P06", "S2", "P10"], "each",
      "Other channel takes over; start continues; status shows the loss.", "ENG", "-", "-", "-", "PRO-ABN-ENG FADEC A(B) FAULT; DSC-70-20", "Not built", "Medium")
fault("FADECAB", "73 FADEC", "FADEC fault (both channels)", "ENG x FADEC FAULT", "Both channels lost", ["P06", "S2", "P10"], "each",
      "Engine cannot be started; running engine: parameters lost, shut down per procedure.", "ENG", "-", "N1/N2/EGT/FF amber XX", "-",
      "PRO-ABN-ENG FADEC FAULT", "Not built")
fault("FADECALT", "73 FADEC", "FADEC alternator loss", "ENG x FADEC ALTERNATOR", "FADEC self-supply lost", ["S5", "P10"], "each",
      "FADEC stays supplied by aircraft power; status only.", "ENG", "-", "-", "Engine now depends on aircraft power for FADEC", "PRO-ABN-ENG FADEC ALTERNATOR; DSC-70-20", "Not built", "Low")
fault("FADECHT", "73 FADEC", "FADEC high temperature", "ENG x FADEC HI TEMP", "High FADEC temperature", ["P10"], "each",
      "Caution; on ground, possibly shut down.", "ENG", "-", "-", "-", "PRO-ABN-ENG FADEC HI TEMP", "Not built", "Low")
fault("EIU", "73 FADEC / EIU", "EIU fault", "ENG x EIU FAULT", "EIU-ECU bus failed", ["P06", "S1"], "each",
      "Start logic and airframe signals degraded (packs, bleed, start); check status.", "ENG", "-", "-",
      "EIU gives engine-running signal to bleed, packs, probe heat", "PRO-ABN-ENG EIU FAULT; LEAP QSA PCS-EIU", "Not built", "Medium")
fault("SENSOR", "77 Indicating", "Sensor or probes fault", "ENG x SENSOR FAULT / PROBES FAULT", "PS3, T25, T3, N1, N2 (or T12, P0, PT2) lost on both channels",
      ["P06", "P10"], "each", "Caution; thrust control degraded.", "ENG", "-", "Affected values XX", "-", "PRO-ABN-ENG SENSOR FAULT; PROBES FAULT", "Not built", "Low")
fault("VANE", "75 Engine air", "Compressor vane (VBV/VSV) fault", "ENG x COMPRESSOR VANE", "VBV or VSV failed", ["S4", "P11"], "each",
      "Caution; stall margin reduced: watch stalls on thrust changes.", "ENG", "-", "-", "-", "PRO-ABN-ENG COMPRESSOR VANE; LEAP QSA air systems", "Not built", "Low")
fault("CTLVALVE", "75 Engine air", "Control valve fault (BSV/HPTC/RACC)", "ENG x CTL VALVE FAULT", "Burner staging or clearance control failed", ["P10", "P11"], "each",
      "Caution; status.", "ENG", "-", "-", "-", "PRO-ABN-ENG CTL VALVE FAULT", "Not built", "Low")
fault("RETVALVE", "73 Fuel", "Fuel return valve fault", "ENG x FUEL RETURN VALVE", "Fuel return valve stuck", ["P10"], "each",
      "Caution; fuel temperature watch.", "ENG", "-", "-", "Fuel tank temperature", "PRO-ABN-ENG FUEL RETURN VALVE; LEAP QSA fuel", "Not built", "Low")
fault("FAIL", "72 Engine", "Engine failure (core below idle with master ON)", "ENG x FAIL", "N2 below idle with ENG MASTER ON and fire pb not pushed",
      ["P07", "P10", "P11"], "each", "Crew follows the procedure; on ground: MASTER OFF.", "ENG", "N1/N2/EGT/FF run down",
      "-", "Generator, hydraulic pump and bleed of that engine lost", "PRO-ABN-ENG FAIL", "Not built", lost=("engine",))
fault("FIRE", "26 Fire protection", "Engine fire on ground", "ENG x FIRE (red), CRC, MASTER WARN",
      "Fire detected by both loops (or one if the other is faulty)", ["S4", "S5", "P07", "P10"], "each",
      "Throttles idle, park brake, ENG MASTER OFF, FIRE pb push (closes LP and HP fuel, bleed, pack flow, hydraulic shut-off, de-energises IDG), agents, evacuation as needed.",
      "ENG", "Engine runs down after master OFF; fire pb lights red", "-", "Engine's GEN, hydraulic pump, bleed and FADEC supply cut by FIRE pb",
      "PRO-ABN-ENG FIRE (ON GROUND); DSC-26-20", "Partial (FIRE pb cuts FADEC/combustion; detection is FlyByWire)", lost=("engine",))
fault("FIRELOOP", "26 Fire protection", "Fire loop A (or B) fault / detection fault", "ENG x FIRE LOOP A(B) FAULT / FIRE DET FAULT",
      "One or both detection loops inoperative", ["P05", "P10"], "each", "Caution; detection on the remaining loop.", "-", "-", "-", "-",
      "PRO-ABN-ENG FIRE LOOP / DET FAULT", "FlyByWire native (check)", "Low")
fault("TAILPIPE", "72 Engine", "Tailpipe fire after aborted start", "No ECAM alert (reported by ground crew); QRH ENGINE TAILPIPE FIRE",
      "Fuel left in the engine ignites after an aborted start", ["S4", "P14"], "each",
      "Master OFF, dry crank the engine (bleed or ground cart), do not use the fire pb (agents do not reach the tailpipe).",
      "ENG", "N2 on starter only during the crank", "-", "-", "QRH ENGINE TAILPIPE FIRE", "Not built")
fault("NONSHUT", "73 Fuel control", "Engine does not shut down after MASTER OFF", "QRH On Ground - Non ENG Shutdown after ENG Master OFF",
      "Engine keeps running after ENG MASTER OFF", ["P14"], "each", "Fire pb pushed to close LP valve; engine runs down when fuel is cut.",
      "ENG", "N2/FF keep running until fire pb", "-", "-", "QRH non ENG shutdown", "Not built")
fault("REVUNLK", "78 Exhaust / reverser", "Reverser unlocked without command", "ENG x REVERSE UNLOCKED",
      "Reverser not locked stowed with no deploy order", ["P10", "P11"], "each", "Caution; engine kept at idle by FADEC.", "ENG", "REV amber on E/WD",
      "Thrust limited to idle on that engine", "-", "PRO-ABN-ENG REVERSE UNLOCKED; DSC-70-70", "Not built")
fault("REVFAULT", "78 Exhaust / reverser", "Reverser fault (will not deploy or stow)", "ENG x REVERSER FAULT",
      "Thrust reverser failed", ["P12"], "each", "Reverser stays stowed (or partly); reverse thrust limited to idle.", "ENG", "REV not green", "-",
      "Hydraulic system G or Y", "PRO-ABN-ENG REVERSER FAULT", "Not built")
fault("REVPRESS", "78 Exhaust / reverser", "Reverser pressurised while stowed", "ENG x REV PRESSURIZED", "Reverser system pressurised while stowed",
      ["P10"], "each", "Caution.", "-", "-", "-", "Hydraulic system G or Y", "PRO-ABN-ENG REV PRESSURIZED", "Not built", "Low")
fault("REVISOL", "78 Exhaust / reverser", "Reverser isolation valve fault", "ENG x REV ISOL FAULT", "Shut-off valve failed open", ["P10"], "each",
      "Caution.", "-", "-", "-", "-", "PRO-ABN-ENG REV ISOL FAULT", "Not built", "Low")
fault("TLADISAG", "76 Engine controls", "Thrust lever resolver disagree / fault", "ENG x THR LEVER DISAGREE / THR LEVER FAULT / ONE TLA FAULT",
      "Discrepancy between (or loss of) the lever resolvers", ["P07", "P11"], "each",
      "FADEC selects a fallback (idle on ground for lever fault); lever ineffective or limited.", "ENG", "N1 does not follow the lever", "-",
      "Thrust asymmetry", "PRO-ABN-ENG THR LEVER DISAGREE / FAULT / ONE TLA FAULT", "Not built")
fault("ENGBLEEDST", "36 Pneumatic", "Engine bleed status fault (on ground)", "ENG x BLEED STATUS FAULT", "Bleed status discrepancy", ["P07", "P10"], "each",
      "Caution.", "BLEED", "-", "-", "-", "PRO-ABN-ENG BLEED STATUS FAULT", "Not built", "Low")
fault("OVSPDPROT", "73 FADEC", "Overspeed protection fault", "ENG x OVSPD PROT FAULT", "Overspeed protection lost", ["P06", "P10"], "each",
      "Caution; status.", "-", "-", "-", "-", "PRO-ABN-ENG OVSPD PROT FAULT", "Not built", "Low")
fault("TYPEDIS", "73 FADEC", "Engine type (rating) disagree", "ENG TYPE DISAGREE", "Rating discrepancy between engines", ["P06"], "none",
      "Caution; dispatch question for maintenance.", "-", "-", "-", "-", "PRO-ABN-ENG TYPE DISAGREE", "Not built", "Low")

# --- fuel (ATA 28)
fault("TKPUMP", "28 Fuel", "One wing tank pump low pressure", "FUEL L(R) TK PUMP 1(2) LO PR", "Pressure of one tank pump low",
      ["P05", "S1", "P10"], "side", "Other pump of that tank feeds the engine; no effect on start.", "FUEL", "Pump symbol amber", "-", "-",
      "PRO-ABN-FUEL TK PUMP LO PR", "Not built (feed not gated)", "Medium")
fault("TKPUMP2", "28 Fuel", "Both pumps of one wing tank low pressure", "FUEL L(R) TK PUMP 1+2 LO PR", "Both tank pumps of one side low",
      ["P05", "S3", "P10", "P11"], "side",
      "Engine on that side is fed by suction (gravity) or through X FEED; centre tank cannot gravity feed. Start and high thrust may suffer at altitude.",
      "FUEL", "Pumps amber; consider X FEED OPEN", "-", "X FEED opens the other side's pumps to both engines; APU feed from the left line",
      "PRO-ABN-FUEL TK PUMP 1+2 LO PR; DSC-28-10 suction valves", "Not built (feed not gated)")
fault("CTRPUMP", "28 Fuel", "Centre tank pump(s) low pressure / off", "FUEL CTR TK PUMP(S) LO PR / PUMPS OFF", "Centre tank pump pressure low or both selected OFF",
      ["P09", "P10"], "none", "Wing pumps feed; centre fuel unusable if both lost.", "FUEL", "Centre pumps amber", "-", "-",
      "PRO-ABN-FUEL CTR TK PUMPS", "Not built", "Low")
fault("XFEED", "28 Fuel", "Crossfeed valve fault", "FUEL X FEED VALVE FAULT", "Valve position disagrees with the selection", ["P05", "P10"], "none",
      "Caution; feed plan adjusted.", "FUEL", "X FEED symbol amber", "-", "Imbalance management", "PRO-ABN-FUEL X FEED VALVE FAULT", "Not built", "Medium")
fault("APULP", "28 Fuel / 49 APU", "APU LP valve fault", "FUEL APU LP VALVE FAULT", "APU LP valve position disagrees", ["P03"], "none",
      "APU may not start or not stop on fuel cut.", "FUEL", "-", "-", "APU start and therefore bleed for engine start", "PRO-ABN-FUEL APU LP VALVE FAULT", "Not built", "Medium")
fault("LOLVL", "28 Fuel", "Wing tank low level", "FUEL L(R) WING TK LO LVL / L+R WING TK LO LVL", "Inner tank below 750 kg (sensor dry)",
      ["P05", "P10"], "side", "Caution; check quantities, consider fuel leak procedure.", "FUEL", "Tank quantity amber", "-", "-",
      "PRO-ABN-FUEL WING TK LO LVL", "Not built", "Medium")
fault("IMBAL", "28 Fuel", "Fuel imbalance", "QRH FUEL IMBALANCE (advisory)", "Wing quantities differ beyond the limit", ["P10"], "none",
      "X FEED OPEN and pumps of the low side OFF to correct.", "FUEL", "Quantities diverge", "-", "-", "QRH FUEL IMBALANCE", "Not built", "Low")
fault("LEAK", "28 Fuel", "Fuel leak (engine side)", "QRH FUEL LEAK", "FOB + F.USED lower than departure fuel, or one F.USED abnormally high",
      ["P10", "P11"], "side", "Crew checks FOB + F.USED against departure fuel; if an engine leak, shut that engine down.",
      "FUEL", "F.USED of one engine runs ahead of the other at the same thrust; FOB falls faster", "-", "-", "QRH FUEL LEAK; PRO-NOR-SOP-22 fuel check", "Not built")
fault("FQI", "28 Fuel", "Fuel quantity channel fault", "FUEL FQI CH 1(2) FAULT", "One FQI channel failed", ["P02", "P10"], "none",
      "Other channel used.", "FUEL", "-", "-", "-", "PRO-ABN-FUEL FQI CH FAULT", "Not built", "Low")
fault("FUELTEMP", "28 Fuel", "Fuel tank temperature high/low", "FUEL L(R) OUTER(INNER) TK HI/LO TEMP", "Outer above 55 degC / inner above 45 degC on ground, or about -43 degC",
      ["P05", "P10"], "side", "Caution; on ground, delay or IDG-related actions per procedure.", "FUEL", "Tank temperature amber", "-",
      "Fuel return valve and IDG cooling", "PRO-ABN-FUEL TK HI/LO TEMP", "Not built", "Low")

# --- electrical (ATA 24)
fault("EXTLOST", "24 Electrical", "External power lost", "No alert if APU GEN or an engine GEN takes over; otherwise displays lost",
      "Ground power removed or tripped", ["P02", "P06", "S1", "S3", "S5", "P07"], "none",
      "APU GEN or GEN 1/2 take the network if available. If nothing takes over during a start: displays lost, crew aborts (MASTER OFF) and dry cranks 30 s.",
      "ELEC", "EXT PWR goes; other source takes the buses", "Displays may go blank", "FADEC supply, fuel pumps, displays",
      "DSC-24-10; PRO-NOR-SUP-ENG manual start (power interruption)", "FlyByWire native (check start behaviour)", lost=("acpower_ext",))
fault("APUGEN", "24 Electrical", "APU generator fault", "ELEC APU GEN FAULT", "GCU protection trip or line contactor open with APU GEN ON",
      ["P04", "S1", "S3", "S5"], "none", "EXT PWR or engine GEN takes over if available; otherwise loss of AC during start (abort).",
      "ELEC", "APU GEN amber", "-", "Pumps and fans lost if no other source", "PRO-ABN-ELEC APU GEN FAULT", "FlyByWire native (check)", lost=("acpower_apu",))
fault("GENFAULT", "24 Electrical", "Engine generator fault", "ELEC GEN 1(2) FAULT", "GCU trip or line contactor open with GEN ON",
      ["S5", "P07", "P10"], "each", "Other generator, APU GEN or EXT PWR supplies the network; status shows.", "ELEC", "GEN amber, buses transferred", "-",
      "Galley shedding when one generator is left", "PRO-ABN-ELEC GEN FAULT", "FlyByWire native (check)", lost=("gen",))
fault("IDG", "24 Electrical", "IDG oil low pressure / overheat", "ELEC IDG 1(2) OIL LO PR / OIL OVHT", "IDG oil pressure low or outlet above 185 degC",
      ["P07", "P10", "P11"], "each", "Crew disconnects the IDG (not below idle-running engine time limits); generator lost.", "ELEC", "IDG temperature rising; GEN lost after disconnect", "-",
      "Engine oil temperature rise is linked to IDG cooling", "PRO-ABN-ELEC IDG OIL LO PR/OVHT; PRO-ABN-ABN-ADV IDG", "FlyByWire native (check)", "Medium", lost=("gen",))
fault("ACBUS", "24 Electrical", "AC bus 1 (or 2) fault", "ELEC AC BUS 1(2) FAULT", "AC bus not supplied", ["P06", "S3", "P10"], "num",
      "Loss of equipment on that bus (including some pumps and one DMC path); during start check what is lost.", "ELEC", "Bus amber", "Values from lost sources XX",
      "Fuel pumps, hydraulic elec pumps, displays", "PRO-ABN-ELEC AC BUS FAULT", "FlyByWire native (check)", lost=("acbus",))
fault("ESSBAT", "24 Electrical", "Essential buses on battery", "ELEC ESS BUSES ON BAT", "DC ESS and AC ESS supplied by the batteries", ["S3", "P07"], "none",
      "Crew restores a normal source; on ground below 50 kt displays are lost.", "ELEC", "-", "Displays", "-", "PRO-ABN-ELEC ESS BUSES ON BAT; DSC-24-10", "FlyByWire native (check)")
fault("BAT", "24 Electrical", "Battery fault / off", "ELEC BAT 1(2) FAULT / OFF", "Abnormal charging current, or BAT pb OFF", ["P01", "P03"], "num",
      "APU start relies on battery power: APU start may be impossible.", "ELEC", "Battery amber", "-", "APU start, then bleed for engine start", "PRO-ABN-ELEC BAT FAULT/OFF", "FlyByWire native (check)", "Medium")
fault("TR", "24 Electrical", "Transformer rectifier fault", "ELEC TR 1(2) FAULT", "TR failed", ["P06", "P10"], "num", "DC buses re-supplied; status.", "ELEC", "TR amber", "-", "-",
      "PRO-ABN-ELEC TR FAULT", "FlyByWire native (check)", "Low")

# --- hydraulic (ATA 29)
fault("GPUMP", "29 Hydraulic", "Green engine 1 pump low pressure", "HYD G ENG 1 PUMP LO PR", "Pump pressure low with engine 1 running",
      ["S5", "P07", "P10"], "eng1", "PTU (if operative) pressurises green from yellow; check PTU.", "HYD", "G pressure lower/PTU running", "-",
      "Reverser 1 and some flight controls on green", "PRO-ABN-HYD G ENG 1 PUMP LO PR", "FlyByWire native (check)")
fault("YPUMP", "29 Hydraulic", "Yellow engine 2 pump low pressure", "HYD Y ENG 2 PUMP LO PR", "Pump pressure low with engine 2 running",
      ["S5", "P07", "P10"], "eng2", "PTU pressurises yellow from green, or yellow elec pump.", "HYD", "Y pressure lower", "-",
      "Park brake accumulator and reverser 2 on yellow", "PRO-ABN-HYD Y ENG 2 PUMP LO PR", "FlyByWire native (check)")
fault("PTU", "29 Hydraulic", "PTU fault", "HYD PTU FAULT", "On ground PTU does not run with > 650 psi difference G/Y; or last engine started within 40 s of cargo door operation",
      ["P08"], "none", "Caution; check cargo door timing.", "HYD", "PTU amber", "-", "Doors (yellow pump runs for cargo doors)", "PRO-ABN-HYD PTU FAULT; PRO-NOR-SOP-08 note", "FlyByWire native (check)")
fault("RSVR", "29 Hydraulic", "Reservoir low level / low air pressure / overheat", "HYD G(Y)(B) RSVR LO LVL / LO AIR PR / OVHT",
      "Below 3.5 l; air pressure <= 22 psi; fluid >= 93 degC", ["P05", "P10"], "none", "Pump of that system off as the procedure asks.", "HYD", "Reservoir amber", "-",
      "System lost", "PRO-ABN-HYD RSVR", "FlyByWire native (check)", "Medium")
fault("YELEC", "29 Hydraulic", "Yellow (or blue) elec pump low pressure / overheat", "HYD Y(B) ELEC PUMP LO PR or OVHT", "Elec pump pressure low or overheat",
      ["P05", "P07"], "none", "Ground: yellow elec pump used for cargo doors/park brake; blue runs when first engine is running.", "HYD", "Pump amber", "-",
      "Park brake accumulator recharge", "PRO-ABN-HYD ELEC PUMP LO PR", "FlyByWire native (check)", "Medium")
fault("DUALHYD", "29 Hydraulic", "Two systems low pressure", "HYD G+Y / G+B / B+Y SYS LO PR", "Two systems at or below 1450 psi",
      ["P10"], "none", "Warning; on ground stop and evaluate.", "HYD", "Two systems amber", "-", "Flight controls, brakes, reversers", "PRO-ABN-HYD G+Y SYS LO PR", "FlyByWire native (check)", "Low")

# --- pneumatic / air conditioning (ATA 36 / 21)
fault("APUBLEED", "36 Pneumatic / 49 APU", "APU bleed fault (valve disagrees)", "AIR APU BLEED FAULT", "APU bleed valve position disagrees with the pb",
      ["P04", "S1", "S3"], "none", "No APU bleed: start air lost unless ground cart or crossbleed used.", "BLEED", "APU bleed valve amber", "-",
      "Engine start needs another air source", "PRO-ABN-AIR APU BLEED FAULT", "FlyByWire native (check)", lost=("startair",))
fault("APULEAK", "36 Pneumatic", "APU bleed leak", "AIR APU BLEED LEAK", "APU leak loop above 124 degC", ["P04", "S3"], "none",
      "APU bleed valve closes automatically except during engine start; crew follows procedure.", "BLEED", "-", "-", "Start air",
      "PRO-ABN-AIR APU BLEED LEAK; DSC-36-10 leak detection", "FlyByWire native (check)", "Medium", lost=("startair",))
fault("WINGLEAK", "36 Pneumatic", "Wing or engine bleed leak", "AIR L(R) WING or ENG x BLEED LEAK", "Leak loop detection", ["S3", "P07", "P10"], "side",
      "X BLEED and APU bleed close automatically, except during an engine start.", "BLEED", "-", "-", "Start air for the next start; packs",
      "PRO-ABN-AIR BLEED LEAK; DSC-36-10", "FlyByWire native (check)", "Medium")
fault("ENGBLEED", "36 Pneumatic", "Engine bleed fault", "AIR ENG x BLEED FAULT", "Engine running and bleed > 57 psi or overtemperature", ["P07", "P10", "P11"], "each",
      "Bleed valve closes; crossbleed or APU bleed for that side.", "BLEED", "Bleed valve amber", "-", "Pack on that side, crossbleed start source", "PRO-ABN-AIR ENG BLEED FAULT", "FlyByWire native (check)", "Medium")
fault("BLEEDNOTCLSD", "36 Pneumatic", "Engine bleed valve not closed", "AIR ENG x BLEED NOT CLSD", "Bleed valve fails to close during engine start or with APU BLEED ON",
      ["S1", "P04"], "each", "Back-flow risk to the starting engine; crew sets ENG BLEED OFF.", "BLEED", "Valve open amber", "-", "Start air pressure lower",
      "PRO-ABN-AIR ENG BLEED NOT CLSD", "FlyByWire native (check)", "Medium")
fault("HPVALVEAIR", "36 Pneumatic", "HP bleed valve fault", "AIR ENG x HP VALVE FAULT", "HP valve abnormally closed", ["P10", "P11"], "each",
      "Bleed pressure low at idle for that engine (matters for a crossbleed start).", "BLEED", "HP valve amber", "-", "Crossbleed start source", "PRO-ABN-AIR HP VALVE FAULT", "FlyByWire native (check)", "Low")
fault("XBLEED", "36 Pneumatic", "Crossbleed valve fault", "AIR X BLEED FAULT", "X BLEED valve disagrees with selector", ["P04", "S1", "P08"], "none",
      "APU bleed cannot reach engine 2 (valve stuck shut) or crossbleed start impossible.", "BLEED", "X BLEED amber", "-", "Start of engine 2 on APU bleed; crossbleed start",
      "PRO-ABN-AIR X BLEED FAULT", "FlyByWire native (check)", lost=("startair2",))
fault("PACKFAULT", "21 Air conditioning", "Pack fault / pack valve does not close for start", "AIR PACK 1(2) FAULT", "Pack valve disagrees with command",
      ["P06", "S1", "P09"], "side", "If a pack valve stays open during start, start air pressure is lower (risk of slow start or LO START AIR PRESS).",
      "BLEED", "Pack valve amber", "-", "Start air pressure", "PRO-ABN-AIR PACK FAULT; DSC-70-80-40 first step", "FlyByWire native (check)", "Medium")
fault("PACKOVHT", "21 Air conditioning", "Pack overheat", "AIR PACK 1(2) OVHT", "Compressor outlet > 260 degC or pack outlet > 95 degC", ["P04", "P10"], "side",
      "Pack off; reset when cooled.", "COND", "Pack temperatures amber", "-", "-", "PRO-ABN-AIR PACK OVHT", "FlyByWire native (check)", "Low")
fault("BMC", "36 Pneumatic", "Bleed monitoring fault", "BLEED MONITORING FAULT", "Both BMCs failed", ["P04", "P10"], "none",
      "Leak and bleed monitoring lost.", "BLEED", "-", "Bleed values XX", "-", "PRO-ABN-BLEED MONITORING FAULT", "FlyByWire native (check)", "Low")

# --- APU (ATA 49)
fault("APUSHUT", "49 APU", "APU automatic shutdown during engine start", "APU AUTO SHUT DOWN", "APU shuts down for a reason other than fire",
      ["P03", "P04", "S1", "S3", "S4"], "none",
      "Bleed and APU GEN lost: the engine start loses its air (LO START AIR PRESS) and possibly its power; crew aborts and uses another source.",
      "APU", "APU N and EGT run down", "-", "Start air, AC power (if EXT PWR off)", "PRO-ABN-APU AUTO SHUT DOWN", "FlyByWire native (check)", lost=("startair", "acpower_apu"))
fault("APUFIRE", "26 Fire / 49 APU", "APU fire on ground", "APU FIRE (red); APU EMER SHUT DOWN", "Fire detected by both loops (or one with the other faulty)",
      ["P03", "P04", "S3"], "none", "APU shuts down automatically on ground and agent discharges; start air and APU GEN lost.", "APU", "APU runs down", "-",
      "Start air, AC power", "PRO-ABN-APUF APU FIRE; DSC-26", "FlyByWire native (check)", lost=("startair", "acpower_apu"))
fault("APUFIREDET", "26 Fire / 49 APU", "APU fire detection fault", "APU FIRE DET FAULT / LOOP A(B) FAULT", "Loops or detector unit inoperative", ["P03"], "none",
      "Caution.", "APU", "-", "-", "-", "PRO-ABN-APUF DET FAULT", "FlyByWire native (check)", "Low")

# --- indicating / recording (ATA 31)
fault("DMC", "31 Indicating", "DMC failure", "EIS DMC 1(2)(3) FAULT", "One DMC failed", ["P06", "S3", "P10"], "none",
      "Switch EIS DMC to 3 (or as needed); displays fed by the failed DMC show INVALID DATA until switched.", "-", "-", "Affected screens blank/invalid", "-",
      "PRO-ABN-EIS DMC FAULT", "Check (DMC switching in trainer)")
fault("SDFAIL", "31 Indicating", "Lower ECAM display unit failure", "QRH Display Unit Failure", "SD display unit fails", ["P06", "S3", "P10"], "none",
      "SD page can be shown on the upper ECAM by pressing and holding the page key; ECAM/ND XFR to put it on an ND.", "-", "-", "SD lost", "-",
      "QRH display unit failure; DSC-31-05", "Check")
fault("SDAC", "31 Indicating", "SDAC fault", "FWS SDAC 1(2) FAULT / SDAC 1+2 FAULT", "One or both SDACs failed", ["P06", "P10"], "none",
      "One: no effect. Both: SD system values lost (amber XX) except engine values from FADEC.", "-", "-", "SD system values XX (both SDACs)", "-",
      "PRO-ABN-FWS SDAC FAULT", "Not built")
fault("FWC", "31 Indicating", "FWC fault", "FWS FWC 1(2) FAULT / FWC 1+2 FAULT", "One or both FWCs failed", ["P06", "P10"], "none",
      "One: no effect. Both: no warnings or memos on E/WD, no automatic page calling.", "-", "-", "Alerts and auto pages lost", "-", "PRO-ABN-FWS FWC FAULT", "Not built")
fault("DFDR", "31 Recording", "Recorder fault", "RECORDER DFDR FAULT / SYS FAULT", "Recorder or acquisition failed", ["P06", "P10"], "none",
      "Caution; status only.", "STATUS", "-", "-", "-", "PRO-ABN-RECORDER", "Not built", "Low")

# --- doors, brakes, config (ATA 52, 32, 22/27)
fault("CARGODOOR", "52 Doors / 29 Hydraulic", "Cargo door operated just before last engine start", "HYD PTU FAULT (if within 40 s)",
      "Cargo door moved less than 40 s before the last engine start", ["P08"], "none", "PTU FAULT caution; clears.", "HYD", "-", "-", "Yellow elec pump ran for the doors",
      "PRO-NOR-SOP-08 note", "FlyByWire native (check)", "Medium")
fault("DOOROPEN", "52 Doors", "Cabin or cargo door open during start", "DOOR ... (ON GROUND) caution", "Door not closed", ["P06", "P07", "P10"], "none",
      "Caution; DOOR/OXY page.", "DOOR/OXY", "Door amber", "-", "-", "PRO-ABN-DOOR (ON GROUND)", "FlyByWire native (check)", "Low")
fault("PARKBRK", "32 Landing gear", "Park brake off at start (engine 1 first, low accumulator)", "BRAKES PARK BRK ... / check ACCU PRESS",
      "Engine 1 started first without yellow pressure: brake accumulator only", ["P05", "S1"], "none",
      "Check brake accumulator pressure before starting engine 1 first (standard order is engine 2 first).", "WHEEL", "Accumulator pressure", "-", "Yellow system powers the park brake",
      "PRO-NOR-SUP-ENG external pneumatic start note", "FlyByWire native (check)", "Medium")
fault("CONFIGTO", "22/27/32 Config", "Take-off config warning on TOGA/FLX", "CONFIG PARK BRK ON / SLATS(FLAPS) NOT IN T.O / PITCH TRIM / RUD TRIM / SPD BRK / ENG THR LEVERS NOT SET",
      "Levers set to FLX/MCT or TOGA on ground with a configuration error", ["P11"], "none",
      "Red or amber CONFIG warning with chime when take-off power is set; parked aircraft keeps park brake ON so CONFIG PARK BRK ON is expected.",
      "WHEEL", "-", "-", "Thrust changes in a parked aircraft", "PRO-ABN-CONFIG; PRO-ABN-ENG THR LEVERS NOT SET", "FlyByWire native (check)")
fault("ICEENG", "30 Ice protection", "Engine anti-ice valve fault", "ANTI ICE ENG x VALVE OPEN / CLSD", "Valve disagrees with selection", ["P10", "P11"], "each",
      "Valve stuck open lowers thrust limits and raises EGT; stuck closed no protection.", "BLEED", "-", "-", "Thrust limits", "PRO-ABN-A-ICE ENG VALVE", "Not built", "Low")
fault("CB", "24 Electrical", "Circuit breaker tripped", "C/B TRIPPED", "Monitored C/B tripped", ["P05", "P10"], "none",
      "Check which system is lost.", "-", "-", "-", "-", "PRO-ABN-C/B TRIPPED", "Not built", "Low")
fault("VENT", "21 Ventilation", "Avionics ventilation fault", "VENT AVNCS SYS / BLOWER / EXTRACT FAULT", "Ventilation failed", ["P02", "P10"], "none",
      "Caution; on ground may need configuration change.", "-", "-", "-", "-", "PRO-ABN-VENT", "Not built", "Low")

FAULT_BY_KEY = {f["key"]: f for f in F}
