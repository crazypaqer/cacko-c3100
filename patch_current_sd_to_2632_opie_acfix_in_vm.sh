#!/bin/bash
set -euo pipefail

ARTDIR=/media/psf/zaurus/codex-builds
SRCIMG=/media/psf/zaurus/current-sd.img
OUTIMG=/tmp/codex-current-sd-2632-opie-acfix-netfix.img
OUTGZ="$ARTDIR/current-sd-2632-opie-acfix-netfix-20260510.img.gz"
K2632=/media/psf/zaurus/built-modules/zImage-2.6.32-opie-acfix
M2632=/media/psf/zaurus/built-modules/modules-2.6.32-opie-acfix.tar.gz
REPAIR=/media/psf/zaurus/codex-builds/rootfs-repair-v2-20260510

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
cp -f "$K2632" "$BOOT_MNT/zImage"
cp -f "$K2632" "$BOOT_MNT/zImage-2632"
cp -f "$K2632" "$BOOT_MNT/boot/zImage"
cp -f "$K2632" "$BOOT_MNT/boot/zImage-2632"

cat >"$BOOT_MNT/boot.cfg" <<'EOF'
LABEL=Debian armel + 2.6.32-opie-acfix (#39)
KERNEL=/zImage-2632
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait console=tty1 fbcon=rotate:1

EOF
cp -f "$BOOT_MNT/boot.cfg" "$BOOT_MNT/boot/boot.cfg"

rm -rf "$ROOT_MNT/lib/modules/2.6.32"
tar xzf "$M2632" -C "$ROOT_MNT"
rm -f "$ROOT_MNT"/lib/modules/2.6.32/modules.dep.bin \
      "$ROOT_MNT"/lib/modules/2.6.32/modules.alias.bin \
      "$ROOT_MNT"/lib/modules/2.6.32/modules.symbols.bin \
      "$ROOT_MNT"/lib/modules/2.6.32/modules.builtin.bin \
      "$ROOT_MNT"/lib/modules/2.6.32/modules.builtin.alias.bin

if [ -d "$REPAIR" ]; then
    cp -a "$REPAIR"/. "$ROOT_MNT"/
fi

finalize_image
gzip -c "$OUTIMG" > "$OUTGZ"
ls -lh "$OUTGZ"
md5sum "$K2632" "$OUTGZ"
