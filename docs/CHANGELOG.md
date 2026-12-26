# Changelog

Most recent first. Dates are when a change was installed on the development Mac, unless marked otherwise.

## 27 December 2026: night windows, bloom, surface relief; black patches fixed (installed)
- **Black patches fixed:** large black areas could spread over the cockpit after a weather or time change. Area lights corrupted the reflection snapshot, so the dome lamps and screen glows are now wide spot lights.
- **Window reflections** (`mirrors.gd`): at dusk and night the panes mirror the flight deck, with a faint second image from the thick windscreen.
- **Bloom:** lamps and annunciators glow softly after dark.
- **Surface maps:** new relief and roughness for nine large surfaces. They are generated, not stored in the repository: run `source/tools/pbr_rebuild.py app/cockpit <folder>` (needs numpy and OpenCV), then `godot --headless --path app -s ../source/tools/pbr_bake.gd -- <folder>`. Without them the model's own maps are used.
- **Rain at night:** drops catch the apron floodlights.
- **Provisional:** glow strength, relief depth and lamp brightness are set by eye. In daylight the difference in the surfaces is small.

## 26 December 2026: PFD and ND redrawn (installed)
- **PFD and ND** are drawn by our own code (`TrainerDisplays`), with FlyByWire's logic and data underneath. `flight_displays.patch` hands the two screens over to it. New lettering, "Trainer EIS", also used on the ECAM pages; their layouts are unchanged.
- **New on the ND:** terrain from real elevation data (TERR ON ND), a weather radar whose invented rain follows the menu's weather, and invented TCAS traffic.
- **The FCOM is followed where FlyByWire's picture differs:** vertical deviation as a magenta ring, landing elevation as a blue bar, DH flashing for 3 seconds, and added flags such as CHECK ATT, CHECK HDG, V1 INOP, LOC and G/S.
- The PFD brightness knob dims the PFD.
- **Tests:** 95 PFD and 73 ND states checked for words and colours in headless Chrome. Checked in the app on the Mac, including a route typed on the MCDU; the app's self-test ran without script errors.
- **Frame rate:** unchanged, 55 fps before and after (average of four alternating runs, 1440 x 900 window). Full screen on High was not measured.
- **Provisional:** exact colours and line weights, the 400 ft rule that keeps terrain near an airport dark, the red arcs left on the ND after a heading failure, rain strength and spread. TCAS aircraft have been seen in the browser tests only. The FCOM's overheat picture is not drawn.

## 25 December 2026: Ljubljana airport rebuilt (installed)
- **Airport** (`airport.gd`, `airport_shaders.gd`): replaces `ljubljana.gd`. Terminal, tower, stands 3 to 7, roads and markings follow OpenStreetMap; heights and fronts are judged from photographs. New jetway models at stands 3 to 6. Skyline from elevation data. The generator is in `source/tools/airport`.
- **Reflections** in the terminal glass, puddles and raindrops are pictures taken from the flight deck, renewed when the time or weather changes.
- **Rain** (`water.gd`, `rain.gd`): drops land, grow, merge, run and leave trails. The wipers move the water.
- The daytime sun stood in the north and is now in the south. The ground is 3.42 m below the cabin floor, was about 4.3 m.
- **Cost:** frame time at 1440 x 900 rose from 24.5 to 27.4 ms on High, 22.5 to 24.4 on Balanced, 14.3 to 14.7 on Fast.
- **Provisional:** heights, facade detail and vehicle positions are not surveyed; reflections are truest from the seats.

## 25 December 2026: immersion upgrade (installed)
- **Flight controls** (`flight.gd`, `flight_controls.rs`): sidesticks, pedals, toe brakes and handwheels move; surfaces follow and show on F/CTL; stick cross, DUAL INPUT and priority.
- **Sun visors and side window blinds** (`visors.gd`) dim and tint the light. 428 other knobs, buttons and rear breakers move and say that nothing depends on them (`loose.gd`).
- **Sound** (`hearing.gd`, `source/ears`): subwoofer filtered at 120 Hz, tighter surround placement, a speaker check, and a headphone mode from the MIT KEMAR measurements.
- **Surfaces:** fine detail up close, gloss black levers and trim wheels.
- **Fixed:** the pedals rested with the left one pushed forward.
- **Tests:** 82 bridge tests pass, 5 of them new. Surround was measured on a virtual 8-channel output, not heard on real speakers.
- **Provisional:** blind colour, visor swing, spring rates, spoiler 1 angle, priority light flash rate, subwoofer level.

