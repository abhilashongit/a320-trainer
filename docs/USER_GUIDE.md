# A320 Trainer: user guide

A pre-flight trainer built on FlyByWire's open-source A32NX, parked on a stand at Ljubljana Jože Pučnik Airport.

## Start
Open **A320 Trainer** in this folder. (`zsh setup.sh` is only needed to set it up again.)

## Controls (trackpad or mouse)
| To | Do |
|---|---|
| Press a button | Click. Hold as long as the real one needs (APU START: about a second) |
| Move a switch or knob | Click its upper/right or lower/left half, scroll, or drag |
| FCU knobs | Click to push, right-click (two fingers) to pull, scroll to turn |
| Levers | Drag up or down, or scroll |
| Both thrust levers | **F4** up, **F5** down |
| One thrust lever | **F6** engine 1, **F7** engine 2; add Shift to go down |
| Thrust detents | They click and hold. Press the key again, or push a few notches further when dragging, to leave one |
| Guards | Click to open or close. A guarded fire button: first click lifts the guard |
| Look around / zoom | Drag empty space, or Option + arrow keys / scroll or pinch |
| Move about the flight deck | Arrow keys: forward, back, left, right. Shift + ↑ or ↓: raise or lower your head |

| Key | View | Key | Does |
|---|---|---|---|
| 1 | Captain's seat (the app opens here) | L | Time: day, golden hour, dusk, night |
| 2 | First officer's seat | W | Weather: clear to overcast, then three strengths of rain |
| 3 | Overhead panel | H | Power-up guide |
| 4 | Captain PFD and ND | Q | Graphics quality |
| 5 | First officer PFD and ND | M | Sound |
| 6 | Flight control unit (middle) | T | ADIRS alignment speed |
| 7 | ECAM displays | I | Instructor panel |
| 8 | Lower central console, with both MCDUs | R R | Back to cold and dark |
| 9 | EFB, captain | F1 | Help |
| 0 | EFB, first officer | | |

Moves between views take under 0.6 s on a smooth curve. Drag, zoom or walk at any moment to take over; a
view key brings you back. Your head stops at panels and seats, and stays inside the flight deck.

## Main menu
- The menu opens at start. Press **Esc** in the flight deck to come back to it; the trainer takes no keys or clicks while it is open.
- **Flight setup:** weather, time of day, seat and ADIRS alignment speed. **Graphics:** Low, Medium or High, upscaling, sharp screens, frame counter and window mode. **Controls:** click an action, then press the key you would like; a key that is already used swaps places. **Sound:** overall, flight deck and apron levels, and mute.
- **Practice:** free practice, the power-up guide, the instructor panel and hover hints, and the guided procedure below.
- Choices are remembered between sessions. Powered, Ready to start and Engines running states and start scenarios are not built yet.

## Guided procedure
Practice, then Guided procedure. A 36-step lesson from cold and dark to the After Start checklist. A small card gives each step with the reason for it; the control to use glows on the model and the view turns to it. Steps tick only when the aircraft agrees. The "Insights from commanders" notes are the trainer's own writing from the FCOM and training material. It is a condensed practice lesson, not the full SOP; use the FCOM for real procedures.

## Flight plan from SimBrief
1. Batteries on, then external power.
2. Press **9** (or **0**), tap the tablet to wake it, then **Import SimBrief Data**.
   Or on an MCDU: MCDU MENU → **1L** FMGC → **INIT** → **INIT REQUEST** (2R).
3. The aircraft moves to the plan's departure airport, with its weather. The gate scenery stays the same.
4. Choose runway and SID yourself: **F-PLN** → key beside the departure airport → **DEPARTURE**.

Your pilot ID is filled in. To change it: tablet → Settings → 3rd Party Options → Override SimBrief User ID.
Click a box on the tablet to type; Esc or Return finishes.
A plan for another aircraft type loads with a note: use its route only, not its weights or fuel.
The app contacts simbrief.com only when you import.

## Flight management (FMGS) and MCDUs
- One flight management system, two independent MCDUs, each with its own page and scratchpad.
- A message on the bottom line is removed with **CLR** before the next line-key entry.
- Click the MCDU keys. Start from MCDU MENU → FMGC, then INIT, F-PLN, RAD NAV, PERF.
- Align the ADIRS (three selectors to NAV; 10 minutes from cold, as in the FCOM; **T** gives quicker training times).
- Fast alignment (30 s): once aligned, set the three IRs OFF, then back to NAV within 5 seconds.

## Navigation display
- On the FCU: mode (ROSE ILS, VOR, NAV, ARC, PLAN), range, ADF/VOR selectors, **CSTR, WPT, VOR.D, NDB, ARPT**, **LS**.
- The system tunes beacons by itself. To tune by hand: **RAD NAV** page. A "TUNE ... " message means
  it would have chosen a different beacon.
