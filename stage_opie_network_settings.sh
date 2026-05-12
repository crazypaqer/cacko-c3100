#!/usr/bin/env bash
set -euo pipefail

ROOT=${ROOT:-/Users/ivangirya/Downloads/cacko-c3100}
ROOT_STAGE=${ROOT_STAGE:-$ROOT/opie-stage}
QPE_STAGE=${QPE_STAGE:-$ROOT_STAGE/opt/QtPalmtop}
SRC=${SRC:-$(ls -td "$ROOT"/codex-builds/opie-settings-bundle-* 2>/dev/null | head -1)}

if [ -z "${SRC:-}" ] || [ ! -d "$SRC" ]; then
    echo "settings bundle not found; run ./build_opie_settings_bundle_in_vm.sh first" >&2
    exit 1
fi

install -d \
    "$QPE_STAGE/bin" \
    "$QPE_STAGE/etc" \
    "$QPE_STAGE/lib" \
    "$QPE_STAGE/apps/Settings" \
    "$QPE_STAGE/apps/Opie-SH" \
    "$QPE_STAGE/pics" \
    "$QPE_STAGE/pics/opie-sh-scripts" \
    "$QPE_STAGE/plugins/networksettings2" \
    "$QPE_STAGE/etc/NS2templates/interfaces" \
    "$ROOT_STAGE/etc/default" \
    "$ROOT_STAGE/etc/init.d" \
    "$ROOT_STAGE/etc/hotplug/firmware" \
    "$ROOT_STAGE/etc/modprobe.d" \
    "$ROOT_STAGE/usr/sbin" \
    "$ROOT_STAGE/usr/local/sbin"

for name in networksettings2 sshkeys; do
    if [ -f "$SRC/bin/$name" ]; then
        cp -f "$SRC/bin/$name" "$QPE_STAGE/bin/$name"
        chmod 755 "$QPE_STAGE/bin/$name"
    fi
done

if [ -f "$ROOT/opie-build/fill-apps-out/bin/systemtime" ]; then
    cp -f "$ROOT/opie-build/fill-apps-out/bin/systemtime" "$QPE_STAGE/bin/systemtime"
    chmod 755 "$QPE_STAGE/bin/systemtime"
fi

if [ -f "$SRC/bin/NS2SetMac.sh" ]; then
    cp -f "$SRC/bin/NS2SetMac.sh" "$QPE_STAGE/bin/NS2SetMac.sh"
    chmod 755 "$QPE_STAGE/bin/NS2SetMac.sh"
fi

if [ -x "$QPE_STAGE/bin/networksettings2" ]; then
    ln -sfn networksettings2 "$QPE_STAGE/bin/networksettings2-request"
fi

for desktop in networksettings2.desktop sshkeys.desktop; do
    if [ -f "$SRC/apps/Settings/$desktop" ]; then
        cp -f "$SRC/apps/Settings/$desktop" "$QPE_STAGE/apps/Settings/$desktop"
    fi
done

if [ -f "$ROOT/opie-stage/opt/QtPalmtop/apps/Settings/systemtime.desktop" ] && \
   [ "$ROOT/opie-stage/opt/QtPalmtop/apps/Settings/systemtime.desktop" != "$QPE_STAGE/apps/Settings/systemtime.desktop" ]; then
    cp -f "$ROOT/opie-stage/opt/QtPalmtop/apps/Settings/systemtime.desktop" \
        "$QPE_STAGE/apps/Settings/systemtime.desktop"
fi

