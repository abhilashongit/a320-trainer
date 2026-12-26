"""Every state of the PFD: sets it on the real page, checks the words and colours FCOM asks for, and takes its picture."""
from values import *
import sys

C = dict(w='#f2f5f6', g='#3fe46c', c='#35cdf0', a='#ff9d1e', m='#f07df2', y='#eef03a', r='#ff2b3a')
TO = {**CRUISE, **PARKED, 'LGCIU_1_NOSE_GEAR_COMPRESSED': 1, 'GENERAL ENG COMBUSTION:1': 1, 'GENERAL ENG COMBUSTION:2': 1, 'FWC_FLIGHT_PHASE': 3, 'FMGC_FLIGHT_PHASE': 1,
      'AIRLINER_V1_SPEED': 131, 'AIRLINER_VR_SPEED': 136, 'AIRLINER_TO_FLEX_TEMP': 58, 'FCU_ATS_FMA_DISCRETE_WORD': BITS(13), 'FCU_ATS_DISCRETE_WORD': BITS(13),
      **fg(spd=141, roll=0, pitch=-9, yaw=1, w1=(15,), w2=(11, 20), w3=(24, 14), w4=(13,), w5=(19,)), **adirs(speed=96, heading=302, track=302)}
CLIMB = {**CRUISE, **adirs(pitch=8, speed=262, mach=.52, alt=14300, vs=2100, roll=0, heading=89, track=93), 'FWC_FLIGHT_PHASE': 6, 'FMGC_FLIGHT_PHASE': 2, 'FCU_ATS_FMA_DISCRETE_WORD': BITS(14),
         **fg(spd=290, w1=(11,), w2=(12,), w3=(12,), w4=(12, 13), roll=0, pitch=-1), 'FCU_SELECTED_ALTITUDE': W(24000)}
DESC = {**CRUISE, **adirs(pitch=-1.5, speed=286, mach=.71, alt=25400, vs=-1900), 'FMGC_FLIGHT_PHASE': 4, 'FCU_ATS_FMA_DISCRETE_WORD': BITS(16),
        **fg(spd=288, high=308, low=268, w1=(12,), w2=(12,), w3=(12,), w4=(12, 13), w5=(19,)), 'FCU_SELECTED_ALTITUDE': W(9000)}
UN = lambda *b: {'TRAINER_PFD_STATES': sum(1 << i for i in b)}
w7 = lambda *b: fg(w7=b)
A = APPROACH

