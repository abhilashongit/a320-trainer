"""Signals of a whole aircraft in a few flight situations, as the systems and the autoflight would send them."""
from bench import *


def both(names, value):
    return {n.replace('#', str(i)): value for n in names.split('|') for i in (1, 2)}


PARKED = {
    'TRAINER_FEED_PFD_L': 1, 'TRAINER_FEED_PFD_R': 1, 'TRAINER_FEED_ND_L': 1, 'TRAINER_FEED_ND_R': 1,     'ELEC_AC_ESS_BUS_IS_POWERED': 1, 'ELEC_AC_2_BUS_IS_POWERED': 1, 'ELEC_AC_1_BUS_IS_POWERED': 1,
    **{f'LIGHT POTENTIOMETER:{n}': 100 for n in range(88, 96)},
    'ATT_HDG_SWITCHING_KNOB': 1, 'AIR_DATA_SWITCHING_KNOB': 1, 'EIS_DMC_SWITCHING_KNOB': 1,
    'LGCIU_1_NOSE_GEAR_COMPRESSED': 1, 'LGCIU_1_LEFT_GEAR_COMPRESSED': 1, 'LGCIU_1_RIGHT_GEAR_COMPRESSED': 1,
    **{f'ADIRS_IR_{i}_{n}': W(v) for i in (1, 2, 3) for n, v in dict(PITCH=0, ROLL=0, HEADING=302, TRACK=302, TRUE_HEADING=306, TRUE_TRACK=306, VERTICAL_SPEED=0, FLIGHT_PATH_ANGLE=0, DRIFT_ANGLE=0, BODY_LATERAL_ACC=0, GROUND_SPEED=0, MAINT_WORD=0).items()},
    **{f'ADIRS_ADR_{i}_COMPUTED_AIRSPEED': NONE for i in (1, 2, 3)}, **{f'ADIRS_ADR_{i}_MACH': NONE for i in (1, 2, 3)},
    **{f'ADIRS_ADR_{i}_ALTITUDE': W(1273) for i in (1, 2, 3)},
    **{f'ADIRS_ADR_{i}_BARO_CORRECTED_ALTITUDE_{k}': W(1273) for i in (1, 2, 3) for k in (1, 2)},
    **{f'ADIRS_ADR_{i}_BAROMETRIC_VERTICAL_SPEED': W(0) for i in (1, 2, 3)},
    'RA_1_RADIO_ALTITUDE': W(-4), 'RA_2_RADIO_ALTITUDE': W(-4),
    **both('FCDC_#_DISCRETE_WORD_1', BITS(11, 24)), **both('FCDC_#_DISCRETE_WORD_2', W(0)),
    **{f'FCDC_{i}_{s}_{a}_COMMAND': W(0) for i in (1, 2) for s in ('CAPT', 'FO') for a in ('PITCH', 'ROLL')},
    **both('FAC_#_HEALTHY', 1), **both('FAC_#_V_ALPHA_PROT|FAC_#_V_ALPHA_LIM|FAC_#_V_STALL_WARN|FAC_#_V_MAX|FAC_#_V_FE_NEXT|FAC_#_SPEED_TREND|FAC_#_V_MAN|FAC_#_V_4|FAC_#_V_3|FAC_#_V_LS|FAC_#_ESTIMATED_SIDESLIP|FAC_#_SIDESLIP_TARGET', NONE),
    'FWC_FLIGHT_PHASE': 1, 'FMGC_FLIGHT_PHASE': 0,
    **both('FMGC_#_PFD_SELECTED_SPEED|FMGC_#_PRESEL_MACH|FMGC_#_PRESEL_SPEED|FMGC_#_ROLL_FD_COMMAND|FMGC_#_PITCH_FD_COMMAND|FMGC_#_YAW_FD_COMMAND|FMGC_#_FM_ALTITUDE_CONSTRAINT|FMGC_#_SPEED_MARGIN_HIGH|FMGC_#_SPEED_MARGIN_LOW', NONE),
    **both('FMGC_#_DISCRETE_WORD_1|FMGC_#_DISCRETE_WORD_2|FMGC_#_DISCRETE_WORD_3|FMGC_#_DISCRETE_WORD_5|FMGC_#_DISCRETE_WORD_7|FMGC_#_ATS_DISCRETE_WORD', W(0)),
    **both('FMGC_#_DISCRETE_WORD_4', BITS(13)),
    'FCU_SELECTED_HEADING': W(302), 'FCU_SELECTED_ALTITUDE': W(7000), 'FCU_SELECTED_AIRSPEED': W(100), 'FCU_SELECTED_VERTICAL_SPEED': NONE,
    'FCU_SELECTED_TRACK': NONE, 'FCU_SELECTED_FPA': NONE, 'FCU_ATS_DISCRETE_WORD': W(0), 'FCU_ATS_FMA_DISCRETE_WORD': W(0),
    **{f'FCU_{s}_EIS_DISCRETE_WORD_1': W(0) for s in ('LEFT', 'RIGHT')}, **{f'FCU_{s}_EIS_DISCRETE_WORD_2': BITS(29) for s in ('LEFT', 'RIGHT')},
    **{f'FCU_{s}_EIS_BARO': W(29.92) for s in ('LEFT', 'RIGHT')}, **{f'FCU_{s}_EIS_BARO_HPA': W(1013) for s in ('LEFT', 'RIGHT')},
    'FCU_DISCRETE_WORD_1': W(0), 'FCU_DISCRETE_WORD_2': W(0), **both('ECU_#_MAINTENANCE_WORD_6', W(0)),
    **both('FM#_EIS_DISCRETE_WORD_2', W(0)), **both('FM#_MINIMUM_DESCENT_ALTITUDE|FM#_DECISION_HEIGHT|FM#_TRANS_ALT|FM#_TRANS_LVL|FM#_LANDING_ELEVATION', NONE),
    **both('FM#_HEALTHY_DISCRETE', 1), 'FM1_NAV_DISCRETE': W(0), 'FM_LS_COURSE': -1,
    **both('FWC_#_DISCRETE_WORD_124|FWC_#_DISCRETE_WORD_126', W(0)),
    'TCAS_VERTICAL_RESOLUTION_ADVISORY_WORD': W(0), 'TCAS_MODE_WORD': BITS(25), 'TCAS_FAULT_SUMMARY_WORD': W(0),
    'TRAINER_PFD_STATES': 0, 'AUTOBRAKES_ARMED_MODE': 0, 'AUTOBRAKES_ACTIVE': 0, 'AUTOBRAKES_DECEL_LIGHT': 0,
    'NAV HAS DME:3': 0, 'NAV IDENT:3': '', 'NAV ACTIVE FREQUENCY:3': 0, 'NAV DME:3': 0, 'RADIO_RECEIVER_LOC_IS_VALID': 0, 'RADIO_RECEIVER_GS_IS_VALID': 0,
    'RADIO_RECEIVER_LOC_DEVIATION': 0, 'RADIO_RECEIVER_GS_DEVIATION': 0, 'MARKER BEACON STATE': 0,
}


