# A320 Trainer: feature list

Detailed list of what the trainer simulates, how deep each simulation goes, and how far each can be trusted. Status as of 14 December 2026, updated for the work installed up to 26 December 2026.

**Scope:** a parked A320neo (LEAP-1A engines) on a stand. Systems, engine start and stop, and thrust lever changes are simulated. Flight, autopilot and flight controls are not.

---

## 1. How to read the ratings

**Depth** says how far a feature goes.

| Level | Meaning |
|---|---|
| L1 | Controls and indications only: the switch or display exists and responds |
| L2 | Logic: the system reacts correctly to switches and to other systems |
| L3 | Dynamics and protections: values change over time, limits and automatic protections act |
| L4 | Faults and failures: failures can be injected and the system and warnings respond |

**Accuracy** says what the behaviour rests on.

| Grade | Meaning |
|---|---|
| **Verified** | Set from the FCOM or the LEAP-1A references and checked by this project's tests |
| **Inherited** | FlyByWire's own logic running unchanged. As accurate as FlyByWire's model; spot-checked here, not independently verified |
| **Provisional** | A trainer estimate where no source was available. Flagged in the [parameter register](Engine_Parameter_Register.md) |
| **Stand-in** | A deliberate simplification that replaces something not simulated |
| **Not built** | Not present |

---

## 2. At a glance, by ATA chapter

| ATA | System | Depth | Accuracy | Notes |
|---|---|---|---|---|
| 21 | Air conditioning and pressurisation | L2 | Inherited | Pack valves tied to engine start (verified sequence) |
| 22 | Auto flight | L1 | Stand-in | Flight control unit panel only. FMGS parked |
| 24 | Electrical power | L4 | Inherited, with verified supply rules | Independent battery model; failures injectable |
| 24 | Circuit breakers, overhead panel 49VU (**our addition**) | L4 for 58 breakers, L1 for the rest | Mixed: 20 of 114 entries provisional | Pull, push, trip; effects on the systems; ECAM alert |
| 26 | Fire protection | L3 to L4 | Inherited | Loops, engine and APU fire, test, FADEC cut-off |
| 27 | Flight controls | L2 | Stand-in | Sidesticks, pedals and surfaces on the ground; no flight laws |
| 28 | Fuel | L2 to L3 | Inherited | Engine feed from own wing tank; pump and crossfeed gating not built |
| 29 | Hydraulics | L3 to L4 | Inherited | PTU logic, reservoir and pump failures |
| 30 | Ice and rain protection | L1 to L2 | Stand-in | Wipers and rain on windows; engine anti-ice effects not built |
| 31 | Indicating and recording | L3 to L4 | Verified | ECAM, FWC tests, CFDS ground scan, alert levels |
| 32 | Landing gear and brakes | L1 to L2 | Inherited | WHEEL page, brake accumulator failure; no gear motion |
| 33 | Lights | L3 | Stand-in (visual) | Cockpit and exterior lighting |
| 34 | Navigation | L2 | Mixed | ADIRS alignment verified; navigation data and radio are stand-ins |
| 36 | Pneumatic | L3 to L4 | Inherited, with trainer start-air logic | Starter air, bleed, low start air |
| 46 | Information systems (EFB) | L2 | Stand-in | Own EFB: SimBrief plan, OFP briefing, cabin, checklists with auto-fill, COM1 tile |
| 49 | Auxiliary power unit | L3 | Inherited | Start, bleed, generator |
| 52 | Doors | L1 | Inherited | DOOR/OXY page |
| 56 | Windows | L2 to L3 | Provisional geometry, FCOM logic | Openable sliding windows, both sides |
| 71 to 80 | Powerplant (LEAP-1A) | L3 to L4 | Verified and provisional (see section 4) | Start, run, shutdown, thrust, reverse, oil |

Chapters not listed (for example communications and oxygen) are present only where FlyByWire's cockpit data provides them. They have not been tested in this project.

---

## 3. Systems in detail

