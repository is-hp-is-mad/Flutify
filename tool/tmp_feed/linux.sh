#!/bin/bash
# linux.sh <bundle binary>; runs inside dbus-run-session + xvfb-run
set -u
pulseaudio --start --exit-idle-time=-1; pactl load-module module-null-sink > /dev/null; sleep 1
"$1" > /tmp/app.log 2>&1 &
for i in $(seq 60); do curl -s localhost:8899/state > /dev/null && break; sleep 1; done
c() { curl -s -m 20 "localhost:8899/$1"; }
p="playerctl -p flutify"
d() { echo "== $1"; $p metadata --format '{{status}} | {{title}} | {{artist}} | len {{mpris:length}} | {{mpris:artUrl}}'; echo "   pos $($p position)  next/prev: $(gdbus call --session -d org.mpris.MediaPlayer2.flutify -o /org/mpris/MediaPlayer2 -m org.freedesktop.DBus.Properties.Get org.mpris.MediaPlayer2.Player CanGoNext) $(gdbus call --session -d org.mpris.MediaPlayer2.flutify -o /org/mpris/MediaPlayer2 -m org.freedesktop.DBus.Properties.Get org.mpris.MediaPlayer2.Player CanGoPrevious)"; echo "   app $(c state)"; }
c main > /dev/null; sleep 3; d "main song plays"
c open > /dev/null; sleep 4; d "feed opened"
$p next; sleep 3; d "system next"
$p pause; sleep 1; d "system pause"; sleep 3; d "3 s later"
$p play; sleep 1; d "system play"
$p position 5; sleep 1; d "system seek to 5"
sleep 9; d "9 s later (clip is 14 s, looped)"
c close > /dev/null; sleep 2; d "feed closed"
for b in 0 0 20 60; do curl -s -m 70 "localhost:8899/cycle?busy=$b"; done
import -window root /tmp/linux.png 2>/dev/null
grep -iE "exception|error" /tmp/app.log | head -20

grep "^MK " /tmp/app.log | head -260
kill %1
