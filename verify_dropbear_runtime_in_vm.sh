#!/bin/bash
set -euo pipefail

IMG="${1:-/media/psf/zaurus/codex-builds/current-sd-2632-opie-netstable-20260511.img.gz}"
WORK_BASE="${WORK_BASE:-/media/psf/zaurus/.codex-tmp}"
ROOT_MNT=/mnt/codex-db-root
LOOP=

cleanup() {
    set +e
    mountpoint -q "$ROOT_MNT" && umount "$ROOT_MNT"
    [ -n "${LOOP:-}" ] && losetup -d "$LOOP"
    rm -rf "$WORK"
}
trap cleanup EXIT

mkdir -p "$WORK_BASE" "$ROOT_MNT"
WORK="$WORK_BASE/check_dropbear_runtime"
rm -rf "$WORK"
mkdir -p "$WORK"

gzip -dc "$IMG" > "$WORK/img"
LOOP="$(losetup -f --show -P "$WORK/img")"
mount "${LOOP}p2" "$ROOT_MNT"

echo "--- runtime bits ---"
ls -l \
  "$ROOT_MNT/usr/sbin/dropbear" \
  "$ROOT_MNT/usr/bin/dropbearkey" \
  "$ROOT_MNT/usr/bin/dbclient" \
  "$ROOT_MNT/etc/init.d/dropbear" \
  "$ROOT_MNT/etc/default/dropbear" \
  "$ROOT_MNT/etc/ssh/sshd_not_to_be_run" \
  "$ROOT_MNT/sbin/start-stop-daemon"

echo "--- runtime dirs/links ---"
ls -ld \
  "$ROOT_MNT/etc/dropbear" \
  "$ROOT_MNT/var/run" \
  "$ROOT_MNT/etc/rc2.d/S20dropbear" \
  "$ROOT_MNT/etc/rc3.d/S20dropbear" \
  "$ROOT_MNT/etc/rc4.d/S20dropbear" \
  "$ROOT_MNT/etc/rc5.d/S20dropbear"
