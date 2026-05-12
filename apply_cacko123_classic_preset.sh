#!/usr/bin/env bash
set -euo pipefail

ROOT=${ROOT:-/Users/ivangirya/Downloads/cacko-c3100}
QPE_CONF=${QPE_CONF:-$ROOT/opie-stage/home/zaurus/Settings/qpe.conf}
LAUNCHER_CONF=${LAUNCHER_CONF:-$ROOT/opie-stage/home/zaurus/Settings/Launcher.conf}

cat >"$QPE_CONF" <<'EOF_QPE'
[Appearance]
Style = Light
Decoration = Default
DecorationTheme =
FontFamily = helvetica
FontSize = 18
SmallIconSize = 18
BigIconSize = 32
useBigPixmaps = 1
Text = #000000
Background = #C0DCF8
Base = #FFFFFF
Button = #C0DCF8
ButtonText = #000000
Highlight = #1054E0
HighlightedText = #FFFFFF

[Locale]
Language = en

[Startup]
ShowTimeSettings = 0
FirstUse = 0

[Volume]
EOF_QPE

cat >"$LAUNCHER_CONF" <<'EOF_LAUNCHER'
[DocTab]
Enable = 1

[GUI]
BusyType =
StaticBackground = 1

[General]

[InputMethods]

[Others]
EnableForcedVga = 1

[Preload]

[Tab Applications]
Columns = 0
View = Icon
Font = helvetica,16,50,0
BackgroundType = Image
BackgroundImage = /opt/QtPalmtop/pics/wallpaper/cacko.png
TextColor = #000000

[Tab Settings]
Columns = 0
View = Icon
Font = helvetica,16,50,0
BackgroundType = Image
BackgroundImage = /opt/QtPalmtop/pics/wallpaper/cacko.png
TextColor = #000000

[Tab Documents]
Columns = 0
View = Icon
Font = helvetica,16,50,0
BackgroundType = Image
BackgroundImage = /opt/QtPalmtop/pics/wallpaper/cacko.png
TextColor = #000000

[Tab 1Pim]
Columns = 0
View = Icon
Font = helvetica,16,50,0
BackgroundType = Image
BackgroundImage = /opt/QtPalmtop/pics/wallpaper/cacko.png
TextColor = #000000

[Tab Opie-SH]
Columns = 0
View = Icon
Font = helvetica,16,50,0
BackgroundType = Image
BackgroundImage = /opt/QtPalmtop/pics/wallpaper/cacko.png
TextColor = #000000

[WallPaper]
mode = 1
wallFName = wallpaper/cacko
label = 1

[Time]
AMPM = 0
EOF_LAUNCHER

for desktop in \
    "$ROOT/opie-stage/opt/QtPalmtop/apps/Settings/appearance.desktop:Appearance" \
    "$ROOT/opie-stage/opt/QtPalmtop/apps/1Pim/addressbook.desktop:AddressBook" \
    "$ROOT/opie-stage/opt/QtPalmtop/apps/Applications/calculator.desktop:Calculator" \
    "$ROOT/opie-stage/opt/QtPalmtop/apps/Applications/helpbrowser.desktop:HelpBrowser" \
    "$ROOT/opie-stage/opt/QtPalmtop/apps/Applications/textedit.desktop:TextEditor" \
    "$ROOT/opie-stage/opt/QtPalmtop/apps/Settings/light-and-power.desktop:Light" \
    "$ROOT/opie-stage/opt/QtPalmtop/apps/Settings/security.desktop:Security" \
    "$ROOT/opie-stage/opt/QtPalmtop/apps/Settings/systemtime.desktop:DateTime"
do
    file=${desktop%%:*}
    icon=${desktop##*:}
    perl -0pi -e "s/^Icon=.*\$/Icon=$icon/m" "$file"
done

echo "Applied Cacko 1.23 classic visual preset into opie-stage"
