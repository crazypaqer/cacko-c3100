#!/usr/bin/env bash
set -euo pipefail

ROOT=${ROOT:-/Users/ivangirya/Downloads/cacko-c3100}
STAGE=${STAGE:-$ROOT/opie-stage/opt/QtPalmtop}
ROOTFS=${ROOTFS:-$ROOT/c8x0-rootfs.public.1.23/base}
OPIE=${OPIE:-$ROOT/opie-build/opie}

install -d \
    "$STAGE/bin" \
    "$STAGE/apps/Settings" \
    "$STAGE/apps/Opie-SH" \
    "$STAGE/compat/qtopia1/lib" \
    "$STAGE/compat/qtopia1/bin" \
    "$STAGE/pics" \
    "$STAGE/pics/logo" \
    "$STAGE/pics/konsole" \
    "$STAGE/pics/sysinfo" \
    "$STAGE/pics/opie-sh-scripts" \
    "$STAGE/share/config"

cp -f "$ROOTFS/root_jffs2/lib/ld-linux.so.2" "$STAGE/compat/qtopia1/lib/ld-linux.so.2"
cp -f "$ROOTFS/root_jffs2/lib/ld-2.2.2.so" "$STAGE/compat/qtopia1/lib/ld-2.2.2.so"
cp -f "$ROOTFS/root_jffs2/lib/libc.so.6" "$STAGE/compat/qtopia1/lib/libc.so.6"
cp -f "$ROOTFS/root_jffs2/lib/libc-2.2.2.so" "$STAGE/compat/qtopia1/lib/libc-2.2.2.so"
cp -f "$ROOTFS/root_jffs2/lib/libm.so.6" "$STAGE/compat/qtopia1/lib/libm.so.6"
cp -f "$ROOTFS/root_jffs2/lib/libm-2.2.2.so" "$STAGE/compat/qtopia1/lib/libm-2.2.2.so"
cp -f "$ROOTFS/root_cramfs/usr/QtPalmtop.rom/lib/libjpeg.so.62" "$STAGE/compat/qtopia1/lib/libjpeg.so.62"
cp -f "$ROOTFS/root_cramfs/usr/QtPalmtop.rom/bin/qcop" "$STAGE/compat/qtopia1/bin/qcop.bin"
cp -f "$ROOTFS/root_cramfs/usr/QtPalmtop.rom/bin/sysinfo" "$STAGE/compat/qtopia1/bin/sysinfo.bin"

cat > "$STAGE/bin/qcop" <<'EOF'
#!/bin/sh
BASE=/opt/QtPalmtop/compat/qtopia1
exec "$BASE/lib/ld-linux.so.2" \
    --library-path "$BASE/lib:/opt/QtPalmtop/lib:/usr/lib:/lib" \
    "$BASE/bin/qcop.bin" "$@"
EOF

cat > "$STAGE/bin/sysinfo" <<'EOF'
#!/bin/sh
BASE=/opt/QtPalmtop/compat/qtopia1
exec "$BASE/lib/ld-linux.so.2" \
    --library-path "$BASE/lib:/opt/QtPalmtop/lib:/usr/lib:/lib" \
    "$BASE/bin/sysinfo.bin" "$@"
EOF

cp -f "$ROOTFS/home/QtPalmtop/apps/Settings/sysinfo.desktop" \
    "$STAGE/apps/Settings/sysinfo.desktop"
cp -f "$ROOTFS/root_cramfs/usr/QtPalmtop.rom/pics144/SystemInfo.png" \
    "$STAGE/pics/SystemInfo.png"
cp -f "$ROOTFS/root_cramfs/usr/QtPalmtop.rom/pics144/SystemInfo.png" \
    "$STAGE/pics/system_icon.png"
cp -f "$ROOTFS/root_cramfs/usr/QtPalmtop.rom/pics144/SettingsIcon.png" \
    "$STAGE/pics/SettingsIcon.png"
cp -f "$ROOTFS/root_cramfs/usr/QtPalmtop.rom/pics144/qpe-logo.png" \
    "$STAGE/pics/logo/opielogo.png"
cp -f "$ROOTFS/root_cramfs/usr/QtPalmtop.rom/pics144/tux-logo.png" \
    "$STAGE/pics/logo/tux-logo.png"
cp -f "$ROOTFS/root_cramfs/usr/QtPalmtop.rom/pics144/sysinfo/"* \
    "$STAGE/pics/sysinfo/"
cp -f "$ROOTFS/root_cramfs/usr/QtPalmtop.rom/pics144/konsole/Terminal.png" \
    "$STAGE/pics/konsole/Terminal.png"
cp -f "$OPIE/pics/BigBusy.png" "$STAGE/pics/BigBusy.png"
cp -f "$OPIE/pics/UnknownDocument.png" "$STAGE/pics/UnknownDocument.png"
cp -f "$OPIE/pics/opie-sh/opie-sh.png" "$STAGE/pics/opie-sh.png"

for name in \
    diskfree \
    filesystem_mounter \
    hostlist \
    killproc \
    launcher_refresh \
    logviewer \
    opie-sh-wavelanchooser \
    service_manager
do
    cp -f "$OPIE/noncore/tools/opie-sh/scripts/$name.sh" "$STAGE/bin/$name.sh"
    cp -f "$OPIE/apps/Opie-SH/$name.desktop" "$STAGE/apps/Opie-SH/$name.desktop"
done

for icon in \
    diskfree \
    fsmounter \
    hostlist \
    killproc \
    launcher_refresh \
    logviewer \
    qtwavelan \
    service_manager
do
    cp -f "$OPIE/pics/opie-sh-scripts/$icon.png" "$STAGE/pics/opie-sh-scripts/$icon.png"
done

cp -f "$OPIE/share/config/hostlist.cfg" "$STAGE/share/config/hostlist.cfg"

chmod 755 \
    "$STAGE/bin/qcop" \
    "$STAGE/bin/sysinfo" \
    "$STAGE/compat/qtopia1/lib/ld-linux.so.2" \
    "$STAGE/compat/qtopia1/lib/ld-2.2.2.so" \
    "$STAGE/compat/qtopia1/bin/qcop.bin" \
    "$STAGE/compat/qtopia1/bin/sysinfo.bin" \
    "$STAGE/bin/"*.sh

echo "Staged system utilities into $STAGE"
