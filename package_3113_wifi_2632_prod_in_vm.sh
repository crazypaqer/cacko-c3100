#!/bin/bash
set -euo pipefail

SRC3113=/home/parallels/linux-3.11.3-borzoi
TMPROOT=/tmp/3113-wifi-2632-root
ARTDIR=/media/psf/zaurus/codex-builds
OUT3113TGZ="$ARTDIR/modules-3.11.3-ecmonly-wififix.tar.gz"
BASEIMG_GZ=/media/psf/zaurus/sd-final-3.11.3-ecmonly.img.gz
OUTIMG=/tmp/codex-sd-final-3.11.3-ecmonly-wififix-2632prod.img
OUTGZ="$ARTDIR/sd-final-3.11.3-ecmonly-wififix-2632prod.img.gz"
K2632=/media/psf/zaurus/built-modules/zImage-2.6.32-headfix-0003-device
M2632=/media/psf/zaurus/built-modules/modules-2.6.32-headfix-0003-device.tar.gz

rm -rf "$TMPROOT"
mkdir -p "$TMPROOT" "$ARTDIR"
tar xzf /media/psf/zaurus/modules-3.11.3-ecmonly.tar.gz -C "$TMPROOT"

copy3113() {
    local src="$1" dst="$2"
    install -D -m 0644 "$SRC3113/$src" "$TMPROOT/$dst"
}

copy3113 drivers/net/wireless/hostap/hostap.ko \
    lib/modules/3.11.3-c3x00/kernel/drivers/net/wireless/hostap/hostap.ko
copy3113 drivers/net/wireless/hostap/hostap_cs.ko \
    lib/modules/3.11.3-c3x00/kernel/drivers/net/wireless/hostap/hostap_cs.ko
copy3113 net/wireless/lib80211.ko \
    lib/modules/3.11.3-c3x00/kernel/net/wireless/lib80211.ko
copy3113 net/wireless/lib80211_crypt_wep.ko \
    lib/modules/3.11.3-c3x00/kernel/net/wireless/lib80211_crypt_wep.ko
copy3113 net/wireless/lib80211_crypt_tkip.ko \
    lib/modules/3.11.3-c3x00/kernel/net/wireless/lib80211_crypt_tkip.ko
copy3113 net/wireless/lib80211_crypt_ccmp.ko \
    lib/modules/3.11.3-c3x00/kernel/net/wireless/lib80211_crypt_ccmp.ko
copy3113 net/wireless/cfg80211.ko \
    lib/modules/3.11.3-c3x00/kernel/net/wireless/cfg80211.ko
copy3113 net/rfkill/rfkill.ko \
    lib/modules/3.11.3-c3x00/kernel/net/rfkill/rfkill.ko
copy3113 net/ipv6/ipv6.ko \
    lib/modules/3.11.3-c3x00/kernel/net/ipv6/ipv6.ko

/sbin/depmod -b "$TMPROOT" 3.11.3-c3x00
(cd "$TMPROOT" && tar czf "$OUT3113TGZ" lib/modules)

rm -f "$OUTIMG"
gzip -cd "$BASEIMG_GZ" > "$OUTIMG"
/media/psf/zaurus/fix_usbnet_image.sh \
    "$OUTIMG" \
    /media/psf/zaurus \
    "$SRC3113/arch/arm/boot/zImage" \
    "$OUT3113TGZ"

BOOT_MNT=/mnt/zaurus-boot
ROOT_MNT=/mnt/zaurus-root
LOOP=

cleanup() {
    set +e
    sync
    mountpoint -q "$BOOT_MNT" && umount "$BOOT_MNT"
    mountpoint -q "$ROOT_MNT" && umount "$ROOT_MNT"
    [ -n "${LOOP:-}" ] && /usr/sbin/losetup -d "$LOOP"
}
trap cleanup EXIT

