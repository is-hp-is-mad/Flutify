GAP=0.7
hold() { adb shell input keyevent --longpress "$1"; sleep 0.8; }
adb shell settings put secure show_ime_with_hard_keyboard 1
start --mock; sleep 45; alive start
left 3; down 3; ok; sleep 3; down 2; ok; sleep 3; down 9; ok; sleep 2; down 2; shot 01off; ok; sleep 2; shot 02; back; back; sleep 1; up 3; ok; right; sleep 1; shot 03home
right 2; down; right; ok; sleep 4; shot 04; right; ok; sleep 7; shot 05player; alive player; right 3; ok; sleep 7; shot 06lyrics; hold 23; sleep 1; shot 07options; alive lyrics; back; back; back; back; sleep 1; alive full
left 5; down 2; ok; sleep 4; shot 10library; down 3; right; shot 11; ok; sleep 4; shot 12; back; sleep 1; shot 13; up 4; right 3; ok; sleep 3; shot 14albums; down; ok; sleep 4; shot 15album; right; down 30; shot 16end; up 30; hold 23; sleep 1; shot 17menu; down 5; ok; sleep 4; shot 18; down; right; ok; sleep 3; shot 19; alive library
key 87; sleep 3; key 85; sleep 1; shot 20keys; back; back; back; sleep 1; shot 21; left 5; down 2; shot 22rail; ok; sleep 3; shot 23playing; alive rail; right 5; ok; sleep 2; shot 24devices; back; left; left; ok; sleep 2; shot 25; alive player
adb shell am force-stop $pkg; adb shell pm clear $pkg; adb shell am start -W -n $pkg/.MainActivity; sleep 45; down; ok; sleep 15; shot 30web; right 3; down 4; shot 31pointer; back; sleep 3; shot 32; alive web
adb logcat -d | grep -E "\[TV\]|CAUGHT|Exception" | tail -8
