#!/bin/bash
set -euo pipefail

ARTDIR=/media/psf/zaurus/codex-builds
OUTIMG=/tmp/sd-2632-ksafe-debian-autowifi.img
OUTGZ="$ARTDIR/sd-2632-ksafe-debian-autowifi.img.gz"
IMG_SIZE_MIB=${IMG_SIZE_MIB:-512}

ROOT_TGZ=/media/psf/zaurus/debian-armel-squeeze-borzoi-configured.tar.gz
KFB=${KFB:-/media/psf/zaurus/built-modules/zImage-2.6.32-headfix-0003-device-ksafe-mfp-fb}
KNOFB=${KNOFB:-/media/psf/zaurus/built-modules/zImage-2.6.32-headfix-0003-device-ksafe-mfp-nofb}
MFB=${MFB:-/media/psf/zaurus/built-modules/modules-2.6.32-headfix-0003-device-ksafe-mfp-fb.tar.gz}
KCTL=${KCTL:-/media/psf/zaurus/sd-test-boot/boot/zImage-2420}
DROPBEAR_DIR=${DROPBEAR_DIR:-/media/psf/zaurus/codex-builds/dropbear-armel-squeeze}

BOOT_MNT=/mnt/zaurus-ksafe-deb-boot
ROOT_MNT=/mnt/zaurus-ksafe-deb-root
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
    [ -n "${LOOP:-}" ] && /usr/sbin/losetup -d "$LOOP" && LOOP=
    sync
}

mkdir -p "$BOOT_MNT" "$ROOT_MNT" "$ARTDIR"
rm -f "$OUTIMG" "$OUTGZ"

/bin/dd if=/dev/zero of="$OUTIMG" bs=1M count="$IMG_SIZE_MIB" status=none
/sbin/sfdisk "$OUTIMG" >/tmp/sfdisk-ksafe-debian-autowifi.log <<'EOF'
label: dos
unit: sectors

2048,131072,L,*
133120,,L
EOF

LOOP=$(/usr/sbin/losetup -f --show -P "$OUTIMG")

/sbin/mkfs.ext2 -q -b 1024 -L BOOT "${LOOP}p1"
/sbin/mkfs.ext2 -q -L ROOTFS "${LOOP}p2"

mount "${LOOP}p1" "$BOOT_MNT"
mount "${LOOP}p2" "$ROOT_MNT"

tar xzf "$ROOT_TGZ" -C "$ROOT_MNT"
rm -rf "$ROOT_MNT/lib/modules/2.6.32"
tar xzf "$MFB" -C "$ROOT_MNT"
/sbin/depmod -b "$ROOT_MNT" 2.6.32 || true
find "$ROOT_MNT/lib/modules/2.6.32" -name 'modules.builtin*.bin' -size 0 -delete 2>/dev/null || true

if [ -d /media/psf/zaurus/cacko-qpe-chroot ]; then
    rm -rf "$ROOT_MNT/opt/cacko"
    mkdir -p "$ROOT_MNT/opt/cacko"
    tar cpf - -C /media/psf/zaurus/cacko-qpe-chroot . | tar xpf - -C "$ROOT_MNT/opt/cacko"
fi

if [ -x "$DROPBEAR_DIR/dropbear" ]; then
    mkdir -p "$ROOT_MNT/usr/sbin" "$ROOT_MNT/usr/bin" "$ROOT_MNT/etc/dropbear"
    cp -f "$DROPBEAR_DIR/dropbear" "$ROOT_MNT/usr/sbin/dropbear"
    cp -f "$DROPBEAR_DIR/dropbearkey" "$ROOT_MNT/usr/bin/dropbearkey"
    cp -f "$DROPBEAR_DIR/dbclient" "$ROOT_MNT/usr/bin/dbclient"
    cp -f "$DROPBEAR_DIR/dropbearconvert" "$ROOT_MNT/usr/bin/dropbearconvert"
    chmod 0755 "$ROOT_MNT/usr/sbin/dropbear" "$ROOT_MNT/usr/bin/dropbearkey" \
        "$ROOT_MNT/usr/bin/dbclient" "$ROOT_MNT/usr/bin/dropbearconvert"
    arm-linux-gnueabi-strip "$ROOT_MNT/usr/sbin/dropbear" "$ROOT_MNT/usr/bin/dropbearkey" \
        "$ROOT_MNT/usr/bin/dbclient" "$ROOT_MNT/usr/bin/dropbearconvert" 2>/dev/null || true
