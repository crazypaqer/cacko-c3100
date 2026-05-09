#!/bin/bash
set -euo pipefail

TREE=/home/parallels/linux-2.6.32-codex
OUT=/media/psf/zaurus/built-modules
NAME=2.6.32-headfix-0003-device-nolcdpwr
LOG=/tmp/build-2632-nolcdpwr.log
MODDEST=/tmp/mods-2632-nolcdpwr

export ARCH=arm
export CROSS_COMPILE=arm-linux-gnueabi-
# 2.6.x predates modern gcc defaults. Keep old GNU inline semantics and
# prevent GOT/PIE relocations in built-in code and modules.
export KCFLAGS="-fgnu89-inline -fno-pic -fno-pie -fno-PIE"

cd "$TREE"

# Diagnostic build: keep pxafb/fbcon, but do not let corgi-lcd/generic_bl
# take over LCDTG/backlight GPIOs during early boot. The real device fades out
# right where that driver would grab BL GPIOs and start the SPI power sequence.
sed -i \
    -e 's/^CONFIG_LCD_CORGI=.*/# CONFIG_LCD_CORGI is not set/' \
    -e 's/^CONFIG_BACKLIGHT_GENERIC=.*/# CONFIG_BACKLIGHT_GENERIC is not set/' \
    -e 's/^# CONFIG_FB_PXA_OVERLAY is not set/CONFIG_FB_PXA_OVERLAY=y/' \
    .config

set +o pipefail
yes '' | make oldconfig >/tmp/oldconfig-2632-nolcdpwr.log
set -o pipefail
make clean >/tmp/clean-2632-nolcdpwr.log 2>&1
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