# title, base, changes, seconds to let pass, words that must be there ("text:colour"), words that must not
S = [
 ('Parked, engines off', PARKED, {}, 12, 'QNH:w 1013:c 7000:c 1FD2:w 100:c -4:a', 'ATT ALT HDG'),
 ('Take-off roll, flex', TO, {}, 4, 'MAN:w FLX:w +58:c SRS:g RWY:g CLB:c NAV:c 1FD2:w A/THR:c', ''),
 ('Take-off, V1 above the scale', TO, adirs(speed=60), 4, '131:c', ''),
 ('Climb, alpha/numeric Mach', CLIMB, {}, 12, 'THR CLB:g CLB:g NAV:g ALT:c .520:g FL240:c STD:c 21:g', ''),
 ('Cruise', CRUISE, {}, 12, 'MACH:g ALT CRZ:g NAV:g AP1+2:w .782:g', 'ILS'),
 ('Descent, ECON speed range', DESC, {}, 12, 'THR IDLE:g DES:g NAV:g ALT:c', ''),
 ('Final approach, ILS', A, {}, 12, 'SPEED:g G/S:g LOC:g CAT 3:w DUAL:w BARO:w 1480:c LJB:m 110:m .50:m 3:m .4:m NM:c ILS:m', ''),
 # attitude
 ('Bank 35 degrees', CLIMB, adirs(roll=-35, pitch=6), 12, 'CLB:g', ''),
 ('Unusual: bank 58', CLIMB, adirs(roll=58, pitch=4), 12, '', 'CLB NAV'),
 ('Unusual: nose up 38', CLIMB, adirs(pitch=38), 12, '30:w 50:w', 'CLB'),
 ('Unusual: nose down 32', CLIMB, adirs(pitch=-32), 12, '30:w', 'CLB'),
 ('Protections lost', CLIMB, {**both('FCDC_#_DISCRETE_WORD_1', BITS(13, 24)), **adirs(pitch=18)}, 12, '', ''),
 ('Sideslip target, engine out', CLIMB, {**fac(beta=5, target=1)}, 12, '', ''),
 ('Sidestick order on ground', {**PARKED, 'GENERAL ENG COMBUSTION:1': 1}, {**both('FCDC_#_CAPT_PITCH_COMMAND', W(6)), **both('FCDC_#_CAPT_ROLL_COMMAND', W(-8))}, 12, '', ''),
 # guidance
 ('Yaw bar, flight director', TO, {**fg(yaw=-6, roll=3, pitch=-8)}, 4, 'SRS:g', ''),
 ('TRK FPA: bird and director', A, {'FCU_DISCRETE_WORD_1': BITS(25), **eis(29), **fg(w1=(18,), w2=(17,), w3=(), roll=6, pitch=2), 'FCU_SELECTED_FPA': W(-3.0), 'FCU_SELECTED_TRACK': W(312)}, 12, 'FPA:g -3.0°:c TRK:g', 'TRACK'),
 ('FD off: heading on horizon', A, {**eis(29, 23), 'FCU_SELECTED_HEADING': W(318), **fg(w4=()), 'FCU_DISCRETE_WORD_2': BITS(26, 27)}, 12, '', 'FD 1FD2'),
 ('Speed target off scale low', A, fg(spd=80), 12, '080:m', ''),
 # speed
 ('Low speed, normal law', A, {**adirs(speed=121), **fac(vls=128, prot=117, max=108)}, 12, '', ''),
 ('Low speed, alternate law', A, {**adirs(speed=121), **fac(vls=128, stall=113), **both('FCDC_#_DISCRETE_WORD_1', BITS(13, 24))}, 12, '', ''),
 ('F speed, VFE next', A, {**adirs(speed=165), **fac(f=148, vmax=185, next=177, vls=130), **fg(spd=170)}, 12, 'F:g', ''),
 ('S speed, selected target', A, {**adirs(speed=190), **fac(s=186, vmax=215, next=200, vls=150), **fg(spd=195, w5=(20,))}, 12, 'S:g', ''),
 ('Green dot, trend', CLIMB, {**adirs(speed=225), **fac(dot=218, trend=14, vmax=290)}, 14, '', ''),
 ('Autobrake deceleration', {**TO, 'FWC_FLIGHT_PHASE': 9}, {'AUTOBRAKES_DECEL_LIGHT': 1, 'AUTOBRAKES_ACTIVE': 1, 'AUTOBRAKES_ARMED_MODE': 2, 'FCU_ATS_FMA_DISCRETE_WORD': W(0), 'FCU_ATS_DISCRETE_WORD': W(0), **fg(w1=(), w2=(26,), w4=(12, 13), w3=(), spd=None), **adirs(speed=88)}, 4, 'DECEL:g BRK MED:g ROLL OUT:g', ''),
 # altitude
 ('Target on the scale', CLIMB, {**adirs(alt=23700), **eis(28)}, 12, '240:c', ''),
 ('Constraint, magenta', CLIMB, {**eis(29), **fg(cst=14000), **both('FM#_TRANS_ALT', W(18000)), 'FCU_LEFT_EIS_DISCRETE_WORD_1': BITS(11)}, 12, '14000:m ALT:m QNH:w 29.92:c', ''),
 ('Below MDA', A, {**adirs(alt=1450), 'RA_1_RADIO_ALTITUDE': W(180), 'RA_2_RADIO_ALTITUDE': W(180), 'FWC_FLIGHT_PHASE': 7}, 12, '4:a', '4:g'),
 ('Landing elevation, ground', A, {**adirs(alt=1500), 'RA_1_RADIO_ALTITUDE': W(230), 'RA_2_RADIO_ALTITUDE': W(230), 'FWC_FLIGHT_PHASE': 7}, 12, '230:a', ''),
 ('Radio minimum reached: DH', A, {**adirs(alt=1465), **both('FM#_MINIMUM_DESCENT_ALTITUDE', NONE), **both('FM#_DECISION_HEIGHT', W(200)), 'RA_1_RADIO_ALTITUDE': W(192), 'RA_2_RADIO_ALTITUDE': W(192), 'FWC_FLIGHT_PHASE': 7}, 12, 'DH:a RADIO:w 200:c 190:a', ''),
 ('Flare, one foot steps', A, {**adirs(alt=1280, pitch=5), 'RA_1_RADIO_ALTITUDE': W(8), 'RA_2_RADIO_ALTITUDE': W(8), 'FWC_FLIGHT_PHASE': 7, **fg(w1=(25,), w4=(14, 25, 12, 13), yaw=2)}, 12, '8:a FLARE:g', 'LAND'),
 ('Metric altitude', CRUISE, {**adirs(pitch=2.4, roll=0, heading=89, track=93, speed=266, mach=.782, alt=35014, vs=0, fpa=0, drift=4), 'FCU_DISCRETE_WORD_1': BITS(20), 'FCU_SELECTED_ALTITUDE': W(37000)}, 12, '10670:g M:c 11280:c', ''),
 ('Below sea level, QFE', A, {**adirs(alt=-340), **eis(22), 'RA_1_RADIO_ALTITUDE': NONE, 'RA_2_RADIO_ALTITUDE': NONE}, 12, 'N:w E:w G:w QFE:w', ''),
 ('Profile ring, V/DEV', DESC, {'PFD_LINEAR_DEVIATION_ACTIVE': 1, 'PFD_TARGET_ALTITUDE': 25200}, 12, '', ''),
 ('Profile beyond 500 ft', DESC, {'PFD_LINEAR_DEVIATION_ACTIVE': 1, 'PFD_TARGET_ALTITUDE': 24200}, 12, '12:m', ''),
 ('Altitude alert, approaching', CLIMB, {**adirs(alt=23400), **both('FWC_#_DISCRETE_WORD_126', BITS(27))}, 12, '', ''),
 ('Altitude alert, leaving', CRUISE, {**adirs(alt=34700), **both('FWC_#_DISCRETE_WORD_126', BITS(26, 27))}, 12.1, '', ''),
 # vertical speed
 ('Steep descent below 1000 ft', A, {**adirs(vs=-1500, alt=2100), 'RA_1_RADIO_ALTITUDE': W(800), 'RA_2_RADIO_ALTITUDE': W(800)}, 12, '15:a', ''),
 ('Baro vertical speed', CLIMB, {**adirs(vs=None), **{f'ADIRS_ADR_{i}_BAROMETRIC_VERTICAL_SPEED': W(1800) for i in (1, 2, 3)}}, 12, '18:g', 'V'),
 ('TCAS: climb', CRUISE, {'TCAS_MODE_WORD': BITS(23), 'TCAS_VERTICAL_RESOLUTION_ADVISORY_WORD': W(float((1 << 23) | (4 << 17) | (15 << 10))), **w7(13, 18), **adirs(vs=300)}, 12, 'TCAS:g 03:r', ''),
 ('TCAS: do not climb', CRUISE, {'TCAS_MODE_WORD': BITS(23), 'TCAS_VERTICAL_RESOLUTION_ADVISORY_WORD': W(float((2 << 26))), **w7(13), **adirs(vs=0)}, 12, 'TCAS:g', ''),
 # heading
 ('Selected heading off scale', CLIMB, {'FCU_SELECTED_HEADING': W(180)}, 12, '180:c', ''),
 ('ILS course off scale', A, {**adirs(heading=250, track=249)}, 12, '302:m', ''),
 ('True reference', CRUISE, {'PUSH_TRUE_REF': 1}, 12, 'TRU:c', 'TRUE'),
 # deviations
 ('LOC and G/S beyond two dots', A, {'RADIO_RECEIVER_LOC_DEVIATION': 2.4, 'RADIO_RECEIVER_GS_DEVIATION': 1.2}, 12.2, '', ''),
 ('LOC excessive, CAT 3', A, {'RADIO_RECEIVER_LOC_DEVIATION': .5, 'RA_1_RADIO_ALTITUDE': W(400), 'RA_2_RADIO_ALTITUDE': W(400)}, 12.2, 'CAT 3:w', ''),
 ('Outer marker', A, {'MARKER BEACON STATE': 1}, 12.1, 'OM:c', ''), ('Middle marker', A, {'MARKER BEACON STATE': 2}, 12.1, 'MM:a', ''), ('Inner / airway marker', A, {'MARKER BEACON STATE': 3}, 12, 'AWY:w', 'IM'),
 ('Back course', A, {'FM1_BACKBEAM_SELECTED': 1, **fg(w2=(14,), w3=(19,), w1=(17,)), 'FCU_SELECTED_VERTICAL_SPEED': W(-700)}, 12, 'B/C:m LOC B/C:g V/S:g -700:c', 'G/S'),
 ('APPR armed, LS off', A, {**eis(29), **fg(w1=(19, 20), w2=(16,), w3=(16, 22, 20), w4=(12, 13))}, 12.1, 'LS:a LOC:c G/S:c HDG:g ALT:g CAT 1:w', ''),
 ('L/DEV', CRUISE, {'FMGC_L_LDEV_REQUEST': 1, 'FG_CROSS_TRACK_ERROR': .12}, 12, 'L/DEV:g', ''),
 ('V/DEV scale, FINAL APP', A, {**eis(29), **fg(w1=(23,), w2=(12,), w3=()), **UN(7), 'FM_VDEV': 60}, 12, 'V/DEV:g FINAL APP:g', ''),
 ('V/DEV wanted, LS on', A, UN(7), 12.1, 'V/DEV:a', ''),
 # annunciator
 ('MAN TOGA, go-around', A, {'FCU_ATS_FMA_DISCRETE_WORD': BITS(11), 'FCU_ATS_DISCRETE_WORD': BITS(13), **fg(w1=(16,), w2=(15,), w3=(24, 14)), 'FMGC_FLIGHT_PHASE': 6}, 12, 'MAN:w TOGA:w SRS:g GA TRK:g CLB:c NAV:c A/THR:c', ''),
 ('MAN GA SOFT', A, {**UN(9), 'FCU_ATS_FMA_DISCRETE_WORD': W(0), **fg(w1=(16,), w2=(15,), w3=(24, 14))}, 12, 'MAN:w GA SOFT:w', ''),
 ('MAN MCT, LVR CLB', CLIMB, {'FCU_ATS_FMA_DISCRETE_WORD': BITS(12, 22), 'FCU_ATS_DISCRETE_WORD': BITS(13), **fg(w1=(11, 14), w2=(16,))}, 12.1, 'MAN:w MCT:w LVR CLB:w OP CLB:g HDG:g', ''),
 ('MAN THR', CLIMB, {'FCU_ATS_FMA_DISCRETE_WORD': BITS(15), 'FCU_ATS_DISCRETE_WORD': BITS(13)}, 12, 'MAN:w THR:w', ''),
 ('Alpha floor', A, {'FCU_ATS_FMA_DISCRETE_WORD': BITS(17)}, 12.1, 'A.FLOOR:g', ''), ('TOGA LK', A, {'FCU_ATS_FMA_DISCRETE_WORD': BITS(18)}, 12.1, 'TOGA LK:g', ''),
 ('THR LK', CLIMB, {'ECU_1_MAINTENANCE_WORD_6': BITS(12)}, 12.1, 'THR LK:a', ''), ('LVR ASYM, THR MCT', CLIMB, {'FCU_ATS_FMA_DISCRETE_WORD': BITS(12, 21)}, 12, 'LVR ASYM:a THR MCT:g', ''),
 ('Autobrake MAX armed', PARKED, {'AUTOBRAKES_ARMED_MODE': 3}, 12, 'BRK MAX:c', ''), ('Autobrake LO armed', A, {'AUTOBRAKES_ARMED_MODE': 1}, 12, 'BRK LO:c', ''),
 ('Expedite, speed preselected', CLIMB, {**fg(w1=(11, 24), presel=280)}, 12, 'EXP CLB:g SPEED SEL:280:c', ''), ('Mach preselected', CLIMB, {**fg(mach=.78)}, 12, 'MACH SEL:.78:c', ''),
 ('V/S, speed not held', CLIMB, {**fg(w1=(17,), w2=(16,), w4=(12, 13, 29)), 'FCU_SELECTED_VERTICAL_SPEED': W(2500)}, 12.1, 'V/S:g +2500:c HDG:g', ''),
 ('Mode reversion (15 s box)', CLIMB, {**fg(w1=(11, 14), w2=(16,), w3=(18, 12))}, 12, 'OP CLB:g', ''),
 ('ALT*, LOC*', A, {**fg(w1=(19, 21), w2=(13,), w3=(22,))}, 12, 'ALT*:g LOC*:g G/S:c', 'LOC'), ('ALT CST, G/S*', A, {**fg(w1=(19, 20), cst=3000, w2=(12,), w3=(16,))}, 12, 'ALT CST:g LOC:c', ''),
 ('LAND, CAT 3 SINGLE', A, {**fg(w4=(14, 24, 12, 13)), 'RA_1_RADIO_ALTITUDE': W(350), 'RA_2_RADIO_ALTITUDE': W(350), 'RADIO_RECEIVER_LOC_DEVIATION': 0}, 12, 'LAND:g CAT 3:w SINGLE:w', ''), ('CAT 2, NO DH', A, {**fg(w4=(23, 13)), **both('FM#_EIS_DISCRETE_WORD_2', BITS(29)), **both('FMGC_2_DISCRETE_WORD_4', W(0))}, 12, 'CAT 2:w NO DH:w', ''),
 ('Messages: T/D, one FD off', CRUISE, {'PFD_MSG_TD_REACHED': 1, 'FCU_DISCRETE_WORD_2': BITS(27), 'FMGC_2_DISCRETE_WORD_4': BITS(13)}, 12, 'T/D REACHED:w AP1:w 1FD-:w', ''),
 ('Message: hold speed', CRUISE, {'PFD_MSG_SET_HOLD_SPEED': 1}, 12, 'SET HOLD SPEED:w', ''), ('Message: check speed mode', CRUISE, {'PFD_MSG_CHECK_SPEED_MODE': 1}, 12, 'CHECK SPEED MODE:w', ''),
 ('Message: TCAS armed', CRUISE, w7(12), 12, 'TCAS:c', ''), ('Message: RA inhibited', A, w7(24), 12, 'TCAS RA INHIBITED:w', ''),
 ('Direct law', A, both('FCDC_#_DISCRETE_WORD_1', BITS(15, 24)), 12, 'USE MAN PITCH TRIM:a', ''), ('Mechanical backup', A, both('FCDC_#_DISCRETE_WORD_1', BITS(24)), 12, 'MAN PITCH TRIM ONLY:r', ''),
 # warnings and flags
 ('Stall', A, {'FWC_1_DISCRETE_WORD_126': BITS(17), **adirs(speed=104, pitch=12)}, 12, 'STALL   STALL:r', ''), ('Windshear', A, {'EGPWS_ALERT_1_DISCRETE_WORD_2': BITS(15)}, 12, 'WINDSHEAR:r', ''),
 ('W/S AHEAD, caution', A, UN(1), 12, 'W/S AHEAD:a', ''), ('W/S AHEAD, warning', A, UN(2), 12, 'W/S AHEAD:r', ''),
 ('Runway too short', A, {'ROW_ROP_WORD_1': BITS(15)}, 12, 'RWY TOO SHORT:r', ''), ('Maximum braking', TO, {'ROW_ROP_WORD_1': BITS(11)}, 12, 'MAX REVERSE:r MAX BRAKING:r', ''), ('If wet: too short', A, {'ROW_ROP_WORD_1': BITS(14)}, 12, 'IF WET:RWY TOO SHORT:a', ''),
 ('Runway ahead', PARKED, {'OANS_WORD_1': BITS(11)}, 12.1, 'RWY AHEAD:y', ''),
 ('Tail strike limit', A, {'RA_1_RADIO_ALTITUDE': W(45), 'RA_2_RADIO_ALTITUDE': W(45), **adirs(pitch=6, alt=1320), 'RADIO_RECEIVER_LOC_DEVIATION': 0, 'RADIO_RECEIVER_GS_DEVIATION': 0}, 12, '45:a', ''),
 ('IRS off: ATT, HDG, V/S', PARKED, {**adirs(pitch=None, roll=None, heading=None, track=None, vs=None, lat=None), **{f'ADIRS_ADR_{i}_BAROMETRIC_VERTICAL_SPEED': FAIL for i in (1, 2, 3)}}, 12, 'ATT:r HDG:r V:r S:r', '10'),
 ('ADR off: SPD, ALT, MACH', PARKED, {**adirs(speed=None, alt=None, mach=None)}, 12, 'SPD:r ALT:r MACH:r', '040'),
 ('Checks: ATT, HDG, ALT', CRUISE, {'ADIRS_IR_2_PITCH': W(9), 'ADIRS_IR_2_HEADING': W(97), 'FWC_1_DISCRETE_WORD_124': BITS(24)}, 12, 'CHECK ATT:a CHECK HDG:a C:a T:a', ''),
 ('SI, FD, RA, TCAS', A, {**adirs(lat=None), **both('FAC_#_ESTIMATED_SIDESLIP', FAIL), 'RA_1_RADIO_ALTITUDE': FAIL, 'RA_2_RADIO_ALTITUDE': FAIL, **both('FMGC_#_DISCRETE_WORD_4', W(0)), 'TCAS_FAULT_SUMMARY_WORD': BITS(20), 'TCAS_MODE_WORD': BITS(23), **both('FM#_TRANS_LVL', W(90))}, 12, 'SI:r FD:r RA:r T:a', ''),
 ('SPD LIM, targets failed', A, {**both('FAC_#_HEALTHY', 0), **both('FMGC_#_PFD_SELECTED_SPEED', FAIL), 'FCU_SELECTED_AIRSPEED': FAIL, 'FCU_SELECTED_ALTITUDE': FAIL}, 12, 'SPD:r LIM:r SPD SEL:r ALT SEL:r', ''),
 ('FPV, V1 INOP', TO, {**adirs(fpa=None, drift=None), 'FCU_DISCRETE_WORD_1': BITS(25), **UN(0)}, 12, 'FPV:r V1:r INOP:r', ''),
 ('Receivers: LOC, G/S, ILS, DME', A, UN(3, 4, 5, 10), 12, 'LOC:r G:r ILS1:r DME1:r', ''), ('V/DEV failed', A, {**eis(29), **UN(6)}, 12, 'D:r', ''),
]


