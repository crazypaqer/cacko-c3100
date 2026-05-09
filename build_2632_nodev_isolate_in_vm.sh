#!/bin/bash
set -euo pipefail

TREE=/home/parallels/linux-2.6.32-codex
OUT=/media/psf/zaurus/built-modules
NAME=2.6.32-headfix-0003-device-nodev

export ARCH=arm
export CROSS_COMPILE=arm-linux-gnueabi-
export KCFLAGS="-fgnu89-inline -fno-pic -fno-pie -fno-PIE"

cd "$TREE"
cp -f arch/arm/mach-pxa/spitz.c /tmp/spitz.c.nodev.base
trap 'cp -f /tmp/spitz.c.nodev.base "$TREE/arch/arm/mach-pxa/spitz.c"' EXIT

python3 - <<'PY'
from pathlib import Path

p = Path("arch/arm/mach-pxa/spitz.c")
s = p.read_text()

s = s.replace("""\tPMCR = 0x00;\n\n\t/*\n\t * Preserve the early GPIO sleep/output defaults used by the older\n\t * SharpSL kernels until the newer PM/LCD stack takes over.\n\t */\n\tPWER  = 0x00000002;\n\tPFER  = 0x00000000;\n\tPRER  = 0x00000002;\n\tPGSR0 = 0x0158C000;\n\tPGSR1 = 0x00FF0080;\n\tPGSR2 = 0x0001C004;\n""", """\tPMCR = 0x00;\n\n\t/* NODEV test: keep bootloader PM/PGSR state like 3.11. */\n""")

s = s.replace("""\n\t/* Keep HSYNC as an input like the older working Spitz kernels. */\n\tgpio_direction_input(SPITZ_GPIO_HSYNC);\n""", """\n\t/* NODEV test: do not force HSYNC outside the MFP table. */\n""")

old = "\tplatform_add_devices(devices, ARRAY_SIZE(devices));\n"
if old not in s:
    raise SystemExit("platform_add_devices call not found")
s = s.replace(old, "\t/* NODEV test: skip monolithic SCOOP/kbd/led/NAND/NOR registration. */\n", 1)

old = "\n\tplatform_device_register(&spitzscoop2_device);\n"
if old not in s:
    raise SystemExit("spitzscoop2_device registration not found")
s = s.replace(old, "\n\t/* NODEV test: skip separate SCOOP2 registration. */\n", 1)

p.write_text(s)
PY

if grep -q 'ifeq ($(CONFIG_PXA_SHARPSL),y)' arch/arm/boot/compressed/Makefile; then
    cp -a arch/arm/boot/compressed/Makefile arch/arm/boot/compressed/Makefile.pre-nodev
    sed -i 's/ifeq ($(CONFIG_PXA_SHARPSL),y)/ifeq ($(CONFIG_PXA_SHARPSL_DETECT_MACH_ID),y)/' \
        arch/arm/boot/compressed/Makefile
fi

sh /media/psf/zaurus/kernel-2.6.32-config-fixes.sh .config >/tmp/configfix-${NAME}.log

for opt in \
    IWMMXT \
    FB FB_PXA FB_PXA_OVERLAY FB_CFB_FILLRECT FB_CFB_COPYAREA FB_CFB_IMAGEBLIT \
    FRAMEBUFFER_CONSOLE FRAMEBUFFER_CONSOLE_ROTATION LCD_CLASS_DEVICE LCD_CORGI \
    BACKLIGHT_CLASS_DEVICE BACKLIGHT_GENERIC; do
    if grep -q "^# CONFIG_${opt} is not set" .config; then
        sed -i "s/^# CONFIG_${opt} is not set/CONFIG_${opt}=y/" .config
    elif ! grep -q "^CONFIG_${opt}=" .config; then
        printf 'CONFIG_%s=y\n' "$opt" >> .config
    fi
done

for opt in LOGO LOGO_LINUX_MONO LOGO_LINUX_VGA16 LOGO_LINUX_CLUT224; do
    sed -i "s/^CONFIG_${opt}=.*/# CONFIG_${opt} is not set/" .config
done

set +o pipefail
yes '' | make oldconfig >/tmp/oldconfig-${NAME}.log
set -o pipefail
make clean >/tmp/clean-${NAME}.log 2>&1
make -j2 zImage Image modules >/tmp/build-${NAME}.log 2>&1

MODDEST=/tmp/mods-${NAME}
rm -rf "$MODDEST"
make modules_install INSTALL_MOD_PATH="$MODDEST" >>/tmp/build-${NAME}.log 2>&1

cp -f arch/arm/boot/zImage "$OUT/zImage-$NAME"
cp -f arch/arm/boot/Image "$OUT/Image-$NAME"
cp -f vmlinux "$OUT/vmlinux-$NAME"
cp -f System.map "$OUT/System.map-$NAME"
cp -f .config "$OUT/config-$NAME"
tar czf "$OUT/modules-$NAME.tar.gz" -C "$MODDEST" lib

ls -lh "$OUT/zImage-$NAME" "$OUT/Image-$NAME" "$OUT/modules-$NAME.tar.gz"
