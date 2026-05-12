#!/bin/bash
set -euo pipefail

ARTDIR=/media/psf/zaurus/codex-builds
SRCIMG=/media/psf/zaurus/current-sd.img
OUTIMG=/tmp/codex-current-sd-2632-recovery.img
OUTGZ="$ARTDIR/current-sd-2632-recovery-20260510.img.gz"
K2632=/media/psf/zaurus/built-modules/zImage-2.6.32-opie-acfix
M2632=/media/psf/zaurus/built-modules/modules-2.6.32-opie-acfix.tar.gz
REPAIR=/media/psf/zaurus/codex-builds/rootfs-repair-v2-20260510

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

mkdir -p "$BOOT_MNT" "$ROOT_MNT" "$ARTDIR"
rm -f "$OUTIMG" "$OUTGZ"
cp "$SRCIMG" "$OUTIMG"

LOOP=$(/usr/sbin/losetup -f --show -P "$OUTIMG")
mount "${LOOP}p1" "$BOOT_MNT"
mount "${LOOP}p2" "$ROOT_MNT"

rm -rf "$BOOT_MNT/boot"
mkdir -p "$BOOT_MNT/boot"
cp -f /media/psf/zaurus/sd-test-boot/boot/initramfs.cpio.gz "$BOOT_MNT/initramfs.cpio.gz"
cp -f /media/psf/zaurus/sd-test-boot/boot/initramfs.cpio.gz "$BOOT_MNT/boot/initramfs.cpio.gz"
cp -f "$K2632" "$BOOT_MNT/zImage"
cp -f "$K2632" "$BOOT_MNT/zImage-2632"
cp -f "$K2632" "$BOOT_MNT/boot/zImage"
cp -f "$K2632" "$BOOT_MNT/boot/zImage-2632"

