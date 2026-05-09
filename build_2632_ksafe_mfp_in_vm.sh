#!/bin/bash
set -euo pipefail

TREE=/home/parallels/linux-2.6.32-codex
OUT=/media/psf/zaurus/built-modules
BASE_NAME=2.6.32-headfix-0003-device-ksafe-mfp

export ARCH=arm
export CROSS_COMPILE=arm-linux-gnueabi-
export KCFLAGS="-fgnu89-inline -fno-pic -fno-pie -fno-PIE"

build_one() {
    local suffix="$1"
    local nofb="$2"
    local name="${BASE_NAME}-${suffix}"
    local log="/tmp/build-${name}.log"
    local moddest="/tmp/mods-${name}"

    cd "$TREE"
    rm -f \
        "/tmp/configfix-${name}.log" \
        "/tmp/oldconfig-${name}.log" \
        "/tmp/clean-${name}.log" \
        "$log"
    rm -rf "$moddest"

    if grep -q 'ifeq ($(CONFIG_PXA_SHARPSL),y)' arch/arm/boot/compressed/Makefile; then
        cp -a arch/arm/boot/compressed/Makefile arch/arm/boot/compressed/Makefile.pre-ksafe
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

    if [ "$nofb" = "1" ]; then
        for opt in FB_PXA FB_PXA_OVERLAY FRAMEBUFFER_CONSOLE FRAMEBUFFER_CONSOLE_ROTATION LCD_CORGI BACKLIGHT_GENERIC; do
            sed -i "s/^CONFIG_${opt}=.*/# CONFIG_${opt} is not set/" .config
        done
    fi

    set +o pipefail
    yes '' | make oldconfig >/tmp/oldconfig-${name}.log
    set -o pipefail
    make clean >/tmp/clean-${name}.log 2>&1
    make -j2 zImage Image modules >"$log" 2>&1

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
build_one fb 0
build_one nofb 1
