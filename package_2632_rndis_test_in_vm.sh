#!/bin/bash
set -euo pipefail

BASE=${BASE:-/media/psf/zaurus}
OUT=${OUT:-$BASE/codex-builds}
WORK=${WORK:-/tmp/zaurus-rndis-test}
TAG=${TAG:-2.6.32-rndis}
ROOTFS=${ROOTFS:-$BASE/debian-armel-squeeze-borzoi-configured.tar.gz}
MODULES=${MODULES:-$BASE/built-modules/modules-${TAG}.tar.gz}
Z_SD=${Z_SD:-$BASE/built-modules/zImage-${TAG}-sdtest}
Z_NAND=${Z_NAND:-$BASE/built-modules/zImage-${TAG}-nand}
CONFIG_NAND=${CONFIG_NAND:-$BASE/built-modules/config-${TAG}-nand}
SYSMAP_NAND=${SYSMAP_NAND:-$BASE/built-modules/System.map-${TAG}-nand}
IMG=${IMG:-$OUT/sd-${TAG}-rndis-test.img}
IMG_GZ=${IMG_GZ:-$IMG.gz}
NAND_OUT_NAME=${NAND_OUT_NAME:-sd-update-direct-${TAG}-rndis-nand}

HOST_ADDR=${HOST_ADDR:-02:11:22:33:44:01}
DEV_ADDR=${DEV_ADDR:-02:11:22:33:44:02}
Z_ADDR=${Z_ADDR:-192.168.7.2}

for f in "$ROOTFS" "$MODULES" "$Z_SD" "$Z_NAND"; do
    if [ ! -s "$f" ]; then
        echo "Missing required file: $f" >&2
        exit 1
    fi
done

mkdir -p "$OUT"
rm -rf "$WORK"
mkdir -p "$WORK/rootfs" "$WORK/rootfs.skel" "$WORK/boot"

cat >"$WORK/rndis-init" <<EOF
#!/bin/sh
PATH=/sbin:/bin:/usr/sbin:/usr/bin
export PATH

mount -t proc proc /proc 2>/dev/null || true
mount -t sysfs sysfs /sys 2>/dev/null || true
mount -t devtmpfs devtmpfs /dev 2>/dev/null || mount -t tmpfs tmpfs /dev 2>/dev/null || true
mkdir -p /dev/pts /tmp /var/run /var/lock /root
mount -t devpts devpts /dev/pts 2>/dev/null || true
[ -e /dev/console ] || mknod /dev/console c 5 1
[ -e /dev/null ] || mknod /dev/null c 1 3
[ -e /dev/tty1 ] || mknod /dev/tty1 c 4 1

echo "=== RNDIS init for Zaurus 2.6.32 ===" >/dev/console
uname -a >/dev/console 2>&1 || true

insmod /lib/modules/2.6.32/kernel/drivers/usb/core/usbcore.ko >/dev/console 2>&1 || true
insmod /lib/modules/2.6.32/kernel/drivers/usb/gadget/g_ether.ko \\
    use_eem=0 host_addr=$HOST_ADDR dev_addr=$DEV_ADDR >/dev/console 2>&1 || true

sleep 2
ifconfig usb0 $Z_ADDR netmask 255.255.255.0 up >/dev/console 2>&1 || true
route add default gw 192.168.7.1 usb0 >/dev/console 2>&1 || true

echo "RNDIS target: root@$Z_ADDR password=zaurus" >/dev/console
echo "Host side: set RNDIS/USB Ethernet to 192.168.7.1/24" >/dev/console

if [ -x /usr/sbin/sshd ]; then
    mkdir -p /var/run/sshd
    /usr/sbin/sshd >/dev/console 2>&1 || true
fi

if [ -x /sbin/getty ]; then
    /sbin/getty 115200 tty1 &
fi

exec /bin/sh </dev/console >/dev/console 2>&1
EOF
chmod 0755 "$WORK/rndis-init"

echo "Preparing SD rootfs..."
tar xzf "$ROOTFS" -C "$WORK/rootfs"
tar xzf "$MODULES" -C "$WORK/rootfs"
install -m 0755 "$WORK/rndis-init" "$WORK/rootfs/sbin/rndis-init"
# Do not chroot into ARM from the x86 VM. The configured Debian rootfs already
# uses this SHA-512 hash for password "zaurus"; enforce it textually.
if [ -f "$WORK/rootfs/etc/shadow" ]; then
    sed -i 's#^root:[^:]*:#root:$6$6PfRjNsC$2BTo6317411gxqIZ6fWrrsmmCtozF5iCvIkPm8Dyu6WA1ltazf1A4XyNaRaSc5Yyx4Vv55Y/cV2YkMihvJ78Y.:#' \
        "$WORK/rootfs/etc/shadow"