- The captain's ROSE ILS page shows ILS 2, as on the aircraft.
- **Weather radar**: SYS switch to 1 (or 2) and mode **WX**, **WX+T**, **TURB** or **MAP** on the radar panel. The rain is
  invented, but matches the weather chosen in the menu. The tilt and gain knobs do not turn in this cockpit model.
- **Terrain**: press **TERR ON ND** beside the ND. Real elevation data; it takes the place of the radar picture. Red is
  2,000 ft or more above you, yellow is from slightly below you to 2,000 ft above, green is lower.
- **Traffic**: transponder to **AUTO** or **ON**, **ALT RPTG** on, TCAS to **TA** or **TA/RA**, range 40 NM or less. On the
  ground the ND says **TA ONLY**. The aircraft shown are invented, and only those well above the ground appear.
- The PFD and ND knobs beside each pair of screens dim them.
- The displays also know states that only happen in flight. They are drawn and tested, but parked you will not see them.

## Flight warning computer test (BITE)
1. Batteries on, then external power. The two warning computers test themselves for 50 s
   (countdown at the top left; **H** hides or shows it). Fire warnings and master lights work once a computer passes.
2. On either MCDU press: MCDU MENU → **4L** CFDS → **5L** SYSTEM REPORT/TEST → **4R** INST →
   **1L** ECAM-1 → **4L** GROUND SCANNING.
3. Press **I** to fail a computer or pull its breaker, and see what changes.
   To reset: pull, push, wait 50 s.

The real power-up test is silent: the screens show their self-test, and chimes come only from real
faults or crew tests. To hear everything, press **I** → **Sound and lights check → Run check** (a trainer aid, with
electrical power on). It plays each chime, alert and voice in turn, then lights the annunciators.

## Circuit breakers (overhead panel, 49VU)
Press **3** and zoom in on the rear of the overhead panel. Click a breaker to pull it, click again to push it in; a
white band shows when it is out. Point at one to read what it feeds, whether the ECAM watches it, and what you lose.

- **Green caps** are watched: out for more than a minute, the ECAM shows **C/B TRIPPED ON OVHD PNL** (on the ground
  only, phases 1, 2 and 6). CLR removes the line. **Black caps** give no message; you notice only what is missing.
- 58 of the 114 breakers change something here: fuel valves, ignition, engine computers, flight control computers,
  hydraulics, bleed, screens, warning computers, radios, lights. The rest move and are watched, and say
  "Not simulated". Some supplies are marked provisional: no manual at hand confirms them.
- Try: **E05**, and the engine display moves to the lower screen. **E11**, then EIS DMC to CAPT 3. **B08**, then the
  SEC 1 reset. **C12**, and watch blue pressure on the HYD page.
- **I** → *Overhead circuit breakers* trips one you choose or any one at random. With "The short stays" it pops out
  again after you push it in. A real crew resets a tripped breaker in flight only once, and only if the captain
  judges it necessary; on the ground never one of a fuel pump.

## ECAM (upper and lower displays)
- **Upper (E/WD):** engine gauges, fuel on board, flaps, warnings with actions, and memos.
- **Lower (SD):** system pages. Choose them on the ECAM control panel: ENG, BLEED, PRESS, ELEC, HYD,
  FUEL, APU, COND, DOOR, WHEEL, F/CTL, STS. Also CLR, RCL, ALL, T.O CONFIG, EMER CANC.
- The two brightness knobs on that panel dim each display.

| Level | Meaning | You see and hear |
|---|---|---|
| 3 | Act now | Red text, repetitive chime, MASTER WARN |
| 2 | Aware, act | Amber text, single chime, MASTER CAUT |
| 1 | Aware, monitor | Amber text, no sound |
| Memo | Reminder | Green or other colour in the memo area |

Try: hold **APU FIRE TEST** (level 3, APU page), or hold **T.O CONFIG** with flaps up.

## Light and wear
The cockpit opens in golden hour. **L** changes the time of day and **W** the weather. The sky, sun and
apron light the cockpit through its windows. Dome, flood, integral, reading, pedestal and footwell lamps
and the display screens light the surfaces around them, with shadows and reflections. Display glass carries
faint dust, smudges and reflections; panels show grain, scuffs and dust.

- Printed key and panel lettering stays readable with the aircraft cold and dark. Warning and annunciator legends
  stay faint until their lamp lights, as on the aircraft.
- **Q** changes the graphics level. **High** looks best; **Balanced** is smoother, mostly noticeable at night.
- **Smart upscaling** aims at about 50 frames a second: the cockpit is drawn smaller than the window and sharpened
  up, and the size follows how busy the scene and how warm the Mac is. Lights, shadows and reflections stay.
  Plugging in and closing other busy apps helps.
- **Sharp screens:** the displays are drawn a second time at the full window resolution, so their lettering stays
  readable when zoomed out. This costs a few frames a second, more when the screens fill the view. Close up, the
  sunlight edge on the screen glass is not drawn, and screen edges may trail by one frame while the view moves.
- The glow of the displays is drawn after dusk at **High** only.
- By day only the dome and reading lamps cast shadows. After dusk the panel floods and pedestal lamp do too
  (**High**). **Fast** draws no lamp shadows.

