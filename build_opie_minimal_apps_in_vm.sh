#!/usr/bin/env bash
set -euo pipefail

VM=${VM:-parallels@10.211.55.4}
CHROOT=${CHROOT:-/home/parallels/squeeze-armel}
ROOT=${ROOT:-/media/psf/zaurus}

ssh "$VM" "cat > /tmp/build-opie-minimal-apps.sh" <<'REMOTE'
#!/bin/bash
set -e
export LC_ALL=C
export OPIEDIR=/opt/opie-build/opie
export QTDIR=/opt/opie-build/qte-opie
export QPEDIR=$OPIEDIR
export QMAKESPEC=$OPIEDIR/mkspecs/qws/linux-generic-g++
export PATH=$OPIEDIR/qmake:$QTDIR/bin:$PATH
export LD_LIBRARY_PATH=$QTDIR/lib:$OPIEDIR/lib:/opt/opie-build/stage-libs:${LD_LIBRARY_PATH:-}
export CFLAGS_EXTRA="-fpermissive"
export CXXFLAGS_EXTRA="-fpermissive"
export LIBS_EXTRA="-Wl,--allow-shlib-undefined -L/opt/opie-build/stage-libs -lts -lasound"

mkdir -p /opt/opie-build/stage-libs
for lib in \
    /opt/opie-build/opie-stage/usr/lib/libts-0.0.so.0 \
    /opt/opie-build/opie-stage/usr/lib/libts.so \
    /opt/opie-build/opie-stage/usr/lib/libts.so.0 \
    /opt/opie-build/opie-stage/usr/lib/libts-0.0.so.0.1.1 \
    /opt/opie-build/opie-stage/usr/lib/libasound.so.2 \
    /opt/opie-build/opie-stage/usr/lib/libasound.so.2.0.0
do
    [ -e "$lib" ] && ln -sf "$lib" /opt/opie-build/stage-libs/$(basename "$lib")
done
[ -e /opt/opie-build/stage-libs/libts-0.0.so.0 ] && ln -sf libts-0.0.so.0 /opt/opie-build/stage-libs/libts.so
[ -e /opt/opie-build/stage-libs/libts-0.0.so.0.1.1 ] && ln -sf libts-0.0.so.0.1.1 /opt/opie-build/stage-libs/libts-0.0.so.0
[ -e /opt/opie-build/stage-libs/libts-0.0.so.0 ] && ln -sf libts-0.0.so.0 /opt/opie-build/stage-libs/libts.so
[ -e /opt/opie-build/stage-libs/libts-0.0.so.0 ] && ln -sf libts-0.0.so.0 /opt/opie-build/stage-libs/libts.so.0
[ -e /opt/opie-build/stage-libs/libasound.so.2 ] && ln -sf libasound.so.2 /opt/opie-build/stage-libs/libasound.so

dirs="
core/apps/calibrate
noncore/tools/calculator
core/apps/textedit
noncore/tools/clock
noncore/settings/sysinfo
core/pim/addressbook
core/pim/datebook
core/pim/todo
"

cd "$OPIEDIR"
for d in $dirs; do
    echo "==== BUILD $d ===="
    cd "$OPIEDIR/$d"
    qmake -o Makefile *.pro
    # Older qmake emits .moc/$(PLATFORM)/ paths, but PLATFORM is empty in this
    # chroot build. Normalize generated paths so moc/uic outputs are found.
    sed -i \
        -e 's@\.moc/$(PLATFORM)/@.moc/@g' \
        -e 's@\.obj/$(PLATFORM)/@.obj/@g' \
        -e 's@\.moc//@.moc/@g' \
        -e 's@\.obj//@.obj/@g' \
        Makefile
    mkdir -p .moc .obj
    if ! make; then
        echo "WARN: build failed for $d; continuing" >&2
    fi
done

echo "==== BIN ===="
ls -l \
    "$OPIEDIR/bin/calibrate" \
    "$OPIEDIR/bin/calculator" \
    "$OPIEDIR/bin/textedit" \
    "$OPIEDIR/bin/clock" \
    "$OPIEDIR/bin/sysinfo" \
    "$OPIEDIR/bin/addressbook" \
    "$OPIEDIR/bin/datebook" \
    "$OPIEDIR/bin/todolist" 2>/dev/null || true

mkdir -p "$OPIEDIR/../../minimal-apps-out/bin"
for bin in calibrate calculator textedit clock sysinfo addressbook datebook todolist todo; do
    for path in \
        "$OPIEDIR/bin/$bin" \
        "$OPIEDIR"/core/apps/*/"$bin" \
        "$OPIEDIR"/noncore/tools/*/"$bin" \
        "$OPIEDIR"/noncore/settings/*/"$bin" \
        "$OPIEDIR"/core/pim/*/"$bin"
    do
        [ -x "$path" ] || continue
        cp -a "$path" "$OPIEDIR/../../minimal-apps-out/bin/"
        echo "saved $path"
        break
    done
done
find "$OPIEDIR/../../minimal-apps-out/bin" -maxdepth 1 -type f -perm -111 -print | sort
REMOTE

ssh "$VM" "chmod 755 /tmp/build-opie-minimal-apps.sh && echo 123wert | sudo -S cp /tmp/build-opie-minimal-apps.sh '$CHROOT/tmp/build-opie-minimal-apps.sh' && echo 123wert | sudo -S mkdir -p '$CHROOT/opt/opie-build/opie-stage/usr/lib' && echo 123wert | sudo -S cp -a '$ROOT'/opie-stage/usr/lib/libts* '$ROOT'/opie-stage/usr/lib/libasound.so.2 '$ROOT'/opie-stage/usr/lib/libasound.so.2.0.0 '$CHROOT/opt/opie-build/opie-stage/usr/lib/' 2>/dev/null || true && echo 123wert | sudo -S chroot '$CHROOT' /tmp/build-opie-minimal-apps.sh"
