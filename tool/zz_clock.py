import os, time, glob, subprocess, threading
def sh(c): 
    p = subprocess.run(c, shell=True, capture_output=True, text=True, timeout=60); return (p.stdout + p.stderr).strip()
print("uptime", sh("uptime; cat /sys/devices/system/clocksource/clocksource0/current_clocksource /sys/devices/system/clocksource/clocksource0/available_clocksource"))
print(sh("sudo -n dmesg | grep -iE 'clocksource|tsc|kvm-clock|timekeep|hrtimer|jiffies|sched_clock|unstable' | tail -20"))
print(sh("cat /proc/cmdline; zcat /proc/config.gz 2>/dev/null | grep -E '^CONFIG_(HZ=|HIGH_RES|NO_HZ|KVM_GUEST|PARAVIRT_CLOCK|PTP_1588_CLOCK_KVM|PTP_1588_CLOCK_VMCLOCK)'; grep -m1 'model name' /proc/cpuinfo; grep -m1 flags /proc/cpuinfo | tr ' ' '\\n' | grep -E 'tsc|hypervisor' | tr '\\n' ' '; systemctl is-active chrony systemd-timesyncd ntp"))
for name in ("CLOCK_MONOTONIC", "CLOCK_REALTIME", "CLOCK_BOOTTIME", "CLOCK_MONOTONIC_RAW"):
    ck = getattr(time, name); n = os.cpu_count(); last = 0; back = []; steps = []; same = 0
    end = time.perf_counter() + 2.5; i = 0
    while time.perf_counter() < end and i < 60000:
        i += 1; os.sched_setaffinity(0, {i % n}); t = time.clock_gettime_ns(ck)
        if t < last: back.append((last - t) / 1e6)
        elif t == last: same += 1
        elif last: steps.append(t - last)
        last = t
    steps.sort(); back.sort()
    print(f"{name}: reads {i} backwards {len(back)} max {back[-1] if back else 0:.3f} ms median {back[len(back)//2] if back else 0:.3f}; equal {same}; median step {steps[len(steps)//2]/1e3 if steps else 0:.1f} us res {time.clock_getres(ck)}")
os.sched_setaffinity(0, set(range(os.cpu_count())))
t = time.perf_counter(); [time.sleep(0.001) for _ in range(200)]; print("200 x sleep 1 ms took", round((time.perf_counter() - t) * 1000), "ms")
print("android", sh("docker ps --format '{{.Status}}'; timeout 10 docker exec instabox-android getprop sys.boot_completed; adb devices; adb shell dumpsys package com.flutify.music.flutify_app | grep -m2 version; adb shell pidof system_server zygote64"))
