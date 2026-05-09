#!/bin/bash
set -euo pipefail

IMG="${1:?usage: verify_usbnet_image.sh IMAGE}"

export PATH=/usr/sbin:/sbin:/usr/bin:/bin

BOOT_MNT=/mnt/usbfix1
ROOT_MNT=/mnt/usbfix2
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

echo "--- BOOTCFG ---"
sed -n '1,80p' "$BOOT_MNT/boot/boot.cfg"

echo "--- KERNEL ---"
ls -lh "$BOOT_MNT/boot/zImage-3113"

echo "--- HELPERS ---"
ls -l \
    "$ROOT_MNT/usr/local/bin/usbnet" \
    "$ROOT_MNT/usr/local/bin/wopen" \
    "$ROOT_MNT/usr/local/bin/wwpa" \
    "$ROOT_MNT/usr/local/bin/nethelp" \
    "$ROOT_MNT/usr/local/bin/apm" \
    "$ROOT_MNT/usr/local/bin/pm-suspend" \
    "$ROOT_MNT/usr/local/bin/pm-hibernate"

echo "--- INTERFACES ---"
sed -n '1,160p' "$ROOT_MNT/etc/network/interfaces"

echo "--- WPA HOME_GUEST ---"
sed -n '1,40p' "$ROOT_MNT/etc/wpa_supplicant/wpa_supplicant-home_guest.conf"

echo "--- NET README ---"
sed -n '1,80p' "$ROOT_MNT/root/NET-README.txt"
