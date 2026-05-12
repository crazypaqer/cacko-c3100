#!/usr/bin/env bash
set -euo pipefail

ROOT=${ROOT:-/Users/ivangirya/Downloads/cacko-c3100}
VM=${VM:-parallels@10.211.55.4}
CHROOT=${CHROOT:-/home/parallels/squeeze-armel}
STAMP=${STAMP:-$(date +%Y%m%d-%H%M%S)}
OUT=${OUT:-codex-builds/opie-power-applets-$STAMP}
LOG=${LOG:-codex-builds/opie-power-applets-build-$STAMP.log}

mkdir -p "$OUT"

scp -r "$ROOT/custom-opie-applets" "$VM:/tmp/custom-opie-applets-$STAMP"

ssh "$VM" "cat > /tmp/build-custom-power-applets.sh" <<REMOTE
#!/bin/bash
set -e
export LC_ALL=C
export OPIEDIR=/opt/opie-build/opie
export QTDIR=/opt/opie-build/qte-opie
export QPEDIR=\$OPIEDIR
export QMAKESPEC=\$OPIEDIR/mkspecs/qws/linux-generic-g++
export PATH=\$OPIEDIR/qmake:\$QTDIR/bin:\$PATH
export LD_LIBRARY_PATH=\$QTDIR/lib:\$OPIEDIR/lib:\${LD_LIBRARY_PATH:-}
export CFLAGS_EXTRA="-fpermissive"
export CXXFLAGS_EXTRA="-fpermissive"

normalize_makefile() {
    [ -f Makefile ] || return 0
    sed -i \
        -e 's@\\.moc/\$(PLATFORM)/@.moc/@g' \
        -e 's@\\.obj/\$(PLATFORM)/@.obj/@g' \
        -e 's@\\.moc//@.moc/@g' \
        -e 's@\\.obj//@.obj/@g' \
        Makefile
    mkdir -p .moc .obj opieobj
}

build_one() {
    local dir="\$1"
    cd "\$dir"
    qmake -o Makefile *.pro
    normalize_makefile
    make
}

build_one /tmp/custom-opie-applets-$STAMP/rebootapplet
build_one /tmp/custom-opie-applets-$STAMP/shutdownapplet
build_one \$OPIEDIR/core/applets/suspendapplet

OUT=/opt/opie-build/custom-power-applets-out
rm -rf "\$OUT"
mkdir -p "\$OUT/plugins/applets" "\$OUT/pics"

cp -a "\$OPIEDIR/plugins/applets/librebootapplet.so.1.0.0" "\$OUT/plugins/applets/"
cp -a "\$OPIEDIR/plugins/applets/libshutdownapplet.so.1.0.0" "\$OUT/plugins/applets/"
cp -a "\$OPIEDIR/plugins/applets/libsuspendapplet.so.1.0.0" "\$OUT/plugins/applets/"
find "\$OUT" -maxdepth 4 \( -type f -o -type l \) | sort
REMOTE

ssh "$VM" "chmod 755 /tmp/build-custom-power-applets.sh && echo 123wert | sudo -S cp /tmp/build-custom-power-applets.sh '$CHROOT/tmp/build-custom-power-applets.sh' && echo 123wert | sudo -S cp -a /tmp/custom-opie-applets-$STAMP '$CHROOT/tmp/custom-opie-applets-$STAMP' && echo 123wert | sudo -S chroot '$CHROOT' /tmp/build-custom-power-applets.sh" 2>&1 | tee "$LOG"

scp -r "$VM:$CHROOT/opt/opie-build/custom-power-applets-out/." "$OUT/"
cp -a "$ROOT/QtPalmtop/bin/rebootconfirm" "$OUT/rebootconfirm"
find "$OUT" -maxdepth 4 \( -type f -o -type l \) | sort
