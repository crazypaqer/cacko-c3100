#!/usr/bin/env bash
set -euo pipefail

ROOT=${ROOT:-/Users/ivangirya/Downloads/cacko-c3100}
VM=${VM:-parallels@10.211.55.4}
STAMP=${STAMP:-$(date +%Y%m%d-%H%M%S)}

BASE_IMG=${BASE_IMG:-$ROOT/codex-builds/current-sd-2632-opie-live-stage-20260511-133116.img}
DELTA=${DELTA:-$ROOT/codex-builds/opie-delta-vt7-prismfw-usbserial-$STAMP.tgz}
OUT_IMG=${OUT_IMG:-$ROOT/codex-builds/current-sd-2632-opie-live-stage-133116-vt7-prismfw-usbserial-$STAMP.img}
OUT_GZ=${OUT_GZ:-$OUT_IMG.gz}

[ -f "$BASE_IMG" ] || { echo "missing base image: $BASE_IMG" >&2; exit 1; }

echo "== Building fresh Opie delta from current opie-stage =="
OUT="$DELTA" "$ROOT/make_opie_delta.sh"
[ -f "$DELTA" ] || { echo "failed to build delta: $DELTA" >&2; exit 1; }
ls -lh "$DELTA"

VM_BASE="/media/psf/zaurus/codex-builds/$(basename "$BASE_IMG")"
VM_DELTA="/media/psf/zaurus/codex-builds/$(basename "$DELTA")"
VM_OUT="/media/psf/zaurus/codex-builds/$(basename "$OUT_IMG")"
VM_OUT_GZ="/media/psf/zaurus/codex-builds/$(basename "$OUT_GZ")"

ssh "$VM" "cat > /tmp/make-sd-133116-vt7-prismfw-usbserial.sh" <<EOF
#!/bin/bash
set -euo pipefail

BASE_IMG="$VM_BASE"
DELTA="$VM_DELTA"
OUT_IMG="$VM_OUT"
OUT_GZ="$VM_OUT_GZ"

BOOT_MNT=/mnt/codex-133116-usbserial-boot
ROOT_MNT=/mnt/codex-133116-usbserial-root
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

if [ -f "\$ROOT_MNT/etc/default/zaurus-usb-gadget" ]; then
    sed -i 's/^USB_GADGET_BOOT_MODE=.*/USB_GADGET_BOOT_MODE=serial/' \
        "\$ROOT_MNT/etc/default/zaurus-usb-gadget"
else
    mkdir -p "\$ROOT_MNT/etc/default"
    cat > "\$ROOT_MNT/etc/default/zaurus-usb-gadget" <<'CFG'
USB_GADGET_BOOT_MODE=serial
USB_GADGET_STORAGE_DEV=/dev/sda3
USB_GADGET_STORAGE_RO=1
USB_GADGET_DEV_ADDR=02:00:00:00:02:32
USB_GADGET_HOST_ADDR=02:00:00:00:02:31
USB_GADGET_RNDIS_IP=192.168.7.2
USB_GADGET_EEM_IP=192.168.7.2
USB_GADGET_ECM_IP=192.168.129.201
CFG
fi

cat > "\$ROOT_MNT/etc/opie-live-stage-release" <<REL
IMAGE=current-sd-2632-opie-live-stage-133116-vt7-prismfw-usbserial
BUILD_DATE=\$(date -u +%Y-%m-%dT%H:%M:%SZ)
BASE_IMAGE=\$BASE_IMG
DELTA=\$DELTA
NOTES=Known-good 133116 kernel/userspace base plus VT7 Opie launch, Prism2 firmware loader, and persistent USB serial fallback on ttyGS0.
USB_BOOT_MODE=serial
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

ssh "$VM" "chmod 755 /tmp/make-sd-133116-vt7-prismfw-usbserial.sh && printf '123wert\n' | sudo -S -p '' /tmp/make-sd-133116-vt7-prismfw-usbserial.sh"

echo "== Image ready =="
ls -lh "$OUT_IMG" "$OUT_GZ"
md5 "$OUT_IMG" "$OUT_GZ"
