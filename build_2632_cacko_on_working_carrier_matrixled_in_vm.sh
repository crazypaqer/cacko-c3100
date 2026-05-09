#!/bin/bash
set -euo pipefail

ARTDIR=/media/psf/zaurus/codex-builds
BASE_IMG=/media/psf/zaurus/current-sd.img
SRC_V5_GZ="$ARTDIR/sd-2632-v5-fixed.img.gz"
IMG_TAG=${IMG_TAG:-matrixled}
OUTIMG=/tmp/current-sd-2632-cacko-carrier-${IMG_TAG}.img
OUTGZ="$ARTDIR/current-sd-2632-cacko-carrier-${IMG_TAG}.img.gz"

KMAIN=${KMAIN:-/media/psf/zaurus/built-modules/zImage-2.6.32-headfix-0003-device-matrixled}
KCHAR=${KCHAR:-/media/psf/zaurus/built-modules/zImage-2.6.32-charshim2}
KIMG=${KIMG:-/media/psf/zaurus/built-modules/Image-2.6.32-headfix-0003-device-matrixled}
KCTL=${KCTL:-/media/psf/zaurus/sd-test-boot/boot/zImage-2420}
M2632=${M2632:-/media/psf/zaurus/built-modules/modules-2.6.32-headfix-0003-device-matrixled.tar.gz}

MENU_MAIN=${MENU_MAIN:-2632 SD}
MENU_SH=${MENU_SH:-2632 SH}
MENU_NAND=${MENU_NAND:-2632 NAND}
MENU_CHAR=${MENU_CHAR:-CHAR SD}
MENU_IMG=${MENU_IMG:-IMG SH}
MENU_CTL=${MENU_CTL:-2420 CTL}

BOOT_MNT=/mnt/zaurus-boot
ROOT_MNT=/mnt/zaurus-root
SRC_MNT=/mnt/zaurus-src
LOOP_DST=
LOOP_SRC=
TMP_SRC=

cleanup() {
    set +e
    sync
    mountpoint -q "$BOOT_MNT" && umount "$BOOT_MNT"
    mountpoint -q "$ROOT_MNT" && umount "$ROOT_MNT"
    mountpoint -q "$SRC_MNT" && umount "$SRC_MNT"
    [ -n "${LOOP_DST:-}" ] && /usr/sbin/losetup -d "$LOOP_DST"
    [ -n "${LOOP_SRC:-}" ] && /usr/sbin/losetup -d "$LOOP_SRC"
    [ -n "${TMP_SRC:-}" ] && rm -f "$TMP_SRC"
}
trap cleanup EXIT

finalize_image() {
    sync
    mountpoint -q "$BOOT_MNT" && umount "$BOOT_MNT"
    mountpoint -q "$ROOT_MNT" && umount "$ROOT_MNT"
    mountpoint -q "$SRC_MNT" && umount "$SRC_MNT"
    if [ -n "${LOOP_DST:-}" ]; then
        /usr/sbin/losetup -d "$LOOP_DST"
        LOOP_DST=
    fi
    if [ -n "${LOOP_SRC:-}" ]; then
        /usr/sbin/losetup -d "$LOOP_SRC"
        LOOP_SRC=
    fi
    sync
}

mkdir -p "$BOOT_MNT" "$ROOT_MNT" "$SRC_MNT" "$ARTDIR"
rm -f "$OUTIMG" "$OUTGZ"
cp "$BASE_IMG" "$OUTIMG"

TMP_SRC=$(mktemp /tmp/sd2632v5src.XXXXXX.img)
gzip -cd "$SRC_V5_GZ" > "$TMP_SRC"

LOOP_DST=$(/usr/sbin/losetup -f --show -P "$OUTIMG")
LOOP_SRC=$(/usr/sbin/losetup -f --show -P "$TMP_SRC")
mount "${LOOP_DST}p1" "$BOOT_MNT"
mount "${LOOP_DST}p2" "$ROOT_MNT"
mount "${LOOP_SRC}p2" "$SRC_MNT"

# Preserve the known-good carrier partition layout, but replace the rootfs
# with the Cacko ext2 payload and refresh modules to the new 2.6.32 build.
find "$ROOT_MNT" -mindepth 1 -maxdepth 1 ! -name lost+found -exec rm -rf {} +
rsync -aH --numeric-ids "$SRC_MNT"/ "$ROOT_MNT"/
rm -rf "$ROOT_MNT/lib/modules/2.6.32"
tar xzf "$M2632" -C "$ROOT_MNT"

# Use the boot partition layout that proved reliable on the real device:
# root-level boot.cfg + root-level image fallbacks + /boot copies.
rm -rf "$BOOT_MNT/boot"
mkdir -p "$BOOT_MNT/boot"

cp -f /media/psf/zaurus/sd-test-boot/boot/initramfs.cpio.gz "$BOOT_MNT/initramfs.cpio.gz"
cp -f /media/psf/zaurus/sd-test-boot/boot/initramfs.cpio.gz "$BOOT_MNT/boot/initramfs.cpio.gz"

cp -f "$KMAIN" "$BOOT_MNT/zImage"
cp -f "$KMAIN" "$BOOT_MNT/zImage-2632"
cp -f "$KMAIN" "$BOOT_MNT/boot/zImage"
cp -f "$KMAIN" "$BOOT_MNT/boot/zImage-2632"

cp -f "$KMAIN" "$BOOT_MNT/zImage-2632-main"
cp -f "$KMAIN" "$BOOT_MNT/boot/zImage-2632-main"
cp -f "$KCHAR" "$BOOT_MNT/zImage-2632-char"
cp -f "$KCHAR" "$BOOT_MNT/boot/zImage-2632-char"
cp -f "$KIMG" "$BOOT_MNT/Image-2632"
cp -f "$KIMG" "$BOOT_MNT/boot/Image-2632"
cp -f "$KCTL" "$BOOT_MNT/zImage-2420"
cp -f "$KCTL" "$BOOT_MNT/boot/zImage-2420"

cat >"$BOOT_MNT/boot.cfg" <<EOF
LABEL=${MENU_MAIN}
KERNEL=/zImage-2632-main
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/sbin/init console=tty1 console=ttyS0,115200n8 fbcon=rotate:1 loglevel=8

LABEL=${MENU_SH}
KERNEL=/zImage-2632-main
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/bin/sh console=tty1 console=ttyS0,115200n8 fbcon=rotate:1 loglevel=8

LABEL=${MENU_NAND}
KERNEL=/zImage-2632-main
APPEND=root=/dev/mtdblock2 rootfstype=jffs2 ro init=/bin/sh console=tty1 console=ttyS0,115200n8 fbcon=rotate:1 loglevel=8

LABEL=${MENU_CHAR}
KERNEL=/zImage-2632-char
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/sbin/init console=tty1 console=ttyS0,115200n8 fbcon=rotate:1 loglevel=8

LABEL=${MENU_IMG}
KERNEL=/Image-2632
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/bin/sh console=tty1 console=ttyS0,115200n8 fbcon=rotate:1 loglevel=8

LABEL=${MENU_CTL}
KERNEL=/zImage-2420
APPEND=console=tty1 fbcon=rotate:1 root=/dev/mtdblock2 rootfstype=jffs2 ro init=/bin/sh

EOF
cp -f "$BOOT_MNT/boot.cfg" "$BOOT_MNT/boot/boot.cfg"

finalize_image
gzip -c "$OUTIMG" > "$OUTGZ"
ls -lh "$OUTGZ"
