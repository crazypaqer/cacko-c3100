#!/bin/bash
set -euo pipefail

TREE=/home/parallels/linux-2.6.32-codex
OUT=/media/psf/zaurus/built-modules
NAME=2.6.32-headfix-0003-device-nodetect-nofb
LOG=/tmp/build-2632-nodetect-nofb.log
MODDEST=/tmp/mods-2632-nodetect-nofb

export ARCH=arm
export CROSS_COMPILE=arm-linux-gnueabi-
export KCFLAGS="-fgnu89-inline -fno-pic -fno-pie -fno-PIE"

cd "$TREE"

if grep -q 'ifeq ($(CONFIG_PXA_SHARPSL),y)' arch/arm/boot/compressed/Makefile; then
    cp -a arch/arm/boot/compressed/Makefile arch/arm/boot/compressed/Makefile.pre-nodetect
    sed -i 's/ifeq ($(CONFIG_PXA_SHARPSL),y)/ifeq ($(CONFIG_PXA_SHARPSL_DETECT_MACH_ID),y)/' \
        arch/arm/boot/compressed/Makefile
fi

sh /media/psf/zaurus/kernel-2.6.32-config-fixes.sh .config >/tmp/configfix-2632-nodetect-nofb.log

# Diagnostic build: do not register pxafb/fbcon at all. If the real device no
# longer fades out after kexecboot hands off to this kernel, the remaining bug
# is in pxafb mode/power programming rather than earlier machine init.
for opt in \
    FB_PXA FB_PXA_OVERLAY FB_CFB_FILLRECT FB_CFB_COPYAREA FB_CFB_IMAGEBLIT \
    FRAMEBUFFER_CONSOLE FRAMEBUFFER_CONSOLE_ROTATION LOGO LOGO_LINUX_MONO \
    LOGO_LINUX_VGA16 LOGO_LINUX_CLUT224 LCD_CORGI BACKLIGHT_GENERIC; do
    sed -i "s/^CONFIG_${opt}=.*/# CONFIG_${opt} is not set/" .config
done

set +o pipefail
yes '' | make oldconfig >/tmp/oldconfig-2632-nodetect-nofb.log
set -o pipefail
make clean >/tmp/clean-2632-nodetect-nofb.log 2>&1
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
