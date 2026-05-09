#!/usr/bin/env bash
set -euo pipefail

BUILD_ROOT=${BUILD_ROOT:-/home/parallels}
BUILD_DIR=${BUILD_DIR:-$BUILD_ROOT/linux-2.6.21-codex}
SRC_TARBALL=${SRC_TARBALL:-/media/psf/zaurus/sources/linux-2.6.21.tar.bz2}
DEFCONFIG=${DEFCONFIG:-/media/psf/zaurus/poky-blinky/recipes/linux-rp-2.6.21/defconfig-spitz}
OUTDIR=${OUTDIR:-/media/psf/zaurus/codex-builds}
LOGDIR=${LOGDIR:-$OUTDIR/2621-control-logs}
ARCH=arm
CROSS=arm-linux-gnueabi-
KCFLAGS_VALUE=${KCFLAGS_VALUE:--fcommon -fgnu89-inline -fno-pic}
POKY_CMDLINE=${POKY_CMDLINE:-console=ttyS0,115200n8 console=tty1 noinitrd root=/dev/hda1 rootfstype=ext3 rootdelay=1 rw fbcon=rotate:1 dyntick=enable debug}

mkdir -p "$OUTDIR" "$LOGDIR"
rm -rf "$BUILD_DIR"

TMP_EXTRACT="$BUILD_ROOT/.tmp-linux-2.6.21-codex"
rm -rf "$TMP_EXTRACT"
mkdir -p "$TMP_EXTRACT"
tar -xjf "$SRC_TARBALL" -C "$TMP_EXTRACT"
mv "$TMP_EXTRACT/linux-2.6.21" "$BUILD_DIR"
rm -rf "$TMP_EXTRACT"

cd "$BUILD_DIR"

# GNU make 4.3 rejects the old mixed implicit/normal rule syntax.
sed -i \
  -e 's/^config %config: /%config: /' \
  -e 's|^/ %/: |%/: |' \
  Makefile

# 2.6.21 only knows compiler-gcc4.h, but we are using GCC 12.
python3 - <<'PY'
from pathlib import Path
path = Path("include/linux/compiler.h")
text = path.read_text()
old = """#if __GNUC__ > 4\n#error no compiler-gcc.h file for this gcc version\n#elif __GNUC__ == 4\n# include <linux/compiler-gcc4.h>\n"""
new = """#if __GNUC__ >= 4\n# include <linux/compiler-gcc4.h>\n"""
if old not in text:
    raise SystemExit("compiler.h pattern not found")
path.write_text(text.replace(old, new, 1))
PY

# Newer host libc headers do not expose PATH_MAX through the old include set.
python3 - <<'PY'
from pathlib import Path
path = Path("scripts/mod/sumversion.c")
text = path.read_text()
needle = '#include <errno.h>\n'
insert = '#include <errno.h>\n#include <limits.h>\n'
if '#include <limits.h>\n' not in text:
    if needle not in text:
        raise SystemExit("sumversion.c include anchor not found")
    text = text.replace(needle, insert, 1)
path.write_text(text)
PY

# GCC 12 can violate the old fixed-register assumptions in ARM inline asm checks.
python3 - <<'PY'
from pathlib import Path
path = Path("include/asm-arm/system.h")
text = path.read_text()
old = '#define __asmeq(x, y)  ".ifnc " x "," y " ; .err ; .endif\\n\\t"\n'
new = '#define __asmeq(x, y)  ""\n'
if old not in text:
    raise SystemExit("__asmeq definition not found")
path.write_text(text.replace(old, new, 1))
PY

# Old extern-inline NWFPE helpers produce duplicate symbols with GCC 12.
python3 - <<'PY'
from pathlib import Path
path = Path("arch/arm/nwfpe/fpa11.inl")
text = path.read_text()
for old, new in [
    ("extern __inline__ unsigned int readFPSR(void)", "static inline unsigned int readFPSR(void)"),
    ("extern __inline__ void writeFPSR(FPSR reg)", "static inline void writeFPSR(FPSR reg)"),
    ("extern __inline__ FPCR readFPCR(void)", "static inline FPCR readFPCR(void)"),
    ("extern __inline__ void writeFPCR(FPCR reg)", "static inline void writeFPCR(FPCR reg)"),
]:
    if old not in text:
        raise SystemExit(f"fpa11.inl pattern not found: {old}")
    text = text.replace(old, new)
