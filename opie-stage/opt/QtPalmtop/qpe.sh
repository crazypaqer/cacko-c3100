#!/bin/sh
# qpe.sh - Opie launcher (run inside /opt/opie chroot)
export QTDIR=/opt/QtPalmtop
export QPEDIR=/opt/QtPalmtop
export LD_LIBRARY_PATH=/opt/QtPalmtop/lib:/lib:/usr/lib:$LD_LIBRARY_PATH
export PATH=/opt/QtPalmtop/bin:/bin:/usr/bin:$PATH
export HOME=/home/zaurus
export USER=zaurus
export QWS_DISPLAY=Transformed:Rot270:Vga:0
export QWS_KEYBOARD=USB:/dev/input/keyboard
export QWS_SIZE=480x640
export QWS_MOUSE_PROTO=Tslib:/dev/input/event0
mkdir -p /tmp /home/zaurus/Settings /home/zaurus/Documents 2>/dev/null
cd /home/zaurus 2>/dev/null || cd /
exec /opt/QtPalmtop/bin/qpe "$@"
