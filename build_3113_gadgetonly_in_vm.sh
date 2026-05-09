#!/bin/bash
set -euo pipefail

SRC=/home/parallels/linux-3.11.3-borzoi
LOGDIR=/home/parallels/3113-gadgetonly-logs
OUTKERNEL=/media/psf/zaurus/built-modules/zImage-3.11.3-gadgetonly
OUTTGZ=/media/psf/zaurus/modules-3.11.3-gadgetonly.tar.gz
BASETGZ=/media/psf/zaurus/modules-3.11.3-macecm.tar.gz
TMPDIR=/tmp/3113-gadgetonly-root

mkdir -p "$LOGDIR"
cd "$SRC"

cp .config "$LOGDIR/.config.before"

python3 - <<'PY'
from pathlib import Path

path = Path('/home/parallels/linux-3.11.3-borzoi/.config')
text = path.read_text()

repls = {
    'CONFIG_USB_EHCI_HCD=y\n': '# CONFIG_USB_EHCI_HCD is not set\n',
    'CONFIG_USB_OHCI_HCD=y\n': '# CONFIG_USB_OHCI_HCD is not set\n',
    'CONFIG_USB_ETH_RNDIS=y\n': '# CONFIG_USB_ETH_RNDIS is not set\n',
}

for old, new in repls.items():
    if old not in text and new not in text:
        raise SystemExit(f'expected config line not found: {old.strip()}')
    text = text.replace(old, new)

need = {
    'CONFIG_USB_GADGET': 'm',
    'CONFIG_USB_PXA27X': 'm',
    'CONFIG_USB_ETH': 'm',
}

for key, value in need.items():
    marker = f'{key}={value}\n'
    if marker in text:
        continue
    for prefix in (f'{key}=y\n', f'{key}=m\n', f'# {key} is not set\n'):
        if prefix in text:
            text = text.replace(prefix, marker)
            break
    else:
        text += marker

path.write_text(text)
PY

make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- silentoldconfig >"$LOGDIR/oldconfig.log" 2>&1
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- prepare >"$LOGDIR/prepare.log" 2>&1
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- KCFLAGS="-fcommon -fgnu89-inline" zImage >"$LOGDIR/zImage.log" 2>&1
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- KCFLAGS="-fcommon -fgnu89-inline" M=drivers/usb/gadget modules >"$LOGDIR/gadget-modules.log" 2>&1

cp arch/arm/boot/zImage "$OUTKERNEL"

rm -rf "$TMPDIR"
mkdir -p "$TMPDIR"
tar xzf "$BASETGZ" -C "$TMPDIR"

for f in \
    g_ether.ko \
    usb_f_ecm.ko \
    usb_f_ecm_subset.ko \
    usb_f_rndis.ko \
    u_rndis.ko \
    u_ether.ko \
    libcomposite.ko \
    udc-core.ko \
    pxa27x_udc.ko
do
    cp "drivers/usb/gadget/$f" "$TMPDIR/lib/modules/3.11.3-c3x00/kernel/drivers/usb/gadget/$f"
done

/sbin/depmod -b "$TMPDIR" 3.11.3-c3x00

(cd "$TMPDIR" && tar czf "$OUTTGZ" lib/modules)

modinfo "$TMPDIR/lib/modules/3.11.3-c3x00/kernel/drivers/usb/gadget/g_ether.ko" | sed -n '1,120p' >"$LOGDIR/modinfo-g_ether.txt"
grep -nE 'CONFIG_USB_(EHCI_HCD|OHCI_HCD|GADGET|PXA27X|ETH)=' .config >"$LOGDIR/config-usb-summary.txt" || true

ls -lh "$OUTKERNEL" "$OUTTGZ"