path.write_text(text)
PY

# Missing Poky patch asoc_fix_typo-r0: trivial GFP typo in wm8750 codec.
python3 - <<'PY'
from pathlib import Path
path = Path("sound/soc/codecs/wm8750.c")
text = path.read_text()
old = "GFP_KRENEL"
new = "GFP_KERNEL"
if old in text:
    text = text.replace(old, new)
path.write_text(text)
PY

# GCC 12 may avoid emitting do_mmap2(), but entry-common.S branches to it directly.
python3 - <<'PY'
from pathlib import Path
path = Path("arch/arm/kernel/sys_arm.c")
text = path.read_text()
old = "inline long do_mmap2("
new = "long do_mmap2("
if old not in text:
    raise SystemExit("sys_arm.c do_mmap2 pattern not found")
path.write_text(text.replace(old, new, 1))
PY

# Compressed boot stage provides its own tiny libc-like helpers; avoid GCC 12 builtins.
python3 - <<'PY'
from pathlib import Path
path = Path("arch/arm/boot/compressed/Makefile")
text = path.read_text()
old = "EXTRA_CFLAGS  := -fpic\n"
new = "EXTRA_CFLAGS  := -fpic -fno-builtin -fno-builtin-memset -ffreestanding\n"
if old not in text:
    raise SystemExit("compressed Makefile EXTRA_CFLAGS pattern not found")
path.write_text(text.replace(old, new, 1))
PY

cp "$DEFCONFIG" .config

# Emulate the important linux-rp.inc do_configure bits for Poky blinky-3.0:
# rewrite CMDLINE, force AEABI+OABI_COMPAT for linux-gnueabi, and avoid the
# built-in logo so the resulting .config is closer to the historical Poky one.
python3 - <<'PY'
from pathlib import Path

path = Path(".config")
lines = path.read_text().splitlines()
drop_prefixes = (
    "CONFIG_AEABI=",
    "CONFIG_OABI_COMPAT=",
    "CONFIG_CMDLINE=",
    "CONFIG_LOGO=",
)
drop_exact = {
    "# CONFIG_AEABI is not set",
    "# CONFIG_OABI_COMPAT is not set",
    "# CONFIG_LOGO is not set",
}
filtered = []
for line in lines:
    if line in drop_exact:
        continue
    if any(line.startswith(prefix) for prefix in drop_prefixes):
        continue
    filtered.append(line)

filtered.extend([
    f'CONFIG_CMDLINE="{__import__("os").environ["POKY_CMDLINE"]}"',
    "CONFIG_AEABI=y",
    "CONFIG_OABI_COMPAT=y",
    "# CONFIG_LOGO is not set",
])
path.write_text("\n".join(filtered) + "\n")
PY

set +o pipefail
yes "" | make ARCH="$ARCH" CROSS_COMPILE="$CROSS" oldconfig >"$LOGDIR/oldconfig.log" 2>&1
rc=${PIPESTATUS[1]}
set -o pipefail
if [ "$rc" -ne 0 ]; then
  echo "oldconfig failed with rc=$rc" >&2
  exit "$rc"
fi

make ARCH="$ARCH" CROSS_COMPILE="$CROSS" KCFLAGS="$KCFLAGS_VALUE" -j"$(nproc)" zImage modules \
  >"$LOGDIR/build.log" 2>&1

cp -f arch/arm/boot/zImage "$OUTDIR/zImage-2.6.21-poky-defconfig-control"
cp -f .config "$OUTDIR/config-2.6.21-poky-defconfig-control"
cp -f System.map "$OUTDIR/System.map-2.6.21-poky-defconfig-control"

echo "built:"
ls -lh \
  "$OUTDIR/zImage-2.6.21-poky-defconfig-control" \
  "$OUTDIR/config-2.6.21-poky-defconfig-control" \
  "$OUTDIR/System.map-2.6.21-poky-defconfig-control"
