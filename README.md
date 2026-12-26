# A320 Trainer

A free, open source A320neo flight deck trainer for macOS. LEAP-1A engines, parked at Ljubljana (LJU / LJLJ), yours to take from cold and dark to After Start.

> **In development.** For practice only. It is not a certified training device and does not replace your FCOM or SOPs.

**Author and owner:** Abhilash Kar

[What it simulates](#what-it-simulates) · [Mac specs](#mac-specs) · [What we are aiming for](#what-we-are-aiming-for) · [Getting started](#getting-started)

---

## What it simulates

Today the aircraft stays on the stand. Within that, here is how far each system goes:

| Depth | What it means on the flight deck |
|---|---|
| **Basic** | The control moves and indicates |
| **Logic** | The system answers your selections and talks to other systems |
| **Dynamic** | Values change with time, and protections act |
| **Failures** | You can fail it, and the ECAM responds |

### Engines (LEAP-1A): Dynamic and Failures

- **Start:** automatic and manual, dry and wet crank, ignition at 16% N2, starter cut-out at 50% N2.
- **Abnormal starts:** no light-up, hot start, hung start, low start air, thrust lever not at idle.
- **Thrust:** every detent from max reverse to TOGA, with FLEX from the MCDU. It shows on the gauges; the aircraft does not move.
- **Parameters:** N1, N2, EGT, fuel flow, fuel used, oil pressure, temperature and quantity, vibration.
- **Not yet:** ENG STALL, EGT OVERLIMIT, START VALVE FAULT, reverser and FADEC channel faults, engine anti-ice effects. The AVAIL indication does not yet appear after start.

About four in ten engine figures are estimates. Each one is marked in the [parameter register](docs/Engine_Parameter_Register.md).

### Aircraft systems

| System | Depth | What you can do |
|---|---|---|
| **Electrical** | Failures | External power, APU and engine generators, batteries, bus priorities and shedding |
| **Circuit breakers (49VU)** | Failures on 58 | Pull, push and trip all 114. 58 take a system or screen with them |
| **Hydraulics** | Failures | Green, Blue and Yellow, engine and electric pumps, PTU, reservoir leaks |
| **Pneumatic** | Failures | Engine and APU bleed, cross-bleed, pack valves during start |
| **Fire protection** | Failures | Engine and APU detection loops, fire tests, FADEC cut-off by the fire pushbutton |
| **APU** | Dynamic | Start, bleed, generator, automatic APU page |
| **Fuel** | Logic to Dynamic | Wing and centre tank pumps, LP valves. Pump and crossfeed do not yet gate engine feed |
| **Air conditioning and pressurisation** | Logic | Pack behaviour around engine start |
| **Flight controls** | Logic | Sidesticks, priority, DUAL INPUT, pedals and surfaces for your control check. No flight laws |
| **Wheels and brakes** | Basic to Logic | WHEEL page, brake accumulator. The gear stays put |
| **Ice and rain** | Basic to Logic | Wipers and rain on the windows |

**Circuit breaker limits:** 52 breakers move but feed nothing yet, and 4 have no known label. Some supplies are provisional. The rear panels are not built.

Try it: pull **E05** and the engine display moves to the lower screen. Pull **B08** for SEC 1 FAULT.

### Displays, warnings and navigation

- **PFD and ND:** our own drawing, with ND terrain, weather radar and TCAS. Terrain is real; rain and traffic are invented.
- **ECAM:** E/WD and system pages, warning levels 1 to 3 with their chimes and master lights.
- **Warning computers:** 50 second power-up test and CFDS ground scan.
- **ADIRS:** full alignment in 10 minutes, fast alignment in 30 seconds, or quicker for practice.
- **MCDU:** two units for INIT, F-PLN, RAD NAV and PERF. Full FMGS is on hold, and the FCU is panel only.
- **Navigation:** SimBrief import and a stand-in radio. Fixes, airways and ILS data date from 2013.

### On the flight deck

- **Guided procedure:** 36 steps from cold and dark to the After Start checklist, with the reason behind each one.
- **EFB:** SimBrief flight plan, briefing, cabin and checklists that can tick themselves.
- **Cabin:** sliding windows, sun visors, blinds and the Captain's tray table.
- **Atmosphere:** day to night, rain, wipers, positional sound with 5.1, 7.1 and headphone modes, and the Ljubljana apron outside.

## Mac specs

| | Works | Ideal |
|---|---|---|
| **Chip** | Apple silicon. Tested on a fanless M4 MacBook Air | M4 Pro or better, with active cooling |
| **Memory** | 16 GB suggested (the trainer uses about 3 GB of graphics memory) | 24 GB or more |
| **macOS** | 13 or later, going by the build target. Older versions untested | Latest |
| **Free storage** | 8 GB | 15 GB, on the internal SSD |
| **Input** | Trackpad | Mouse with a scroll wheel |

The Ideal column is our recommendation and has not been benchmarked. Intel Macs are not supported.

**What to expect on the M4 Air:** about 55 fps in a 1440 x 900 window, and about 17 fps full screen on High. Use a window, or Balanced graphics, and stay plugged in.

## What we are aiming for

None of these are finished yet. This is where we are headed.

| Goal | Where it stands |
|---|---|
| **Full circuit breaker simulation** | 58 of 114 overhead breakers have effects; rear panels to follow |
| **Basic flight model** | Not started |
| **Takeoff** | Not started |
| **Circuits and touch-and-goes** | Not started |
| **HOTAS compatibility** | Not started |
| **Detailed physics model** | Not started |

## Getting started

You need the Xcode command line tools (`xcode-select --install`) and the separate sound project zip, placed in the project folder (see [NOTICE.md](NOTICE.md)).

```sh
git clone https://github.com/abhilashongit/a320-trainer.git
cd a320-trainer
zsh setup.sh          # about 20 minutes the first time
open "A320 Trainer.app"
```

Press **Esc** for the menu and **F1** for help. Start with **Practice > Guided procedure**.

## Documentation

| File | What is inside |
|---|---|
| [User guide](docs/USER_GUIDE.md) | Controls, views and known differences from the aircraft |
| [Features](docs/FEATURES.md) | System by system, with accuracy and gaps |
| [Changelog](docs/CHANGELOG.md) | What changed, and known issues |
| [Build notes](source/README.md) | Building from source |

## Licence

Our original code is under [GPL-3.0](LICENSE). Third-party work keeps its own terms, several of them non-commercial: please read [NOTICE.md](NOTICE.md) before sharing or reusing anything.

Airbus, A320, CFM and LEAP are trademarks of their owners. This project is not affiliated with or endorsed by them.

---

Looking for the full Microsoft Flight Simulator experience? Visit [FlyByWire Simulations](https://flybywiresim.com/).
