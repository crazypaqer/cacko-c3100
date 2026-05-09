#!/bin/bash
set -euo pipefail

BASE=${BASE:-/Users/ivangirya/Downloads/cacko-c3100}
OUT_NAME=${OUT_NAME:-sd-update-direct-2632-nand}
OUT="$BASE/$OUT_NAME"
ARCHIVE="$BASE/codex-builds/${OUT_NAME}-20260509.tar.gz"
WORK=/tmp/zaurus-ksafe-updater-build
META_HANDHELD=${META_HANDHELD:-/tmp/meta-handheld}

# Sharp/OpenEmbedded updater flashes SL-Cxx00 kernels into the SMF logical
# kernel window starting at 0xe0000. Keep this guard conservative: the current
# 2.6.32 full kernels are larger and should not be blindly written there.
KERNEL_MAX=$((0x13c000))
KERNEL=${KERNEL:-"$BASE/built-modules/zImage-2.6.32-headfix-0003-device"}
MODULES=${MODULES:-"$BASE/built-modules/modules-2.6.32-headfix-0003-device.tar.gz"}
CONFIG=${CONFIG:-"$BASE/built-modules/config-2.6.32-headfix-0003-device"}
SYSMAP=${SYSMAP:-"$BASE/built-modules/System.map-2.6.32-headfix-0003-device"}
GTAR="$BASE/sd-update-kexecboot/gnu-tar"

for f in "$KERNEL" "$GTAR"; do
    if [ ! -s "$f" ]; then
        echo "Missing required file: $f" >&2
        exit 1
    fi
done

ksize=$(wc -c < "$KERNEL" | tr -d ' ')
if [ "$ksize" -gt "$KERNEL_MAX" ] && [ "${ALLOW_OVERSIZE_KERNEL:-0}" != "1" ]; then
    cat >&2 <<EOF
Refusing to create direct NAND flash payload.

Kernel: $KERNEL
Size:   $ksize bytes
Limit:  $KERNEL_MAX bytes (Sharp SL-Cxx00 updater kernel window)

This is expected for the current full 2.6.32 builds. Build a slim cold-boot
kernel first, or set ALLOW_OVERSIZE_KERNEL=1 only for a deliberate destructive
experiment after reviewing the SMF layout.
EOF
    exit 2
fi

if [ ! -d "$META_HANDHELD/.git" ]; then
    git clone --depth 1 https://git.openembedded.org/meta-handheld "$META_HANDHELD"
fi

if [ ! -x "$WORK/encdec-updater" ]; then
    echo "Missing encdec-updater at $WORK/encdec-updater" >&2
    echo "Run make_sd_update_ksafe_nand_pack.sh once to build it." >&2
    exit 1
fi

rm -rf "$OUT"
mkdir -p "$OUT" "$OUT/artifacts" "$BASE/codex-builds"

UPD_SRC="$WORK/updater-direct-2632-$OUT_NAME.sh"
cp -f "$META_HANDHELD/recipes-bsp/zaurus-utils/zaurus-updater/updater.sh" "$UPD_SRC"
sed -i.bak 's/ZAURUS_UPDATER_VERSION/2017.05-direct-2632/g' "$UPD_SRC"
python3 - "$UPD_SRC" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text()
module_func = r'''
install_direct_modules()
{
    MODTAR=$DATAPATH/modules-2.6.32.tgz
    if [ ! -e $MODTAR ]
    then
        return
    fi

    printf "%b\n" "$SEP\nInstalling 2.6.32 modules into NAND rootfs...\n$SEP"
    ROOTBLK=/dev/mtdblock$RO_MTD_NO
    if [ ! -e $ROOTBLK ]
    then
        mknod $ROOTBLK b 31 $RO_MTD_NO > /dev/null 2>&1
    fi

    mkdir -p $TMPPATH/rootmnt
    if mount -t jffs2 $ROOTBLK $TMPPATH/rootmnt > /dev/null 2>&1 || mount $ROOTBLK $TMPPATH/rootmnt > /dev/null 2>&1
    then
        rm -rf $TMPPATH/rootmnt/lib/modules/2.6.32
        mkdir -p $TMPPATH/rootmnt/lib/modules
        gzip -dc $MODTAR | (cd $TMPPATH/rootmnt && $TARBIN xf -)
        sync
        umount $TMPPATH/rootmnt > /dev/null 2>&1
        printf "%b\n" "Modules installed."
    else
        printf "%b\n" "ERROR: could not mount NAND rootfs for modules."
    fi
}

'''
marker = "\n### Check model ###"
if marker not in text:
    raise SystemExit("model marker not found in updater source")
