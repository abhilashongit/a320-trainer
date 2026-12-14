# Changelog

Most recent first. Dates are when a change was installed on the development Mac, unless marked otherwise.

## 14 December 2026: repository brought up to date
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
- The SimBrief Pilot ID default is set in `screens.swift`; change it before sharing the project.
- Before any wider release: licences for the jetway model and the bridge advertisement need review.
