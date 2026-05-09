#!/bin/bash
set -euo pipefail

TREE=/home/parallels/linux-2.6.32-codex
OLD=/home/parallels/linux-2.6.21-codex
OUT=/media/psf/zaurus/built-modules
NAME=${NAME:-2.6.32-headfix-0003-device-old2621head-iwmmxt-nocache-noflush-fb}
LOG=/tmp/build-${NAME}.log
MODDEST=/tmp/mods-${NAME}
DISABLE_LCD_BL=${DISABLE_LCD_BL:-0}
DISABLE_FB=${DISABLE_FB:-0}
FORCE_SCOOP2_BL_ON=${FORCE_SCOOP2_BL_ON:-0}

export ARCH=arm
export CROSS_COMPILE=arm-linux-gnueabi-
export KCFLAGS="-fgnu89-inline -fno-pic -fno-pie -fno-PIE"

cd "$TREE"

cp -f arch/arm/boot/compressed/head.S /tmp/head.S.old2621head-nocache-noflush.base
cp -f arch/arm/mach-pxa/spitz.c /tmp/spitz.c.old2621head-nocache-noflush.base
cp -f arch/arm/mach-pxa/include/mach/spitz.h /tmp/spitz.h.old2621head-nocache-noflush.base
trap 'cp -f /tmp/head.S.old2621head-nocache-noflush.base "$TREE/arch/arm/boot/compressed/head.S"; cp -f /tmp/spitz.c.old2621head-nocache-noflush.base "$TREE/arch/arm/mach-pxa/spitz.c"; cp -f /tmp/spitz.h.old2621head-nocache-noflush.base "$TREE/arch/arm/mach-pxa/include/mach/spitz.h"' EXIT

cp -f "$OLD/arch/arm/boot/compressed/head.S" arch/arm/boot/compressed/head.S
python3 - <<'PY'
from pathlib import Path

head = Path("arch/arm/boot/compressed/head.S")
s = head.read_text()
s = s.replace("#include <asm/arch/debug-macro.S>", "#include <mach/debug-macro.S>")
s = s.replace("CONFIG_S3C2410_LOWLEVEL_UART_PORT", "CONFIG_S3C_LOWLEVEL_UART_PORT")

old = """\t\tbl\tcache_on\n\n\t\tmov\tr1, sp\t\t\t@ malloc space above stack\n"""
new = """\t\t@ kexecboot may place this zImage where the temporary page table\n\t\t@ used by cache_on overlaps the compressed image. 3.11 gained a\n\t\t@ safety check and can skip early cache_on; for this test, skip it\n\t\t@ unconditionally and accept slower decompression.\n\n\t\tmov\tr1, sp\t\t\t@ malloc space above stack\n"""
if old not in s:
    raise SystemExit("expected early cache_on block not found")
s = s.replace(old, new, 1)

flush_count = s.count("bl\tcache_clean_flush")
off_count = s.count("\t\tbl\tcache_off\n")
if flush_count < 2:
    raise SystemExit(f"expected at least two cache_clean_flush calls, found {flush_count}")
if off_count < 1:
    raise SystemExit(f"expected cache_off call, found {off_count}")
s = s.replace("\t\tbl\tcache_clean_flush\n",
              "\t\t@ cache_clean_flush skipped: cache_on was skipped in this kexecboot test\n")
s = s.replace("call_kernel:\tbl\tcache_clean_flush\n",
              "call_kernel:\t@ cache_clean_flush skipped: cache_on was skipped in this kexecboot test\n")
s = s.replace("\t\tbl\tcache_off\n",
              "\t\t@ cache_off skipped: cache_on was skipped in this kexecboot test\n")
head.write_text(s)

spitz = Path("arch/arm/mach-pxa/spitz.c")
s = spitz.read_text()
s = s.replace("\tGPIO76_LCD_PCLK,\n", "\tGPIO76_LCD_PCLK,\n\tGPIO77_LCD_BIAS,\n")
s = s.replace("\tGPIO9_GPIO,\t/* SPITZ_GPIO_nSD_DETECT */\n",
              "\tGPIO9_GPIO,\t/* SPITZ_GPIO_nSD_DETECT */\n\tGPIO16_GPIO,\t/* SPITZ_GPIO_SYNC */\n")
