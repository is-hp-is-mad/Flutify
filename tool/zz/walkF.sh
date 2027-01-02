GAP=0.7
card() { echo "CARD $1: $(adb shell dumpsys media_session | tr -d '\r' | grep -A40 "$pkg" | grep -oE "state=PlaybackState \{state=[A-Z_]*\(?[0-9]*\)?, position=[0-9]*|description=[^\n]*|active=(true|false)" | head -3 | tr '\n' '|')"; }
start --mock; sleep 45; alive start; card home
# a song first, so that there is something to give back
right 2; down; right; ok; sleep 4; right; ok; sleep 6; shot 01player; card song; back; back; sleep 1
left 5; down 2; ok; sleep 4; right 3; ok; sleep 3; down; ok; sleep 4; shot 02album
down 3; ok; sleep 2; shot 03menu; down; ok; sleep 7; shot 04feed; alive feed; card feed1
key 87; sleep 4; shot 05next; card next-key
down; sleep 4; card down; key 88; sleep 4; card prev-key
key 85; sleep 2; shot 06paused; card playpause-off; key 85; sleep 2; card playpause-on
key 23; sleep 2; card ok-off; key 126; sleep 2; card play-key; key 90; sleep 2; card forward; key 89; sleep 2; card rewind
adb shell cmd media_session dispatch pause; sleep 2; card system-pause; adb shell cmd media_session dispatch play; sleep 2; card system-play; adb shell cmd media_session dispatch next; sleep 4; card system-next; shot 07system
right; shot 08buttons; down 2; ok; sleep 5; shot 09artist; card artist-page; back; sleep 4; shot 10back; card back-from-artist
key 3; sleep 4; card home-screen; adb shell cmd media_session dispatch play; sleep 4; card home-play; adb shell cmd media_session dispatch pause; sleep 2
adb shell am start -W -n $pkg/.MainActivity >/dev/null; sleep 5; shot 11return; card returned; down; sleep 1; left; down; sleep 4; card next-clip; shot 12
back; sleep 3; shot 13left; card left-feed; alive end
adb shell dumpsys media_session | grep -A30 $pkg | head -40
adb logcat -d | grep -E "watch-feed|CAUGHT|Exception" | tail -12
