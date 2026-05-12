#!/usr/bin/env bash
set -euo pipefail

export COPYFILE_DISABLE=1

SRC="${SRC:-codex-builds/opie-more-apps-20260511-105856}"
STAMP="${STAMP:-$(date +%Y%m%d-%H%M%S)}"
OUT="${OUT:-codex-builds/opie-apps-delta-$STAMP.tgz}"
TAR="${TAR:-$(command -v gtar || command -v tar)}"
STAGE="$(mktemp -d /tmp/zaurus-opie-apps-delta.XXXXXX)"
trap 'rm -rf "$STAGE"' EXIT

copy_file() {
  local src="$1" dst="$2"
  [ -e "$src" ] || return 0
  mkdir -p "$STAGE/$(dirname "$dst")"
  cp -aX "$src" "$STAGE/$dst"
}

copy_dir() {
  local src="$1" dst="$2"
  [ -d "$src" ] || return 0
  mkdir -p "$STAGE/$dst"
  COPYFILE_DISABLE=1 "$TAR" --exclude='._*' --exclude='.DS_Store' \
    -C "$src" -cf - . | COPYFILE_DISABLE=1 "$TAR" -C "$STAGE/$dst" -xf -
}

# Keep this package intentionally narrow: no qpe/qss/quicklauncher/libqte
# replacement. These apps were missing from the known-good live image, while
# the required shared libs are already present and md5-identical there.
for app in datebook todolist sysinfo; do
  copy_file "$SRC/bin/$app" "opt/QtPalmtop/bin/$app"
done

copy_file "$SRC/apps/1Pim/datebook.desktop" "opt/QtPalmtop/apps/1Pim/datebook.desktop"
copy_file "$SRC/apps/1Pim/todolist.desktop" "opt/QtPalmtop/apps/1Pim/todolist.desktop"
copy_file "$SRC/apps/Applications/sysinfo.desktop" "opt/QtPalmtop/apps/Applications/sysinfo.desktop"

copy_dir "$SRC/pics/datebook" "opt/QtPalmtop/pics/datebook"
copy_dir "$SRC/pics/todo" "opt/QtPalmtop/pics/todo"
copy_dir "$SRC/pics/sysinfo" "opt/QtPalmtop/pics/sysinfo"

# The legacy sysinfo binary still asks Opie resource lookup for historical
# image names outside pics/sysinfo/.
copy_file "opie-stage/opt/QtPalmtop/pics/system_icon.png" "opt/QtPalmtop/pics/system_icon.png"
copy_file "opie-stage/opt/QtPalmtop/pics/logo/opielogo.png" "opt/QtPalmtop/pics/logo/opielogo.png"
copy_file "opie-stage/opt/QtPalmtop/pics/logo/tux-logo.png" "opt/QtPalmtop/pics/logo/tux-logo.png"

find "$STAGE" -name '._*' -delete
find "$STAGE" -name '.DS_Store' -delete
xattr -cr "$STAGE" 2>/dev/null || true
find "$STAGE" -type f -path '*/opt/QtPalmtop/bin/*' -exec chmod 755 {} +
find "$STAGE" \( -type f -o -type d \) -exec touch -t 202001010000 {} +

mkdir -p "$(dirname "$OUT")"
COPYFILE_DISABLE=1 "$TAR" --owner=0 --group=0 --numeric-owner -czf "$OUT" -C "$STAGE" .
ls -lh "$OUT"