finalize_image() {
    sync
    mountpoint -q "$BOOT_MNT" && umount "$BOOT_MNT"
    mountpoint -q "$ROOT_MNT" && umount "$ROOT_MNT"
    if [ -n "${LOOP:-}" ]; then
        /usr/sbin/losetup -d "$LOOP"
        LOOP=
    fi
    sync
}

mkdir -p "$BOOT_MNT" "$ROOT_MNT"
LOOP=$(/usr/sbin/losetup -f --show -P "$OUTIMG")
mount "${LOOP}p1" "$BOOT_MNT"
mount "${LOOP}p2" "$ROOT_MNT"

cp -f "$K2632" "$BOOT_MNT/boot/zImage-2.6.32-headfix-0003-device"
rm -rf "$ROOT_MNT/lib/modules/2.6.32"
tar xzf "$M2632" -C "$ROOT_MNT"

cat >"$ROOT_MNT/usr/local/bin/wifiup" <<'EOF'
#!/bin/sh
set -eu
modprobe rfkill || true
modprobe lib80211 || true
modprobe lib80211_crypt_wep || true
modprobe lib80211_crypt_tkip || true
modprobe hostap || true
modprobe hostap_cs
ifup wlan0 || wopen Home_guest
ifconfig wlan0
EOF
chmod 0755 "$ROOT_MNT/usr/local/bin/wifiup"

python3 - "$BOOT_MNT/boot/boot.cfg" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text()

old_smoke = (
    "LABEL=2.6.32-optimized smoketest (init=/bin/sh on Cacko mtd2)\n"
    "KERNEL=/boot/zImage-2.6.32-optimized\n"
    "APPEND=root=/dev/mtdblock2 rootfstype=jffs2 rw console=tty1 fbcon=rotate:1 init=/bin/sh\n"
)
new_smoke = (
    "LABEL=2.6.32-headfix-0003-device smoketest (init=/bin/sh on Cacko mtd2)\n"
    "KERNEL=/boot/zImage-2.6.32-headfix-0003-device\n"
    "APPEND=root=/dev/mtdblock2 rootfstype=jffs2 rw console=tty1 fbcon=rotate:1 init=/bin/sh\n"
)

old_cacko = (
    "LABEL=2.6.32-optimized + Cacko mtd2 + cacko-surgery\n"
    "KERNEL=/boot/zImage-2.6.32-optimized\n"
    "APPEND=root=/dev/mtdblock2 rootfstype=jffs2 rw console=tty1 fbcon=rotate:1\n"
)
new_cacko = (
    "LABEL=2.6.32-headfix-0003-device + Cacko mtd2 + cacko-surgery\n"
    "KERNEL=/boot/zImage-2.6.32-headfix-0003-device\n"
    "APPEND=root=/dev/mtdblock2 rootfstype=jffs2 rw console=tty1 fbcon=rotate:1\n"
)

if old_smoke in text:
    text = text.replace(old_smoke, new_smoke)
if old_cacko in text:
    text = text.replace(old_cacko, new_cacko)

debian_2632 = (
    "LABEL=Debian armel + 2.6.32-headfix-0003-device\n"
    "KERNEL=/boot/zImage-2.6.32-headfix-0003-device\n"
    "APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait console=tty1 fbcon=rotate:1\n"
)

anchor = (
    "LABEL=2.6.32-headfix-0003-device smoketest (init=/bin/sh on Cacko mtd2)\n"
    "KERNEL=/boot/zImage-2.6.32-headfix-0003-device\n"
    "APPEND=root=/dev/mtdblock2 rootfstype=jffs2 rw console=tty1 fbcon=rotate:1 init=/bin/sh\n"
)

if debian_2632 not in text:
    if anchor in text:
        text = text.replace(anchor, debian_2632 + "\n" + anchor)
    else:
        text += "\n" + debian_2632

path.write_text(text)
PY

finalize_image
gzip -c "$OUTIMG" > "$OUTGZ"
ls -lh "$OUT3113TGZ" "$OUTGZ"
