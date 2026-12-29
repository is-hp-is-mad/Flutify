# TEMPORARY: uses the app in the simulator through the Simulator window.
import subprocess, sys, time
which, dev, ocr = sys.argv[1:4]
APP = 'com.flutify.music.flutifyApp'
def run(*a, t=90):
    try: r = subprocess.run(a, capture_output=True, timeout=t, text=True)
    except subprocess.TimeoutExpired: print('ZZ timeout', a[:4]); return ''
    if r.returncode: print('ZZ err', a[:4], (r.stderr or r.stdout)[:300], flush=True)
    return r.stdout
def sim(*a, **k): return run('xcrun', 'simctl', *a, **k)
n = 0
def shot(name):
    global n; n += 1; f = f'/tmp/tour/{n:02d}-{name}.png'; sim('io', dev, 'screenshot', f)
    w = [l.split(' ', 2) for l in run(ocr, f).splitlines()]
    print('ZZ', time.strftime('%X'), name, '|'.join(x[2] for x in w)[:400], flush=True); return w
def osa(s): return run('osascript', '-e', s).strip()
def win():
    v = osa('tell application "System Events" to tell process "Simulator" to get {position, size} of window 1')
    x, y, w, h = [int(i) for i in v.replace(' ', '').split(',')]
    bar = h - w * 2622 / 1206
    return x, y + bar, w, h - bar
def at(fx, fy): x, y, w, h = win(); return f'{int(x + fx*w)},{int(y + fy*h)}'
def tap(fx, fy): run('cliclick', 'c:' + at(fx, fy)); time.sleep(2)
def hold(fx, fy, ms=3500):
    osa('tell application "Simulator" to activate'); p = at(fx, fy).split(',')
    run('/tmp/hold', p[0], p[1], str(ms/1000)); time.sleep(3)
def key(k, mods): osa(f'tell application "Simulator" to activate'); osa(f'tell application "System Events" to keystroke "{k}" using {{{mods}}}'); time.sleep(4)
def home(): key('h', 'command down, shift down')
def lock(): key('l', 'command down')
def tap_text(name, *texts, last=False, press=False):
    w = shot(name)
    for t in texts:
        m = [x for x in w if x[2].strip() == t] or [x for x in w if t in x[2]]
        if m:
            x = m[-1 if last else 0]; (hold if press else tap)(float(x[0]), float(x[1])); return True
    print('ZZ no', texts); return False
print('ZZ window', win())
sim('launch', dev, APP); time.sleep(40)
def play():
    for _ in range(3):
        w = shot('app'); tap(.30, .551); time.sleep(6)  # the round button on the first card
        if any('Self-Test' in x[2] or '周杰' in x[2] for x in w): break
        time.sleep(15)
    shot('playing')
def icon():
    home(); w = shot('home')
    if not any('Flutify' in x[2] for x in w):
        p, q = at(.8, .5), at(.1, .5); run('cliclick', 'dd:' + p, 'dm:' + q, 'du:' + q); time.sleep(3)
if which == 'island':
    play(); home()
    for i in range(5): shot(f'island{i}'); time.sleep(5)
    hold(.5, .035); shot('island-open'); home()
    lock(); shot('locked'); lock(); time.sleep(2); shot('lock-screen'); time.sleep(6); shot('lock-screen2')
    tap_text('lock-allow', '允许', 'Allow')
    shot('lock-screen3')
    print(sim('spawn', dev, 'log', 'show', '--last', '5m', '--style', 'compact', '--predicate', 'process == "liveactivitiesd"')[-6000:])
if which == 'menu':
    icon()
    w = shot('icon'); m = [x for x in w if 'Flutify' in x[2]]
    if m: hold(float(m[0][0]), float(m[0][1]) - .045)
    tap_text('icon-menu', '搜索')
    time.sleep(5); shot('search')
    sim('launch', dev, 'com.apple.shortcuts'); time.sleep(15); tap_text('shortcuts', 'Continue', '继续'); time.sleep(4); tap_text('shortcuts2', 'Flutify'); time.sleep(4); shot('shortcuts3')
def has(w, t): return [k for k in w if t in k[2]]
def until(name, action, text, tries=5):
    for _ in range(tries):
        action(); time.sleep(4); w = shot(name)
        if has(w, text): return w
    return w
def other_page():
    p, q = at(.85, .55), at(.1, .55); run('cliclick', 'dd:' + p, 'w:80', 'dm:' + at(.6, .55), 'w:60', 'dm:' + at(.35, .55), 'w:60', 'dm:' + q, 'du:' + q)
def small(w):  # the widget has the name and the singer, which the page of icons lacks
    return has(w, '晴天')
if which == 'widget':
    # The icon's menu offers the widget sizes: turn the icon into the small one
    play(); w = until('home', home, 'Search')
    if not has(w, 'Flutify'): w = until('page', other_page, 'Flutify')
    m = has(w, 'Flutify'); x, y = float(m[0][0]), float(m[0][1]) - .045
    w = until('sizes', lambda: hold(x, y), '继续播放', 3)
    g = has(w, '继续播放')[0]; tap(.323, float(g[1]) - .067); time.sleep(8)
    for _ in range(4):
        w = shot('small')
        if small(w): break
        home() if has(w, 'Edit Home') or not has(w, 'Search') else other_page(); time.sleep(6)
    t = small(w); print('ZZ title', t)
    if t:
        tap(float(t[0][0]) + .23, float(t[0][1]) - .125); time.sleep(10); shot('after-pause'); time.sleep(6); shot('after-pause2')
        print('ZZ', sim('get_app_container', dev, APP, 'groups').strip())
