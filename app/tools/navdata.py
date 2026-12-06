#!/usr/bin/env python3
"""Builds the trainer's navigation database from free data, or from a Navigraph DFD file.

Free sources (downloaded once into <raw>):
  OurAirports (public domain)  airports.csv runways.csv navaids.csv airport-frequencies.csv
  FlightGear  (GPL, 2013 cycle) fix.dat.gz nav.dat.gz awy.dat.gz

usage: navdata.py <raw folder> <output folder>
       navdata.py --dfd <navigraph.s3db> <output folder>
Magnetic variation comes from the World Magnetic Model (python package pygeomag) when it is installed,
otherwise from the nearest airport of the database already in the output folder.
"""
import collections, csv, datetime, gzip, json, math, os, re, sqlite3, sys

NM = 1852.0
FT = 0.3048


def variation_source(installed=None):
    try:
        from pygeomag import GeoMag
        model = GeoMag(coefficients_file='wmm/WMM_2025.COF')
        now = datetime.date.today()
        year = now.year + (now.timetuple().tm_yday - 1) / 365.0
        year = min(max(year, 2025.0), 2029.9)
        return lambda lat, lon: round(model.calculate(glat=lat, glon=lon, alt=0, time=year).d, 1)
    except Exception as e:  # without the model, take the figure of the nearest airport already installed
        known = nearest_variation(installed)
        if known:
            return known
        print('warning: no magnetic model (%s); magnetic figures will equal the true ones' % e)
        return lambda lat, lon: 0.0


def nearest_variation(installed):
    """Magnetic variation from the airports of a database that is already installed, or None."""
    try:
        with open(f'{installed}/airports.json', encoding='utf-8') as f:
            airports = json.load(f)['airports'].values()
    except (OSError, TypeError, ValueError, KeyError):
        return None
    cells = collections.defaultdict(list)
    for a in airports:
        cells[(math.floor(a['y']), math.floor(a['x']))].append((a['y'], a['x'], a['m']))
    if not cells:
        return None

    def look(lat, lon):
        row, column = math.floor(lat), math.floor(lon)
        for reach in (1, 3, 8, 30, 180):
            near = [p for r in range(max(row - reach, -90), min(row + reach, 90) + 1)
                    for c in range(column - reach, column + reach + 1)
                    for p in cells.get((r, (c + 180) % 360 - 180), ())]
            if near:
                squeeze = math.cos(math.radians(lat))
                return min(near, key=lambda p: (p[0] - lat) ** 2 + (((p[1] - lon + 180) % 360 - 180) * squeeze) ** 2)[2]
        return 0.0

    return look


def number(text, default=None):
    try:
        return float(text)
    except (TypeError, ValueError):
        return default


def distance(a, b, c, d):
    k = math.cos(math.radians((a + c) / 2))
    x = ((d - b + 540) % 360 - 180) * k
    return math.hypot(x, c - a) * 60.0


def bearing(a, b, c, d):
    la, lc, dl = math.radians(a), math.radians(c), math.radians(d - b)
    y = math.sin(dl) * math.cos(lc)
    x = math.cos(la) * math.sin(lc) - math.sin(la) * math.cos(lc) * math.cos(dl)
    return math.degrees(math.atan2(y, x)) % 360


def move(lat, lon, brg, metres):
    r = metres / 6371008.8
    la, lo, b = math.radians(lat), math.radians(lon), math.radians(brg)
    la2 = math.asin(math.sin(la) * math.cos(r) + math.cos(la) * math.sin(r) * math.cos(b))
    lo2 = lo + math.atan2(math.sin(b) * math.sin(r) * math.cos(la), math.cos(r) - math.sin(la) * math.sin(la2))
    return math.degrees(la2), (math.degrees(lo2) + 540) % 360 - 180


