"""Expand FlyByWire/MSFS ModelBehaviorDefs templates into flat control records."""
import copy, glob, json, re, sys, collections
import xml.etree.ElementTree as ET

R = '/tmp/fbw_clone/aircraft/fbw-a32nx/src'
B = R + '/base/flybywire-aircraft-a320-neo'
files = (glob.glob('/tmp/a320/work/generated/*.xml') + glob.glob(B + '/ModelBehaviorDefs/A32NX/*.xml')
         + glob.glob(B + '/ModelBehaviorDefs/A32NX/Interior/*/*.xml'))
INTERIOR = B + '/SimObjects/AirPlanes/FlyByWire_A320_NEO/model/A320_NEO_INTERIOR.xml'
templates, records, warnings = {}, [], collections.Counter()

def parse(path):
    text = open(path, encoding='utf-8-sig', errors='replace').read()
    text = re.sub(r'<!--.*?-->', '', text, flags=re.S)
    text = re.sub(r'&(?!(amp|lt|gt|quot|apos|#\d+);)', '&amp;', text)
    return ET.fromstring(text.strip())

for f in files + [INTERIOR]:
    try:
        root = parse(f)
    except ET.ParseError as e:
        print('parse error', f, e, file=sys.stderr); continue
    for t in root.iter('Template'):
        templates[t.get('Name')] = t

class Env(dict):
    def __init__(self, other=()):
        super().__init__()
        for k, v in dict(other).items(): self[k] = v
    def __setitem__(self, k, v): super().__setitem__(k.upper(), v)
    def __getitem__(self, k): return super().__getitem__(k.upper())
    def __contains__(self, k): return super().__contains__(k.upper())
    def get(self, k, d=None): return super().get(k.upper(), d)
    def setdefault(self, k, d=None): return super().setdefault(k.upper(), d)
HASH = re.compile(r'#([A-Za-z0-9_]+)#')
def sub(s, env):
    if s is None: return ''
    for _ in range(12):
        n = HASH.sub(lambda m: env[m.group(1)] if m.group(1) in env else m.group(0), s)
        if n == s: break
        s = n
    return s

def num(v, env):
    v = sub(v.strip(), env)
    v = env.get(v, v)
    try: return float(v)
    except ValueError: return 0.0

def truth(c, env):
    if c.get('Check') is not None:
        k = sub(c.get('Check'), env)
        if c.get('Match') is not None: return env.get(k) == sub(c.get('Match'), env)
        return k in env
    if c.get('Valid') is not None:
        k = sub(c.get('Valid'), env)
        return k in env and env[k].strip() != ''
    if c.get('NotEmpty') is not None:
        k = sub(c.get('NotEmpty'), env)
        return env.get(k, '').strip() != ''
    test = c.find('Test') if c.find('Test') is not None else None
    if test is not None: return evaltest(test[0], env)
    a = c.find('Arg')
    if a is not None: return truth(a, env)
    warnings['condition?'] += 1
    return False

def evaltest(t, env):
    if t.tag == 'Greater': return num(t[0].text, env) > num(t[1].text, env)
    if t.tag == 'And': return all(evaltest(x, env) for x in t)
    if t.tag == 'Or': return any(evaltest(x, env) for x in t)
    if t.tag == 'Not': return not evaltest(t[0], env)
    if t.tag == 'Arg': return truth(t, env)
    warnings['test ' + t.tag] += 1
    return False

def inner(e):
    return (e.text or '').strip()

def rpn_int(code):
    st = []
    for t in re.findall(r"'[^']*'|\S+", code):
        try:
            if t[0] == "'": st.append(t[1:-1])
            elif re.fullmatch(r'-?\d+(\.\d+)?', t): st.append(float(t))
            elif t == 'slen': st.append(float(len(st.pop())))
            elif t == 'ssub':
                i = int(st.pop()); x = st.pop(); st.append(float(ord(x[i])))
            elif t == 'flr': st.append(float(int(st.pop())))
            elif t == '~': st.append(float(~int(st.pop())))
            else:
                b = st.pop(); a = st.pop()
                st.append({'+': lambda: a+b, '-': lambda: a-b, '*': lambda: a*b, '/': lambda: a/b,
                           '%': lambda: a%b, '<<': lambda: float(int(a) << int(b))}[t]())
        except Exception:
            return None
    return int(st[-1]) if st and not isinstance(st[-1], str) else None

