# Controls whose definitions live in the simulator itself and are not part of FlyByWire's files.
def switch(node, states, sound='lswitch'):
    controls[node] = {'node': node, 'anim': node, 'kind': '', 'press': [], 'release': [], 'cw': [], 'ccw': [], 'push': [],
        'pull': [], 'drag': [], 'states': [{'code': c, 'test': t} for c, t in states], 'anim_code': '', 'down_state': '',
        'sounds': [sound], 'templates': ['handmade'], 'held': False, 'direction': 'Vertical'}
def circuit(n, on):
    return f"(A:CIRCUIT SWITCH ON:{n}, Bool) {'!' if on else ''} if{{ {n} (>K:ELECTRICAL_CIRCUIT_TOGGLE) }}"
# states are listed from the lower position to the upper one
switch('SWITCH_OVHD_EXTLT_NOSE', [
    (f"2 (>L:LIGHTING_LANDING_1) {circuit(17, False)} {circuit(20, False)}", '(L:LIGHTING_LANDING_1) 2 =='),
    (f"1 (>L:LIGHTING_LANDING_1) {circuit(17, False)} {circuit(20, True)}", '(L:LIGHTING_LANDING_1) 1 =='),
    (f"0 (>L:LIGHTING_LANDING_1) {circuit(17, True)} {circuit(20, True)}", '(L:LIGHTING_LANDING_1) 0 ==')])
for side, n, c in (('L', 2, 18), ('R', 3, 19)):
    switch(f'SWITCH_OVHD_EXTLT_LAND{side}', [
        (f"2 (>L:LIGHTING_LANDING_{n}) 1 (>L:LANDING_{n}_Retracted) {circuit(c, False)}", f'(L:LIGHTING_LANDING_{n}) 2 =='),
        (f"1 (>L:LIGHTING_LANDING_{n}) 0 (>L:LANDING_{n}_Retracted) {circuit(c, False)}", f'(L:LIGHTING_LANDING_{n}) 1 =='),
        (f"0 (>L:LIGHTING_LANDING_{n}) 0 (>L:LANDING_{n}_Retracted) {circuit(c, True)}", f'(L:LIGHTING_LANDING_{n}) 0 ==')])
switch('SWITCH_OVHD_EXTLT_STROBE', [
    ('2 (>L:LIGHTING_STROBE_0) 0 (>L:STROBE_0_AUTO) 0 (>K:STROBES_OFF)', '(L:LIGHTING_STROBE_0) 2 =='),
    ('1 (>L:LIGHTING_STROBE_0) 1 (>L:STROBE_0_AUTO) 0 (>K:STROBES_OFF)', '(L:LIGHTING_STROBE_0) 1 =='),
    ('0 (>L:LIGHTING_STROBE_0) 0 (>L:STROBE_0_AUTO) 0 (>K:STROBES_ON)', '(L:LIGHTING_STROBE_0) 0 ==')])
switch('A32NX_KNOB_SELECTOR_ALT', [
    ('0 (>L:A32NX_FCU_ALT_INCREMENT_1000)', '(L:A32NX_FCU_ALT_INCREMENT_1000) 0 =='),
    ('1 (>L:A32NX_FCU_ALT_INCREMENT_1000)', '(L:A32NX_FCU_ALT_INCREMENT_1000) 1 ==')], 'fcubutton')
controls['A32NX_KNOB_SELECTOR_ALT'].update(anim='A32NX_KNOB_AUTOPILOT_SELECTOR_ALT',
    press=['(L:A32NX_FCU_ALT_INCREMENT_1000) ! (>L:A32NX_FCU_ALT_INCREMENT_1000)'], direction='Horizontal')
updates[:] = [u for u in updates if 'ALT_INCREMENT_1000' not in u['code']]
for c in controls.values():
    if c['templates'] and 'Interaction_Base_Template' in ' '.join(c['templates']) and c['press'] and not c['sounds']:
        c['sounds'] = ['mpb1on', 'mpb1off']
