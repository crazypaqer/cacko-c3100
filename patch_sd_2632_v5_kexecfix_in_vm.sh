#!/bin/bash
set -euo pipefail

ARTDIR=/media/psf/zaurus/codex-builds
BASE_GZ="$ARTDIR/sd-2632-v5.img.gz"
OUTIMG=/tmp/sd-2632-v5-fixed.img
OUTGZ="$ARTDIR/sd-2632-v5-fixed.img.gz"

BOOT_MNT=/mnt/zaurus-boot
ROOT_MNT=/mnt/zaurus-root
LOOP=

cleanup() {
    set +e
    sync
    mountpoint -q "$BOOT_MNT" && umount "$BOOT_MNT"
    mountpoint -q "$ROOT_MNT" && umount "$ROOT_MNT"
    [ -n "${LOOP:-}" ] && /usr/sbin/losetup -d "$LOOP"
}
trap cleanup EXIT

finalize_image() {
    sync
    mountpoint -q "$BOOT_MNT" && umount "$BOOT_MNT"
    mountpoint -q "$ROOT_MNT" && umount "$ROOT_MNT"
    if [ -n "${LOOP:-}" ]; then
        /usr/sbin/losetup -d "$LOOP"
        LOOP=
    fi
    sync
}

mkdir -p "$BOOT_MNT" "$ROOT_MNT" "$ARTDIR"
rm -f "$OUTIMG" "$OUTGZ"
gzip -cd "$BASE_GZ" > "$OUTIMG"

LOOP=$(/usr/sbin/losetup -f --show -P "$OUTIMG")
mount "${LOOP}p1" "$BOOT_MNT"
mount "${LOOP}p2" "$ROOT_MNT"

# Add root-level fallbacks for kexecboot v0.5.6, which proved necessary on hardware.
cp -f "$BOOT_MNT/boot/boot.cfg" "$BOOT_MNT/boot.cfg"
cp -f "$BOOT_MNT/boot/zImage-2632-headfix" "$BOOT_MNT/zImage-2632-headfix"
cp -f "$BOOT_MNT/boot/zImage-2632-headfix" "$BOOT_MNT/zImage"

finalize_image
gzip -c "$OUTIMG" > "$OUTGZ"
ls -lh "$OUTGZ"
