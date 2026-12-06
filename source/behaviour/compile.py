"""records.json + converted model -> controls.json consumed by the bridge and the app."""
import json, re, collections
R = json.load(open('records.json'))
G = json.load(open('/tmp/a320/out/cockpit.gltf'))
A = json.load(open('/tmp/a320/out/anims.json'))
NODES = {n.get('name') for n in G['nodes']}
# names are case-insensitive in the simulator
CANON = {str(n).lower(): n for n in NODES}
CANON_A = {n.lower(): n for n in A}
def canon(x): return CANON.get(str(x).lower(), x) if x else x
for r in R:
    r['node'] = canon(r['node'])
    for k in ('ANIM_NAME', 'ANIM_NAME_SWITCH', 'NODE_ID'):
        v = r['params'].get(k)
        if v: r['params'][k] = CANON_A.get(v.lower(), canon(v))
    # a push button that shares a knob's script block but has its own cap is a control of its own
    a = r['params'].get('ANIM_NAME')
    if r['template'].endswith('Push_Button_Held') and a in NODES and a != r['node']: r['node'] = a
INTERACT = re.compile(r'Push_Button(?!.*Emissive)|GT_Switch|Knob|MouseRect|Interaction_(?!Tooltip)|Lever_|AUTOPILOT_Push|Interaction_Base', re.I)
EMIT = re.compile(r'Emissive|LIGHTING', re.I)
controls, lights, vis, updates = {}, {}, {}, []
def clean(s): return ' '.join(re.sub(r'\(\*.*?\*\)', ' ', s, flags=re.S).split())
def good(s): s = clean(s or ''); return s if s and '#' not in s else ''
def add(lst, v):
    if v and v not in lst: lst.append(v)

