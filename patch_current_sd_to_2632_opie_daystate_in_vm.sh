#!/bin/bash
set -euo pipefail

ARTDIR=/media/psf/zaurus/codex-builds
SRCIMG=/media/psf/zaurus/current-sd.img
OUTIMG=/tmp/codex-current-sd-2632-opie-daystate.img
OUTGZ="$ARTDIR/current-sd-2632-opie-daystate-20260510.img.gz"
K2632=/media/psf/zaurus/built-modules/zImage-2.6.32-opie-acfix
DELTA=/media/psf/zaurus/codex-builds/opie-delta-20260510-170324.tgz
REPAIR=/media/psf/zaurus/codex-builds/rootfs-repair-v2-20260510

BOOT_MNT=/mnt/zaurus-boot
ROOT_MNT=/mnt/zaurus-root
TMP_DELTA=
LOOP=

cleanup() {
    set +e
    sync
    mountpoint -q "$BOOT_MNT" && umount "$BOOT_MNT"
    mountpoint -q "$ROOT_MNT" && umount "$ROOT_MNT"
    [ -n "${LOOP:-}" ] && /usr/sbin/losetup -d "$LOOP"
    [ -n "${TMP_DELTA:-}" ] && rm -rf "$TMP_DELTA"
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
    [ -n "${TMP_DELTA:-}" ] && rm -rf "$TMP_DELTA"
    TMP_DELTA=
    sync
}

mkdir -p "$BOOT_MNT" "$ROOT_MNT" "$ARTDIR"
rm -f "$OUTIMG" "$OUTGZ"
cp "$SRCIMG" "$OUTIMG"

if [ ! -f "$K2632" ] || [ ! -f "$DELTA" ] || [ ! -d "$REPAIR" ]; then
    echo "missing input artifact" >&2
    exit 1
fi

TMP_DELTA=$(mktemp -d /tmp/opie-daystate-delta.XXXXXX)
tar xzf "$DELTA" -C "$TMP_DELTA"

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
LABEL=Debian armel + 2.6.32-opie-daystate (#39)
KERNEL=/zImage-2632
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait console=tty1 fbcon=rotate:1

EOF
cp -f "$BOOT_MNT/boot.cfg" "$BOOT_MNT/boot/boot.cfg"

# Apply the last confirmed live Opie delta first.
tar xzf "$DELTA" -C "$ROOT_MNT"

# Then restore the rootfs/network repair layer that kept reboot-time Wi-Fi alive.
cp -a "$REPAIR"/. "$ROOT_MNT"/

# Keep framebuffer console visible in this debug-oriented consolidated image
# until Opie startup is proven stable again.
touch "$ROOT_MNT/etc/opie-keep-console"

# For the next recovery boot, do not auto-start Opie. Bring the system up to
# network/console first, then start qpe manually after remote access returns.
touch "$ROOT_MNT/etc/opie-disable-autostart"

# Also force USB recovery networking on boot so we are not blocked on Wi-Fi.
touch "$ROOT_MNT/etc/opie-usb-recovery"

# Keep the safer repair startup script for boot-time debugging.
# The newer live delta launcher script force-clears tty1/fb0; that is useful
# once Opie is known-good, but on a failing boot it hides the last visible log
# line and leaves only a black backlit screen.

# Avoid stale old-userspace module cache files on boot.
rm -f "$ROOT_MNT"/lib/modules/2.6.32/modules.dep.bin \
      "$ROOT_MNT"/lib/modules/2.6.32/modules.alias.bin \
      "$ROOT_MNT"/lib/modules/2.6.32/modules.symbols.bin \
      "$ROOT_MNT"/lib/modules/2.6.32/modules.builtin.bin \
      "$ROOT_MNT"/lib/modules/2.6.32/modules.builtin.alias.bin

finalize_image
gzip -c "$OUTIMG" > "$OUTGZ"
ls -lh "$OUTGZ"
md5sum "$K2632" "$OUTGZ"