### ATA 24: Electrical power (L4)
- FlyByWire's electrical network runs as is: external power, APU generator, two engine generators, transformer rectifiers, buses and the static inverter, with their priorities.
- On the ground, below 50 knots on batteries only, the AC ESS bus is shed, so every display stays off. (**Verified**, FCOM DSC-24-10.)
- Independent battery model beside FlyByWire's: 23 Ah, healthy above 25.5 V, charge current below 60 A and falling, below 4 A at end of charge. (**Verified** from the FCOM, DSC-24.) Internal resistance, charge curve, surface charge, parked drain and gate voltages are **Provisional**.
- Failures that can be injected: each generator, APU generator, transformer rectifiers, AC and DC buses, static inverter.
- Engine generators run only while their engine runs. The APU needs both batteries for its start (FlyByWire wiring).
- IDG temperature uses an adjusted FlyByWire factor, about 90 degrees C at idle and 128 degrees C at climb thrust. **Provisional.**

### ATA 24: Circuit breakers, overhead panel 49VU (our addition)
FlyByWire's pinned version has one working breaker here (E12) and the ECAM logic that watches the panel. The other 113 breakers and all links to the systems are this project's work.
- All 114 breakers can be pulled, pushed and tripped. A breaker with a short left in place pops out again.
- 58 change a system or a screen. 52 move and are watched, but feed nothing the trainer simulates. 4 (B13, F08, H12, H13) have no label and no source.
- A green breaker out for more than one minute on the ground gives C/B TRIPPED ON OVHD PNL (FlyByWire's logic, **Inherited**). Black ones give no message.
- Each breaker is listed with its supply, rating and sources in [`breakers.json`](../source/a320_bridge/breakers.json). 20 entries carry a **Provisional** mark.
- The instructor panel trips a chosen breaker or a random one.
- **Not built:** the rear panels (121VU, 122VU); alerts for ADR 1, DMC 1, an EIU or one SFCC 1 channel, which FlyByWire's warning computer does not have.

### ATA 26: Fire protection (L3 to L4)
- Detection loops A and B for each engine and the APU, with fire and loop failure injection (**Inherited**).
- The engine fire pushbutton cuts FADEC supply and stops combustion at once. (**Verified**.)
- APU fire test shows the level 3 warning.
- Fire cases are only partly exercised by the scenario catalogue (see section 6).

### ATA 28: Fuel (L2 to L3)
- FlyByWire's fuel system with pumps and valves, and the FUEL page including LP valve position in percent.
- Each engine feeds from its own wing tank. Fuel flow and fuel used are tracked per engine; fuel used resets at the next ground start (**Verified**, FCOM DSC-70-90-40).
- Centre tank pumps run for 2 minutes after each start (AUTO).
- **Not built:** fuel pump and crossfeed gating of the engine feed.

### ATA 29: Hydraulics (L3 to L4)
- Green, Blue and Yellow systems, engine-driven and electric pumps, PTU (**Inherited**).
- PTU is inhibited on the first engine start and runs on the second (**Verified**, FCOM DSC-29-20).
- Engine 1 drives the Green pump and engine 2 the Yellow pump; they drop off at shutdown.
- Failures that can be injected: reservoir leaks, reservoir air leaks, engine pump overheat, electric pump overheat, brake accumulator gas leak.

### ATA 31: Indicating and recording (L3 to L4)
- **Upper ECAM (E/WD):** engine gauges, fuel on board, flaps, warnings with actions, memos. **Lower ECAM (SD):** ENG, BLEED, PRESS, ELEC, HYD, FUEL, APU, COND, DOOR, WHEEL, F/CTL, STS pages, with automatic page changes.
- Alert levels follow the FCOM: level 3 (red, repetitive chime, MASTER WARN), level 2 (amber, single chime), level 1 (amber, no sound), memo.
- **Flight warning computers:** a 50-second power-up test after a supply break of more than 1 second on the ground (**Verified**, FCOM PRO-ABN-RESET). Faults can be injected into the computers, the system data acquisition concentrators and the ECAM control panel.
- **CFDS ground scanning** through the MCDU menus (**Verified**, FCOM DSC-45-20), with FWC, SDAC and ECP results.
- **Sound and lights check:** a trainer aid that plays every chime, alert and voice, then lights the annunciators.
- Limits: which computer lights which half of each master light follows community references; "NO RESPONSE" on the MCDU and the listing of failed units are the trainer's own choices.

### ATA 33: Lights (L3, visual)
- Cockpit: dome, flood, integral, reading, pedestal and footwell lamps, and display glow, with shadows and reflections.
- Exterior: nose taxi and take-off, runway turn-off, landing, wing, beacon and strobe switches light the apron and the rain.
- Display glass carries dust, smudges and reflections. Cold and dark, printed legends stay readable while warning legends stay faint until lit.
- This is visual fidelity, not a systems model.

### ATA 34: Navigation (L2)
- **ADIRS alignment:** 10 minutes from cold, and fast alignment in 30 seconds by cycling the IRs through OFF to NAV within 5 seconds (**Verified**, FCOM). Training speeds with the **T** key.
- **SimBrief import** moves the aircraft to the plan's departure airport with its weather.
- **Navigation data:** free data, partly old (fixes, airways and ILS dated 2013). Published SIDs and STARs exist only for procedures named in the imported plan; other approaches are straight-in. **Stand-in.**
- **Radio stand-in:** a VOR or NDB is received when tuned, powered and within line-of-sight reach (NDB 60 NM). A localiser is received within 25 NM and 35 degrees of the front course. No glide path on the ground. **Stand-in.**
- ND modes ROSE ILS, VOR, NAV, ARC and PLAN with range and symbol selectors. Automatic and manual tuning. The captain's ROSE ILS page shows ILS 2, as on the aircraft.
- **PFD and ND pictures** are this project's own drawing on FlyByWire's logic. Symbols and colours follow the FCOM (DSC-31-40, DSC-31-45, DSC-22_30-100, DSC-34-SURV); exact shades and line weights are judged from cockpit photographs (**Provisional**). In-flight states are drawn and tested but do not occur while parked.
- **Terrain on the ND:** real elevation data coloured relative to the aircraft. Dark within 400 ft of the nearest airport's elevation (**Provisional**).
- **Weather radar and TCAS traffic:** the rain follows the weather chosen in the menu; rain and aircraft are invented (**Stand-in**). The tilt and gain knobs do not turn.

### ATA 36: Pneumatic (L3 to L4)
- FlyByWire's bleed system with engine bleed, APU bleed and cross-bleed (**Inherited**).
- Pack valves close at ENG MODE IGN/START and reopen after 30 seconds if no ENG MASTER goes on, and 30 seconds after the second engine passes 50% N2.
- **Low start air** (trainer logic): start valve open and no duct pressure for 3 seconds below 50% N2 gives "BLEED AIR SUPPLY...CHECK" and stops the automatic start. The 3 seconds and the 40% self-sustaining speed are **Provisional**.
- **Ground air cart:** FlyByWire models the cart (50 psi, 165 degrees C into the pneumatic network) and it has been tested in scenarios (see section 6). The app has **no control for it yet**.
- A known deviation: the packs reopen with no 30-second delay after the second engine start, because FlyByWire's pack controller has none (the FCOM states 30 seconds on the ground). Open.

### ATA 49: APU (L3)
- FlyByWire's APU: master, start, availability, bleed and generator. The APU page appears by itself and disappears 10 seconds after APU N passes 95%.

### ATA 46: Information systems, the EFB (L2, stand-in)
A hand-written EFB replaces FlyByWire's EFB pages in the app (FlyByWire's originals stay available beside it). Source: [`source/instruments/efb`](../source/instruments/efb).
- **SimBrief plan pull:** fetches the pilot's latest plan live from SimBrief's public fetcher, with no key. The Pilot ID is exactly 6 digits. The plan drives the Overview, the OFP briefing and the departure set-up (position, heading, wind, temperature, QNH, sky and rain). Pounds are converted to kilograms; a plan for another aircraft type imports with a note.
- **Briefing:** the OFP in a LIDO-style layout with 12 sections (header, planned fuel, alternate, routing, impacts, times, weights, navlog, winds, ATC flight plan, weather, NOTAMs).
- **Cabin:** seat map for one class (174 seats) or two (168), with passenger count from the plan. Display only.
- **Checklists:** three lists. With "Auto-fill from cockpit" on, items tick themselves from live cockpit state (batteries, external power, ADIRS, parking brake, signs, beacon, thrust levers, transponder) and carry a "From cockpit" chip. Fuel quantity, take-off data, baro and doors stay manual.
- **Control Centre and menu bar:** a COM1 tile (large active frequency, small standby, swap writes both), display and sound sliders, Focus and Do Not Disturb.
- **Screen:** simulated brightness from 100 to 3,200 nits (gains on the 3D glass, not hardware nits), four glass-smudge levels, accent colours, surface tints.
- **Touch response:** median 41 ms from finger-up to the first changed frame, measured on the display helper.
- **Accuracy:** a stand-in for the real aircraft's EFB. Checklist items are placeholders until checked against the FCOM. The OFP's weather and NOTAMs come from the imported plan; sample plans (TRN101, TRN102) are invented and labelled.
- **Not yet verified in the live sim:** external power, ADIRS, signs, beacon and transponder auto-fill rules (checked against the bridge, not clicked), the Control Centre sliders, the large-window frame rate.