def define(el, env, override=True):
    """Read parameter definitions (children of UseTemplate / *Parameters blocks)."""
    for p in el:
        if p.tag == 'Condition':
            branch = p.find('True') if truth(p, env) else (p.find('False') if p.find('False') is not None else p.find('false'))
            if branch is not None: define(branch, env, override)
        elif p.tag == 'Switch':
            c = pick_case(p, env)
            if c is not None: define(c, env, override)
        else:
            name = sub(p.tag, env)
            val = sub(inner(p), env)
            if p.get('Process') == 'Param': val = env.get(val, val)
            elif p.get('Process') == 'Int':
                r = rpn_int(val)
                if r is None: warnings['int ' + val] += 1
                else: val = str(r)
            if override or name not in env: env[name] = val

def pick_case(sw, env):
    key = sw.get('Param')
    for c in sw:
        if c.tag != 'Case': continue
        if key is not None and c.get('Value') is not None:
            if env.get(sub(key, env), '') == sub(c.get('Value'), env): return c
        elif truth(c, env): return c
    return sw.find('Default')

def run(body, env, ctx, depth):
    for el in body:
        tag = el.tag
        if tag == 'DefaultTemplateParameters': define(el, env, False)
        elif tag == 'OverrideTemplateParameters': define(el, env, True)
        elif tag == 'Parameters': define(el, env, el.get('Type', 'Override') != 'Default')
        elif tag == 'EditableTemplateParameters': pass
        elif tag == 'Condition':
            br = el.find('True') if truth(el, env) else (el.find('False') if el.find('False') is not None else el.find('false'))
            if br is not None: run(br, env, ctx, depth)
        elif tag == 'Switch':
            c = pick_case(el, env)
            if c is not None: run(c, env, ctx, depth)
        elif tag == 'Loop':
            s = el.find('Setup'); var = s.findtext('Param').strip()
            i = int(num(s.findtext('From') or '0', env)); inc = int(num(s.findtext('Inc') or '1', env))
            to = s.findtext('To'); wh = s.find('While')
            for _ in range(500):
                env[var] = str(i)
                if to is not None and i > num(to, env): break
                if wh is not None and not truth(wh[0], env): break
                run(el.find('Do'), env, ctx, depth)
                i += inc
        elif tag == 'Component':
            c = dict(ctx)
            if el.get('Node'): c['node'] = sub(el.get('Node'), env)
            if el.get('ID'):
                c['component'] = sub(el.get('ID'), env); c.setdefault('node', c['component'])
                if not el.get('Node'): c['node'] = c['component']
            run(el, Env(env), c, depth)
        elif tag == 'UseTemplate':
            name = sub(el.get('Name'), env)
            local = Env(env)
            define(el, local, True)
            if name == 'ASOBO_GT_Helper_Suffix_ID_Appender':
                local.setdefault('SUFFIX_ID', ''); name = local.get('TEMPLATE_TO_CALL', name)
            if name == 'ASOBO_GT_Helper_Recursive_ID':
                target = templates.get(sub(local.get('EXIT_TEMPLATE', ''), local))
                for i in range(int(num(local.get('FIRST_ID', '0'), local)), int(num(local.get('MAX_ID', '-1'), local)) + 1):
                    one = Env(local)
                    one[local['PARAM1']] = str(i)
                    if local.get('PROCESS_PARAM2', '').lower() == 'true':
                        key = local.get('PARAM2_PREFIX', '') + str(i) + local.get('PARAM2_SUFFIX', '')
                        one[local['PARAM2']] = sub(local.get(key, ''), local)
                    if target is not None: run(target, one, ctx, depth + 1)
                continue
            t = templates.get(name)
            if t is not None and depth < 40:
                run(t, local, ctx, depth + 1)
            else:
                records.append({'template': name, 'component': ctx.get('component'), 'node': next((x for x in (local.get('NODE_ID'), local.get('ANIM_NAME'), ctx.get('node')) if x and '#' not in x), ctx.get('node')), 'cnode': ctx.get('node'), 'params': local})
        elif tag == 'Update':
            records.append({'template': '<Update>', 'component': ctx.get('component'), 'node': ctx.get('node'),
                            'params': {'UPDATE_CODE': sub(inner(el), env), 'FREQUENCY': el.get('Frequency', ''), 'ONCE': el.get('Once', '')}})

root = parse(INTERIOR)
mb = root.find('Behaviors')
if mb is None: mb = root.find('.//Behaviors')
run(mb if mb is not None else root, Env(), {}, 0)
json.dump(records, open('/tmp/a320/work/records.json', 'w'))
print(len(templates), 'templates,', len(records), 'records', dict(warnings.most_common(8)))
c = collections.Counter(r['template'] for r in records)
for k, v in c.most_common(): print(v, k)