fi

mkdir -p "$WORK/boot/boot"
cp -f "$Z_SD" "$WORK/boot/zImage-rndis"
cat >"$WORK/boot/boot.cfg" <<EOF
LABEL=2.6.32 RNDIS SD test
KERNEL=/zImage-rndis
APPEND=console=tty1 noinitrd root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/sbin/rndis-init debug
EOF
cp -f "$WORK/boot/boot.cfg" "$WORK/boot/boot/boot.cfg"

echo "Creating 512 MiB SD image..."
rm -f "$IMG" "$IMG_GZ"
dd if=/dev/zero of="$IMG" bs=1M count=512 status=none
sfdisk "$IMG" >/dev/null <<'EOF'
label: dos
unit: sectors

start=2048, size=65536, type=83, bootable
start=67584, type=83
EOF

LOOP=$(sudo losetup --find --partscan --show "$IMG")
cleanup()
{
    set +e
    mountpoint -q "$WORK/mntboot" && sudo umount "$WORK/mntboot"
    mountpoint -q "$WORK/mntroot" && sudo umount "$WORK/mntroot"
    [ -n "${LOOP:-}" ] && sudo losetup -d "$LOOP" 2>/dev/null
}
trap cleanup EXIT

mkdir -p "$WORK/mntboot" "$WORK/mntroot"
sudo mkfs.ext2 -F -L BOOT "${LOOP}p1" >/dev/null
sudo mkfs.ext2 -F -L ROOTFS "${LOOP}p2" >/dev/null
sudo mount "${LOOP}p1" "$WORK/mntboot"
sudo mount "${LOOP}p2" "$WORK/mntroot"
sudo cp -a "$WORK/boot/." "$WORK/mntboot/"
sudo tar cpf - -C "$WORK/rootfs" . | (cd "$WORK/mntroot" && sudo tar xpf -)
sync
sudo umount "$WORK/mntboot"
sudo umount "$WORK/mntroot"
sudo losetup -d "$LOOP"
LOOP=
sync
gzip -c "$IMG" > "$IMG_GZ"

echo "Preparing NAND updater pack..."
MODWORK="$WORK/modules-nand"
rm -rf "$MODWORK"
mkdir -p "$MODWORK"
tar xzf "$MODULES" -C "$MODWORK"
mkdir -p "$MODWORK/sbin"
install -m 0755 "$WORK/rndis-init" "$MODWORK/sbin/rndis-init"
tar czf "$OUT/modules-${TAG}-rndis-nand.tar.gz" -C "$MODWORK" .

KERNEL="$Z_NAND" \
MODULES="$OUT/modules-${TAG}-rndis-nand.tar.gz" \
CONFIG="$CONFIG_NAND" \
SYSMAP="$SYSMAP_NAND" \
OUT_NAME="$NAND_OUT_NAME" \
    "$BASE/make_sd_update_direct_2632_nand_pack.sh"

cat >"$OUT/README-${TAG}-rndis-test.txt" <<EOF
RNDIS test artifacts
====================

SD smoke image:
  $IMG_GZ

Direct NAND updater pack:
  $OUT/${NAND_OUT_NAME}-20260509.tar.gz

Expected host setup:
  Zaurus usb0:  $Z_ADDR/24
  Host RNDIS:   192.168.7.1/24
  SSH:          root@$Z_ADDR
  Password:     zaurus

Notes:
  - This is RNDIS, not ECM/NCM/EEM.
  - macOS usually has no native RNDIS network driver. For Mac testing, attach
    the USB device to a Linux/Windows VM or test on a Windows/Linux host.
  - The kernel cmdline starts /sbin/rndis-init, so no Zaurus keyboard input is
    required for USB network bring-up.
EOF

echo "Created:"
ls -lh "$IMG_GZ" "$OUT/modules-${TAG}-rndis-nand.tar.gz" "$OUT/${NAND_OUT_NAME}-20260509.tar.gz" "$OUT/README-${TAG}-rndis-test.txt"
