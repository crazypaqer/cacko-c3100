#!/bin/bash
set -euo pipefail

BASE=/Users/ivangirya/Downloads/cacko-c3100
OUT="$BASE/sd-update-ksafe-nand"
ARCHIVE="$BASE/codex-builds/sd-update-ksafe-nand-20260509.tar.gz"
WORK=/tmp/zaurus-ksafe-updater-build

KEXEC_SRC="$BASE/sd-update-kexecboot"
KFB="$BASE/built-modules/zImage-2.6.32-headfix-0003-device-ksafe-mfp-fb"
KNOFB="$BASE/built-modules/zImage-2.6.32-headfix-0003-device-ksafe-mfp-nofb"
K2420="$BASE/sd-test-boot/boot/zImage-2420"
META_HANDHELD=${META_HANDHELD:-/tmp/meta-handheld}
SURVIVE_URL=${SURVIVE_URL:-http://distro.ibiblio.org/pub/linux/distributions/pdaxrom/download/1.1.0beta4/src/survive-1.1.0.tar.bz2}

for f in "$KEXEC_SRC/zImage" "$KEXEC_SRC/gnu-tar" "$KFB" "$KNOFB" "$K2420"; do
    if [ ! -s "$f" ]; then
        echo "Missing required file: $f" >&2
        exit 1
    fi
done

if [ ! -d "$META_HANDHELD/.git" ]; then
    git clone --depth 1 https://git.openembedded.org/meta-handheld "$META_HANDHELD"
fi

mkdir -p "$WORK"
if [ ! -x "$WORK/encdec-updater" ]; then
    curl -L -o "$WORK/survive-1.1.0.tar.bz2" "$SURVIVE_URL"
    tar xf "$WORK/survive-1.1.0.tar.bz2" -C "$WORK"
    cc -O2 -Wno-error=implicit-function-declaration -Wno-implicit-function-declaration \
        -o "$WORK/encdec-updater" "$WORK/survive-1.1.0/encsh.c"
fi

rm -rf "$OUT"
mkdir -p "$OUT/boot" "$BASE/codex-builds"

# Stage 0: Cacko-compatible SD update payload. This installs kexecboot into NAND.
# We use the open zaurus-updater source rather than the opaque historical binary
# so the user gets an explicit Partition Manager prompt before flashing.
UPD_SRC="$WORK/updater-ksafe.sh"
cp -f "$META_HANDHELD/recipes-bsp/zaurus-utils/zaurus-updater/updater.sh" "$UPD_SRC"
sed -i.bak 's/ZAURUS_UPDATER_VERSION/2017.05-ksafe-nand/g' "$UPD_SRC"
python3 - "$UPD_SRC" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text()
needle = "check_partitions\n\nmkdir -p $TMPPATH"
replacement = """check_partitions

printf "%b\\n" "$SEP\\nKSAFE installer note:\\nPartition Manager can resize\\nSharp NAND root/home.\\nResize exits and requires reboot;\\nrun updater again to flash.\\n$SEP"
partition_manager

mkdir -p $TMPPATH"""
if needle not in text:
    raise SystemExit("patch anchor not found in updater source")
text = text.replace(needle, replacement, 1)
path.write_text(text)
PY
cp -f "$UPD_SRC" "$OUT/updater.sh.decoded"
cp -f "$UPD_SRC" "$OUT/updater.sh"
"$WORK/encdec-updater" -c "$OUT/updater.sh"

cp -f "$KEXEC_SRC/zImage" "$OUT/zImage"
cp -f "$KEXEC_SRC/gnu-tar" "$OUT/gnu-tar"
chmod 0755 "$OUT/updater.sh" "$OUT/updater.sh.decoded" "$OUT/zImage" "$OUT/gnu-tar"

# Stage 1: kexecboot payload on the same card. These are file-copy based and
# avoid a large raw SD image.
cp -f "$KFB" "$OUT/zImage-ksafe"
cp -f "$KFB" "$OUT/boot/zImage-ksafe"
cp -f "$KNOFB" "$OUT/zImage-ksafe-nofb"
cp -f "$KNOFB" "$OUT/boot/zImage-ksafe-nofb"
cp -f "$K2420" "$OUT/zImage-2420"
cp -f "$K2420" "$OUT/boot/zImage-2420"

cat >"$OUT/boot.cfg" <<'EOF'
LABEL=KSAFE Debian SD AutoWiFi emergency (recommended)
KERNEL=/zImage-ksafe
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/root/autowifi.sh spitz_kexec_safe=1 console=ttyS2,115200n8 loglevel=8 ignore_loglevel printk.time=1

LABEL=KSAFE Debian SD normal init
KERNEL=/zImage-ksafe
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/sbin/init spitz_kexec_safe=1 console=ttyS2,115200n8 loglevel=8 ignore_loglevel printk.time=1

LABEL=KSAFE Debian SD shell recovery (tty1)
KERNEL=/zImage-ksafe
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/bin/sh spitz_kexec_safe=1 console=ttyS2,115200n8 console=tty1 fbcon=rotate:1 loglevel=8 ignore_loglevel printk.time=1

LABEL=KSAFE Cacko NAND normal init
KERNEL=/zImage-ksafe
APPEND=root=/dev/mtdblock2 rootfstype=jffs2 ro init=/sbin/init spitz_kexec_safe=1 console=ttyS2,115200n8 loglevel=8 ignore_loglevel printk.time=1

LABEL=KSAFE Cacko NAND shell recovery
KERNEL=/zImage-ksafe
APPEND=root=/dev/mtdblock2 rootfstype=jffs2 ro init=/bin/sh spitz_kexec_safe=1 console=ttyS2,115200n8 console=tty1 fbcon=rotate:1 loglevel=8 ignore_loglevel printk.time=1

LABEL=KSAFE Cacko NAND NOFB shell recovery
KERNEL=/zImage-ksafe-nofb
APPEND=root=/dev/mtdblock2 rootfstype=jffs2 ro init=/bin/sh spitz_kexec_safe=1 console=ttyS2,115200n8 console=tty1 fbcon=rotate:1 loglevel=8 ignore_loglevel printk.time=1

LABEL=Sharp/Cacko 2.4.20 NAND shell fallback
KERNEL=/zImage-2420
APPEND=console=tty1 fbcon=rotate:1 root=/dev/mtdblock2 rootfstype=jffs2 ro init=/bin/sh
EOF
cp -f "$OUT/boot.cfg" "$OUT/boot/boot.cfg"

cat >"$OUT/README.txt" <<'EOF'
KSAFE SD-UPDATE NAND TEST PACK
==============================

Purpose
-------

This is a Cacko-style SD update pack for SL-C3100/Borzoi.

User flow is intentionally close to Cacko:

1. Copy all files from this directory to the root of an SD or CF card.
2. Boot the Japanese Maintenance Menu with external OK + Power.
3. Choose Update -> SD or CF.
4. The updater starts a Partition Manager prompt.
5. Choose "y" only if you intentionally want to view/resize/erase NAND.
6. If you resize, the updater exits and the device must reboot.
7. Run the update again and choose "n" at Partition Manager to install kexecboot.
8. Reboot. Leave this same card inserted.
9. kexecboot will show the KSAFE 2.6.32 entries from boot.cfg.

What it writes
--------------

The Maintenance Menu update writes only kexecboot to NAND mtd1.
It does not overwrite Cacko rootfs mtd2 and does not install Debian.

Partition Manager
-----------------

The updater is built from the open meta-handheld zaurus-updater 2017.05 source
and encoded back into Sharp updater.sh format. It supports:

  1 View
  2 Resize
  3 Erase

Resize changes the Sharp NAND root/home split, like Cacko's installer. On
SL-C3100 the normal Cacko root size is 32 MB. Resizing or erasing is destructive
for the affected partitions; keep a DBK recovery SD ready.

What it tests
-------------

The main test entries load the KSAFE 2.6.32 kernel from this card and mount the
existing Cacko NAND rootfs:

  root=/dev/mtdblock2 rootfstype=jffs2 ro

Start with:

  KSAFE 2.6.32 + Cacko NAND shell

If that works, try:

  KSAFE 2.6.32 + Cacko NAND init

Why this is not direct NAND boot yet
------------------------------------

Directly flashing our 2.6.32 zImage into Sharp NAND mtd1 is not safe yet.
Sharp mtd1 is a proprietary SMF kernel+initrd container, not a plain zImage
slot. Current 2.6.32 is also a kexec-safe build, not a proven cold-boot build.

Recovery
--------

If kexecboot install breaks boot, restore SYSTC310.DBK through the D+M+Power
SERVICE menu: NAND Flash Restore.

Files
-----

updater.sh  - Cacko-format installer from the known-good kexecboot package
updater.sh.decoded - readable source used to build updater.sh
zImage      - kexecboot kernel installed into NAND by updater.sh
gnu-tar     - helper from the original kexecboot update pack
boot.cfg    - kexecboot menu entries
zImage-*    - test kernels loaded from SD/CF by kexecboot
EOF

tar czf "$ARCHIVE" -C "$BASE" "$(basename "$OUT")"

echo "Created:"
echo "  $OUT"
echo "  $ARCHIVE"
du -sh "$OUT" "$ARCHIVE"
