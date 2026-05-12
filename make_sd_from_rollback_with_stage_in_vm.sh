#!/usr/bin/env bash
set -euo pipefail

ROOT=${ROOT:-/Users/ivangirya/Downloads/cacko-c3100}
VM=${VM:-parallels@10.211.55.4}
STAMP=${STAMP:-$(date +%Y%m%d-%H%M%S)}

BASE_IMG=${BASE_IMG:-$ROOT/codex-builds/current-sd-2632-opie-live-rollback-20260511-124342.img}
DELTA=${DELTA:-$ROOT/codex-builds/opie-delta-$STAMP.tgz}
OUT_IMG=${OUT_IMG:-$ROOT/codex-builds/current-sd-2632-opie-live-stage-$STAMP.img}
OUT_GZ=${OUT_GZ:-$OUT_IMG.gz}
KERNEL_SRC=${KERNEL_SRC:-$ROOT/built-modules/zImage-2.6.32-opie-acfix}

[ -f "$BASE_IMG" ] || { echo "missing base image: $BASE_IMG" >&2; exit 1; }
[ -f "$KERNEL_SRC" ] || { echo "missing kernel: $KERNEL_SRC" >&2; exit 1; }

echo "== Building fresh Opie delta from current opie-stage =="
OUT="$DELTA" "$ROOT/make_opie_delta.sh"
[ -f "$DELTA" ] || { echo "failed to build delta: $DELTA" >&2; exit 1; }
ls -lh "$DELTA"

VM_BASE="/media/psf/zaurus/codex-builds/$(basename "$BASE_IMG")"
VM_DELTA="/media/psf/zaurus/codex-builds/$(basename "$DELTA")"
VM_OUT="/media/psf/zaurus/codex-builds/$(basename "$OUT_IMG")"
VM_OUT_GZ="/media/psf/zaurus/codex-builds/$(basename "$OUT_GZ")"
VM_KERNEL="/media/psf/zaurus/built-modules/$(basename "$KERNEL_SRC")"

echo "== Building SD image in VM =="
ssh "$VM" "cat > /tmp/make-sd-from-rollback-with-stage.sh" <<EOF
#!/bin/bash
set -euo pipefail

BASE_IMG="$VM_BASE"
DELTA="$VM_DELTA"
OUT_IMG="$VM_OUT"
OUT_GZ="$VM_OUT_GZ"
KERNEL_SRC="$VM_KERNEL"
STAMP="$STAMP"

BOOT_MNT=/mnt/codex-stage-sd-boot
ROOT_MNT=/mnt/codex-stage-sd-root
LOOP=

cleanup() {
    set +e
    mountpoint -q "\$BOOT_MNT" && umount "\$BOOT_MNT"
    mountpoint -q "\$ROOT_MNT" && umount "\$ROOT_MNT"
    [ -n "\${LOOP:-}" ] && losetup -d "\$LOOP"
}
trap cleanup EXIT

mkdir -p "\$BOOT_MNT" "\$ROOT_MNT"
rm -f "\$OUT_IMG" "\$OUT_GZ"
cp "\$BASE_IMG" "\$OUT_IMG"

LOOP="\$(losetup -f --show -P "\$OUT_IMG")"
mount "\${LOOP}p1" "\$BOOT_MNT"
mount "\${LOOP}p2" "\$ROOT_MNT"

tar xzf "\$DELTA" -C "\$ROOT_MNT"
find "\$ROOT_MNT" -name '._*' -delete 2>/dev/null || true

cp -f "\$KERNEL_SRC" "\$BOOT_MNT/zImage-2632"
mkdir -p "\$BOOT_MNT/boot"
cp -f "\$KERNEL_SRC" "\$BOOT_MNT/boot/zImage-2632"

cat > "\$BOOT_MNT/boot.cfg" <<'CFG'
LABEL=Debian armel + 2.6.32-opie-safe-visible
KERNEL=/zImage-2632
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait console=tty1 console=ttyS0,115200n8 fbcon=rotate:1 loglevel=7

LABEL=Debian armel + 2.6.32-opie-gui-clean
KERNEL=/zImage-2632
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait console=ttyS0,115200n8 loglevel=7

LABEL=Debian armel + 2.6.32-opie-root-shell
KERNEL=/zImage-2632
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/bin/sh console=tty1 console=ttyS0,115200n8 fbcon=rotate:1 loglevel=8

CFG
cp -f "\$BOOT_MNT/boot.cfg" "\$BOOT_MNT/boot/boot.cfg"

cat > "\$ROOT_MNT/etc/opie-live-stage-release" <<REL
IMAGE=current-sd-2632-opie-live-stage
BUILD_DATE=\$(date -u +%Y-%m-%dT%H:%M:%SZ)
BASE_IMAGE=\$BASE_IMG
DELTA=\$DELTA
NOTES=Verified live rollback image plus current opie-stage delta, including power applets and latest launcher/settings fixes.
KERNEL_SOURCE=\$KERNEL_SRC
BOOT_PROFILE=visible-safe-default-with-gui-clean-and-root-shell
REL

chown root:root "\$ROOT_MNT/etc/opie-live-stage-release"
chmod 0644 "\$ROOT_MNT/etc/opie-live-stage-release"

sync
umount "\$BOOT_MNT"
umount "\$ROOT_MNT"
losetup -d "\$LOOP"
LOOP=
sync

gzip -c "\$OUT_IMG" > "\$OUT_GZ"
ls -lh "\$OUT_IMG" "\$OUT_GZ"
md5sum "\$OUT_IMG" "\$OUT_GZ"
EOF

ssh "$VM" "chmod 755 /tmp/make-sd-from-rollback-with-stage.sh && printf '123wert\n' | sudo -S -p '' /tmp/make-sd-from-rollback-with-stage.sh"

echo "== Image ready =="
ls -lh "$OUT_IMG" "$OUT_GZ"
md5 "$OUT_IMG" "$OUT_GZ"