### ATA 56: Windows (L2 to L3)
Both flight deck sliding windows open and close in two steps each way, as in the FCOM (DSC-56-30).
- Click the handle: it tilts back and the window draws straight in (12.5 cm in 0.45 s). Slide it aft with a click, or by dragging or scrolling the pull bar.
- Past one third open, the locking pin blocks closing; move the pin aft first. To shut: slide forward, then click the handle to push it home and lock. A red mark shows whenever it is unlocked.
- Rain on the pane moves with the window, the outside sound opens up, and reflections are retaken.
- Sound: 20 separate roller clicks placed along the track, plus pin, lock, unlock and stop sounds, generated from the timing and loudness of two reference videos (no audio copied).
- **Provisional:** travel, path, handle angle, part sizes and colours are fitted to the 3D model and the videos. Where a video disagrees with the FCOM (the direction to move the locking lever), the FCOM is followed.
- **Checked on the Mac:** every step, pin hold and release, lock, handle and bar drags, reset, both sides, 60 fps. **Not checked:** the sound by ear, rain on the pane by eye.
- The window models and textures come from FlyByWire's cockpit model, so they are not stored here.

### Other chapters
- **ATA 22:** the flight control unit panel is a stand-in that drives window, button-light and data words. FMGS work and the MCDU close-up are parked by decision.
- **ATA 27:** sidesticks, rudder pedals, toe brakes and nosewheel handwheels move by hand and spring back. With hydraulic pressure the surfaces follow and the F/CTL page shows them, so the flight control check can be practised; the PFD shows the stick cross from the first engine start (FCOM DSC-31-40). DUAL INPUT and stick priority work. Simple stand-ins replace the ELAC and SEC laws; spoiler 1 angle, light flash rate and stick spring are **Provisional**.
- **ATA 30:** wiper selectors (OFF, SLOW, FAST) need electrical power; a blade finishes its stroke and parks, and stops where it is if power is lost. Wiper timings are trainer estimates. No rain repellent, windshield heat or fog model.
- **ATA 32:** WHEEL page and brake accumulator failure. Gear does not move.
- **ATA 52:** the DOOR/OXY page, with doors closed at before-start.

