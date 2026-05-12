#!/usr/bin/env bash
set -euo pipefail

ROOT_DEV="${1:-/dev/rdisk6s2}"
STAGE="${2:-codex-builds/rootfs-repair-v2-20260510}"

if [[ ! -d "$STAGE" ]]; then
  echo "missing repair stage: $STAGE" >&2
  exit 1
fi

DEBUGFS="${DEBUGFS:-}"
if [[ -z "$DEBUGFS" ]]; then
  if [[ -x /usr/local/Cellar/e2fsprogs/1.47.4/sbin/debugfs ]]; then
    DEBUGFS=/usr/local/Cellar/e2fsprogs/1.47.4/sbin/debugfs
  elif command -v debugfs >/dev/null 2>&1; then
    DEBUGFS="$(command -v debugfs)"
  else
    echo "debugfs not found; install e2fsprogs first" >&2
    exit 1
  fi
fi

if [[ ! -e "$ROOT_DEV" ]]; then
  echo "root device not found: $ROOT_DEV" >&2
  exit 1
fi

cmds="$(mktemp /tmp/zaurus-repair-debugfs.XXXXXX)"
trap 'rm -f "$cmds"' EXIT

{
  echo "mkdir /etc"
  echo "mkdir /etc/ssh"
  echo "mkdir /etc/wpa_supplicant"
  echo "mkdir /etc/init.d"
  echo "mkdir /etc/rc2.d"
  echo "mkdir /etc/rc3.d"
  echo "mkdir /etc/rc4.d"
  echo "mkdir /etc/rc5.d"
  echo "mkdir /root"
  echo "mkdir /usr"
  echo "mkdir /usr/local"
  echo "mkdir /usr/local/sbin"
  echo "mkdir /home"
  echo "mkdir /home/zaurus"
  echo "mkdir /home/zaurus/Settings"
  echo "mkdir /lib"
  echo "mkdir /lib/modules"
  echo "mkdir /lib/modules/2.6.32"
} >"$cmds"

while IFS= read -r -d '' dir; do
  rel="${dir#$STAGE}"
  [[ -z "$rel" ]] && continue
  echo "mkdir $rel" >>"$cmds"
done < <(find "$STAGE" -type d -print0 | sort -z)

while IFS= read -r -d '' file; do
  rel="${file#$STAGE}"
  mode="$(stat -f '%OLp' "$file")"
  echo "rm $rel" >>"$cmds"
  echo "write $PWD/$file $rel" >>"$cmds"
  echo "sif $rel mode 0100$mode" >>"$cmds"
  echo "sif $rel uid 0" >>"$cmds"
  echo "sif $rel gid 0" >>"$cmds"
done < <(find "$STAGE" -type f -print0 | sort -z)

# These links normally already exist in the Debian rootfs. Recreate only the
# rc.local runlevel links we depend on; errors are harmless if debugfs sees an
# existing inode.
{
  echo "rm /lib/modules/2.6.32/modules.dep.bin"
  echo "rm /lib/modules/2.6.32/modules.alias.bin"
  echo "rm /lib/modules/2.6.32/modules.symbols.bin"
  echo "rm /lib/modules/2.6.32/modules.builtin.bin"
  echo "rm /lib/modules/2.6.32/modules.builtin.alias.bin"
  echo "rm /etc/rc2.d/S02ssh"
  echo "rm /etc/rc3.d/S02ssh"
  echo "rm /etc/rc4.d/S02ssh"
  echo "rm /etc/rc5.d/S02ssh"
  echo "rm /etc/rc2.d/S02ssh.disabled"
  echo "rm /etc/rc3.d/S02ssh.disabled"
  echo "rm /etc/rc4.d/S02ssh.disabled"
  echo "rm /etc/rc5.d/S02ssh.disabled"
  echo "rm /etc/rc2.d/S99rc.local"
  echo "symlink /etc/rc2.d/S99rc.local ../init.d/rc.local"
  echo "rm /etc/rc3.d/S99rc.local"
  echo "symlink /etc/rc3.d/S99rc.local ../init.d/rc.local"
  echo "rm /etc/rc4.d/S99rc.local"
  echo "symlink /etc/rc4.d/S99rc.local ../init.d/rc.local"
  echo "rm /etc/rc5.d/S99rc.local"
  echo "symlink /etc/rc5.d/S99rc.local ../init.d/rc.local"
} >>"$cmds"

echo "Applying repair stage '$STAGE' to '$ROOT_DEV' with $DEBUGFS"
sudo "$DEBUGFS" -w -f "$cmds" "$ROOT_DEV"
sync
echo "Repair applied. Eject the SD before removing it."
