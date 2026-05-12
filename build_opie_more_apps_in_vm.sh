#!/usr/bin/env bash
set -euo pipefail

VM=${VM:-parallels@10.211.55.4}
CHROOT=${CHROOT:-/home/parallels/squeeze-armel}
ROOT=${ROOT:-/media/psf/zaurus}
STAMP=$(date +%Y%m%d-%H%M%S)
OUT=${OUT:-codex-builds/opie-more-apps-$STAMP}
LOG=${LOG:-codex-builds/opie-more-apps-build-$STAMP.log}

mkdir -p "$OUT"

ssh "$VM" "cat > /tmp/build-opie-more-apps.sh" <<'REMOTE'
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

install_headers() {
    mkdir -p "$OPIEDIR/include/opie2"
    for h in \
        libqtaux/ocolorpopupmenu.h \
        libqtaux/ocolorbutton.h \
        libopie2/opieui/fileselector/ofiledialog.h \
        libopie2/opieui/fileselector/ofileselector.h \
        libopie2/opieui/fileselector/ofileselector_p.h \
        libopie2/opieui/fileselector/ofileview.h \
        libopie2/opieui/fileselector/ofilesystembutton.h \
        libopie2/opieui/big-screen/olayout.h \
        libopie2/opieui/big-screen/owidgetstack.h \
        libopie2/opieui/big-screen/osplitter.h \
        libopie2/opieui/big-screen/omodalhelper.h \
        libopie2/opieui/otimepickerbase.h \
        libopie2/opieui/otimepicker.h \
        libopie2/opiepim/ui/opimalarmdlg.h \
        libopie2/opiepim/ui/opimalarmdlgbase.h \
        libopie2/opiepim/ui/opimautoconvert.h \
        libopie2/opiepim/ui/opimrecurrencebase.h \
        libopie2/opiepim/ui/opimrecurrencewidget.h \
        libopie2/opiepim/ui/opimmainwindow.h \
        libopie2/opiepim/ui/oholidayplugin.h \
        libopie2/opiepim/ui/oholidayplugincfgwidget.h \
        libopie2/opiepim/ui/oholidaypluginif.h
    do
        [ -f "$OPIEDIR/$h" ] || continue
        dst="$OPIEDIR/include/opie2/$(basename "$h")"
        [ "$OPIEDIR/$h" -ef "$dst" ] 2>/dev/null && continue
        cp -f "$OPIEDIR/$h" "$dst"
    done
}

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

patch_core_libs() {
    # The historical build disabled fileselector in libopieui2.  Several useful
    # apps link OFileDialog from there, so make the library complete again.
    sed -i 's@^#include( fileselector/fileselector.pro )@include( fileselector/fileselector.pro )@' \
        "$OPIEDIR/libopie2/opieui/opieui.pro"
}

build_lib() {
    d="$1"
    echo "==== LIB $d ===="
    cd "$OPIEDIR/$d"
    qmake -o Makefile *.pro
    normalize_makefile
    make
}

patch_core_libs
build_lib libqtaux
build_lib libopie2/opieui
build_lib libopie2/opiepim
install_headers

mkdir -p /opt/opie-build/stage-libs
for lib in \
    /opt/opie-build/opie-stage/usr/lib/libts-0.0.so.0 \
    /opt/opie-build/opie-stage/usr/lib/libts.so \
    /opt/opie-build/opie-stage/usr/lib/libts.so.0 \
    /opt/opie-build/opie-stage/usr/lib/libts-0.0.so.0.1.1 \
    /opt/opie-build/opie-stage/usr/lib/libasound.so.2 \
    /opt/opie-build/opie-stage/usr/lib/libasound.so.2.0.0
do
    [ -e "$lib" ] && ln -sf "$lib" /opt/opie-build/stage-libs/$(basename "$lib")
done
[ -e /opt/opie-build/stage-libs/libts-0.0.so.0.1.1 ] && ln -sf libts-0.0.so.0.1.1 /opt/opie-build/stage-libs/libts-0.0.so.0
[ -e /opt/opie-build/stage-libs/libts-0.0.so.0 ] && ln -sf libts-0.0.so.0 /opt/opie-build/stage-libs/libts.so
[ -e /opt/opie-build/stage-libs/libts-0.0.so.0 ] && ln -sf libts-0.0.so.0 /opt/opie-build/stage-libs/libts.so.0
[ -e /opt/opie-build/stage-libs/libasound.so.2 ] && ln -sf libasound.so.2 /opt/opie-build/stage-libs/libasound.so

