#!/bin/bash
set -euo pipefail

if [ "$#" -ne 4 ]; then
    echo "usage: $0 IMAGE_GZ OUT_IMG_GZ KERNEL MODULES_TGZ" >&2
    exit 1
fi

BASE_GZ="$1"
OUT_GZ="$2"
KERNEL="$3"
MODULES_TGZ="$4"

BOOT_MNT=/mnt/zaurus-boot
ROOT_MNT=/mnt/zaurus-root
WORK_IMG=/tmp/zaurus-dual-2632.img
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

mkdir -p "$BOOT_MNT" "$ROOT_MNT"
rm -f "$WORK_IMG"
gzip -cd "$BASE_GZ" > "$WORK_IMG"

LOOP=$(/usr/sbin/losetup -f --show -P "$WORK_IMG")
mount "${LOOP}p1" "$BOOT_MNT"
mount "${LOOP}p2" "$ROOT_MNT"

cp -f "$KERNEL" "$BOOT_MNT/boot/zImage-2.6.32-headfix-0003-device"

rm -rf "$ROOT_MNT/lib/modules/2.6.32"
tar xzf "$MODULES_TGZ" -C "$ROOT_MNT"

python3 - "$BOOT_MNT/boot/boot.cfg" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text()

old_smoke = (
    "LABEL=2.6.32-optimized smoketest (init=/bin/sh on Cacko mtd2)\n"
    "KERNEL=/boot/zImage-2.6.32-optimized\n"
    "APPEND=root=/dev/mtdblock2 rootfstype=jffs2 rw console=tty1 fbcon=rotate:1 init=/bin/sh\n"
)
new_smoke = (
    "LABEL=2.6.32-headfix-0003-device smoketest (init=/bin/sh on Cacko mtd2)\n"
    "KERNEL=/boot/zImage-2.6.32-headfix-0003-device\n"
    "APPEND=root=/dev/mtdblock2 rootfstype=jffs2 rw console=tty1 fbcon=rotate:1 init=/bin/sh\n"
)

old_cacko = (
    "LABEL=2.6.32-optimized + Cacko mtd2 + cacko-surgery\n"
    "KERNEL=/boot/zImage-2.6.32-optimized\n"
    "APPEND=root=/dev/mtdblock2 rootfstype=jffs2 rw console=tty1 fbcon=rotate:1\n"
)
new_cacko = (
    "LABEL=2.6.32-headfix-0003-device + Cacko mtd2 + cacko-surgery\n"
    "KERNEL=/boot/zImage-2.6.32-headfix-0003-device\n"
    "APPEND=root=/dev/mtdblock2 rootfstype=jffs2 rw console=tty1 fbcon=rotate:1\n"
)

if old_smoke in text:
    text = text.replace(old_smoke, new_smoke)
if old_cacko in text:
    text = text.replace(old_cacko, new_cacko)

debian_2632 = (
    "LABEL=Debian armel + 2.6.32-headfix-0003-device\n"
    "KERNEL=/boot/zImage-2.6.32-headfix-0003-device\n"
    "APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait console=tty1 fbcon=rotate:1\n"
)

anchor = (
    "LABEL=2.6.32-headfix-0003-device smoketest (init=/bin/sh on Cacko mtd2)\n"
    "KERNEL=/boot/zImage-2.6.32-headfix-0003-device\n"
    "APPEND=root=/dev/mtdblock2 rootfstype=jffs2 rw console=tty1 fbcon=rotate:1 init=/bin/sh\n"
)

if debian_2632 not in text:
    if anchor in text:
        text = text.replace(anchor, debian_2632 + "\n" + anchor)
    else:
        text += "\n" + debian_2632

path.write_text(text)
PY

finalize_image
gzip -c "$WORK_IMG" > "$OUT_GZ"
echo "patched $OUT_GZ"
