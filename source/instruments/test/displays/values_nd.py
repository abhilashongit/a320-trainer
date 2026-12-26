"""The ND's signals: position, route and symbols as the flight management computer sends them."""
import math
from values import *

HOME = (46.2149, 14.4748)


def onward(p, nm, brg):
    d, a, b = nm / 3440.065, math.radians(p[0]), math.radians(brg)
    la = math.asin(math.sin(a) * math.cos(d) + math.cos(a) * math.sin(d) * math.cos(b))
    lo = math.radians(p[1]) + math.atan2(math.sin(b) * math.sin(d) * math.cos(a), math.cos(d) - math.sin(a) * math.sin(la))
    return (math.degrees(la), math.degrees(lo))


ll = lambda p: dict(lat=p[0], long=p[1])
F = dict(Vor=1, VorDme=2, Ndb=4, Wpt=8, Arpt=16, Rwy=32, Tuned=64, To=128, Opt=256, Dme=512, Cstr=1024, Fix=2048, Plan=4096, Left=8192, Right=16384, Cyan=32768, Amber=65536, Magenta=131072)
P = dict(EndVd=1, Decel=2, Tod=4, Speed=8, Toc=16, LevelDes=32, StartClb=64, Icpt=128, Time=256, Flap1=512, Flap2=1024)
fl = lambda *n: sum(F[k] for k in n)


def pack(text):
    out = [0, 0]
    for i, ch in enumerate(text):
        out[i // 8] += (ord(ch) - 31) * 2 ** ((i % 8) * 6)
    return out


def sym(ident, p, *kinds, pwp=0, **more):
    return dict(databaseId=ident, ident=ident, location=ll(p) if p else None, type=fl(*kinds), typePwp=pwp, **more)


def line(a, b):
    return dict(type=0, startPoint=ll(a), endPoint=ll(b))


def nd(mode=3, rng=1, side='L', **over):
    v = {f'EFIS_{side}_ND_MODE': mode, f'EFIS_{side}_ND_RANGE': rng, f'EFIS_{side}_NAVAID_1_MODE': 0, f'EFIS_{side}_NAVAID_2_MODE': 0, 'BTN_LS_1_FILTER_ACTIVE': 0, 'BTN_LS_2_FILTER_ACTIVE': 0}
    v.update(over)
    return v


def where(p, hdg=302, var=4.8, **k):
    out = adirs(heading=hdg, **k)
    for i in (1, 2, 3):
        out.update({f'ADIRS_IR_{i}_LATITUDE': W(p[0]), f'ADIRS_IR_{i}_LONGITUDE': W(p[1]), f'ADIRS_IR_{i}_TRUE_HEADING': W((hdg + var) % 360), f'ADIRS_IR_{i}_TRUE_TRACK': W((k.get('track', hdg) + var) % 360)})
    out['PLANE LATITUDE'], out['PLANE LONGITUDE'] = p
    return out


def wind(d, s):
    return {f'ADIRS_IR_{i}_{n}': x for i in (1, 2, 3) for n, x in (('WIND_DIRECTION_BNR', W(d) if d is not None else NONE), ('WIND_SPEED_BNR', W(s) if s is not None else NONE), )}


def tas(v):
    return {f'ADIRS_ADR_{i}_TRUE_AIRSPEED': W(v) if v is not None else NONE for i in (1, 2, 3)}


COUNT = [0]


def packet(*topics):
    """One packet as FlyByWire's GenericDataListenerSync sends it."""
    COUNT[0] += 1
    return dict(k='data', key='EB_EVENTS', data=dict(packagedId=COUNT[0], data=[dict(topic=t, data=d) for t, d in topics]))


def bus(symbols=(), side='L', **vectors):
    """Route and symbols, sent the way the flight management computer sends them."""
    groups = dict(active='ACTIVE', eosid='ACTIVE_EOSID', dashed='DASHED', temporary='TEMPORARY', missed='MISSED', alternate='ALTERNATE', secondary='SECONDARY')
    return [packet((f'A32NX_EFIS_{side}_SYMBOLS', list(symbols)), *((f'A32NX_EFIS_VECTORS_{side}_{g}', vectors.get(n)) for n, g in groups.items()))]


def traffic(*t):
    return [packet(('A32NX_TCAS_TRAFFIC', [dict(ID=str(i), lat=p[0], lon=p[1], relativeAlt=a, vertSpeed=v, intrusionLevel=l) for i, (p, a, v, l) in enumerate(t)]))]