---

## 4. Powerplant in detail (ATA 71 to 80, LEAP-1A)

The engine model is the project's deepest work. Both engines carry N1, N2, EGT, fuel flow, fuel used, oil pressure, oil temperature, oil quantity and vibration, with controller phases Off, Motoring, Start, Light, Accel, Run, Abort and Coast.

| ATA | Chapter | What is simulated | Depth | Accuracy |
|---|---|---|---|---|
| 71 | Powerplant | Engine state per engine, FADEC supply rules, instructor faults | L4 | Verified |
| 72 | Engine | N2 and N1 spool dynamics, EGT, run-down with residual heat | L3 | FlyByWire curves; spool rates **Provisional** |
| 73 | Fuel and control | FADEC powered by aircraft supply, or self-powered above 8% N2 and for 5 minutes after shutdown begins; fuel on at 0.37 of idle N2; fuel flow and fuel used | L3 | Verified |
| 74 | Ignition | One igniter on automatic start (alternating between starts), both on manual start; ignition at 16% N2 | L3 | Verified |
| 75 | Air | Starter air from the aircraft pneumatics; engine bleed | L3 | Inherited. Engine anti-ice effects **not built** |
| 76 | Engine controls | ENG MASTER, ENG MODE, thrust levers through every detent; lever keys F4 to F7 | L3 | Verified |
| 77 | Indicating | N1, N2, EGT, fuel flow, oil, vibration on the ENG page; rating, N1 limit, lever N1 and REV on the E/WD | L3 | Verified; vibration **Provisional** |
| 78 | Exhaust and reverse | Reverse idle and maximum reverse; FlyByWire's reverser hydraulics move the sleeves | L3 | Provisional thresholds |
| 79 | Oil | Pressure curve, temperature rise, quantity with gulp and drain-back | L3 | Pressure and gulp curve from FlyByWire; consumption from FCOM; times **Provisional** |
| 80 | Starting | Automatic and manual start, dry and wet crank, protections, restart | L4 | Verified rules; timings **Provisional** |

