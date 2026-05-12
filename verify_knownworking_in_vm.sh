#!/bin/bash
set -euo pipefail

VM_HOST="${VM_HOST:-parallels@10.211.55.4}"
VM_SUDO_PASS="${VM_SUDO_PASS:-123wert}"
IMG="/media/psf/zaurus/codex-builds/current-sd-2632-opie-knownworking-20260510.img.gz"
WORK_BASE="/media/psf/zaurus/.codex-tmp"

ssh "$VM_HOST" "IMG='$IMG' WORK_BASE='$WORK_BASE' VM_SUDO_PASS='$VM_SUDO_PASS' bash -s" <<'EOF'
set -euo pipefail

WORK_BASE="${WORK_BASE:-/media/psf/zaurus/.codex-tmp}"
mkdir -p "$WORK_BASE"
WORK="$WORK_BASE/verify_knownworking"
rm -rf "$WORK"
mkdir -p "$WORK"
trap 'set +e; echo "$VM_SUDO_PASS" | sudo -S umount "$WORK/root" 2>/dev/null; echo "$VM_SUDO_PASS" | sudo -S losetup -d "$LOOP" 2>/dev/null; rm -rf "$WORK"' EXIT

gzip -dc "$IMG" > "$WORK/img"
LOOP=$(echo "$VM_SUDO_PASS" | sudo -S losetup --show -Pf "$WORK/img")
echo "LOOP=$LOOP"
echo "$VM_SUDO_PASS" | sudo -S mkdir -p "$WORK/root"
echo "$VM_SUDO_PASS" | sudo -S mount "${LOOP}p2" "$WORK/root"

echo "hostap.ko:"
echo "$VM_SUDO_PASS" | sudo -S md5sum "$WORK/root/lib/modules/2.6.32/kernel/drivers/net/wireless/hostap/hostap.ko"
echo "hostap_cs.ko:"
echo "$VM_SUDO_PASS" | sudo -S md5sum "$WORK/root/lib/modules/2.6.32/kernel/drivers/net/wireless/hostap/hostap_cs.ko"
echo "module cache files:"
echo "$VM_SUDO_PASS" | sudo -S find "$WORK/root/lib/modules/2.6.32" -maxdepth 1 -type f | sort
EOF
