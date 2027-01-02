"""Temporary: lists framework calls newer than an API level in a dexdump, by caller."""
import re, sys, xml.etree.ElementTree as ET, collections
api, low, high = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
classes = {}
for c in ET.parse(api).getroot().iter('class'):
    since = int(str(c.get('since', '1')).split('.')[0])
    sup = [(e.get('name'), int(str(e.get('since', since)).split('.')[0])) for e in c if e.tag in ('extends', 'implements')]
    mem = {e.get('name'): int(str(e.get('since', since)).split('.')[0]) for e in c if e.tag in ('method', 'field')}
    classes[c.get('name')] = (since, sup, mem)
def since(cls, member):
    c = classes.get(cls)
    if c is None: return None
    if member in c[2]: return max(c[0], c[2][member])
    best = None
    for s, n in c[1]:
        v = since(s, member)
        if v is not None: best = v if best is None else min(best, v)
    return best if best is None else max(c[0], best)
found = collections.defaultdict(set); caller = ''
for line in sys.stdin:
    m = re.match(r'\s+Class descriptor\s+: \'L([^;]+);', line)
    if m: caller = m[1]; continue
    m = re.search(r'\|(?:\[[0-9a-f]+\]) (\S+?)\.(\S+?):\(', line)
    if m and '|[' in line: method = m[2]; continue
    m = re.search(r'\{.*\}, L([^;]+);\.(\S+?):(\(\S*?\)\S+) //', line)
    if m:
        v = since(m[1], m[2] + m[3])
        if v is not None and low < v <= high: found[caller].add((v, m[1] + '.' + m[2], method))
skip = ('androidx/', 'kotlin/', 'kotlinx/', 'com/google/', 'android/')
for c in sorted(found):
    if c.startswith(skip): continue
    for v, n, method in sorted(found[c]): print(f'API{v} {c}.{method} -> {n}')
print('--- skipped callers (androidx etc.), by package')
n = collections.Counter('/'.join(c.split('/')[:3]) for c in found if c.startswith(skip))
print(dict(n))