### Start and shutdown
- **Automatic start:** thermal motoring on a warm core (dry crank to about 30% N2, up to 60 seconds), ignition at 16% N2, fuel at 0.37 of idle N2, starter cut-out at 50% N2, then idle. (**Verified**, FCOM DSC-70-80-40.)
- **Manual start:** MAN START with ENG MASTER lighting both igniters; dry and wet crank limited to about 30% N2.
- **Protections:** no light-up within 18 seconds of ignition (FCOM), hot start above 750 degrees C (LEAP-1A training manual), hung start, no start air, thrust lever not at idle. One automatic restart after a failed ignition, with a dry crank in between.
- **Shutdown:** run-down with residual heat. The fire pushbutton stops combustion at once.
- **Resources:** starter air from the aircraft pneumatics, fuel from the engine's own wing tank, generator and hydraulic pump driven by the running engine.

### Thrust and reverse
- Thrust limits (TO, GA, CLB, MCT, FLEX with pack and anti-ice corrections) ported from FlyByWire. FLEX comes from the temperature entered on the MCDU.
- Lever to N1 through every detent: 0 idle, 25 CLB, 35 FLX/MCT, 45 TOGA, -6 reverse idle, -20 maximum reverse.
- Gate figures: idle 19.7% N1 (about 2,360 lbf), CL 82.9, FLX 55 79.5, TOGA 84.0 (about 26,230 lbf), maximum reverse 68.1. N1 is capped at 101%.
- Thrust is a **static magnitude** at Mach 0. Nothing moves; autothrust is not modelled.
- Reverse idle protection thresholds come from FCOM text for older engines and are **Provisional** for the LEAP-1A.

### Known indication defect
- **AVAIL after start:** the AVAIL indication on the E/WD does not appear in the installed build. FlyByWire's rule never fires because the trainer sets the engine state to 1 when the start valve closes. A fix is written and tested (the bridge publishes a 10-second ground AVAIL after a successful start, per FCOM DSC-70-90-40) but is **not installed yet**.

### ECAM messages and instructor faults
- Built: ENG 1(2) START FAULT, with AUTO CRANK IN PROGRESS, NEW START IN PROGRESS, ENG MASTER OFF, THR LEVER IDLE and MAN START OFF; red ENG 1(2) OIL LO PR below 13 psi on a running engine; BLEED AIR SUPPLY...CHECK. Each comes with its chime, master light and ENG page.
- Instructor faults on the instructor panel (**I**): no light-up, hot start, hung start, low oil pressure, and FlyByWire failure injection for electrical, hydraulic and fire cases.
- **Not built:** ENG START VALVE FAULT, ENG STALL, EGT OVERLIMIT, starter time exceeded, ONE TLA FAULT, reverser faults, FADEC channel faults.

---

## 5. Level of accuracy

### Engine parameters by source
The engine model holds 54 parameters, each listed with unit, source and reference in the [parameter register](Engine_Parameter_Register.md).

| Source | Parameters | Share |
|---|---|---|
| FlyByWire engine code | 21 | 39% |
| FCOM | 8 | 15% |
| LEAP-1A training manual | 2 | 4% |
| **Provisional (trainer estimate)** | **23** | **43%** |

So 57% of the engine figures trace to a published source and 43% are estimates. Provisional items include light-up delay, starter drive curve, hung-start time, abort crank time, spool acceleration, thrust scaling with air pressure, reverser thresholds, windmill behaviour, oil temperature rise, oil gulp and drain-back times, and vibration level.

### Reference quality
- The FCOM available is the GLG edition for CFM56-5B engines (October 2017). Engine figures that exist only there are marked as older-engine text.
- The LEAP-1A manual is read from a low-resolution scan (ATA 72 page 4: 750 degrees C start limit, 101% N1 redline). FlyByWire's EGT display agrees with the 750 degrees C value.
- Engine thrust uses FlyByWire's static table, which is flight simulator data, not CFM data. The rated thrust of this airframe is unverified.
- Effectivity (dash number, serial number, modification status, FADEC software) is not stated in the reference, so all engine behaviour is unverified for any particular aircraft.

