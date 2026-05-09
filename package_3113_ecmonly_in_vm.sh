#!/bin/bash
set -euo pipefail

SRC=/home/parallels/linux-3.11.3-borzoi
TMPROOT=/tmp/3113-ecmonly-root
ARTDIR=/media/psf/zaurus/codex-builds
OUTTGZ="$ARTDIR/modules-3.11.3-ecmonly.tar.gz"
OUTIMG=/tmp/codex-sd-final-3.11.3-ecmonly.img
OUTGZ="$ARTDIR/sd-final-3.11.3-ecmonly.img.gz"
BASEIMG_GZ=/media/psf/zaurus/sd-final-3.11.3-macecm.img.gz

rm -rf "$TMPROOT"
mkdir -p "$TMPROOT" "$ARTDIR"
tar xzf /media/psf/zaurus/modules-3.11.3-macecm.tar.gz -C "$TMPROOT"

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
    cp "$SRC/drivers/usb/gadget/$f" \
       "$TMPROOT/lib/modules/3.11.3-c3x00/kernel/drivers/usb/gadget/$f"
done

/sbin/depmod -b "$TMPROOT" 3.11.3-c3x00
grep 'g_ether\.ko' "$TMPROOT/lib/modules/3.11.3-c3x00/modules.dep" \
    > /tmp/3113-ecmonly-g_ether.dep

rm -f "$OUTTGZ"
(cd "$TMPROOT" && tar czf "$OUTTGZ" lib/modules)

rm -f "$OUTIMG"
gzip -cd "$BASEIMG_GZ" > "$OUTIMG"
/media/psf/zaurus/fix_usbnet_image.sh \
    "$OUTIMG" \
    /media/psf/zaurus \
    "$SRC/arch/arm/boot/zImage" \
    "$OUTTGZ"
gzip -c "$OUTIMG" > "$OUTGZ"

ls -lh "$OUTTGZ" "$OUTGZ" /tmp/3113-ecmonly-g_ether.dep
cat /tmp/3113-ecmonly-g_ether.dep
