#!/usr/bin/env bash
set -euo pipefail

ROOT=${ROOT:-/Users/ivangirya/Downloads/cacko-c3100}
VM=${VM:-parallels@10.211.55.4}
STAMP=${STAMP:-$(date +%Y%m%d-%H%M%S)}

BASE_IMG=${BASE_IMG:-$ROOT/codex-builds/current-sd-2632-opie-live-stage-20260511-133116.img}
KERNEL_SRC=${KERNEL_SRC:-$ROOT/built-modules/zImage-2.6.32-opie-acfix-rtc}
MODULES_TGZ=${MODULES_TGZ:-$ROOT/built-modules/modules-2.6.32-opie-acfix-rtc.tar.gz}
OUT_IMG=${OUT_IMG:-$ROOT/codex-builds/current-sd-2632-opie-live-stage-133116-rtc-test-$STAMP.img}
OUT_GZ=${OUT_GZ:-$OUT_IMG.gz}

[ -f "$BASE_IMG" ] || { echo "missing base image: $BASE_IMG" >&2; exit 1; }
[ -f "$KERNEL_SRC" ] || { echo "missing kernel: $KERNEL_SRC" >&2; exit 1; }
[ -f "$MODULES_TGZ" ] || { echo "missing modules: $MODULES_TGZ" >&2; exit 1; }

VM_BASE="/media/psf/zaurus/codex-builds/$(basename "$BASE_IMG")"
VM_KERNEL="/media/psf/zaurus/built-modules/$(basename "$KERNEL_SRC")"
VM_MODULES="/media/psf/zaurus/built-modules/$(basename "$MODULES_TGZ")"
VM_OUT="/media/psf/zaurus/codex-builds/$(basename "$OUT_IMG")"
VM_OUT_GZ="/media/psf/zaurus/codex-builds/$(basename "$OUT_GZ")"

ssh "$VM" "cat > /tmp/make-sd-133116-rtc-test.sh" <<EOF
#!/bin/bash
set -euo pipefail

BASE_IMG="$VM_BASE"
KERNEL_SRC="$VM_KERNEL"
MODULES_TGZ="$VM_MODULES"
OUT_IMG="$VM_OUT"
OUT_GZ="$VM_OUT_GZ"

BOOT_MNT=/mnt/codex-rtc-boot
ROOT_MNT=/mnt/codex-rtc-root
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

cp -f "\$KERNEL_SRC" "\$BOOT_MNT/zImage-2632"
mkdir -p "\$BOOT_MNT/boot"
cp -f "\$KERNEL_SRC" "\$BOOT_MNT/boot/zImage-2632"

rm -rf "\$ROOT_MNT/lib/modules/2.6.32"
tar xzf "\$MODULES_TGZ" -C "\$ROOT_MNT"
rm -f "\$ROOT_MNT"/lib/modules/2.6.32/modules.dep.bin \
      "\$ROOT_MNT"/lib/modules/2.6.32/modules.alias.bin \
      "\$ROOT_MNT"/lib/modules/2.6.32/modules.symbols.bin \
      "\$ROOT_MNT"/lib/modules/2.6.32/modules.builtin.bin \
      "\$ROOT_MNT"/lib/modules/2.6.32/modules.builtin.alias.bin

cat > "\$ROOT_MNT/etc/opie-rtc-test-release" <<REL
IMAGE=current-sd-2632-opie-live-stage-133116-rtc-test
BUILD_DATE=\$(date -u +%Y-%m-%dT%H:%M:%SZ)
BASE_IMAGE=\$BASE_IMG
KERNEL=\$KERNEL_SRC
MODULES=\$MODULES_TGZ
NOTES=RTC-only test kernel from confirmed #39 line, restoring rtc-class/hctosys/sa1100-rtc to match Cacko-era Spitz behavior.
REL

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

ssh "$VM" "chmod 755 /tmp/make-sd-133116-rtc-test.sh && printf '123wert\n' | sudo -S -p '' /tmp/make-sd-133116-rtc-test.sh"

echo "== Image ready =="
ls -lh "$OUT_IMG" "$OUT_GZ"
md5 "$OUT_IMG" "$OUT_GZ"
