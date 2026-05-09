#!/bin/bash
set -euo pipefail

SRC=/home/parallels/linux-3.11.3-borzoi
LOGDIR=/home/parallels/3113-macecm-logs
OUTTGZ=/media/psf/zaurus/modules-3.11.3-macecm.tar.gz
TMPDIR=/tmp/3113-macecm-root

mkdir -p "$LOGDIR"
cd "$SRC"

cp drivers/usb/gadget/gadget_chips.h "$LOGDIR/gadget_chips.h.orig"
cp drivers/usb/gadget/ether.c "$LOGDIR/ether.c.orig"

python3 - <<'PY'
from pathlib import Path

g = Path('/home/parallels/linux-3.11.3-borzoi/drivers/usb/gadget/gadget_chips.h')
t = g.read_text()
old = "\t/* PXA 27x and 3xx have *broken* altsetting support */\n\tif (gadget_is_pxa27x(gadget))\n\t\treturn false;\n"
new = "\t/* Experimental: force ECM on pxa27x for macOS USB networking tests. */\n\tif (gadget_is_pxa27x(gadget))\n\t\treturn true;\n"
if old not in t and new not in t:
    raise SystemExit('expected pxa27x altsettings block not found')
t = t.replace(old, new)
g.write_text(t)

e = Path('/home/parallels/linux-3.11.3-borzoi/drivers/usb/gadget/ether.c')
t = e.read_text()
old = """static inline bool has_rndis(void)\n{\n#ifdef\tUSB_ETH_RNDIS\n\treturn true;\n#else\n\treturn false;\n#endif\n}\n"""
new = """static inline bool has_rndis(void)\n{\n\t/* Experimental: macOS-friendly ECM-only gadget, no RNDIS config. */\n\treturn false;\n}\n"""
if old not in t and new not in t:
    raise SystemExit('expected has_rndis block not found')
t = t.replace(old, new)
e.write_text(t)
PY

make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- M=drivers/usb/gadget modules >"$LOGDIR/build.log" 2>&1

rm -rf "$TMPDIR"
mkdir -p "$TMPDIR"
tar xzf /media/psf/zaurus/modules-3.11.3-final.tar.gz -C "$TMPDIR"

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

(cd "$TMPDIR" && tar czf "$OUTTGZ" lib/modules)

modinfo drivers/usb/gadget/g_ether.ko | sed -n '1,120p' >"$LOGDIR/modinfo-g_ether.txt"
ls -lh "$OUTTGZ"
