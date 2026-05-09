#!/bin/sh
# diag-on-z.sh — собрать диагностический snapshot с живого Zaurus.
# Полезно перед каждым тестом нового kernel'а или после "upstream changes".
#
# Запуск на Z:
#   /usr/local/bin/diag-on-z.sh                # → /tmp/zaurus-diag-<ts>.tar.gz
# Или с хоста:
#   ssh zaurus-wifi sh -c 'wget -q -O- http://<host>/diag.sh | sh'
#
# В output собирается всё что нужно для post-mortem.

TS=$(date +%Y%m%d-%H%M%S)
OUT=/tmp/zaurus-diag-$TS
mkdir -p "$OUT"

cmd() {
    label="$1"
    shift
    echo "=== $label ==="
    "$@" 2>&1
    echo
}

{
    cmd "uname"          uname -a
    cmd "uptime"         uptime
    cmd "free"           free -m
    cmd "cmdline"        cat /proc/cmdline
    cmd "cpuinfo"        cat /proc/cpuinfo
    cmd "meminfo"        cat /proc/meminfo
    cmd "loaded modules" lsmod
    cmd "interrupts"     cat /proc/interrupts
    cmd "iomem"          cat /proc/iomem
    cmd "ioports"        cat /proc/ioports
    cmd "mtd"            cat /proc/mtd
    cmd "partitions"     cat /proc/partitions
    cmd "mounts"         cat /proc/mounts
    cmd "block devices"  ls -la /sys/block/
    cmd "pmu"            ls -la /sys/power/
    cmd "framebuffers"   ls -la /sys/class/graphics/
    cmd "input devices"  for ev in /sys/class/input/event*; do
                             echo "--- $ev ---"
                             cat $ev/device/name 2>/dev/null
                             cat $ev/device/phys 2>/dev/null
                         done
    cmd "scoop regs"     find /sys -name "scoop*" 2>/dev/null
    cmd "platform"       ls -la /sys/devices/platform/
    cmd "gpio"           cat /sys/kernel/debug/gpio 2>/dev/null
    cmd "fb0 var"        cat /sys/class/graphics/fb0/virtual_size 2>/dev/null
    cmd "fb0 stride"     cat /sys/class/graphics/fb0/stride 2>/dev/null
    cmd "fb0 bits"       cat /sys/class/graphics/fb0/bits_per_pixel 2>/dev/null
    cmd "fb0 rotate"     cat /sys/class/graphics/fb0/rotate 2>/dev/null
    cmd "battery"        cat /proc/apm
    cmd "wireless iw"    iw dev 2>/dev/null
    cmd "ifconfig"       ifconfig
    cmd "route"          route -n
    cmd "lsusb"          lsusb 2>/dev/null
    cmd "udc state"      cat /sys/class/udc/*/state 2>/dev/null
    cmd "modules.dep"    head -20 /lib/modules/$(uname -r)/modules.dep
    cmd "rc.local"       cat /etc/rc.local
} > "$OUT/info.txt"

# dmesg отдельно (большой)
dmesg > "$OUT/dmesg.log"

# kernel config
zcat /proc/config.gz > "$OUT/config.txt" 2>/dev/null || \
    cp /boot/config-$(uname -r) "$OUT/config.txt" 2>/dev/null || \
    echo "config not exposed" > "$OUT/config.txt"

# qpe shim log если есть
[ -f /opt/cacko/tmp/qte_fb_shim.log ] && \
    cp /opt/cacko/tmp/qte_fb_shim.log "$OUT/qte_fb_shim.log"

# strace последний если есть
ls -t /tmp/qpe-strace-*.log 2>/dev/null | head -1 | xargs -I{} cp {} "$OUT/" 2>/dev/null

# Сжать
tar czf /tmp/zaurus-diag-$TS.tar.gz -C /tmp "zaurus-diag-$TS"
rm -rf "$OUT"

echo
echo "Diagnostic bundle: /tmp/zaurus-diag-$TS.tar.gz"
ls -la /tmp/zaurus-diag-$TS.tar.gz
echo
echo "Забери на хост:  scp zaurus:/tmp/zaurus-diag-$TS.tar.gz ."
