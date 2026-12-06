# Engine systems: what is built, what is provisional, what is not there

Reference: A320neo LEAP-1A Simulator Engineering Reference (modules M01 to M15), LEAP-1A training manuals (AEROK ATA 71/72, QSA level 1), FCOM, FlyByWire engine code.
Scope: a parked aircraft. Engine start, stop and throttle changes; no motion is simulated.
Every number is listed with its unit and source in `Engine_Parameter_Register.md` (regenerate with `a320_bridge --engine-register`).
Effectivity (dash number, serial number, modification status, FADEC software) is not stated in the reference, so all behaviour is marked unverified for any particular aircraft.

## Built
- Engine model for both engines: N1, N2, EGT, fuel flow, fuel used, oil pressure, temperature and quantity, vibration. Idle figures follow FlyByWire's LEAP-1A curves.
- FADEC supply rules: aircraft supply or self-powered above 8% N2; fire pushbutton cuts supply. Unpowered or unavailable data is shown as unavailable, never as zero.
- Automatic start: thermal motoring on a warm core, ignition at 16% N2 (one igniter, alternating between starts), fuel at 0.37 of idle N2, starter cut-out at 50% N2, idle.
- Manual start with MAN START, ENG MASTER lighting both igniters; dry and wet crank limited to about 30% N2.
- Start protections: no light-up (18 s after ignition), hot start (above 750 °C, LEAP-1A training manual), hung start, no start air, thrust lever not at idle. One automatic restart after a failed ignition, with a dry crank in between.
- Shutdown run-down with residual heat; fire pushbutton stops combustion at once.
- Resources: starter air from the aircraft pneumatics, fuel from the engine's own wing tank, and the running engine drives the hydraulic pumps and generator through FlyByWire's systems.
- E/WD messages: ENG 1(2) START FAULT (with AUTO CRANK IN PROGRESS, NEW START IN PROGRESS, ENG MASTER OFF, THR LEVER IDLE) and red ENG 1(2) OIL LO PR (below 13 psi, running engine only), with chimes, master lights and the ENG page.
- Instructor faults: `TRAINER_ENG{n}_FAULT` 1 no light-up, 2 hot start, 3 hung start, 4 low oil pressure.
- Pack, fan and pump sounds now follow the real engine N1 and engine bleed.
- Engine sounds on the flight deck, from FlyByWire's own sound project with its volume and pitch curves: starter whine, light-up boom, fuel flow, spool-up, idle and high-power layers, rumble, buzz and shutdown, for each engine. They follow N1, N2 and fuel flow, so an aborted start, a shutdown or an engine failure sounds right. Outside-only emitters are not used. Reverse layers follow the real reverser position; the spool layers follow the slat position; airspeed and height stay at parked values.
- Thrust limits (TO, GA, CLB, MCT, FLEX with pack and anti-ice corrections) ported from FlyByWire; thrust lever to N1 through every detent; FLEX from the temperature entered on the MCDU.
- Reverse: REV IDLE detent and max reverse. FlyByWire's reverser hydraulics move the sleeves; the engines hold reverse idle until they are deployed, with idle protection.
- E/WD shows the rating (CLB, MCT, FLX, TOGA, MREV), its N1 limit, the lever N1 and REV. The EGT limit mark stays at 750 °C while the start valve is open.
- `TURB ENG JET THRUST` from FlyByWire's static thrust table (Mach 0).

- Oil quantity (2026-12-06): a running engine holds part of the oil (FlyByWire's gulp curve by thrust), so the tank level drops after start (about 18.9 to 15 qt at idle), is lower at high thrust, uses about 0.5 qt/h (FCOM) and drains back after shutdown.
- Fuel used resets at the next engine start on ground (FCOM DSC-70-90-40).
- FADEC stays supplied for 5 min after an engine begins to shut down (FlyByWire A32NX_FADEC), so the ENG page keeps its values.
- Published for FlyByWire's systems: ENG MASTER state for the PTU logic (PTU inhibited on the first start, runs on the second), ENG N1 RPM and ENG COMBUSTION (warning computer flight phases, WHEEL page), APU GENERATOR SWITCH without index (APU page).
- Displays: LP valve position converted to percent for the FUEL page.
- Test runner: `a320_bridge --scenario <file.json>` plays a script in fast time and prints sampled values (used for the start-sequence catalogue, Groups A and B).

## Provisional (flagged in the register)
Light-up delay, starter drive curve, hung-start time, abort crank time, number of automatic restarts, spool acceleration (idle to 95 % of take-off N1 takes about 10 s in the trainer, back down about 7 s), thrust scaling with air pressure, reverser idle-protection thresholds (FCOM text for the older engines), windmill and in-flight relight behaviour, oil temperature rise, vibration level and its natural variation, oil gulp and drain-back times, colours of the AUTO CRANK and NEW START lines.

## Not built yet
- ENG START VALVE FAULT, ENG STALL, ENG EGT OVERLIMIT, starter time exceeded, ONE TLA FAULT messages.
- Thrust is a static magnitude: no direction or reverser effectiveness, since nothing moves. Autothrust is not modelled.
- Reverser faults. The FCOM drawing of pivoting doors is for the older engine; the LEAP-1A has translating sleeves with blocker doors (QSA manual), and only their travel is modelled.
- After starter cut-out the EGT limit mark returns to the rating's value before idle is reached (as FlyByWire's engine state does).
- Engine anti-ice effects, FADEC channel faults. N2 vibration shares the N1 value on the ENG page (FlyByWire display limit).
- F/CTL page surface positions (flight control computers not simulated); FlyByWire's IDG temperature is a placeholder that passes the FCOM advisory at high thrust.
- External (ground cart) start air.
- Fuel pump and crossfeed gating of the engine feed.
- Left and right engine sounds are not panned (both are heard centred).
- Configuration record (R01) and recording layer (R09).
