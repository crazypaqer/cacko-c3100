#!/bin/bash
set -euo pipefail

ARTDIR=/media/psf/zaurus/codex-builds
BASEIMG_GZ=/media/psf/zaurus/sd-final-3.11.3-ecmonly-wififix-2632prod.img.gz
OUTIMG=/tmp/codex-sd-final-2.6.32-headfix-0003-device-short.img
OUTGZ="$ARTDIR/sd-final-2.6.32-headfix-0003-device-short.img.gz"
K2632=/media/psf/zaurus/built-modules/zImage-2.6.32-headfix-0003-device
M2632=/media/psf/zaurus/built-modules/modules-2.6.32-headfix-0003-device.tar.gz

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

rm -f "$OUTIMG" "$OUTGZ"
mkdir -p "$BOOT_MNT" "$ROOT_MNT" "$ARTDIR"

gzip -cd "$BASEIMG_GZ" > "$OUTIMG"
LOOP=$(/usr/sbin/losetup -f --show -P "$OUTIMG")
mount "${LOOP}p1" "$BOOT_MNT"
mount "${LOOP}p2" "$ROOT_MNT"

rm -rf "$BOOT_MNT/boot"
mkdir -p "$BOOT_MNT/boot"
cp -f /media/psf/zaurus/sd-test-boot/boot/initramfs.cpio.gz "$BOOT_MNT/initramfs.cpio.gz"
cp -f /media/psf/zaurus/sd-test-boot/boot/initramfs.cpio.gz "$BOOT_MNT/boot/initramfs.cpio.gz"
cp -f "$K2632" "$BOOT_MNT/zImage"
cp -f "$K2632" "$BOOT_MNT/zImage-2632"
cp -f "$K2632" "$BOOT_MNT/boot/zImage"
cp -f "$K2632" "$BOOT_MNT/boot/zImage-2632"
rm -rf "$ROOT_MNT/lib/modules/2.6.32"
rm -rf "$ROOT_MNT/lib/modules/3.11.3-c3x00"
tar xzf "$M2632" -C "$ROOT_MNT"

python3 - "$BOOT_MNT/boot/boot.cfg" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text()

entry = (
    "LABEL=Debian armel + 2.6.32-headfix-0003-device\n"
    "KERNEL=/zImage-2632\n"
    "APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait console=tty1 fbcon=rotate:1\n"
)

legacy_entries = [
    entry,
    (
        "LABEL=2.6.32-headfix-0003-device smoketest (init=/bin/sh on Cacko mtd2)\n"
        "KERNEL=/boot/zImage-2.6.32-headfix-0003-device\n"
        "APPEND=root=/dev/mtdblock2 rootfstype=jffs2 rw console=tty1 fbcon=rotate:1 init=/bin/sh\n"
    ),
    (
        "LABEL=2.6.32-headfix-0003-device + Cacko mtd2 + cacko-surgery\n"
        "KERNEL=/boot/zImage-2.6.32-headfix-0003-device\n"
        "APPEND=root=/dev/mtdblock2 rootfstype=jffs2 rw console=tty1 fbcon=rotate:1\n"
    ),
    (
        "LABEL=2.6.32-optimized smoketest (init=/bin/sh on Cacko mtd2)\n"
        "KERNEL=/boot/zImage-2.6.32-optimized\n"
        "APPEND=root=/dev/mtdblock2 rootfstype=jffs2 rw console=tty1 fbcon=rotate:1 init=/bin/sh\n"
    ),
    (
        "LABEL=2.6.32-optimized + Cacko mtd2 + cacko-surgery\n"
        "KERNEL=/boot/zImage-2.6.32-optimized\n"
        "APPEND=root=/dev/mtdblock2 rootfstype=jffs2 rw console=tty1 fbcon=rotate:1\n"
    ),
    (
        "LABEL=Debian armel + USB_ETH kernel (fixed)\n"
        "KERNEL=/boot/zImage-3113\n"
        "APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait console=tty1 fbcon=rotate:1\n"
    ),
    (
        "LABEL=Debian via /dev/mmcblk0p2 (fallback)\n"
        "KERNEL=/boot/zImage-3113\n"
        "APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait console=tty1 fbcon=rotate:1\n"
    ),
    (
        "LABEL=Cacko 2.4.20 patched\n"
        "KERNEL=/boot/zImage-2420\n"
        "APPEND=root=/dev/mtdblock2 rootfstype=jffs2 ro console=tty0\n"
    ),
]

for block in legacy_entries:
    text = text.replace(block + "\n", "")
    text = text.replace(block, "")

text = entry + "\n"
path.write_text(text)
Path(str(path).replace("/boot/boot.cfg", "/boot.cfg")).write_text(text)
PY

finalize_image
gzip -c "$OUTIMG" > "$OUTGZ"
ls -lh "$OUTGZ"
