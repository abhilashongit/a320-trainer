"""Builds breakers.json: every position of the overhead circuit breaker panel 49VU as the 3D model shows it.
Columns: id | group | label | amps | colour (G green = monitored by the ECAM, B black) | part number | supply | level | sources | text
level: sim   a system or screen in the trainer changes
       part  only some of what the real breaker feeds exists in the trainer
       none  what it feeds is not simulated: the breaker works and is monitored, nothing else changes
       blank the panel carries no label and no source names it
sources: M label, rating and colour read from FlyByWire's 3D panel; W FlyByWire's monitoring mask (all rows);
         A AviationHunt breaker table (part number); Q the LEAP-1A training manual's 49VU picture;
         F FCOM, with the page; P provisional: the trainer's own reading"""
import json, sys
T = """
A01|ENGINE|1 HP FUEL SOV|3|G|1KC1|DC_ESS|sim|M A Q F:PRO-ABN-ELEC DC ESS BUS FAULT; PRO-ABN-ENG engine not shutting down|ENG MASTER 1 OFF no longer closes the HP fuel valve. The LP valve starves the engine instead, within 2 min 30 s.
A02|ENGINE|2 HP FUEL SOV|3|G|1KC2|DC_ESS|sim|M A Q F:PRO-ABN-ELEC DC ESS BUS FAULT; PRO-ABN-ENG engine not shutting down|ENG MASTER 2 OFF no longer closes the HP fuel valve. The LP valve starves the engine instead, within 2 min 30 s.
A03|ENGINE|1 & 2 IGN SYS A|5|G|1JH|AC_ESS|sim|M A Q F:DSC-70-80-30|Igniter A is dead on both engines. A start on igniter A does not light; the FADEC tries once more with both.
A04|ENGINE|1 FADEC A & EIU 1|15|G|2KS1|DC_ESS|sim|M A Q F:PRO-ABN-ENG EIU FAULT; P:supply|FADEC 1 runs on channel B alone (DC BUS 2). EIU 1 is lost: engine 1 cannot be started and has no reverser; a running engine runs on. A/THR and minimum idle are lost too, but the trainer has neither.
A05|ENGINE|2 FADEC A & EIU 2|15|G|2KS2|DC_ESS|sim|M A Q F:PRO-ABN-ENG EIU FAULT; PRO-ABN-ELEC DC ESS BUS FAULT (EIU 2)|FADEC 2 runs on channel B alone (DC BUS 2). EIU 2 is lost: engine 2 cannot be started and has no reverser; a running engine runs on. A/THR and minimum idle are lost too, but the trainer has neither.
A06|ENGINE|1 FIRE DET LOOP A|3|B|7WD1|DC_ESS|none|M A Q F:PRO-ABN-ELEC DC ESS BUS FAULT|Engine 1 fire detection keeps working on loop B alone.
A07|ENGINE|2 FIRE DET LOOP B|3|B|8WD2|DC_ESS|none|M A Q F:PRO-ABN-ELEC DC ESS BUS FAULT|Engine 2 fire detection keeps working on loop A alone.
A08|FUEL|LP VALVE MOT 1 ENG 1|3|G|1QG|DC_ESS|sim|M A Q F:DSC-28-10-30; P:second motor on DC BUS 2|The LP valve of engine 1 moves on motor 2 only (DC BUS 2). With DC BUS 2 off as well, it stays where it is.
A09|FUEL|LP VALVE MOT 1 ENG 2|3|G|2QG|DC_ESS|sim|M A Q F:DSC-28-10-30; P:second motor on DC BUS 2|The LP valve of engine 2 moves on motor 2 only (DC BUS 2). With DC BUS 2 off as well, it stays where it is.
A10|FUEL|XFR VALVE 1 WING L|3|G|1QP|DC_ESS|none|M A Q P:supply|Left transfer valve 1 stays put. The second valve still transfers.
A11|FUEL|XFR VALVE 1 WING R|3|G|2QP|DC_ESS|none|M A Q P:supply|Right transfer valve 1 stays put. The second valve still transfers.
A12|FUEL|X FEED VALVE MOT 1|3|G|2QE|DC_ESS|sim|M A Q F:DSC-28-10-30|The crossfeed valve moves on motor 2 only (DC BUS 2). With DC BUS 2 off as well, it stays where it is.
A13|FUEL|FQI CHAN 1|3|B|1QT|DC_ESS_SHED|none|M A Q F:DSC-28-10-80; PRO-ABN-RESET (A13)|Fuel quantity runs on channel 2. The figures stay on the ECAM.
A14|FUEL|SMOKE CONFIG PUMP CTL|3|G|55QA|DC_ESS|sim|M A Q|With GEN 1 LINE off, wing tank pumps 1 stop: they no longer get their direct feed from generator 1.
B01|AUTO FLT|MCDU 1|3|G|11CA1|AC_ESS_SHED|sim|M A Q F:PRO-ABN-RESET (B1)|The captain's MCDU goes blank.
B02|AUTO FLT|FMGC 1|7.5|G|10CA1|DC_ESS_SHED|sim|M A Q F:PRO-ABN-RESET (B2)|FMGC 1 is off: flight director 1 goes, and the captain's ND takes its map from FMGC 2.
B03|AUTO FLT|FAC 1 26VAC|3|G|14CC1|AC_ESS|sim|M A Q F:PRO-ABN-AUTO_FLT (B03, B04); P:shown as a whole FAC 1 fault|FAC 1 loses its 26 V reference. The FCOM names yaw damper 1, rudder trim 1 and rudder travel limiter 1 with this supply; the trainer shows FAC 1 FAULT.
B04|AUTO FLT|FAC 1 28VDC|10|G|5CC1|DC_ESS_SHED|sim|M A Q F:PRO-ABN-AUTO_FLT (B03, B04)|FAC 1 is off: FAULT light and ECAM alert.
B05|AUTO FLT|FCU 1|3|G|9CA1|DC_ESS|sim|M A Q F:PRO-ABN-RESET (B05); PRO-ABN-ELEC DC ESS BUS FAULT (FCU 1)|FCU channel 1 is off. Channel 2 (DC BUS 2) keeps the panel alive; without it the FCU goes dark.
B06|FLIGHT CONTROLS|SLT CTL & MONG SYS 1|7.5|B|5CV|DC_ESS|sim|M A Q F:DSC-27-30 (one SFCC: half speed)|SFCC 1 loses its slat channel: slats move at half speed. The ECAM has no message for it here.
B07|FLIGHT CONTROLS|FLP CTL & MONG SYS 1|7.5|B|6CV|DC_ESS|sim|M A Q F:DSC-27-30 (one SFCC: half speed)|SFCC 1 loses its flap channel: flaps move at half speed. The ECAM has no message for it here.
B08|FLIGHT CONTROLS|SEC 1 NORM SPLY|7.5|G|21CE1|DC_ESS|sim|M A Q|SEC 1 is off: FAULT light and ECAM alert.
B09|FLIGHT CONTROLS|THS ACTR MOT 2|5|B|19CE2|DC_ESS|none|M A Q F:DSC-27-10-20|Pitch trim motor 2 is off. Motor 1 does the work in normal law; ELAC 1 uses motor 2.
B10|FLIGHT CONTROLS|FCDC 1 SPLY|3|B|20CE1|DC_ESS_SHED|sim|M A Q F:PRO-ABN-ELEC DC ESS SHED|FCDC 1 is off: ECAM alert. FCDC 2 keeps the warnings and the F/CTL page alive.
B11|FLIGHT CONTROLS|ELAC 1 NORM SPLY|7.5|G|15CE1|DC_ESS|sim|M A Q|ELAC 1 is off: FAULT light and ECAM alert. ELAC 2 takes over.
B12|FLIGHT CONTROLS|SLT FLP 1 POS IND|3|G|1CN|DC_ESS|none|M A Q P:effect|The first of two slat and flap position signals is lost. The indication stays.
B13|||5|G|||blank|M|No label on the panel, and no source names it.
B14|APU|FUEL BLOW OFF PUMP|3|B|2QC|AC_ESS_SHED|none|M A Q F:PRO-ABN-ELEC AC ESS SHED (APU fuel pump)|The APU fuel pump loses its AC ESS SHED feed. It only runs when the tanks give the APU no pressure.
C01|ANTI ICE|WING MONG|3|G|1DL|DC_ESS_SHED|none|M A Q F:PRO-ABN-ELEC DC ESS SHED (WING A. ICE)|Wing anti-ice is no longer monitored.
C02|ANTI ICE|WING CTL|3|B|2DL|DC_ESS_SHED|sim|M A Q F:PRO-ABN-ELEC DC ESS SHED (WING A. ICE)|The wing anti-ice valves stay closed, whatever the pushbutton says.
C05|AIR COND|CIDS SDF DIR 1 ESS|5|B|15WH|DC_ESS_SHED|none|M A F:DSC-26-50-10; P:effect|One essential supply of the cargo smoke detection (CIDS 1).
C06|AIR COND|CIDS SDF DIR 2 ESS|5|B|18WH|DC_ESS_SHED|none|M A F:PRO-ABN-RESET (C06); P:effect|One essential supply of the cargo smoke detection (CIDS 2).
C09|L/G|LGCIU SYS 1|7.5|G|1GA|DC_ESS|sim|M A Q F:PRO-ABN-RESET (C09)|LGCIU 1 is off: ECAM alert, no reverser 1, and the GPWS is to be switched off. The real aircraft also has a ground supply, Q34 behind the first officer.
C10|L/G|ABCU & Y BRK PRESS IND|3|B|61GG|DC_ESS|sim|M A F:PRO-ABN-ELEC DC ESS BUS FAULT (BRK PRESS indicator)|The brake and accumulator pressure gauge drops to zero. The alternate braking control (ABCU) shares this breaker; that part is not simulated.
C11|HYD|HYD PRESS XMTR|3|G|1841GN|DC_ESS|none|M A Q P:supply|Hydraulic pressure transmitters are off. The HYD page keeps its figures in the trainer.
C12|HYD|HYD PWR B WARN & CTL|3|B|2702GJ|DC_ESS|sim|M A Q F:PRO-ABN-ELEC DC ESS BUS FAULT (B ELEC PUMP)|The blue electric pump stops: blue hydraulic pressure falls.
C13|HYD|FIRE VALVE G ENG 1|3|G|1703GK|DC_ESS|sim|M A Q F:PRO-ABN-ELEC DC ESS BUS FAULT|The green fire valve stays open when ENG 1 FIRE is pushed.
C14|HYD|FIRE VALVE Y ENG 2|3|G|3702GD|DC_ESS|sim|M A Q F:PRO-ABN-ELEC DC ESS BUS FAULT|The yellow fire valve stays open when ENG 2 FIRE is pushed.
D01|ANTI ICE|RAIN RPLNT CAPT|3|B|1DB1|DC_ESS|none|M A Q F:PRO-ABN-ELEC DC ESS BUS FAULT|No rain repellent on the captain's side.
D02|ANTI ICE|PROBES PITOT 1|3|B|3DA1|AC_ESS|none|M A Q F:PRO-ABN-ELEC AC ESS BUS FAULT (CAPT PITOT)|The captain's pitot is no longer heated.
D03|ANTI ICE|PROBES PHC 1|3|G|2DA1|DC_ESS|none|M A Q Q:fail-safe heating|Careful: the captain's probes heat up by themselves when this computer loses power.
D04|ANTI ICE|PROBES AOA 1|7.5|B|4DA1|AC_ESS_SHED|none|M A Q F:PRO-ABN-ELEC AC ESS SHED (CAPT AOA heat)|The captain's angle of attack probe is no longer heated.
D05|AIR COND|AVNCS VENT CTL|3|B|5HQ|DC_ESS|none|M A Q F:PRO-ABN-ELEC DC ESS BUS FAULT|Avionics ventilation control. The fans keep running in the trainer.
D06|AIR COND|AVNCS VENT CTL|7.5|B|6HQ|DC_ESS|none|M A Q F:PRO-NOR-SUP-ADVWXR (D06)|Avionics ventilation computer (AEVC). The fans keep running in the trainer.
D07|AIR COND|TEMP CTL IND|3|B|58HH|DC_ESS|none|M A P:supply|Temperature control indication. The COND page stays in the trainer.
D08|AIR COND|TEMP CTL SYS 1 CHAN B 28VDC|10|B|52HH|DC_ESS|sim|M A|Pack controller 1 loses channel B: ECAM alert. Channel A carries on.
D09|AIR COND|CAB PRESS CTL 1|3|B|1HL|DC_ESS|sim|M A Q F:PRO-ABN-ELEC DC ESS BUS FAULT (CAB PR 1)|Cabin pressure system 1 is off: ECAM alert. System 2 takes over.
D10|AIR COND|RAM AIR INLET|3|G|1HZ|DC_ESS|sim|M A Q F:PRO-ABN-ELEC DC ESS BUS FAULT|The emergency ram air inlet stays where it is, whatever the RAM AIR button says.
D11|AIR BLEED|ENG 1 MONG|5|B|2HA1|DC_ESS_SHED|sim|M A Q F:PRO-ABN-ELEC DC ESS SHED (BMC 1)|Bleed computer 1 is off. Bleed computer 2 takes over.
D12|AIR BLEED|ENG 1 CTL|3|G|3HA1|DC_ESS_SHED|sim|M A Q P:the valve follows FlyByWire's model|ENG 1 BLEED OFF no longer closes the bleed valve: without electric control it opens with the pressure of the engine.
D13|AIR BLEED|X FEED VALVE BAT|3|G|2HV|DC_ESS_SHED|sim|M A Q F:PRO-ABN-ELEC DC ESS SHED (X BLEED man ctl)|The X BLEED selector no longer moves the valve by hand. AUTO still works.
D14|HYD|RAT CTL|5|G|2801GE|HOT_1|sim|M A P:which solenoid|RAT MAN ON on the hydraulic panel does nothing. MAN ON on the EMER ELEC panel still works.
E01|EIS|ND CAPT SPLY|5|G|12WT1|AC_ESS_SHED|sim|M A Q F:PRO-ABN-ELEC AC ESS SHED|The captain's ND goes dark.
E02|EIS|ND CAPT SWTG|3|G|23WT1|AC_ESS_SHED|sim|M A Q|The captain's ND cannot take another picture: no PFD or system page moves to it.
E03|EIS|PFD CAPT SPLY|5|G|11WT1|AC_ESS|sim|M A Q F:PRO-ABN-ELEC AC ESS BUS FAULT; DSC-31-05-60|The captain's PFD goes dark. Its picture moves to the ND.
E04|EIS|PFD CAPT SWTG|3|G|22WT1|AC_ESS|none|M A Q|The captain's PFD cannot take another picture. The normal picture stays.
E05|EIS|ECAM DU UPPER SPLY|5|G|13WT1|AC_ESS|sim|M A Q F:PRO-ABN-ELEC AC ESS BUS FAULT; DSC-31-05-60|The upper ECAM screen goes dark and the E/WD moves to the lower one. Hold a page key to see that page.
E06|EIS|ECAM DU UPPER SWTG|3|G|24WT1|AC_ESS|none|M A Q|The upper ECAM screen cannot take another picture. The normal picture stays.
E07|EIS|DMC 3 SWTG|3|G|21WT3|AC_ESS|sim|M A Q P:effect|DMC 3 can no longer stand in for DMC 1.
E09|EIS|DMC 1 SWTG|3|G|21WT1|AC_ESS|sim|M A Q P:effect|DMC 1 can no longer hand over to DMC 3.
E10|EIS|DMC 3 STBY SPLY|3|G|14WT1|AC_ESS|sim|M A Q F:PRO-NOR-SUP-FUEL (E10)|DMC 3 has only its normal supply (AC BUS 1).
E11|EIS|DMC 1 SPLY|5|G|10WT1|AC_ESS|sim|M A Q F:PRO-NOR-SUP-FUEL (E11); DSC-31-05-50|Captain's PFD and ND and the upper ECAM show a diagonal line until EIS DMC is set to CAPT 3. The ECAM has no DMC message here.
E12|EIS|ECAM CTL PNL|3|G|15WT|DC_ESS|sim|M A Q F:PRO-ABN-ELEC DC ESS BUS FAULT|The ECAM control panel is dead. CLR, RCL, STS, EMER CANC and ALL are hard-wired and still work.
E13|COM|CVR CTL|3|B|4RK|AC_ESS_SHED|none|M A Q F:PRO-ABN-ELEC AC ESS SHED (CVR)|Cockpit voice recorder control is off.
E14|COM|CVR DC SPLY|3|B|2RK|DC_ESS_SHED|none|M A F:PRO-ABN-ELEC AC ESS SHED (CVR); P:supply|The cockpit voice recorder is off.
F01|FWS|FWC 1 SPLY|3|B|3WW|AC_ESS|sim|M A Q F:PRO-ABN-RESET (F01)|Flight warning computer 1 is off. Pushed back in, it tests itself for 50 s.
F02|SDAC|1 26VAC SYNC AC ESS BUS|3|B|5WV|AC_ESS|none|M A Q|Reference signal for SDAC 1.
F03|SDAC|2 26VAC SYNC AC ESS BUS|3|B|6WV|AC_ESS|none|M A Q|Reference signal for SDAC 2.
F04|SDAC|1 SPLY|3|B|3WV|AC_ESS|sim|M A Q F:PRO-ABN-ELEC AC ESS BUS FAULT (SDAC 1)|SDAC 1 is off: FWS SDAC 1 FAULT. SDAC 2 carries on.
F05|SDAC|1 & 2 28VDC ESS BUS|3|B|12WV|DC_ESS|none|M A Q|28 V inputs of both SDACs.
F06|NAV & PROBES|ADIRU 1 115VAC|3|B|4FP1|AC_ESS|sim|M A Q F:DSC-34 ON BAT light|ADIRU 1 runs on the battery: the ON BAT light comes on. The horn outside is not heard here.
F07|NAV & PROBES|ADIRU 1 & AOA 1 26VAC|3|B|5FP1|AC_ESS|sim|M A Q F:PRO-ABN-ELEC AC ESS BUS FAULT (ADR 1)|ADR 1 is lost: its FAULT light, and speed and altitude flags on the captain's PFD. IR 1 carries on. The ECAM has no message for it here.
F08|||3|G|||blank|M|No label on the panel, and no source names it.
F09|NAV & PROBES|ADIRU 3 SWTG SPLY|3|B|8FP|AC_ESS|none|M A Q|Standby supply of ADIRU 3. Nothing changes while AC BUS 1 is on.
F10|LOUDSPEAKER|CAPT LOUD SPKR|3|B|5WW|DC_ESS|sim|M A Q F:PRO-ABN-ELEC DC ESS BUS FAULT (left loudspeaker)|The captain's loudspeaker is silent. Warnings come from the first officer's side.
F11|CLOCK|CLOCK NORM SPLY|3|B|6FS|DC_ESS|sim|M A Q|The clock display goes off.
F12|NAV|STBY INST|3|B|5FN|DC_ESS|sim|M A|The standby instrument (ISIS) goes dark.
G01|COM|CIDS DIR ESS 1|5|G|150RH|DC_ESS|none|M A F:PRO-ABN-RESET (G01)|Cabin intercom director 1 loses its essential supply. Its second one, M05 on 121VU, remains.
G02|COM|CIDS DIR ESS 2|5|G|157RH|DC_ESS|none|M A F:PRO-ABN-RESET (G02)|Cabin intercom director 2 loses its essential supply. Its second one, M06 on 121VU, remains.
G03|COM|CIDS DEU B ESS|7.5|G|153RH|DC_ESS|none|M A Q|Cabin intercom units at the attendant stations.
G06|COM|ACP CAPT / SELCAL / INT 1|3|B|4RN|DC_ESS|sim|M A Q F:PRO-ABN-ELEC DC ESS BUS FAULT (ACP 1+2)|The captain's audio control panel goes dark.
G07|COM|ACP F/O / INT 2 / AUDIO 3 & 5|3|B|5RN|DC_ESS|sim|M A Q F:PRO-ABN-ELEC DC ESS BUS FAULT (ACP 1+2)|The first officer's audio control panel goes dark.
G08|COM|INT 1+2|3|B|9RN|DC_ESS|none|M A Q F:PRO-ABN-ELEC DC ESS BUS FAULT (flight interphone)|No flight interphone.
G09|COM|VHF 1|10|B|2RC1|DC_ESS|none|M A Q F:PRO-ABN-COM (G09)|VHF 1 is off. Use VHF 2 or 3.
G10|COM|RMP 1|3|B|2RG1|DC_ESS|sim|M A Q F:PRO-ABN-ELEC DC ESS BUS FAULT (RMP 1)|The captain's radio panel goes dark.
G11|COM|ATC 1|5|B|5SH1|AC_ESS_SHED|sim|M A Q F:PRO-ABN-ELEC AC ESS SHED (ATC 1)|Transponder 1 is off: its code window goes dark and ATC FAIL comes on. Select ATC 2.
G12|NAV|MMR/VOR 1|3|G|42RT1|AC_ESS|sim|M A Q F:PRO-ABN-ELEC AC ESS BUS FAULT (LS 1, VOR 1)|VOR 1 and ILS 1 receive nothing. GPS 1 is in the same box, but the trainer keeps the GPS position.
G14|NAV|DME 1|3|G|1SD1|AC_ESS_SHED|sim|M A Q F:PRO-ABN-ELEC AC ESS SHED (DME 1)|No DME 1 distance.
H01|COM|CIDS FWD ATTND PNL ESS|3|B|171RH|DC_ESS|none|M A|One supply of the forward attendant panel. It has another, M14 on 121VU.
H02|HYD|Y HYD PMP ENG 2 ALTN|3|B||DC_ESS|sim|M F:FlyByWire yellow pump, second control supply|Second control supply of the engine 2 pump. Nothing changes while DC BUS 2 is on.
H03|LIGHTING|XFMR 115V.5V ESS BUS|5|B|29LP|AC_ESS|none|M A Q|Lettering lights on the essential bus.
H04|LIGHTING|ICE IND & STBY COMP LT|3|B|1LF|DC_ESS|none|M A Q F:PRO-ABN-ELEC DC ESS BUS FAULT|Standby compass and ice indicator lights are off.
H05|LIGHTING|EMER LT CABIN|7.5|G|1WL|DC_ESS|none|M A Q|Cabin emergency lights, first circuit.
H06|LIGHTING|EMER LT CABIN|7.5|G|2WL|DC_ESS|none|M A Q|Cabin emergency lights, second circuit.
H07|LIGHTING|EMER LT CABIN|3|G|79WL|DC_ESS|none|M A Q|Cabin emergency lights, control.
H08|LIGHTING|EMER LT CKPT DOME|3|B|1LE|DC_ESS|sim|M A Q|The right dome light goes out.
H10|ELEC|LT CTL|3|G|13XG|DC_ESS|none|M A Q P:read from its label|Light control of the electrical panel.
H11|ELEC|AC BUS 8XP MONG|3|B|6XH|AC_ESS_SHED|none|M A Q P:supply|Monitoring of the shedding bus 8XP.
H12|||3|B|||blank|M|No label on the panel, and no source names it.
H13|||3|G|||blank|M|No label on the panel, and no source names it.
H14|NAV|ADF 1|3|G|1RP1|AC_1|sim|M A Q P:supply, the FCOM lists ADF 1 under AC BUS 1|ADF 1 receives nothing.
HA01|OXYGEN|CREW OXY SPLY|3|G|1HT|DC_ESS_SHED|sim|M A Q P:supply, the FCOM has the valve lost on batteries alone|The crew oxygen valve cannot be moved: the DOOR page keeps showing it as it was.
HA02|OXYGEN|PASSENGER CTL & WARN|3|G|1WR|DC_ESS_SHED|none|M A Q|Passenger oxygen control and warning. The SYS ON light works on.
HA03|OXYGEN|PASSENGER CTL & WARN|3|G|2WR|DC_ESS_SHED|none|M A Q F:PRO-ABN-ELEC DC ESS SHED (auto drop out)|Passenger oxygen control and warning. The SYS ON light works on.
HA04|OXYGEN|PASSENGER CTL & WARN|3|G|3WR|DC_ESS_SHED|none|M A Q|Passenger oxygen control and warning. The SYS ON light works on.
HA05|OXYGEN|PASSENGER ACTUATION|3|G|4WR|AC_ESS_SHED|none|M A Q F:PRO-ABN-ELEC AC ESS SHED (oxygen masks)|One group of passenger oxygen mask latches.
HA06|OXYGEN|PASSENGER ACTUATION|3|G|5WR|AC_ESS_SHED|none|M A Q F:PRO-ABN-ELEC AC ESS SHED (oxygen masks)|One group of passenger oxygen mask latches.
HA07|OXYGEN|PASSENGER ACTUATION|3|G|6WR|AC_ESS_SHED|none|M A Q F:PRO-ABN-ELEC AC ESS SHED (oxygen masks)|One group of passenger oxygen mask latches.
HA08|OXYGEN|PASSENGER ACTUATION|3|G|7WR|AC_ESS_SHED|none|M A Q F:PRO-ABN-ELEC AC ESS SHED (oxygen masks)|One group of passenger oxygen mask latches.
HA09|COM|CIDS DEU A ESS L FWD|7.5|G|159RH|DC_ESS|none|M A|Cabin loudspeakers and signs, forward left.
HA10|COM|CIDS DEU A ESS R FWD|7.5|G|158RH|DC_ESS|none|M A|Cabin loudspeakers and signs, forward right.
HA11|COM|CIDS DEU A ESS L AFT|7.5|G|179RH|DC_ESS|none|M A|Cabin loudspeakers and signs, aft left.
HA12|COM|CIDS DEU A ESS R AFT|7.5|G|172RH|DC_ESS|none|M A|Cabin loudspeakers and signs, aft right.
HA14|COM|HF 1|5|B|1RE1|AC_ESS_SHED|none|A Q F:PRO-ABN-COM (HA 14)|HF 1 is off.
"""
MASK={'A':0x2f9f,'B':0x1c9f,'C':0x3501,'D':0x3a04,'E':0xf7f,'F':0x80,'G':0x2807,'H':0x3270,'HA':0xfff}
out=[]
for line in T.strip().splitlines():
    f=line.split('|'); assert len(f)==10,(len(f),line)
    i,group,label,amps,col,fin,bus,level,src,text=f
    row=i.rstrip('0123456789');c=int(i[len(row):])
    green=bool(MASK[row]>>(c-1)&1); assert green==(col=='G'),i
    out.append(dict(id=i,node=f'CB_49VU_{row}_{c}',row=row,column=c,group=group,label=label,amps=float(amps),monitored=green,fin=fin,supply=bus,level=level,sources=src,text=text))
json.dump(out,open(sys.argv[1],'w'),indent=1,ensure_ascii=False)
from collections import Counter
print(len(out),Counter(o['level'] for o in out),Counter(o['row'] for o in out))
