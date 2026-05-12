#!/bin/bash
set -euo pipefail

VM=${VM:-parallels@10.211.55.4}
TREE=${TREE:-/home/parallels/linux-2.6.32}
OUT=${OUT:-/media/psf/zaurus/built-modules}
BASE_CONFIG=${BASE_CONFIG:-/media/psf/zaurus/built-modules/config-2.6.32-opie-acfix}
TAG=${TAG:-2.6.32-opie-acfix-kbddebounce}
DEBOUNCE_MS=${DEBOUNCE_MS:-30}
COL_SCAN_DELAY_US=${COL_SCAN_DELAY_US:-10}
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
DEBOUNCE_MS="$DEBOUNCE_MS"
COL_SCAN_DELAY_US="$COL_SCAN_DELAY_US"
export TREE OUT BASE_CONFIG TAG DEBOUNCE_MS COL_SCAN_DELAY_US

cd "\$TREE"
mkdir -p "\$OUT"

if [ ! -s "\$BASE_CONFIG" ]; then
    echo "Missing base config: \$BASE_CONFIG" >&2
    exit 1
fi

cp -f "\$BASE_CONFIG" .config

cp -f arch/arm/mach-pxa/spitz.c /tmp/spitz.c.\${TAG}.base
trap 'cp -f /tmp/spitz.c.\${TAG}.base "\$TREE/arch/arm/mach-pxa/spitz.c"' EXIT

python3 - <<'PY'
from pathlib import Path
import os
import re

path = Path("arch/arm/mach-pxa/spitz.c")
text = path.read_text()
text, n1 = re.subn(r'(\.col_scan_delay_us\s*=\s*)\d+,', rf'\g<1>{os.environ["COL_SCAN_DELAY_US"]},', text, count=1)
text, n2 = re.subn(r'(\.debounce_ms\s*=\s*)\d+,', rf'\g<1>{os.environ["DEBOUNCE_MS"]},', text, count=1)
if n1 != 1 or n2 != 1:
    raise SystemExit("Failed to patch matrix-keypad timing in spitz.c")
path.write_text(text)
print(f"Patched spitz.c: col_scan_delay_us={os.environ['COL_SCAN_DELAY_US']} debounce_ms={os.environ['DEBOUNCE_MS']}")
PY

set +o pipefail
yes '' | make oldconfig >/tmp/oldconfig-\${TAG}.log
set -o pipefail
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
echo "BUILD_DONE tag=\$TAG debounce_ms=\$DEBOUNCE_MS"
EOF

ssh -o StrictHostKeyChecking=no "$VM" "chmod 755 $REMOTE_SCRIPT && echo 123wert | sudo -S bash $REMOTE_SCRIPT && rm -f $REMOTE_SCRIPT" | tee "$LOG"
