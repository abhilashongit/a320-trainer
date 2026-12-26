# Sources

Kept for reference and future builds. The app does not need this folder to run.

- `a320_bridge/`  systems process (Rust). Drop it into a checkout of flybywiresim/aircraft,
  use `workspace-Cargo.toml` as the root Cargo.toml, apply `fbw_patches/trainer.patch`,
  `idg_temperature.patch` and `circuit_breakers.patch`, in this order,
  then `cargo build -p a320_bridge --release`.
  - `src/elec.rs`  independent battery model, runs beside the aircraft systems
  - `src/fwc.rs`   flight warning computers: power-up and in-operation tests, SDAC/ECP faults
  - `src/breakers.rs`, `breakers.json`  the overhead circuit breaker panel and what each breaker feeds; the list is
    written by `tools/breaker_list.py <out.json>` (also copied to `app/data`), the checks are in `breaker_tests.rs`
  - `src/mcdu.rs`  MCDU brightness keys and the FWC ground-scan result
  - `src/sim.rs`   stand-in simulator: moves the aircraft to a plan's departure, drives the EFIS panels
  - `src/engine_model.rs`, `src/thrust.rs`  engines: start and stop, thrust limits, levers, reverse, thrust
  - `src/engines.rs`, `src/check.rs`  engine computer supply; the sound and lights check
- `fbw_patches/`  changes to FlyByWire files (GPLv3). `displays.patch` applies to a clean checkout of the
  TypeScript sources; then copy `new/` over it. `trainer.patch` is for the Rust systems; it includes the
  alignment times of the FCOM (10 min normal, 30 s fast) in `adirs.rs`.
  `flight_displays.patch` goes on last: it hands the PFD and ND over to our own drawing code in
  `new/fbw-a32nx/src/systems/instruments/src/TrainerDisplays`. `glass.ts` is the screen (power, dimming, self-test, signals),
  `pen.ts` the drawing list, `glyphs.ts` the lettering, `pfd/` and `nd/` the two pictures. States that the simulation cannot
  cause are switched with the variables `TRAINER_PFD_STATES` and `TRAINER_ND_STATES` (one bit each, see `shared.ts`).
- `ears/`  the headphone sound add-on (`app/bin/libears.dylib`, `app/data/ears.bin`), built with godot-cpp from the MIT KEMAR
  measurements. `tools/airport/` makes `app/data/airport` (see its README), `tools/detail_tiles.py` the close-up surfaces
  (`app/data/detail`), `tools/geo_read.py` and `tools/visor_cut.py` the list of triangles for the sun visors (`app/data/visor.json`).
- `tools/displays/`  the font (`make_font.py <out.ttf> <glyphs.ts>`), the ND's terrain (`make_terrain.py`), and a quick
  test build. `instruments/test/displays/` sets every state in headless Chrome and checks it (`states_pfd.py`, `states_nd.py`);
  the `.gd.txt` files are the checks that ran in the app.
- `behaviour/`    turns FlyByWire's cockpit behaviour XML into `controls.json`
  (`handmade.py` holds hand-written corrections, e.g. fire panel lamp power).
- `instruments/`  builds FlyByWire's screen code into `app/displays`; `web/shim.js` connects the pages to the
  systems process and to each other. Build: `sh rebuild.sh PFD MCDU ND EFB ...` (the EFB needs its
  stylesheet pass, which the script runs), then `python3 pages.py <out folder>`. `vfs/` holds FlyByWire's
  aircraft configuration files that the EFB reads. `test/` runs the displays in headless Chrome.
- `tools/`        converts the cockpit model/textures, builds the sound set and the navigation database
  (`navdata.py`), and the display helper (`screens.swift`). `magvar_grid.py` makes the magnetic variation grid;
  `placard.py <decal picture> <out.png>` draws the registration plate (`app/data/placard.png`).

## Graphics pass (v1)

In `app/scripts`: `lamps.gd` (cockpit lamps and screen glow), `daylight.gd` (sun and sky through the windows),
`rain.gd` (water on the panes, falling rain, wipers), `exterior.gd` (outside lights on the apron and rain),
`views.gd` (the ten views and their moves). `app/override.cfg` raises the reflection quality without touching
`project.godot`. To save frames, `lamps.gd` draws the screen glow only after dusk at High, and only some lamps
cast shadows, depending on level and time of day. The wiper timings are the trainer's own estimates. `behaviour/compile.py` now reads
`UPDATE_ONCE`, which the two wiper selectors need.

Later additions: `walk.gd` (arrow-key movement with a small collision ball), `upscale.gd` (adjusts the MetalFX
drawing size toward 49.95 frames a second), `cabin_rain.gd` (light through the wet windows onto the cabin), and
`app/tools/raintex.py` (draws `app/data/rain_beads.png` and `rain_flow.png`:
`python3 app/tools/raintex.py app/data`). Cold-and-dark key legends are painted in `cockpit.gd`
(`LEGEND_PAINT`).

## Navigation data

    python3 tools/navdata.py <folder with the downloaded raw files> app/displays/navdata

The magnetic model is added once with `sh tools/magmodel.sh` (downloads `pygeomag`, checked against its
published checksum, into the trainer's `.venv`). The displays carry their own coarse variation grid, so the
aircraft flies without it; it matters when navigation data is imported afresh.

Free data: airports, runways, navaids and frequencies from OurAirports (public domain); fixes, navaids and
airways from FlightGear (GPLv2+, dated 2013). `--dfd <file>` reads a Navigraph DFD database instead; that
path has not been tried against a real Navigraph file. Without the magnetic model it borrows each place's
variation from the database already in the output folder, so import over a copy of the installed one.

Published departures and arrivals exist only for the procedures named in an imported SimBrief plan.
Other approaches are straight-in approaches worked out from the runway data.

`navdata.py` also writes `ils.json` (localiser frequency, position and course per runway), which the radio
stand-in reads.

## Radio stand-in

`web/shim.js` answers the radio questions the displays ask: a VOR, NDB or localiser is received when it is
tuned, its receiver is powered and it is within line-of-sight reach (NDB 60 NM, localiser 25 NM inside
35 degrees of the front course). There is no glide path signal on the ground. `NavaidTuner.ts` is patched to
start tuning three seconds after power-up, because there is no simulator to announce that a flight is running.

## Behaviour notes

Flight warning system: power-up test 50 s after a supply break of more than 1 s, on the ground
(fault verification guides; FCOM PRO-ABN-RESET). Bus supplies, messages and attention getters from the
FCOM (DSC-31-05-30, PRO-ABN-ELEC, PRO-ABN-FWS); menu layouts from DSC-45-20. Which FWC lights which half
of each master light follows community references. "NO RESPONSE" on the MCDU and the way failed units are
listed are the trainer's own choices.

Battery model figures from the A320 FCOM (DSC-24): 23 Ah, above 25.5 V healthy, charge current
below 60 A and falling, below 4 A at end of charge. Internal resistance, charge curve, surface
charge, parked drain and the voltages found at the gate are estimates.

## Licences

FlyByWire A32NX: code GPLv3, assets CC BY-NC 4.0, sound project CC BY-NC-SA 4.0.
Private, non-commercial use only.

The scripts use paths from the build machine; adjust them before re-running.
