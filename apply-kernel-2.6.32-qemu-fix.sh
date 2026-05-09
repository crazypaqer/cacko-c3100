#!/usr/bin/env bash
set -euo pipefail

if [[ $# -ne 1 ]]; then
    echo "Usage: $0 /path/to/linux-2.6.32" >&2
    exit 1
fi

KERNEL_DIR="$1"
PATCH_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/patches/kernel-2.6.32"

if [[ ! -d "$KERNEL_DIR" ]]; then
    echo "Kernel tree not found: $KERNEL_DIR" >&2
    exit 1
fi

if [[ ! -f "$KERNEL_DIR/arch/arm/boot/compressed/head-sharpsl.S" ]]; then
    echo "head-sharpsl.S not found under: $KERNEL_DIR" >&2
    exit 1
fi

PATCHES=(
    "$PATCH_DIR/0001-sharpsl-trust-bootloader-machine-id.patch"
    "$PATCH_DIR/0002-arm-head-debug-io-do-not-clobber-high-vectors.patch"
    "$PATCH_DIR/0003-arm-drop-gnu-build-id-notes.patch"
    "$PATCH_DIR/0004-spitz-restore-pcmcia-init-and-disable-early-gpio-suspend.patch"
    "$PATCH_DIR/0005-spitz-restore-early-hsync-and-pm-defaults.patch"
    "$PATCH_DIR/0006-spitz-add-missing-pcmcia-gpio-mode-setup.patch"
    "$PATCH_DIR/0007-spitz-include-pxa2xx-gpio-for-pcmcia-mode-setup.patch"
)

for patch_file in "${PATCHES[@]}"; do
    if patch -d "$KERNEL_DIR" --dry-run -N -p1 < "$patch_file" >/dev/null 2>&1; then
        if patch -d "$KERNEL_DIR" -N -p1 < "$patch_file"; then
            echo "Applied: $patch_file"
        else
            echo "Apply failed after successful dry-run: $patch_file" >&2
        fi
    else
        echo "Skipped or failed cleanly: $patch_file" >&2
    fi
done

# NOTE: patch 0007 is a CONFIG SCRIPT, not a source patch.
# Run it separately AFTER applying patches 0001-0006:
#
#   sh /path/to/patches/kernel-2.6.32/0007-config-ide-to-pata-pcmcia.sh
#
# This switches CONFIG_IDE/ide-cs → CONFIG_ATA/pata_pcmcia.
# Required for QEMU boot: ide-cs does not bind to QEMU emulated CF (no CIS FUNCID=4).
# Root device changes from /dev/hda to /dev/sda after this config change.
