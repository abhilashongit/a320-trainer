# A320 Trainer: engine systems handoff

Written 2026-12-05 (IST) at the end of the engine-systems and engine-sound work; updated 2026-12-05 after the thrust model was installed. Read this first. The earlier chat holds the detail; search it when something below is unclear.

## 0. Latest status (thrust model, installed)
**Scope set by the user:** "Simulate only till engine start/stop and throttle changes. Nothing more. No "motion" is simulated externally." The aircraft stays parked.
- Installed on the Mac 2026-12-05 with the user's go-ahead. Backup of the replaced files: `incoming/backup_pre_thrust/`. `incoming/thrust_ready/` is the install source and can be deleted.
- Binary md5 c3078e645d641398c7ebf4808ea6333c, EWD.js md5 cb43595d60df1ff0a5831937e1517419.
- Adds `src/thrust.rs`: FlyByWire thrust limits, lever to N1 through every detent including REV IDLE and max reverse, FLEX from the MCDU, E/WD rating and limits, reverse driven by FlyByWire's reverser hydraulics, `TURB ENG JET THRUST` (static magnitude), reverse nozzle and slat percent for sounds. Ground start EGT limit now 750 °C (LEAP-1A training manual; FCOM 725 sits in older-engine limits). N1 capped at 101 %. EGT.tsx patch keeps the 750 mark while the start valve is open.
- Tests: 57 passing in the cloud. On the Mac the installed bridge ran two starts, TOGA, idle, reverse idle, max reverse, stow and shutdown (`incoming/engine_test/drive_thrust.py`, `thrust_run.log`).
- Gate figures: idle 19.7 % N1 (about 2,360 lbf), CL 82.9, FLX 55 79.5, TOGA 84.0 (about 26,230 lbf), max reverse 68.1.
- Not yet seen or heard in the running app by the user.
- Newer user references: LEAP-1A QSA level 1 presentation and AEROK LEAP-1A ATA 71/72 manual (low resolution scan), both now project files.
- Old list items 2 to 7 in section 4 are outside the current scope unless the user reopens them.

## 0a. Update 2026-12-06 (installed)
- Thrust keys: F4/F5 both levers up/down, F6/F7 engine 1/2 up (Shift: down). Detents click and hold. Backup: `incoming/backup_pre_throttlekeys/`. Bridge md5 69ababa9fe02d46ff9abb8c7ffe702b3, 58 tests passing in the cloud.
- Cabin air sound now drops while the pack valves close for engine start (`sound.gd` reads `APU_BLEED_AIR_VALVE_OPEN`).
- Sharp screens: `scripts/sharp_screens.gd` and `depth_tap.gd` (new), changes in `main.gd` and `weather.gd`. Backup: `incoming/backup_pre_sharpscreens/`. Mac figures, single run: wide view 27 to 25 fps, resized window 40 to 36, captain display close-up 28 to 22. Known limits: no sun shadow edge on the screen glass, possible one-frame edge lag.
- Possible next step, not built: switch the sharp layer off when zoomed in close.
- Safe to delete: `incoming/throttlekeys_ready/`, `incoming/sharp_ready/`, `incoming/screen_test/`, `incoming/thrust_ready/`, `_to_delete/`.

## 1. The project in two lines
A free, personal, non-public Mac app (M4 Air) that trains pre-flight and pre-takeoff procedures on an A320. It is built on FlyByWire's open-source A32NX: a Godot 4.7.2 app, a Rust bridge (`a320_bridge`, UDP 127.0.0.1:47320) that runs FlyByWire's real systems code, a Swift display helper, and JS display bundles.
Priorities, in order: **functional accuracy** over graphics and sound over performance, with a lean storage footprint. The focus stays on realism.
Standing instruction: whenever lighting is worked on, evaluate every light source, reflection, PBR detail, contact shadows and surfaces' own reflections.
Parked by the user (do not start): FMGS work and the close-up MCDU view. The user has other items lined up after the engine work and will say when.

