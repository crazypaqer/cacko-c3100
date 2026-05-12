#!/usr/bin/env bash
set -euo pipefail

VM=${VM:-parallels@10.211.55.4}
CHROOT=${CHROOT:-/home/parallels/squeeze-armel}
STAMP=${STAMP:-$(date +%Y%m%d-%H%M%S)}
OUT=${OUT:-codex-builds/opie-logout-applet-$STAMP}
LOG=${LOG:-codex-builds/opie-logout-applet-build-$STAMP.log}

mkdir -p "$OUT"

ssh "$VM" "cat > /tmp/build-opie-logout-applet.sh" <<'REMOTE'
#!/bin/bash
set -e
export LC_ALL=C
export OPIEDIR=/opt/opie-build/opie
export QTDIR=/opt/opie-build/qte-opie
export QPEDIR=$OPIEDIR
export QMAKESPEC=$OPIEDIR/mkspecs/qws/linux-generic-g++
export PATH=$OPIEDIR/qmake:$QTDIR/bin:$PATH
export LD_LIBRARY_PATH=$QTDIR/lib:$OPIEDIR/lib:${LD_LIBRARY_PATH:-}
export CFLAGS_EXTRA="-fpermissive"
export CXXFLAGS_EXTRA="-fpermissive"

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

cd "$OPIEDIR/core/applets/logoutapplet"
qmake -o Makefile *.pro
normalize_makefile
make

OUT=/opt/opie-build/logout-applet-out
rm -rf "$OUT"
mkdir -p "$OUT/plugins/applets" "$OUT/pics/inline"

cp -a "$OPIEDIR/plugins/applets/liblogoutapplet.so.1.0.0" "$OUT/plugins/applets/"
cp -a "$OPIEDIR/pics/inline/logout.png" "$OUT/pics/inline/"
cp -a "$OPIEDIR/pics/inline/exec.png" "$OUT/pics/inline/"

find "$OUT" -maxdepth 4 \( -type f -o -type l \) | sort
REMOTE

ssh "$VM" "chmod 755 /tmp/build-opie-logout-applet.sh && echo 123wert | sudo -S cp /tmp/build-opie-logout-applet.sh '$CHROOT/tmp/build-opie-logout-applet.sh' && echo 123wert | sudo -S chroot '$CHROOT' /tmp/build-opie-logout-applet.sh" 2>&1 | tee "$LOG"

scp -r "$VM:$CHROOT/opt/opie-build/logout-applet-out/." "$OUT/"
find "$OUT" -maxdepth 4 \( -type f -o -type l \) | sort
