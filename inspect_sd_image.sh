#!/bin/bash
set -euo pipefail

IMG="${1:?usage: inspect_sd_image.sh /path/to/image}"
WORK1=/mnt/sdimg1
WORK2=/mnt/sdimg2

export PATH=/usr/sbin:/sbin:/usr/bin:/bin

mkdir -p "$WORK1" "$WORK2"
cleanup() {
    mountpoint -q "$WORK1" && umount "$WORK1" || true
    mountpoint -q "$WORK2" && umount "$WORK2" || true
    if [ -n "${LOOP:-}" ]; then
        losetup -d "$LOOP" || true
    fi
}
trap cleanup EXIT

losetup -fP "$IMG"
LOOP="$(losetup -a | grep "$IMG" | tail -n1 | cut -d: -f1)"
echo "LOOP=$LOOP"
blkid "${LOOP}p1" "${LOOP}p2" || true

mount "${LOOP}p1" "$WORK1"
mount "${LOOP}p2" "$WORK2"

echo "--- P1 files ---"
find "$WORK1" -maxdepth 3 -type f | sort

if [ -f "$WORK1/boot/boot.cfg" ]; then
    echo "--- boot.cfg ---"
    sed -n '1,220p' "$WORK1/boot/boot.cfg"
fi

echo "--- P2 top ---"
find "$WORK2" -maxdepth 2 -type f | sort | sed -n '1,160p'
