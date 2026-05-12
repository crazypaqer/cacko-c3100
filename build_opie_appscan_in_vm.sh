#!/usr/bin/env bash
set -euo pipefail

VM=${VM:-parallels@10.211.55.4}
CHROOT=${CHROOT:-/home/parallels/squeeze-armel}
ROOT=${ROOT:-/media/psf/zaurus}
OUT=${OUT:-codex-builds/opie-appscan}

mkdir -p "$OUT"

scp tools/opie-appscan/opie-appscan.cpp "$VM:/tmp/opie-appscan.cpp" >/dev/null

ssh "$VM" "cat > /tmp/build-opie-appscan.sh" <<'REMOTE'
#!/bin/bash
set -e
export LC_ALL=C
export OPIEDIR=/opt/opie-build/opie
export QTDIR=/opt/opie-build/qte-opie
export QPEDIR=$OPIEDIR
export PATH=$OPIEDIR/qmake:$QTDIR/bin:$PATH
export LD_LIBRARY_PATH=$QTDIR/lib:$OPIEDIR/lib:${LD_LIBRARY_PATH:-}

mkdir -p /opt/opie-build/debug-tools
cp /tmp/opie-appscan.cpp /opt/opie-build/debug-tools/opie-appscan.cpp

g++ -pipe -fpermissive -DQWS -fno-exceptions -fno-rtti -O2 \
    -I$OPIEDIR/include \
    -I$QTDIR/include \
    -L$OPIEDIR/lib \
    -L$QTDIR/lib \
    /opt/opie-build/debug-tools/opie-appscan.cpp \
    -o /opt/opie-build/debug-tools/opie-appscan \
    -Wl,--allow-shlib-undefined \
    -lqpe -lopiecore2 -lqte

ls -l /opt/opie-build/debug-tools/opie-appscan
REMOTE

ssh "$VM" "chmod 755 /tmp/build-opie-appscan.sh && echo 123wert | sudo -S cp /tmp/opie-appscan.cpp '$CHROOT/tmp/opie-appscan.cpp' && echo 123wert | sudo -S cp /tmp/build-opie-appscan.sh '$CHROOT/tmp/build-opie-appscan.sh' && echo 123wert | sudo -S chroot '$CHROOT' /tmp/build-opie-appscan.sh"
scp "$VM:$CHROOT/opt/opie-build/debug-tools/opie-appscan" "$OUT/"
ls -l "$OUT/opie-appscan"