# a second moving part that belongs to the same control: clicking it operates that control
ALIAS = {'LOCK_FLAPS': 'LEVER_FLAPS', 'PUSH_ISIS_BARO': 'KNOB_ISIS_BARO', 'LEVER_ELEVATORTRIM_2': 'LEVER_ELEVATORTRIM_1'}
for r in R:
    a = r['params'].get('ANIM_NAME_SWITCH')
    if a in NODES and a != r['node'] and r['node'] in controls:
        ALIAS[a] = r['node']
        code = good(r['params'].get('ANIM_CODE_SWITCH'))
        controls[a] = {'node': a, 'anim': a if a in A else '', 'kind': '', 'press': [], 'release': [], 'cw': [], 'ccw': [],
            'push': [], 'pull': [], 'drag': [], 'states': [], 'anim_code': code, 'down_state': '', 'sounds': [],
            'templates': ['alias'], 'held': False, 'alias': r['node']}
for a, target in ALIAS.items():
    if a in NODES and a not in controls and target in controls:
        controls[a] = {'node': a, 'anim': '', 'kind': '', 'press': [], 'release': [], 'cw': [], 'ccw': [], 'push': [],
            'pull': [], 'drag': [], 'states': [], 'anim_code': '', 'down_state': '', 'sounds': [], 'templates': ['alias'],
            'held': False, 'alias': target}

# safety guards: the simulator opens and closes these by itself, so each one gets its own open/closed state
import re as _re
for name, c in controls.items():
    if name.startswith('LOCK_OVHD_') and c['templates'] == ['GT_Switch_Dummy']:
        own = _re.match(r'\(L:(\w+)\) ! \(>L:', c['press'][0] if c['press'] else '')
        var = 'L:' + (own.group(1) if own else 'GUARD_' + name)
        c.update(kind='button', press=[f'({var}) ! (>{var})'], release=[], anim=name, anim_code=f'({var}) 100 *')
for n in ('ENG1', 'ENG2', 'APU'):
    lock, mouse = f'LOCK_OVHD_{n}', f'LOCK_OVHD_{n}_MOUSE'
    code = f'(L:A32NX_FIRE_GUARD_{n}) 100 *'
    controls[mouse].update(anim=mouse, anim_code=code)
    controls[lock].update(kind='button', anim=lock, anim_code=code, press=list(controls[mouse]['press']))
    # the guard opening is too narrow to aim past: a click on a guarded fire button lifts the guard first
    pb = f'PUSH_OVHD_FIRE_{n}'
    controls[pb]['press'] = [f'(L:A32NX_FIRE_GUARD_{n}) 1 == if{{ (L:A32NX_FIRE_BUTTON_{n}) ! (>L:A32NX_FIRE_BUTTON_{n}) }} els{{ 1 (>L:A32NX_FIRE_GUARD_{n}) }}']

# gravity gear crank: three separate click areas, as in FlyByWire's template; the crank stays visible
_g = controls['LEVER_GRAVITYGEAR']
_vis = vis.pop('LEVER_GRAVITYGEAR', None)
vis['LEVER_GRAVITYGEAR_ACTIVATE_CLICKZONE'] = '(L:A32NX_GRAVITYGEAR_TURNED, bool) 1 !='
vis['LEVER_GRAVITYGEAR_CRANE_CLICKZONE'] = '(L:A32NX_GRAVITYGEAR_TURNED, bool)'
for suffix, kind, press, cw, ccw in (('ACTIVATE_CLICKZONE', 'button', ['1 (>L:A32NX_GRAVITYGEAR_TURNED, number)'], [], []),
        ('BUTTON_CLICKZONE', 'button', ['0 (>L:A32NX_GRAVITYGEAR_TURNED, number)'], [], []),
        ('CRANE_CLICKZONE', 'knob', [], list(_g['cw']), list(_g['ccw']))):
    node = 'LEVER_GRAVITYGEAR_' + suffix
    controls[node] = dict(_g, node=node, anim='', anim_code='', kind=kind, press=press, release=[], cw=cw, ccw=ccw, sounds=[])
