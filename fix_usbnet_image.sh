#!/bin/bash
set -euo pipefail

if [ "$#" -ne 4 ]; then
    echo "usage: $0 IMAGE WORKSPACE KERNEL MODULES_TGZ" >&2
    exit 1
fi

IMG="$1"
WORKSPACE="$2"
KERNEL="$3"
MODULES_TGZ="$4"

BOOT_MNT=/mnt/zaurus-boot
ROOT_MNT=/mnt/zaurus-root
LOOP=

cleanup() {
    set +e
    sync
    mountpoint -q "$BOOT_MNT" && umount "$BOOT_MNT"
    mountpoint -q "$ROOT_MNT" && umount "$ROOT_MNT"
    [ -n "${LOOP:-}" ] && losetup -d "$LOOP"
}
trap cleanup EXIT

mkdir -p "$BOOT_MNT" "$ROOT_MNT"

losetup -fP "$IMG"
LOOP="$(losetup -a | awk -F: -v img="$IMG" '$0 ~ img {print $1}' | tail -n1)"
[ -n "$LOOP" ] || { echo "failed to find loop device for $IMG" >&2; exit 1; }

mount "${LOOP}p1" "$BOOT_MNT"
mount "${LOOP}p2" "$ROOT_MNT"

cp -f "$KERNEL" "$BOOT_MNT/boot/zImage-3113"

python3 - "$BOOT_MNT/boot/boot.cfg" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text()
text = text.replace(
    "LABEL=Debian armel + USB_ETH kernel (new build)\n"
    "KERNEL=/boot/zImage-3113\n"
    "APPEND=root=LABEL=ROOTFS rootfstype=ext2 rw rootwait console=tty1 fbcon=rotate:1\n",
    "LABEL=Debian armel + USB_ETH kernel (fixed)\n"
    "KERNEL=/boot/zImage-3113\n"
    "APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait console=tty1 fbcon=rotate:1\n",
)
text = text.replace(
    "LABEL=Debian via /dev/mmcblk0p2 (explicit SD)\n"
    "KERNEL=/boot/zImage-3113\n"
    "APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait console=tty1 fbcon=rotate:1\n",
    "LABEL=Debian via /dev/mmcblk0p2 (fallback)\n"
    "KERNEL=/boot/zImage-3113\n"
    "APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait console=tty1 fbcon=rotate:1\n",
)
path.write_text(text)
PY

rm -rf "$ROOT_MNT/lib/modules/3.11.3-c3x00"
tar xzf "$MODULES_TGZ" -C "$ROOT_MNT"

mkdir -p "$ROOT_MNT/usr/local/bin"
mkdir -p "$ROOT_MNT/etc/apm/event.d"

cat >"$ROOT_MNT/usr/local/bin/usbnet" <<'EOF'
#!/bin/sh
set -eu
modprobe g_ether
ifup usb0 || ifconfig usb0 192.168.2.2 netmask 255.255.255.0 up
/etc/init.d/ssh start >/dev/null 2>&1 || true
ifconfig usb0
EOF

cat >"$ROOT_MNT/usr/local/bin/wopen" <<'EOF'
#!/bin/sh
set -eu
SSID="${1:?usage: wopen SSID [iface]}"
IFACE="${2:-wlan0}"
killall wpa_supplicant 2>/dev/null || true
printf 'network={\nssid="%s"\nkey_mgmt=NONE\n}\n' "$SSID" >/tmp/wopen.conf
ifconfig "$IFACE" up
wpa_supplicant -B -Dwext -i "$IFACE" -c /tmp/wopen.conf
dhclient "$IFACE"
ifconfig "$IFACE"
EOF