## 2. Where everything is
Mac project root: `/Users/andy/Work/A320Trainer`
- `app/` is the installed app: `bin/a320_bridge`, `scripts/sound.gd`, `data/sounds.json`, `data/controls.json`, `audio/fbw/*.wav` (378 files, 304 MB), `displays/*.js`.
- `source/` is the buildable source: `a320_bridge/src/` (Rust), `fbw_patches/` (patches to FlyByWire TypeScript, including `engine_messages.patch`), `instruments/` (display build), `tools/sounds.py` (sound extractor), `README.md`, `workspace-Cargo.toml`.
- `docs/Engine_Coverage.md` (what is built, provisional, missing), `docs/Engine_Parameter_Register.md` (every engine number with unit and source; regenerate with `a320_bridge --engine-register`), `docs/FCOM_A320_family.pdf`.
- `incoming/engine_test/` (start and fault drivers, logs) and `incoming/engine_sound_test/` (sound replay kit).
- Backups before each install: `incoming/backup_pre_engine/`, `incoming/backup_pre_enginesound/`, `incoming/backup_pre_thrust/`.
- `_to_delete/cloud_seed/` holds a temporary copy used to rebuild the cloud workspace; safe to delete.

Cloud workspace (may be gone in a new chat; check before relying on it): `/tmp/fbw_clone/aircraft` (FlyByWire at a8682e497b95c254b9df9fb3dfcaed547bc4fd23, patched, with `a320_bridge/`), `/tmp/a320/instr` (display build), `/tmp/a320/app` (audio and data copy), `/tmp/wwise_clone/repo` (FlyByWire sound project), `/tmp/godot/Godot_v4.7.2-stable_linux.x86_64`.
If it is gone: re-clone `flybywiresim/aircraft`, apply `source/fbw_patches`, and follow `source/README.md`. The Mac source folder is the master copy of the bridge source.

Reference documents the user supplied in the earlier chat: the **LEAP-1A engineering reference PDF** (modules M01 to M15, requirements R01 to R10, gaps G01 to G10) and a **generic lab spec "R04"** (cross-check only). Ask the user to attach them again if they are needed. Design rule from the user: simulate with accuracy and align with the provided data; where data is missing, build provisionally and flag it.

## 3. How the engine model works (source: `a320_bridge/src/engine_model.rs`, `thrust.rs`, `engines.rs`, `main.rs`)
- Each engine has a physical state (n1, n2, egt, ff, fuel_used, oil_temp, oil_qty) and a controller phase: `Off, Motoring, Start, Light, Accel, Run, Abort, Coast`. Abort causes: `NoLightUp, HotStart, HungStart, NoBleedPressure, ThrottleNotIdle`.
- Instructor faults: `TRAINER_ENG{n}_FAULT` 1 no light-up, 2 hot start, 3 hung start, 4 low oil.
- Maps onto FlyByWire's `ENGINE_STATE` (0 off, 1 on, 2 starting, 3 restarting, 4 shutting). FlyByWire pneumatics open the starter valve while state is 2 or 3 and N2 is below 65. State is persisted in the store as `TRAINER_ENG{n}_S_*`. Published for warnings: `TRAINER_ENG{n}_ECAM` (0 to 4) and `TRAINER_ENG{n}_OIL_LOW`.
- Figures taken from the FCOM: ignition at 16% N2, starter cut-out 50% N2, dry crank about 30% N2 for at most 60 s, FADEC self-powered from 8% N2, start EGT limit 750 °C (training manual), no-light-up fault 18 s after ignition, OIL LO PR below 13 psi.
- **Provisional (flagged in the register):** light-up delay 5 s, starter curve, hung-start time 20 s, abort crank 30 s, one automatic restart, spool acceleration, thrust scaling with air pressure, reverser idle-protection thresholds, windmill and relight, oil temperature rise, vibration, colours of the AUTO CRANK and NEW START lines.
- ECAM: engine START FAULT and OIL LO PR are patched into FlyByWire's `PseudoFWC.ts` and `EwdMessages.ts`. Message codes follow the order of `EwdMessages.ts`. Colour codes: `\x1b<2m` red, `<3m` green, `<4m` amber, `<5m` cyan.
- Engine sounds: `data/sounds.json` plus the new `audio/fbw/317..377` files. The trigger variables are `TURB ENG N1:n`, `ENGINE_N2:n`, `ENGINE_FF:n` and others. `sound.gd` reads values through the bridge. Parked values: `AIRSPEED TRUE:1`, `AIRSPEED INDICATED:1`, `PLANE ALT ABOVE GROUND:1` (0), `SOUND_INTERIOR_ENGINE`, `SOUND_EXTERIOR_MASTER` (0), `CRANK_PHASE_SKIPPED` (1, selects cold versus hot boom).

