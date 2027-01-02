# $1: runtime prefix (iOS-26, iOS-18, iOS-17)
mkdir -p /tmp/shots
dev=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
d=json.load(sys.stdin)['devices']
rt=sorted((k for k in d if '$1' in k and any('iPhone' in x['name'] for x in d[k])), key=lambda k:[int(x) for x in k.split('iOS-')[1].split('-')])
if not rt: sys.exit('no runtime $1')
c=[x for x in d[rt[-1]] if ' Pro' in x['name']]
print('ZZ using',rt[-1],c[0]['name'],file=sys.stderr); print(c[0]['udid'])") || exit 0
xcrun simctl boot $dev; xcrun simctl bootstatus $dev -b >/dev/null
xcrun simctl install $dev /tmp/dd/Build/Products/Debug-iphonesimulator/Runner.app
lock() { perl -e 'alarm 150; exec @ARGV' xcodebuild test-without-building -project tool/zz/exp/zz.xcodeproj -scheme Runner -derivedDataPath /tmp/dd -destination "id=$dev" -only-testing:Tour/Tour/testLock 2>&1 | grep -E 'error|failed|passed' | head -5; }
shot() { a=$(python3 -c 'import time;print(time.time())'); xcrun simctl io $dev screenshot /tmp/shots/$1-$2.png >/dev/null 2>&1; b=$(python3 -c 'import time;print(time.time())'); echo "ZZ shot $1-$2 $a $b"; }
lock
xcrun simctl launch $dev zz.exp.app a 1 >/dev/null; sleep 3; xcrun simctl terminate $dev zz.exp.app
xcrun simctl launch --stdout=/tmp/h.txt $dev zz.exp.app a 75; sleep 3; cat /tmp/h.txt
( xcrun simctl launch $dev com.apple.springboard >/dev/null 2>&1; sleep 2; shot $1 island0 )
lock; shot $1 lock0
at=$(grep -o 'at=[0-9.]*' /tmp/h.txt | cut -d= -f2)
python3 -c "import time;time.sleep(max(0,$at-time.time()-2.5))"
for i in 01 02 03 04 05 06 07 08 09 10 11 12; do shot $1 sw$i; done; echo "ZZ at $at"
xcrun simctl launch $dev com.apple.Preferences >/dev/null 2>&1; sleep 3; shot $1 island1
for k in none clear faint quarter glass; do xcrun simctl launch $dev zz.exp.app $k 5 >/dev/null; sleep 2; lock; shot $1 bg-$k; done
xcrun simctl shutdown $dev
