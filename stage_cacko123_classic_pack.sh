#!/usr/bin/env bash
set -euo pipefail

ROOT=${ROOT:-/Users/ivangirya/Downloads/cacko-c3100}
SRC=${SRC:-$ROOT/c8x0-rootfs.public.1.23/base}
STAGE=${STAGE:-$ROOT/opie-stage/opt/QtPalmtop}
USERCFG=${USERCFG:-$ROOT/opie-stage/home/zaurus/Settings}

install -d \
    "$STAGE/etc/colors" \
    "$STAGE/etc/cacko123/zthemes" \
    "$STAGE/etc/cacko123/zstyles" \
    "$STAGE/pics/wallpaper" \
    "$STAGE/pics/launcher" \
    "$STAGE/pics/cacko123-stock" \
    "$USERCFG/cacko123-presets"

cp -f "$SRC"/home/QtPalmtop/etc/colors/*.scheme "$STAGE/etc/colors/"
cp -f "$SRC"/home/QtPalmtop/etc/zthemes/*.theme "$STAGE/etc/cacko123/zthemes/"
cp -f "$SRC"/home/QtPalmtop/etc/zstyles/*.style "$STAGE/etc/cacko123/zstyles/"
cp -f "$SRC"/root_cramfs/usr/QtPalmtop.rom/pics144/wallpaper/"default.png" "$STAGE/pics/wallpaper/default.png"
cp -f "$SRC"/root_cramfs/usr/QtPalmtop.rom/pics144/wallpaper/"water.png" "$STAGE/pics/wallpaper/water.png"
cp -f "$SRC"/root_cramfs/usr/QtPalmtop.rom/pics144/wallpaper/"cacko.png" "$STAGE/pics/wallpaper/cacko.png"
cp -f "$SRC"/root_cramfs/usr/QtPalmtop.rom/pics144/sidebar.png "$STAGE/pics/launcher/sidebar-stock-cacko123.png"
cp -f "$SRC"/root_cramfs/usr/QtPalmtop.rom/pics144/start_button.png "$STAGE/pics/launcher/start_button-stock-cacko123.png"

for icon in \
    AddressBook Appearance Calculator Clock DateTime HelpBrowser \
    Language Light Security Sound SystemInfo TextEditor \
    OKButton CloseButton HelpButton
do
    src_icon="$SRC/root_cramfs/usr/QtPalmtop.rom/pics144/$icon.png"
    [ -f "$src_icon" ] || continue
    cp -f "$src_icon" "$STAGE/pics/cacko123-stock/$icon.png"
    cp -f "$src_icon" "$STAGE/pics/$icon.png"
done

cp -f "$SRC/home/zaurus/Settings/qpe.conf" "$USERCFG/cacko123-presets/qpe.conf.stock"
cp -f "$SRC/home/zaurus/Settings/Launcher.conf" "$USERCFG/cacko123-presets/Launcher.conf.stock"
cp -f "$SRC/root_cramfs/usr/QtPalmtop.rom/defconf/qpe.conf" "$USERCFG/cacko123-presets/qpe.conf.defconf"
cp -f "$SRC/root_cramfs/usr/QtPalmtop.rom/defconf/Launcher.conf" "$USERCFG/cacko123-presets/Launcher.conf.defconf"

echo "Staged Cacko 1.23 classic pack into $STAGE"
