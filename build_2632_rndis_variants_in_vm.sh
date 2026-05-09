#!/bin/bash
set -euo pipefail

TREE=${TREE:-/home/parallels/linux-2.6.32-codex}
OUT=${OUT:-/media/psf/zaurus/built-modules}
BASE_CONFIG=${BASE_CONFIG:-/media/psf/zaurus/built-modules/config-2.6.32-direct-modular-usb2-nand}
BASE_TAG=${BASE_TAG:-2.6.32-rndis}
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
    cp -a arch/arm/mach-pxa/spitz.c "arch/arm/mach-pxa/spitz.c.pre-${BASE_TAG}"
    perl -0pi -e 's/static int spitz_kexec_safe __initdata = 1;/static int spitz_kexec_safe __initdata = 0;/' \
        arch/arm/mach-pxa/spitz.c
fi

sh /media/psf/zaurus/kernel-2.6.32-config-fixes.sh .config >"/tmp/configfix-${BASE_TAG}.log"

cfg=./scripts/config

# Direct/cold-boot essentials stay built-in; optional hardware is modular to
# keep zImage inside the Sharp SMF kernel window.
for opt in \
    MACH_SPITZ MACH_BORZOI AEABI OABI_COMPAT FPE_NWFPE MODULES \
    MTD MTD_PARTITIONS MTD_CMDLINE_PARTS MTD_CHAR MTD_BLKDEVS MTD_BLOCK \
    MTD_COMPLEX_MAPPINGS MTD_NAND MTD_NAND_IDS MTD_NAND_SHARPSL \
    JFFS2_FS JFFS2_FS_WRITEBUFFER JFFS2_SUMMARY JFFS2_ZLIB JFFS2_RTIME \
    EXT2_FS PROC_FS SYSFS TMPFS DEVTMPFS \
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
    EXT3_FS EXT4_FS MSDOS_FS VFAT_FS FAT_FS NFS_FS SMB_FS CIFS \
    SCSI_PROC_FS SCSI_CONSTANTS SCSI_LOGGING ATA_VERBOSE_ERROR \
    SOUND_OSS SND_DEBUG USB_ETH_EEM; do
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

# PXA27x device/gadget mode. RNDIS is the first config in g_ether on 2.6.32;
# EEM is explicitly off for this candidate.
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

"$cfg" --set-str CMDLINE "console=ttyS0,115200n8 console=tty1 noinitrd root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/sbin/rndis-init debug"

set +o pipefail
yes '' | make oldconfig >"/tmp/oldconfig-${BASE_TAG}-sdtest.log"
set -o pipefail

make clean >"/tmp/clean-${BASE_TAG}.log" 2>&1
make -j2 zImage Image modules >"/tmp/build-${BASE_TAG}.log" 2>&1

moddest="/tmp/mods-${BASE_TAG}"
rm -rf "$moddest"
make modules_install INSTALL_MOD_PATH="$moddest" >>"/tmp/build-${BASE_TAG}.log" 2>&1

cp -f arch/arm/boot/zImage "$OUT/zImage-${BASE_TAG}-sdtest"
cp -f arch/arm/boot/Image "$OUT/Image-${BASE_TAG}-sdtest"
cp -f vmlinux "$OUT/vmlinux-${BASE_TAG}-sdtest"
cp -f System.map "$OUT/System.map-${BASE_TAG}-sdtest"
cp -f .config "$OUT/config-${BASE_TAG}-sdtest"
tar czf "$OUT/modules-${BASE_TAG}.tar.gz" -C "$moddest" lib

# Rebuild only zImage with NAND cmdline; modules are identical.
"$cfg" --set-str CMDLINE "console=ttyS0,115200n8 console=tty1 noinitrd root=/dev/mtdblock2 rootfstype=jffs2 ro init=/sbin/rndis-init debug"
set +o pipefail
yes '' | make oldconfig >"/tmp/oldconfig-${BASE_TAG}-nand.log"
set -o pipefail
make -j2 zImage Image >"/tmp/build-${BASE_TAG}-nand.log" 2>&1

cp -f arch/arm/boot/zImage "$OUT/zImage-${BASE_TAG}-nand"
cp -f arch/arm/boot/Image "$OUT/Image-${BASE_TAG}-nand"
cp -f vmlinux "$OUT/vmlinux-${BASE_TAG}-nand"
cp -f System.map "$OUT/System.map-${BASE_TAG}-nand"
cp -f .config "$OUT/config-${BASE_TAG}-nand"

for tag in "${BASE_TAG}-sdtest" "${BASE_TAG}-nand"; do
    size=$(wc -c < "$OUT/zImage-$tag" | tr -d ' ')
    echo "$tag zImage size: $size bytes"
    echo "Sharp kernel window: $LIMIT bytes"
    if [ "$size" -le "$LIMIT" ]; then
        echo "OK: $tag fits direct NAND kernel window"
    else
        echo "WARN: $tag too large for direct NAND kernel window" >&2
    fi
done

ls -lh \
    "$OUT/zImage-${BASE_TAG}-sdtest" \
    "$OUT/zImage-${BASE_TAG}-nand" \
    "$OUT/modules-${BASE_TAG}.tar.gz" \
    "$OUT/config-${BASE_TAG}-sdtest" \
    "$OUT/config-${BASE_TAG}-nand"
