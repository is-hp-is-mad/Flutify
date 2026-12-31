set -x
mkdir -p /tmp/tour
dev=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
d=json.load(sys.stdin)['devices']
rt=sorted((k for k in d if 'iOS-26' in k and d[k]), key=lambda k:[int(x) for x in k.split('iOS-')[1].split('-')])[-1]
c=[x for x in d[rt] if x['name'].startswith('iPhone 17')] or [x for x in d[rt] if 'iPhone' in x['name']]
print(rt,c[0]['name'],file=sys.stderr); print(c[0]['udid'])")
APP=com.flutify.music.flutifyApp
# The tests install the Runner that they were built with
if [ -n "$ZZ_APP" ]; then rm -rf /tmp/dd/Build/Products/Debug-iphonesimulator/Runner.app; ditto "$ZZ_APP" /tmp/dd/Build/Products/Debug-iphonesimulator/Runner.app; fi
SB=$HOME/Library/Developer/CoreSimulator/Devices/$dev/data/Library/SpringBoard
xcrun simctl boot $dev; xcrun simctl bootstatus $dev -b >/dev/null
xcrun simctl install $dev ${ZZ_APP:-/tmp/dd/Build/Products/Debug-iphonesimulator/Runner.app}
xcrun simctl launch $dev $APP playing; sleep ${ZZ_APP:+4}5
xcrun simctl io $dev screenshot /tmp/tour/00-host.png
xcrun simctl shutdown $dev; sleep 3
python3 tool/zz/host/place.py $SB/IconState.plist
xcrun simctl boot $dev; xcrun simctl bootstatus $dev -b >/dev/null; sleep 20
test() { perl -e 'alarm 420; exec @ARGV' xcodebuild test-without-building -project tool/zz/host/zz.xcodeproj -scheme Runner -derivedDataPath /tmp/dd -destination "id=$dev" "$@" 2>&1 | grep -E 'ZZ|error|failed|passed' | cut -c1-6000 | head -200; }
if [ -n "$ZZ_APP" ]; then
  TEST_RUNNER_ZZ_APP=1 test -only-testing:Tour/Tour/testPress
else
  xcrun simctl ui $dev appearance dark; for t in testPages; do test -only-testing:Tour/Tour/$t; done
fi
g=$(xcrun simctl get_app_container $dev $APP groups | awk '{print $2}'); ls -l $g; cat $g/zz.log $g/widget-state.json
true
