#!/usr/bin/env bash
set -euo pipefail

ROOT=${ROOT:-/Users/ivangirya/Downloads/cacko-c3100}
VM=${VM:-parallels@10.211.55.4}
SYSROOT=${SYSROOT:-/home/parallels/squeeze-armel}
OUTDIR=${OUTDIR:-$ROOT/codex-builds/vtmodectl}
SRC=${SRC:-$ROOT/custom-tools/vtmodectl.c}
OVERLAY_BIN=${OVERLAY_BIN:-$ROOT/tools/rootfs-overlays/opie-experimental/usr/local/sbin/vtmodectl}

mkdir -p "$OUTDIR" "$(dirname "$OVERLAY_BIN")"

scp "$SRC" "$VM:/tmp/vtmodectl.c"

ssh "$VM" "cat > /tmp/build-vtmodectl.sh" <<'REMOTE'
#!/bin/bash
set -euo pipefail

SYSROOT="$1"
OUT="$2"

arm-linux-gnueabi-gcc \
  --sysroot="$SYSROOT" \
  -Os -fno-pie -no-pie \
  -Wl,--dynamic-linker=/lib/ld-linux.so.3 \
  -Wl,-rpath-link,"$SYSROOT/lib" \
  -Wl,-rpath-link,"$SYSROOT/usr/lib" \
  -o "$OUT" /tmp/vtmodectl.c

file "$OUT"
REMOTE

ssh "$VM" "chmod 755 /tmp/build-vtmodectl.sh && /tmp/build-vtmodectl.sh '$SYSROOT' /tmp/vtmodectl"
scp "$VM:/tmp/vtmodectl" "$OUTDIR/vtmodectl"
cp -f "$OUTDIR/vtmodectl" "$OVERLAY_BIN"
chmod 755 "$OUTDIR/vtmodectl" "$OVERLAY_BIN"

file "$OUTDIR/vtmodectl"
ls -lh "$OUTDIR/vtmodectl" "$OVERLAY_BIN"
