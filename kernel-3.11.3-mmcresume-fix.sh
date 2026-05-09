#!/bin/sh
set -eu

CFG="${1:-.config}"

if grep -q '^# CONFIG_MMC_UNSAFE_RESUME is not set$' "$CFG"; then
    sed -i 's/^# CONFIG_MMC_UNSAFE_RESUME is not set$/CONFIG_MMC_UNSAFE_RESUME=y/' "$CFG"
elif ! grep -q '^CONFIG_MMC_UNSAFE_RESUME=y$' "$CFG"; then
    printf '\nCONFIG_MMC_UNSAFE_RESUME=y\n' >>"$CFG"
fi