dirs="
core/tools/quicklauncher
core/apps/qss
core/apps/embeddedkonsole
core/apps/helpbrowser
core/apps/textedit
noncore/tools/clock
noncore/settings/sysinfo
noncore/tools/opie-sh
core/pim/addressbook
core/pim/datebook
core/pim/todo
core/pim/notes
core/pim/osearch
"

cd "$OPIEDIR"
for d in $dirs; do
    [ -d "$OPIEDIR/$d" ] && build_dir "$d"
done

OUT=/opt/opie-build/more-apps-out
rm -rf "$OUT"
mkdir -p "$OUT/bin" "$OUT/apps" "$OUT/pics"

mkdir -p "$OUT/lib"
for lib in \
    libqtaux2.so libqtaux2.so.1 libqtaux2.so.1.0 libqtaux2.so.1.0.0 \
    libopieui2.so libopieui2.so.1 libopieui2.so.1.9 libopieui2.so.1.9.2 \
    libopiepim2.so libopiepim2.so.1 libopiepim2.so.1.8 libopiepim2.so.1.8.6
do
    [ -e "$OPIEDIR/lib/$lib" ] && cp -a "$OPIEDIR/lib/$lib" "$OUT/lib/"
done

for bin in \
    quicklauncher qss embeddedkonsole helpbrowser textedit clock sysinfo opie-sh \
    addressbook datebook todolist todo opie-notes osearch
do
    for path in \
        "$OPIEDIR/bin/$bin" \
        "$OPIEDIR"/core/apps/*/"$bin" \
        "$OPIEDIR"/core/tools/*/"$bin" \
        "$OPIEDIR"/noncore/tools/*/"$bin" \
        "$OPIEDIR"/noncore/settings/*/"$bin" \
        "$OPIEDIR"/core/pim/*/"$bin" \
        "$OPIEDIR"/noncore/apps/*/"$bin"
    do
        [ -x "$path" ] || continue
        cp -a "$path" "$OUT/bin/"
        echo "saved bin $path"
        break
    done
done

save_desktop_if_bin_exists() {
    bin="$1"
    desktop="$2"
    [ -x "$OUT/bin/$bin" ] || return 0
    src="$OPIEDIR/apps/$desktop"
    [ -f "$src" ] || return 0
    mkdir -p "$OUT/apps/$(dirname "$desktop")"
    cp -a "$src" "$OUT/apps/$desktop"
    echo "saved desktop $desktop"
}

save_desktop_if_bin_exists embeddedkonsole Applications/embeddedkonsole.desktop
save_desktop_if_bin_exists helpbrowser Applications/helpbrowser.desktop
save_desktop_if_bin_exists textedit Applications/textedit.desktop
save_desktop_if_bin_exists sysinfo Applications/sysinfo.desktop
save_desktop_if_bin_exists clock Applications/clock.desktop
save_desktop_if_bin_exists opie-sh Opie-SH/opie-sh.desktop
save_desktop_if_bin_exists addressbook 1Pim/addressbook.desktop
save_desktop_if_bin_exists datebook 1Pim/datebook.desktop
save_desktop_if_bin_exists todolist 1Pim/todolist.desktop
save_desktop_if_bin_exists opie-notes 1Pim/opie-notes.desktop
save_desktop_if_bin_exists osearch 1Pim/osearch.desktop

for picdir in konsole helpbrowser textedit clock sysinfo opie-sh addressbook datebook todo opie-notes osearch; do
    [ -d "$OPIEDIR/pics/$picdir" ] || continue
    mkdir -p "$OUT/pics"
    cp -a "$OPIEDIR/pics/$picdir" "$OUT/pics/"
done

find "$OUT" -maxdepth 4 -type f -o -type l | sort
REMOTE

ssh "$VM" "chmod 755 /tmp/build-opie-more-apps.sh && echo 123wert | sudo -S cp /tmp/build-opie-more-apps.sh '$CHROOT/tmp/build-opie-more-apps.sh' && echo 123wert | sudo -S mkdir -p '$CHROOT/opt/opie-build/opie-stage/usr/lib' && echo 123wert | sudo -S cp -a '$ROOT'/opie-stage/usr/lib/libts* '$ROOT'/opie-stage/usr/lib/libasound.so.2 '$ROOT'/opie-stage/usr/lib/libasound.so.2.0.0 '$CHROOT/opt/opie-build/opie-stage/usr/lib/' 2>/dev/null || true && echo 123wert | sudo -S chroot '$CHROOT' /tmp/build-opie-more-apps.sh" 2>&1 | tee "$LOG"

scp -r "$VM:$CHROOT/opt/opie-build/more-apps-out/." "$OUT/"
find "$OUT" -maxdepth 4 -type f -o -type l | sort
