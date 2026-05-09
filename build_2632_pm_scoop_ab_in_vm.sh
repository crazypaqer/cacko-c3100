#!/bin/bash
set -euo pipefail

TREE=/home/parallels/linux-2.6.32-codex
OUT=/media/psf/zaurus/built-modules
BASE_NAME=2.6.32-headfix-0003-device

export ARCH=arm
export CROSS_COMPILE=arm-linux-gnueabi-
export KCFLAGS="-fgnu89-inline -fno-pic -fno-pie -fno-PIE"

build_one() {
    local suffix="$1"
    local mode="$2"
    local log="/tmp/build-2632-${suffix}.log"
    local moddest="/tmp/mods-2632-${suffix}"

    cd "$TREE"
    cp -f /tmp/spitz.c.pm-scoop-ab.base arch/arm/mach-pxa/spitz.c

    case "$mode" in
        nopm)
            python3 - <<'PY'
from pathlib import Path
p = Path("arch/arm/mach-pxa/spitz.c")
s = p.read_text()
s = s.replace("""\tPMCR = 0x00;\n\n\t/*\n\t * Preserve the early GPIO sleep/output defaults used by the older\n\t * SharpSL kernels until the newer PM/LCD stack takes over.\n\t */\n\tPWER  = 0x00000002;\n\tPFER  = 0x00000000;\n\tPRER  = 0x00000002;\n\tPGSR0 = 0x0158C000;\n\tPGSR1 = 0x00FF0080;\n\tPGSR2 = 0x0001C004;\n""", """\tPMCR = 0x00;\n\n\t/* PM/PGSR isolation test: keep kexecboot power state untouched. */\n""")
s = s.replace("""\n\t/* Keep HSYNC as an input like the older working Spitz kernels. */\n\tgpio_direction_input(SPITZ_GPIO_HSYNC);\n""", """\n\t/* HSYNC isolation test: do not force GPIO22 direction during early init. */\n""")
p.write_text(s)
PY
            ;;
        noscp2)
            python3 - <<'PY'
from pathlib import Path
p = Path("arch/arm/mach-pxa/spitz.c")
s = p.read_text()
s = s.replace("""\n\tplatform_device_register(&spitzscoop2_device);\n""", """\n\t/* SCOOP2 isolation test: leave backlight-related lines as kexecboot left them. */\n""")
p.write_text(s)
PY
            ;;
        *)
            echo "unknown mode: $mode" >&2
            return 2
            ;;
    esac

    if grep -q 'ifeq ($(CONFIG_PXA_SHARPSL),y)' arch/arm/boot/compressed/Makefile; then
        cp -a arch/arm/boot/compressed/Makefile arch/arm/boot/compressed/Makefile.pre-nodetect
        sed -i 's/ifeq ($(CONFIG_PXA_SHARPSL),y)/ifeq ($(CONFIG_PXA_SHARPSL_DETECT_MACH_ID),y)/' \
            arch/arm/boot/compressed/Makefile
    fi

    sh /media/psf/zaurus/kernel-2.6.32-config-fixes.sh .config >/tmp/configfix-2632-${suffix}.log

    for opt in \
        FB_PXA FB_PXA_OVERLAY FB_CFB_FILLRECT FB_CFB_COPYAREA FB_CFB_IMAGEBLIT \
        FRAMEBUFFER_CONSOLE FRAMEBUFFER_CONSOLE_ROTATION LOGO LOGO_LINUX_MONO \
        LOGO_LINUX_VGA16 LOGO_LINUX_CLUT224 LCD_CORGI BACKLIGHT_GENERIC; do
        sed -i "s/^CONFIG_${opt}=.*/# CONFIG_${opt} is not set/" .config
    done

    set +o pipefail
    yes '' | make oldconfig >/tmp/oldconfig-2632-${suffix}.log
    set -o pipefail
    make clean >/tmp/clean-2632-${suffix}.log 2>&1
    make -j2 zImage Image modules >"$log" 2>&1

    rm -rf "$moddest"
    make modules_install INSTALL_MOD_PATH="$moddest" >>"$log" 2>&1

    cp -f arch/arm/boot/zImage "$OUT/zImage-${BASE_NAME}-${suffix}"
    cp -f arch/arm/boot/Image "$OUT/Image-${BASE_NAME}-${suffix}"
    cp -f vmlinux "$OUT/vmlinux-${BASE_NAME}-${suffix}"
    cp -f System.map "$OUT/System.map-${BASE_NAME}-${suffix}"
    cp -f .config "$OUT/config-${BASE_NAME}-${suffix}"
    tar czf "$OUT/modules-${BASE_NAME}-${suffix}.tar.gz" -C "$moddest" lib

    ls -lh "$OUT/zImage-${BASE_NAME}-${suffix}" "$OUT/Image-${BASE_NAME}-${suffix}" "$OUT/modules-${BASE_NAME}-${suffix}.tar.gz"
}

cd "$TREE"
cp -f arch/arm/mach-pxa/spitz.c /tmp/spitz.c.pm-scoop-ab.base
trap 'cp -f /tmp/spitz.c.pm-scoop-ab.base "$TREE/arch/arm/mach-pxa/spitz.c"' EXIT

build_one nopm-nofb nopm
build_one noscp2-nofb noscp2
