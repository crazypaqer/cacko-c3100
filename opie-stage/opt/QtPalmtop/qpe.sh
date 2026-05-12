#!/bin/sh
# qpe.sh - Opie launcher (run inside /opt/opie chroot)
export QTDIR=/opt/QtPalmtop
export OPIEDIR=/opt/QtPalmtop
export QPEDIR=/opt/QtPalmtop
export LD_LIBRARY_PATH=/opt/QtPalmtop/lib:/lib:/usr/lib:$LD_LIBRARY_PATH
export PATH=/opt/QtPalmtop/bin:/bin:/usr/bin:$PATH
export HOME=/home/zaurus
export USER=zaurus
export TZ=Europe/Moscow
export LANG=en_US
export TSLIB_TSDEVICE=/dev/input/event1
export TSLIB_PLUGINDIR=/usr/lib/ts0
export TSLIB_CONFFILE=/etc/ts.conf
export TSLIB_FBDEVICE=/dev/fb0
export TSLIB_CALIBFILE=/etc/pointercal
export QWS_DISPLAY=Transformed:Rot270:Vga:0
export QWS_KEYBOARD=USB:/dev/input/event0
export QWS_SIZE=480x640
# Qt/Embedded 2.3 names its tslib-backed pointer backend "TPanel".
export QWS_MOUSE_PROTO=TPanel
OPIE_VT_FILE=/etc/opie-vt
OPIE_VT_TARGET=${OPIE_VT_TARGET:-1}

if [ -f "$OPIE_VT_FILE" ]; then
    vt_raw="$(tr -cd '0-9' <"$OPIE_VT_FILE" 2>/dev/null || true)"
    if [ -n "$vt_raw" ] && [ "$vt_raw" -ge 1 ] 2>/dev/null; then
        OPIE_VT_TARGET="$vt_raw"
    fi
fi

QPE_ARGS="-nodaemon"
if [ "$OPIE_VT_TARGET" -gt 1 ] 2>/dev/null; then
    QPE_ARGS="$QPE_ARGS -terminal $OPIE_VT_TARGET"
fi

KEEP_CONSOLE=0
[ -f /etc/opie-keep-console ] && KEEP_CONSOLE=1
mkdir -p /tmp /home/zaurus/Settings /home/zaurus/Documents 2>/dev/null
ln -sf /dev/input/event1 /dev/ts 2>/dev/null || true
ln -sf libts-0.0.so.0.1.1 /usr/lib/libts-0.0.so.0 2>/dev/null || true
# The stock Borzoi keymap restores punctuation and Fn-layer console mappings
# that many Opie apps depend on during bring-up.
if command -v loadkeys >/dev/null 2>&1 && [ -f /usr/share/keymaps/zaurus/borzoi.map.gz ]; then
    loadkeys /usr/share/keymaps/zaurus/borzoi.map.gz >/dev/null 2>&1 || true
fi
# Console hand-off is normally handled by qpe-launch-host during Opie start/stop.
# Keep the old direct-run fallback only for cases where qpe.sh is started by hand.
if [ "${OPIE_CONSOLE_MANAGED:-0}" != "1" ]; then
    echo "1 4 1 7" >/proc/sys/kernel/printk 2>/dev/null || true
    dmesg -n 1 2>/dev/null || true
    if [ "$KEEP_CONSOLE" != "1" ] && [ "$OPIE_VT_TARGET" -le 1 ] 2>/dev/null; then
        echo 0 >/sys/class/vtconsole/vtcon1/bind 2>/dev/null || true
        clear >/dev/tty1 2>/dev/null || true
        printf '\033[?25l' >/dev/tty1 2>/dev/null || true
        setterm -cursor off >/dev/tty1 2>/dev/null || true
        dd if=/dev/zero of=/dev/fb0 bs=4096 count=320 >/dev/null 2>&1 || true
    fi
fi
cd /home/zaurus 2>/dev/null || cd /
exec /opt/QtPalmtop/bin/qpe $QPE_ARGS "$@"
