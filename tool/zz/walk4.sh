start --mock; sleep 40; down 1; key 126; down 1; ok; sleep 3; down 3; ok; sleep 3; shot 01
adb shell input keyevent --longpress 23; sleep 2; shot 02long; back; sleep 2
adb shell am start -W -a android.intent.action.VIEW -d "flutify:search" $pkg; sleep 3; shot 03; alive end
left 4; right 12; shot 04bar; for n in 5 6 7 8; do left; shot 0$n; done
