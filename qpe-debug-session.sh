#!/usr/bin/env bash
# =============================================================================
# qpe-debug-session.sh — Полная отладочная сессия QPe в QEMU
#
# Что делает:
#   1. Запускает QEMU с zImage-2.6.32-sharp-param + Cacko rootfs
#   2. Ждёт login prompt
#   3. Монтирует /dev, /proc, /sys в chroot
#   4. Запускает QPe с LD_PRELOAD shim в фоне
#   5. Захватывает /proc/maps пока QPe жив
#   6. Снимает screendump
#   7. Сохраняет всё в ./qpe-session-TIMESTAMP/
#
# ИСПОЛЬЗОВАНИЕ:
#   ./qpe-debug-session.sh [kernel]
#     kernel — необязательно, путь к zImage (по умолчанию: built-modules/zImage-2.6.32-sharp-param)
#
# ЗАВИСИМОСТИ:
#   - QEMU с borzoi support (./qemu-build/qemu-9.1.3/build/qemu-system-arm)
#   - expect (brew install expect)
#   - qemu-debian-rootfs.img
#   - nc (netcat)
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

KERNEL="${1:-built-modules/zImage-2.6.32-sharp-param}"
ROOTFS="qemu-debian-rootfs.img"
QEMU="${SCRIPT_DIR}/qemu-build/qemu-9.1.3/build/qemu-system-arm"
[[ -x "$QEMU" ]] || QEMU="qemu-system-arm"

TIMESTAMP=$(date +%Y%m%d-%H%M%S)
OUTDIR="qpe-session-${TIMESTAMP}"
MONITOR_SOCK="/tmp/qemu-monitor-${TIMESTAMP}.sock"
SERIAL_LOG="${OUTDIR}/serial.log"

mkdir -p "$OUTDIR"

echo "=== QPe Debug Session: $TIMESTAMP ==="
echo "Kernel: $KERNEL ($(ls -lh $KERNEL | awk '{print $5}'))"
echo "Rootfs: $ROOTFS"
echo "Output: $OUTDIR/"
echo ""

# Проверки
[[ -f "$KERNEL" ]] || { echo "ERROR: kernel not found: $KERNEL"; exit 1; }
[[ -f "$ROOTFS" ]] || { echo "ERROR: rootfs not found: $ROOTFS"; exit 1; }
command -v expect >/dev/null 2>&1 || { echo "ERROR: 'expect' not found. Install: brew install expect"; exit 1; }
command -v "$QEMU" >/dev/null 2>&1 || { echo "ERROR: qemu-system-arm not found"; exit 1; }

# LD_PRELOAD shim путь в chroot
SHIM_SRC="qpe-shim/qte_fb_shim.so"
SHIM_CHROOT="/opt/cacko/usr/lib/qte_fb_shim.so"
STRACE_CHROOT="/opt/cacko/usr/local/bin/strace"

echo "=== Запускаем QEMU ==="
APPEND="console=ttyS0,115200 root=/dev/sda rootfstype=ext2 rw rootwait init=/sbin/init loglevel=8"

echo "Command:"
echo "  $QEMU -M borzoi -m 64 -kernel $KERNEL -drive if=ide,file=$ROOTFS,format=raw -append '$APPEND' -display sdl -serial stdio -monitor unix:$MONITOR_SOCK,server,nowait"
echo ""

# Запускаем QEMU в фоне через expect
expect -f - <<EXPECT_EOF
log_file ${SCRIPT_DIR}/${SERIAL_LOG}
set timeout 180

# Запуск QEMU с SDL дисплеем + stdio serial + monitor socket
spawn ${QEMU} \\
  -M borzoi -m 64 \\
  -kernel ${KERNEL} \\
  -drive if=ide,file=${ROOTFS},format=raw \\
  -append "${APPEND}" \\
  -display none \\
  -serial stdio \\
  -monitor unix:${MONITOR_SOCK},server,nowait

puts "QEMU started, waiting for login..."

# Ждём login prompt
expect {
  timeout { puts "TIMEOUT waiting for login"; exit 1 }
  "login:" { puts "Got login prompt!" }
}

send "root\r"
expect {
  timeout { puts "TIMEOUT after login"; exit 2 }
  "# " { puts "Got shell!" }
  "password:" { send "\r"; exp_continue }
}

sleep 2

puts "=== Setting up chroot environment ==="
send "mkdir -p /opt/cacko/proc /opt/cacko/dev /opt/cacko/sys /opt/cacko/tmp /opt/cacko/dev/pts\r"
expect "# " { }

send "mount --bind /proc /opt/cacko/proc 2>/dev/null || true\r"
expect "# " { }
send "mount --bind /dev /opt/cacko/dev 2>/dev/null || true\r"
expect "# " { }
send "mount --bind /sys /opt/cacko/sys 2>/dev/null || true\r"
expect "# " { }
send "mount -t devpts devpts /opt/cacko/dev/pts 2>/dev/null || true\r"
expect "# " { }

puts "=== Copying LD_PRELOAD shim into chroot ==="
send "cp -f /media/psf/zaurus/${SHIM_SRC} ${SHIM_CHROOT} 2>/dev/null || echo 'shim copy skipped'\r"
expect "# " { }
send "chmod 755 ${SHIM_CHROOT}\r"
expect "# " { }

puts "=== Enabling QPe trace log ==="
send "touch /opt/cacko/tmp/qte_fb_shim.log\r"
expect "# " { }

puts "=== Checking QPe binary ==="
send "ls -lh /opt/cacko/home/QtPalmtop/bin/qpe* 2>/dev/null || echo 'qpe not found'\r"
expect "# " { }
send "ls -lh /opt/cacko/usr/QtPalmtop.rom/bin/qpe* 2>/dev/null | head -3\r"
expect "# " { }