def adirs(**v):
    """pitch, roll, heading, speed, alt ... on all three units."""
    ir = dict(pitch='PITCH', roll='ROLL', heading='HEADING', track='TRACK', vs='VERTICAL_SPEED', fpa='FLIGHT_PATH_ANGLE', drift='DRIFT_ANGLE', lat='BODY_LATERAL_ACC', gs='GROUND_SPEED')
    adr = dict(speed='COMPUTED_AIRSPEED', mach='MACH')
    out = {}
    for k, x in v.items():
        x = x if isinstance(x, int) and x > 2 ** 20 else (W(x) if x is not None else FAIL)
        for i in (1, 2, 3):
            if k in ir:
                out[f'ADIRS_IR_{i}_{ir[k]}'] = x
            elif k in adr:
                out[f'ADIRS_ADR_{i}_{adr[k]}'] = x
            elif k == 'alt':
                out[f'ADIRS_ADR_{i}_ALTITUDE'] = x
                out[f'ADIRS_ADR_{i}_BARO_CORRECTED_ALTITUDE_1'] = out[f'ADIRS_ADR_{i}_BARO_CORRECTED_ALTITUDE_2'] = x
    return out


AIR = {'LGCIU_1_NOSE_GEAR_COMPRESSED': 0, 'LGCIU_1_LEFT_GEAR_COMPRESSED': 0, 'LGCIU_1_RIGHT_GEAR_COMPRESSED': 0, 'GENERAL ENG COMBUSTION:1': 1, 'GENERAL ENG COMBUSTION:2': 1}


