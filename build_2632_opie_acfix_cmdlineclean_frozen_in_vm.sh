#!/bin/bash
set -euo pipefail

VM=${VM:-parallels@10.211.55.4}
TREE=${TREE:-/home/parallels/linux-2.6.32-codex}
OUT=${OUT:-/media/psf/zaurus/built-modules}
BASE_CONFIG=${BASE_CONFIG:-/media/psf/zaurus/built-modules/config-2.6.32-opie-acfix}
TAG=${TAG:-2.6.32-opie-acfix-cmdlineclean-frozen}
PATCHDIR=${PATCHDIR:-/media/psf/zaurus/patches/kernel-2.6.32}
LOG=${LOG:-/Users/ivangirya/Downloads/cacko-c3100/build-logs/build-${TAG}-$(date +%Y%m%d-%H%M%S).log}
REMOTE_SCRIPT=/tmp/build-${TAG}.sh

mkdir -p "$(dirname "$LOG")"

ssh -o StrictHostKeyChecking=no "$VM" "cat > $REMOTE_SCRIPT" <<EOF
set -euo pipefail

export ARCH=arm
export CROSS_COMPILE=arm-linux-gnueabi-
export KCFLAGS="-fgnu89-inline -fno-pic -fno-pie -fno-PIE -fcommon"

TREE="$TREE"
OUT="$OUT"
BASE_CONFIG="$BASE_CONFIG"
TAG="$TAG"
PATCHDIR="$PATCHDIR"
export TREE OUT BASE_CONFIG TAG PATCHDIR

cd "\$TREE"
mkdir -p "\$OUT"

if [ ! -s "\$BASE_CONFIG" ]; then
    echo "Missing base config: \$BASE_CONFIG" >&2
    exit 1
fi

backup_dir="/tmp/\${TAG}-src-backup"
rm -rf "\$backup_dir"
mkdir -p "\$backup_dir"
cp -f arch/arm/mach-pxa/sharpsl_pm.c "\$backup_dir/sharpsl_pm.c"
cp -f arch/arm/mach-pxa/spitz_pm.c "\$backup_dir/spitz_pm.c"

cleanup() {
    set +e
    cp -f "\$backup_dir/sharpsl_pm.c" arch/arm/mach-pxa/sharpsl_pm.c
    cp -f "\$backup_dir/spitz_pm.c" arch/arm/mach-pxa/spitz_pm.c
    rm -rf "\$backup_dir"
}
trap cleanup EXIT

if ! grep -q 'sharpsl_pm_read_ac_status' arch/arm/mach-pxa/sharpsl_pm.c; then
    patch -p1 < "\$PATCHDIR/0012-sharpsl-apm-live-ac-status.patch"
fi

if ! grep -q 'SL-C3100/Borzoi AC_IN is high' arch/arm/mach-pxa/spitz_pm.c; then
    patch -p1 < "\$PATCHDIR/0013-spitz-fix-ac-in-polarity.patch"
fi

cp -f "\$BASE_CONFIG" .config

python3 - <<'PY'
from pathlib import Path

path = Path(".config")
text = path.read_text()

old = 'CONFIG_CMDLINE="console=ttyS0,115200n8 console=tty1 noinitrd root=/dev/mtdblock2 rootfstype=jffs2   debug"'
new = 'CONFIG_CMDLINE="console=ttyS0,115200n8 debug"'

if old in text:
    text = text.replace(old, new)
else:
    raise SystemExit("Expected base CONFIG_CMDLINE not found")

path.write_text(text)
print("Patched .config: cleaned built-in CMDLINE only, using frozen codex source tree + #39 PM fixes")
PY

set +o pipefail
yes '' | make oldconfig >/tmp/oldconfig-\${TAG}.log
set -o pipefail
make clean >/tmp/clean-\${TAG}.log 2>&1
make -j2 zImage modules >"/tmp/build-\${TAG}.log" 2>&1

moddest="/tmp/mods-\${TAG}"
rm -rf "\$moddest"
make modules_install INSTALL_MOD_PATH="\$moddest" >>"/tmp/build-\${TAG}.log" 2>&1

cp -f arch/arm/boot/zImage "\$OUT/zImage-\${TAG}"
cp -f vmlinux "\$OUT/vmlinux-\${TAG}"
cp -f System.map "\$OUT/System.map-\${TAG}"
cp -f .config "\$OUT/config-\${TAG}"
tar czf "\$OUT/modules-\${TAG}.tar.gz" -C "\$moddest" lib

md5sum "\$OUT/zImage-\${TAG}" "\$OUT/modules-\${TAG}.tar.gz" "\$OUT/config-\${TAG}"
ls -lh "\$OUT/zImage-\${TAG}" "\$OUT/modules-\${TAG}.tar.gz" "\$OUT/config-\${TAG}"
echo "BUILD_DONE tag=\$TAG"
EOF

ssh -o StrictHostKeyChecking=no "$VM" "chmod 755 $REMOTE_SCRIPT && echo 123wert | sudo -S bash $REMOTE_SCRIPT && rm -f $REMOTE_SCRIPT" | tee "$LOG"