s = s.replace("\tGPIO1_GPIO | WAKEUP_ON_EDGE_RISE,\n",
              "\tGPIO0_GPIO | WAKEUP_ON_EDGE_RISE,\t/* SPITZ_GPIO_KEY_INT */\n\tGPIO1_GPIO | WAKEUP_ON_EDGE_FALL,\t/* SPITZ_GPIO_RESET */\n")
s = s.replace("""\tPMCR = 0x00;\n\n\t/*\n\t * Preserve the early GPIO sleep/output defaults used by the older\n\t * SharpSL kernels until the newer PM/LCD stack takes over.\n\t */\n\tPWER  = 0x00000002;\n\tPFER  = 0x00000000;\n\tPRER  = 0x00000002;\n\tPGSR0 = 0x0158C000;\n\tPGSR1 = 0x00FF0080;\n\tPGSR2 = 0x0001C004;\n""", """\tPMCR = 0x00;\n\n\t/* Keep kexecboot/bootloader GPIO sleep state; old PGSR blast caused LCD fade. */\n""")
s = s.replace("""\n\t/* Keep HSYNC as an input like the older working Spitz kernels. */\n\tgpio_direction_input(SPITZ_GPIO_HSYNC);\n""", "\n")
spitz.write_text(s)
PY

if [ "$FORCE_SCOOP2_BL_ON" = "1" ]; then
    python3 - <<'PY'
from pathlib import Path
p = Path("arch/arm/mach-pxa/include/mach/spitz.h")
s = p.read_text()
old = "#define SPITZ_SCP2_IO_OUT   (SPITZ_SCP2_AKIN_PULLUP | SPITZ_SCP2_RESERVED_1)"
new = "#define SPITZ_SCP2_IO_OUT   (SPITZ_SCP2_AKIN_PULLUP | SPITZ_SCP2_RESERVED_1 | SPITZ_SCP2_BACKLIGHT_ON)"
if old not in s:
    raise SystemExit("expected SPITZ_SCP2_IO_OUT line not found")
s = s.replace(old, new, 1)
p.write_text(s)
PY
fi

if grep -q 'ifeq ($(CONFIG_PXA_SHARPSL),y)' arch/arm/boot/compressed/Makefile; then
    cp -a arch/arm/boot/compressed/Makefile arch/arm/boot/compressed/Makefile.pre-nodetect
    sed -i 's/ifeq ($(CONFIG_PXA_SHARPSL),y)/ifeq ($(CONFIG_PXA_SHARPSL_DETECT_MACH_ID),y)/' \
        arch/arm/boot/compressed/Makefile
fi

sh /media/psf/zaurus/kernel-2.6.32-config-fixes.sh .config >/tmp/configfix-2632-old2621head-nocache-noflush.log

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

if [ "$DISABLE_LCD_BL" = "1" ]; then
    for opt in LCD_CORGI BACKLIGHT_GENERIC; do
        sed -i "s/^CONFIG_${opt}=.*/# CONFIG_${opt} is not set/" .config
    done
fi

if [ "$DISABLE_FB" = "1" ]; then
    for opt in FB_PXA FB_PXA_OVERLAY FRAMEBUFFER_CONSOLE FRAMEBUFFER_CONSOLE_ROTATION LCD_CORGI BACKLIGHT_GENERIC; do
        sed -i "s/^CONFIG_${opt}=.*/# CONFIG_${opt} is not set/" .config
    done
fi

set +o pipefail
yes '' | make oldconfig >/tmp/oldconfig-2632-old2621head-nocache-noflush.log
set -o pipefail
make clean >/tmp/clean-2632-old2621head-nocache-noflush.log 2>&1
make -j2 zImage Image modules >"$LOG" 2>&1

rm -rf "$MODDEST"
make modules_install INSTALL_MOD_PATH="$MODDEST" >>"$LOG" 2>&1

cp -f arch/arm/boot/zImage "$OUT/zImage-$NAME"
cp -f arch/arm/boot/Image "$OUT/Image-$NAME"
cp -f vmlinux "$OUT/vmlinux-$NAME"
cp -f System.map "$OUT/System.map-$NAME"
cp -f .config "$OUT/config-$NAME"
tar czf "$OUT/modules-$NAME.tar.gz" -C "$MODDEST" lib

ls -lh "$OUT/zImage-$NAME" "$OUT/Image-$NAME" "$OUT/modules-$NAME.tar.gz"
