#!/bin/sh
# Run from Cacko host: chroot into /opt/opie and start Opie qpe
OPIE_ROOT=/opt/opie
[ -x "$OPIE_ROOT/opt/QtPalmtop/bin/qpe" ] || { echo "qpe not found in $OPIE_ROOT"; exit 1; }
# Stop existing QPe if running
if pidof qpe >/dev/null 2>&1; then
    /home/QtPalmtop/etc/init.d/qpe stop 2>/dev/null
    sleep 2
    pidof qpe >/dev/null 2>&1 && killall -9 qpe 2>/dev/null
fi
# Bind-mount runtime fs into chroot
for d in /dev /proc /sys /tmp; do
    mountpoint -q "$OPIE_ROOT$d" 2>/dev/null || mount --bind "$d" "$OPIE_ROOT$d"
done
# Launch
chroot "$OPIE_ROOT" /bin/sh /opt/QtPalmtop/qpe.sh "$@"
