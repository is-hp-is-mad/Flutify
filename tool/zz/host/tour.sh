set -x
mkdir -p /tmp/tour
dev=$(xcrun simctl list devices available -j | python3 -c "
import json,sys
d=json.load(sys.stdin)['devices']
rt=sorted((k for k in d if 'iOS-26' in k and d[k]), key=lambda k:[int(x) for x in k.split('iOS-')[1].split('-')])[-1]
c=[x for x in d[rt] if x['name'].startswith('iPhone 17')] or [x for x in d[rt] if 'iPhone' in x['name']]
print(rt,c[0]['name'],file=sys.stderr); print(c[0]['udid'])")
APP=com.flutify.music.flutifyApp
SB=$HOME/Library/Developer/CoreSimulator/Devices/$dev/data/Library/SpringBoard
xcrun simctl boot $dev; xcrun simctl bootstatus $dev -b >/dev/null
xcrun simctl install $dev /tmp/dd/Build/Products/Debug-iphonesimulator/Runner.app
xcrun simctl launch $dev $APP playing; sleep 15
xcrun simctl io $dev screenshot /tmp/tour/00-host.png
ls -la $SB; plutil -convert xml1 -o - $SB/IconState.plist | head -200
xcrun simctl shutdown $dev; sleep 3
python3 tool/zz/host/place.py $SB/IconState.plist
xcrun simctl boot $dev; xcrun simctl bootstatus $dev -b >/dev/null; sleep 25
xcrun simctl io $dev screenshot /tmp/tour/01-placed.png
plutil -convert xml1 -o - $SB/IconState.plist | head -150
perl -e 'alarm 900; exec @ARGV' xcodebuild test-without-building -project tool/zz/host/zz.xcodeproj -scheme Runner -derivedDataPath /tmp/dd -destination "id=$dev" -only-testing:Tour/Tour/testGallery -only-testing:Tour/Tour/testAdd 2>&1 | grep -vE '^\s*$' | cut -c1-9000 | head -400
g=$(xcrun simctl get_app_container $dev $APP groups | awk '{print $2}'); ls -l $g; cat $g/zz.log $g/widget-state.json
true