## 25 December 2026: working overhead circuit breakers (installed)
This is the project's own addition. FlyByWire's pinned version has one working breaker on this panel (E12) and the ECAM logic for `C/B TRIPPED ON OVHD PNL`.
- **Panel 49VU:** all 114 breakers can be pulled, pushed and tripped, with motion, sound and a white band when out (`cockpit.gd`, `sound.gd`).
- **Effects:** 58 breakers cut the supply to something the trainer simulates (`breakers.rs`, and `circuit_breakers.patch` for the feeds inside FlyByWire's systems). 52 move but feed nothing that is simulated and say so. 4 have no label and no source.
- **ECAM:** a green breaker out for more than a minute in phases 1, 2 and 6 gives `C/B TRIPPED ON OVHD PNL`; a black one gives no message.
- **Instructor panel:** trip a chosen breaker or a random one, leave a short in place, push all in.
- **Fixed on the way:** FCU channel 1 is supplied by DC ESS; the ram air turbine extends with RAT MAN ON or EMER ELEC MAN ON; the ECAM/ND XFR switch works; pictures move to another screen when one goes dark; the brake pressure gauge needles move; wing tank pumps stop without supply.
- **Tests:** 77 bridge tests pass, 17 of them new. Two of FlyByWire's own 469 aircraft tests fail with the trainer's patches, and they fail without this work too.
- **Provisional:** 20 entries, mostly where the supply could not be confirmed. They are marked `P:` in `breakers.json` and "Provisional" under the pointer.
- **Known gaps:** FlyByWire's warning computer has no alert for the loss of ADR 1, DMC 1, an EIU, or one SFCC 1 channel, so the loss shows without a message. Approach idle and the loss of A/THR after an EIU failure are not modelled. The rear panels are not built.
- Checked on the Mac: breakers move, ECAM alerts and screen transfers work, no measurable frame rate cost. Sound and feel not yet judged.

## 18 December 2026: captain's tray table (installed)
- `trays.gd`: the unit under the captain's screens draws out about 18 cm, then the leaf unfolds toward the pilot. It must be folded before it goes back in. Checked on the Mac at about 60 fps.
- Its sounds are generated for this project. The model is cut from FlyByWire's cockpit and is not stored here. The first officer's tray is not built.

## 18 December 2026: main menu and guided procedure
- **Main menu** (`app/scripts/menu.gd`): shown at start, Esc reopens it from the flight deck. Home, Flight setup (weather, time of day, seat, ADIRS speed), Practice, Graphics (Low, Medium, High, upscaling, sharp screens, fps counter, window mode), Controls, Sound, Help and about. Choices are saved in `user://menu.cfg`. Skipped for `--selftest` and `--soak`. Powered, Ready to start and Engines running aircraft states, and start scenarios, are shown as "soon".
- **Key bindings** (`app/scripts/keys.gd`): the views, thrust, movement and trainer keys can be rebound; a key already in use swaps with the one chosen. Esc, Return, Tab and the modifier keys stay reserved.
- **Guided procedure** (`app/scripts/lesson.gd`, `app/data/lesson/cold_to_after_start.json`): 36 steps from cold and dark to After Start, built from the FCOM standard operating procedures and FlyByWire's normal checklists. It is a condensed lesson, not the full SOP. The "Insights from commanders" notes are written for this trainer from the FCOM and training material; they are not quotations from real commanders. Flaps 1 is a practice setting.
- Changes in `main.gd`, `upscale.gd` and `sharp_screens.gd` to wire the menu in.
- The Inter typeface files (SIL Open Font License 1.1, licence included) are stored with the menu. The card pictures are renders of the cockpit model and are not in the repository; without them the menu shows a plain dark background.
- Not yet verified on the Mac: look and feel over the real cockpit, sound levels, full-screen mode, frame rate, the self-test.

## 14 December 2026: repository brought up to date (release 0.2.0)
- Added the openable sliding windows (`app/scripts/windows.gd`) and their sounds.
- Added the custom EFB source (`source/instruments/efb`).
- Updated the display helper (`screens.swift`) and the cockpit, main, lamps, rain, cabin rain, weather, screens and self-test scripts.
- Updated the feature list, user guide and attribution notice.

## 13 December 2026
### Sliding windows, version 2 (installed)
- Two steps each way, from two reference videos and FCOM DSC-56-30: handle, then slide aft. Pull bar, locking pin held past one third open, red mark when unlocked.
- Version 2 closes the gap beside the window with a post and backing strip, and replaces the sounds with 20 individually placed roller clicks plus pin, lock, unlock and stop sounds.
- Self-test passed on both sides at 60 fps. Sound not yet judged by ear.

### Custom EFB (installed)
- Replaces FlyByWire's EFB pages in the Mac app. SimBrief plan pull with a 6-digit Pilot ID; OFP briefing; cabin; checklists; Control Centre with a COM1 tile.
- **Round 2:** simulated brightness 100 to 3,200 nits, glass smudge levels, colour themes, checklist auto-fill from cockpit state, and faster touch (median 41 ms to the first changed frame, from 103 ms).
- Fixed a black-tablet fault: overwriting the signed display helper in place left a stale code signature and macOS killed it. Install a fresh copy, re-sign, then move it into place.

### Windows port
- A plan was written for a Windows build (rewrite of the display helper, a lighter graphics tier, one installer). Nothing is built. The bridge compiled for 64-bit Windows with no code changes but has not been run there.

## 8 to 9 December 2026: EFB design (prototype)
- Hand-written EFB page, dark and light, two independent tablets, OFP in a LIDO-style layout, cabin seat map, menu bar and Control Centre with a glass look, and a COM1 radio tile that reads and writes the simulator's variables.

## 7 December 2026: start-sequence QA
- P1 open checks closed with no defect except the AVAIL indication (see Known issues).
- Ground air cart tested: P1 80 rows (51 PASS, 29 PASS with note); P2 Group C 416 rows (180 buildable, 140 PASS, 40 PASS with note, 0 FAIL).
- P2 totals: 619 PASS, 112 PASS with note, 0 FAIL, 1,411 not built.

## 5 to 6 December 2026
- LEAP-1A engine systems, thrust model, engine sound, thrust lever keys, sharp screens, start-sequence QA (P1 and P2) with fixes, controls and Ljubljana scenery update, jetway model. Details in [`A320_Engine_Systems_Handoff.md`](A320_Engine_Systems_Handoff.md).

## Known issues
- AVAIL indication after engine start does not appear in the installed build. Fix written and tested, not installed.
- Packs reopen with no 30-second delay after the second engine start (FlyByWire's pack controller has none).
- No app control for the ground air cart yet.
- F/CTL page shows XX for surface positions (flight control computers are not simulated).
- If the app is stopped from outside, `a320_bridge` can keep running and hold port 47320; stop that process before relaunching.
- Before any wider release: licences for the jetway model and the bridge advertisement need review.
