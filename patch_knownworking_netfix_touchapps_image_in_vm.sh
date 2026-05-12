#!/bin/bash
set -euo pipefail

ARTDIR=/media/psf/zaurus/codex-builds
SRCIMG=${SRCIMG:-/media/psf/zaurus/codex-builds/current-sd-2632-opie-knownworking-netfix-noopie-20260511.img}
DELTA=${DELTA:-/media/psf/zaurus/.codex-tmp/opie-delta-170324-touchapps-fixedts-clean.tgz}
K2632=${K2632:-/media/psf/zaurus/built-modules/zImage-2.6.32-opie-acfix}
STAMP=${STAMP:-$(date +%Y%m%d-%H%M)}
OUTIMG=${OUTIMG:-/tmp/current-sd-2632-opie-netfix-touchapps-${STAMP}.img}
OUTGZ=${OUTGZ:-$ARTDIR/current-sd-2632-opie-netfix-touchapps-${STAMP}.img.gz}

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

for f in "$SRCIMG" "$DELTA" "$K2632"; do
    [ -f "$f" ] || { echo "missing input artifact: $f" >&2; exit 1; }
done

mkdir -p "$BOOT_MNT" "$ROOT_MNT" "$ARTDIR"
rm -f "$OUTIMG" "$OUTGZ"
cp "$SRCIMG" "$OUTIMG"

LOOP=$(/usr/sbin/losetup -f --show -P "$OUTIMG")
mount "${LOOP}p1" "$BOOT_MNT"
mount "${LOOP}p2" "$ROOT_MNT"

mkdir -p "$BOOT_MNT/boot"
cp -f "$K2632" "$BOOT_MNT/zImage-2632"
cp -f "$K2632" "$BOOT_MNT/boot/zImage-2632"

cat >"$BOOT_MNT/boot.cfg" <<'EOF'
LABEL=Debian armel + 2.6.32 #39 + Opie netfix touchapps
KERNEL=/zImage-2632
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait console=tty1 fbcon=rotate:1

EOF
cp -f "$BOOT_MNT/boot.cfg" "$BOOT_MNT/boot/boot.cfg"

# Safe repeat of the 2026-05-10 17:03 Opie/application path:
# GUI/runtime files only, no old rc.local/autowifi regression.
tar xzf "$DELTA" -C "$ROOT_MNT"

# Keep the promoted remote-access policy explicit.
touch "$ROOT_MNT/etc/ssh/sshd_not_to_be_run" 2>/dev/null || true
find "$ROOT_MNT/etc" -path '*/rc*.d/S*ssh' -type l -delete 2>/dev/null || true

# Normalize ownership/mode in case the source archive came from macOS.
chown root:root \
    "$ROOT_MNT/etc/ts.conf" \
    "$ROOT_MNT/usr/lib/ts0/ads7846.so" \
    "$ROOT_MNT/opt/QtPalmtop/lib/libqte.so.2.3.10" \
    "$ROOT_MNT/opt/QtPalmtop/lib/libqpe.so.1.5.0" 2>/dev/null || true
chmod 0644 "$ROOT_MNT/etc/ts.conf" 2>/dev/null || true
chmod 0755 \
    "$ROOT_MNT/usr/lib/ts0/ads7846.so" \
    "$ROOT_MNT/opt/QtPalmtop/lib/libqte.so.2.3.10" \
    "$ROOT_MNT/opt/QtPalmtop/lib/libqpe.so.1.5.0" 2>/dev/null || true

cat >"$ROOT_MNT/etc/opie-netfix-touchapps-release" <<EOF
IMAGE=current-sd-2632-opie-netfix-touchapps
BUILD_DATE=$(date -u +%Y-%m-%dT%H:%M:%SZ)
BASE=$SRCIMG
DELTA=$DELTA
KERNEL=$K2632
NOTES=Known-working netfix baseline plus filtered Opie 17:03 touch/apps path and calibrated ads7846 tslib module.
EOF

sync
umount "$BOOT_MNT"
umount "$ROOT_MNT"
/usr/sbin/losetup -d "$LOOP"
LOOP=
sync

gzip -c "$OUTIMG" > "$OUTGZ"
ls -lh "$OUTGZ"
md5sum "$OUTGZ"