## 4. Status
**Done and installed on the Mac**
- Engine model and FADEC with FCOM start and abort sequences, auto restart, shutdown, oil warning, integration with FlyByWire pneumatics, hydraulics and electrics.
- ECAM START FAULT and OIL LO PR messages.
- Pack, fan and pump sounds gated by engine bleed.
- FlyByWire's flight-deck engine sounds (36 triggers, 61 new recordings). Existing 163 sounds and 317 recordings are unchanged. The sound script is cheaper per frame than before (paused silent loops, work skipped for idle triggers, triggers evaluated every other frame).
- Thrust model, reverse and E/WD thrust ratings (section 0).
- Tests: `cargo test -p a320_bridge` has 57 passing.

**Verified**: in the cloud the engine start sequence replays correctly through the real `sound.gd`; on the Mac the new bridge publishes every watched variable.
**Not verified**: the engine sounds have not yet been heard in the running app, and no start has been run with the app open. The user should listen first and report levels and balance.

**Not built yet** (the plan for the next phases)
1. Thrust model: done (section 0).
2. Fuel pump and crossfeed gating of the engine feed.
3. Remaining ECAM messages: ENG START VALVE FAULT, ENG STALL, EGT OVERLIMIT, starter time exceeded, ONE TLA FAULT. Some E/WD flight-phase inhibitions are not in the extracted FCOM text.
4. Oil quantity dynamics and vibration, in-flight relight and windmill verification, anti-ice effects, FADEC channel faults.
5. Configuration record (R01) and recording layer (R09) from the engineering reference.
6. Engine sound polish: left and right engines are not panned; the Left and Right whale sounds have no recordings.
7. README and `source/README.md` notes (also the earlier `cabin_rain.gd` change).

## 5. How to work and test
- Build for the Mac: `cargo zigbuild -p a320_bridge --release --target aarch64-apple-darwin` (ziglang and cargo-zigbuild; `rustup target add aarch64-apple-darwin` inside the clone, which pins its own toolchain). Native tests: `cargo test -p a320_bridge` (about 60 s). Native release bridge for real-time runs: `cargo build -p a320_bridge --release`.
- Display bundles: `cd /tmp/a320/instr && sh rebuild.sh SystemsHost EWD` (`pages.py` expects `dist/SystemsHost.css` and a `/tmp/a320/navdata` folder; empty is fine).
- Bridge protocol (UDP): `hello`, `sub <name>`, `set <value> <name>`, `act <action> <node>`, `quit`. Reference drivers: `incoming/engine_test/drive_engine.py` and `incoming/engine_sound_test/record.py` (records a two-engine start and shutdown to `trace.jsonl`; the trace is in `trace.jsonl.gz`).
- Sound test in the cloud: a standalone Godot project (`project.godot`, `bridge_stub.gd`, `rain.gd` stub, `test2.gd` for idle steady-state and cost, `test3.gd` for real-time replay). It needs `sound.gd`, `data/sounds.json` and an `audio` folder beside it. Those kit files were copied from the working cloud copies; check them before relying on them.
- Sound extractor: `python3 source/tools/sounds.py <wwise project clone> <app folder>`. Recording numbers are stable: engine-only recordings are numbered after the weather ones, so adding sounds does not rename existing files.
- Install on the Mac: commit files from `/mnt/user-data/outputs` with `device_commit_files`; existing files need a prior `device_stage_files` and `expectedMtimeMs`. `chmod 755` the binary and verify md5s.

## 6. Rules of engagement the user set
- Make a backup folder in `incoming/backup_pre_<topic>` and get the user's go-ahead before installing anything on the Mac. Test in the cloud first.
- Keep the app lean on storage.
- Mark unknown figures as provisional and list them in the register; never present a guess as FCOM fact.
- Prefer crisp, friendly, human writing; keep summaries short. The user does not want a recap of steps, only the result and the next step.

## 7. Known issues, not mine
The E/WD console prints "text attribute x/y NaN" and one 404 for a resource. Both pre-date the engine work.

