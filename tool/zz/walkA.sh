GAP=0.7
adb shell settings put secure show_ime_with_hard_keyboard 1
adb shell wm size; adb shell wm density
adb shell am start -W -n $pkg/.MainActivity; sleep 45; alive fresh; shot 01login; right; shot 02login; ok; sleep 12; shot 03pair; back; sleep 2; shot 04back; left; ok; sleep 5; shot 05phone; back; sleep 2; down; shot 06web; alive login
adb shell am force-stop $pkg; start --mock; sleep 45; alive start; shot 10home; right 2; down; shot 11; down 2; shot 12; key 82; sleep 1; shot 13menu; back; ok; sleep 4; shot 14opened; right; down 2; shot 15row; key 82; sleep 1; shot 16; back; ok; sleep 5; shot 17player; alive player
right 3; ok; sleep 5; shot 18lyrics; sleep 6; shot 19lyrics; down 3; shot 20; back; sleep 2; shot 21; right; ok; sleep 2; shot 22queue; back; sleep 1; right 2; ok; sleep 1; shot 23more; back; up; right 3; shot 24seek; back; sleep 2; shot 25; alive closed; back; sleep 2; shot 26home
left 4; sleep 1; shot 30rail; down; ok; sleep 4; shot 31search; ok; sleep 3; shot 32typing; adb shell input text love; sleep 2; shot 33typed; key 66; sleep 4; shot 34results; down; shot 35; down; shot 36; back; sleep 2; shot 37; alive search
left 4; down; ok; sleep 4; shot 40library; down 2; right; shot 41; key $(yes 20 | head -8); shot 42end; left 6; down 4; ok; sleep 3; shot 43settings; ok; sleep 3; shot 44; back; sleep 1; down 2; ok; sleep 3; shot 45; down 9; shot 46; ok; sleep 2; shot 47; back; back; sleep 1; shot 48; back; sleep 1; shot 49; back; sleep 2; shot 50; alive end
adb logcat -d | grep -E "\[TV\]" | tail -5
