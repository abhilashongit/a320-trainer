"""Every state of the ND: sets it on the real page, checks the words and colours FCOM asks for, and takes its picture."""
from values_nd import *
from states_pfd import C, need
import sys

BASE = {**PARKED, **where(HOME, 302), **wind(None, None), **tas(None), **adirs(gs=0), **nd(), 'NAV ACTIVE FREQUENCY:1': 0, 'NAV ACTIVE FREQUENCY:2': 0, 'NAV ACTIVE FREQUENCY:3': 0, 'NAV ACTIVE FREQUENCY:4': 0,
        'RA_1_RADIO_ALTITUDE': W(-4), 'RA_2_RADIO_ALTITUDE': W(-4), 'ELEC_DC_1_BUS_IS_POWERED': 1, 'XMLVAR_A320_WEATHERRADAR_SYS': 1, 'FM_LS_COURSE': -1, 'TRAINER_ND_STATES': 0, 'PLANE ALTITUDE': 1273,
        'LGCIU_1_LEFT_GEAR_DOWNLOCKED': 1, 'TRANSPONDER_MODE': 1, 'SWITCH_ATC_ALT': 1, 'SWITCH_TCAS_POSITION': 0, 'SWITCH_TCAS_TRAFFIC_POSITION': 1, 'FM1_NAV_DISCRETE': W(0), 'FM2_NAV_DISCRETE': W(0),
        'EFIS_L_TO_WPT_IDENT_0': 0, 'EFIS_L_TO_WPT_IDENT_1': 0, 'EFIS_L_TO_WPT_BEARING': -1, 'EFIS_L_TO_WPT_TRUE_BEARING': -1, 'EFIS_L_TO_WPT_DISTANCE': -1, 'EFIS_L_TO_WPT_ETA': -1,
        'EFIS_L_APPR_MSG_0': 0, 'EFIS_L_APPR_MSG_1': 0, 'EFIS_L_ND_FM_MESSAGE_FLAGS': 0, 'FG_CROSS_TRACK_ERROR': 0, 'FMGC_L_RNP': 0, 'ADIRS_IR_1_VERTICAL_SPEED': W(0),
        'ADF SIGNAL:1': 0, 'ADF SIGNAL:2': 0, 'NAV HAS NAV:1': 0, 'NAV HAS NAV:2': 0, 'FCU_HEADING_SELECTED': 302, 'A320_FCU_SHOW_SELECTED_HEADING': 0}


def to(ident, brg, dist, eta):
    a, b = pack(ident)
    return {'EFIS_L_TO_WPT_IDENT_0': a, 'EFIS_L_TO_WPT_IDENT_1': b, 'EFIS_L_TO_WPT_BEARING': brg, 'EFIS_L_TO_WPT_TRUE_BEARING': (brg + 4.8) % 360, 'EFIS_L_TO_WPT_DISTANCE': dist, 'EFIS_L_TO_WPT_ETA': eta}


def message(text):
    a, b = pack(text)
    return {'EFIS_L_APPR_MSG_0': a, 'EFIS_L_APPR_MSG_1': b}


