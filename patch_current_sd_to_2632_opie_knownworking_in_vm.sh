#!/bin/bash
set -euo pipefail

ARTDIR=/media/psf/zaurus/codex-builds
SRCIMG=/media/psf/zaurus/current-sd.img
OUTIMG=/tmp/codex-current-sd-2632-opie-knownworking.img
OUTGZ="$ARTDIR/current-sd-2632-opie-knownworking-20260510.img.gz"
K2632=/media/psf/zaurus/built-modules/zImage-2.6.32-opie-acfix
UPDATE=/media/psf/zaurus/codex-builds/update-opie-acfix-eem-clean-20260510-120208.tgz
REPAIR=/media/psf/zaurus/codex-builds/rootfs-repair-v2-20260510.tar.gz
DELTA=/media/psf/zaurus/codex-builds/opie-delta-20260510-170324.tgz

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

mkdir -p "$BOOT_MNT" "$ROOT_MNT" "$ARTDIR"
rm -f "$OUTIMG" "$OUTGZ"
cp "$SRCIMG" "$OUTIMG"

for f in "$K2632" "$UPDATE" "$REPAIR" "$DELTA"; do
    [ -f "$f" ] || { echo "missing input artifact: $f" >&2; exit 1; }
done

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
LABEL=Debian armel + 2.6.32-opie-knownworking (#39)
KERNEL=/zImage-2632
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait console=tty1 fbcon=rotate:1

EOF
cp -f "$BOOT_MNT/boot.cfg" "$BOOT_MNT/boot/boot.cfg"

# Exact known-good live layering from 2026-05-10:
# 1. update-opie-acfix-eem-clean
# 2. rootfs-repair-v2
# 3. opie-delta-170324
tar xzf "$UPDATE" -C "$ROOT_MNT"
tar xzf "$REPAIR" -C "$ROOT_MNT"
tar xzf "$DELTA" -C "$ROOT_MNT"

# Keep module index caches out of the image; the old copies caused stale-load
# issues on-device after the repaired hostap modules were installed.
rm -f "$ROOT_MNT"/lib/modules/2.6.32/modules.dep.bin \
      "$ROOT_MNT"/lib/modules/2.6.32/modules.alias.bin \
      "$ROOT_MNT"/lib/modules/2.6.32/modules.symbols.bin \
      "$ROOT_MNT"/lib/modules/2.6.32/modules.builtin.bin \
      "$ROOT_MNT"/lib/modules/2.6.32/modules.builtin.alias.bin

sync
umount "$BOOT_MNT"
umount "$ROOT_MNT"
/usr/sbin/losetup -d "$LOOP"
LOOP=
sync

gzip -c "$OUTIMG" > "$OUTGZ"
ls -lh "$OUTGZ"
md5sum "$K2632" "$OUTGZ"
