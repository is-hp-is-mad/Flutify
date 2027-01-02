adb shell am start -W -n $pkg/.MainActivity; sleep 40; alive fresh
down 2; ok; sleep 4; shot 02login; ok; sleep 5; shot 06qr
adb root >/dev/null; sleep 3; adb shell netstat -tln 2>/dev/null | grep 10.0.2.15
port=$(adb shell netstat -tln 2>/dev/null | grep -oE "10.0.2.15[:.][0-9]+" | head -1 | grep -oE "[0-9]+$"); echo "port $port"
adb shell "(printf 'GET / HTTP/1.1\r\nHost: x\r\nConnection: close\r\n\r\n'; sleep 2) | nc 10.0.2.15 $port" | head -60
back; sleep 2; shot 07back; down 1; ok; sleep 15; shot 08web; alive web
