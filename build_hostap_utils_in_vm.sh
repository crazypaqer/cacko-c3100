#!/usr/bin/env bash
set -euo pipefail

ROOT=${ROOT:-/Users/ivangirya/Downloads/cacko-c3100}
VM=${VM:-parallels@10.211.55.4}
VERSION=${VERSION:-0.4.7}
TARBALL=${TARBALL:-/tmp/hostap-utils-${VERSION}.tar.gz}
OUTDIR=${OUTDIR:-$ROOT/codex-builds/hostap-utils-${VERSION}}
OVERLAY_SBINDIR=${OVERLAY_SBINDIR:-$ROOT/tools/rootfs-overlays/opie-experimental/usr/sbin}
DEBIAN_MIRROR=${DEBIAN_MIRROR:-http://archive.debian.org/debian}

mkdir -p "$OUTDIR" "$OVERLAY_SBINDIR"

if [ ! -f "$TARBALL" ]; then
    curl -L "https://hostap.epitest.fi/releases/hostap-utils-${VERSION}.tar.gz" -o "$TARBALL"
fi

scp "$TARBALL" "$VM:/tmp/hostap-utils-${VERSION}.tar.gz"

ssh "$VM" "cat > /tmp/build-hostap-utils.sh" <<'REMOTE'
#!/bin/bash
set -euo pipefail

VERSION="$1"
DEBIAN_MIRROR="$2"
OUTDIR="$3"

WORK="/tmp/hostap-utils-$VERSION-build"
SRC="$WORK/hostap-utils-$VERSION"
SYS="$WORK/sysroot"

rm -rf "$WORK"
mkdir -p "$WORK" "$SYS"
tar -xzf "/tmp/hostap-utils-$VERSION.tar.gz" -C "$WORK"

download_deb() {
    local package="$1"
    local file

    if [ ! -s "$WORK/Packages.gz" ]; then
        wget -q -O "$WORK/Packages.gz" "$DEBIAN_MIRROR/dists/squeeze/main/binary-armel/Packages.gz"
    fi

    file="$(zgrep -A20 "^Package: ${package}$" "$WORK/Packages.gz" | awk '/^Filename: / {print $2; exit}')"
    if [ -z "$file" ]; then
        echo "Cannot find Debian package: $package" >&2
        exit 1
    fi

    if [ ! -s "$WORK/$(basename "$file")" ]; then
        wget -q -O "$WORK/$(basename "$file")" "$DEBIAN_MIRROR/$file"
    fi
    echo "$WORK/$(basename "$file")"
}

extract_deb() {
    local deb="$1"
    dpkg-deb -x "$deb" "$SYS"
}

extract_deb "$(download_deb libc6)"
extract_deb "$(download_deb libc6-dev)"
extract_deb "$(download_deb linux-libc-dev)"

cat >"$SYS/usr/lib/libc.so" <<EOF
OUTPUT_FORMAT(elf32-littlearm)
GROUP ( $SYS/lib/libc.so.6 $SYS/usr/lib/libc_nonshared.a AS_NEEDED ( $SYS/lib/ld-linux.so.3 ) )
EOF

cd "$SRC"

cat > local-make.sh <<EOF
#!/bin/bash
set -euo pipefail
export CC=arm-linux-gnueabi-gcc
export CFLAGS="-B$SYS/usr/lib/ -B$SYS/lib/ -march=armv5te -mfloat-abi=soft -Os -fno-pie -no-pie -I../driver/modules -U_FORTIFY_SOURCE"
export LDFLAGS="-B$SYS/usr/lib/ -B$SYS/lib/ -no-pie -Wl,--dynamic-linker=/lib/ld-linux.so.3 -Wl,-rpath-link,$SYS/lib -Wl,-rpath-link,$SYS/usr/lib -L$SYS/usr/lib -L$SYS/lib -static-libgcc"
\$CC \$CFLAGS -c util.c -o util.o
\$CC \$CFLAGS -c hostap_diag.c -o hostap_diag.o
\$CC \$LDFLAGS hostap_diag.o util.o -o hostap_diag
\$CC \$CFLAGS -c prism2_srec.c -o prism2_srec.o
\$CC \$LDFLAGS prism2_srec.o util.o -o prism2_srec
file hostap_diag prism2_srec
arm-linux-gnueabi-readelf --version-info hostap_diag | grep GLIBC | sort -u | tail -20 || true
arm-linux-gnueabi-readelf --version-info prism2_srec | grep GLIBC | sort -u | tail -20 || true
EOF

chmod 755 local-make.sh
./local-make.sh

mkdir -p "$OUTDIR"
cp -f hostap_diag prism2_srec "$OUTDIR/"
REMOTE

ssh "$VM" "chmod 755 /tmp/build-hostap-utils.sh && /tmp/build-hostap-utils.sh '$VERSION' '$DEBIAN_MIRROR' /tmp/hostap-utils-out"
scp "$VM:/tmp/hostap-utils-out/hostap_diag" "$OUTDIR/hostap_diag"
scp "$VM:/tmp/hostap-utils-out/prism2_srec" "$OUTDIR/prism2_srec"

cp -f "$OUTDIR/hostap_diag" "$OVERLAY_SBINDIR/hostap_diag"
cp -f "$OUTDIR/prism2_srec" "$OVERLAY_SBINDIR/prism2_srec"
chmod 755 "$OUTDIR/hostap_diag" "$OUTDIR/prism2_srec" "$OVERLAY_SBINDIR/hostap_diag" "$OVERLAY_SBINDIR/prism2_srec"

file "$OUTDIR/hostap_diag" "$OUTDIR/prism2_srec"
ls -lh "$OUTDIR/hostap_diag" "$OUTDIR/prism2_srec"
