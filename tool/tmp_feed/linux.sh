#!/bin/bash
set -u
pulseaudio --start --exit-idle-time=-1; pactl load-module module-null-sink > /dev/null; sleep 1
for k in 1 2 3; do
  "$1" > /tmp/app$k.log 2>&1 &
  P=$!
  for i in $(seq 60); do curl -s localhost:8899/state > /dev/null && break; sleep 1; done
  [ $k = 1 ] || { curl -s localhost:8899/main > /dev/null; sleep 3; curl -s localhost:8899/open > /dev/null; sleep 3; curl -s localhost:8899/state; }
  curl -s -m 70 "localhost:8899/cycle?busy=0"
  kill $P; sleep 2
  echo "RUN $k"; grep "^MK " /tmp/app$k.log | head -60; grep -iE "exception|error" /tmp/app$k.log | sort | uniq -c | head
done
