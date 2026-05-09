#!/bin/bash
set -euo pipefail

cd /home/parallels/linux-3.11.3-borzoi

LOGDIR=/home/parallels/3113-mmcresume-logs
mkdir -p "$LOGDIR"

cp .config ".config.before-mmcresume.$(date +%Y%m%d-%H%M%S)"
/media/psf/zaurus/kernel-3.11.3-mmcresume-fix.sh .config

make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- -j"$(nproc)" zImage modules >"$LOGDIR/3113-build.log" 2>&1

rm -rf /tmp/3113-modinstall
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- INSTALL_MOD_PATH=/tmp/3113-modinstall modules_install >"$LOGDIR/3113-modinstall.log" 2>&1

cp arch/arm/boot/zImage /media/psf/zaurus/built-modules/zImage-3.11.3-mmcresume
(cd /tmp/3113-modinstall && tar czf /media/psf/zaurus/modules-3.11.3-mmcresume.tar.gz lib/modules)

ls -lh /media/psf/zaurus/built-modules/zImage-3.11.3-mmcresume /media/psf/zaurus/modules-3.11.3-mmcresume.tar.gz
