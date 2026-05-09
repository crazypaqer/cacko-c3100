#!/bin/sh
# debug-qpe.sh — запуск QPe под strace для диагностики ioctl ABI mismatch.
#
# Положить в /usr/local/bin/debug-qpe.sh на Zaurus.
# Использование (на Z, ВНЕ chroot, но управляющий chroot'ом):
#   /usr/local/bin/debug-qpe.sh            # все syscall'ы → /tmp/qpe-strace.log
#   /usr/local/bin/debug-qpe.sh ioctl      # только ioctl
#   /usr/local/bin/debug-qpe.sh fb         # только framebuffer ioctl
#
# strace должен быть в /usr/local/bin/strace (или /usr/bin/strace).

set -eu

STRACE=/usr/local/bin/strace
[ -x "$STRACE" ] || STRACE=/usr/bin/strace
[ -x "$STRACE" ] || { echo "strace not found"; exit 1; }

LOG=/tmp/qpe-strace-$(date +%H%M%S).log
FILTER="${1:-all}"

case "$FILTER" in
    all)    EXPR="" ;;
    ioctl)  EXPR="-e trace=ioctl" ;;
    fb)     EXPR="-e trace=ioctl,open,openat -e signal=none" ;;
    syscall) EXPR="-e trace=!none" ;;
    *)      EXPR="-e trace=$FILTER" ;;
esac

echo "Logging to: $LOG"
echo "Filter:     $EXPR"
echo "Use:        tail -f $LOG"
echo

# strace runs in Debian armel main rootfs (его glibc 2.11+),
# но execve через chroot переключает дочерний процесс в Cacko.
# strace в режиме -f следует за fork+exec, перехватывает syscalls
# обеих сторон chroot барьера.

exec "$STRACE" -f -tt -ttt -s 256 -o "$LOG" $EXPR \
    chroot /opt/cacko /usr/local/bin/run-qpe.sh
