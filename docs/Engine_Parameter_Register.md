| parameter | value | unit | source | reference |
|---|---|---|---|---|
| IGNITION_N2 | 16 | % N2 | FCOM | DSC-70-80-40 second step (ground) |
| STARTER_CUTOUT_N2 | 50 | % N2 | FCOM | DSC-70-80-40 manual starting; automatic start assumed equal |
| MOTORING_N2_LIMIT | 30 | % N2 | FCOM | DSC-70-80-40 dry cranking |
| MOTORING_MAX_S | 60 | s | FCOM | DSC-70-80-40 dry cranking |
| FADEC_SELF_POWER_N2 | 8 | % N2 | FCOM | PRO-ABN-ELEC note h (LEAP-1A) |
| FUEL_ON_FRACTION | 0.37 | of idle N2 | FlyByWire | Polynomials_A32NX::startFF |
| N2_100_RPM | 16645 | rpm | FlyByWire | leap_engine.rs (TCDS LEAP-1A26) |
| N2_MAX | 116.5 | % N2 | FlyByWire | leap_engine.rs (TCDS LEAP-1A26) |
| IDLE_CN2 | 68.2 | % CN2 | FlyByWire | Tables1502_A32NX::iCN2 |
| OIL_LOW_PSI | 13 | psi | FCOM | PRO-ABN-ENG ENG 1(2) OIL LO PR |
| EGT_AMBER | 1025 | degC | FlyByWire | EWD EGT.tsx |
| EGT_RED | 1060 | degC | FlyByWire | EWD EGT.tsx |
| START_EGT_LIMIT | 750 | degC | LEAP-1A manual | ATA 72 p.4 ground start (read from a low resolution scan); FlyByWire EGT.tsx agrees |
| N1_MAX | 101 | % N1 | LEAP-1A manual | ATA 72 p.4 N1 redline (read from a low resolution scan) |
| LIGHT_UP_DELAY_S | 5 | s | PROVISIONAL | trainer estimate |
| LIGHT_UP_TIMEOUT_S | 18 | s | FCOM | PRO-ABN-ENG ENG 1(2) START FAULT (no start within 18 s of ignition) |
| AUTO_RESTARTS | 1 | starts | PROVISIONAL | FCOM: the FADEC can attempt an additional start; count not given |
| STARTER_ASYMPTOTE | 70 | % N2 | PROVISIONAL | trainer estimate of starter drive |
| STARTER_TAU_S | 22 | s | PROVISIONAL | trainer estimate of starter drive |
| HUNG_START_S | 20 | s | PROVISIONAL | trainer estimate |
| ABORT_CRANK_S | 30 | s | PROVISIONAL | FCOM says the FADEC cranks after an abort; duration is an estimate |
| SHUTDOWN_DELAY_S | 1.8 | s | FlyByWire | EngineControlA32NX::engineShutdownProcedure |
| RUN_RATE_UP | 6 | % N2/s | PROVISIONAL | trainer estimate of spool-up |
| RUN_RATE_DOWN | 9 | % N2/s | PROVISIONAL | trainer estimate of spool-down |
| RUN_TAU_S | 2.5 | s | PROVISIONAL | trainer estimate |
| OIL_QTY_GATE | 78 | % gauge | PROVISIONAL | trainer estimate |
| OIL_GAUGE_QT | 24.25 | qt | FlyByWire | SD Eng.tsx OIL_QTY_MAX |
| OIL_GULP_CURVE | - | polynomial | FlyByWire | Polynomials_A32NX::oilGulpPct (share of the oil held in a running engine, by thrust) |
| OIL_USE_QT_H | 0.5 | qt/h | FCOM | PRO-NOR-SOP-04 ECAM: average consumption about 0.5 qt/h |
| OIL_GULP_TAU_S | 60 | s | PROVISIONAL | trainer estimate |
| OIL_DRAIN_TAU_S | 600 | s | PROVISIONAL | trainer estimate; LEAP-1A drain-back time not in the sources |
| VIB_SPREAD | 0.04 | units | PROVISIONAL | trainer estimate; LEAP-1A vibration levels not in the sources |
| VIB_TAU_S | 6 | s | PROVISIONAL | trainer estimate |
| OIL_RISE_C | 55 | degC | PROVISIONAL | trainer estimate |
| OIL_TAU_S | 300 | s | PROVISIONAL | trainer estimate |
| WINDMILL_N2_PER_MACH | 28 | % N2 | PROVISIONAL | trainer estimate; in-flight start not yet checked against a source |
| START_N2_CURVE | - | table | PROVISIONAL | ACCEL_TABLE: spool acceleration once lit |
| START_N1_EGT_FF_CURVES | - | polynomials | FlyByWire | Polynomials_A32NX::startN1/startEGT/startFF |
| SHUTDOWN_CURVES | - | exponentials | FlyByWire | Polynomials_A32NX::shutdownN1/N2/EGT |
| RUN_FF_EGT | - | polynomials | FlyByWire | Polynomials_A32NX::correctedFuelFlow/correctedEGT |
| OIL_PRESSURE_CURVE | - | polynomial | FlyByWire | Polynomials_A32NX::oilPressure |
| THRUST_LIMIT_TABLES | - | table | FlyByWire | ThrustLimits_A32NX: TO, GA, CLB, MCT, FLEX and bleed corrections |
| THRUST_LEVER_TO_N1 | - | table | FlyByWire | FadecComputer: 0 idle, 25 CLB, 35 FLX/MCT, 45 TOGA, -6 reverse idle, -20 max reverse |
| RATED_THRUST_LBF | 27120 | lbf | FlyByWire | engines.cfg static_thrust; engine rating of this airframe unverified |
| STATIC_THRUST_CURVE | - | table | FlyByWire | engines.cfg n1_and_mach_on_thrust_table, Mach 0 column (flight simulator data, not CFM) |
| THRUST_PRESSURE_SCALING | - | table | PROVISIONAL | trainer assumption: thrust in proportion to air pressure |
| REVERSE_SHARE_OF_TOGA | 0.813 | ratio | FlyByWire | THRUST_LIMIT_REVERSE_PERCENTAGE_TOGA |
| REVERSE_IDLE_ABOVE_IDLE | 1 | % N1 | FlyByWire | FadecComputer; FCOM DSC-70-20: slightly above forward idle |
| REVERSER_DEPLOY_IDLE_AT | 0.78 | ratio | PROVISIONAL | FCOM DSC-70-70 (CFM56/PW text); not confirmed for LEAP-1A |
| REVERSER_DEPLOY_FULL_AT | 0.9 | ratio | PROVISIONAL | FCOM DSC-70-70 (CFM56/PW text); not confirmed for LEAP-1A |
| REVERSER_STOWED_FULL_AT | 0.1 | ratio | PROVISIONAL | FCOM DSC-70-70 (CFM56/PW text); not confirmed for LEAP-1A |
| REVERSER_STOWED_IDLE_AT | 0.15 | ratio | PROVISIONAL | FCOM DSC-70-70 (CFM56/PW text); not confirmed for LEAP-1A |
| FLEX_TRANSITION_WAIT_S | 10 | s | FlyByWire | EngineControlA32NX |
| FLEX_TRANSITION_RATE | 0.2 | % N1/s | FlyByWire | EngineControlA32NX |