def fac(**v):
    names = dict(prot='V_ALPHA_PROT', max='V_ALPHA_LIM', stall='V_STALL_WARN', vmax='V_MAX', next='V_FE_NEXT', trend='SPEED_TREND', dot='V_MAN', s='V_4', f='V_3', vls='V_LS', beta='ESTIMATED_SIDESLIP', target='SIDESLIP_TARGET')
    return {f'FAC_{i}_{names[k]}': (NONE if x is None else W(x)) for k, x in v.items() for i in (1, 2)}


def fg(**v):
    names = dict(spd='PFD_SELECTED_SPEED', roll='ROLL_FD_COMMAND', pitch='PITCH_FD_COMMAND', yaw='YAW_FD_COMMAND', cst='FM_ALTITUDE_CONSTRAINT', high='SPEED_MARGIN_HIGH', low='SPEED_MARGIN_LOW', mach='PRESEL_MACH', presel='PRESEL_SPEED')
    out = {}
    for k, x in v.items():
        for i in (1, 2):
            if k[0] == 'w':
                out[f'FMGC_{i}_DISCRETE_WORD_{k[1]}'] = BITS(*x)
            else:
                out[f'FMGC_{i}_{names[k]}'] = NONE if x is None else W(x)
    return out


def eis(*bits):
    return {f'FCU_{s}_EIS_DISCRETE_WORD_2': BITS(*bits) for s in ('LEFT', 'RIGHT')}


CRUISE = {**AIR, **adirs(pitch=2.4, roll=0, heading=89, track=93, speed=266, mach=.782, alt=35000, vs=0, fpa=0, drift=4),
          'RA_1_RADIO_ALTITUDE': NONE, 'RA_2_RADIO_ALTITUDE': NONE, 'FWC_FLIGHT_PHASE': 6, 'FMGC_FLIGHT_PHASE': 3,
          **fac(prot=196, max=184, stall=190, vmax=291, dot=223, vls=209, trend=0, beta=0), **eis(28),
          **fg(spd=268, roll=0, pitch=0.5, w1=(19, 20, 26), w2=(12,), w4=(12, 13), w5=(19,)),
          'FCU_ATS_DISCRETE_WORD': BITS(13, 14), 'FCU_ATS_FMA_DISCRETE_WORD': BITS(20), 'FCU_SELECTED_ALTITUDE': W(35000), 'FCU_SELECTED_AIRSPEED': NONE}

APPROACH = {**AIR, **adirs(pitch=2.5, roll=1.5, heading=304, track=302, speed=139, mach=.22, alt=2380, vs=-740, fpa=-3, drift=-2),
            'RA_1_RADIO_ALTITUDE': W(1105), 'RA_2_RADIO_ALTITUDE': W(1105), 'FWC_FLIGHT_PHASE': 6, 'FMGC_FLIGHT_PHASE': 5,
            **fac(prot=112, max=104, stall=108, vmax=177, vls=128, trend=-3, beta=0), **eis(29, 22),
            **fg(spd=135, roll=2, pitch=-1, w1=(12, 20, 22), w2=(14,), w3=(), w4=(12, 13, 25), w5=(19,)),
            'FCU_ATS_DISCRETE_WORD': BITS(13, 14), 'FCU_ATS_FMA_DISCRETE_WORD': BITS(19), 'FCU_SELECTED_ALTITUDE': W(4000), 'FCU_SELECTED_AIRSPEED': NONE, 'FCU_SELECTED_HEADING': NONE,
            **both('FM#_MINIMUM_DESCENT_ALTITUDE', W(1480)), **both('FM#_LANDING_ELEVATION', W(1273)), 'FM_LS_COURSE': 302,
            'NAV HAS DME:3': 1, 'NAV IDENT:3': 'LJB', 'NAV ACTIVE FREQUENCY:3': 110.5, 'NAV DME:3': 3.4, 'RADIO_RECEIVER_LOC_IS_VALID': 1, 'RADIO_RECEIVER_GS_IS_VALID': 1,
            'RADIO_RECEIVER_LOC_DEVIATION': 0.3, 'RADIO_RECEIVER_GS_DEVIATION': -0.12}
