#!/bin/bash
set -euo pipefail

TREE=${TREE:-/home/parallels/linux-2.6.32-codex}
OUT=${OUT:-/media/psf/zaurus/built-modules}
BASE_CONFIG=${BASE_CONFIG:-/media/psf/zaurus/built-modules/config-2.6.32-headfix-0003-device}
TAG=${TAG:-2.6.32-direct-slim-nand}
LIMIT=$((0x13c000))

export ARCH=arm
export CROSS_COMPILE=arm-linux-gnueabi-
export KCFLAGS="-fgnu89-inline -fno-pic -fno-pie -fno-PIE"

cd "$TREE"
mkdir -p "$OUT"

if [ ! -s "$BASE_CONFIG" ]; then
    echo "Missing base config: $BASE_CONFIG" >&2
    exit 1
fi

cp -f "$BASE_CONFIG" .config

# Direct NAND boot must cold-init the machine. The kexec-safe default is useful
# only when booted by kexecboot; it preserves live bus pins and is not the final
# product boot path.
if grep -q 'static int spitz_kexec_safe __initdata = 1;' arch/arm/mach-pxa/spitz.c; then
    cp -a arch/arm/mach-pxa/spitz.c arch/arm/mach-pxa/spitz.c.pre-direct-slim
    perl -0pi -e 's/static int spitz_kexec_safe __initdata = 1;/static int spitz_kexec_safe __initdata = 0;/' \
        arch/arm/mach-pxa/spitz.c
fi

sh /media/psf/zaurus/kernel-2.6.32-config-fixes.sh .config >/tmp/configfix-${TAG}.log

cfg=./scripts/config

# Keep only what is needed for first direct boot from NAND rootfs:
# CPU/platform, NAND/JFFS2, console framebuffer, basic input, proc/sysfs/devtmpfs.
for opt in \
    MODULES BLK_DEV_INITRD KALLSYMS KALLSYMS_ALL KALLSYMS_EXTRA_PASS DEBUG_KERNEL \
    DEBUG_INFO DEBUG_FS IKCONFIG IKCONFIG_PROC BUGVERBOSE PRINTK_TIME \
    NET WIRELESS BT IRDA USB USB_SUPPORT USB_GADGET PXA27X_UDC \
    SCSI ATA IDE PCMCIA PCCARD SOUND SND VIDEO_DEV MEDIA_SUPPORT \
    NLS CRYPTO_KEYS SECURITY KEYS INET IPV6 PACKET UNIX \
    LOGO LOGO_LINUX_MONO LOGO_LINUX_VGA16 LOGO_LINUX_CLUT224 \
    EXT2_FS EXT3_FS EXT4_FS MSDOS_FS VFAT_FS FAT_FS NFS_FS SMB_FS CIFS; do
    "$cfg" --disable "$opt" || true
done

for opt in \
    MACH_SPITZ MACH_BORZOI AEABI OABI_COMPAT FPE_NWFPE \
    MTD MTD_PARTITIONS MTD_CMDLINE_PARTS MTD_CHAR MTD_BLKDEVS MTD_BLOCK \
    MTD_COMPLEX_MAPPINGS MTD_NAND MTD_NAND_IDS MTD_NAND_SHARPSL \
    JFFS2_FS JFFS2_FS_WRITEBUFFER JFFS2_SUMMARY JFFS2_ZLIB JFFS2_RTIME \
    PROC_FS SYSFS TMPFS DEVTMPFS \
    HWMON SENSORS_MAX1111 \
    INPUT INPUT_KEYBOARD KEYBOARD_MATRIX INPUT_TOUCHSCREEN TOUCHSCREEN_ADS7846 \
    FB FB_PXA FB_CFB_FILLRECT FB_CFB_COPYAREA FB_CFB_IMAGEBLIT \
    FRAMEBUFFER_CONSOLE FRAMEBUFFER_CONSOLE_ROTATION LCD_CLASS_DEVICE LCD_CORGI \
    BACKLIGHT_CLASS_DEVICE BACKLIGHT_GENERIC PRINTK; do
    "$cfg" --enable "$opt" || true
done

"$cfg" --set-str CMDLINE "console=ttyS0,115200n8 console=tty1 noinitrd root=/dev/mtdblock2 rootfstype=jffs2 ro init=/bin/sh debug"

set +o pipefail
yes '' | make oldconfig >/tmp/oldconfig-${TAG}.log
set -o pipefail

make clean >/tmp/clean-${TAG}.log 2>&1
make -j2 zImage Image >"/tmp/build-${TAG}.log" 2>&1

cp -f arch/arm/boot/zImage "$OUT/zImage-${TAG}"
cp -f arch/arm/boot/Image "$OUT/Image-${TAG}"
cp -f vmlinux "$OUT/vmlinux-${TAG}"
cp -f System.map "$OUT/System.map-${TAG}"
cp -f .config "$OUT/config-${TAG}"

size=$(wc -c < arch/arm/boot/zImage | tr -d ' ')
echo "zImage size: $size bytes"
echo "Sharp kernel window: $LIMIT bytes"
if [ "$size" -le "$LIMIT" ]; then
    echo "OK: fits direct NAND kernel window"
else
    echo "WARN: still too large for direct NAND kernel window" >&2
fi

ls -lh "$OUT/zImage-${TAG}" "$OUT/Image-${TAG}" "$OUT/System.map-${TAG}" "$OUT/config-${TAG}"
