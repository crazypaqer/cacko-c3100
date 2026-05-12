#!/bin/sh
# Build the custom tslib raw module for ADS7846 on the Zaurus 2.6.32 kernel.

set -eu

VM_HOST="${VM_HOST:-parallels@10.211.55.4}"

ssh "$VM_HOST" 'bash -s' <<'EOF'
set -euo pipefail

ROOT=/media/psf/zaurus
OUT=$ROOT/codex-builds/tslib-ads7846
LIBS=$ROOT/codex-builds/qte-tslib/lib
SRC=$ROOT/tools/tslib-ads7846/ads7846-raw.c
TMP=$ROOT/.codex-tmp/ads7846-build-tmp

mkdir -p "$OUT" "$TMP"
export TMPDIR="$TMP"
ln -sf "$ROOT/opie-stage/lib/libc.so.6" "$LIBS/libc.so.6"
ln -sf "$ROOT/opie-stage/lib/libgcc_s.so.1" "$LIBS/libgcc_s.so.1"

arm-linux-gnueabi-gcc \
    -fPIC -shared -O2 -Wall -Wextra \
    -I$ROOT/tmp/tslib-src/src \
    -Wl,-soname,ads7846.so \
    -nodefaultlibs \
    -L$LIBS -Wl,-rpath-link,$LIBS \
    -o "$OUT/ads7846.so" "$SRC" \
    -l:libgcc_s.so.1 -l:libc.so.6

arm-linux-gnueabi-readelf -d "$OUT/ads7846.so" > "$OUT/ads7846.so.dynamic.txt"
arm-linux-gnueabi-nm -D "$OUT/ads7846.so" > "$OUT/ads7846.so.symbols.txt"
arm-linux-gnueabi-readelf --version-info "$OUT/ads7846.so" > "$OUT/ads7846.so.versions.txt"
file "$OUT/ads7846.so"
EOF

ls -lh codex-builds/tslib-ads7846/ads7846.so