_g.update(kind='display', press=[], cw=[], ccw=[])

# fire extinguisher AGENT lamps: powered with the squib they report (FCOM PRO-ABN-ELEC, "BAT ONLY":
# engine bottle 1 only, APU squib A only), whatever the simulator model wired them to
_ESSENTIAL = '(L:A32NX_ELEC_DC_ESS_BUS_IS_POWERED, Bool) (L:A32NX_ELEC_DC_BAT_BUS_IS_POWERED, Bool) or'
_NORMAL = '(L:A32NX_ELEC_DC_2_BUS_IS_POWERED, Bool)'
_fixed = 0
for _name, _l in lights.items():
    _m = _re.fullmatch(r'PUSH_OVHD_FIRE_(?:(ENG[12])_AGENT([12])|AGENT)_SEQ[12]', _name)
    if not _m:
        continue
    _power = _NORMAL if _m.group(2) == '2' else _ESSENTIAL
    _new, _n = _re.subn(r'1 and .*? and (\(L:A32NX_OVHD_INTLT_ANN, number\))', lambda m: f'1 and {_power} and {m.group(1)}', _l['code'])
    assert _n == 1, (_name, _l['code'])
    _l['code'] = _new
    _fixed += 1
assert _fixed == 10, _fixed

# FCU windows are dark unless an FCU channel has power; the simulator leaves a gray ambient glow on them
lights['SCREEN_AUTOPILOT']['code'] = ('(L:A32NX_ELEC_DC_ESS_SHED_BUS_IS_POWERED, Bool) (L:A32NX_ELEC_DC_2_BUS_IS_POWERED, Bool) or '
    'if{ (A:LIGHT POTENTIOMETER:87, percent over 100) 0.01 max } els{ 0 }')

# printed pages show only once something has been printed (the template builds these node names)
for _n in range(1, 5):
    vis[f'PAPER_{_n}'] = f'(L:A32NX_PAGES_PRINTED) {_n} >='

# MASTER WARN and MASTER CAUT: each FWC lights half of each light (SEQ2 is the upper half). FWC 1 lights the
# captain's upper and the first officer's lower half, FWC 2 the other two. The annunciator light test is separate.
for _light in ('WARN', 'CAUTION'):
    for _node, _fwc in (('L_SEQ2', 1), ('L_SEQ1', 2), ('R_SEQ1', 1), ('R_SEQ2', 2)):
        _name = f'A32NX_PUSH_{_light}_{_node}'
        _var = f"(L:A32NX_MASTER_{'WARNING' if _light == 'WARN' else 'CAUTION'})"
        assert _var in lights[_name]['code'], _name
        lights[_name]['code'] = lights[_name]['code'].replace(_var, f'{_var} (L:A32NX_FWC_{_fwc}_HEALTHY) and')

# ECAM control panel: FlyByWire's panel expects a press and a release event for each key (A32NX_ECP.xml)
_ECP = {'CLR': 'CLR_1', 'CLR2': 'CLR_2', 'STS': 'STS', 'RCL': 'RCL', 'EMERCANC': 'EMER_CANCEL', 'TOCONFIG': 'TO_CONF_TEST',
        'ENG': 'ENG', 'BLEED': 'BLEED', 'APU': 'APU', 'HYD': 'HYD', 'ELEC': 'ELEC', 'COND': 'COND', 'PRESS': 'PRESS',
        'FUEL': 'FUEL', 'FTCL': 'FLT_CTL', 'DOOR': 'DOOR', 'WHEEL': 'BRAKES', 'ALL': 'ALL'}
for _key, _name in _ECP.items():
    _c = controls['PUSH_ECAM_' + _key]
    _c['press'] = [f'(>H:A32NX_ECP_{_name}_PRESSED)']
    _c['release'] = [f'(>H:A32NX_ECP_{_name}_RELEASED)']
