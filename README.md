# A320 Trainer

An open source pre-flight trainer for macOS: a 3D Airbus A320 flight deck, parked on a stand at Ljubljana Jože Pučnik Airport (IATA: LJU; ICAO: LJLJ). It enables future pilots of the A320 to practice preflight procedures, and in the future, pre-flight failure simulations will also be supported. Currently, the aircraft supports full systems fidelity for a normal engine start with configured FMS & FCU.

> **Status:** Open-source build, in active development (started November 2026). Private and non-commercial. Not certified by Airbus

**Author and owner:** Abhilash Kar

---

## Contents

1. [What it does](#what-it-does)
2. [Our addition: working circuit breakers](#our-addition-working-circuit-breakers)
3. [How it fits together](#how-it-fits-together)
4. [Repository layout](#repository-layout)
5. [Getting started](#getting-started)
6. [Documentation](#documentation)
7. [Contributions](#contributions)
8. [Credits and attribution](#credits-and-attribution)
9. [Licence](#licence)

---

## What it does

| Area | What you get |
|---|---|
| **Graphics** | High fidelity light interactions, PBR, reflection details, texture detailing and weathering (variable) effects
| **Cockpit** | Every switch, knob, guard, lever and button is interaction-friendly |
| **Displays** | PFD, ND, upper and lower ECAM, MCDU are all interaction-open. The PFD and ND pictures and their lettering are our own, with terrain, weather radar and traffic on the ND |
| **Pilot Aid** | Fully custom EFB software with flight plan import, _smart briefing_ feature that enables sectionalizing of the LIDO OFP, auto-filling checklists & custom light modes and hue options for optical viewing ease | 
| **Systems** | FlyByWire's electrical, hydraulic, fuel, bleed and APU systems, and a custom modelled flight warning system with power-up and in-operation tests |
| **Circuit breakers** | **Our addition, not a FlyByWire feature:** the overhead breaker panel (49VU) works, with 114 breakers to pull, push and trip, ECAM alerts and real effects on the systems. [Details below](#our-addition-working-circuit-breakers) |
| **FMS** | Honeywell FMS ssystem simulated till L3 — Import flight plans, secondary flight plans, performance calculations, flight plan configuration, radio navigation autotuning & initial importing A/B level data. |
| **Engines** | LEAP-1A start and stop, thrust limits, thrust lever to N1 through every detent, reverse thrust, oil, EGT and vibration, with instructor faults |
| **Light and weather** | Time of day, cockpit lamps, display glow, rain on the windows with wipers, light through wet glass |
| **Sound** | Positional, per-source systems sound, engines, APU, fans, warnings and an apron ambience |
| **Scenery** | Ljubljana terminal, bridges, tower and apron, laid out from OpenStreetMap and photographs, with the Alps from elevation data |
| **Navigation** | SimBrief flight plan import, free navigation data, a stand-in radio model |
| **Main menu** | Glass-style start menu: weather, time, seat, ADIRS speed, graphics tier and upscaling, rebindable keys, volumes; Esc brings it back from the flight deck |
| **Guided procedure** | A 36-step lesson from cold and dark to the After Start checklist, with the control to use highlighted on the model and a reason for every step |
| **Flight controls** | Sidesticks, rudder pedals, toe brakes and nosewheel handwheels move; the surfaces follow on the F/CTL page |
| **Cabin parts** | Captain's tray table, sun visors and roller blinds |
| **Windows** | Both flight deck sliding windows open and close in two steps, with a locking pin & sound |


The user manual (controls, views, keys, limits) is in [`docs/USER_GUIDE.md`](docs/USER_GUIDE.md).

## Our addition: working circuit breakers

FlyByWire's A32NX does not simulate the overhead circuit breaker panel. At the version used here, one of its 114 breakers can be operated (E12, ECAM control panel). **This project built the rest.**

**What we added**

- **Every breaker moves.** All 114 can be pulled, pushed back in and tripped, each with its own motion and sound. A white band shows when one is out.
- **Breakers change the aircraft.** 58 of them cut the supply to something the trainer simulates: fuel valves, ignition, engine computers, flight control computers, hydraulics, bleed, screens, warning computers, radios and lights.
- **Losses interact.** A breaker works together with its electrical bus and with the other breakers, so screens change places and backup supplies take over as they should.
- **Trips on demand.** The instructor panel (**I**) trips a chosen breaker or a random one. With a short left in place, it pops out again after a reset.
- **An explanation for each one.** Point at a breaker to read its label, its rating, whether the ECAM watches it, and what is lost with it.

**Try it:** pull **E05** and the engine display moves to the lower screen. Pull **B08** and SEC 1 faults. Pull **C12** and blue hydraulic pressure drops.

**What comes from FlyByWire:** the 3D panel, breaker E12, and the warning logic for `C/B TRIPPED ON OVHD PNL`, which appears when a green breaker stays out for more than a minute on the ground. The aircraft systems that lose power are FlyByWire's too; the links from the breakers to them are ours.

**Limits:** 52 breakers move but feed nothing the trainer simulates, and their label says so. Another 4 have no name in any source we found. 20 entries are marked provisional. The rear breaker panels are not built. The panel passes its tests and has been checked in the app on a Mac.

The code is in [`breakers.rs`](source/a320_bridge/src/breakers.rs), [`breakers.json`](source/a320_bridge/breakers.json) and [`circuit_breakers.patch`](source/fbw_patches/circuit_breakers.patch).

## How it fits together

```mermaid
flowchart LR
    G["Godot 4.7.2 app<br/>(GDScript)<br/>cockpit, lighting, sound, input"]
    B["a320_bridge<br/>(Rust)<br/>FlyByWire systems + trainer modules"]
    D["Display bundles<br/>(JS, from FlyByWire TypeScript)<br/>PFD, ND, ECAM, MCDU, EFB"]
    S["a320_screens<br/>(Swift)<br/>display helper"]
    G <-->|"UDP 127.0.0.1:47320"| B
    D <-->|"shim.js"| B
    S --> D
    S -->|"screen textures"| G
```

- **Godot app** (`app/`) renders the cockpit and handles input, light, weather and sound.
- **Systems bridge** (`source/a320_bridge/`) runs FlyByWire's real Rust systems and adds the trainer's own modules.
- **Displays** (`source/instruments/`) build FlyByWire's screen code and connect it to the bridge through `web/shim.js`.
- **Patches** (`source/fbw_patches/`) are the changes to FlyByWire's code, kept as patch files against a pinned upstream commit.

## Repository layout

```text
a320-trainer/
├── README.md                   this file
├── NOTICE.md                   attribution and third-party terms
├── LICENSE                     GNU GPL v3
├── setup.sh                    one-time setup on the Mac
├── A320 Trainer.app/           launcher
├── app/                        Godot project
│   ├── project.godot, main.tscn, override.cfg
│   ├── scripts/                lamps, daylight, rain, weather, sound, walk, views, upscale,
│   │                           sharp_screens, ambience, airport, world, instructor, selftest ...
│   └── tools/                  asset conversion, sounds, navigation data, screens helper
├── source/
│   ├── a320_bridge/            Rust systems bridge (engine, thrust, FWC, electrical, breakers, MCDU ...)
│   ├── fbw_patches/            patches to FlyByWire code
│   ├── instruments/            display build and radio stand-in (shim.js)
│   │   └── efb/                custom EFB page (EFB.html, EFB.js)
│   ├── behaviour/              cockpit behaviour XML to controls.json
│   ├── ears/                   headphone sound add-on (C++)
│   └── tools/                  airport, displays, sound, ambience, navigation, magnetic variation, make_dmg.sh,
│       └── start_qa/           start-sequence scenario runner and test groups
└── docs/
    ├── USER_GUIDE.md           controls, views, features, limits
    ├── FEATURES.md             feature list: ATA chapters, depth, accuracy
    ├── CHANGELOG.md            changes by date and known issues
    ├── A320_Engine_Systems_Handoff.md
    ├── Engine_Coverage.md
    └── Engine_Parameter_Register.md
```

Not stored here. `setup.sh` fetches some of it and the rest is rebuilt from `source/` (see [`source/README.md`](source/README.md)): FlyByWire's cockpit model and textures, the sound set, the compiled display bundles, the compiled bridge, the Godot engine, and generated data files. They are licensed separately (see [NOTICE.md](NOTICE.md)).

## Getting started

Requirements: a Mac with Apple silicon, about 8 GB free, Xcode command line tools (`xcode-select --install`), and FlyByWire's sound project zip placed in the project folder for the sound set.

```sh
git clone https://github.com/abhilashongit/a320-trainer.git
cd a320-trainer
zsh setup.sh          # downloads Godot, fetches FlyByWire assets, imports the cockpit (about 20 min)
open "A320 Trainer.app"
```

To build a ready-to-run disk image: `zsh source/tools/make_dmg.sh 0.1.0` (writes to `release/`, which is not tracked).

To rebuild the systems bridge and the displays from source, follow [`source/README.md`](source/README.md). The scripts use paths from the original build machine; adjust them before re-running.

## Documentation

| File | Contents |
|---|---|
| [`docs/USER_GUIDE.md`](docs/USER_GUIDE.md) | Controls, views, SimBrief import, ECAM, lighting, rain, sound, known differences from the aircraft |
| [`docs/CHANGELOG.md`](docs/CHANGELOG.md) | What changed and when, with known issues |
| [`docs/FEATURES.md`](docs/FEATURES.md) | Feature list by ATA chapter, with simulation depth and accuracy ratings, verification record and gaps |
| [`docs/A320_Engine_Systems_Handoff.md`](docs/A320_Engine_Systems_Handoff.md) | Engine model design, install notes, test results, open items |
| [`docs/Engine_Coverage.md`](docs/Engine_Coverage.md) | Which engine behaviours are built, partial or missing |
| [`docs/Engine_Parameter_Register.md`](docs/Engine_Parameter_Register.md) | Every engine figure, with its source and whether it is provisional |
| [`source/README.md`](source/README.md) | Build instructions and component notes |

## Contributions

**Abhilash Kar** is the project owner. He conceived the trainer, set its scope, sourced its engineering references and decided what counts as correct. Technically, his contributions are:

### Product and scope definition
- Defined the product: a realistic, parked-at-the-gate A320 trainer for pre-flight and pre-take-off procedures, free, personal and non-public, targeting an Apple silicon MacBook Air.
- Chose FlyByWire's open-source A32NX as the base, so the real systems logic runs rather than an imitation.
- Staged the build: switches and PFD first, then ECAM and a power-up test, then lighting and weather, then engines and sound, then start-sequence QA.
- Parked FMGS work and the MCDU close-up view, to protect the focus on systems accuracy.
- Set the engine scope: simulate start, stop and throttle changes only, with no external motion.

### Engineering rules and trade-offs
- Priority order: **functional accuracy, then graphics and sound, then performance**, with a lean storage footprint.
- Reference hierarchy: the A320 family FCOM for aircraft systems, and the LEAP-1A engineering references as the source of truth for the engine.
- Provisional-data policy: where data is missing, build it provisionally and record it in the [parameter register](docs/Engine_Parameter_Register.md); never present a guess as FCOM fact.
- Chose real aircraft test behaviour for the power-up test, with a separate sound-and-lights check as a trainer aid.
- Chose smart upscaling toward a 49.95 fps target as the allowed performance trade-off, keeping lights, shadows and reflections.
- Standing lighting rule: every lighting change evaluates every light source, reflection, PBR detail, contact shadow and each surface's own reflections.
- Change control: test in the cloud first, back up before every install on the Mac, and install only with approval.

### Technical requirements specified
- ECAM upper and lower displays with FCOM alert levels, flight warning computer power-up test and ground scanning.
- Captain and first officer seat views, quick smooth view transitions, arrow-key walking, readable cold-and-dark switch legends.
- Rain on the windshield with animated wipers, wiper traces and rain reflections in the cabin.
- LEAP-1A engine systems built from the supplied engineering reference: thrust limits, lever to N1, reverse thrust, oil, EGT, vibration, and instructor faults.

### Later requirements (December)
- Openable sliding windows on both sides: specified the two-step behaviour from two reference videos, then iterated on the gap, the sounds and the pull bar after testing on the Mac.
- Custom EFB: chose its functions (SimBrief set-up, briefing, cabin, normal checklists), a live SimBrief pull, a 6-digit Pilot ID, brightness beyond the original maximum, less glass dirt, custom colours, checklist auto-fill from cockpit clicks, and faster touch response.
- Overhead circuit breakers: asked for a working panel on which each breaker affects its systems and trips show on the ECAM, and set the method: research first, then build row by row with an independent check of each row and of the interactions between rows.
- Ground air cart tested in the QA catalogue; Windows port scoped as a plan.

### Verification and acceptance
- Commissioned the start-sequence scenario catalogue (3,028 scenarios) and set its order: Groups A and B first, C to F next, G to I parked.
- Runs each build on the Mac, the target device, and feeds results back to drive fixes (for example frame-rate and display-sharpness trade-offs).

### Sources and assets supplied
- Supplied the engineering references: the LEAP-1A level 1 training presentation and the LEAP-1A ATA 71/72 manual.
- Supplied the A320 family FCOM used as the systems reference.
- Supplied the first glass jetway model, since replaced, and confirmed permission for the advertisement used on the bridge. Both are kept out of this repository.

## Credits and attribution

This project stands on other people's work. Full terms are in [NOTICE.md](NOTICE.md).

| Component | Author | Licence |
|---|---|---|
| A32NX aircraft model, systems, displays and behaviour data (pinned at `flybywiresim/aircraft` commit `a8682e4`) | [FlyByWire Simulations](https://github.com/flybywiresim/aircraft) and contributors | Code GPL-3.0; original 3D assets CC BY-NC 4.0; sound project CC BY-NC-SA 4.0. Some material derives from Microsoft Flight Simulator |
| Game engine | [Godot Engine](https://godotengine.org/) 4.7.2 | MIT |
| Airports, runways, navaids | [OurAirports](https://ourairports.com/data/) | Public domain |
| Fixes, navaids, airways (2013) | [FlightGear](https://www.flightgear.org/) | GPL-2.0-or-later |
| Magnetic model | `pygeomag`, fetched at setup | See its package |

Reference documents used for accuracy and not redistributed here: the A320 family FCOM, and CFM LEAP-1A training and engineering material. Airbus, A320, CFM and LEAP are trademarks of their owners; this project is not affiliated with or endorsed by them.

Ljubljana scenery follows OpenStreetMap outlines (© OpenStreetMap contributors, ODbL); heights and fronts are judged from photographs, not surveyed. Advertising on the bridges is invented, except where noted in the local build.

## Licence

Original code in this repository is released under the **GNU General Public Licence v3.0** (see [LICENSE](LICENSE)), because it is built with and patches FlyByWire's GPL-3.0 code. Third-party assets keep their own licences, several of which are **non-commercial**.

This repository is private. Keep the project non-commercial and do not redistribute FlyByWire's assets, the sound set or the reference documents.