text = text.replace(marker, "\n" + module_func + "### Check model ###", 1)
needle = "check_partitions\n\nmkdir -p $TMPPATH"
replacement = """check_partitions

printf "%b\\n" "$SEP\\nDIRECT 2.6.32 kernel flash.\\nThis writes the Sharp SMF\\nkernel slot, no kexecboot.\\nUse only with recovery DBK ready.\\n$SEP"
partition_manager

mkdir -p $TMPPATH"""
if needle not in text:
    raise SystemExit("patch anchor not found in updater source")
text = text.replace(needle, replacement, 1)
exit_marker = "\n# reboot\nexit 0"
if exit_marker not in text:
    raise SystemExit("exit marker not found in updater source")
text = text.replace(exit_marker, "\ninstall_direct_modules\n\n# reboot\nexit 0", 1)
path.write_text(text)
PY

cp -f "$UPD_SRC" "$OUT/updater.sh.decoded"
cp -f "$UPD_SRC" "$OUT/updater.sh"
"$WORK/encdec-updater" -c "$OUT/updater.sh"

# The updater scans zImage before zImage.bin. Keep only zImage.bin here so this
# package cannot accidentally install kexecboot.
cp -f "$KERNEL" "$OUT/zImage.bin"
cp -f "$GTAR" "$OUT/gnu-tar"
if [ -s "$MODULES" ]; then
    cp -f "$MODULES" "$OUT/artifacts/"
    cp -f "$MODULES" "$OUT/modules-2.6.32.tgz"
fi
[ -s "$CONFIG" ] && cp -f "$CONFIG" "$OUT/artifacts/"
[ -s "$SYSMAP" ] && cp -f "$SYSMAP" "$OUT/artifacts/"

cat >"$OUT/README.txt" <<EOF
DIRECT 2.6.32 NAND KERNEL UPDATE PACK
=====================================

Purpose
-------

This is the production-style path: no kexecboot, no boot.cfg, no SD kernel
menu. The Sharp Maintenance Menu updater writes zImage.bin into the normal
SL-C3100 SMF kernel area, the same mechanism used by Cacko/OpenEmbedded.

Payload
-------

  updater.sh          encoded Sharp updater script
  updater.sh.decoded  readable source used to create updater.sh
  zImage.bin          kernel flashed to SMF offset 0xe0000
  gnu-tar             required by the common updater on SL-C3100
  artifacts/          config/System.map/modules copy for debugging

If modules-2.6.32.tgz is present, updater.sh also mounts the NAND rootfs and
installs it into /lib/modules/2.6.32 after flashing the kernel. artifacts/ keeps
debug copies of config/System.map/modules.

Selected kernel
---------------

  $KERNEL

Kernel size: $ksize bytes
Updater kernel window: $KERNEL_MAX bytes

Important
---------

This package is only safe if zImage.bin is <= the updater kernel window. Current
full 2.6.32 builds are too large, so this script normally refuses to create the
pack until we build a slim cold-boot kernel.

Why direct boot now?
--------------------

kexecboot was useful while 2.6.32 did not cold-boot and we needed fast recovery
and SD-based test selection. It is not the final product path. The final ROM
should boot a predetermined kernel/rootfs directly from NAND like Cacko.

Recovery
--------

Keep SYSTC310.DBK recovery media ready. If direct kernel flashing breaks boot,
restore from the D+M+Power service menu with NAND Flash Restore.
EOF

chmod 0755 "$OUT/updater.sh" "$OUT/updater.sh.decoded" "$OUT/zImage.bin" "$OUT/gnu-tar"

tar czf "$ARCHIVE" -C "$BASE" "$(basename "$OUT")"

echo "Created:"
echo "  $OUT"
echo "  $ARCHIVE"
du -sh "$OUT" "$ARCHIVE"
