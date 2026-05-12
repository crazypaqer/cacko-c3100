#!/bin/bash
set -euo pipefail

IMG="${1:-/media/psf/zaurus/codex-builds/current-sd-2632-opie-netstable-20260511.img.gz}"
WORK_BASE="${WORK_BASE:-/media/psf/zaurus/.codex-tmp}"
BOOT_MNT=/mnt/codex-netstable-boot
ROOT_MNT=/mnt/codex-netstable-root
LOOP=

cleanup() {
    set +e
    mountpoint -q "$BOOT_MNT" && umount "$BOOT_MNT"
    mountpoint -q "$ROOT_MNT" && umount "$ROOT_MNT"
    [ -n "${LOOP:-}" ] && losetup -d "$LOOP"
    rm -rf "$WORK"
}
trap cleanup EXIT

mkdir -p "$WORK_BASE" "$BOOT_MNT" "$ROOT_MNT"
WORK="$WORK_BASE/verify_netstable"
rm -rf "$WORK"
mkdir -p "$WORK"

gzip -dc "$IMG" > "$WORK/img"
LOOP="$(losetup -f --show -P "$WORK/img")"
mount "${LOOP}p1" "$BOOT_MNT"
mount "${LOOP}p2" "$ROOT_MNT"

echo "--- IMAGE ---"
md5sum "$WORK/img"
echo "--- BOOT CFG ---"
sed -n '1,40p' "$BOOT_MNT/boot.cfg"
echo "--- hostap md5 ---"
md5sum "$ROOT_MNT/lib/modules/2.6.32/kernel/drivers/net/wireless/hostap/hostap.ko"
echo "--- rc.local ---"
sed -n '1,120p' "$ROOT_MNT/etc/rc.local"
echo "--- inittab ---"
sed -n '1,80p' "$ROOT_MNT/etc/inittab"
echo "--- qpe-launch-host.sh ---"
sed -n '1,80p' "$ROOT_MNT/qpe-launch-host.sh"
echo "--- opie flags ---"
ls -l "$ROOT_MNT/etc/opie-disable-autostart" "$ROOT_MNT/etc/opie-keep-console"
echo "--- dropbear files ---"
ls -l "$ROOT_MNT/usr/sbin/dropbear" "$ROOT_MNT/usr/bin/dropbearkey" "$ROOT_MNT/usr/bin/dbclient" "$ROOT_MNT/usr/bin/dropbearconvert"
echo "--- dropbear default ---"
sed -n '1,80p' "$ROOT_MNT/etc/default/dropbear"
echo "--- dropbear init ---"
sed -n '1,160p' "$ROOT_MNT/etc/init.d/dropbear"
echo "--- rc ssh/dropbear ---"
find "$ROOT_MNT/etc" -maxdepth 2 \( -path '*/rc*.d/*dropbear' -o -path '*/rc*.d/*ssh*' -o -path '*/ssh/sshd_not_to_be_run' \) | sort