else
    echo "WARNING: Dropbear binaries not found in $DROPBEAR_DIR; image will keep nc/telnet fallbacks only" >&2
fi

mkdir -p "$BOOT_MNT/boot"
cp -f "$KFB" "$BOOT_MNT/zImage-ksafe"
cp -f "$KFB" "$BOOT_MNT/boot/zImage-ksafe"
cp -f "$KNOFB" "$BOOT_MNT/zImage-ksafe-nofb"
cp -f "$KNOFB" "$BOOT_MNT/boot/zImage-ksafe-nofb"
cp -f "$KCTL" "$BOOT_MNT/zImage-2420"
cp -f "$KCTL" "$BOOT_MNT/boot/zImage-2420"

cat >"$ROOT_MNT/etc/wpa_supplicant/wpa_supplicant-home_guest.conf" <<'EOF'
ctrl_interface=/var/run/wpa_supplicant
network={
    ssid="Home_guest"
    key_mgmt=NONE
}
EOF
chmod 0600 "$ROOT_MNT/etc/wpa_supplicant/wpa_supplicant-home_guest.conf"

python3 - "$ROOT_MNT/etc/ssh/sshd_config" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text()
replacements = {
    "UsePrivilegeSeparation yes": "UsePrivilegeSeparation no",
    "UsePAM yes": "UsePAM no",
    "#PasswordAuthentication yes": "PasswordAuthentication yes",
}
for old, new in replacements.items():
    text = text.replace(old, new)
if "PermitRootLogin yes" not in text:
    text += "\nPermitRootLogin yes\n"
if "PasswordAuthentication yes" not in text:
    text += "\nPasswordAuthentication yes\n"
if "UsePAM no" not in text:
    text += "\nUsePAM no\n"
if "UsePrivilegeSeparation no" not in text:
    text += "\nUsePrivilegeSeparation no\n"
path.write_text(text)
PY

python3 - "$ROOT_MNT/etc/shadow" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
root_hash = "$1$zaurus$sImWRkuGA3m0LkycaCO6E."
lines = []
for line in path.read_text().splitlines():
    if line.startswith("root:"):
        parts = line.split(":")
        parts[1] = root_hash
        line = ":".join(parts)
    lines.append(line)
path.write_text("\n".join(lines) + "\n")
PY
ROOT_HASH='$1$zaurus$sImWRkuGA3m0LkycaCO6E.'
sed -i "s|^root:[^:]*:|root:${ROOT_HASH}:|" "$ROOT_MNT/etc/shadow"
if ! grep -q '^root:\$1\$zaurus\$sImWRkuGA3m0LkycaCO6E\.:' "$ROOT_MNT/etc/shadow"; then
    echo "ERROR: failed to set root password hash in $ROOT_MNT/etc/shadow" >&2
    grep '^root:' "$ROOT_MNT/etc/shadow" >&2 || true
    exit 1
fi

# The Squeeze OpenSSH server is too old for current macOS OpenSSH and resets
# the handshake. Keep the package installed for reference, but do not autostart
# it; ksafe-net starts Dropbear on tcp/22 and tcp/2222 instead.
find "$ROOT_MNT/etc" -path '*/rc*.d/S*ssh' -type l -delete 2>/dev/null || true

cat >"$ROOT_MNT/etc/ksafe-release" <<EOF
KSAFE_IMAGE=sd-2632-ksafe-debian-autowifi
KSAFE_BUILD_DATE=$(date -u +%Y-%m-%dT%H:%M:%SZ)
KSAFE_RAW_SIZE_MIB=$IMG_SIZE_MIB
KSAFE_KERNEL=2.6.32-headfix-0003-device-ksafe-mfp-fb
KSAFE_ROOTFS=Debian-Squeeze-armel-plus-Cacko-QPe-chroot
KSAFE_REMOTE=Dropbear-22-and-2222-plus-nc2323-diag2324-update2325-telnet2326
KSAFE_ROOT_PASSWORD=zaurus
EOF
chmod 0644 "$ROOT_MNT/etc/ksafe-release"

cat >"$ROOT_MNT/root/autowifi.sh" <<'EOF'
#!/bin/sh
PATH=/sbin:/bin:/usr/sbin:/usr/bin:/usr/local/sbin:/usr/local/bin
export PATH

LOG=/root/autowifi.log
exec >"$LOG" 2>&1
CONSOLE_SPAM="${CONSOLE_SPAM:-1}"

say() {
    echo "$*"
    echo "$*" >/dev/console 2>/dev/null || true
}

mountpoint() {
    grep -q " $1 " /proc/mounts 2>/dev/null
}