class Regions:
    """The two-letter ICAO region of a place: that of the nearest airport."""

    def __init__(self, airports):
        self.grid = collections.defaultdict(list)
        for code, a in airports.items():
            if a['t'] > 0 or re.match(r'^[A-Z]{4}$', code):
                self.grid[(int(a['y'] // 2), int(a['x'] // 2))].append((a['y'], a['x'], code[:2]))

    def at(self, lat, lon):
        i, j = int(lat // 2), int(lon // 2)
        for ring in (1, 2, 4, 8):
            best = None
            for di in range(-ring, ring + 1):
                for dj in range(-ring, ring + 1):
                    for y, x, region in self.grid.get((i + di, j + dj), ()):
                        d = distance(lat, lon, y, x)
                        if best is None or d < best[0]:
                            best = (d, region)
            if best:
                return best[1]
        return 'ZZ'


def r6(v):
    return round(v, 6)


def rows(path):
    with open(path, newline='', encoding='utf-8') as f:
        yield from csv.DictReader(f)


def lines(path):
    with gzip.open(path, 'rt', encoding='latin-1') as f:
        for n, line in enumerate(f):
            part = line.split()
            if n < 2 or not part or part[0] == '99':
                continue
            yield part


def from_free(raw, magvar):
    airports, alias, by_id = {}, {}, {}
    kinds = {'large_airport': 2, 'medium_airport': 1, 'small_airport': 0}
    for a in rows(f'{raw}/airports.csv'):
        if a['type'] not in kinds:
            continue
        ids = [c for c in (a['icao_code'], a['ident'], a['gps_code']) if re.match(r'^[A-Z0-9]{4}$', c or '')]
        if not ids:
            continue
        code = ids[0]
        if code in airports:
            continue
        lat, lon = float(a['latitude_deg']), float(a['longitude_deg'])
        airports[code] = {'n': a['name'][:40], 'y': r6(lat), 'x': r6(lon), 'e': round(number(a['elevation_ft'], 0)),
                          't': kinds[a['type']], 'rw': [], 'ls': [], 'f': []}
        by_id[a['id']] = code
        for other in ids[1:]:
            if other != code:
                alias[other] = code
    for r in rows(f'{raw}/runways.csv'):
        code = by_id.get(r['airport_ref'])
        if not code or r['closed'] == '1':
            continue
        a = airports[code]
        length = number(r['length_ft'], 0) * FT
        if length < 300:
            continue
        width = (number(r['width_ft'], 100) or 100) * FT
        hard = 1 if re.search(r'ASP|CON|PEM|BIT|PAV', r['surface'].upper()) else 0
        ends = []
        for side in ('le', 'he'):
            m = re.match(r'^(\d{1,2})([LCR]?)$', r[f'{side}_ident'].strip().upper())
            if not m or not 1 <= int(m.group(1)) <= 36:
                continue
            ends.append((side, f'{int(m.group(1)):02d}{m.group(2)}'))
        for side, ident in ends:
            other = 'he' if side == 'le' else 'le'
            lat, lon = number(r[f'{side}_latitude_deg']), number(r[f'{side}_longitude_deg'])
            lat2, lon2 = number(r[f'{other}_latitude_deg']), number(r[f'{other}_longitude_deg'])
            true = number(r[f'{side}_heading_degT'])
            if true is None and None not in (lat, lon, lat2, lon2):
                true = bearing(lat, lon, lat2, lon2)
            if true is None:
                true = (int(ident[:2]) * 10 + magvar(a['y'], a['x'])) % 360
            if lat is None or lon is None:
                lat, lon = move(a['y'], a['x'], (true + 180) % 360, length / 2)
            elev = number(r[f'{side}_elevation_ft'])
            displaced = number(r[f'{side}_displaced_threshold_ft'], 0) * FT
            a['rw'].append([ident, r6(lat), r6(lon), round(a['e'] if elev is None else elev), round(true, 2),
                            round(length), round(width), round(displaced), hard])
    # an airport without a single usable runway is of no use to the flight computer
    for code in [c for c, a in airports.items() if not a['rw'] and a['t'] == 0]:
        del airports[code]
    alias = {k: v for k, v in alias.items() if v in airports and k not in airports}
    for f in rows(f'{raw}/airport-frequencies.csv'):
        code = by_id.get(f['airport_ref'])
        mhz = number(f['frequency_mhz'])
        if code in airports and mhz:
            airports[code]['f'].append([f['type'][:6], (f['description'] or f['type'])[:24], round(mhz, 3)])
    for code, a in airports.items():
        a['m'] = magvar(a['y'], a['x'])
    regions = Regions(airports)
    for code, a in airports.items():
        a['r'] = code[:2] if re.match(r'^[A-Z]{4}$', code) else regions.at(a['y'], a['x'])

    # ---- radio aids: current ones from OurAirports, filled up from FlightGear
    vhf, ndb = [], []
    seen = collections.defaultdict(list)

    def known(ident, family, lat, lon):
        return any(distance(lat, lon, y, x) < 8 for y, x in seen[(ident, family)])

    vtypes = {'VOR': 1, 'VOR-DME': 2, 'DME': 3, 'TACAN': 4, 'VORTAC': 5}
    for n in rows(f'{raw}/navaids.csv'):
        lat, lon = number(n['latitude_deg']), number(n['longitude_deg'])
        khz = number(n['frequency_khz'])
        ident = n['ident'].strip().upper()
        if lat is None or not khz or not re.match(r'^[A-Z0-9]{1,5}$', ident):
            continue
        airport = n['associated_airport'] if n['associated_airport'] in airports else ''
        if n['type'] in vtypes:
            decl = number(n['slaved_variation_deg'])
            if decl is None:
                decl = number(n['magnetic_variation_deg'], 0)
            vhf.append([ident, n['name'][:30], vtypes[n['type']], r6(lat), r6(lon),
                        round(number(n['elevation_ft'], 0)), round(khz / 1000, 2),
                        {'HIGH': 130, 'MEDIUM': 100, 'LOW': 60}.get(n['power'], 100), round(decl, 1), airport,
                        regions.at(lat, lon)])
            seen[(ident, 'V')].append((lat, lon))
        elif n['type'] in ('NDB', 'NDB-DME'):
            ndb.append([ident, n['name'][:30], r6(lat), r6(lon), round(khz, 1),
                        {'HIGH': 100, 'MEDIUM': 50, 'LOW': 25}.get(n['power'], 50), airport, regions.at(lat, lon)])
            seen[(ident, 'N')].append((lat, lon))

    loc, glide, dme = {}, {}, {}
    for p in lines(f'{raw}/nav.dat.gz'):
        code = p[0]
        if len(p) < 9:
            continue
        lat, lon, elev = float(p[1]), float(p[2]), float(p[3])
        if code == '3' and not known(p[7], 'V', lat, lon):
            name = ' '.join(p[8:])
            kind = 2 if 'VOR-DME' in name else 5 if 'VORTAC' in name else 1
            vhf.append([p[7], name[:30], kind, r6(lat), r6(lon), round(elev), int(p[4]) / 100, int(float(p[5])),
                        round(float(p[6]), 1), '', regions.at(lat, lon)])
        elif code == '2' and not known(p[7], 'N', lat, lon):
            ndb.append([p[7], ' '.join(p[8:])[:30], r6(lat), r6(lon), float(p[4]), int(float(p[5])), '',
                        regions.at(lat, lon)])
        elif code in ('4', '5', '6', '12'):
            # ... bearing-or-angle ident airport runway name (some lines leave a middle column out)
            ident, airport, runway, name = p[-4], p[-3], p[-2], p[-1]
            figure = number(p[-5])
            if figure is None or not re.match(r'^\d\d[LCR]?$', runway):
                continue
            key = (airport, runway, ident)
            if code in ('4', '5'):
                loc[key] = (lat, lon, elev, int(p[4]) / 100, figure, name)
            elif code == '6':
                glide[key] = (lat, lon, elev, int(figure // 1000) / 100)
            elif 'ILS' in name:
                dme[key] = (lat, lon, elev)
    for (code, runway, ident), (lat, lon, elev, mhz, true, name) in loc.items():
        code = alias.get(code, code)
        a = airports.get(code)
        if not a:
            continue
        runway_ids = {r[0]: r for r in a['rw']}
        key = (alias.get(code, code), runway, ident)
        rwy = runway_ids.get(runway)
        if not rwy:  # the runway was renumbered since the localizer data: take the one it points along
            close = [r for r in a['rw'] if abs((r[4] - true + 180) % 360 - 180) < 8 and r[0][2:] == runway[2:]]
            if not close:
                continue
            rwy = close[0]
        if any(l[0] == rwy[0] for l in a['ls']):
            continue
        source = next((k for k in glide if k[2] == ident and k[1] == runway and alias.get(k[0], k[0]) == code), None)
        gs = glide.get(source)
        dk = next((k for k in dme if k[2] == ident and k[1] == runway and alias.get(k[0], k[0]) == code), None)
        d = dme.get(dk)
        category = 4 if 'cat-III' in name else 3 if 'cat-II' in name else 2 if 'cat-I' in name else 1 if 'LOC' in name else 2
        a['ls'].append([rwy[0], ident, mhz, category, r6(lat), r6(lon), round(true, 2),
                        gs[3] if gs else 0, r6(gs[0]) if gs else 0, r6(gs[1]) if gs else 0, round(gs[2]) if gs else 0,
                        r6(d[0]) if d else 0, r6(d[1]) if d else 0, round(d[2]) if d else 0])

    fixes = []
    for p in lines(f'{raw}/fix.dat.gz'):
        if len(p) >= 3:
            lat, lon = float(p[0]), float(p[1])
            fixes.append([p[2], r6(lat), r6(lon), regions.at(lat, lon)])

    segments = collections.defaultdict(list)
    for p in lines(f'{raw}/awy.dat.gz'):
        if len(p) < 10:
            continue
        a = (p[0], r6(float(p[1])), r6(float(p[2])))
        b = (p[3], r6(float(p[4])), r6(float(p[5])))
        for name in p[9].split('-'):
            segments[name].append((a, b, int(p[6])))
    airways = {name: chains(s) for name, s in segments.items()}

    ident = {'provider': 'Free data', 'cycle': '1311', 'from': '2013-10-17', 'to': '2013-11-14',
             'note': 'Airports, runways and radio aids: OurAirports, %s. Fixes, airways and ILS: FlightGear, '
                     'cycle 2013.10.' % datetime.date.today().isoformat()}
    return airports, alias, vhf, ndb, fixes, airways, ident, regions, {}


def chains(segments):
    """Orders the pieces of one airway into runs: [[level, [ident, lat, lon], ...], ...]."""
    graph, level = collections.defaultdict(list), 0
    for a, b, lv in segments:
        level |= 1 if lv == 2 else 2  # high / low
        if b not in graph[a]:
            graph[a].append(b)
        if a not in graph[b]:
            graph[b].append(a)
    used, out = set(), []
    order = sorted(graph, key=lambda n: (len(graph[n]) != 1, n))
    for start in order:
        for first in graph[start]:
            if frozenset((start, first)) in used:
                continue
            run = [start, first]
            used.add(frozenset((start, first)))
            while True:
                here, back = run[-1], run[-2]
                options = [n for n in graph[here] if frozenset((here, n)) not in used]
                if not options:
                    break
                # at a fork carry on as straight as possible
                heading = bearing(back[1], back[2], here[1], here[2])
                options.sort(key=lambda n: abs((bearing(here[1], here[2], n[1], n[2]) - heading + 180) % 360 - 180))
                used.add(frozenset((here, options[0])))
                run.append(options[0])
            out.append([level] + [list(n) for n in run])
    return out


# ------------------------------------------------------------------ Navigraph (DFD, ARINC 424 in SQLite)

def from_dfd(path, magvar):
    db = sqlite3.connect(path)
    db.row_factory = sqlite3.Row
    tables = {r[0] for r in db.execute("select name from sqlite_master where type in ('table','view')")}

    def table(*names):
        for n in names:
            if n in tables:
                yield from (dict(r) for r in db.execute(f'select * from {n}'))

    airports = {}
    for a in table('tbl_airports', 'tbl_pa_airports'):
        code = a['airport_identifier']
        airports[code] = {'n': (a.get('airport_name') or code)[:40], 'y': r6(a['airport_ref_latitude']),
                          'x': r6(a['airport_ref_longitude']), 'e': round(a.get('elevation') or 0), 't': 1,
                          'r': a.get('icao_code') or code[:2], 'rw': [], 'ls': [], 'f': [],
                          'ta': a.get('transition_altitude') or 0, 'tl': a.get('transition_level') or 0,
                          'sl': a.get('speed_limit') or 0, 'sla': a.get('speed_limit_altitude') or 0}
    for code, a in airports.items():
        a['m'] = magvar(a['y'], a['x'])
    for r in table('tbl_runways', 'tbl_pg_runways'):
        a = airports.get(r['airport_identifier'])
        if not a:
            continue
        ident = r['runway_identifier'][2:]
        length = (r.get('runway_length') or 0) * FT
        a['t'] = max(a['t'], 2 if length > 2400 else 1)
        a['rw'].append([ident, r6(r['runway_latitude']), r6(r['runway_longitude']),
                        round(r.get('landing_threshold_elevation') or a['e']), round(r.get('runway_true_bearing') or
                        ((r.get('runway_magnetic_bearing') or 0) + a['m']) % 360, 2), round(length),
                        round((r.get('runway_width') or 148) * FT),
                        round((r.get('displaced_threshold_distance') or 0) * FT), 1])
    for l in table('tbl_localizers_glideslopes', 'tbl_pi_localizers_glideslopes'):
        a = airports.get(l['airport_identifier'])
        if not a:
            continue
        category = {'0': 1, '1': 2, '2': 3, '3': 4}.get(str(l.get('ils_mls_gls_category')), 2)
        a['ls'].append([l['runway_identifier'][2:], l['llz_identifier'], l['llz_frequency'], category,
                        r6(l['llz_latitude']), r6(l['llz_longitude']),
                        round(((l.get('llz_bearing') or 0) + a['m']) % 360, 2), l.get('gs_angle') or 0,
                        r6(l.get('gs_latitude') or 0), r6(l.get('gs_longitude') or 0),
                        round(l.get('gs_elevation') or 0), 0, 0, 0])
    regions = Regions(airports)
    vhf, ndb, fixes = [], [], []
    for v in table('tbl_vhfnavaids', 'tbl_d_vhfnavaids'):
        lat, lon = v.get('vor_latitude') or v.get('dme_latitude'), v.get('vor_longitude') or v.get('dme_longitude')
        if lat is None:
            continue
        cls = (v.get('navaid_class') or '').ljust(5)
        kind = 3 if cls[0] != 'V' else 5 if cls[1] in 'TM' else 2 if cls[1] == 'D' else 1
        vhf.append([v['vor_identifier'], (v.get('vor_name') or '')[:30], kind, r6(lat), r6(lon),
                    round(v.get('dme_elevation') or 0), v.get('vor_frequency') or 0, v.get('range') or 100,
                    v.get('station_declination') or 0, v.get('airport_identifier') or '', v.get('icao_code') or ''])
    for n in table('tbl_enroute_ndbnavaids', 'tbl_db_enroute_ndbnavaids', 'tbl_terminal_ndbnavaids', 'tbl_pn_terminal_ndbnavaids'):
        ndb.append([n['ndb_identifier'], (n.get('ndb_name') or '')[:30], r6(n['ndb_latitude']), r6(n['ndb_longitude']),
                    n.get('ndb_frequency') or 0, n.get('range') or 50, n.get('airport_identifier') or '',
                    n.get('icao_code') or ''])
    for w in table('tbl_enroute_waypoints', 'tbl_ea_enroute_waypoints'):
        fixes.append([w['waypoint_identifier'], r6(w['waypoint_latitude']), r6(w['waypoint_longitude']),
                      w.get('icao_code') or ''])
    for w in table('tbl_terminal_waypoints', 'tbl_pc_terminal_waypoints'):
        fixes.append([w['waypoint_identifier'], r6(w['waypoint_latitude']), r6(w['waypoint_longitude']),
                      w.get('icao_code') or '', w.get('region_code') or ''])
    segments = collections.defaultdict(list)
    previous = None
    for p in sorted(table('tbl_enroute_airways', 'tbl_er_enroute_airways'), key=lambda r: (r['route_identifier'], r['seqno'])):
        here = (p['waypoint_identifier'], r6(p['waypoint_latitude']), r6(p['waypoint_longitude']))
        if previous and previous[0] == p['route_identifier']:
            level = {'H': 2, 'L': 1}.get(p.get('flightlevel'), 2)
            segments[p['route_identifier']].append((previous[1], here, level))
        end = (p.get('waypoint_description_code') or '  ')[1:2] == 'E'
        previous = None if end else (p['route_identifier'], here)
    airways = {name: chains(s) for name, s in segments.items()}
    procedures = dfd_procedures(table, airports)
    header = next(table('tbl_header', 'tbl_hdr_header'), {})
    cycle = str(header.get('current_airac') or header.get('cycle') or '0000')
    ident = {'provider': 'Navigraph', 'cycle': cycle, 'from': '', 'to': '',
             'note': 'Navigraph DFD file, cycle %s.' % cycle}
    return airports, {}, vhf, ndb, fixes, airways, ident, regions, procedures


def dfd_leg(r):
    code = r.get('waypoint_identifier')
    fix = None
    if code and r.get('waypoint_latitude') is not None:
        fix = [code, r6(r['waypoint_latitude']), r6(r['waypoint_longitude']), r.get('waypoint_icao_code') or '']
    description = (r.get('waypoint_description_code') or '    ').ljust(4)
    leg = {'t': r['path_termination']}
    if fix:
        leg['f'] = fix
    if description[1] in 'YB':
        leg['ov'] = 1
    for key, column in (('th', 'theta'), ('rho', 'rho'), ('c', 'magnetic_course'), ('va', 'vertical_angle'), ('rnp', 'rnp')):
        if r.get(column) not in (None, '', 0):
            leg[key] = r[column]
    if r.get('route_distance_holding_distance_time') not in (None, ''):
        v = r['route_distance_holding_distance_time']
        if str(r.get('distance_time') or '') == 'T':
            leg['tm'] = v
        else:
            leg['d'] = v
    if r.get('recommanded_navaid') and r.get('recommanded_navaid_latitude') is not None:
        leg['nav'] = [r['recommanded_navaid'], r6(r['recommanded_navaid_latitude']), r6(r['recommanded_navaid_longitude']), '']
    if r.get('center_waypoint') and r.get('center_waypoint_latitude') is not None:
        leg['arc'] = [r['center_waypoint'], r6(r['center_waypoint_latitude']), r6(r['center_waypoint_longitude']), '']
        if r.get('arc_radius'):
            leg['r'] = r['arc_radius']
    if r.get('altitude_description') or r.get('altitude1'):
        leg['alt'] = [(r.get('altitude_description') or '@').strip() or '@', r.get('altitude1'), r.get('altitude2')]
    if r.get('speed_limit'):
        leg['spd'] = [(r.get('speed_limit_description') or '-').strip() or '-', r['speed_limit']]
    if r.get('turn_direction') in ('L', 'R'):
        leg['turn'] = r['turn_direction']
    if r.get('transition_altitude'):
        leg['ta'] = r['transition_altitude']
    # approach roles, ARINC 424 waypoint description column 4
    role = {'A': 0, 'B': 1, 'C': 2, 'D': 3, 'E': 4, 'F': 5, 'H': 6, 'I': 7, 'M': 8}.get(description[3])
    if role is not None:
        leg['desc'] = role
    return leg, description


def dfd_procedures(table, airports):
    out = collections.defaultdict(lambda: {'sids': [], 'stars': [], 'apps': []})

    def collect(tables, kind, runway_types, common_types, enroute_types):
        found = {}
        for r in sorted(table(*tables), key=lambda r: (r['airport_identifier'], r['procedure_identifier'],
                                                       r['route_type'], r.get('transition_identifier') or '', r['seqno'])):
            code = r['airport_identifier']
            key = (code, r['procedure_identifier'])
            p = found.get(key)
            if p is None:
                p = found[key] = {'i': r['procedure_identifier'], 'rt': {}, 'c': [], 'et': {}}
                out[code][kind].append(p)
            leg, _ = dfd_leg(r)
            route, trans = str(r['route_type']), (r.get('transition_identifier') or '').strip()
            if route in runway_types:
                names = [trans]
                if trans.endswith('B'):  # both parallel runways
                    names = [trans[:-1] + s for s in 'LRC'
                             if any(x[0] == trans[2:-1] + s for x in airports.get(code, {}).get('rw', []))]
                for n in names:
                    p['rt'].setdefault(code + n[2:], []).append(leg)
            elif route in enroute_types:
                p['et'].setdefault(trans, []).append(leg)
            else:
                if trans.startswith('RW'):
                    p['rt'].setdefault(code + trans[2:], [])
                p['c'].append(leg)
        for p in found.values():
            p['rt'] = [{'i': k, 'l': v} for k, v in p['rt'].items()]
            p['et'] = [{'i': k, 'l': v} for k, v in p['et'].items()]
            if not p['rt']:  # valid for every runway
                code = next(c for (c, i), q in found.items() if q is p)
                p['rt'] = [{'i': code + r[0], 'l': []} for r in airports.get(code, {}).get('rw', [])]

    collect(('tbl_sids', 'tbl_pd_sids'), 'sids', '14FT', '25M', '36SV')
    collect(('tbl_stars', 'tbl_pe_stars'), 'stars', '369S', '258M', '147F')

    found = {}
    for r in sorted(table('tbl_iaps', 'tbl_pf_iaps'), key=lambda r: (r['airport_identifier'], r['procedure_identifier'],
                                                                     r.get('transition_identifier') or '', r['seqno'])):
        code, name = r['airport_identifier'], r['procedure_identifier']
        p = found.get((code, name))
        if p is None:
            m = re.match(r'^([A-Z])(\d\d)([LCR]?)-?([A-Z0-9]?)$', name)
            if not m:
                continue
            p = found[(code, name)] = {'i': name, 'rwy': code + m.group(2) + m.group(3), 'suffix': m.group(4),
                                       'type': m.group(1), 'tr': {}, 'legs': [], 'missed': [], 'after': False}
            out[code]['apps'].append(p)
        leg, description = dfd_leg(r)
        if str(r['route_type']) == 'A':
            p['tr'].setdefault((r.get('transition_identifier') or '').strip(), []).append(leg)
        elif p['after'] or description[2] == 'M' or str(r['route_type']) == 'Z':
            p['after'] = True
            p['missed'].append(leg)
        else:
            p['legs'].append(leg)
            if description[3] == 'M':
                p['after'] = True
    for p in found.values():
        p['tr'] = [{'i': k, 'l': v} for k, v in p['tr'].items()]
        del p['after']
    return out


def main():
    args = sys.argv[1:]
    # the folder being written to may already hold a database to borrow magnetic variation from
    magvar = variation_source(args[-1] if args else None)
    if args and args[0] == '--dfd':
        data = from_dfd(args[1], magvar)
        out = args[2]
    else:
        data = from_free(args[0], magvar)
        out = args[1]
    airports, alias, vhf, ndb, fixes, airways, ident, _, procedures = data
    os.makedirs(out, exist_ok=True)

    def write(name, value):
        with open(f'{out}/{name}', 'w', encoding='utf-8') as f:
            json.dump(value, f, ensure_ascii=False, separators=(',', ':'))

    write('ident.json', ident)
    write('airports.json', {'airports': airports, 'alias': alias})
    write('navaids.json', {'vhf': vhf, 'ndb': ndb})
    write('fixes.json', fixes)
    write('airways.json', airways)
    # localizers on their own, for the radio receivers: ident, MHz, aerial position, true course,
    # aerodrome elevation, DME position
    write('ils.json', [[l[1], l[2], l[4], l[5], l[6], a['e'], l[11], l[12]] for a in airports.values() for l in a['ls']])
    # terminal procedures: one file per first two letters, read only when an airport is looked at
    folder = f'{out}/procedures'
    os.makedirs(folder, exist_ok=True)
    for old in os.listdir(folder):
        os.remove(f'{folder}/{old}')
    groups = collections.defaultdict(dict)
    for code, p in procedures.items():
        groups[code[:2]][code] = p
    for prefix, value in groups.items():
        write(f'procedures/{prefix}.json', value)
    write('procedures/index.json', sorted(groups))
    print('airports', len(airports), 'vhf', len(vhf), 'ndb', len(ndb), 'fixes', len(fixes), 'airways', len(airways),
          'ILS', sum(len(a['ls']) for a in airports.values()), 'procedure airports', len(procedures))


if __name__ == '__main__':
    main()
