#!/usr/bin/env bash
set -euo pipefail

VM=${VM:-parallels@10.211.55.4}
CHROOT=${CHROOT:-/home/parallels/squeeze-armel}
STAMP=${STAMP:-$(date +%Y%m%d-%H%M%S)}
OUT=${OUT:-codex-builds/opie-system-tools-$STAMP}
LOG=${LOG:-codex-builds/opie-system-tools-build-$STAMP.log}

mkdir -p "$OUT"

ssh "$VM" "cat > /tmp/build-opie-system-tools.sh" <<'REMOTE'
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

normalize_makefile() {
    [ -f Makefile ] || return 0
    sed -i \
        -e 's@\.moc/$(PLATFORM)/@.moc/@g' \
        -e 's@\.obj/$(PLATFORM)/@.obj/@g' \
        -e 's@\.moc//@.moc/@g' \
        -e 's@\.obj//@.obj/@g' \
        Makefile
    mkdir -p .moc .obj
}

build_dir() {
    d="$1"
    echo "==== BUILD $d ===="
    cd "$OPIEDIR/$d"
    qmake -o Makefile *.pro
    normalize_makefile
    make
}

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
[ -e /opt/opie-build/stage-libs/libts-0.0.so.0.1.1 ] && ln -sf libts-0.0.so.0.1.1 /opt/opie-build/stage-libs/libts-0.0.so.0
[ -e /opt/opie-build/stage-libs/libts-0.0.so.0 ] && ln -sf libts-0.0.so.0 /opt/opie-build/stage-libs/libts.so
[ -e /opt/opie-build/stage-libs/libts-0.0.so.0 ] && ln -sf libts-0.0.so.0 /opt/opie-build/stage-libs/libts.so.0
[ -e /opt/opie-build/stage-libs/libasound.so.2 ] && ln -sf libasound.so.2 /opt/opie-build/stage-libs/libasound.so

build_dir core/apps/qcop
build_dir noncore/settings/sysinfo

OUT=/opt/opie-build/system-tools-out
rm -rf "$OUT"
mkdir -p "$OUT/bin" "$OUT/apps/Applications" "$OUT/pics/sysinfo"

cp -a "$OPIEDIR/bin/qcop" "$OUT/bin/qcop"
cp -a "$OPIEDIR/noncore/settings/sysinfo/sysinfo" "$OUT/bin/sysinfo"
cp -a "$OPIEDIR/apps/Applications/sysinfo.desktop" "$OUT/apps/Applications/sysinfo.desktop"
cp -a "$OPIEDIR/pics/sysinfo/." "$OUT/pics/sysinfo/"

find "$OUT" -maxdepth 4 -type f | sort
REMOTE

ssh "$VM" "chmod 755 /tmp/build-opie-system-tools.sh && echo 123wert | sudo -S cp /tmp/build-opie-system-tools.sh '$CHROOT/tmp/build-opie-system-tools.sh' && echo 123wert | sudo -S mkdir -p '$CHROOT/opt/opie-build/opie-stage/usr/lib' && echo 123wert | sudo -S cp -a /media/psf/zaurus/opie-stage/usr/lib/libts* /media/psf/zaurus/opie-stage/usr/lib/libasound.so.2 /media/psf/zaurus/opie-stage/usr/lib/libasound.so.2.0.0 '$CHROOT/opt/opie-build/opie-stage/usr/lib/' 2>/dev/null || true && echo 123wert | sudo -S chroot '$CHROOT' /tmp/build-opie-system-tools.sh" 2>&1 | tee "$LOG"

scp -r "$VM:$CHROOT/opt/opie-build/system-tools-out/." "$OUT/"
find "$OUT" -maxdepth 4 -type f | sort