cat >"$ROOT_MNT/usr/local/bin/wwpa" <<'EOF'
#!/bin/sh
set -eu
SSID="${1:?usage: wwpa SSID PASS [iface]}"
PASS="${2:?usage: wwpa SSID PASS [iface]}"
IFACE="${3:-wlan0}"
killall wpa_supplicant 2>/dev/null || true
printf 'network={\nssid="%s"\npsk="%s"\nkey_mgmt=WPA-PSK\n}\n' "$SSID" "$PASS" >/tmp/wwpa.conf
ifconfig "$IFACE" up
wpa_supplicant -B -Dwext -i "$IFACE" -c /tmp/wwpa.conf
dhclient "$IFACE"
ifconfig "$IFACE"
EOF

cat >"$ROOT_MNT/usr/local/bin/nethelp" <<'EOF'
#!/bin/sh
cat <<'HELP'
usbnet
  Load g_ether, raise usb0, start sshd, print usb0 status.

wopen SSID
  Connect wlan0 to an open Wi-Fi network and request DHCP.

wwpa SSID PASS
  Connect wlan0 to a WPA-PSK Wi-Fi network and request DHCP.

Mac USB host side:
  sudo ifconfig enX 192.168.2.1 netmask 255.255.255.0 up
  ssh root@192.168.2.2
HELP
EOF

cat >"$ROOT_MNT/usr/local/bin/apm" <<'EOF'
#!/bin/sh
case "${1:-}" in
    -s|--suspend)
        echo "Suspend is disabled in this SD-rootfs build: mmc resume corrupts /dev/mmcblk0p2."
        echo "Use shutdown or reboot instead."
        exit 1
        ;;
esac

if [ -r /proc/apm ]; then
    cat /proc/apm
    exit 0
fi

echo "apm info unavailable"
exit 1
EOF

cat >"$ROOT_MNT/usr/local/bin/pm-suspend" <<'EOF'
#!/bin/sh
echo "pm-suspend blocked: SD rootfs resume is not safe on this build."
exit 1
EOF

cat >"$ROOT_MNT/usr/local/bin/pm-hibernate" <<'EOF'
#!/bin/sh
echo "pm-hibernate blocked: SD rootfs resume is not safe on this build."
exit 1
EOF

cat >"$ROOT_MNT/etc/apm/event.d/00-block-suspend" <<'EOF'
#!/bin/sh
case "${1:-}" in
    suspend|hibernate)
        echo "Suspend blocked: SD rootfs resume is not safe on this build." >&2
        exit 1
        ;;
esac
exit 0
EOF

chmod 0755 \
    "$ROOT_MNT/usr/local/bin/apm" \
    "$ROOT_MNT/usr/local/bin/usbnet" \
    "$ROOT_MNT/usr/local/bin/wopen" \
    "$ROOT_MNT/usr/local/bin/wwpa" \
    "$ROOT_MNT/usr/local/bin/nethelp" \
    "$ROOT_MNT/usr/local/bin/pm-suspend" \
    "$ROOT_MNT/usr/local/bin/pm-hibernate"

chmod 0755 "$ROOT_MNT/etc/apm/event.d/00-block-suspend"

if ! grep -q '^allow-hotplug wlan0$' "$ROOT_MNT/etc/network/interfaces"; then
cat >>"$ROOT_MNT/etc/network/interfaces" <<'EOF'

allow-hotplug wlan0
iface wlan0 inet dhcp
    wpa-driver wext
    wpa-ssid Home_guest
    wpa-key-mgmt NONE
EOF
fi

mkdir -p "$ROOT_MNT/etc/wpa_supplicant"
cat >"$ROOT_MNT/etc/wpa_supplicant/wpa_supplicant-home_guest.conf" <<'EOF'
network={
    ssid="Home_guest"
    key_mgmt=NONE
}
EOF

cat >"$ROOT_MNT/root/NET-README.txt" <<'EOF'
Quick network commands:

  usbnet
  wopen SSID
  wwpa SSID PASS
  nethelp

Preconfigured:

  ifup wlan0
  Home_guest (open Wi-Fi)

Suspend:

  blocked in userspace on this build
  reason: SD rootfs on /dev/mmcblk0p2 throws I/O errors after resume
EOF

sync
echo "patched $IMG"
