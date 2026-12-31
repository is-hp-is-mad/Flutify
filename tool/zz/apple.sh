# TEMPORARY: the macOS window and the iPhone / iPad simulators.
set -u; mkdir -p out
if [ "$1" = mac ] || [ "$1" = titlebar ]; then
  mkdir -p /tmp/old; git show origin/main:macos/Runner/TrafficLightAligner.swift > /tmp/old/A.swift; git show origin/main:tool/test_macos_titlebar.swift > /tmp/old/T.swift
  swiftc /tmp/old/A.swift /tmp/old/T.swift -o /tmp/titlebar-old; swiftc macos/Runner/TrafficLightAligner.swift tool/test_macos_titlebar.swift -o /tmp/titlebar-new
  git show 6f4b13a4:tool/test_macos_titlebar.swift > /tmp/old/N.swift; swiftc macos/Runner/TrafficLightAligner.swift /tmp/old/N.swift -o /tmp/titlebar-mid
  # Fresh copies start as slowly as the first run of a build
  for i in 1 2 3 4 5 6; do for v in new old mid; do cp /tmp/titlebar-$v /tmp/t-$v-$i; codesign -f -s - -i t.$v.$i /tmp/t-$v-$i 2>/dev/null; echo "--- $v $i $(date +%T) $(NSUnbufferedIO=YES perl -e 'alarm 25; exec @ARGV' /tmp/t-$v-$i 2>&1 | tail -1)"; done; done
fi
[ "$1" = titlebar ] && exit
if [ "$1" = mac ]; then
  app=$(ls -d build/macos/Build/Products/Release/*.app | head -1); bin="$app/Contents/MacOS/$(ls "$app/Contents/MacOS" | head -1)"
  for s in 1 1.5 0.75; do
    ZZ_APPEARANCE="{\"uiScale\":$s}" "$bin" --mock > /tmp/log.txt 2>&1 & pid=$!; sleep 22; screencapture -x /tmp/s.png && sips -s format jpeg -s formatOptions 75 -Z 1600 /tmp/s.png --out out/mac-$s.jpg >/dev/null
    grep -iE "exception|overflow" /tmp/log.txt | head -5; kill $pid; sleep 3
  done
else
  app=build/ios/iphonesimulator/Runner.app
  id=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' $app/Info.plist)
  for dev in "iPad" "iPhone"; do
    u=$(xcrun simctl list devices available | grep "$dev" | head -1 | grep -oE '[0-9A-F-]{36}'); xcrun simctl boot $u; xcrun simctl bootstatus $u >/dev/null; xcrun simctl install $u $app
    for c in '1:liquid' '1.25:native' '0.8:native' '1.8:native'; do s=${c%:*}; m=${c#*:}
      echo "{\"uiScale\":$s,\"glassMaterial\":\"$m\"}" > /tmp/zz.json; xcrun simctl launch --terminate-running-process $u $id; sleep 25
      xcrun simctl io $u screenshot /tmp/s.png >/dev/null 2>&1 && sips -s format jpeg -s formatOptions 75 -Z 1200 /tmp/s.png --out "out/$dev-$s-$m.jpg" >/dev/null
    done; xcrun simctl shutdown $u
  done
fi
bash tool/zz/log_images.sh out
