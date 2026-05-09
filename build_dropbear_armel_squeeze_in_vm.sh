#!/bin/bash
set -euo pipefail

# Build a modern Dropbear that still runs on the Zaurus Debian Squeeze armel
# rootfs and Linux 2.6.32. Buildroot's current armhf/glibc output is not usable
# here: it targets a newer kernel and hard-float ABI.

WORK=${WORK:-/tmp/zaurus-dropbear-build}
OUT=${OUT:-/media/psf/zaurus/codex-builds/dropbear-armel-squeeze}
DROPBEAR_VERSION=${DROPBEAR_VERSION:-2026.90}
DEBIAN_MIRROR=${DEBIAN_MIRROR:-http://archive.debian.org/debian}
SYS="$WORK/sysroot"

mkdir -p "$WORK" "$OUT" "$SYS"
cd "$WORK"

download_deb() {
    local package="$1"
    local file

    if [ ! -s Packages.gz ]; then
        wget -q -O Packages.gz "$DEBIAN_MIRROR/dists/squeeze/main/binary-armel/Packages.gz"
    fi

    file="$(zgrep -A20 "^Package: ${package}$" Packages.gz | awk '/^Filename: / {print $2; exit}')"
    if [ -z "$file" ]; then
        echo "Cannot find Debian package: $package" >&2
        exit 1
    fi

    if [ ! -s "$(basename "$file")" ]; then
        wget -q -O "$(basename "$file")" "$DEBIAN_MIRROR/$file"
    fi
    echo "$(basename "$file")"
}

extract_deb() {
    local deb="$1"
    dpkg-deb -x "$deb" "$SYS"
}

extract_deb "$(download_deb libc6)"
extract_deb "$(download_deb libc6-dev)"
extract_deb "$(download_deb linux-libc-dev)"

# Debian's libc.so is a linker script with relative absolute paths for the host.
# Point it at the extracted sysroot so modern binutils does not pick host libc.
cat >"$SYS/usr/lib/libc.so" <<EOF
OUTPUT_FORMAT(elf32-littlearm)
GROUP ( $SYS/lib/libc.so.6 $SYS/usr/lib/libc_nonshared.a AS_NEEDED ( $SYS/lib/ld-linux.so.3 ) )
EOF

if [ ! -d "dropbear-$DROPBEAR_VERSION" ]; then
    wget -q -O "dropbear-$DROPBEAR_VERSION.tar.bz2" \
        "https://matt.ucc.asn.au/dropbear/releases/dropbear-$DROPBEAR_VERSION.tar.bz2"
    tar xjf "dropbear-$DROPBEAR_VERSION.tar.bz2"
fi

cd "dropbear-$DROPBEAR_VERSION"
make distclean >/dev/null 2>&1 || true

# --disable-harden and --disable-largefile are deliberate:
# glibc 2.11 armel does not provide the modern fortify/large-file symbols that
# GCC 12 + Dropbear hardening otherwise tries to link (__fdelt_chk, fcntl64).
CC=arm-linux-gnueabi-gcc \
CFLAGS="-B$SYS/usr/lib/ -B$SYS/lib/ -march=armv5te -mfloat-abi=soft -Os -fno-pie -U_FORTIFY_SOURCE" \
LDFLAGS="-B$SYS/usr/lib/ -B$SYS/lib/ -no-pie -Wl,--dynamic-linker=/lib/ld-linux.so.3 -Wl,-rpath-link,$SYS/lib -Wl,-rpath-link,$SYS/usr/lib -L$SYS/usr/lib -L$SYS/lib -static-libgcc" \
./configure \
    --host=arm-linux-gnueabi \
    --prefix=/usr \
    --sbindir=/usr/sbin \
    --disable-zlib \
    --disable-pam \
    --disable-lastlog \
    --disable-utmp \
    --disable-utmpx \
    --disable-wtmp \
    --disable-wtmpx \
    --disable-harden \
    --disable-largefile \
    --enable-bundled-libtom

make PROGRAMS="dropbear dbclient dropbearkey dropbearconvert" -j"$(nproc)"

mkdir -p "$OUT"
cp -f dropbear dbclient dropbearkey dropbearconvert "$OUT/"
arm-linux-gnueabi-strip "$OUT"/dropbear "$OUT"/dbclient "$OUT"/dropbearkey "$OUT"/dropbearconvert

cd "$OUT"
for f in dropbear dbclient dropbearkey dropbearconvert; do
    echo "--- $f ---"
    file "$f"
    arm-linux-gnueabi-readelf -l "$f" | grep interpreter || true
    arm-linux-gnueabi-readelf --version-info "$f" | grep GLIBC | sort -u | tail -20 || true
    arm-linux-gnueabi-readelf -d "$f" | grep NEEDED || true
done
