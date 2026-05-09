#!/bin/sh
# Enable early debug options for Linux 2.6.32 SharpSL/PXA builds.
# Usage:
#   cd /home/parallels/linux-2.6.32
#   sh /media/psf/zaurus/kernel-2.6.32-debug-config.sh

set -eu

CFG=${1:-.config}
[ -f "$CFG" ] || { echo "no $CFG"; exit 1; }
BACKUP="${CFG}.pre-debug.$(date +%s)"
cp -a "$CFG" "$BACKUP"

set_cfg() {
    name="$1"; val="$2"
    case "$val" in
        y|m)
            if grep -qE "^(CONFIG_${name}=|# CONFIG_${name} is not set)" "$CFG"; then
                sed -i "s|^CONFIG_${name}=.*|CONFIG_${name}=${val}|; s|^# CONFIG_${name} is not set|CONFIG_${name}=${val}|" "$CFG"
            else
                echo "CONFIG_${name}=${val}" >> "$CFG"
            fi
            ;;
        n)
            if grep -qE "^(CONFIG_${name}=|# CONFIG_${name} is not set)" "$CFG"; then
                sed -i "s|^CONFIG_${name}=.*|# CONFIG_${name} is not set|; s|^# CONFIG_${name} is not set|# CONFIG_${name} is not set|" "$CFG"
            else
                echo "# CONFIG_${name} is not set" >> "$CFG"
            fi
            ;;
    esac
}

set_cfg DEBUG_KERNEL y
set_cfg DEBUG_LL y
set_cfg EARLY_PRINTK y
set_cfg DEBUG_ERRORS y
set_cfg DEBUG_USER y
set_cfg DEBUG_INFO y
set_cfg FRAME_POINTER y

if [ "${QEMU_LOWVEC:-0}" = "1" ]; then
    if grep -q '^CONFIG_VECTORS_BASE=' "$CFG"; then
        sed -i 's|^CONFIG_VECTORS_BASE=.*|CONFIG_VECTORS_BASE=0x00000000|' "$CFG"
    else
        echo 'CONFIG_VECTORS_BASE=0x00000000' >> "$CFG"
    fi
fi

echo "debug patches applied to $CFG"
diff "$BACKUP" "$CFG" | sed -n '1,80p' || true