mount -t proc proc /proc 2>/dev/null || true
mountpoint /sys || mount -t sysfs sysfs /sys 2>/dev/null || true
mountpoint /dev/pts || {
    mkdir -p /dev/pts
    mount -t devpts devpts /dev/pts 2>/dev/null || true
}
mkdir -p /var/run /var/run/wpa_supplicant /var/log /tmp /root

say "=== KSAFE Debian AutoWiFi boot ==="
uname -a
cat /proc/cmdline

say "Preparing modules"
true

say "Starting PCMCIA/CardBus layer"
/etc/init.d/pcmciautils start 2>/dev/null || true
pccardctl status 2>/dev/null || true
pccardctl ident 2>/dev/null || true

say "Loading Wi-Fi modules"
insmod /lib/modules/2.6.32/kernel/net/rfkill/rfkill.ko 2>/dev/null || true
insmod /lib/modules/2.6.32/kernel/net/wireless/lib80211.ko 2>/dev/null || true
insmod /lib/modules/2.6.32/kernel/net/wireless/lib80211_crypt_wep.ko 2>/dev/null || true
insmod /lib/modules/2.6.32/kernel/net/wireless/lib80211_crypt_tkip.ko 2>/dev/null || true
insmod /lib/modules/2.6.32/kernel/net/wireless/lib80211_crypt_ccmp.ko 2>/dev/null || true
insmod /lib/modules/2.6.32/kernel/drivers/net/wireless/hostap/hostap.ko 2>/dev/null || true
insmod /lib/modules/2.6.32/kernel/drivers/net/wireless/hostap/hostap_cs.ko 2>/dev/null || true
sleep 3

say "Interfaces after hostap_cs"
cat /proc/net/dev 2>/dev/null || true
ifconfig -a 2>/dev/null || true
dmesg | tail -80

IFACE=
for n in wlan0 wifi0 eth0; do
    if ifconfig "$n" >/dev/null 2>&1; then
        IFACE="$n"
        break
    fi
done

if [ -z "$IFACE" ]; then
    say "NO WIFI INTERFACE FOUND"
    say "Leaving shell on console. Log: /root/autowifi.log"
    exec /bin/sh </dev/console >/dev/console 2>&1
fi

say "Using interface $IFACE"
ifconfig "$IFACE" up 2>/dev/null || true
killall wpa_supplicant 2>/dev/null || true
wpa_supplicant -B -Dwext -i"$IFACE" -c /etc/wpa_supplicant/wpa_supplicant-home_guest.conf || true
sleep 5

say "Setting static IP and trying DHCP on $IFACE"
killall dhclient 2>/dev/null || true
ifconfig "$IFACE" 192.168.4.191 netmask 255.255.255.0 up || true
route add default gw 192.168.4.1 "$IFACE" 2>/dev/null || true
dhclient -1 -v "$IFACE" || true
ifconfig "$IFACE" 192.168.4.191 netmask 255.255.255.0 up || true
route add default gw 192.168.4.1 "$IFACE" 2>/dev/null || true
sleep 2

IP="$(ifconfig "$IFACE" 2>/dev/null | sed -n 's/.*inet addr:\([0-9.]*\).*/\1/p' | head -1)"
if [ -z "$IP" ]; then
    IP="$(ifconfig "$IFACE" 2>/dev/null | sed -n 's/.*inet \([0-9.]*\).*/\1/p' | head -1)"
fi

say "Starting Dropbear SSH on tcp/22 and tcp/2222"
killall sshd 2>/dev/null || true
killall dropbear 2>/dev/null || true
mkdir -p /etc/dropbear /var/run
if [ -x /usr/bin/dropbearkey ]; then
    [ -s /etc/dropbear/dropbear_ed25519_host_key ] || /usr/bin/dropbearkey -t ed25519 -f /etc/dropbear/dropbear_ed25519_host_key >>"$LOG" 2>&1 || true
    [ -s /etc/dropbear/dropbear_ecdsa_host_key ] || /usr/bin/dropbearkey -t ecdsa -f /etc/dropbear/dropbear_ecdsa_host_key >>"$LOG" 2>&1 || true
    [ -s /etc/dropbear/dropbear_rsa_host_key ] || /usr/bin/dropbearkey -t rsa -s 2048 -f /etc/dropbear/dropbear_rsa_host_key >>"$LOG" 2>&1 || true
fi
if [ -x /usr/sbin/dropbear ]; then
    /usr/sbin/dropbear -E -R -p 22 -p 2222 >>"$LOG" 2>&1 &