## Rain and wipers
- **W** past overcast gives light rain, rain and heavy rain. A SimBrief import brings rain too when the
  departure weather report has it.
- The six windows carry beads in light and medium rain, and flowing streams and large drops in heavy rain. The
  two front panes are swept by the wipers: the swept fan clears, shows a brief smear and fine slanting traces,
  and fills again, with water gathered along its edges. Rain also falls outside, wets the apron and can be heard.
- The wet windows throw faint drop-shaped patterns of the outside light into the cockpit: daylight from above
  by day, the apron floodlights and the beacon after dark. The effect is deliberately subtle.
- Wiper selectors: overhead panel, one each side (**OFF, SLOW, FAST**). They need electrical power.
  Switched off, a blade finishes its stroke and parks; if power is lost, it stops where it is.

## Sound
- Every systems sound comes from its own place: the engines from each wing, the APU from the tail, the avionics
  fans from below the floor, the galley behind the door, the warnings from the glareshield loudspeakers. Turn
  your head and they stay where they are.
- With a surround system the sounds use every speaker the Mac offers (5.1 or 7.1: set the output's speaker layout
  in Audio MIDI Setup). **M** shows the layout in use. With AirPods or other headphones, macOS can add head
  tracking: Control Centre → Sound → Spatialise Stereo, Head Tracked. Dolby Atmos itself is not produced.
- Cold and dark, the flight deck is quiet: the airport's distant rumble through the hull, the ground power unit
  at the nose, an aircraft taxiing by now and then, a tug crossing the apron, and the small ticks and creaks of the
  airframe. Once the avionics fans, the packs and the engines run, they cover it, as on the aircraft.

## Outside lights
Nose taxi and take-off, runway turn-off, landing, wing, beacon and strobe switches light the apron
(and the falling rain). The beacon is not seen as a wash inside the cockpit.

## Sliding windows
- Click a window handle: it tilts back and the window draws straight in. Click again, or click, drag or scroll the pull bar, to slide it aft.
- Past one third open the locking pin holds it. Click the pin to move it aft, then close.
- To shut: slide forward, then click the handle once more to push it home and lock. A red mark shows whenever it is unlocked.
- Rain on the pane, outside sound and reflections follow the window.

## EFB (tablet)
- Press **9** (captain) or **0** (first officer) and tap the tablet to wake it. First start asks for your name and your 6-digit SimBrief Pilot ID.
- **Overview** and **Briefing** show the imported plan; **Refresh plan** fetches the latest one. **Cabin** shows passengers. **Checklists** tick themselves from cockpit state when "Auto-fill from cockpit" is on.
- **Setup**: appearance (Auto, Light, Dark), accent colour, display brightness (100 to 3,200 simulated nits) and glass smudge level.
- The **Control Centre** (top right) has the COM1 radio: tap STBY to swap active and standby.

## Where it differs from the real aircraft
- Engines, flight, autopilot and flight computers are not simulated; simple rules stand in. Because of this,
  thrust limit, flight control positions and engine oil quantity are blank or approximate.
- Warnings follow FlyByWire's logic only. Some sounds are missing.
- Navigation data is free and partly old: fixes, airways and ILS are from 2013 (the data page shows that cycle).
  Published SIDs and STARs exist only for procedures named in your SimBrief plan; other approaches are straight-in.
- Beacon reception is a stand-in (line of sight; no glide path signal on the ground).
- The tablet's weather shows N/A, and Navigraph account linking does not work.
- Ljubljana's terminal and masts are drawn in simple shapes from photos, not surveyed. The passenger bridges are
  a glass jetway model you supplied (textures reduced to 2048/1024 pixels, 2.9 MB from 59 MB); ours at stand 5 and
  the one at stand 4 are docked at the forward left door, level with its sill. The Revolut advertisement on our
  bridge is used with Revolut's permission for this personal trainer; the other bridges carry invented firms.
- Rain is a visual and sound effect: no rain repellent, windshield heat effect, fog bank or standing
  water model, and there is no standby compass light.
- A training model built from the FCOM and public references. The power-up guide is a practice list,
  not an approved procedure.

## Navigraph data later (optional, not yet tried with a real file)
With a Navigraph DFD file (`.s3db`), in Terminal from this folder:

    cp -R app/displays/navdata navdata_free_backup
    .venv/bin/python app/tools/navdata.py --dfd /path/to/file.s3db app/displays/navdata

To go back, copy the backup over `app/displays/navdata`.

## Credits and terms
Aircraft model, systems and displays: FlyByWire Simulations and contributors
(code GPL-3.0; original 3D assets CC BY-NC 4.0; sound project CC BY-NC-SA 4.0;
some material derives from Microsoft Flight Simulator).
Free navigation data: OurAirports (public domain) and FlightGear (GPL).
Keep this non-commercial. `source/` holds the build sources
(flybywiresim/aircraft commit a8682e4). Not a certified training device.
