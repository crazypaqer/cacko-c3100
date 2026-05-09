#!/bin/bash
set -euo pipefail

TREE=/home/parallels/linux-2.6.32-codex
OUT=/media/psf/zaurus/built-modules
BASE_NAME=2.6.32-headfix-0003-device-commoninit

export ARCH=arm
export CROSS_COMPILE=arm-linux-gnueabi-
export KCFLAGS="-fgnu89-inline -fno-pic -fno-pie -fno-PIE"

apply_pmless_base() {
    python3 - <<'PY'
from pathlib import Path

p = Path("arch/arm/mach-pxa/spitz.c")
s = p.read_text()
s = s.replace("""\tPMCR = 0x00;\n\n\t/*\n\t * Preserve the early GPIO sleep/output defaults used by the older\n\t * SharpSL kernels until the newer PM/LCD stack takes over.\n\t */\n\tPWER  = 0x00000002;\n\tPFER  = 0x00000000;\n\tPRER  = 0x00000002;\n\tPGSR0 = 0x0158C000;\n\tPGSR1 = 0x00FF0080;\n\tPGSR2 = 0x0001C004;\n""", """\tPMCR = 0x00;\n\n\t/* commoninit isolate: match 2.6.29/2.6.39 PM behaviour. */\n""")
s = s.replace("""\n\t/* Keep HSYNC as an input like the older working Spitz kernels. */\n\tgpio_direction_input(SPITZ_GPIO_HSYNC);\n""", """\n\t/* commoninit isolate: do not force HSYNC outside the MFP table. */\n""")
p.write_text(s)
PY
}

build_one() {
    local suffix="$1"
    local mode="$2"
    local name="${BASE_NAME}-${suffix}"
    local log="/tmp/build-${name}.log"
    local moddest="/tmp/mods-${name}"

    cd "$TREE"
    cp -f /tmp/spitz.c.commoninit.base arch/arm/mach-pxa/spitz.c
    apply_pmless_base

    case "$mode" in
        nomfp)
            python3 - <<'PY'
from pathlib import Path
p = Path("arch/arm/mach-pxa/spitz.c")
s = p.read_text()
old = "\tpxa2xx_mfp_config(ARRAY_AND_SIZE(spitz_pin_config));\n"
if old not in s:
    raise SystemExit("pxa2xx_mfp_config call not found")
s = s.replace(old, "\t/* NOMFP test: keep kexecboot pin mux state unchanged. */\n", 1)
p.write_text(s)
PY
            ;;
        nospi)
            python3 - <<'PY'
from pathlib import Path
p = Path("arch/arm/mach-pxa/spitz.c")
s = p.read_text()
old = "\tspitz_init_spi();\n"
if old not in s:
    raise SystemExit("spitz_init_spi call not found")
s = s.replace(old, "\t/* NOSPI test: stop before registering SPI board info. */\n", 1)
p.write_text(s)
PY
            ;;
        *)
            echo "unknown mode: $mode" >&2
            return 2
            ;;
    esac

    if grep -q 'ifeq ($(CONFIG_PXA_SHARPSL),y)' arch/arm/boot/compressed/Makefile; then
        cp -a arch/arm/boot/compressed/Makefile arch/arm/boot/compressed/Makefile.pre-commoninit
        sed -i 's/ifeq ($(CONFIG_PXA_SHARPSL),y)/ifeq ($(CONFIG_PXA_SHARPSL_DETECT_MACH_ID),y)/' \
            arch/arm/boot/compressed/Makefile
    fi

    sh /media/psf/zaurus/kernel-2.6.32-config-fixes.sh .config >/tmp/configfix-${name}.log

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
    yes '' | make oldconfig >/tmp/oldconfig-${name}.log
    set -o pipefail
    make clean >/tmp/clean-${name}.log 2>&1
    make -j2 zImage Image modules >"$log" 2>&1

    rm -rf "$moddest"
    make modules_install INSTALL_MOD_PATH="$moddest" >>"$log" 2>&1

    cp -f arch/arm/boot/zImage "$OUT/zImage-$name"
    cp -f arch/arm/boot/Image "$OUT/Image-$name"
    cp -f vmlinux "$OUT/vmlinux-$name"
    cp -f System.map "$OUT/System.map-$name"
    cp -f .config "$OUT/config-$name"
    tar czf "$OUT/modules-$name.tar.gz" -C "$moddest" lib

    ls -lh "$OUT/zImage-$name" "$OUT/Image-$name" "$OUT/modules-$name.tar.gz"
}

cd "$TREE"
cp -f arch/arm/mach-pxa/spitz.c /tmp/spitz.c.commoninit.base
trap 'cp -f /tmp/spitz.c.commoninit.base "$TREE/arch/arm/mach-pxa/spitz.c"' EXIT

build_one nomfp nomfp
build_one nospi nospi
