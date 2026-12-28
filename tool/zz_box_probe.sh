# temporary, read-only facts of the box (runs on the box)
set +e
h(){ echo; echo "## $*"; }
h uptime; uptime; date -u; nproc; uname -r; free -m; df -h / /data 2>/dev/null
h pressure; cat /proc/pressure/cpu /proc/pressure/memory /proc/pressure/io
h steal; head -1 /proc/stat; sleep 5; head -1 /proc/stat
h template; ls /etc/instabox* 2>/dev/null; cat /etc/instabox/template* 2>/dev/null | head -20; cat /etc/os-release | head -2
h unit; systemctl cat instabox-android; systemctl show instabox-android -p ActiveState,SubState,NRestarts,Result,ExecMainStartTimestamp,ExecMainStatus,InvocationID
h unit-related; systemctl list-units --all --no-legend | grep -i -E 'android|adb|scrcpy|redroid|binder' 
h scripts; for f in $(systemctl cat instabox-android | grep -oE '/[A-Za-z0-9_./-]+' | sort -u); do [ -f "$f" ] && file "$f" | grep -qi text && { echo "--- $f"; sed -n 1,200p "$f"; }; done
h adb-units; systemctl list-unit-files --no-legend | grep -i -E 'android|adb|scrcpy|desktop|instabox'
h docker; docker ps -a --format '{{.Names}} {{.Image}} {{.Status}} {{.CreatedAt}}'
docker inspect instabox-android --format 'restart={{json .HostConfig.RestartPolicy}} count={{.RestartCount}} mem={{.HostConfig.Memory}} cpus={{.HostConfig.NanoCpus}} shm={{.HostConfig.ShmSize}} priv={{.HostConfig.Privileged}} oom={{.State.OOMKilled}} started={{.State.StartedAt}} exit={{.State.ExitCode}} cmd={{json .Config.Cmd}} binds={{json .HostConfig.Binds}} ports={{json .HostConfig.PortBindings}} net={{.HostConfig.NetworkMode}} img={{.Image}}'
timeout 20 docker stats --no-stream
h adb; command -v adb; adb version | head -2; adb devices -l; ps -eo pid,etimes,pcpu,pmem,rss,args --sort=-pcpu | cut -c1-150 | head -30
h journal; sudo -n journalctl -u instabox-android --no-pager -n 60 -o short-iso | cut -c1-240
h journal-all; sudo -n journalctl -k --no-pager -n 400 -o short-iso | grep -iE 'oom|killed|binder|hung|blocked|segfault|throttl|clock|error|fail|panic|rcu' | cut -c1-220 | tail -60
h boots; sudo -n journalctl --list-boots --no-pager | tail -5
h android-props; docker exec instabox-android sh -c 'getprop | grep -iE "ro.build.fingerprint|boot_completed|gpu|egl|vulkan|redroid|fps|lcd_density|hw.*mem|dalvik.vm.heap|sys.boot.reason|ro.zygote|debug.hwui|ro.hardware|a11y"; cat /proc/uptime; wm size; wm density; settings get global window_animation_scale; settings get secure enabled_accessibility_services; settings get secure accessibility_enabled'
h dropbox; docker exec instabox-android sh -c 'dumpsys dropbox | grep -E "^20" | tail -60'
h tomb; docker exec instabox-android sh -c 'ls -la --time-style=long-iso /data/tombstones /data/anr 2>/dev/null || ls -la /data/tombstones /data/anr'
h tomb-heads; docker exec instabox-android sh -c 'for f in $(ls -t /data/tombstones/tombstone_?? | head -8); do echo "== $f"; grep -m1 Timestamp $f; grep -m1 "Cmdline" $f; grep -m1 "pid:.*tid" $f; grep -m1 -E "signal|Abort" $f; grep -m1 "Abort message" $f; grep -m8 -E "^ +#0[0-7]" $f; done' | cut -c1-200
h mem; docker exec instabox-android sh -c 'dumpsys meminfo | grep -A14 "Total PSS by process"; dumpsys meminfo | tail -20' | cut -c1-140