def main(out='/tmp/a320/disp/shots_pfd'):
    shutil.rmtree(out, ignore_errors=True); os.makedirs(out)
    b = Bench('PFD'); b.start(PARKED); b.skip(20)
    allkeys, fails = set(), []
    neutral = {}
    for title, base, change, secs, want, never in S:
        allkeys |= set(base) | set(change)
    only = sys.argv[1:]
    for i, (title, base, change, secs, want, never) in enumerate(S):
        if only and not any(o.lower() in title.lower() for o in only):
            continue
        # everything a former state touched goes back first
        v = {**{k: PARKED.get(k, 0) for k in allkeys}, **base, **change}
        b.set({**PARKED, **{k: PARKED.get(k, 0) for k in allkeys}}); b.wait(120)
        b.set(v); b.wait(1100 if any(k in change for k in ('ADIRS_IR_2_PITCH', 'TRAINER_PFD_STATES')) or 'STATES' in str(change) else 1100)
        if abs(v['ADIRS_ADR_1_ALTITUDE'] - PARKED['ADIRS_ADR_1_ALTITUDE']) > 1000 and v['ADIRS_ADR_1_ALTITUDE'] >> 32 == 3:
            b.wait(4200)  # FlyByWire's own smoothing of the altitude
        b.skip(secs); b.wait(120)
        # flashing words: look for them over a second
        seen = set(); first = None
        for _ in range(9):
            words = b.words(); seen |= {(t, c) for t, c, *_ in words}
            missing = [w for w in need(want) if w not in seen]
            if not missing and first is None:
                b.shot(f'{out}/{i:02d}.png'); first = True; break
            b.wait(110)
        if first is None:
            b.shot(f'{out}/{i:02d}.png')
        bad = [w for w in need(want) if w not in seen] + [('NOT ' + n) for n in never.split() if any(t == n and c for t, c in seen if not (n in ('LOC',) and c == C['c']))]
        if bad:
            fails.append((title, bad)); print('FAIL', title, bad)
    print(len(S), 'states', len(fails), 'failed', b.errors())
    b.close()


def need(want):
    """'text:c text two:g' -> [(text, colour)]; the colour letter ends each entry."""
    return [(t.strip(), C[c]) for t, c in re.findall(r'(.+?):([wgcamyr])(?= |$)', want)]


if __name__ == '__main__':
    main()
