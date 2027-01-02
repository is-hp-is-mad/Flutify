#!/bin/bash
# Temporary: starts an Android emulator and walks the app with a remote control.
# tv.sh <system image> <apk> <walk script>
set -u
command -v convert >/dev/null || sudo apt-get install -y -qq imagemagick > /dev/null
image=$1; apk=$2; walk=$3
export ANDROID_AVD_HOME=$HOME/.android/avd; mkdir -p "$ANDROID_AVD_HOME"
tools=$ANDROID_HOME/cmdline-tools/latest/bin
yes | $tools/sdkmanager --install "$image" emulator platform-tools > /tmp/sdk.log 2>&1 || { tail -5 /tmp/sdk.log; exit 1; }
echo no | $tools/avdmanager create avd -f -n tv -k "$image" -d "${DEVICE:-tv_1080p}" || exit 1
cfg=$ANDROID_AVD_HOME/tv.avd/config.ini
sed -i '/hw.ramSize\|hw.keyboard\|disk.dataPartition/d' "$cfg"
printf "hw.ramSize=${RAM:-3072}\nhw.keyboard=yes\ndisk.dataPartition.size=4G\n" >> "$cfg"
[ -n "${SIZE:-}" ] && printf 'hw.lcd.width=1920\nhw.lcd.height=1080\nhw.lcd.density=320\nskin.name=1920x1080\nskin.path=_no_skin\n' >> "$cfg"
PATH=$ANDROID_HOME/platform-tools:$PATH
adb start-server; sleep 2
$ANDROID_HOME/emulator/emulator -avd tv -no-window -no-audio -no-boot-anim -no-snapshot -gpu swiftshader_indirect -accel on -cores ${CORES:-4} > /tmp/emu.log 2>&1 &
for i in $(seq 60); do adb devices | grep -q unauthorized && { adb kill-server; sleep 2; adb start-server; }; adb devices | grep -q 'emulator.*device' && break; sleep 5; done
timeout 420 adb wait-for-device || { tail -20 /tmp/emu.log; exit 1; }
for i in $(seq 200); do [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] && break; sleep 2; done
echo "booted: $(adb shell getprop ro.build.version.release | tr -d '\r') API $(adb shell getprop ro.build.version.sdk | tr -d '\r') $(adb shell getprop ro.product.cpu.abilist)"
adb shell settings put global window_animation_scale 0
adb logcat -G 8M 2>/dev/null; adb logcat -c
adb() { timeout 60 $ANDROID_HOME/platform-tools/adb "$@"; }
pkg=com.flutify.music.flutify_app
adb shell settings put system accelerometer_rotation 0; adb shell settings put system user_rotation 0
shot() { # name
  adb exec-out screencap -p > /tmp/s.png 2>/dev/null
  convert /tmp/s.png -resize 1280x -quality 62 /tmp/s.jpg && echo "IMG $1 $(base64 -w0 /tmp/s.jpg)"
}
key() { for k in "$@"; do adb shell input keyevent "$k"; sleep "${GAP:-0.5}"; done; }
up() { key $(yes 19 | head -n "${1:-1}"); }; down() { key $(yes 20 | head -n "${1:-1}"); }
left() { key $(yes 21 | head -n "${1:-1}"); }; right() { key $(yes 22 | head -n "${1:-1}"); }
ok() { key 23; }; back() { key 4; }
start() { adb shell am start -W -n $pkg/.MainActivity --es flutify_args "'$*'"; }
gone() { [ "$(adb get-state 2>/dev/null | tr -d '\r')" = device ] && return; echo "EMULATOR GONE at $1"; pgrep -a qemu | head -3; tail -40 /tmp/emu.log; sudo dmesg | tail -5; exit 0; }
alive() { gone $1; adb shell pidof $pkg >/dev/null 2>&1 || adb shell ps | grep -q $pkg || { echo "APP NOT RUNNING at $1"; crash; }; }
crash() { adb logcat -d | grep -E 'Abort message|Fatal signal|F DEBUG.*(signal|#0[0-9]|#1[0-7])' | tail -24; adb logcat -d | grep -vE "D AndroidRuntime|I AndroidRuntime" | grep -E "E AndroidRuntime|FATAL|E/flutter|E flutter|DEBUG  |\[Startup\]" | tail -70; }
for i in $(seq 30); do adb shell pm path android >/dev/null 2>&1 && break; sleep 3; done; sleep 5
timeout 300 $ANDROID_HOME/platform-tools/adb install -r -g "$apk" || adb install -r "$apk" || exit 1
. "$walk"
echo "--- errors"; crash
echo '--- emulator'; tail -15 /tmp/emu.log; adb emu kill >/dev/null 2>&1; true
