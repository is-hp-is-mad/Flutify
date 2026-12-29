# TEMPORARY: drives the self-test app on an emulator and prints pictures as base64.
import base64, io, re, subprocess, sys, time
from PIL import Image
P = 'com.flutify.music.flutify_app'
def sh(*a, check=False):
    r = subprocess.run(['adb', *a], capture_output=True, timeout=60)
    return (r.stdout + r.stderr).decode(errors='replace')
def s(cmd): return sh('shell', cmd)
def shot(name, crop=None, w=540):
    raw = subprocess.run(['adb', 'exec-out', 'screencap', '-p'], capture_output=True, timeout=60).stdout
    i = Image.open(io.BytesIO(raw)).convert('RGB')
    if crop: i = i.crop((0, int(crop[0]*i.height), i.width, int(crop[1]*i.height)))
    i = i.resize((w, i.height*w//i.width), Image.LANCZOS)
    b = io.BytesIO(); i.save(b, 'WEBP', quality=82)
    print('IMG', name + '.webp', base64.b64encode(b.getvalue()).decode(), flush=True)
def find(text):
    s('uiautomator dump /sdcard/w.xml')
    x = s('cat /sdcard/w.xml')
    m = re.search(r'(?:text|content-desc)="[^"]*' + text + r'[^>]*bounds="\[(\d+),(\d+)\]\[(\d+),(\d+)\]"', x)
    if not m: print('not found:', text, len(x)); return None
    a, b, c, d = map(int, m.groups()); return (a+c)//2, (b+d)//2
def tap(text):
    p = find(text)
    if p: s(f'input tap {p[0]} {p[1]}')
    return p
def state():
    m = s('dumpsys media_session')
    return re.findall(r'state=PlaybackState \{state=(\S+)', m)[:3]
def home(): s('input keyevent HOME'); time.sleep(2)
def link(l): print(s(f"am start -a android.intent.action.VIEW -d '{l}' -n {P}/.MainActivity").strip()[-200:])

sdk = int(s('getprop ro.build.version.sdk'))
print('sdk', sdk)
s('wm size'); s('settings put global window_animation_scale 1')
s('cmd overlay enable com.android.internal.systemui.navbar.gestural')
s('settings put global policy_control immersive.confirmations=*')
print(sh('install', '-r', sys.argv[1]).strip()[-60:])
s(f'pm grant {P} android.permission.POST_NOTIFICATIONS')
s('locksettings set-disabled false')
s('logcat -c')
print(s(f'am start -n {P}/.MainActivity --es flutify_args --mock').strip())
time.sleep(25)
shot('01-start')
if len(sys.argv) > 2:
    w, h = map(int, re.findall(r'(\d+)x(\d+)', s('wm size'))[-1]); home()
    time.sleep(8)
    for name in ('30-shortcuts', '31-shortcuts-dark'):
        for _ in range(3):
            home(); time.sleep(4)
            s('input swipe %d %d %d %d 200' % (w//2, h*8//10, w//2, h*2//10)); time.sleep(5)
            p = find('Flutify"')
            if p: break
        print(name, p)
        if p: s(f'input swipe {p[0]} {p[1]} {p[0]} {p[1]} 1500'); time.sleep(2)
        shot(name, w=1080)
        s('cmd uimode night yes'); time.sleep(4)
    sys.exit()
link('spotify:playlist:37i9dQZF1DXcBWIGoYBM5M'); time.sleep(5)
shot('02-playlist')
p = tap('播放'); print('play button', p); time.sleep(4)
print('state', state())
if 'PLAYING(3),' not in str(state()) and '3' not in str(state()):
    link('spotify:track:4cOdK2wGLETKBW3PvgPWqT'); time.sleep(6); print('state', state())
shot('03-playing')
# predictive back: hold, then cancel, then again and let go
w, h = map(int, re.findall(r'(\d+)x(\d+)', s('wm size'))[-1])
def swipe_hold(name, commit):
    s(f'input motionevent DOWN 2 {h//2}')
    for x in range(20, w*45//100, 40): s(f'input motionevent MOVE {x} {h//2}')
    time.sleep(.4); shot(name)
    if not commit:
        for x in range(w*45//100, 2, -60): s(f'input motionevent MOVE {x} {h//2}')
    s(f'input motionevent UP {2 if not commit else w*45//100} {h//2}'); time.sleep(1.2)
swipe_hold('04-back-hold', False); shot('05-back-cancelled')
swipe_hold('06-back-hold2', True); shot('07-back-done')
# icon shortcuts
print(s(f"dumpsys shortcut {P} | grep -A12 'id=flutify:' | grep -E 'ShortcutInfo|shortLabel|rank|intents' | cut -c1-260"))
home()
if sdk >= 36:
    for i in range(6): shot(f'10-chip{i}', (0, .06), 720); time.sleep(.9)
    print(s("dumpsys notification --noredact | grep -E 'pkg=com.flutify|flags=|promoted|shortCritical|requestPromoted|android.title=|android.text=' | head -40"))
print(s('logcat -d -s ZZLIVE | cut -c1-400 | head -30'))
for k in ('lock_screen_show_notifications','lock_screen_show_silent_notifications','lock_screen_show_only_unseen_notifications','lock_screen_allow_private_notifications'): print(k, s('settings get secure '+k).strip())
print(s(f'dumpsys package {P} | grep -E "PROMOTED|POST_NOTIF"')); print(s('getprop ro.build.fingerprint'), s('getprop ro.build.version.sdk_full'))
s('cmd statusbar expand-notifications'); time.sleep(2); shot('11-shade'); s('cmd statusbar collapse'); time.sleep(1)
s('input keyevent 26'); time.sleep(1); s('input keyevent 26'); time.sleep(3); shot('12-lock'); time.sleep(3); shot('12-lock2'); s('wm dismiss-keyguard'); time.sleep(2)
s('cmd uimode night yes'); time.sleep(2)
s('cmd statusbar expand-notifications'); time.sleep(2); shot('13-shade-dark'); s('cmd statusbar collapse'); time.sleep(1)
# tile
T = f'{P}/{P}.PlaybackTileService'
print(s(f'cmd statusbar add-tile {T}')); time.sleep(2)
s('cmd statusbar expand-settings'); time.sleep(3); shot('20-tile-dark')
s('cmd uimode night no'); time.sleep(3); shot('21-tile-light')
print('before', state())
s(f'cmd statusbar click-tile {T}'); time.sleep(3); print('after click', state()); shot('22-tile-paused')
s('cmd statusbar collapse'); time.sleep(20)
print('chip after pause:'); shot('23-paused', (0, .06), 720)
s('cmd statusbar expand-settings'); time.sleep(2)
s(f'cmd statusbar click-tile {T}'); time.sleep(3); print('click again', state()); shot('24-tile-play')
s('cmd statusbar collapse'); time.sleep(1)
print(s("logcat -d | grep -E 'FATAL|ForegroundServiceStartNotAllowed|AndroidRuntime' | head -20"))
# launcher long press
p = find('Flutify')
if not p: s('input swipe %d %d %d %d 200' % (w//2, h*8//10, w//2, h*2//10)); time.sleep(2)
if not p: p = find('Flutify')
if p:
    s(f'input swipe {p[0]} {p[1]} {p[0]} {p[1]} 1200'); time.sleep(1.5); shot('30-shortcuts')
    q = tap('搜索'); time.sleep(4); shot('31-search')
# from nothing
s(f'am force-stop {P}'); time.sleep(2)
s('cmd statusbar expand-settings'); time.sleep(3); shot('40-tile-dead'); time.sleep(8); shot('40b-tile-dead'); print(s('logcat -d -s ZZTILE | tail -12')); print(s(f"dumpsys activity processes | grep -c '{P}'"))
s(f'cmd statusbar click-tile {T}'); time.sleep(12); shot('41-tile-opens')
print(s(f"dumpsys activity activities | grep -m1 topResumed"))
print(s("logcat -d | grep -E 'FATAL|AndroidRuntime' | head -20"))
