# Notice and attribution

Copyright (C) 2026 Abhilash Kar.

The original code in this repository is licensed under the GNU General Public License v3.0 (see `LICENSE`). It is built with, and patches, FlyByWire Simulations' A32NX, which is also GPL-3.0.

## Upstream work

### FlyByWire Simulations: A32NX
- Source: <https://github.com/flybywiresim/aircraft>, pinned at commit `a8682e4`.
- Code: GNU GPL v3.0.
- Original 3D assets: Creative Commons Attribution-NonCommercial 4.0 (CC BY-NC 4.0).
- Sound project: Creative Commons Attribution-NonCommercial-ShareAlike 4.0 (CC BY-NC-SA 4.0).
- Some material derives from Microsoft Flight Simulator.
- This repository contains patches to FlyByWire code (`source/fbw_patches/`) and code that builds against it. It does not contain FlyByWire's models, textures or sounds; `setup.sh` fetches them for personal use.
- Circuit breakers: FlyByWire's version used here provides the 3D panel, one working breaker on it (E12, ECAM control panel) and the ECAM logic that watches the breakers. The other 113 breakers and the effects of the breakers on the aircraft systems are this project's additions (`source/a320_bridge/src/breakers.rs`, `source/a320_bridge/breakers.json`, `source/fbw_patches/circuit_breakers.patch`).

### Godot Engine
- <https://godotengine.org/>, version 4.7.2, MIT licence. Downloaded by `setup.sh`; not stored here.

### Flight displays
- The PFD and ND are drawn by this project's own code (`source/fbw_patches/new/.../TrainerDisplays`, GPL-3.0) on top of
  FlyByWire's display logic. The lettering, "Trainer EIS", was drawn for this project by `source/tools/displays/make_font.py`.
- Terrain on the ND: Terrain Tiles (Mapzen, hosted on AWS Open Data), from public elevation sources including SRTM, GMTED2010,
  ETOPO1 and EU-DEM, thinned by `source/tools/displays/make_terrain.py`.
  <https://github.com/tilezen/joerd/blob/master/docs/attribution.md>
- Rain and other aircraft on the ND are invented. Cockpit photographs were looked at for colour and lettering only.

### Navigation data
- OurAirports (airports, runways, navaids, frequencies): public domain. <https://ourairports.com/data/>
- FlightGear (fixes, navaids, airways, dated 2013): GPL-2.0-or-later.

### Scenery
- Airport layout: © OpenStreetMap contributors, Open Database License (ODbL). <https://www.openstreetmap.org/copyright>
  An extract is in `source/tools/airport/osm.json.gz`.
- Mountain skyline: Terrain Tiles (Mapzen, hosted on AWS Open Data), from public elevation sources including EU-DEM and SRTM.
  <https://github.com/tilezen/joerd/blob/master/docs/attribution.md>
- Concrete, asphalt, metal, rust, grass and gravel textures: ambientCG, CC0. <https://ambientcg.com/>
- Photographs were used for reference only and are not included.

### Headphone sound
- "HRTF Measurements of a KEMAR Dummy-Head Microphone", Bill Gardner and Keith Martin, MIT Media Lab, 1994. Free to use
  with the authors cited. Processed by `source/ears/ears.py`; the add-on is built with godot-cpp (MIT licence).

### Inter typeface
- The EFB page embeds the Inter font (SIL Open Font License 1.1).

### SimBrief
- The EFB reads a pilot's own latest plan from SimBrief's public fetcher. SimBrief is a service of Navigraph and its operators; this project is not affiliated with them.

### Magnetic model
- `pygeomag`, fetched by `source/tools/magmodel.sh` and checked against its published checksum.

## Reference material (not redistributed)
- Airbus A320 family FCOM, used as the systems reference.
- CFM LEAP-1A training and engineering material, used as the engine reference.

These are used to check behaviour only. Their content is not part of this repository.

## Not included on purpose
- FlyByWire cockpit model, textures and sound files.
- An advertisement image used on one bridge in the local build.
- The main menu card pictures (renders of the cockpit model and apron), which are not included in the repository.
- The sliding window models and textures, which are cut from FlyByWire's cockpit model. Only the window sounds, generated for this project, are included.
- The tray table model and cut lists, and the sun visor cut list, which are taken from the same cockpit model. Only the tray sounds, generated for this project, are included.
- The Airbus FCOM PDF.
- Generated and compiled files (display bundles, compiled bridge, imported assets).

## Trademarks
Airbus, A320, CFM and LEAP are trademarks of their respective owners. This project is not affiliated with, endorsed by or sponsored by them or by FlyByWire Simulations.

## Use
Personal, non-commercial training use. Not a certified training device.
