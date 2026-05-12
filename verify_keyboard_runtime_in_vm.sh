#!/bin/bash
set -euo pipefail

IMG="${1:-/media/psf/zaurus/codex-builds/current-sd-2632-opie-netstable-20260511.img.gz}"
WORK_BASE="${WORK_BASE:-/media/psf/zaurus/.codex-tmp}"
ROOT_MNT=/mnt/codex-kbd-root
LOOP=

cleanup() {
    set +e
    mountpoint -q "$ROOT_MNT" && umount "$ROOT_MNT"
    [ -n "${LOOP:-}" ] && losetup -d "$LOOP"
    rm -rf "$WORK"
}
trap cleanup EXIT

mkdir -p "$WORK_BASE" "$ROOT_MNT"
WORK="$WORK_BASE/check_keyboard_runtime"
rm -rf "$WORK"
mkdir -p "$WORK"

gzip -dc "$IMG" > "$WORK/img"
LOOP="$(losetup -f --show -P "$WORK/img")"
mount "${LOOP}p2" "$ROOT_MNT"

echo "--- keymap files ---"
find "$ROOT_MNT/usr/share/keymaps" -maxdepth 3 -type f 2>/dev/null | sort | sed -n '1,120p'
echo "--- console setup refs ---"
find "$ROOT_MNT/etc" -maxdepth 3 -type f | while read -r f; do
  case "$f" in
    */console-setup/*|*/default/keyboard|*/default/console-setup|*/init.d/keymap*|*/init.d/console-setup)
      echo "### $f"
      sed -n '1,120p' "$f"
      ;;
  esac
done
