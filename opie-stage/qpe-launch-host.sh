#!/bin/sh
# Start Opie/QPE from either the old chroot layout or the direct rootfs layout.

PATH=/sbin:/bin:/usr/sbin:/usr/bin:/usr/local/sbin:/usr/local/bin
export PATH

TTY1_GETTY_PIDFILE=/var/run/opie-tty1-getty.pid
HOST_PIDFILE=/var/run/opie-launch-host.pid
RESTART_FLAG=/var/run/opie-restarting
OPIE_VT_FILE=/etc/opie-vt
OPIE_VT_TARGET=1

if [ -f "$OPIE_VT_FILE" ]; then
    vt_raw="$(tr -cd '0-9' <"$OPIE_VT_FILE" 2>/dev/null || true)"
    if [ -n "$vt_raw" ] && [ "$vt_raw" -ge 1 ] 2>/dev/null; then
        OPIE_VT_TARGET="$vt_raw"
    fi
fi

cleanup_host_pidfile() {
    if [ -f "$HOST_PIDFILE" ] && [ "$(cat "$HOST_PIDFILE" 2>/dev/null || true)" = "$$" ]; then
        rm -f "$HOST_PIDFILE"
    fi
}

trap cleanup_host_pidfile EXIT INT TERM
echo $$ >"$HOST_PIDFILE"

kill_tty1_getty() {
    if [ -f "$TTY1_GETTY_PIDFILE" ]; then
        pid="$(cat "$TTY1_GETTY_PIDFILE" 2>/dev/null || true)"
        [ -n "$pid" ] && kill "$pid" 2>/dev/null || true
        rm -f "$TTY1_GETTY_PIDFILE"
    fi
}

restore_console() {
    echo 7 >/proc/sys/kernel/printk 2>/dev/null || true
    dmesg -n 7 2>/dev/null || true
    if [ "$OPIE_VT_TARGET" -le 1 ] 2>/dev/null; then
        echo 1 >/sys/class/vtconsole/vtcon1/bind 2>/dev/null || true
    fi
    if [ "$OPIE_VT_TARGET" -gt 1 ] 2>/dev/null; then
        chvt 1 >/dev/null 2>&1 || true
    fi
    printf '\033c\033[?25h' >/dev/tty1 2>/dev/null || true
    clear >/dev/tty1 2>/dev/null || true
    setterm -cursor on >/dev/tty1 2>/dev/null || true
    setterm -blank 10 -powersave off -powerdown 0 >/dev/tty1 2>/dev/null || true
}

start_tty1_getty() {
    kill_tty1_getty
    if [ -x /sbin/getty ]; then
        setsid /sbin/getty 38400 tty1 >/dev/null 2>&1 &
        echo $! >"$TTY1_GETTY_PIDFILE"
    fi
}

restart_requested() {
    [ -f "$RESTART_FLAG" ]
}

qpe_pids="$(pidof qpe 2>/dev/null || true)"
if [ -n "$qpe_pids" ]; then
    kill $qpe_pids 2>/dev/null || true
    sleep 2
    qpe_pids="$(pidof qpe 2>/dev/null || true)"
    [ -n "$qpe_pids" ] && kill -9 $qpe_pids 2>/dev/null || true
fi

rm -rf /tmp/qtembedded-0 /tmp/.qt* 2>/dev/null || true
ln -sf /dev/input/event1 /dev/ts 2>/dev/null || true
kill_tty1_getty

echo "1 4 1 7" >/proc/sys/kernel/printk 2>/dev/null || true
dmesg -n 1 2>/dev/null || true
if [ "$OPIE_VT_TARGET" -le 1 ] 2>/dev/null; then
    echo 0 >/sys/class/vtconsole/vtcon1/bind 2>/dev/null || true
    clear >/dev/tty1 2>/dev/null || true
    printf '\033[?25l' >/dev/tty1 2>/dev/null || true
    setterm -cursor off >/dev/tty1 2>/dev/null || true
    setterm -blank 0 -powersave off -powerdown 0 >/dev/tty1 2>/dev/null || true
    dd if=/dev/zero of=/dev/fb0 bs=4096 count=320 >/dev/null 2>&1 || true
fi
export OPIE_CONSOLE_MANAGED=1
export OPIE_VT_TARGET
rm -f "$RESTART_FLAG"

if [ -x /opt/opie/opt/QtPalmtop/bin/qpe ]; then
    OPIE_ROOT=/opt/opie
    for d in /dev /proc /sys /tmp; do
        mkdir -p "$OPIE_ROOT$d" 2>/dev/null || true
        mountpoint -q "$OPIE_ROOT$d" 2>/dev/null || mount --bind "$d" "$OPIE_ROOT$d" 2>/dev/null || true
    done
    chroot "$OPIE_ROOT" /bin/sh /opt/QtPalmtop/qpe.sh "$@" >>/var/log/opie-qpe.log 2>&1
    rc=$?
    if restart_requested; then
        exit $rc
    fi
    restore_console
    echo "[opie] Opie exited with status $rc. Restoring tty1 login..." >/dev/tty1 2>/dev/null || true
    start_tty1_getty
    exit $rc
fi

if [ -x /opt/QtPalmtop/bin/qpe ]; then
    /bin/sh /opt/QtPalmtop/qpe.sh "$@" >>/var/log/opie-qpe.log 2>&1
    rc=$?
    if restart_requested; then
        exit $rc
    fi
    restore_console
    echo "[opie] Opie exited with status $rc. Restoring tty1 login..." >/dev/tty1 2>/dev/null || true
    start_tty1_getty
    exit $rc
fi

echo "qpe not found in /opt/opie or /opt/QtPalmtop"
exit 1
