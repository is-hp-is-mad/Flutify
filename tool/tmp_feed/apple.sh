#!/bin/bash
# apple.sh macos|ios <app>
set -u
OUT=$PWD/out; mkdir -p $OUT
c() { curl -s -m 20 "localhost:8899/$1"; }
if [ $1 = macos ]; then
  "$2/Contents/MacOS/Flutify" > /tmp/app.log 2>&1 &
  np() { cat "$(ls -t ~/Library/Containers/*/Data/tmp/np.txt "$TMPDIR/np.txt" 2>/dev/null | head -1)"; }
  shot() { screencapture -x $OUT/$1.png; }
  key() { c "press?b=$1" > /dev/null; }; seek() { c "seek?ms=$1" > /dev/null; }
else
  B=com.flutify.music.flutifyApp
  xcrun simctl install booted "$2"; xcrun simctl launch booted $B
  D=$(xcrun simctl get_app_container booted $B data)
  np() { cat "$D/tmp/np.txt"; }
  shot() { xcrun simctl io booted screenshot $OUT/$1.png > /dev/null 2>&1; }
  key() { :; }; seek() { :; }
fi
for i in $(seq 90); do c state > /dev/null && break; sleep 1; done
d() { sleep 0.6; echo "== $1"; echo "   $(np)"; echo "   app $(c state)"; }
c main > /dev/null; sleep 3; d "main song plays"
c open > /dev/null; sleep 6; d "feed opened"; shot feed
if [ $1 = macos ]; then
  key next; sleep 3; d "system next"
  key pause; sleep 1; d "system pause"
  key play; sleep 1; d "system play"
  seek 5000; sleep 1; d "system seek to 5"
  sleep 9; d "9 s later (clip is 14 s, looped)"
else
  sleep 9; d "9 s later (clip is 14 s, looped)"
  xcrun simctl launch booted com.apple.springboard > /dev/null; sleep 3; d "home screen"
  xcrun simctl launch booted $B > /dev/null; sleep 3; d "back in the app"
fi
c close > /dev/null; sleep 2; d "feed closed"
[ $1 = macos ] && { grep -iE "exception|error" /tmp/app.log | head; kill %1; }
true