for r in R:
    t, node, p = r['template'], r['node'], r['params']
    if t == '<Update>' or t.lower() == 'asobo_gt_update':
        c = good(p.get('UPDATE_CODE'))
        if c and c not in [u['code'] for u in updates]: updates.append({'node': node, 'code': c, 'once': (r['params'].get('ONCE') or r['params'].get('UPDATE_ONCE', '')).lower() == 'true'})
        continue
    if not node or '#' in node: continue
    if t.endswith('Visibility_Code'):
        if good(p.get('VISIBILITY_CODE')): vis[node] = good(p['VISIBILITY_CODE'])
        continue
    inter = bool(INTERACT.search(t)) or t.endswith('GT_Anim_Code') or t.endswith('GT_Anim')
    rank = 2 if inter else 1
    def light(name, code, pot=None):
        code = good(code)
        if not code or name not in NODES: return
        if name not in lights or lights[name]['rank'] < rank:
            lights[name] = {'code': code, 'rank': rank, 'pot': pot}
    for n in (1, 2, 3, 4):
        light(f'{node}_SEQ{n}', p.get(f'SEQ{n}_EMISSIVE_CODE') or p.get(f'SEQ{n}_CODE'), p.get(f'POTENTIOMETER_SEQ{n}'))
    if EMIT.search(t) and good(p.get('EMISSIVE_CODE')):
        pot = p.get('POTENTIOMETER') if 'LIGHTING' in t or 'Potentiometer' in t else None
        target = node
        if target in NODES and (target not in lights):
            lights[target] = {'code': good(p['EMISSIVE_CODE']), 'rank': 1, 'pot': pot}
    if not inter: continue
    anim = p.get('ANIM_NAME') or node
    c = controls.setdefault(node, {'node': node, 'anim': anim if anim in A else (node if node in A else ''),
        'kind': '', 'press': [], 'release': [], 'cw': [], 'ccw': [], 'push': [], 'pull': [], 'drag': [],
        'states': [], 'anim_code': '', 'down_state': '', 'sounds': [], 'templates': [], 'held': False})
    if not c['anim'] and anim in A: c['anim'] = anim
    add(c['templates'], t.replace('ASOBO_', ''))
    if t.endswith('Dummy') and 'Push' in t: continue
    callback = good(p.get('CALLBACKCODE_DEFAULT_IM'))
    if callback and 'MouseRect' in t:
        for dst in ('press', 'cw', 'ccw'): add(c[dst], callback)
    if p.get('H_EVENT') and 'Interaction_Base' in t and '#' not in p['H_EVENT']:
        add(c['press'], f"(>H:{p['H_EVENT'].strip()})")
    for key, dst in (('LEFT_SINGLE_CODE', 'press'), ('LEFT_LEAVE_CODE', 'release'), ('LEFT_RELEASE_CODE', 'release'),
                     ('CLOCKWISE_CODE', 'cw'), ('ANTICLOCKWISE_CODE', 'ccw'), ('PUSH_CODE', 'push'), ('PULL_CODE', 'pull'),
                     ('POSITIVE_AXIS_CODE', 'cw'), ('NEGATIVE_AXIS_CODE', 'ccw'), ('DRAG_CODE', 'drag')):
        add(c[dst], good(p.get(key)))
    if 'Lever' in t: add(c['press'], good(p.get('DOWN_CODE'))); add(c['release'], good(p.get('RELEASE_CODE') or p.get('UP_CODE')))
    if p.get('ANIM_NAME') in (c['anim'], node) and good(p.get('ANIM_CODE')):
        c['anim_code'] = good(p['ANIM_CODE'])
        # the code counts in units of the template's animation length; the app counts in percent
        length = str(p.get('ANIM_LENGTH', '100')).strip()
        if re.fullmatch(r'[0-9.]+', length) and float(length) not in (0.0, 100.0):
            c['anim_code'] += f' {100 / float(length):.6g} *'
    if good(p.get('THROTTLE_ANIM_CODE')) and not c['anim_code']: c['anim_code'] = good(p['THROTTLE_ANIM_CODE'])
    if good(p.get('DOWN_STATE_CODE')): c['down_state'] = good(p['DOWN_STATE_CODE'])
    if 'MOMENTARY' in p and 'Push_Button' in t: c['momentary'] = True
    if 'Held' in t: c['held'] = True
    if re.search('INVERT(ED)?_ANIM', ' '.join(k for k in p if k.startswith('INVERT'))): c['invert'] = True
    for key in ('WWISE_EVENT_1', 'WWISE_EVENT_2', 'WWISE_EVENT'):
        v = p.get(key, '').strip()
        if v and '#' not in v and len(c['sounds']) < 3: add(c['sounds'], v)
    if 'Switch' in t and not c['states']:
        var, typ = p.get('SWITCH_POSITION_VAR'), p.get('SWITCH_POSITION_TYPE', 'L')
        m = re.search(r'(\d)States', t)
        n = int(p.get('NUM_STATES') or (m.group(1) if m else 0) or p.get('KNOB_NUM_STATE') or 0)
        if not n: n = max([int(k[9:]) + 1 for k in p if re.fullmatch(r'CODE_POS_\d+', k)] or [0])
        for i in range(n):
            code = good(p.get(f'CODE_POS_{i}')) or (f'{i} (>{typ}:{var})' if var and '#' not in var else '')
            test = good(p.get(f'STATE{i}_TEST')) or (f'({typ}:{var}) {i} ==' if var and '#' not in var else '')
            if code: c['states'].append({'code': code, 'test': test})
    if p.get('SWITCH_DIRECTION'): c['direction'] = p['SWITCH_DIRECTION']

exec(open('handmade.py').read())

# a legend that is "always on" in the simulator still needs aircraft power for its lamp
for name, l in lights.items():
    if l['code'].strip() == '1' and (l.get('pot') or name.startswith('PUSH_')):
        l['code'] = '(L:A32NX_ELEC_AC_1_BUS_IS_POWERED, Bool)'

for c in controls.values():
    t = ' '.join(c['templates'])
    if c['push'] or c['pull']: c['kind'] = 'pushpull'
    elif 'Lever' in t: c['kind'] = 'lever'
    elif c['states']: c['kind'] = 'switch'
    elif c['cw'] or c['ccw']: c['kind'] = 'knob'
    elif c['press'] or c['release']: c['kind'] = 'button'
    else: c['kind'] = 'display'
# upper and lower ECAM screens dim and switch off with their own brightness knobs
for node, pot in (('SCREEN_EICAS1', '92'), ('SCREEN_EICAS2', '93')):
    if node in lights: lights[node]['pot'] = pot
for l in lights.values(): del l['rank']
out = {'controls': [c for c in controls.values() if c['node'] in NODES or c['anim']],
       'lights': [{'node': k, **v} for k, v in lights.items()],
       'visibility': [{'node': k, 'code': v} for k, v in vis.items() if k in NODES], 'updates': updates}
json.dump(out, open('controls.json', 'w'), indent=0)
print(collections.Counter(c['kind'] for c in out['controls']))
print({k: len(v) for k, v in out.items()})
