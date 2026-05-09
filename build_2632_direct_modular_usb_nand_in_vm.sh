#!/bin/bash
set -euo pipefail

TREE=${TREE:-/home/parallels/linux-2.6.32-codex}
OUT=${OUT:-/media/psf/zaurus/built-modules}
BASE_CONFIG=${BASE_CONFIG:-/media/psf/zaurus/built-modules/config-2.6.32-direct-modular-nand}
TAG=${TAG:-2.6.32-direct-modular-usb-nand}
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

if grep -q 'static int spitz_kexec_safe __initdata = 1;' arch/arm/mach-pxa/spitz.c; then
    cp -a arch/arm/mach-pxa/spitz.c arch/arm/mach-pxa/spitz.c.pre-direct-usb
    perl -0pi -e 's/static int spitz_kexec_safe __initdata = 1;/static int spitz_kexec_safe __initdata = 0;/' \
        arch/arm/mach-pxa/spitz.c
fi

sh /media/psf/zaurus/kernel-2.6.32-config-fixes.sh .config >/tmp/configfix-${TAG}.log

cfg=./scripts/config

# Re-apply the direct modular split after the shared config-fixes script. That
# script intentionally makes libata/SCSI built-in for QEMU smoke boots; direct
# NAND must keep those as modules to stay inside the Sharp SMF kernel window.
for opt in \
    MACH_SPITZ MACH_BORZOI AEABI OABI_COMPAT FPE_NWFPE MODULES \
    MTD MTD_PARTITIONS MTD_CMDLINE_PARTS MTD_CHAR MTD_BLKDEVS MTD_BLOCK \
    MTD_COMPLEX_MAPPINGS MTD_NAND MTD_NAND_IDS MTD_NAND_SHARPSL \
    JFFS2_FS JFFS2_FS_WRITEBUFFER JFFS2_SUMMARY JFFS2_ZLIB JFFS2_RTIME \
    PROC_FS SYSFS TMPFS DEVTMPFS \
    INPUT INPUT_EVDEV INPUT_KEYBOARD KEYBOARD_MATRIX INPUT_TOUCHSCREEN TOUCHSCREEN_ADS7846 \
    SPI SPI_MASTER SPI_PXA2XX HWMON SENSORS_MAX1111 \
    SHARPSL_PM APM_EMULATION POWER_SUPPLY \
    FB FB_PXA FB_CFB_FILLRECT FB_CFB_COPYAREA FB_CFB_IMAGEBLIT \
    FRAMEBUFFER_CONSOLE FRAMEBUFFER_CONSOLE_ROTATION LCD_CLASS_DEVICE LCD_CORGI \
    BACKLIGHT_CLASS_DEVICE BACKLIGHT_GENERIC PRINTK NET UNIX PACKET INET \
    WIRELESS WIRELESS_EXT WIRELESS_EXT_SYSFS NETDEVICES NET_ETHERNET \
    NET_PCMCIA WLAN WLAN_80211; do
    "$cfg" --enable "$opt" || true
done

for opt in \
    BLK_DEV_INITRD KALLSYMS KALLSYMS_ALL KALLSYMS_EXTRA_PASS DEBUG_KERNEL \
    DEBUG_INFO DEBUG_FS IKCONFIG IKCONFIG_PROC BUGVERBOSE PRINTK_TIME \
    LOGO LOGO_LINUX_MONO LOGO_LINUX_VGA16 LOGO_LINUX_CLUT224 \
    IPV6 NETFILTER NET_SCHED NET_PKTGEN INET_DIAG INET_TCP_DIAG \
    BT IRDA EXT2_FS EXT3_FS EXT4_FS MSDOS_FS VFAT_FS FAT_FS NFS_FS SMB_FS CIFS \
    SCSI_PROC_FS SCSI_CONSTANTS SCSI_LOGGING ATA_VERBOSE_ERROR \
    SOUND_OSS SND_DEBUG; do
    "$cfg" --disable "$opt" || true
done

for opt in \
    PCMCIA PCCARD PCMCIA_PXA2XX PCMCIA_LOAD_CIS PCMCIA_IOCTL \
    SCSI SCSI_DMA SCSI_LOWLEVEL ATA ATA_SFF PATA_PCMCIA \
    NETDEV_1000 NETDEV_10000 PCMCIA_PCNET \
    HOSTAP HOSTAP_CS HOSTAP_FIRMWARE \
    SND SND_TIMER SND_PCM SND_SOC SND_PXA2XX_SOC SND_PXA2XX_SOC_I2S SND_PXA2XX_SOC_SPITZ; do
    "$cfg" --module "$opt" || true
done

# Use the PXA27x gadget controller explicitly. Keep USB host-side drivers off:
# Zaurus' single port is used as device/gadget here, not as host.
for opt in \
    USB_SUPPORT USB USB_GADGET USB_GADGET_SELECTED USB_GADGET_PXA27X \
    USB_GADGET_DUALSPEED USB_ETH USB_ETH_RNDIS; do
    "$cfg" --enable "$opt" || true
done
for opt in \
    USB_GADGET_R8A66597 USB_GADGET_DUMMY_HCD USB_GADGET_NET2280 \
    USB_GADGET_GOKU USB_GADGET_OMAP USB_GADGET_PXA25X \
    USB_ARCH_HAS_HCD USB_ARCH_HAS_OHCI USB_DEVICE_CLASS USB_HID USB_STORAGE \
    USB_LIBUSUAL USB_SERIAL USB_PRINTER USB_GADGETFS SND_USB; do
    "$cfg" --disable "$opt" || true
done
for opt in USB USB_PXA27X USB_ETH; do
    "$cfg" --module "$opt" || true
done

"$cfg" --set-str CMDLINE "console=ttyS0,115200n8 console=tty1 noinitrd root=/dev/mtdblock2 rootfstype=jffs2 ro init=/bin/sh debug"

set +o pipefail
yes '' | make oldconfig >/tmp/oldconfig-${TAG}.log
set -o pipefail

make clean >/tmp/clean-${TAG}.log 2>&1
make -j2 zImage Image modules >"/tmp/build-${TAG}.log" 2>&1

moddest="/tmp/mods-${TAG}"
rm -rf "$moddest"
make modules_install INSTALL_MOD_PATH="$moddest" >>"/tmp/build-${TAG}.log" 2>&1

cp -f arch/arm/boot/zImage "$OUT/zImage-${TAG}"
cp -f arch/arm/boot/Image "$OUT/Image-${TAG}"
cp -f vmlinux "$OUT/vmlinux-${TAG}"
cp -f System.map "$OUT/System.map-${TAG}"
cp -f .config "$OUT/config-${TAG}"
tar czf "$OUT/modules-${TAG}.tar.gz" -C "$moddest" lib

size=$(wc -c < arch/arm/boot/zImage | tr -d ' ')
echo "zImage size: $size bytes"
echo "Sharp kernel window: $LIMIT bytes"
if [ "$size" -le "$LIMIT" ]; then
    echo "OK: fits direct NAND kernel window"
else
    echo "WARN: too large for direct NAND kernel window" >&2
fi

ls -lh "$OUT/zImage-${TAG}" "$OUT/Image-${TAG}" "$OUT/modules-${TAG}.tar.gz" \
    "$OUT/System.map-${TAG}" "$OUT/config-${TAG}"