for lib in "$SRC"/lib/*.so*; do
    [ -e "$lib" ] || continue
    cp -af "$lib" "$QPE_STAGE/lib/"
done

for plugin in "$SRC"/plugins/networksettings2/*.so*; do
    [ -e "$plugin" ] || continue
    cp -af "$plugin" "$QPE_STAGE/plugins/networksettings2/"
done

if [ -d "$SRC/pics/networksettings2" ]; then
    rm -rf "$QPE_STAGE/pics/networksettings2"
    cp -a "$SRC/pics/networksettings2" "$QPE_STAGE/pics/"
fi

if [ -d "$SRC/pics/sshkeys" ]; then
    rm -rf "$QPE_STAGE/pics/sshkeys"
    cp -a "$SRC/pics/sshkeys" "$QPE_STAGE/pics/"
fi

if [ -f "$SRC/etc/NS2templates/interfaces/presection" ]; then
    cp -f "$SRC/etc/NS2templates/interfaces/presection" \
        "$QPE_STAGE/etc/NS2templates/interfaces/presection"
fi

cp -f "$ROOT/tools/rootfs-overlays/opie-experimental/opt/QtPalmtop/etc/ntpservers" \
    "$QPE_STAGE/etc/ntpservers"

cp -f "$ROOT/opie-build/opie/noncore/tools/opie-sh/scripts/opie-sh-wavelanchooser.sh" \
    "$QPE_STAGE/bin/opie-sh-wavelanchooser.sh"
cp -f "$ROOT/opie-build/opie/apps/Opie-SH/opie-sh-wavelanchooser.desktop" \
    "$QPE_STAGE/apps/Opie-SH/opie-sh-wavelanchooser.desktop"
cp -f "$ROOT/opie-build/opie/pics/opie-sh-scripts/qtwavelan.png" \
    "$QPE_STAGE/pics/opie-sh-scripts/qtwavelan.png"
chmod 755 "$QPE_STAGE/bin/opie-sh-wavelanchooser.sh"

cp -f "$ROOT/custom-opie-scripts/zaurus-usb-mode.sh" \
    "$QPE_STAGE/bin/zaurus-usb-mode.sh"
cp -f "$ROOT/custom-opie-desktops/usb-mode.desktop" \
    "$QPE_STAGE/apps/Settings/usb-mode.desktop"
chmod 755 "$QPE_STAGE/bin/zaurus-usb-mode.sh"

cp -f "$ROOT/tools/rootfs-overlays/opie-experimental/etc/default/zaurus-usb-gadget" \
    "$ROOT_STAGE/etc/default/zaurus-usb-gadget"

printf '7\n' > "$ROOT_STAGE/etc/opie-vt"
chmod 644 "$ROOT_STAGE/etc/opie-vt"

cp -f "$ROOT/tools/rootfs-overlays/opie-experimental/etc/default/rcS" \
    "$ROOT_STAGE/etc/default/rcS"

cp -f "$ROOT/tools/rootfs-overlays/opie-experimental/etc/default/ntp-servers" \
    "$ROOT_STAGE/etc/default/ntp-servers"
chmod 644 "$ROOT_STAGE/etc/default/ntp-servers"

cp -f "$ROOT/tools/rootfs-overlays/opie-experimental/etc/init.d/ntpdate" \
    "$ROOT_STAGE/etc/init.d/ntpdate"
chmod 755 "$ROOT_STAGE/etc/init.d/ntpdate"

cp -f "$ROOT/tools/rootfs-overlays/opie-experimental/etc/modprobe.d/zaurus-usb-host-blacklist.conf" \
    "$ROOT_STAGE/etc/modprobe.d/zaurus-usb-host-blacklist.conf"

cp -f "$ROOT/tools/rootfs-overlays/opie-experimental/usr/sbin/ntpdate" \
    "$ROOT_STAGE/usr/sbin/ntpdate"
chmod 755 "$ROOT_STAGE/usr/sbin/ntpdate"

for helper in hostap-fw-load ttygs0-getty ttygs0-getty-ctl usb-eem usb-gadget-ensure-boot usb-gadget-off usb-gadget-apply usb-gadget-ether usb-gadget-rndis usb-gadget-serial usb-gadget-storage usb-host-on; do
    cp -f "$ROOT/tools/rootfs-overlays/opie-experimental/usr/local/sbin/$helper" \
        "$ROOT_STAGE/usr/local/sbin/$helper"
    chmod 755 "$ROOT_STAGE/usr/local/sbin/$helper"
done

for helper in clock-restore-lastgood clock-save-lastgood; do
    cp -f "$ROOT/tools/rootfs-overlays/opie-experimental/usr/local/sbin/$helper" \
        "$ROOT_STAGE/usr/local/sbin/$helper"
    chmod 755 "$ROOT_STAGE/usr/local/sbin/$helper"
done

for tool in hostap_diag prism2_param prism2_srec; do
    cp -f "$ROOT/cacko-qpe-chroot/usr/sbin/$tool" "$ROOT_STAGE/usr/sbin/$tool"
    chmod 755 "$ROOT_STAGE/usr/sbin/$tool"
done

for blob in pm010102.hex rf010804.hex; do
    cp -f "$ROOT/c8x0-rootfs.public.1.23/base/home/etc/hotplug/firmware/$blob" \
        "$ROOT_STAGE/etc/hotplug/firmware/$blob"
    chmod 644 "$ROOT_STAGE/etc/hotplug/firmware/$blob"
done

echo "Staged network settings and USB tools from $SRC"
