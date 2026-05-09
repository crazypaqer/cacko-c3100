#!/bin/bash
set -euo pipefail

ARTDIR=/media/psf/zaurus/codex-builds
SRC_V5_GZ="$ARTDIR/sd-2632-v5-fixed.img.gz"
OUTIMG=/tmp/sd-2632-small-ksafe-mfp.img
OUTGZ="$ARTDIR/sd-2632-small-ksafe-mfp.img.gz"

KFB=${KFB:-/media/psf/zaurus/built-modules/zImage-2.6.32-headfix-0003-device-ksafe-mfp-fb}
KNOFB=${KNOFB:-/media/psf/zaurus/built-modules/zImage-2.6.32-headfix-0003-device-ksafe-mfp-nofb}
KIMG=${KIMG:-/media/psf/zaurus/built-modules/Image-2.6.32-headfix-0003-device-ksafe-mfp-fb}
MFB=${MFB:-/media/psf/zaurus/built-modules/modules-2.6.32-headfix-0003-device-ksafe-mfp-fb.tar.gz}
KCTL=${KCTL:-/media/psf/zaurus/sd-test-boot/boot/zImage-2420}

BOOT_MNT=/mnt/zaurus-ksafe-boot
ROOT_MNT=/mnt/zaurus-ksafe-root
SRC_MNT=/mnt/zaurus-ksafe-src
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
    [ -n "${LOOP_DST:-}" ] && /usr/sbin/losetup -d "$LOOP_DST" && LOOP_DST=
    [ -n "${LOOP_SRC:-}" ] && /usr/sbin/losetup -d "$LOOP_SRC" && LOOP_SRC=
    sync
}

mkdir -p "$BOOT_MNT" "$ROOT_MNT" "$SRC_MNT" "$ARTDIR"
rm -f "$OUTIMG" "$OUTGZ"

/bin/dd if=/dev/zero of="$OUTIMG" bs=1M count=384 status=none
/sbin/sfdisk "$OUTIMG" >/tmp/sfdisk-small-ksafe.log <<'EOF'
label: dos
unit: sectors

2048,131072,L,*
133120,,L
EOF

TMP_SRC=$(mktemp /tmp/sd2632ksafesrc.XXXXXX.img)
gzip -cd "$SRC_V5_GZ" > "$TMP_SRC"

LOOP_DST=$(/usr/sbin/losetup -f --show -P "$OUTIMG")
LOOP_SRC=$(/usr/sbin/losetup -f --show -P "$TMP_SRC")

/sbin/mkfs.ext2 -q -b 1024 -L BOOT "${LOOP_DST}p1"
/sbin/mkfs.ext2 -q -L ROOTFS "${LOOP_DST}p2"

mount "${LOOP_DST}p1" "$BOOT_MNT"
mount "${LOOP_DST}p2" "$ROOT_MNT"
mount "${LOOP_SRC}p2" "$SRC_MNT"

rsync -aH --numeric-ids "$SRC_MNT"/ "$ROOT_MNT"/
rm -rf "$ROOT_MNT/lib/modules/2.6.32"
tar xzf "$MFB" -C "$ROOT_MNT"

mkdir -p "$BOOT_MNT/boot"
cp -f /media/psf/zaurus/sd-test-boot/boot/initramfs.cpio.gz "$BOOT_MNT/initramfs.cpio.gz"
cp -f /media/psf/zaurus/sd-test-boot/boot/initramfs.cpio.gz "$BOOT_MNT/boot/initramfs.cpio.gz"

cp -f "$KFB" "$BOOT_MNT/zImage-ksafe"
cp -f "$KFB" "$BOOT_MNT/boot/zImage-ksafe"
cp -f "$KNOFB" "$BOOT_MNT/zImage-ksafe-nofb"
cp -f "$KNOFB" "$BOOT_MNT/boot/zImage-ksafe-nofb"
cp -f "$KIMG" "$BOOT_MNT/Image-ksafe"
cp -f "$KIMG" "$BOOT_MNT/boot/Image-ksafe"
cp -f "$KCTL" "$BOOT_MNT/zImage-2420"
cp -f "$KCTL" "$BOOT_MNT/boot/zImage-2420"

cat >"$BOOT_MNT/boot.cfg" <<'EOF'
LABEL=KSAFE SH
KERNEL=/zImage-ksafe
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/bin/sh console=ttyS2,115200n8 console=tty1 fbcon=rotate:1 loglevel=8 ignore_loglevel printk.time=1

LABEL=KSAFE SD
KERNEL=/zImage-ksafe
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/sbin/init console=ttyS2,115200n8 console=tty1 fbcon=rotate:1 loglevel=8 ignore_loglevel printk.time=1

LABEL=KSAFE NOFB SH
KERNEL=/zImage-ksafe-nofb
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/bin/sh console=ttyS2,115200n8 console=tty1 fbcon=rotate:1 loglevel=8 ignore_loglevel printk.time=1

LABEL=KSAFE IMG
KERNEL=/Image-ksafe
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/bin/sh console=ttyS2,115200n8 console=tty1 fbcon=rotate:1 loglevel=8 ignore_loglevel printk.time=1

LABEL=2420
KERNEL=/zImage-2420
APPEND=console=tty1 fbcon=rotate:1 root=/dev/mtdblock2 rootfstype=jffs2 ro init=/bin/sh

EOF
cp -f "$BOOT_MNT/boot.cfg" "$BOOT_MNT/boot/boot.cfg"

finalize_image
gzip -c "$OUTIMG" > "$OUTGZ"
ls -lh "$OUTGZ"
gzip -l "$OUTGZ"