FLY = {**where((46.0, 14.0), 89, track=93, speed=266, gs=462), **wind(290, 38), **tas(450), 'RA_1_RADIO_ALTITUDE': NONE, 'RA_2_RADIO_ALTITUDE': NONE, 'PLANE ALTITUDE': 35000, 'LGCIU_1_LEFT_GEAR_DOWNLOCKED': 0}
A0 = (46.0, 14.0)
a = onward(A0, 14, 92); bb = onward(a, 16, 70); c = onward(bb, 25, 120); d = onward(c, 30, 95); back = onward(A0, 9, 270)
turn = onward(bb, 6, 160)
ROUTE = dict(active=[line(back, a), line(a, bb), line(bb, c), line(c, d)])
SYMS = [sym('BERTA', a, 'Wpt', 'Plan', 'To'), sym('GIMIX', bb, 'Wpt', 'Plan', 'Cstr', 'Magenta', constraints=['+FL180', '-250KT']), sym('PODET', c, 'Wpt', 'Plan'), sym('ZAG', onward(A0, 33, 65), 'VorDme', 'Opt'), sym('DOL', onward(A0, 9, 45), 'VorDme', 'Tuned')]
ON = lambda *b: {'TRAINER_ND_STATES': sum(1 << i for i in b)}
GO = {**FLY, **to('BERTA', 87, 14.2, 51900)}
T0 = {**BASE, 'SWITCH_TCAS_POSITION': 2, **FLY, 'PLANE ALTITUDE': 9000, **{f'ADIRS_ADR_{i}_ALTITUDE': W(9000) for i in (1, 2, 3)}, 'RA_1_RADIO_ALTITUDE': NONE, 'RA_2_RADIO_ALTITUDE': NONE}
TR = traffic((onward(A0, 7, 75), 11, 800, 0), (onward(A0, 4, 120), -9, 0, 1), (onward(A0, 3, 60), 5, -900, 2), (onward(A0, 2, 95), -2, 0, 3))
ILS = {'NAV IDENT:4': 'LJB', 'NAV ACTIVE FREQUENCY:4': 110.5, 'NAV OBS:4': 302, 'NAV RADIAL ERROR:4': 0.4, 'NAV HAS NAV:4': 1, 'RADIO_RECEIVER_LOC_IS_VALID': 1, 'RADIO_RECEIVER_GS_IS_VALID': 1, 'RADIO_RECEIVER_GS_DEVIATION': -.18}
VOR = {'NAV IDENT:1': 'DOL', 'NAV ACTIVE FREQUENCY:1': 112.7, 'NAV OBS:1': 60, 'NAV RADIAL ERROR:1': 3.5, 'NAV HAS NAV:1': 1, 'NAV HAS DME:1': 1, 'NAV DME:1': 9.4, 'NAV RELATIVE BEARING TO STATION:1': 330}
AIDS = {**VOR, 'EFIS_L_NAVAID_1_MODE': 2, 'EFIS_L_NAVAID_2_MODE': 2, 'NAV IDENT:2': 'ZAG', 'NAV ACTIVE FREQUENCY:2': 113.1, 'NAV HAS NAV:2': 1, 'NAV HAS DME:2': 1, 'NAV DME:2': 33, 'NAV RELATIVE BEARING TO STATION:2': 25}
NDB = {'EFIS_L_NAVAID_1_MODE': 1, 'EFIS_L_NAVAID_2_MODE': 1, 'ADF IDENT:1': 'MG', 'ADF ACTIVE FREQUENCY:1': 296, 'ADF SIGNAL:1': 1, 'ADF RADIAL:1': 20, 'ADF IDENT:2': 'SM', 'ADF ACTIVE FREQUENCY:2': 351, 'ADF SIGNAL:2': 1, 'ADF RADIAL:2': 340}
RWY = [sym('LJLJ30', HOME, 'Rwy', 'Plan', direction=306.4, length=1.78)]
dep = onward(HOME, 6, 306); dep2 = onward(dep, 14, 330)

