#!/bin/bash
set -euo pipefail

BASE=/media/psf/zaurus/codex-builds
WORK=/tmp/zaurus-imgcmp
IMAGES=(
  current-sd-2632-single-short.img.gz
  sd-2632-ksafe-debian-minimal-20260510-2020.img.gz
  sd-2632-ksafe-debian-autowifi-acfix-20260510-1906.img.gz
)

cleanup() {
  set +e
  mountpoint -q "$WORK/m1" && umount "$WORK/m1"
  mountpoint -q "$WORK/m2" && umount "$WORK/m2"
  if [ -n "${LOOPDEV:-}" ]; then
    /usr/sbin/losetup -d "$LOOPDEV" 2>/dev/null || true
  fi
}
trap cleanup EXIT

rm -rf "$WORK"
mkdir -p "$WORK/m1" "$WORK/m2"

for image in "${IMAGES[@]}"; do
  LOOPDEV=
  RAW="$WORK/${image%.gz}"
  SRC="$BASE/$image"

  echo "=== $image ==="
  ls -lh "$SRC"
  gzip -dc "$SRC" > "$RAW"

  LOOPDEV=$(/usr/sbin/losetup -f --show -P "$RAW")
  mount -o ro "${LOOPDEV}p1" "$WORK/m1"
  mount -o ro "${LOOPDEV}p2" "$WORK/m2"

  echo "-- boot.cfg --"
  sed -n '1,80p' "$WORK/m1/boot.cfg" 2>/dev/null || echo "NO boot.cfg"

  echo "-- kernels --"
  for file in zImage-ksafe zImage-2632 boot/zImage-ksafe boot/zImage-2632 zImage-2420; do
    if [ -f "$WORK/m1/$file" ]; then
      md5sum "$WORK/m1/$file"
      ls -lh "$WORK/m1/$file"
    fi
  done

  echo "-- root markers --"
  for file in etc/ksafe-release root/autowifi.sh etc/inittab; do
    if [ -f "$WORK/m2/$file" ]; then
      echo "[$file]"
      sed -n '1,20p' "$WORK/m2/$file"
    fi
  done

  echo "-- top-level p1 --"
  ls -1 "$WORK/m1" | sed -n '1,40p'
  echo "-- top-level p2 --"
  ls -1 "$WORK/m2" | sed -n '1,40p'
  echo

  umount "$WORK/m1"
  umount "$WORK/m2"
  /usr/sbin/losetup -d "$LOOPDEV"
  LOOPDEV=
  rm -f "$RAW"
done