### Where accuracy is deliberately limited
- Engines, flight, autopilot and flight computers are not simulated, so thrust limit, flight control positions and engine oil quantity can be blank or approximate in some views.
- Warnings follow FlyByWire's logic only, and some sounds are missing.
- Navigation data is free, partly old, and procedures are limited (see ATA 34).
- Not a certified training device. The power-up guide is a practice list, not an approved procedure.

---

## 6. Verification record

| Check | Result |
|---|---|
| Rust unit tests (bridge) | 77 passing at the last run, 17 of them for the circuit breakers: row by row, in combination, and each breaker pulled with the engines running |
| Scenario catalogue | 3,028 scenarios: start sequence, every lower ECAM page at every step, single and combined conditions, thrust lever grid, cross-system pairs |
| **P1**, Group A (normal start runs) | 192 run: all PASS or PASS with note. 80 ground-air-cart rows: 51 PASS, 29 PASS with note |
| **P1**, Group B (every lower ECAM page at every start step) | 264 run: all PASS except the F/CTL page (surface positions showed XX then; they have been added since and the rows have not been run again) |
| **P2**, Groups C to F | 2,142 rows: 619 PASS and 112 PASS with note, 0 FAIL, 1,411 not built (no failure injection path for the case), 0 not available. Ground-air-cart conditions: 416 rows, of which 180 can be built (140 PASS, 40 PASS with note, 0 FAIL) and 236 have no injection path |
| **P3**, Groups G to I | Parked |

Defects found by the catalogue and fixed: manual start now shows ENG START FAULT without stopping the start; low start air is detected; oil quantity dynamics, vibration variation, fuel used reset, PTU engine-master signal, FADEC supply after shutdown, and IDG temperature were corrected.

P1 open checks (FOB and fuel used, PTU, bleed, generator hand-over, starter inlet, NAC TEMP, CONFIG) were closed with no defect except the AVAIL indication above. The NAC TEMP advisory is not built.

Findings that are not defects: the APU needs both batteries for its start (FlyByWire wiring); FLX/MCT equals TOGA when no FLEX temperature is entered.

The runner is `a320_bridge --scenario <file.json>`, and the test groups are in [`source/tools/start_qa`](../source/tools/start_qa). Per-row results are held in the scenario catalogue sheet.

---

## 7. Beyond systems

These raise realism but are not systems accuracy.

| Area | Features |
|---|---|
| Graphics | Time of day, golden hour to night; sun and sky through the windows; shadows and reflections; smart upscaling toward 49.95 fps; sharp display layer |
| Weather | Clear to overcast and three rain strengths; drops that land, grow, merge and run on six windows, each bending the view; wipers that move the water; rain on the apron; light through wet glass |
| Sound | Per-source positional sound (engines on the wings, APU at the tail, avionics fans below the floor, warnings at the glareshield); 5.1 and 7.1 with a filtered subwoofer and a speaker check; a headphone mode built on measured head responses; apron ambience with ground power unit, taxiing aircraft, tug and airframe sounds |
| Scenery | Ljubljana laid out from OpenStreetMap, with heights and fronts judged from photographs; jetways at stands 3 to 6; reflections in glass and puddles; the Alps from elevation data |
| Cabin parts | Captain's tray table, sun visors and side window blinds move; fine surface detail up close |
| Handling | Ten view keys with smooth moves; arrow-key walking inside the flight deck; mouse, scroll and drag on every control |

---

## 8. Not built, in one place

- Flight, autopilot, autothrust and flight control laws (ATA 22, 27)
- The first officer's tray table
- An app control for the ground air cart (the cart itself is modelled by FlyByWire); fuel pump and crossfeed gating of the engine feed
- Failure injection paths for compressor stall, stuck start valve, igniter and fuel metering faults, FADEC faults, engine fire cases, high vibration, tailpipe fire, fuel leak, EIU, vane faults, PTU, packs and DMC (these account for the 1,411 rows not built). Since 25 December the supplies of the EIUs, FADEC channel A and DMC 1 can be cut at the breaker panel; the rows have not been run again
- Engine anti-ice effects; FADEC channel faults; reverser faults
- ENG START VALVE FAULT, ENG STALL, EGT OVERLIMIT, starter time exceeded, ONE TLA FAULT
- Radar tilt and gain; the PFD and ND overheat picture; Navigraph account linking
- FMGS depth and the MCDU close-up view (parked by decision)
- Left and right engine sounds are not panned
- Configuration record and recording layer