# title, base, changes, bus messages, seconds, words wanted, words unwanted
S = [
 ('Parked, no route: ARC 10', BASE, nd(3, 0), bus(), 12, '7.5:c 5:c GS:w TAS:w', 'HDG'),
 ('Parked, route, runway: ARC 20', BASE, {**nd(3, 1), **to('LBL01', 301, 6.0, 44520)}, bus([*RWY, sym('LBL01', dep, 'Wpt', 'Plan', 'To'), sym('BERTA', dep2, 'Wpt', 'Plan')], active=[line(HOME, dep), line(dep, dep2)]), 12, 'LJLJ:w 30:w LBL01:w 301:g 6:g .0:g NM:c 12:22:g', ''),
 ('Cruise: ARC 40', BASE, {**GO, **nd(3, 2)}, bus(SYMS, **ROUTE), 12, '462:g 450:g 290:g 38:g BERTA:w PODET:g GIMIX:g +FL180:m ZAG:m DOL:c 14:25:g', ''),
 ('Cruise: ARC 160', BASE, {**GO, **nd(3, 4)}, bus(SYMS, **ROUTE), 12, '120:c 80:c', ''),
 ('ROSE NAV 40', BASE, {**GO, **nd(2, 2)}, bus(SYMS, **ROUTE), 12, '20:c 10:c BERTA:w', ''),
 ('ROSE NAV 10, 2.5 NM ring', BASE, {**GO, **nd(2, 0)}, bus(SYMS, **ROUTE), 12, '5:c 2.5:c', ''),
 ('PLAN 80', BASE, {**GO, **nd(4, 3), 'EFIS_L_MRP_LAT': W(a[0]), 'EFIS_L_MRP_LONG': W(a[1])}, bus(SYMS, **ROUTE), 12, 'N:w E:w S:w W:w 40:c 20:c', 'HDG'),
 ('Heading mode, track line', BASE, {**GO, **nd(3, 2), 'A320_FCU_SHOW_SELECTED_HEADING': 1, 'FCU_HEADING_SELECTED': 110}, bus(SYMS, dashed=ROUTE['active']), 12, '', ''),
 ('Selected heading off the arc', BASE, {**FLY, **nd(3, 2), 'A320_FCU_SHOW_SELECTED_HEADING': 1, 'FCU_HEADING_SELECTED': 200}, bus(), 12, '200:c', ''),
 ('Temporary and missed approach', BASE, {**GO, **nd(3, 2)}, bus(SYMS, **ROUTE, temporary=[line(A0, bb)], missed=[line(c, onward(c, 20, 30))], alternate=[line(bb, onward(bb, 25, 20))], secondary=[line(a, onward(a, 30, 130))]), 12, '', ''),
 ('Arc leg, engine-out route', BASE, {**GO, **nd(3, 2)}, bus(SYMS[:2], active=[line(back, a), dict(type=1, startPoint=ll(a), endPoint=ll(bb), centrePoint=ll(turn), sweepAngle=70)], eosid=[line(A0, onward(A0, 20, 60))]), 12, '', ''),
 ('Predicted points', BASE, {**GO, **nd(3, 2)}, bus([*SYMS[:1], sym('', onward(A0, 9, 75), 'Cyan', pwp=P['Toc']), sym('', onward(A0, 18, 60), pwp=P['Tod']), sym('', onward(A0, 26, 90), 'Magenta', pwp=P['Decel']), sym('', onward(A0, 22, 110), 'Magenta', pwp=P['Speed']), sym('', onward(A0, 28, 72), 'Cyan', pwp=P['StartClb']), sym('', onward(A0, 12, 118), 'Cyan', pwp=P['Icpt']), sym('', onward(A0, 33, 100), 'Magenta', pwp=P['LevelDes']), sym('', onward(A0, 33, 82), 'Magenta', pwp=P['Flap1'])]), 12, 'D:m 1:m', ''),
 ('Constraints: met, missed, ignored', BASE, {**GO, **nd(3, 2)}, bus([sym('MET', a, 'Wpt', 'Plan', 'Cstr', 'Magenta'), sym('MISS', bb, 'Wpt', 'Plan', 'Cstr', 'Amber'), sym('NOT', onward(A0, 25, 105), 'Wpt', 'Plan', 'Cstr')], active=[line(A0, a), line(a, bb)]), 12, 'MET:g MISS:g', ''),
 ('Airports, NDB, VOR, DME, hold', BASE, {**GO, **nd(3, 2)}, bus([sym('LDZA', onward(A0, 30, 80), 'Arpt', 'Opt'), sym('LJMB', onward(A0, 26, 55), 'Arpt', 'Plan'), sym('MG', onward(A0, 12, 60), 'Ndb', 'Opt'), sym('VBA', onward(A0, 14, 125), 'Vor', 'Opt'), sym('DME', onward(A0, 22, 105), 'Dme', 'Opt'), sym('HOLDS', onward(A0, 20, 88), 'Wpt', 'Plan', 'Right', direction=90)]), 12, 'LDZA:m LJMB:w MG:m HOLDS:g', ''),
 ('Fix info', BASE, {**GO, **nd(3, 2)}, bus([sym('DOL', onward(A0, 9, 70), 'VorDme', 'Fix', radials=[40, 130], radii=[12])], **ROUTE), 12, 'DOL:g', ''),
 ('VOR 1, VOR 2', BASE, {**GO, **nd(3, 2), **AIDS}, bus(SYMS, **ROUTE), 12, 'VOR1:w DOL:w 9:g .4:g VOR2:w ZAG:w 33:g', ''),
 ('ADF 1, ADF 2', BASE, {**GO, **nd(2, 2), **NDB}, bus(SYMS, **ROUTE), 12, 'ADF1:g MG:g ADF2:g SM:g', ''),
 ('Tuned by hand, not received', BASE, {**GO, **nd(3, 2), **AIDS, 'NAV HAS NAV:1': 0, 'NAV HAS DME:1': 0, 'NAV DME:1': 0, 'NAV IDENT:1': '', 'FM1_NAV_DISCRETE': BITS(11, 12)}, bus(SYMS), 12, '112:w .70:w M:w ---:g', ''),
 ('Tuned on the radio panel', BASE, {**GO, **nd(3, 2), **AIDS, 'FM1_HEALTHY_DISCRETE': 0, 'FM2_HEALTHY_DISCRETE': 0}, bus(), 12, 'R:w', ''),
 ('Cross track, right', BASE, {**GO, **nd(3, 2), 'FG_CROSS_TRACK_ERROR': -1.3}, bus(SYMS, **ROUTE), 12, '1.3R:g', ''), ('Cross track, RNP 0.3', BASE, {**GO, **nd(2, 1), 'FG_CROSS_TRACK_ERROR': .06, 'FMGC_L_RNP': .3}, bus(SYMS, **ROUTE), 12, '0.06L:g', ''),
 # course displays
 ('ROSE LS', BASE, {**FLY, **where((46.1, 14.75), 304, track=302, gs=140), **nd(0, 1), **ILS, **message('ILS30'), 'RA_1_RADIO_ALTITUDE': W(1300)}, bus(), 12, 'ILS2:w 110:m .50:m CRS:w 302:m LJB:m ILS30:g', ''),
 ('ROSE LS, back course', BASE, {**FLY, **where((46.1, 14.75), 304), **nd(0, 1), **ILS, 'FM1_BACKBEAM_SELECTED': 1}, bus(), 12, 'B/C:m', ''),
 ('ROSE LS, glide beyond 2 dots', BASE, {**FLY, **where((46.1, 14.75), 304), **nd(0, 1), **ILS, 'RADIO_RECEIVER_GS_DEVIATION': 1.1, 'RA_1_RADIO_ALTITUDE': W(900)}, bus(), 12.1, '', ''),
 ('ROSE LS, LOC and G/S failed', BASE, {**FLY, **nd(0, 1), **ILS, **ON(3, 4)}, bus(), 12, 'LOC:r G:r S:r', ''),
 ('ROSE VOR, to', BASE, {**FLY, **nd(1, 2), **AIDS}, bus(), 12, 'VOR1:w 112:w .70:w 060:c DOL:w', ''),
 ('ROSE VOR, from', BASE, {**FLY, **nd(1, 2), **AIDS, 'NAV RADIAL ERROR:1': 176}, bus(), 12, '', ''),
 ('ROSE VOR, nothing tuned', BASE, {**FLY, **nd(1, 2)}, bus(), 12, '---:c CRS:c', ''), ('ROSE VOR, failures', BASE, {**FLY, **nd(1, 2), **AIDS, **ON(5, 6, 8)}, bus(), 12, 'VOR:r CRSXXX:r VOR1:r DME1:r', ''),
 ('LS course in ARC', BASE, {**where((46.1, 14.75), 290), **nd(3, 0), 'BTN_LS_1_FILTER_ACTIVE': 1, 'FM_LS_COURSE': 302}, bus(RWY), 12, '', ''),
 # flags and messages
 ('IRS off', BASE, {**nd(3, 1), **{f'ADIRS_IR_{i}_{n}': FAIL for i in (1, 2, 3) for n in ('HEADING', 'TRACK', 'TRUE_HEADING', 'TRUE_TRACK', 'LATITUDE', 'LONGITUDE', 'GROUND_SPEED', 'WIND_DIRECTION_BNR', 'WIND_SPEED_BNR')}}, bus(), 12, 'HDG:r MAP NOT AVAIL:r', ''),
 ('IRS off, ROSE NAV', BASE, {**nd(2, 1), **{f'ADIRS_IR_{i}_{n}': FAIL for i in (1, 2, 3) for n in ('HEADING', 'TRACK', 'TRUE_HEADING', 'TRUE_TRACK', 'LATITUDE', 'LONGITUDE', 'GROUND_SPEED')}}, bus(), 12, 'HDG:r MAP NOT AVAIL:r', ''),
 ('Aligning: heading, no position', BASE, {**nd(3, 1), **{f'ADIRS_IR_{i}_{n}': NONE for i in (1, 2, 3) for n in ('LATITUDE', 'LONGITUDE', 'TRUE_HEADING')}}, bus(), 12, 'MAP NOT AVAIL:r', 'HDG'),
 ('Mode change', BASE, {**GO, **nd(2, 2)}, bus(SYMS, **ROUTE), 'mode', 'MODE CHANGE:g', ''), ('Range change', BASE, {**GO, **nd(3, 3)}, bus(SYMS, **ROUTE), 'range', 'RANGE CHANGE:g', ''),
 ('CHECK HDG', BASE, {**GO, **nd(3, 2), 'ADIRS_IR_2_HEADING': W(97)}, bus(SYMS, **ROUTE), 12, 'CHECK HDG:a', ''),
 ('True reference', BASE, {**GO, **nd(3, 2), 'PUSH_TRUE_REF': 1}, bus(SYMS, **ROUTE), 12, 'TRU:c T:c', ''), ('GPS approach selected', BASE, {**GO, **nd(3, 2), **message('GPS30')}, bus(SYMS, **ROUTE), 12, 'GPS30:g', ''),
 ('GPS PRIMARY', BASE, {**GO, **nd(3, 2), 'EFIS_L_ND_FM_MESSAGE_FLAGS': 1 << 6}, bus(SYMS, **ROUTE), 12, 'GPS PRIMARY:w', ''), ('GPS PRIMARY LOST and more', BASE, {**GO, **nd(3, 2), 'EFIS_L_ND_FM_MESSAGE_FLAGS': 1 << 12 | 1 << 2}, bus(SYMS, **ROUTE), 12, 'GPS PRIMARY LOST:a', ''),
 ('MAP PARTLY DISPLAYED', BASE, {**GO, **nd(2, 2), 'EFIS_L_ND_FM_MESSAGE_FLAGS': 1 << 7}, bus(SYMS, **ROUTE), 12, 'MAP PARTLY DISPLAYED:a', ''), ('SET OFFSIDE RNG/MODE', BASE, {**GO, **nd(3, 2), 'EFIS_L_ND_FM_MESSAGE_FLAGS': 1 << 8}, bus(SYMS, **ROUTE), 12, 'SET OFFSIDE RNG/MODE:a', ''),
 ('Offset, PRED W/S fault', BASE, {**GO, **nd(3, 2), **ON(9, 10)}, bus(SYMS, **ROUTE), 12, 'OFST R 12:y PRED W/S:a', ''),
 ('Chronometer', BASE, {**GO, **nd(3, 2)}, bus(SYMS, **ROUTE), 'chrono', "00'0:w", ''),
 # traffic
 ('Traffic: all four kinds', T0, nd(3, 0), [*bus(), *TR], 12, '+11:w -09:w +05:a -02:r', 'TA ONLY'), ('Traffic, ROSE 20', T0, nd(2, 1), [*bus(), *TR], 12, '-02:r', ''),
 ('Traffic: reduce range', T0, nd(3, 4), [*bus(), *TR], 12.1, 'TCAS:REDUCE RANGE:r', '+11'), ('Traffic: change mode', T0, {**nd(4, 2), 'EFIS_L_MRP_LAT': W(a[0]), 'EFIS_L_MRP_LONG': W(a[1])}, [*bus(SYMS, **ROUTE), *TR], 12.1, 'TCAS:CHANGE MODE:r', ''),
 ('Traffic: TA ONLY on the ground', {**BASE, 'SWITCH_TCAS_POSITION': 2}, nd(3, 1), bus(), 12, 'TA ONLY:w', ''), ('TCAS failed', T0, {**nd(3, 1), 'TCAS_FAULT': 1}, bus(), 12, 'TCAS:a', ''),
 ('Traffic: no bearing', T0, {**nd(3, 0), **ON(23)}, bus(), 12, '5.2NM:a +06:a', ''),
 # radar and terrain
 ('Radar: heavy rain, WX+T', BASE, {**nd(3, 2), 'XMLVAR_A320_WEATHERRADAR_SYS': 0, 'XMLVAR_A320_WEATHERRADAR_MODE': 1, 'TRAINER_WEATHER': 6}, bus(), 'scan', 'TILT:c 0.00:c', ''), ('Radar: rain, ROSE NAV 80', BASE, {**nd(2, 3), 'XMLVAR_A320_WEATHERRADAR_SYS': 0, 'TRAINER_WEATHER': 5}, bus(RWY), 'scan', 'TILT:c', ''),
 ('Radar: light rain, ARC 80', BASE, {**nd(3, 3), 'XMLVAR_A320_WEATHERRADAR_SYS': 0, 'TRAINER_WEATHER': 4}, bus(), 'scan', 'TILT:c', ''), ('Radar: clear sky', BASE, {**nd(3, 2), 'XMLVAR_A320_WEATHERRADAR_SYS': 0, 'TRAINER_WEATHER': 0}, bus(), 'scan', 'TILT:c', ''),
 ('Radar: ground mapping', BASE, {**nd(3, 3), 'XMLVAR_A320_WEATHERRADAR_SYS': 0, 'XMLVAR_A320_WEATHERRADAR_MODE': 3}, bus(), 'scan', 'TILT:c', ''), ('Radar failed', BASE, {**nd(3, 2), 'XMLVAR_A320_WEATHERRADAR_SYS': 0, 'TRAINER_WEATHER': 6, **ON(15)}, bus(), 'scan', 'WXR RT:r', ''),
 ('Radar: attitude fault', BASE, {**nd(3, 2), 'XMLVAR_A320_WEATHERRADAR_SYS': 0, 'TRAINER_WEATHER': 6, **ON(20), 'RADAR_MULTISCAN_AUTO': 1}, bus(), 'scan', 'WXR ATT:a AUTO:c', ''),
 ('Terrain, parked: ARC 40', BASE, {**nd(3, 2), 'EFIS_TERR_L_ACTIVE': 1}, bus(RWY), 'scan', 'TERR:c', 'TILT'), ('Terrain, parked: ROSE NAV 20', BASE, {**nd(2, 1), 'EFIS_TERR_L_ACTIVE': 1}, bus(RWY), 'scan', 'TERR:c', ''),
 ('Terrain, 9000 ft: ARC 80', BASE, {**nd(3, 3), 'EFIS_TERR_L_ACTIVE': 1, 'PLANE ALTITUDE': 9000, 'LGCIU_1_LEFT_GEAR_DOWNLOCKED': 0}, bus(), 'scan', 'TERR:c', ''), ('Terrain ahead, warning', BASE, {**nd(3, 1), 'EFIS_TERR_L_ACTIVE': 1, **ON(12)}, bus(), 'scan', 'AHEAD:r', ''),
 ('Terrain: reduce range', BASE, {**nd(3, 4), 'EFIS_TERR_L_ACTIVE': 1, **ON(11)}, bus(), 'scan', 'TERR REDUCE RANGE:a', ''), ('Terrain test', BASE, {**nd(3, 1), 'EFIS_TERR_L_ACTIVE': 1, **ON(14)}, bus(), 'scan', 'TERR TST:a', ''),
 ('Terrain: range error', BASE, {**nd(3, 1), 'EFIS_TERR_L_ACTIVE': 1, **ON(13)}, bus(), 'scan', 'TERR RNG:r', ''), ('Radar: antenna', BASE, {**nd(3, 2), 'XMLVAR_A320_WEATHERRADAR_SYS': 0, 'TRAINER_WEATHER': 6, **ON(16)}, bus(), 'scan', 'WXR ANT:r', ''),
 ('Radar: weak', BASE, {**nd(3, 2), 'XMLVAR_A320_WEATHERRADAR_SYS': 0, 'TRAINER_WEATHER': 6, **ON(19)}, bus(), 'scan', 'WXR WEAK:a', ''), ('Radar: turbulence only', BASE, {**nd(3, 2), 'XMLVAR_A320_WEATHERRADAR_SYS': 0, 'XMLVAR_A320_WEATHERRADAR_MODE': 2, 'TRAINER_WEATHER': 6}, bus(), 'scan', 'TILT:c', ''),
 ('Map failed', BASE, {**GO, **nd(3, 2), **ON(0)}, bus(SYMS, **ROUTE), 12, 'MAP NOT AVAIL:r', ''), ('Energy circle', BASE, {**GO, **nd(3, 2), **ON(22)}, bus(SYMS, **ROUTE), 12, '', ''), ('Radio navigation receivers failed', BASE, {**GO, **nd(3, 2), **AIDS, **ON(6, 7)}, bus(SYMS), 12, 'VOR1:r VOR2:r', ''),
 ('Windshear ahead', BASE, {**nd(3, 0), **ON(2)}, bus(RWY), 12, '', ''), ('Windshear: set range', BASE, {**nd(3, 2), **ON(1)}, bus(), 12, 'W/S SET RNG 10 NM:a', ''),
]


