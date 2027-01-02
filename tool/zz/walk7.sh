start --mock; sleep 45; alive start; down; right; ok; sleep 4; key 141; sleep 8; shot 02; alive lyrics; right; shot 03; down; shot 04; right 2; shot 05; down 2; shot 06; ok; sleep 2; shot 07; sleep 8; shot 08; alive later; back; sleep 3; shot 09; alive closed
key 141; sleep 6; left; shot 10; up 2; shot 11; for n in 12 13 14 15 16; do right; shot $n; done; alive end
left 3; right; sleep 1; shot 17; right; shot 18
echo "--- gl"; adb logcat -d | grep -iE "pipe|emugl|libEGL|eglCodec|GL2Enc|software|lowmem" | grep -v "stagefright" | tail -25 | cut -c1-220
