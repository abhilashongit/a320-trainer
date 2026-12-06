import re
src = open('/tmp/fbw_clone/aircraft/fbw-a32nx/src/systems/shared/src/EwdMessages.ts').read()
def clean(t):
    return re.sub(r'\\x1b(<\d+m|\d*m|\'m|[0-9]+m|<[0-9]+)', '', t.encode().decode()).replace('\\x1b', '').replace('\\r', ' ')
groups = {k: clean(v) for k, v in re.findall(r"^  '([^']+)': '((?:[^'\\]|\\.)*)'", src, re.M)}
codes = {}
for code, body in re.findall(r"\['(\d{9})', \{(.*?)\}\],?", src, re.S):
    g = re.search(r"group: '([^']+)'", body); t = re.search(r"text: (['`\"])((?:\\.|(?!\1).)*)\1", body, re.S)
    codes[int(code)] = ((groups.get(g.group(1), '') if g else ''), clean(t.group(2)) if t else '?')
def decode(v):
    g, t = codes.get(int(v), ('', f'<{int(v):09d}>'))
    return (g + t) if g else t