def main(out='/tmp/a320/disp/shots_nd'):
    only = sys.argv[1:]
    if not only:
        shutil.rmtree(out, ignore_errors=True)
    os.makedirs(out, exist_ok=True)
    b = Bench('ND'); b.start(BASE); b.skip(20); b.wait(300)
    keys, fails = set(BASE), []
    for s in S:
        keys |= set(s[1]) | set(s[2])
    reset = {k: BASE.get(k, 0 if not k.startswith('NAV IDENT') and not k.startswith('ADF IDENT') else '') for k in keys}
    for i, (title, base, change, messages, secs, want, never) in enumerate(S):
        if only and not any(o.lower() in title.lower() for o in only):
            continue
        b.set({**reset}); b.tab.evaluate('m => SIM.bus(JSON.stringify(m))', traffic()); b.wait(150)
        b.set({**reset, **base, **change}); b.tab.evaluate('m => SIM.bus(JSON.stringify(m))', messages)
        if secs in ('mode', 'range'):
            v = dict(base); v.update(change); k = 'EFIS_L_ND_MODE' if secs == 'mode' else 'EFIS_L_ND_RANGE'
            b.set({k: 3 if secs == 'mode' else 2}); b.wait(900); b.skip(3); b.wait(100); b.set({k: v[k]}); b.wait(300)
        else:
            b.wait(1200)
            b.skip(12 if secs in ('scan', 'chrono') else secs)
            if secs == 'chrono':
                b.tab.evaluate("SIM.apply('@H\\tA32NX_EFIS_L_CHRONO_PUSHED\\n')"); b.wait(1500)
            b.wait(6500 if secs == 'scan' else 1200 if 'Traffic' in title or 'TCAS' in title else 150)
        seen, shot = set(), False
        for _ in range(9):
            seen |= {(t, c) for t, c, *_ in b.words()}
            hit = lambda w: w in seen or (w[0] == "00'0" and any(t.startswith("00'0") and c == w[1] for t, c in seen))
            if all(hit(w) for w in need(want)):
                b.shot(f'{out}/{i:02d}.png'); shot = True; break
            b.wait(110)
        if not shot:
            b.shot(f'{out}/{i:02d}.png')
        bad = [w for w in need(want) if not hit(w)] + ['NOT ' + n for n in never.split('|') if n and any(t == n for t, c in seen)]
        if secs == 'chrono':
            for _ in range(2):
                b.tab.evaluate("SIM.apply('@H\\tA32NX_EFIS_L_CHRONO_PUSHED\\n')"); b.wait(200)
        if bad:
            fails.append(title); print('FAIL', title, bad)
    print(len(S), 'states', len(fails), 'failed', list(dict.fromkeys(b.errors()))[:6])
    b.close()


if __name__ == '__main__':
    main()
