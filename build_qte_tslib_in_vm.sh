#!/bin/sh
# Rebuild Qt/Embedded 2.3.10 libqte with the tslib mouse backend enabled.
#
# Run from macOS project root. The Debian VM must be reachable at
# parallels@10.211.55.4. If a Zaurus is reachable over Wi-Fi, the script copies
# its matching armel libts.so for link-time DT_NEEDED.

set -eu

VM_HOST="${VM_HOST:-parallels@10.211.55.4}"
Z_HOST="${Z_HOST:-root@192.168.4.191}"
Z_PASS="${Z_PASS:-zaurus}"
Z_SSH_OPTS="${Z_SSH_OPTS:--o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=12 -o KexAlgorithms=+diffie-hellman-group1-sha1 -o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa}"

mkdir -p codex-builds/qte-tslib/lib

echo "Copying libts from Zaurus, if reachable..."
if command -v sshpass >/dev/null 2>&1; then
    sshpass -p "$Z_PASS" scp $Z_SSH_OPTS \
        "$Z_HOST:/usr/lib/libts-0.0.so.0.1.1" \
        codex-builds/qte-tslib/lib/libts-0.0.so.0.1.1 2>/dev/null || true
    sshpass -p "$Z_PASS" scp $Z_SSH_OPTS \
        "$Z_HOST:/usr/lib/libasound.so.2.0.0" \
        codex-builds/qte-tslib/lib/libasound.so.2.0.0 2>/dev/null || true
fi

if [ -f codex-builds/qte-tslib/lib/libts-0.0.so.0.1.1 ]; then
    ln -sf libts-0.0.so.0.1.1 codex-builds/qte-tslib/lib/libts.so
    ln -sf libts-0.0.so.0.1.1 codex-builds/qte-tslib/lib/libts.so.0
fi
if [ -f codex-builds/qte-tslib/lib/libasound.so.2.0.0 ]; then
    ln -sf libasound.so.2.0.0 codex-builds/qte-tslib/lib/libasound.so
    ln -sf libasound.so.2.0.0 codex-builds/qte-tslib/lib/libasound.so.2
fi

ssh "$VM_HOST" 'bash -s' <<'EOF'
set -euo pipefail

ROOT=/media/psf/zaurus
QTE=$ROOT/opie-build/qte-opie
OUT=$ROOT/codex-builds/qte-tslib
LIB=$OUT/lib
LOG=$OUT/build-libqte-tslib.log

mkdir -p "$OUT"

if [ ! -f "$LIB/libts.so" ] || [ ! -f "$LIB/libasound.so" ]; then
    echo "FAIL: $LIB/libts.so or $LIB/libasound.so is missing. Boot Zaurus Wi-Fi first or copy runtime libs there." >&2
    exit 1
fi

cd "$QTE"
export QTDIR="$QTE"
export QPEDIR="$QTE"
export QEMU_LD_PREFIX="$ROOT/opie-stage"

cp -p lib/libqte.so.2.3.10 "$OUT/libqte.so.2.3.10.before-tslib"
if [ ! -f "$OUT/src.Makefile.snapshot" ]; then
    cp -p src/Makefile "$OUT/src.Makefile.snapshot"
fi

# Provide the old armel runtime as link-time libraries.  The modern Debian 12
# cross compiler is acceptable for this one object, but the final shared
# library must not record GLIBC_2.28+/CXXABI_1.3.9 dependencies.
ln -sf "$ROOT/opie-stage/usr/lib/libstdc++.so.6.0.13" "$LIB/libstdc++.so.6"
ln -sf "$ROOT/opie-stage/usr/lib/libstdc++.so.6.0.13" "$LIB/libstdc++.so"
ln -sf "$ROOT/opie-stage/lib/libm.so.6" "$LIB/libm.so.6"
ln -sf "$ROOT/opie-stage/lib/libgcc_s.so.1" "$LIB/libgcc_s.so.1"
ln -sf "$ROOT/opie-stage/lib/libc.so.6" "$LIB/libc.so.6"

