#!/usr/bin/env bash
set -euo pipefail

VM=${VM:-parallels@10.211.55.4}
CHROOT=${CHROOT:-/home/parallels/squeeze-armel}
STAMP=$(date +%Y%m%d-%H%M%S)
OUT=${OUT:-codex-builds/opie-settings-bundle-$STAMP}
LOG=${LOG:-codex-builds/opie-settings-bundle-build-$STAMP.log}

mkdir -p "$OUT"

ssh "$VM" "cat > /tmp/build-opie-settings-bundle.sh" <<'REMOTE'
#!/bin/bash
set -e
export LC_ALL=C
export OPIEDIR=/opt/opie-build/opie
export QTDIR=/opt/opie-build/qte-opie
export QPEDIR=$OPIEDIR
export QMAKESPEC=$OPIEDIR/mkspecs/qws/linux-generic-g++
export PATH=$OPIEDIR/qmake:$QTDIR/bin:$PATH
export LD_LIBRARY_PATH=$QTDIR/lib:$OPIEDIR/lib:/opt/opie-build/stage-libs:${LD_LIBRARY_PATH:-}
export CFLAGS_EXTRA="-fpermissive"
export CXXFLAGS_EXTRA="-fpermissive"
export LIBS_EXTRA="-Wl,--allow-shlib-undefined -L/opt/opie-build/stage-libs -lts -lasound"

normalize_makefile() {
    [ -f Makefile ] || return 0
    sed -i \
        -e 's@\.moc/$(PLATFORM)/@.moc/@g' \
        -e 's@\.obj/$(PLATFORM)/@.obj/@g' \
        -e 's@\.moc//@.moc/@g' \
        -e 's@\.obj//@.obj/@g' \
        Makefile
    mkdir -p .moc .obj
}

build_dir() {
    d="$1"
    echo "==== BUILD $d ===="
    cd "$OPIEDIR/$d"
    qmake -o Makefile *.pro
    normalize_makefile
    if make; then
        echo "OK $d"
    else
        echo "WARN failed $d" >&2
    fi
}

dirs="
core/settings/launcher
core/settings/security
noncore/settings/appearance2
noncore/settings/language
noncore/settings/sound
noncore/settings/networksettings2/networksettings2
noncore/settings/networksettings2/opietooth2
noncore/settings/networksettings2/network
noncore/settings/networksettings2/profile
noncore/settings/networksettings2/cable
noncore/settings/networksettings2/usb
noncore/settings/networksettings2/wlan
noncore/settings/networksettings2/lancard
noncore/settings/networksettings2/ppp
noncore/settings/networksettings2/modem
noncore/settings/networksettings2/irda
noncore/settings/networksettings2/vpn
noncore/settings/networksettings2/bluetooth
noncore/settings/networksettings2/gprs
noncore/settings/networksettings2
noncore/settings/mediummount
noncore/settings/doctab
noncore/settings/sshkeys
"

cd "$OPIEDIR"
for d in $dirs; do
    [ -d "$OPIEDIR/$d" ] && build_dir "$d"
done

OUT=/opt/opie-build/settings-bundle-out
rm -rf "$OUT"
mkdir -p \
    "$OUT/bin" \
    "$OUT/apps/Settings" \
    "$OUT/pics" \
    "$OUT/lib" \
    "$OUT/plugins/networksettings2" \
    "$OUT/etc/NS2templates/interfaces"

save_bin() {
    bin="$1"
    for path in \
        "$OPIEDIR/bin/$bin" \
        "$OPIEDIR"/core/settings/*/"$bin" \
        "$OPIEDIR"/noncore/settings/*/"$bin"
    do
        [ -f "$path" ] || continue
        [ -x "$path" ] || continue
        cp -a "$path" "$OUT/bin/"
        echo "saved bin $path"
        return 0
    done
}

save_desktop() {
    bin="$1"
    desktop="$2"
    [ -x "$OUT/bin/$bin" ] || return 0
    [ -f "$OPIEDIR/apps/Settings/$desktop" ] || return 0
    cp -a "$OPIEDIR/apps/Settings/$desktop" "$OUT/apps/Settings/"
    echo "saved desktop $desktop"
}

save_picdir() {
    picdir="$1"
    [ -d "$OPIEDIR/pics/$picdir" ] || return 0
    cp -a "$OPIEDIR/pics/$picdir" "$OUT/pics/"
    echo "saved pics $picdir"
}

save_lib_glob() {
    pattern="$1"
    for path in $pattern; do
        [ -e "$path" ] || continue
        cp -a "$path" "$OUT/lib/"
        echo "saved lib $path"
    done
}

for bin in \
    launchersettings security appearance language sound \
    networksettings2 mediummount doctab sshkeys
do
    save_bin "$bin"
done

[ -f "$OPIEDIR/noncore/settings/networksettings2/setmacaddress.sh" ] && \
    cp -a "$OPIEDIR/noncore/settings/networksettings2/setmacaddress.sh" "$OUT/bin/NS2SetMac.sh"
[ -f "$OPIEDIR/etc/NS2templates/interfaces/presection" ] && \
    cp -a "$OPIEDIR/etc/NS2templates/interfaces/presection" "$OUT/etc/NS2templates/interfaces/presection"

save_lib_glob "$OPIEDIR/lib/libnetworksettings2.so*"
save_lib_glob "$OPIEDIR/lib/libopietooth2.so*"

for path in "$OPIEDIR"/plugins/networksettings2/*.so*; do
    [ -e "$path" ] || continue
    cp -a "$path" "$OUT/plugins/networksettings2/"
    echo "saved plugin $path"
done

save_desktop launchersettings launchersettings.desktop
save_desktop security security.desktop
save_desktop appearance appearance.desktop
save_desktop language language.desktop
save_desktop sound sound.desktop
save_desktop networksettings2 networksettings2.desktop
save_desktop mediummount mediummount.desktop
save_desktop doctab doctab.desktop
save_desktop sshkeys sshkeys.desktop

for picdir in \
    launchersettings security appearance mediummount doctab sshkeys \
    networksettings2 networksettings
do
    save_picdir "$picdir"
done

find "$OUT" -maxdepth 4 \( -type f -o -type l \) | sort
REMOTE

ssh "$VM" "chmod 755 /tmp/build-opie-settings-bundle.sh && echo 123wert | sudo -S cp /tmp/build-opie-settings-bundle.sh '$CHROOT/tmp/build-opie-settings-bundle.sh' && echo 123wert | sudo -S chroot '$CHROOT' /tmp/build-opie-settings-bundle.sh" 2>&1 | tee "$LOG"

scp -r "$VM:$CHROOT/opt/opie-build/settings-bundle-out/." "$OUT/"
find "$OUT" -maxdepth 4 \( -type f -o -type l \) | sort
