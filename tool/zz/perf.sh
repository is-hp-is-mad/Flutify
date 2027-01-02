GAP=0.35
mark() { echo "== $1"; adb logcat -c; }
end() { gone ${1:-x}; adb logcat -d | grep -oE "ZZFRAMES.*|\[TV\].*"; }
run() {
  adb shell am force-stop $pkg; start "$@"; sleep 40; alive start; key 23; sleep 3; back; sleep 2; shot "$3-start"; end | grep TV
  mark "$* home rows"; down 4; up 4; end
  mark "$* home cards"; right 8; left 6; end
  mark "$* playlist"; ok; sleep 4; right; down 12; end
  mark "$* player"; ok; sleep 6; right 5; left 4; end
  mark "$* lyrics"; right 2; ok; sleep 10; end; shot "$3-lyrics"
  alive lyrics; back; back; back; mark "$* menu"; key 82; down 3; back; key 82; down 2; back; end
  adb shell dumpsys meminfo $pkg | grep -E "TOTAL" | head -2
}
adb shell cat /proc/meminfo | head -1; adb shell nproc
run --mock --zz-low low; run --mock --zz-full full
