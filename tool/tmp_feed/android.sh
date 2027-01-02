#!/bin/bash
# android.sh <image> <apk> <tag>
set -u
image=$1; apk=$2; OUT=$PWD/out; mkdir -p $OUT
export ANDROID_AVD_HOME=$HOME/.android/avd; mkdir -p "$ANDROID_AVD_HOME"
tools=$ANDROID_HOME/cmdline-tools/latest/bin
yes | $tools/sdkmanager --install "$image" emulator platform-tools > /tmp/sdk.log 2>&1 || { tail -5 /tmp/sdk.log; exit 0; }
echo no | $tools/avdmanager create avd -f -n p -k "$image" -d pixel_6 || exit 0
printf "hw.ramSize=3072\nhw.keyboard=yes\ndisk.dataPartition.size=4G\n" >> $ANDROID_AVD_HOME/p.avd/config.ini
export PATH=$ANDROID_HOME/platform-tools:$PATH
$ANDROID_HOME/emulator/emulator -avd p -no-window -no-boot-anim -no-snapshot -gpu swiftshader_indirect -accel on -cores 4 > /tmp/emu.log 2>&1 &
timeout 420 adb wait-for-device
for i in $(seq 200); do [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && break; sleep 2; done
echo "API $(adb shell getprop ro.build.version.sdk)"; sleep 10
pkg=com.flutify.music.flutify_app
timeout 300 adb install -r -g "$apk" || exit 0
adb shell pm grant $pkg android.permission.POST_NOTIFICATIONS 2>/dev/null
adb shell cmd statusbar add-tile $pkg/.PlaybackTileService
adb shell am start -W -n $pkg/.MainActivity
adb forward tcp:8899 tcp:8899
for i in $(seq 60); do curl -s -m 3 localhost:8899/state > /dev/null && break; sleep 1; done
c() { curl -s -m 20 "localhost:8899/$1"; }
key() { adb shell input keyevent $1; }
tile() { adb shell dumpsys activity service com.android.systemui 2>/dev/null | grep -iE "CustomTile.*flutify|flutify.*label=" | head -2 | cut -c1-200; }
d() { echo "== $1"; adb shell dumpsys media_session | grep -A25 "package=$pkg" | grep -E "active=|state=PlaybackState|metadata" | sed 's/^ */   /' | cut -c1-260 | head -3; adb shell dumpsys activity services $pkg | grep -E "isForeground" | sed 's/^ */   /' | head -1; tile; echo "   app $(c state)"; }
shot() { adb exec-out screencap -p > $OUT/$1.png; }
c main > /dev/null; sleep 4; d "main song plays"
c open > /dev/null; sleep 6; d "feed opened"; shot feed
adb shell cmd statusbar expand-notifications; sleep 3; d "shade open"; shot shade
adb shell cmd statusbar expand-settings; sleep 3; shot tiles
adb shell cmd statusbar click-tile $pkg/.PlaybackTileService; sleep 2; d "tile pressed"; shot tiles_pressed
adb shell cmd statusbar click-tile $pkg/.PlaybackTileService; sleep 2; d "tile pressed again"
adb shell cmd statusbar collapse; sleep 1
key 87; sleep 3; d "media key next"
key 127; sleep 1; d "media key pause"
key 126; sleep 1; d "media key play"
sleep 14; d "14 s later (clip is 14 s, looped)"
key 3; sleep 3; d "home screen"; sleep 4; d "home screen 2"
key 126; sleep 2; d "media key play on the home screen"
adb shell am start -W -n $pkg/.MainActivity > /dev/null; sleep 3; d "back in the app"
key 127; sleep 2; d "media key pause"
key 126; sleep 2; key 127; sleep 1
c close > /dev/null; sleep 2; d "feed closed"
adb shell cmd statusbar expand-notifications; sleep 2; shot shade_closed
adb logcat -d | grep -E "E flutter|E AndroidRuntime" | head -20
adb emu kill > /dev/null 2>&1; true