puts "=== Starting QPe in background ==="
# Run QPe with the shim; redirect output to log
send "chroot /opt/cacko /bin/sh -c '\\
  export HOME=/home/zaurus; \\
  export QTDIR=/home/QtPalmtop; \\
  export QPEDIR=/home/QtPalmtop; \\
  export LD_LIBRARY_PATH=/home/QtPalmtop/lib:/usr/QtPalmtop.rom/lib:/usr/lib.rom:/lib; \\
  export LD_PRELOAD=/usr/lib/qte_fb_shim.so; \\
  export QWS_DISPLAY=LinuxFb:/dev/fb0:0; \\
  export QWS_SIZE=480x640; \\
  /usr/QtPalmtop.rom/bin/qpe -qws > /tmp/qpe-stdout.log 2>/tmp/qpe-stderr.log & \\
  echo QPE_PID:\$!; \\
  sleep 0.5; \\
  ps | grep qpe\\
' 2>&1\r"
expect "# " { }

sleep 2

puts "=== Capturing /proc/maps for QPe processes ==="
send "for pid in \$(pgrep -x qpe 2>/dev/null || ps aux 2>/dev/null | awk '/qpe/&&!/grep/{print \$1}'); do \\
  echo \"=== maps for PID \$pid ===\"; \\
  cat /proc/\$pid/maps 2>/dev/null | head -50; \\
  echo \"=== cmdline ===\"; \\
  cat /proc/\$pid/cmdline 2>/dev/null | tr '\\\\0' ' '; \\
  echo; \\
done 2>&1\r"
expect "# " { }

sleep 1

puts "=== QPe status and logs ==="
send "cat /opt/cacko/tmp/qpe-stdout.log 2>/dev/null | head -30\r"
expect "# " { }
send "cat /opt/cacko/tmp/qpe-stderr.log 2>/dev/null | head -30\r"
expect "# " { }
send "cat /opt/cacko/tmp/qpe-log/qpe-shim.*.log 2>/dev/null | head -50 || echo 'no shim log'\r"
expect "# " { }
send "cat /opt/cacko/tmp/qte_fb_shim.log 2>/dev/null | head -50 || echo 'no shim log'\r"
expect "# " { }

puts "=== Kernel trace messages (QPe) ==="
send "dmesg | grep -E 'qpe|sharp|param|apm|fb' | tail -40\r"
expect "# " { }

puts "=== Waiting for QPe to settle (5s) ==="
sleep 5

puts "=== Second maps capture ==="
send "for pid in \$(pgrep -x qpe 2>/dev/null || ps | awk '/qpe/{print \$1}'); do \\
  echo \"=== MAPS PID \$pid ===\"; \\
  cat /proc/\$pid/maps; \\
  echo; \\
done\r"
expect "# " { }

puts "=== dmesg final ==="
send "dmesg | tail -60\r"
expect "# " { }

puts "=== Screendump via monitor ==="
sleep 2

# Снять скриншот через QEMU monitor socket
send "\r"
expect "# " { }

puts "TAKING SCREENDUMP via monitor..."
# Tcl's 'open' cannot connect to Unix domain sockets — use nc instead.
# bash has already expanded ${MONITOR_SOCK} and ${TIMESTAMP} into the heredoc.
catch {exec sh -c "echo 'screendump /tmp/qpe-screen-${TIMESTAMP}.ppm' | nc -U ${MONITOR_SOCK}"}
after 2000

send "ls -lh /tmp/qpe-screen*.ppm 2>/dev/null || echo 'no screendump'\r"
expect "# " { }

puts "=== Copying logs out ==="
send "cp /opt/cacko/tmp/qpe-stdout.log /tmp/qpe-stdout.log 2>/dev/null; \\
  cp /opt/cacko/tmp/qpe-stderr.log /tmp/qpe-stderr.log 2>/dev/null; \\
  cp /opt/cacko/tmp/qte_fb_shim.log /tmp/qte_fb_shim.log 2>/dev/null; true\r"
expect "# " { }
send "dmesg > /tmp/qpe-dmesg.log\r"
expect "# " { }

puts "=== Session complete. Press Ctrl-A X to exit QEMU ==="
puts "Logs saved to: ${SCRIPT_DIR}/${OUTDIR}/"
interact
EXPECT_EOF

echo ""
echo "=== Постобработка ==="

# Копируем screendump из QEMU (через prlctl или напрямую если локально)
if [[ -f "/tmp/qpe-screen-${TIMESTAMP}.ppm" ]]; then
  cp "/tmp/qpe-screen-${TIMESTAMP}.ppm" "${OUTDIR}/screen.ppm"
  if command -v convert >/dev/null 2>&1; then
    convert "${OUTDIR}/screen.ppm" "${OUTDIR}/screen.png"
    echo "Screenshot: ${OUTDIR}/screen.png"
  else
    echo "Screenshot (PPM): ${OUTDIR}/screen.ppm"
    echo "(Install ImageMagick to convert: brew install imagemagick)"
  fi
fi

echo ""
echo "=== Результаты в ${OUTDIR}/ ==="
ls -lh "${OUTDIR}/"

echo ""
echo "Serial log содержит:"
grep -c "sharp\|qpe\|param\|fb\|segfault\|fault" "${SERIAL_LOG}" 2>/dev/null || true
echo "Ищем ключевые события в логе..."
grep -iE "sharp.param|0xef08|translation fault|qpe.*pid|QPE_PID|maps for PID|shim:" "${SERIAL_LOG}" 2>/dev/null | head -30 || echo "(empty)"
