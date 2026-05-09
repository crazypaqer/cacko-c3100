#!/usr/bin/env bash
set -euo pipefail

HOST="${HOST:-192.168.4.191}"
PORT="${PORT:-2325}"

usage() {
    cat <<'EOF'
Usage:
  HOST=192.168.4.191 ./zaurus-net-update.sh STAGING_DIR

The running KSAFE image listens on TCP/2325 and extracts a gzip tar stream at /.
Its boot partition is mounted at /mnt/boot before extraction.

Examples:
  mkdir -p /tmp/zupd/mnt/boot
  cp codex-builds/boot.cfg /tmp/zupd/mnt/boot/boot.cfg
  cp built-modules/zImage-2.6.32-next /tmp/zupd/mnt/boot/zImage-ksafe
  ./zaurus-net-update.sh /tmp/zupd

Useful target paths inside STAGING_DIR:
  mnt/boot/boot.cfg
  mnt/boot/zImage-ksafe
  mnt/boot/zImage-ksafe-nofb
  lib/modules/2.6.32/...
EOF
}

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
    usage
    exit 0
fi

if [ "$#" -ne 1 ]; then
    usage >&2
    exit 2
fi

STAGING="$1"
if [ ! -d "$STAGING" ]; then
    echo "staging dir not found: $STAGING" >&2
    exit 2
fi

echo "Sending $STAGING to $HOST:$PORT ..."
tar czf - -C "$STAGING" . | nc -w 10 "$HOST" "$PORT"
echo "Sent. Zaurus should print NET_UPDATE_DONE on its console."