else
    say "Dropbear binary missing; trying legacy sshd as fallback"
    rm -f /etc/ssh/sshd_not_to_be_run
    mkdir -p /var/run/sshd
    /usr/sbin/sshd -e -D >>"$LOG" 2>&1 &
fi
sleep 2

say "Starting emergency nc shell on tcp/2323"
(
    while true; do
        /bin/nc -l -p 2323 -e /bin/sh >>"$LOG" 2>&1
        sleep 1
    done
) &

say "Starting development telnet shell on tcp/2326"
(
    while true; do
        /bin/busybox telnetd -l /bin/sh -p 2326 >>"$LOG" 2>&1
        sleep 5
    done
) &

say "Starting diagnostic dump on tcp/2324"
(
    while true; do
        {
            echo "DIAG_BEGIN"
            date 2>/dev/null || true
            uname -a
            echo "--- cmdline ---"
            cat /proc/cmdline 2>/dev/null || true
            echo "--- ifconfig ---"
            ifconfig -a 2>/dev/null || true
            echo "--- route ---"
            route -n 2>/dev/null || true
            echo "--- modules ---"
            cat /proc/modules 2>/dev/null || true
            echo "--- dmesg tail ---"
            dmesg 2>/dev/null | tail -180 || true
            echo "--- hardware audit ---"
            /usr/local/sbin/ksafe-hw-audit 2>/dev/null || true
            echo "--- ksafe status ---"
            /usr/local/sbin/ksafe-status 2>/dev/null || true
            echo "--- autowifi log ---"
            sed -n '1,260p' "$LOG" 2>/dev/null || true
            echo "DIAG_END"
        } | /bin/nc -l -p 2324 >>"$LOG" 2>&1
        sleep 1
    done
) &

say "Starting tar update receiver on tcp/2325"
(
    while true; do
        mkdir -p /mnt/boot
        mount /dev/mmcblk0p1 /mnt/boot 2>/dev/null || true
        /bin/nc -l -p 2325 | tar xzpf - -C / >>"$LOG" 2>&1
        sync
        echo "NET_UPDATE_DONE" >/dev/console 2>/dev/null || true
        sleep 1
    done
) &

say "=== NETWORK RESULT ==="
ifconfig "$IFACE" 2>/dev/null || true
route -n 2>/dev/null || true
cat /etc/resolv.conf 2>/dev/null || true
say "SSH target should be: root@$IP or root@$IP -p 2222  password: zaurus"
say "Dev shells: nc $IP 2323, telnet $IP 2326"

while true; do
    IP="$(ifconfig "$IFACE" 2>/dev/null | sed -n 's/.*inet addr:\([0-9.]*\).*/\1/p' | head -1)"
    [ -n "$IP" ] || IP="NO_IP_YET"
    if [ "$CONSOLE_SPAM" = "1" ]; then
        echo "WiFi $IFACE IP=$IP SSH=root@$IP alt=2222 password=zaurus shell=$IP:2323 diag=$IP:2324 update=$IP:2325 telnet=$IP:2326" >/dev/console 2>/dev/null || true
    fi
    sleep 10
done
EOF
chmod 0755 "$ROOT_MNT/root/autowifi.sh"
mkdir -p "$ROOT_MNT/usr/local/sbin"
cp -f "$ROOT_MNT/root/autowifi.sh" "$ROOT_MNT/usr/local/sbin/ksafe-net"
chmod 0755 "$ROOT_MNT/usr/local/sbin/ksafe-net"

cat >"$ROOT_MNT/usr/local/sbin/ksafe-hw-audit" <<'EOF'
#!/bin/sh
PATH=/sbin:/bin:/usr/sbin:/usr/bin:/usr/local/sbin:/usr/local/bin
export PATH

section() {
    echo
    echo "=== $* ==="
}

section uname
uname -a 2>/dev/null || true

section cmdline
cat /proc/cmdline 2>/dev/null || true

section mounts
mount 2>/dev/null || cat /proc/mounts 2>/dev/null || true

section filesystems
cat /proc/filesystems 2>/dev/null || true

section block
cat /proc/partitions 2>/dev/null || true
ls -l /dev/mmc* /dev/sd* /dev/mtd* 2>/dev/null || true

section mtd
cat /proc/mtd 2>/dev/null || true

