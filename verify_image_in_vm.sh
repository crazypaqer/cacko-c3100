#!/bin/bash
set -euo pipefail

if [ $# -ne 1 ]; then
    echo "usage: $0 /media/psf/zaurus/codex-builds/image.img.gz" >&2
    exit 1
fi

IMG_GZ=$1
WORK=/tmp/zaurus-img-verify
LOOPDEV=

cleanup() {
    set +e
    mountpoint -q "$WORK/m1" && umount "$WORK/m1"
    mountpoint -q "$WORK/m2" && umount "$WORK/m2"
    [ -n "${LOOPDEV:-}" ] && /usr/sbin/losetup -d "$LOOPDEV"
    rm -rf "$WORK"
}
trap cleanup EXIT

rm -rf "$WORK"
mkdir -p "$WORK/m1" "$WORK/m2"
gzip -dc "$IMG_GZ" > "$WORK/image.img"
LOOPDEV=$(/usr/sbin/losetup -f --show -P "$WORK/image.img")
mount -o ro "${LOOPDEV}p1" "$WORK/m1"
mount -o ro "${LOOPDEV}p2" "$WORK/m2"

echo "-- boot.cfg --"
sed -n '1,20p' "$WORK/m1/boot.cfg"

echo "-- kernels --"
for file in zImage zImage-2632 zImage-ksafe boot/zImage boot/zImage-2632 boot/zImage-ksafe; do
    if [ -f "$WORK/m1/$file" ]; then
        md5sum "$WORK/m1/$file"
        ls -lh "$WORK/m1/$file"
    fi
done

echo "-- modules --"
ls -d "$WORK/m2/lib/modules/"* | sed -n '1,20p'
