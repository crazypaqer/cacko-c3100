#!/bin/bash
set -euo pipefail

ARTDIR=/media/psf/zaurus/codex-builds
SRCIMG=/media/psf/zaurus/current-sd.img
OUTIMG=/tmp/codex-current-sd-2632-opie-netstable.img
OUTGZ="$ARTDIR/current-sd-2632-opie-netstable-20260511.img.gz"
K2632=/media/psf/zaurus/built-modules/zImage-2.6.32-opie-acfix
UPDATE=/media/psf/zaurus/codex-builds/update-opie-acfix-eem-clean-20260510-120208.tgz
REPAIR=/media/psf/zaurus/codex-builds/rootfs-repair-v2-20260510.tar.gz
DELTA=/media/psf/zaurus/codex-builds/opie-delta-20260510-170324.tgz
DROPBEAR_DIR=/media/psf/zaurus/codex-builds/dropbear-armel-squeeze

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

for f in "$K2632" "$UPDATE" "$REPAIR" "$DELTA" "$DROPBEAR_DIR/dropbear" "$DROPBEAR_DIR/dropbearkey" "$DROPBEAR_DIR/dbclient" "$DROPBEAR_DIR/dropbearconvert"; do
    [ -f "$f" ] || { echo "missing input artifact: $f" >&2; exit 1; }
done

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
LABEL=Debian armel + 2.6.32-opie-netstable (#39)
KERNEL=/zImage-2632
APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait console=tty1 fbcon=rotate:1

EOF
cp -f "$BOOT_MNT/boot.cfg" "$BOOT_MNT/boot/boot.cfg"

# Exact layered day-state first.
tar xzf "$UPDATE" -C "$ROOT_MNT"
tar xzf "$REPAIR" -C "$ROOT_MNT"
tar xzf "$DELTA" -C "$ROOT_MNT"

# Keep repaired modules, but stop reconfiguring already-working early Wi-Fi
# and stop late QPE startup from stealing fb0 / killing visible console.
touch "$ROOT_MNT/etc/opie-disable-autostart"
touch "$ROOT_MNT/etc/opie-keep-console"

if [ -f "$ROOT_MNT/etc/inittab" ]; then
    sed -i 's/^#1:2345:respawn:\/sbin\/getty 38400 tty1$/1:2345:respawn:\/sbin\/getty 38400 tty1/' \
        "$ROOT_MNT/etc/inittab"
fi

python3 - "$ROOT_MNT/etc/rc.local" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text()
old = """if [ -x /root/autowifi.sh ]; then\n    CONSOLE_SPAM=0 /root/autowifi.sh &\nfi\n\n"""
new = """# Early Wi-Fi already comes from the base rootfs boot path.\n# Do not reconfigure it here; the late autowifi path was tearing down ssh/network.\nif [ -x /root/autowifi.sh ]; then\n    echo \"Skipping late autowifi; keep early boot network state\" >>/var/log/autowifi.log 2>/dev/null || true\nfi\n\n"""
if old not in text:
    raise SystemExit("expected autowifi block not found in /etc/rc.local")
path.write_text(text.replace(old, new, 1))
PY

cat >"$ROOT_MNT/qpe-launch-host.sh" <<'EOF'
#!/bin/sh
echo "qpe-launch-host disabled in netstable image" >>/var/log/opie.log 2>/dev/null || true
exit 0
EOF
chmod 0755 "$ROOT_MNT/qpe-launch-host.sh"

mkdir -p "$ROOT_MNT/usr/sbin" "$ROOT_MNT/usr/bin" "$ROOT_MNT/etc/dropbear" \
         "$ROOT_MNT/etc/default" "$ROOT_MNT/etc/init.d" \
         "$ROOT_MNT/etc/rc2.d" "$ROOT_MNT/etc/rc3.d" "$ROOT_MNT/etc/rc4.d" \
         "$ROOT_MNT/etc/rc5.d" "$ROOT_MNT/etc/rc0.d" "$ROOT_MNT/etc/rc1.d" \
         "$ROOT_MNT/etc/rc6.d" "$ROOT_MNT/var/run"
cp -f "$DROPBEAR_DIR/dropbear" "$ROOT_MNT/usr/sbin/dropbear"
cp -f "$DROPBEAR_DIR/dropbearkey" "$ROOT_MNT/usr/bin/dropbearkey"
cp -f "$DROPBEAR_DIR/dbclient" "$ROOT_MNT/usr/bin/dbclient"
cp -f "$DROPBEAR_DIR/dropbearconvert" "$ROOT_MNT/usr/bin/dropbearconvert"
chmod 0755 "$ROOT_MNT/usr/sbin/dropbear" "$ROOT_MNT/usr/bin/dropbearkey" \
           "$ROOT_MNT/usr/bin/dbclient" "$ROOT_MNT/usr/bin/dropbearconvert"

cat >"$ROOT_MNT/etc/default/dropbear" <<'EOF'
NO_START=0
DROPBEAR_PORT=22
DROPBEAR_EXTRA_ARGS="-p 2222 -E -R"
DROPBEAR_KEYTYPES="rsa dsa"
EOF
chmod 0644 "$ROOT_MNT/etc/default/dropbear"

cat >"$ROOT_MNT/etc/init.d/dropbear" <<'EOF'
#!/bin/sh
### BEGIN INIT INFO
# Provides:          dropbear
# Required-Start:    $remote_fs $syslog $network
# Required-Stop:     $remote_fs $syslog
# Default-Start:     2 3 4 5
# Default-Stop:      0 1 6
# Short-Description: Dropbear SSH server
### END INIT INFO

PATH=/usr/local/sbin:/usr/local/bin:/sbin:/bin:/usr/sbin:/usr/bin
DAEMON=/usr/sbin/dropbear
NAME=dropbear
DESC="Dropbear SSH server"

DROPBEAR_PORT=22
DROPBEAR_EXTRA_ARGS=
DROPBEAR_KEYTYPES="rsa dsa"
NO_START=0

test ! -r /etc/default/dropbear || . /etc/default/dropbear
test "$NO_START" = "0" || exit 0
test -x "$DAEMON" || exit 0

gen_keys() {
    mkdir -p /etc/dropbear /var/run
    for t in $DROPBEAR_KEYTYPES; do
        case "$t" in
            rsa)
                [ -f /etc/dropbear/dropbear_rsa_host_key ] || /usr/bin/dropbearkey -t rsa -f /etc/dropbear/dropbear_rsa_host_key >/dev/null 2>&1 || true
                ;;
            dsa)
                [ -f /etc/dropbear/dropbear_dss_host_key ] || /usr/bin/dropbearkey -t dss -f /etc/dropbear/dropbear_dss_host_key >/dev/null 2>&1 || true
                ;;
        esac
    done
}

