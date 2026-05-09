#!/bin/bash
set -euo pipefail

ARTDIR=/media/psf/zaurus/codex-builds
SRCIMG=/media/psf/zaurus/current-sd.img
OUTIMG=/tmp/codex-current-sd-2621-single-short.img
OUTGZ="$ARTDIR/current-sd-2621-single-short.img.gz"
K2621=/media/psf/zaurus/codex-builds/zImage-2.6.21-poky-defconfig-control
M2621=/media/psf/zaurus/codex-builds/modules-2.6.21-poky-defconfig-control.tar.gz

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
cp "$SRCIMG" "$OUTIMG"

LOOP=$(/usr/sbin/losetup -f --show -P "$OUTIMG")
mount "${LOOP}p1" "$BOOT_MNT"
mount "${LOOP}p2" "$ROOT_MNT"

rm -rf "$BOOT_MNT/boot"
mkdir -p "$BOOT_MNT/boot"
cp -f /media/psf/zaurus/sd-test-boot/boot/initramfs.cpio.gz "$BOOT_MNT/initramfs.cpio.gz"
cp -f /media/psf/zaurus/sd-test-boot/boot/initramfs.cpio.gz "$BOOT_MNT/boot/initramfs.cpio.gz"
cp -f "$K2621" "$BOOT_MNT/zImage"
cp -f "$K2621" "$BOOT_MNT/zImage-2621"
cp -f "$K2621" "$BOOT_MNT/boot/zImage"
cp -f "$K2621" "$BOOT_MNT/boot/zImage-2621"

cat >"$BOOT_MNT/boot.cfg" <<'EOF'
LABEL=Debian armel + 2.6.21-poky-defconfig-control
KERNEL=/zImage-2621
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait console=tty1 fbcon=rotate:1

EOF
cp -f "$BOOT_MNT/boot.cfg" "$BOOT_MNT/boot/boot.cfg"

rm -rf "$ROOT_MNT/lib/modules/2.6.21" "$ROOT_MNT/lib/modules/2.6.32" "$ROOT_MNT/lib/modules/3.11.3-c3x00"
tar xzf "$M2621" -C "$ROOT_MNT"

finalize_image
gzip -c "$OUTIMG" > "$OUTGZ"
ls -lh "$OUTGZ"
