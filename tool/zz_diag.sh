set +e
d() { timeout 20 docker exec instabox-android "$@" 2>&1; }
echo "## state"; uptime; docker ps -a --format '{{.Names}} {{.Status}}'; systemctl is-active instabox-android instabox-android-adb; d getprop sys.boot_completed; d getprop | grep -E 'init.svc.(adbd|zygote|surfaceflinger|system|servicemanager|vold|installd|media)|user.0|boot.reason'
d sh -c 'ps -A -o PID,PPID,STAT,ETIME,NAME | grep -E "adbd|zygote|system_server|surfaceflinger|systemui|launcher|flutify|servicemanager|logd| Z|defunct" | head -30; uptime; df -h /data | tail -1'
echo "## adb"; ss -tnp 2>/dev/null | grep -E '5555|5037' | head; (exec 3<>/dev/tcp/127.0.0.1/5555 && echo tcp ok); d sh -c 'logcat -d -v time -s adbd | tail -12'
echo "## kernel"; sudo -n journalctl -k --no-pager -n 120 -o short-iso --since '-60 min' | grep -v -E 'ReadDefaultFstab|DM_DEV|veth|br-|docker0' | cut -c1-200 | tail -45
echo "## log"; d sh -c 'logcat -d -v time -b main,system,crash -t 3000' | grep -iE 'FATAL|watchdog|fatal signal|system_server|am_crash|died|unlock|vold|installd|Process .* has died|Service .* died|GOODBYE|ANR in|stuck|StorageManager|User 0' | grep -vi bluetooth | cut -c1-210 | tail -45