case "$1" in
    start)
        echo -n "Starting $DESC: "
        gen_keys
        start-stop-daemon -S -q -x "$DAEMON" -- -E -R -p "$DROPBEAR_PORT" $DROPBEAR_EXTRA_ARGS
        echo "$NAME."
        ;;
    stop)
        echo -n "Stopping $DESC: "
        start-stop-daemon -K -q -x "$DAEMON" || true
        echo "$NAME."
        ;;
    restart|force-reload)
        "$0" stop
        sleep 1
        "$0" start
        ;;
    *)
        echo "Usage: /etc/init.d/$NAME {start|stop|restart|force-reload}" >&2
        exit 1
        ;;
esac

exit 0
EOF
chmod 0755 "$ROOT_MNT/etc/init.d/dropbear"

for rl in 2 3 4 5; do
    ln -sfn ../init.d/dropbear "$ROOT_MNT/etc/rc${rl}.d/S20dropbear"
done
for rl in 0 1 6; do
    ln -sfn ../init.d/dropbear "$ROOT_MNT/etc/rc${rl}.d/K80dropbear"
done

mkdir -p "$ROOT_MNT/etc/ssh"
touch "$ROOT_MNT/etc/ssh/sshd_not_to_be_run"
rm -f "$ROOT_MNT/etc/rc2.d/S02ssh" "$ROOT_MNT/etc/rc3.d/S02ssh" \
      "$ROOT_MNT/etc/rc4.d/S02ssh" "$ROOT_MNT/etc/rc5.d/S02ssh" \
      "$ROOT_MNT/etc/rc2.d/S02ssh.disabled" "$ROOT_MNT/etc/rc3.d/S02ssh.disabled" \
      "$ROOT_MNT/etc/rc4.d/S02ssh.disabled" "$ROOT_MNT/etc/rc5.d/S02ssh.disabled"

# Keep module index caches out of the image; old copies caused stale loads.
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
