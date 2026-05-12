#!/usr/bin/env bash
set -euo pipefail
export COPYFILE_DISABLE=1

STAMP="${STAMP:-$(date +%Y%m%d-%H%M%S)}"
OUT="${OUT:-codex-builds/opie-delta-$STAMP.tgz}"
STAGE="$(mktemp -d /tmp/zaurus-opie-delta.XXXXXX)"
TAR="${TAR:-$(command -v gtar || command -v tar)}"
trap 'rm -rf "$STAGE"' EXIT

mkdir -p "$STAGE"

copy_tree() {
  src="$1"
  dst="$2"
  [ -d "$src" ] || return 0
  mkdir -p "$STAGE/$dst"
  COPYFILE_DISABLE=1 "$TAR" --exclude='._*' --exclude='.DS_Store' -C "$src" -cf - . | COPYFILE_DISABLE=1 "$TAR" -C "$STAGE/$dst" -xf -
}

# Opie runtime and settings. Keep this delta focused on GUI/runtime files, not
# full rootfs images, so it can be applied over SSH in seconds.
copy_tree "opie-stage/opt/QtPalmtop" "opt/QtPalmtop"
copy_tree "opie-stage/home/zaurus/Settings" "home/zaurus/Settings"
copy_tree "opie-stage/usr/lib/ts0" "usr/lib/ts0"
copy_tree "opie-stage/usr/sbin" "usr/sbin"
copy_tree "opie-stage/etc/hotplug/firmware" "etc/hotplug/firmware"

for f in \
  opie-stage/etc/ts.conf \
  opie-stage/etc/pointercal \
  opie-stage/etc/inittab \
  opie-stage/usr/lib/libts-0.0.so.0.1.1 \
  opie-stage/usr/lib/libts.so \
  opie-stage/usr/lib/libts.so.0
do
  [ -e "$f" ] || continue
  mkdir -p "$STAGE/$(dirname "${f#opie-stage/}")"
  cp -aX "$f" "$STAGE/${f#opie-stage/}"
done

copy_tree "tools/rootfs-overlays/opie-experimental" "."

find "$STAGE" -name '._*' -delete
find "$STAGE" -name '.DS_Store' -delete
xattr -cr "$STAGE" 2>/dev/null || true
find "$STAGE" -type f \( -path '*/usr/local/sbin/*' -o -name '*.sh' -o -path '*/etc/init.d/*' \) -exec chmod 755 {} +
chmod 755 "$STAGE/qpe-launch-host.sh" 2>/dev/null || true
# The Zaurus RTC can lag behind the Mac; fixed mtimes keep GNU tar quiet on
# extraction and avoid confusing old init scripts.
find "$STAGE" \( -type f -o -type d \) -exec touch -t 202001010000 {} +

mkdir -p "$(dirname "$OUT")"
COPYFILE_DISABLE=1 "$TAR" --owner=0 --group=0 --numeric-owner -czf "$OUT" -C "$STAGE" .
ls -lh "$OUT"
