#!/bin/bash
set -u
echo 0 | sudo tee /proc/sys/kernel/yama/ptrace_scope > /dev/null
pulseaudio --start --exit-idle-time=-1; pactl load-module module-null-sink > /dev/null; sleep 1
stuck=0
for k in $(seq 14); do
  "$1" > /tmp/app$k.log 2>&1 &
  P=$!
  for i in $(seq 60); do curl -s localhost:8899/state > /dev/null && break; sleep 1; done
  curl -s localhost:8899/main > /dev/null; sleep 1; curl -s localhost:8899/open > /dev/null; sleep 2
  r="$(curl -s localhost:8899/state | grep -o 'clipPlaying[^,]*') $(curl -s -m 40 "localhost:8899/cycle?busy=0")"
  echo "RUN $k $r"
  if [ $stuck = 0 ] && { [[ "$r" == *STUCK* ]] || [[ "$r" == *:false* ]]; }; then
    stuck=1
    timeout 20 pactl info | head -4
    sudo timeout 50 gdb -p $P -batch -ex "set pagination off" -ex "thread apply all bt 22" > /tmp/bt.txt 2>&1
    python3 - <<'PY'
t=open('/tmp/bt.txt').read().split('\nThread ')
for x in t:
    if 'mpv' in x or 'pulse' in x or 'pipewire' in x or 'libpw' in x: print('BT Thread',x[:2600])
PY
    grep "^MK " /tmp/app$k.log | tail -12
  fi
  kill $P; sleep 1
done
