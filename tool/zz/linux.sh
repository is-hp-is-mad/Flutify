# TEMPORARY: runs the app at several interface sizes under Xvfb.
set -u
bin="$PWD/build/linux/x64/release/bundle/flutify"; mkdir -p out log
export LIBGL_ALWAYS_SOFTWARE=1
sheet() { # dir name
  python3 - "$1" "$2" <<'P'
import sys,glob,subprocess
d,n=sys.argv[1:]; f=sorted(glob.glob(d+'/**/shot_*.png',recursive=True)); print(n,len(f),'shots')
if f:
  k=24; pick=[f[int(i*(len(f)-1)/(k-1))] for i in range(k)] if len(f)>k else f
  for part in range(0,len(pick),6):
    subprocess.run(['montage',*pick[part:part+6],'-tile','3x2','-geometry','640x+4+4','-quality','72',f'out/{n}-{part//6}.jpg'])
P
}
e2e() { # name size appearance
  export ZZ_APPEARANCE="$3"
  dbus-run-session -- xvfb-run -a -s "-screen 0 $2x24" timeout 235s "$bin" --mock --self-test-e2e="$PWD/log/$1" > log/$1.txt 2>&1
  python3 - "$1" <<'P'
import json,sys,os
n=sys.argv[1]
for f in ('report.json','metrics.json'):
  p=f'log/{n}/{f}'
  if os.path.exists(p):
    d=json.load(open(p)); 
    print(n,f,list(d)[:20]); print(json.dumps({k:v for k,v in d.items() if not isinstance(v,list) or len(v)<60},ensure_ascii=False)[:2500]); break
P
  echo "exit"; tail -c 3000 log/$1.txt; ldd "$bin" | grep "not found"; grep -iE "overflow|exception|error" log/$1.txt | sort | uniq -c | head -15
  sheet log/$1 $1
}
tour() { # name size appearance
  Xvfb :77 -screen 0 $2x24 >/dev/null 2>&1 & X=$!; sleep 1; export DISPLAY=:77 ZZ_APPEARANCE="$3"
  openbox >/dev/null 2>&1 &
  dbus-run-session -- "$bin" --mock > log/$1.txt 2>&1 & sleep 14
  win=$(xdotool search --name '^Flutify$' | tail -1); W=${2%x*}; H=${2#*x}
  xdotool windowmove $win 0 0 windowsize $win $W $H; sleep 3
  n=0; shot() { n=$((n+1)); import -window root -quality 80 out/$1-tour-$n-$2.jpg; }
  shot $1 home
  # a row of the library on the left: context menu at the pointer
  xdotool mousemove $((W*8/100)) $((H*40/100)); sleep 0.5; xdotool click 3; sleep 1.5; shot $1 menu
  xdotool key Escape; sleep 0.5
  xdotool mousemove $((W*8/100)) $((H*40/100)) click 1; sleep 3; shot $1 detail
  xdotool mousemove $((W*45/100)) $((H*75/100)); sleep 0.3; xdotool click 3; sleep 1.5; shot $1 rowmenu
  xdotool key Escape; sleep 0.5
  xdotool key ctrl+k; sleep 1; xdotool type 'love song'; sleep 2.5; shot $1 search
  xdotool key ctrl+a; sleep 0.5
  xdotool windowsize $win 420 700; sleep 2; shot $1 narrow
  tail -c 2000 log/$1.txt; pkill -f bundle/flutify; sleep 1; pkill openbox; kill $X; sleep 1
}
S='"onboarding":0'
case "$1" in
 a) e2e car160 2560x1440 '{"uiScale":1.6}';;
 b) e2e small150 1366x768 '{"uiScale":1.5}'; ;;
 c) e2e base 1366x768 '{}';;
 d) tour big160 2560x1440 '{"uiScale":1.6}'; tour hyper70 1366x768 '{"uiScale":0.7,"glassMaterial":"hyper"}'; tour hyper140 1920x1080 '{"uiScale":1.4,"glassMaterial":"hyper","themeMode":"dark"}';;
esac
bash tool/zz/log_images.sh out
