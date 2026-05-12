#!/usr/bin/env bash
set -euo pipefail

ROOT=${ROOT:-/Users/ivangirya/Downloads/cacko-c3100}
STAGE=${STAGE:-$ROOT/opie-stage/opt/QtPalmtop}
SETTINGS=${SETTINGS:-$ROOT/opie-stage/home/zaurus/Settings}
SRC=${SRC:-$(ls -td "$ROOT"/codex-builds/opie-power-applets-* 2>/dev/null | head -1)}

if [ -z "${SRC:-}" ] || [ ! -d "$SRC" ]; then
    echo "power applets build not found; run ./build_custom_power_applets_in_vm.sh first" >&2
    exit 1
fi

install -d \
    "$STAGE/plugins/applets" \
    "$STAGE/bin" \
    "$STAGE/pics"

cp -f "$SRC/plugins/applets/librebootapplet.so.1.0.0" \
    "$STAGE/plugins/applets/librebootapplet.so.1.0.0"
cp -f "$SRC/plugins/applets/libshutdownapplet.so.1.0.0" \
    "$STAGE/plugins/applets/libshutdownapplet.so.1.0.0"
cp -f "$SRC/plugins/applets/libsuspendapplet.so.1.0.0" \
    "$STAGE/plugins/applets/libsuspendapplet.so.1.0.0"

ln -sfn librebootapplet.so.1.0.0 "$STAGE/plugins/applets/librebootapplet.so"
ln -sfn librebootapplet.so.1.0.0 "$STAGE/plugins/applets/librebootapplet.so.1"
ln -sfn librebootapplet.so.1.0.0 "$STAGE/plugins/applets/librebootapplet.so.1.0"

ln -sfn libshutdownapplet.so.1.0.0 "$STAGE/plugins/applets/libshutdownapplet.so"
ln -sfn libshutdownapplet.so.1.0.0 "$STAGE/plugins/applets/libshutdownapplet.so.1"
ln -sfn libshutdownapplet.so.1.0.0 "$STAGE/plugins/applets/libshutdownapplet.so.1.0"

ln -sfn libsuspendapplet.so.1.0.0 "$STAGE/plugins/applets/libsuspendapplet.so"
ln -sfn libsuspendapplet.so.1.0.0 "$STAGE/plugins/applets/libsuspendapplet.so.1"
ln -sfn libsuspendapplet.so.1.0.0 "$STAGE/plugins/applets/libsuspendapplet.so.1.0"

cp -f "$SRC/rebootconfirm" "$STAGE/bin/rebootconfirm"
chmod 755 "$STAGE/bin/rebootconfirm"

cp -f "$ROOT/QtPalmtop/pics144/Restart.png" "$STAGE/pics/Restart.png"
cp -f "$ROOT/QtPalmtop/pics144/Shutdown.png" "$STAGE/pics/Shutdown.png"
chmod 644 "$STAGE/pics/Restart.png" "$STAGE/pics/Shutdown.png"

TASKBAR_CONF="$SETTINGS/Taskbar.conf"
install -d "$SETTINGS"
if [ ! -f "$TASKBAR_CONF" ]; then
    cat > "$TASKBAR_CONF" <<'EOF'
[Applets]
ExcludeApplets = librebootapplet.so,libshutdownapplet.so,libsuspendapplet.so,
EOF
else
    TMP="$(mktemp)"
    awk '
        BEGIN {
            seen = 0
            have_applets = 0
            have_safemode = 0
        }
        /^\[Applets\]$/ {
            have_applets = 1
            print
            next
        }
        /^SafeMode = / {
            have_safemode = 1
            print
            next
        }
        /^ExcludeApplets = / {
            seen = 1
            line = $0
            sub(/^ExcludeApplets = /, "", line)
            n = split(line, parts, ",")
            out = ""
            need1 = "librebootapplet.so"
            need2 = "libshutdownapplet.so"
            need3 = "libsuspendapplet.so"
            have1 = 0
            have2 = 0
            have3 = 0
            for (i = 1; i <= n; i++) {
                if (parts[i] == "")
                    continue
                if (parts[i] == need1)
                    have1 = 1
                if (parts[i] == need2)
                    have2 = 1
                if (parts[i] == need3)
                    have3 = 1
                if (out != "")
                    out = out ","
                out = out parts[i]
            }
            if (!have1) {
                if (out != "")
                    out = out ","
                out = out need1
            }
            if (!have2) {
                if (out != "")
                    out = out ","
                out = out need2
            }
            if (!have3) {
                if (out != "")
                    out = out ","
                out = out need3
            }
            print "ExcludeApplets = " out ","
            next
        }
        {
            print
        }
        END {
            if (!have_applets) {
                print "[Applets]"
                print "ExcludeApplets = librebootapplet.so,libshutdownapplet.so,libsuspendapplet.so,"
                print "SafeMode = 0"
            } else if (!seen) {
                print "ExcludeApplets = librebootapplet.so,libshutdownapplet.so,libsuspendapplet.so,"
            }
            if (!have_safemode)
                print "SafeMode = 0"
        }
    ' "$TASKBAR_CONF" > "$TMP"
    mv "$TMP" "$TASKBAR_CONF"
fi

echo "Staged power applets from $SRC into $STAGE"
