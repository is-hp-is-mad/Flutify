# TEMPORARY: the macOS window and the iPhone / iPad simulators.
set -u; mkdir -p out
swiftc macos/Runner/TrafficLightAligner.swift tool/test_macos_titlebar.swift -o /tmp/titlebar && /tmp/titlebar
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
      SIMCTL_CHILD_ZZ_ARGS=--mock SIMCTL_CHILD_ZZ_APPEARANCE="{\"uiScale\":$s,\"glassMaterial\":\"$m\"}" xcrun simctl launch --terminate-running-process $u $id; sleep 25
      xcrun simctl io $u screenshot /tmp/s.png >/dev/null 2>&1 && sips -s format jpeg -s formatOptions 75 -Z 1200 /tmp/s.png --out "out/$dev-$s-$m.jpg" >/dev/null
    done; xcrun simctl shutdown $u
  done
fi
bash tool/zz/log_images.sh out
