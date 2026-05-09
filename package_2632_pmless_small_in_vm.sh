#!/bin/bash
set -euo pipefail

ARTDIR=/media/psf/zaurus/codex-builds
SRC_V5_GZ="$ARTDIR/sd-2632-v5-fixed.img.gz"
IMG_TAG=${IMG_TAG:-pmless-ab}
OUTIMG=/tmp/sd-2632-small-${IMG_TAG}.img
OUTGZ="$ARTDIR/sd-2632-small-${IMG_TAG}.img.gz"

KFB=${KFB:-/media/psf/zaurus/built-modules/zImage-2.6.32-headfix-0003-device-pmless-fb}
KNOFB=${KNOFB:-/media/psf/zaurus/built-modules/zImage-2.6.32-headfix-0003-device-pmless-nofb}
KIMG=${KIMG:-/media/psf/zaurus/built-modules/Image-2.6.32-headfix-0003-device-pmless-fb}
KCTL=${KCTL:-/media/psf/zaurus/sd-test-boot/boot/zImage-2420}
MFB=${MFB:-/media/psf/zaurus/built-modules/modules-2.6.32-headfix-0003-device-pmless-fb.tar.gz}

BOOT_MNT=/mnt/zaurus-pmless-boot
ROOT_MNT=/mnt/zaurus-pmless-root
SRC_MNT=/mnt/zaurus-pmless-src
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

# 384 MiB is enough for the small test rootfs and cuts SD write time in half
# compared with previous 768 MiB diagnostic images.
/bin/dd if=/dev/zero of="$OUTIMG" bs=1M count=384 status=none
/sbin/sfdisk "$OUTIMG" >/tmp/sfdisk-small-pmless.log <<'EOF'
label: dos
unit: sectors

2048,131072,L,*
133120,,L
EOF

TMP_SRC=$(mktemp /tmp/sd2632pmlesssrc.XXXXXX.img)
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

cp -f "$KFB" "$BOOT_MNT/zImage-pmless"
cp -f "$KFB" "$BOOT_MNT/boot/zImage-pmless"
cp -f "$KNOFB" "$BOOT_MNT/zImage-pmless-nofb"
cp -f "$KNOFB" "$BOOT_MNT/boot/zImage-pmless-nofb"
cp -f "$KIMG" "$BOOT_MNT/Image-pmless"
cp -f "$KIMG" "$BOOT_MNT/boot/Image-pmless"
cp -f "$KCTL" "$BOOT_MNT/zImage-2420"
cp -f "$KCTL" "$BOOT_MNT/boot/zImage-2420"

cat >"$BOOT_MNT/boot.cfg" <<'EOF'
LABEL=PMLESS SH
KERNEL=/zImage-pmless
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/bin/sh console=ttyS2,115200n8 console=tty1 fbcon=rotate:1 loglevel=8 ignore_loglevel printk.time=1

LABEL=PMLESS SD
KERNEL=/zImage-pmless
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/sbin/init console=ttyS2,115200n8 console=tty1 fbcon=rotate:1 loglevel=8 ignore_loglevel printk.time=1

LABEL=PMLESS NOFB SH
KERNEL=/zImage-pmless-nofb
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/bin/sh console=ttyS2,115200n8 console=tty1 fbcon=rotate:1 loglevel=8 ignore_loglevel printk.time=1

LABEL=PMLESS IMG
KERNEL=/Image-pmless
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