python3 - <<'PY'
from pathlib import Path
import re
p = Path("src/Makefile")
s = p.read_text()
def line(name, value):
    global s
    s = re.sub(rf"^{re.escape(name)}\s*=.*$", f"{name} = {value}", s, flags=re.M)

line("QT_LIBS_OPT", "-L/media/psf/zaurus/codex-builds/qte-tslib/lib -Wl,-rpath-link,/media/psf/zaurus/codex-builds/qte-tslib/lib -Wl,--no-as-needed -lts -lasound -l:libstdc++.so.6 -l:libm.so.6 -l:libgcc_s.so.1 -l:libc.so.6")
line("SYSCONF_CXX", "arm-linux-gnueabi-g++")
line("SYSCONF_CC", "arm-linux-gnueabi-gcc")
line("SYSCONF_LINK", "arm-linux-gnueabi-gcc")
line("SYSCONF_LINK_SHLIB", "arm-linux-gnueabi-gcc")
line("SYSCONF_AR", "arm-linux-gnueabi-ar cqs")
line("SYSCONF_LFLAGS", "-nodefaultlibs")
s = re.sub(r"^SYSCONF_CXXFLAGS_QT\s*=.*$",
           "SYSCONF_CXXFLAGS_QT = -I$(QTDIR)/include -I/media/psf/zaurus/tools/tslib-compat",
           s, flags=re.M)
s = re.sub(r"^SYSCONF_CXXFLAGS\s*=\s*(.*)$",
           lambda m: "SYSCONF_CXXFLAGS = " + (
               ((m.group(1) if "-DQT_QWS_TSLIB" in m.group(1)
                 else m.group(1).replace("-DQWS", "-DQWS -DQT_QWS_TSLIB", 1))
                + ("" if "-fno-sized-deallocation" in m.group(1) else " -fno-sized-deallocation"))
           ),
           s, flags=re.M)
s = s.replace("mv $(SYSCONF_LINK_TARGET_SHARED) $(DESTDIR);", "mv $(SYSCONF_LINK_TARGET_SHARED) $(DESTDIR) &&")
p.write_text(s)
PY

# Recompile the objects whose preprocessor paths select the mouse backend and
# the Zaurus evdev keyboard mapping.
rm -f src/kernel/qwsmouse_qws.o
rm -f src/kernel/qkeyboard_qws.o
rm -f lib/libqte.so lib/libqte.so.2 lib/libqte.so.2.3 lib/libqte.so.2.3.10

echo "Building libqte with QT_QWS_TSLIB and Zaurus evdev keyboard..." | tee "$LOG"
make -C src all >>"$LOG" 2>&1

cp -p lib/libqte.so.2.3.10 "$OUT/libqte.so.2.3.10.tslib"
arm-linux-gnueabi-readelf -d "$OUT/libqte.so.2.3.10.tslib" > "$OUT/libqte.so.2.3.10.tslib.dynamic.txt"
arm-linux-gnueabi-nm -D "$OUT/libqte.so.2.3.10.tslib" | grep ' ts_' > "$OUT/libqte.so.2.3.10.tslib.symbols.txt" || true
if ! grep -q 'Shared library: \[libts' "$OUT/libqte.so.2.3.10.tslib.dynamic.txt"; then
    echo "FAIL: rebuilt libqte is not linked against tslib" >&2
    exit 1
fi
file "$OUT/libqte.so.2.3.10.tslib" | tee -a "$LOG"
echo "OK: $OUT/libqte.so.2.3.10.tslib"
EOF

echo "Built artifacts:"
ls -lh codex-builds/qte-tslib/libqte.so.2.3.10.tslib codex-builds/qte-tslib/lib/libts-0.0.so.0.1.1 codex-builds/qte-tslib/lib/libasound.so.2.0.0
