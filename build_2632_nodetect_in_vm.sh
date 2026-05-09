#!/bin/bash
set -euo pipefail

TREE=/home/parallels/linux-2.6.32-codex
OUT=/media/psf/zaurus/built-modules
NAME=2.6.32-headfix-0003-device-nodetect
LOG=/tmp/build-2632-nodetect.log
MODDEST=/tmp/mods-2632-nodetect

export ARCH=arm
export CROSS_COMPILE=arm-linux-gnueabi-
export KCFLAGS="-fgnu89-inline -fno-pic -fno-pie -fno-PIE"

cd "$TREE"

# Match the 3.11.3 behaviour: do not run SharpSL raw machine-id probing from
# the zImage decompressor unless an explicit detect option exists. kexecboot
# and QEMU already pass MACH_TYPE_BORZOI, and the raw probe touches early
# Sharp LCD/SCOOP/NAND registers before the real kernel console exists.
if grep -q 'ifeq ($(CONFIG_PXA_SHARPSL),y)' arch/arm/boot/compressed/Makefile; then
    cp -a arch/arm/boot/compressed/Makefile arch/arm/boot/compressed/Makefile.pre-nodetect
    sed -i 's/ifeq ($(CONFIG_PXA_SHARPSL),y)/ifeq ($(CONFIG_PXA_SHARPSL_DETECT_MACH_ID),y)/' \
        arch/arm/boot/compressed/Makefile
fi

sh /media/psf/zaurus/kernel-2.6.32-config-fixes.sh .config >/tmp/configfix-2632-nodetect.log

set +o pipefail
yes '' | make oldconfig >/tmp/oldconfig-2632-nodetect.log
set -o pipefail
make clean >/tmp/clean-2632-nodetect.log 2>&1
make -j2 zImage Image modules >"$LOG" 2>&1

rm -rf "$MODDEST"
make modules_install INSTALL_MOD_PATH="$MODDEST" >>"$LOG" 2>&1

cp -f arch/arm/boot/zImage "$OUT/zImage-$NAME"
cp -f arch/arm/boot/Image "$OUT/Image-$NAME"
cp -f vmlinux "$OUT/vmlinux-$NAME"
cp -f System.map "$OUT/System.map-$NAME"
cp -f .config "$OUT/config-$NAME"
tar czf "$OUT/modules-$NAME.tar.gz" -C "$MODDEST" lib
find "$MODDEST/lib/modules" -type f | sed "s|$MODDEST/||" > "$OUT/modules-$NAME.list"

ls -lh "$OUT/zImage-$NAME" "$OUT/Image-$NAME" "$OUT/modules-$NAME.tar.gz"