cat >"$BOOT_MNT/boot.cfg" <<'EOF'
LABEL=Debian armel + 2.6.32-recovery (#39)
KERNEL=/zImage-2632
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait console=tty1 fbcon=rotate:1

EOF
cp -f "$BOOT_MNT/boot.cfg" "$BOOT_MNT/boot/boot.cfg"

rm -rf "$ROOT_MNT/lib/modules/2.6.32"
tar xzf "$M2632" -C "$ROOT_MNT"
cp -a "$REPAIR"/. "$ROOT_MNT"/

# Recovery-first behavior: no Opie autostart, keep console visible, and
# make qpe-launch-host a no-op in case some old path still reaches it.
touch "$ROOT_MNT/etc/opie-disable-autostart"
touch "$ROOT_MNT/etc/opie-keep-console"
if [ -f "$ROOT_MNT/etc/inittab" ]; then
    sed -i 's/^#1:2345:respawn:\/sbin\/getty 38400 tty1$/1:2345:respawn:\/sbin\/getty 38400 tty1/' \
        "$ROOT_MNT/etc/inittab"
fi

cat >"$ROOT_MNT/qpe-launch-host.sh" <<'EOF'
#!/bin/sh
echo "qpe-launch-host disabled in recovery image" >>/var/log/opie.log 2>/dev/null || true
exit 0
EOF
chmod 0755 "$ROOT_MNT/qpe-launch-host.sh"

cat >"$ROOT_MNT/root/autowifi.sh" <<'EOF'
#!/bin/sh
# Recovery-safe network bring-up:
# - keep the early SysV sshd alive on port 22
# - bring up Wi-Fi if possible
# - start dropbear on 2222 as a side channel
# - never fail the boot just because wlan0 is absent

PATH=/sbin:/bin:/usr/sbin:/usr/bin:/usr/local/sbin:/usr/local/bin
export PATH

LOG=/var/log/autowifi.log
mkdir -p /var/log /var/run /var/run/wpa_supplicant /etc/dropbear
exec >>"$LOG" 2>&1

echo "=== recovery autowifi started $(date) ==="

kill_name() {
    name="$1"
    pids="$(pidof "$name" 2>/dev/null || true)"
    [ -n "$pids" ] || return 0
    kill $pids 2>/dev/null || true
    sleep 1
    pids="$(pidof "$name" 2>/dev/null || true)"
    [ -n "$pids" ] && kill -9 $pids 2>/dev/null || true
}

[ -f /etc/dropbear/dropbear_rsa_host_key ] || dropbearkey -t rsa -f /etc/dropbear/dropbear_rsa_host_key 2>&1 || true
[ -f /etc/dropbear/dropbear_dss_host_key ] || dropbearkey -t dss -f /etc/dropbear/dropbear_dss_host_key 2>&1 || true

rm -f /lib/modules/2.6.32/modules.dep.bin \
      /lib/modules/2.6.32/modules.alias.bin \
      /lib/modules/2.6.32/modules.symbols.bin \
      /lib/modules/2.6.32/modules.builtin.bin \
      /lib/modules/2.6.32/modules.builtin.alias.bin 2>/dev/null || true

/etc/init.d/pcmciautils start 2>/dev/null || true

insmod /lib/modules/2.6.32/kernel/net/rfkill/rfkill.ko 2>/dev/null || true
insmod /lib/modules/2.6.32/kernel/net/wireless/lib80211.ko 2>/dev/null || true
insmod /lib/modules/2.6.32/kernel/net/wireless/lib80211_crypt_wep.ko 2>/dev/null || true
insmod /lib/modules/2.6.32/kernel/net/wireless/lib80211_crypt_tkip.ko 2>/dev/null || true
insmod /lib/modules/2.6.32/kernel/net/wireless/lib80211_crypt_ccmp.ko 2>/dev/null || true
insmod /lib/modules/2.6.32/kernel/drivers/net/wireless/hostap/hostap.ko 2>/dev/null || true
insmod /lib/modules/2.6.32/kernel/drivers/net/wireless/hostap/hostap_cs.ko 2>/dev/null || true
sleep 3

kill_name dropbear
/usr/sbin/dropbear -E -p 2222 2>>/var/log/dropbear-2222.log &

for i in $(seq 1 30); do
    if ifconfig wlan0 >/dev/null 2>&1; then
        echo "wlan0 appeared after ${i}s"
        break
    fi
    sleep 1
done

if ifconfig wlan0 >/dev/null 2>&1; then
    ifconfig wlan0 up || true
    ifconfig wlan0 192.168.4.191 netmask 255.255.255.0 up || true
    sleep 1

    kill_name wpa_supplicant
    kill_name dhclient
    rm -f /var/run/wpa_supplicant/wlan0

    wpa_supplicant -B -Dwext -iwlan0 -c /etc/wpa_supplicant/wpa.conf || true
    echo "wpa_supplicant launched"

    for i in $(seq 1 30); do
        STATE=$(wpa_cli -i wlan0 status 2>/dev/null | grep '^wpa_state=' | cut -d= -f2)
        [ "$STATE" = "COMPLETED" ] && {
            echo "wpa_state=COMPLETED after ${i}s"
            break
        }
        sleep 1
    done

    dhclient -v wlan0 2>&1 || true
    ifconfig wlan0 192.168.4.191 netmask 255.255.255.0 up || true
    WLAN_IP=$(ifconfig wlan0 | sed -n 's/.*inet addr:\([0-9.]*\).*/\1/p')
    echo "WiFi IP: ${WLAN_IP:-NOT_CONNECTED}"
else
    ifconfig -a 2>/dev/null || true
    dmesg | tail -80 2>/dev/null || true
    echo "WARN: wlan0 never appeared; keeping console and existing sshd"
fi

echo "Recovery SSH: ssh root@192.168.4.191 or port 2222 if Wi-Fi comes up"
echo "=== recovery autowifi done $(date) ==="
EOF
chmod 0755 "$ROOT_MNT/root/autowifi.sh"

rm -f "$ROOT_MNT"/lib/modules/2.6.32/modules.dep.bin \
      "$ROOT_MNT"/lib/modules/2.6.32/modules.alias.bin \
      "$ROOT_MNT"/lib/modules/2.6.32/modules.symbols.bin \
      "$ROOT_MNT"/lib/modules/2.6.32/modules.builtin.bin \
      "$ROOT_MNT"/lib/modules/2.6.32/modules.builtin.alias.bin

sync
umount "$BOOT_MNT"
umount "$ROOT_MNT"
/usr/sbin/losetup -d "$LOOP"
LOOP=
sync

gzip -c "$OUTIMG" > "$OUTGZ"
ls -lh "$OUTGZ"
md5sum "$K2632" "$OUTGZ"
