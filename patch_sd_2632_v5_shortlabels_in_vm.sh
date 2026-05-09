#!/bin/bash
set -euo pipefail

ARTDIR=/media/psf/zaurus/codex-builds
BASE_GZ="$ARTDIR/sd-2632-v5-fixed.img.gz"
OUTIMG=/tmp/sd-2632-v5-shortlabels.img
OUTGZ="$ARTDIR/sd-2632-v5-shortlabels.img.gz"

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

cat >"$BOOT_MNT/boot.cfg" <<'EOF'
LABEL=2632 SD
KERNEL=/boot/zImage-2632-headfix
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/sbin/init console=tty1 console=ttyS0,115200n8 fbcon=rotate:1 loglevel=8

LABEL=2632 SH
KERNEL=/boot/zImage-2632-headfix
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/bin/sh console=tty1 console=ttyS0,115200n8 fbcon=rotate:1 loglevel=8

LABEL=2632 NAND
KERNEL=/boot/zImage-2632-headfix
APPEND=root=/dev/mtdblock2 rootfstype=jffs2 ro init=/bin/sh console=tty1 console=ttyS0,115200n8 fbcon=rotate:1 loglevel=8

LABEL=DBG SD
KERNEL=/boot/zImage-2632-debug
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/sbin/init console=ttyS0,115200n8 console=tty1 fbcon=rotate:1 earlyprintk loglevel=8 ignore_loglevel debug

LABEL=DBG SH
KERNEL=/boot/zImage-2632-debug
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/bin/sh console=ttyS0,115200n8 console=tty1 fbcon=rotate:1 earlyprintk loglevel=8 ignore_loglevel debug

LABEL=IMG SH
KERNEL=/boot/Image-2632-headfix
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/bin/sh console=tty1 console=ttyS0,115200n8 fbcon=rotate:1 loglevel=8

LABEL=SHIM SD
KERNEL=/boot/zImage-2632-charshim2
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/sbin/init console=ttyS0,115200n8 console=tty1 fbcon=rotate:1 earlyprintk loglevel=8

LABEL=2420 CTL
KERNEL=/boot/zImage-2420
APPEND=console=tty1 fbcon=rotate:1 root=/dev/mtdblock2 rootfstype=jffs2 ro init=/bin/sh

EOF

cp -f "$BOOT_MNT/boot.cfg" "$BOOT_MNT/boot/boot.cfg"

finalize_image
gzip -c "$OUTIMG" > "$OUTGZ"
ls -lh "$OUTGZ"
