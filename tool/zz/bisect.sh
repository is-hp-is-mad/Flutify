GAP=0.5
start --mock --zz-full --zz-$VARIANT x; sleep 40; alive start
right; ok; sleep 4; right; alive playlist; ok; sleep 6; alive player1; sleep 6; alive player2
for i in 1 2 3; do right 3; ok; sleep 6; alive lyrics$i; down 2; sleep 5; back; sleep 1; right; ok; sleep 2; back; left 3; ok; ok; sleep 2; alive round$i; left; done
right 2; ok; sleep 4; alive next; shot end; echo "SURVIVED $VARIANT"
end2() { adb logcat -d | grep -oE "ZZFRAMES.*" | tail -12; }; end2
