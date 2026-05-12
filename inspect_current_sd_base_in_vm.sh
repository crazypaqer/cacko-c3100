#!/bin/bash
set -euo pipefail

IMG="${1:-/media/psf/zaurus/current-sd.img}"
BOOT_MNT=/mnt/codex-base-boot
ROOT_MNT=/mnt/codex-base-root
LOOP=

cleanup() {
    set +e
    mountpoint -q "$BOOT_MNT" && umount "$BOOT_MNT"
    mountpoint -q "$ROOT_MNT" && umount "$ROOT_MNT"
    [ -n "${LOOP:-}" ] && losetup -d "$LOOP"
}
trap cleanup EXIT

mkdir -p "$BOOT_MNT" "$ROOT_MNT"
LOOP="$(losetup -f --show -P "$IMG")"
mount "${LOOP}p1" "$BOOT_MNT"
mount "${LOOP}p2" "$ROOT_MNT"

echo "--- BOOT CFG ---"
sed -n '1,120p' "$BOOT_MNT/boot/boot.cfg"

echo "--- /etc/network/interfaces ---"
sed -n '1,220p' "$ROOT_MNT/etc/network/interfaces"

echo "--- /etc/network if-*.d ---"
find "$ROOT_MNT/etc/network" -maxdepth 2 -type f | sort

echo "--- wifi/init references ---"
rg -n "wlan0|wpa_supplicant|ifup|dhclient|dropbear|sshd|pcmcia|hostap|wireless" \
  "$ROOT_MNT/etc" "$ROOT_MNT/root" "$ROOT_MNT/usr/local" "$ROOT_MNT/etc/init.d" \
  -g '!*/usr/share/**' | sed -n '1,260p'

echo "--- ifstate ---"
cat "$ROOT_MNT/etc/network/ifstate" 2>/dev/null || true

echo "--- wpa files ---"
find "$ROOT_MNT/etc/wpa_supplicant" -maxdepth 2 -type f 2>/dev/null | sort | while read -r f; do
  echo "### $f"
  sed -n '1,120p' "$f"
done