section pcmcia
pccardctl status 2>/dev/null || true
pccardctl ident 2>/dev/null || true
cat /sys/class/pcmcia_socket/*/card_type 2>/dev/null || true

section network
ifconfig -a 2>/dev/null || true
route -n 2>/dev/null || true
cat /proc/net/dev 2>/dev/null || true
cat /proc/modules 2>/dev/null | grep -E 'hostap|lib80211|usb|pxa27x|g_ether|snd|mmc|pcmcia|pata|rfkill' || true

section framebuffer
ls -l /dev/fb* 2>/dev/null || true
for f in /sys/class/graphics/fb*; do
    [ -d "$f" ] || continue
    echo "$f"
    for n in name virtual_size bits_per_pixel modes rotate blank; do
        [ -r "$f/$n" ] && printf '  %s=' "$n" && cat "$f/$n"
    done
done

section input
cat /proc/bus/input/devices 2>/dev/null || true
ls -l /dev/input/* 2>/dev/null || true

section sound
cat /proc/asound/cards 2>/dev/null || true
cat /proc/asound/devices 2>/dev/null || true

section leds
for l in /sys/class/leds/*; do
    [ -d "$l" ] || continue
    echo "$l"
    [ -r "$l/brightness" ] && printf '  brightness=' && cat "$l/brightness"
    [ -r "$l/trigger" ] && printf '  trigger=' && cat "$l/trigger"
done

section power
cat /proc/apm 2>/dev/null || true
cat /sys/power/state 2>/dev/null || true

section rtc
cat /proc/driver/rtc 2>/dev/null || true
ls -l /dev/rtc* 2>/dev/null || true

section dmesg_tail
dmesg 2>/dev/null | tail -220 || true
EOF
chmod 0755 "$ROOT_MNT/usr/local/sbin/ksafe-hw-audit"

cat >"$ROOT_MNT/usr/local/sbin/ksafe-status" <<'EOF'
#!/bin/sh
PATH=/sbin:/bin:/usr/sbin:/usr/bin:/usr/local/sbin:/usr/local/bin
export PATH

echo "=== ksafe status ==="
[ -r /etc/ksafe-release ] && cat /etc/ksafe-release

echo
echo "--- kernel ---"
uname -a 2>/dev/null || true
cat /proc/cmdline 2>/dev/null || true

echo
echo "--- storage ---"
df -h / /mnt/boot 2>/dev/null || df -h / 2>/dev/null || true
mount 2>/dev/null | sed -n '1,80p' || true

echo
echo "--- network ---"
ifconfig -a 2>/dev/null || true
route -n 2>/dev/null || true
cat /proc/net/dev 2>/dev/null || true

echo
echo "--- listeners ---"
netstat -lnp 2>/dev/null || netstat -ln 2>/dev/null || true
ps w 2>/dev/null | grep -E 'dropbear|wpa_supplicant|nc -l|telnetd|ksafe-net' | grep -v grep || true

echo
echo "--- wifi ---"
pccardctl status 2>/dev/null || true
pccardctl ident 2>/dev/null || true
dmesg 2>/dev/null | grep -i -E 'wifi|wlan|hostap|pcmcia|linkstatus' | tail -80 || true

echo
echo "--- qpe/cacko ---"
ls -ld /opt/cacko /opt/cacko/usr/QtPalmtop.rom 2>/dev/null || true
ls -l /dev/sharp_* /dev/ts /dev/fl 2>/dev/null || true
ps w 2>/dev/null | grep -E 'qpe|qcop|quicklauncher' | grep -v grep || true

echo
echo "--- recent logs ---"
for f in /root/autowifi.log /root/usbnet.log; do
    [ -r "$f" ] || continue
    echo "### $f"
    tail -80 "$f" 2>/dev/null || true
done
EOF
chmod 0755 "$ROOT_MNT/usr/local/sbin/ksafe-status"

cat >"$ROOT_MNT/usr/local/sbin/ksafe-suspend-test" <<'EOF'
#!/bin/sh
PATH=/sbin:/bin:/usr/sbin:/usr/bin:/usr/local/sbin:/usr/local/bin
export PATH

if [ "$1" != "--i-know-this-can-break-sd" ]; then
    cat <<'MSG'
KSAFE suspend/resume is NOT trusted yet.

Older tests after wake produced SD/ext2 I/O errors on /dev/mmcblk0p2.
Do not run this on an important rootfs.

If you deliberately want to collect logs:
  ksafe-suspend-test --i-know-this-can-break-sd
MSG
    exit 2
fi

STAMP="$(date +%Y%m%d-%H%M%S 2>/dev/null || echo no-date)"
DIR="/root/suspend-$STAMP"
mkdir -p "$DIR"

echo "Collecting pre-suspend audit in $DIR"
ksafe-hw-audit >"$DIR/pre-audit.txt" 2>&1 || true
dmesg >"$DIR/pre-dmesg.txt" 2>&1 || true
mount >"$DIR/pre-mount.txt" 2>&1 || true
sync

echo "About to write mem to /sys/power/state"
echo "mem" >/sys/power/state

echo "Back from suspend, collecting post-resume audit"
sleep 2
dmesg >"$DIR/post-dmesg.txt" 2>&1 || true
ksafe-hw-audit >"$DIR/post-audit.txt" 2>&1 || true
mount >"$DIR/post-mount.txt" 2>&1 || true
sync
echo "Suspend test logs: $DIR"
EOF
chmod 0755 "$ROOT_MNT/usr/local/sbin/ksafe-suspend-test"

cat >"$ROOT_MNT/usr/local/sbin/ksafe-usbnet-start" <<'EOF'
#!/bin/sh
PATH=/sbin:/bin:/usr/sbin:/usr/bin:/usr/local/sbin:/usr/local/bin
export PATH

DEV_ADDR="${DEV_ADDR:-02:23:26:32:00:02}"
HOST_ADDR="${HOST_ADDR:-02:23:26:32:00:01}"
IP="${IP:-192.168.2.2}"
PEER="${PEER:-192.168.2.1}"
LOG="${LOG:-/root/usbnet.log}"

exec >>"$LOG" 2>&1
echo
echo "=== ksafe-usbnet-start $(date 2>/dev/null || true) ==="
uname -a
cat /proc/cmdline 2>/dev/null || true

echo "Stopping previous gadget users"
ifconfig usb0 down 2>/dev/null || true
rmmod g_ether 2>/dev/null || true
sleep 1

echo "Loading g_ether dev_addr=$DEV_ADDR host_addr=$HOST_ADDR"
insmod /lib/modules/2.6.32/kernel/drivers/usb/gadget/g_ether.ko \
    dev_addr="$DEV_ADDR" host_addr="$HOST_ADDR" \
    iManufacturer="Sharp" iProduct="Zaurus KSAFE USBNet" iSerialNumber="C3100" || true
sleep 2

echo "Configuring usb0 $IP/24"
ifconfig usb0 "$IP" netmask 255.255.255.0 up || true
route add -host "$PEER" dev usb0 2>/dev/null || true

echo "--- ifconfig usb0 ---"
ifconfig usb0 2>/dev/null || true
echo "--- modules ---"
cat /proc/modules 2>/dev/null | grep -E 'g_ether|pxa27x|usb' || true
echo "--- dmesg tail ---"
dmesg 2>/dev/null | tail -120 || true
echo "Mac side target: if the interface appears, set host IP to $PEER/24 and ping $IP"
echo "Log: $LOG"
EOF
chmod 0755 "$ROOT_MNT/usr/local/sbin/ksafe-usbnet-start"

cat >"$ROOT_MNT/usr/local/sbin/ksafe-usbnet-stop" <<'EOF'
#!/bin/sh
PATH=/sbin:/bin:/usr/sbin:/usr/bin:/usr/local/sbin:/usr/local/bin
export PATH

ifconfig usb0 down 2>/dev/null || true
rmmod g_ether 2>/dev/null || true
dmesg | tail -80 2>/dev/null || true
EOF
chmod 0755 "$ROOT_MNT/usr/local/sbin/ksafe-usbnet-stop"

cat >"$ROOT_MNT/usr/local/sbin/ksafe-cacko-prep" <<'EOF'
#!/bin/sh
PATH=/sbin:/bin:/usr/sbin:/usr/bin:/usr/local/sbin:/usr/local/bin
export PATH

C="${1:-/opt/cacko}"
if [ ! -d "$C" ]; then
    echo "Cacko chroot not found: $C" >&2
    exit 1
fi

mkdir -p "$C/proc" "$C/sys" "$C/dev" "$C/dev/pts" "$C/tmp" "$C/var/run" "$C/home/zaurus"
mount -t proc proc "$C/proc" 2>/dev/null || true
mount -t sysfs sysfs "$C/sys" 2>/dev/null || true
mount --bind /dev "$C/dev" 2>/dev/null || true
mount -t devpts devpts "$C/dev/pts" 2>/dev/null || true
mount --bind /tmp "$C/tmp" 2>/dev/null || true

mkdir -p /proc/driver/battery 2>/dev/null || true
ln -sf /dev/input/event1 /dev/ts 2>/dev/null || true
[ -e /dev/sharp_fl ] && ln -sf /dev/sharp_fl /dev/fl 2>/dev/null || true
[ -e /dev/sharp_buz ] && ln -sf /dev/sharp_buz /dev/buzzer 2>/dev/null || true

echo "Cacko chroot prepared at $C"
echo "Sharp shim status:"
ls -l /dev/sharp_* /dev/fl /dev/ts 2>/dev/null || true
echo "APM shim status:"
cat /proc/apm /proc/apm_bp /proc/apm_bios /proc/driver/battery/chg_status 2>/dev/null || true
EOF
chmod 0755 "$ROOT_MNT/usr/local/sbin/ksafe-cacko-prep"

cat >"$ROOT_MNT/usr/local/sbin/ksafe-qpe-run" <<'EOF'
#!/bin/sh
PATH=/sbin:/bin:/usr/sbin:/usr/bin:/usr/local/sbin:/usr/local/bin
export PATH

C="${CACKO_ROOT:-/opt/cacko}"
LOG="${QPE_LOG:-/root/qpe-$(date +%Y%m%d-%H%M%S 2>/dev/null || echo no-date).log}"

if [ ! -x "$C/usr/QtPalmtop.rom/bin/qpe" ]; then
    echo "qpe binary not found in $C/usr/QtPalmtop.rom/bin/qpe" >&2
    exit 1
fi

ksafe-cacko-prep "$C" >"$LOG.prep" 2>&1 || true

cat >"$C/tmp/ksafe-qpe-once.sh" <<'INNER'
#!/bin/sh
export SHELL=/bin/sh
export QTDIR=/usr/QtPalmtop.rom
export QPEDIR=/usr/QtPalmtop.rom
export PATH=/usr/QtPalmtop.rom/bin:/bin:/sbin:/usr/bin:/usr/sbin
export LD_LIBRARY_PATH=/usr/QtPalmtop.rom/lib:/lib:/usr/lib
export HOME=/home/zaurus
export CRL_DIC_PATH=/usr/QtPalmtop.rom/dic
export QPEUSER=zaurus
export QPEGROUP=qpe
export QWS_DISPLAY="${QWS_DISPLAY:-Transformed:Rot270:Vga:0}"
export TERM=linux

echo "--- qpe env ---"
env | sort
echo "--- devices ---"
ls -l /dev/fb* /dev/input/* /dev/ts /dev/fl /dev/sharp_* 2>/dev/null || true
echo "--- apm ---"
cat /proc/apm /proc/apm_bp /proc/apm_bios /proc/driver/battery/chg_status 2>/dev/null || true
echo "--- fb ---"
cat /sys/class/graphics/fb0/* 2>/dev/null || true
echo "--- launching qpe ---"
exec /usr/QtPalmtop.rom/bin/qpe -qws
INNER
chmod 0755 "$C/tmp/ksafe-qpe-once.sh"

echo "Starting QPe once, log: $LOG"
chroot "$C" /tmp/ksafe-qpe-once.sh >"$LOG" 2>&1
echo "QPe exited with status $?, log: $LOG"
EOF
chmod 0755 "$ROOT_MNT/usr/local/sbin/ksafe-qpe-run"

cat >"$ROOT_MNT/etc/init.d/ksafe-net" <<'EOF'
#!/bin/sh
### BEGIN INIT INFO
# Provides:          ksafe-net
# Required-Start:    $local_fs
# Required-Stop:
# Default-Start:     2 3 4 5
# Default-Stop:
# Short-Description: KSAFE Wi-Fi and diagnostic network
### END INIT INFO

case "$1" in
    start)
        echo "Starting KSAFE Wi-Fi diagnostics"
        CONSOLE_SPAM=0 /usr/local/sbin/ksafe-net &
        ;;
    stop)
        killall ksafe-net 2>/dev/null || true
        killall wpa_supplicant 2>/dev/null || true
        killall nc 2>/dev/null || true
        ;;
    restart)
        "$0" stop
        sleep 1
        "$0" start
        ;;
    *)
        echo "Usage: $0 {start|stop|restart}"
        exit 1
        ;;
esac
exit 0
EOF
chmod 0755 "$ROOT_MNT/etc/init.d/ksafe-net"
ln -sf ../init.d/ksafe-net "$ROOT_MNT/etc/rc2.d/S04ksafe-net"
ln -sf ../init.d/ksafe-net "$ROOT_MNT/etc/rc3.d/S04ksafe-net"
ln -sf ../init.d/ksafe-net "$ROOT_MNT/etc/rc4.d/S04ksafe-net"
ln -sf ../init.d/ksafe-net "$ROOT_MNT/etc/rc5.d/S04ksafe-net"

cat >"$ROOT_MNT/root/wifiup-home_guest.sh" <<'EOF'
#!/bin/sh
exec /root/autowifi.sh
EOF
chmod 0755 "$ROOT_MNT/root/wifiup-home_guest.sh"

cat >"$ROOT_MNT/root/README-KSAFE-AUTOWIFI.txt" <<'EOF'
KSAFE Debian AutoWiFi

This image boots 2.6.32 KSAFE-MFP and runs /root/autowifi.sh as init.
It mounts proc/sysfs, loads hostap_cs, connects to open SSID Home_guest,
requests DHCP, starts Dropbear SSH, and prints the Wi-Fi IP on the framebuffer console.

Login:
  ssh root@<printed-ip>
  ssh -p 2222 root@<printed-ip>
  password: zaurus

The image deliberately disables the legacy Debian Squeeze OpenSSH init symlink.
That daemon resets handshakes from modern macOS OpenSSH. Dropbear is the
primary SSH server.

Development shells:
  nc <printed-ip> 2323
  telnet <printed-ip> 2326

Main log:
  /root/autowifi.log

Hardware audit:
  ksafe-hw-audit

Compact status:
  ksafe-status

Suspend/resume is intentionally manual and unsafe:
  ksafe-suspend-test
  ksafe-suspend-test --i-know-this-can-break-sd

USB gadget network is manual:
  ksafe-usbnet-start
  ksafe-usbnet-stop
  log: /root/usbnet.log

Cacko/QPe chroot:
  /opt/cacko
  ksafe-cacko-prep
  ksafe-qpe-run

Development update channel:
  TCP 2325 accepts a gzip tar stream extracted at /.
  The SD boot partition is mounted at /mnt/boot before extraction.
  Example from Mac:
    tar czf - -C staging . | nc 192.168.4.191 2325

Useful staging paths:
  staging/mnt/boot/boot.cfg
  staging/mnt/boot/zImage-ksafe
  staging/lib/modules/2.6.32/...
EOF

cat >"$BOOT_MNT/boot.cfg" <<'EOF'
LABEL=KSAFE Debian normal init + WiFi
KERNEL=/zImage-ksafe
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/sbin/init spitz_kexec_safe=1 console=ttyS2,115200n8 console=tty1 fbcon=rotate:1 loglevel=8 ignore_loglevel printk.time=1

LABEL=KSAFE Debian AutoWiFi emergency
KERNEL=/zImage-ksafe
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/root/autowifi.sh spitz_kexec_safe=1 console=ttyS2,115200n8 console=tty1 fbcon=rotate:1 loglevel=8 ignore_loglevel printk.time=1

LABEL=KSAFE Debian shell
KERNEL=/zImage-ksafe
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/bin/sh spitz_kexec_safe=1 console=ttyS2,115200n8 console=tty1 fbcon=rotate:1 loglevel=8 ignore_loglevel printk.time=1

LABEL=KSAFE Debian NOFB AutoWiFi emergency
KERNEL=/zImage-ksafe-nofb
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait init=/root/autowifi.sh spitz_kexec_safe=1 console=ttyS2,115200n8 console=tty1 fbcon=rotate:1 loglevel=8 ignore_loglevel printk.time=1

LABEL=KSAFE Cacko NAND shell
KERNEL=/zImage-ksafe
APPEND=root=/dev/mtdblock2 rootfstype=jffs2 ro init=/bin/sh spitz_kexec_safe=1 console=ttyS2,115200n8 console=tty1 fbcon=rotate:1 loglevel=8 ignore_loglevel printk.time=1

LABEL=KSAFE Cacko NAND init
KERNEL=/zImage-ksafe
APPEND=root=/dev/mtdblock2 rootfstype=jffs2 ro init=/sbin/init spitz_kexec_safe=1 console=ttyS2,115200n8 console=tty1 fbcon=rotate:1 loglevel=8 ignore_loglevel printk.time=1

LABEL=2420
KERNEL=/zImage-2420
APPEND=console=tty1 fbcon=rotate:1 root=/dev/mtdblock2 rootfstype=jffs2 ro init=/bin/sh

EOF
cp -f "$BOOT_MNT/boot.cfg" "$BOOT_MNT/boot/boot.cfg"

finalize_image
gzip -c "$OUTIMG" > "$OUTGZ"
ls -lh "$OUTGZ"
gzip -l "$OUTGZ"
