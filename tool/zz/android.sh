# TEMPORARY: a 2560x1440 head unit at density 1, Android 11.
set -u; mkdir -p out
adb wait-for-device; until [ "$(adb shell getprop sys.boot_completed | tr -d '\r')" = 1 ]; do sleep 2; done
adb shell settings put global window_animation_scale 0; adb shell wm size 2560x1440; adb shell wm density 160; adb shell settings put system accelerometer_rotation 0
adb install -r "$1" | tail -1
P=com.flutify.music.flutify_app; n=0
shot() { n=$((n+1)); adb exec-out screencap -p > /tmp/s.png; convert /tmp/s.png -resize 1280x -quality 78 out/$T-$n-$1.jpg; }
start() { adb shell am force-stop $P; adb shell am start -W -n $P/.MainActivity --es flutify_args "--mock" | tail -3; sleep 22; }
T=car; start; shot home
adb shell input tap 200 560; sleep 5; shot detail
adb shell input swipe 1200 900 1200 900 900; sleep 3; shot longpress; adb shell input keyevent 4; sleep 2
adb shell input tap 1200 70; sleep 2; adb shell input text love; sleep 4; shot search
adb shell dumpsys input_method | grep -E "mInputShown|mCursorAnchorInfo" | head
# split the numbers a tablet and a phone have
T=tablet; adb shell wm size 1600x2560; adb shell wm density 320; start; shot home
T=phone; adb shell wm size 1080x2400; adb shell wm density 420; start; shot home
adb logcat -d | grep -E "flutter" | grep -iE "exception|error|overflow" | head -20
bash tool/zz/log_images.sh out
