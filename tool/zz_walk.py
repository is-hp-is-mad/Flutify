"""temporary: runs on the box. Walks Settings with bounded steps, collects evidence when the picture stops."""
import hashlib, re, subprocess, sys, time
import xml.etree.ElementTree as ET
PKG = "com.flutify.music.flutify_app"; ACT = PKG + "/.MainActivity"
T0 = time.time()
def say(*a): print(f"{time.time()-T0:6.1f}", *a, flush=True)
def run(cmd, t=40, raw=False):
    try:
        p = subprocess.run(cmd, shell=True, capture_output=True, timeout=t)
        return p.stdout if raw else (p.stdout + p.stderr).decode("utf8", "replace").strip()
    except subprocess.TimeoutExpired: return b"" if raw else "<timeout>"
def a(cmd, t=40): return run("adb shell '" + cmd + "'", t)
def red(s):
    s = re.sub(r"https?://\S+", "[url]", s); s = re.sub(r"[\w.+-]+@[\w.-]+", "[mail]", s)
    return re.sub(r"[A-Za-z0-9_\-+/=]{28,}", "[long]", s)
def shot(): 
    b = run("adb exec-out screencap", 20, True); return hashlib.md5(b).hexdigest()[:8] if b else "none"
def dump():
    s = time.time(); m = a("uiautomator dump /data/local/tmp/w.xml", 30); x = a("cat /data/local/tmp/w.xml; rm -f /data/local/tmp/w.xml")
    i = x.find("<hierarchy"); nodes = []
    if i >= 0:
        try:
            for e in ET.fromstring(x[i:x.rfind(">")+1]).iter("node"):
                l = (e.get("text") or e.get("content-desc") or "").strip(); b = list(map(int, re.findall(r"\d+", e.get("bounds", "")))) 
                if len(b) == 4: nodes.append((l, ((b[0]+b[2])//2, (b[1]+b[3])//2), e.get("package")))
        except ET.ParseError: pass
    return [n for n in nodes if n[0]], len(nodes), f"{time.time()-s:.1f}s {'' if 'dumped' in m else m[:90]}"
def tap(p): a(f"input tap {p[0]} {p[1]}")
def find(L, words):
    for w in words:
        for l, c, _ in L:
            if l == w or l.startswith(w + "\n"): return c
    for w in words:
        for l, c, _ in L:
            if w in l: return c
def evidence():
    say("---- EVIDENCE"); pid = a(f"pidof {PKG}")
    say("focus", a("dumpsys window | grep -m2 -E \"mCurrentFocus|mFocusedApp\""))
    say("display", a("dumpsys display | grep -m3 -E \"mScreenState|mActualState|mState=\""), a("dumpsys power | grep -m2 -E \"mWakefulness=|mHoldingDisplay\""))
    for l in a(f"dumpsys SurfaceFlinger --latency \"$(dumpsys SurfaceFlinger --list | grep -i flutify | grep -i -E \"SurfaceView|BLAST\" | head -1)\"").splitlines()[-3:]: say("lat", l)
    say("layers", a("dumpsys SurfaceFlinger --list | grep -i -E \"flutify|toast|dialog\"").replace("\n", " | ")[:600])
    say("gfx", a(f"dumpsys gfxinfo {PKG} | grep -E \"Total frames|Janky frames:|Pipeline|Number Missed\"").replace("\n", " | "))
    bt = a(f"su 0 debuggerd -b {pid}", 60); cur = None; keep = {}
    for l in bt.splitlines():
        m = re.match(r'"(.+?)" sysTid=(\d+)', l)
        if m: cur = m[1]; keep[cur] = []; continue
        if cur and l.strip().startswith("#") and len(keep[cur]) < 14: keep[cur].append(re.sub(r"\(BuildId.*", "", l.strip())[:150])
    say("threads", len(keep), sorted(keep)[:80])
    for n, fr in keep.items():
        if re.search(r"raster|\.ui|\.io|platform|flutify_app|Vulkan|vk|Fence|Binder:.*_1$|hwuiTask|Surface|RenderThread|flutify", n): say("T", n); [say("   ", f) for f in fr]
    sf = a("su 0 debuggerd -b $(pidof surfaceflinger)", 60); cur = None; n = 0
    for l in sf.splitlines():
        m = re.match(r'"(.+?)" sysTid', l)
        if m: cur = m[1]; n = 0; 
        if cur and re.search(r"surfaceflinger|RenderEngine|composer|TimerDispatch|^app|^sf", cur):
            if m: say("SF", cur)
            elif l.strip().startswith("#") and n < 9: n += 1; say("   ", re.sub(r"\(BuildId.*", "", l.strip())[:140])
    for l in a("logcat -d -v time -t 1200 | grep -v -i -E \"strictmode|bluetooth|bt_|chatty\" | grep -i -E \"flutter|impeller|vulkan|angle|gralloc|surface|buffer|fence|anr|watchdog|lowmem|not responding|input|accessib|semantic|died|killing|swift\" | tail -70", 30).splitlines(): say("log", red(l)[:230])
    say("---- END")
nev = 0
def frozen(why):
    global nev
    say("FROZEN", why)
    if nev < int(sys.argv[2]): nev += 1; evidence()
    before = shot(); time.sleep(8); say("8 s later", before, shot()); a("input keyevent KEYCODE_HOME"); time.sleep(3); h = shot()
    say("HOME key", "picture changed" if h != before else "picture same"); a(f"am start -n {ACT}"); time.sleep(4); L, n, m = dump(); say("back in app", shot(), "labels", len(L), "/", n, m)
def step(name, p, want):
    old = shot(); tap(p); time.sleep(2.5); s = shot(); L, n, m = dump(); s2 = shot()
    ok = find(L, want) is not None
    say(f"  {name}: pic {old}->{s}->{s2} labels {len(L)}/{n} dump {m} {'ok' if ok else 'MISSING ' + str(want[:1])}")
    if not ok:
        time.sleep(3); L2, n2, m2 = dump(); ok = find(L2, want) is not None; say(f"  {name} again: pic {shot()} labels {len(L2)}/{n2} dump {m2} {'ok' if ok else [l[0][:14] for l in L2[:8]]}"); L = L2
    return ok, L
def walk(tag):
    a("logcat -c"); a(f"am force-stop {PKG}"); say(tag, a(f"am start -W -n {ACT} | grep -E \"TotalTime|Status\"", 90).replace("\n", " ")); time.sleep(8)
    say("  engine", red(a("logcat -d | grep -i -E \"impeller|rendering backend\" | tail -2 | cut -c30-")))
    for i in range(6):
        L, n, m = dump(); p = find(L, ["设置", "Settings"]) or ((68, 104) if find(L, ["全部", "All"]) else None)
        if p: break
        time.sleep(2)
    say(f"  home: pic {shot()} labels {len(L)}/{n} dump {m} {'ok' if p else 'NO SETTINGS ' + str([l[0][:12] for l in L[:6]])}")
    if not p: frozen("home"); return False
    ok, L = step("settings", p, ["应用信息", "App info"])
    if not ok: frozen("settings"); return False
    ok, L = step("app info", find(L, ["应用信息", "App info"]), ["检查更新", "Check for updates", "查看更新", "View update", "正在检查更新"])
    if not ok: frozen("app info"); return False
    a("input keyevent KEYCODE_BACK"); time.sleep(2); L, n, m = dump()
    ok = find(L, ["播放与歌词"]) is not None; say(f"  back: labels {len(L)}/{n} {'ok' if ok else 'BAD'}")
    if not ok: frozen("back"); return False
    return True
N = int(sys.argv[1]); good = 0; end = T0 + int(sys.argv[3])
done = 0
for k in range(N):
    if time.time() > end: break
    done += 1; good += bool(walk(f"WALK {k}"))
say(f"RESULT {sys.argv[4]}: {good}/{done}")
