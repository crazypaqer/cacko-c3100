#!/usr/bin/env bash
set -euo pipefail

export COPYFILE_DISABLE=1

SRC="${SRC:-codex-builds/opie-settings-bundle-20260510-172734}"
DESKTOP_SRC="${DESKTOP_SRC:-opie-stage/opt/QtPalmtop/apps/Settings}"
STAMP="${STAMP:-$(date +%Y%m%d-%H%M%S)}"
OUT="${OUT:-codex-builds/opie-settings-delta-$STAMP.tgz}"
TAR="${TAR:-$(command -v gtar || command -v tar)}"
STAGE="$(mktemp -d /tmp/zaurus-opie-settings-delta.XXXXXX)"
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

# Settings/control panel utilities only. Avoid replacing qpe/libqte.
#
# `appearance` is currently excluded from the launcher: on the live SL-C3100 it
# appears to kill or wedge qpe when started. Keep the binary buildable, but do
# not expose the applet until it is debugged separately.
for app in doctab language launchersettings mediummount security sound; do
  copy_file "$SRC/bin/$app" "opt/QtPalmtop/bin/$app"
  copy_file "$DESKTOP_SRC/$app.desktop" "opt/QtPalmtop/apps/Settings/$app.desktop"
done

copy_file "$SRC/bin/appearance" "opt/QtPalmtop/bin/appearance"

# qcop is a tiny but important service tool for refreshing/reconfiguring Opie.
copy_file "codex-builds/opie-system-tools-20260510-180623/bin/qcop" "opt/QtPalmtop/bin/qcop"

for pics in appearance doctab language launchersettings mediummount security sound sshkeys networksettings networksettings2; do
  copy_dir "$SRC/pics/$pics" "opt/QtPalmtop/pics/$pics"
done

# Several legacy desktop files refer to root-level icons, while the newer Opie
# resource tree stores them in subdirectories. Carry root aliases to avoid blank
# icons without editing every historical desktop file.
for icon in Appearance Language Sound Security Clock; do
  copy_file "opie-stage/opt/QtPalmtop/pics/$icon.png" "opt/QtPalmtop/pics/$icon.png"
done
copy_file "opie-stage/opt/QtPalmtop/pics/calibrate/Calibrate.png" "opt/QtPalmtop/pics/Calibrate.png"
copy_file "QtPalmtop/pics144/konsole/Terminal.png" "opt/QtPalmtop/pics/konsole/Terminal.png"

find "$STAGE" -name '._*' -delete
find "$STAGE" -name '.DS_Store' -delete
xattr -cr "$STAGE" 2>/dev/null || true
find "$STAGE" -type f -path '*/opt/QtPalmtop/bin/*' -exec chmod 755 {} +
find "$STAGE" \( -type f -o -type d \) -exec touch -t 202001010000 {} +

mkdir -p "$(dirname "$OUT")"
COPYFILE_DISABLE=1 "$TAR" --owner=0 --group=0 --numeric-owner -czf "$OUT" -C "$STAGE" .
ls -lh "$OUT"
