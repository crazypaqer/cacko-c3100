#!/usr/bin/env bash
set -euo pipefail

ROOT="/Users/ivangirya/Downloads/cacko-c3100"
VM="${VM:-parallels@10.211.55.4}"
STAMP="${STAMP:-$(date +%Y%m%d-%H%M%S)}"

BASE_IMG="${BASE_IMG:-$ROOT/codex-builds/current-sd-2632-opie-knownworking-netfix-noopie-20260511.img}"
OVERLAY_TGZ="${OVERLAY_TGZ:-$ROOT/codex-builds/live-device-overlay-$STAMP.tgz}"
OUT_IMG="${OUT_IMG:-$ROOT/codex-builds/current-sd-2632-opie-live-rollback-$STAMP.img}"
OUT_GZ="${OUT_GZ:-$OUT_IMG.gz}"

LIVE_HOST="${LIVE_HOST:-root@192.168.4.191}"
LIVE_PASS="${LIVE_PASS:-zaurus}"
SKIP_CAPTURE="${SKIP_CAPTURE:-0}"

for f in "$BASE_IMG"; do
    [ -f "$f" ] || { echo "missing base image: $f" >&2; exit 1; }
done

if [ "$SKIP_CAPTURE" != "1" ]; then
    echo "== Capturing live overlay from $LIVE_HOST =="
    sshpass -p "$LIVE_PASS" ssh \
        -o StrictHostKeyChecking=no \
        -o UserKnownHostsFile=/dev/null \
        "$LIVE_HOST" \
        'tar czf - \
            /opt/QtPalmtop \
            /home/zaurus/Settings \
            /usr/lib/ts0 \
            /usr/lib/libts-0.0.so.0.1.1 \
            /usr/lib/libts.so \
            /usr/lib/libts.so.0 \
            /usr/local/sbin \
            /etc/rc.local \
            /etc/inittab \
            /etc/ts.conf \
            /etc/pointercal \
            /etc/zaurus-build-flavor \
            /root/autowifi.sh \
            /qpe-launch-host.sh' > "$OVERLAY_TGZ"
fi

[ -f "$OVERLAY_TGZ" ] || { echo "missing overlay tar: $OVERLAY_TGZ" >&2; exit 1; }
ls -lh "$OVERLAY_TGZ"

VM_BASE="/media/psf/zaurus/codex-builds/$(basename "$BASE_IMG")"
VM_OVERLAY="/media/psf/zaurus/codex-builds/$(basename "$OVERLAY_TGZ")"
VM_OUT="/media/psf/zaurus/codex-builds/$(basename "$OUT_IMG")"
VM_OUT_GZ="/media/psf/zaurus/codex-builds/$(basename "$OUT_GZ")"

echo "== Building rollback image in VM =="
ssh "$VM" "cat > /tmp/make-live-rollback-image.sh" <<EOF
#!/bin/bash
set -euo pipefail

BASE_IMG="$VM_BASE"
OVERLAY_TGZ="$VM_OVERLAY"
OUT_IMG="$VM_OUT"
OUT_GZ="$VM_OUT_GZ"
STAMP="$STAMP"

BOOT_MNT=/mnt/codex-live-rollback-boot
ROOT_MNT=/mnt/codex-live-rollback-root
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

tar xzf "\$OVERLAY_TGZ" -C "\$ROOT_MNT"

cat > "\$ROOT_MNT/etc/opie-live-rollback-release" <<REL
IMAGE=current-sd-2632-opie-live-rollback
BUILD_DATE=\$(date -u +%Y-%m-%dT%H:%M:%SZ)
BASE_IMAGE=\$BASE_IMG
OVERLAY=\$OVERLAY_TGZ
SOURCE_DEVICE=$LIVE_HOST
NOTES=Live rollback image captured from device over SSH and overlaid onto knownworking-netfix-noopie base.
REL

chown root:root "\$ROOT_MNT/etc/opie-live-rollback-release"
chmod 0644 "\$ROOT_MNT/etc/opie-live-rollback-release"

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

ssh "$VM" "chmod 755 /tmp/make-live-rollback-image.sh && printf '123wert\n' | sudo -S -p '' /tmp/make-live-rollback-image.sh"

echo "== Rollback image ready =="
ls -lh "$OUT_IMG" "$OUT_GZ"
