#!/usr/bin/env bash
# =============================================================================
# build-2632-sharp-param-in-vm.sh
#
# Применяет патч 0010 (маппинг zero-page на 0xef080000 для QPe),
# собирает zImage-2.6.32-sharp-param в Parallels VM и копирует на Mac.
#
# ИСПОЛЬЗОВАНИЕ (на Mac):
#   bash build-2632-sharp-param-in-vm.sh
#
# ТРЕБОВАНИЯ:
#   - Parallels VM "Debian GNU Linux 12.6 ARM64" запущена
#   - /media/psf/zaurus/ смонтирован (shared folder с ~/Downloads/cacko-c3100/)
#   - Исходники в /home/parallels/linux-2.6.32/ (уже с патчами 0001–0009)
# =============================================================================
set -euo pipefail

VM="Debian GNU Linux 12.6 ARM64"
CROSS="arm-linux-gnueabi-"
JOBS=$(( $(prlctl exec "$VM" "nproc" 2>/dev/null | tr -d '[:space:]') * 2 ))
[[ "$JOBS" -gt 0 ]] || JOBS=4

echo "=== [1/5] Проверяем VM ==="
prlctl list -a | grep "$VM"
echo "Jobs: $JOBS"

echo ""
echo "=== [2/5] Копируем новый файл + проверяем patches ==="
prlctl exec "$VM" "bash -s" <<'VMEOF'
set -e
SRC=/home/parallels/linux-2.6.32
PATCH=/media/psf/zaurus/patches/kernel-2.6.32/0010-sharp-param-vaddr-map.patch

echo "Checking patch file..."
ls -lh "$PATCH"

echo "Checking existing patch state (0009 should be applied)..."
grep -c "sharp-apm-shim" "$SRC/drivers/char/apm-emulation.c" && echo "0009 APM shim: present"

echo "Checking if 0010 already applied..."
if [ -f "$SRC/arch/arm/mach-pxa/spitz_sharp_compat.c" ]; then
  echo "0010 already applied, skipping"
  echo "ALREADY_APPLIED"
else
  echo "0010 not yet applied"
fi
VMEOF

echo ""
echo "=== [3/5] Применяем патч 0010 ==="
prlctl exec "$VM" "bash -s" <<'VMEOF'
set -e
SRC=/home/parallels/linux-2.6.32
PATCH=/media/psf/zaurus/patches/kernel-2.6.32/0010-sharp-param-vaddr-map.patch

if [ -f "$SRC/arch/arm/mach-pxa/spitz_sharp_compat.c" ]; then
  echo "Already applied, skipping"
  exit 0
fi

cd "$SRC"
# Extract the new .c file from the patch
python3 - <<'PYEOF'
import re, sys

patch = open("/media/psf/zaurus/patches/kernel-2.6.32/0010-sharp-param-vaddr-map.patch").read()

# Extract spitz_sharp_compat.c content
m = re.search(r'\+\+\+ b/arch/arm/mach-pxa/spitz_sharp_compat\.c\n@@ -0,0 \+1,\d+ @@\n(.*?)\n--- a/', patch, re.DOTALL)
if not m:
    print("ERROR: could not find spitz_sharp_compat.c in patch", file=sys.stderr)
    sys.exit(1)

content = m.group(1)
# Strip leading '+' from each line
lines = []
for line in content.split('\n'):
    if line.startswith('+'):
        lines.append(line[1:])
    else:
        lines.append(line)

out = '\n'.join(lines)
with open("/home/parallels/linux-2.6.32/arch/arm/mach-pxa/spitz_sharp_compat.c", "w") as f:
    f.write(out)
print("Written spitz_sharp_compat.c OK")
PYEOF

# Apply Makefile change
MAKEFILE="$SRC/arch/arm/mach-pxa/Makefile"
if ! grep -q "spitz_sharp_compat" "$MAKEFILE"; then
  echo "Patching Makefile..."
  # Add after the borzoi spitz.o line
  sed -i '/obj-\$(CONFIG_MACH_BORZOI).*spitz\.o/a obj-$(CONFIG_MACH_BORZOI)\t+= spitz_sharp_compat.o' "$MAKEFILE"
  echo "Makefile patched:"
  grep -n "sharp_compat\|BORZOI" "$MAKEFILE"
else
  echo "Makefile already has spitz_sharp_compat"
fi

echo "Files ready"
ls -lh "$SRC/arch/arm/mach-pxa/spitz_sharp_compat.c"
VMEOF

echo ""
echo "=== [4/5] Сборка ядра ==="
prlctl exec "$VM" "bash -s" <<VMEOF
set -e
cd /home/parallels/linux-2.6.32

# Use the config from previous build (0009 already applied)
echo "Using existing .config:"
grep -E "CONFIG_MACH_BORZOI|CONFIG_MACH_SPITZ|CONFIG_PAGE_OFFSET" .config | head -5

echo ""
echo "Building zImage (incremental)..."
make ARCH=arm CROSS_COMPILE=${CROSS} -j${JOBS} zImage 2>&1 | tail -30

echo ""
echo "Result:"
ls -lh arch/arm/boot/zImage

echo ""
echo "Copying to shared folder..."
cp arch/arm/boot/zImage /media/psf/zaurus/built-modules/zImage-2.6.32-sharp-param
echo "Done: /media/psf/zaurus/built-modules/zImage-2.6.32-sharp-param"
VMEOF

echo ""
echo "=== [5/5] Проверяем артефакт ==="
ls -lh ~/Downloads/cacko-c3100/built-modules/zImage-2.6.32-sharp-param

echo ""
echo "======================================"
echo "ГОТОВО: built-modules/zImage-2.6.32-sharp-param"
echo ""
echo "Запуск QEMU с новым ядром:"
echo "  cd ~/Downloads/cacko-c3100"
echo "  ./run-qemu-borzoi.sh qpe"
echo ""
echo "Или вручную:"
echo "  ./qemu-build/qemu-9.1.3/build/qemu-system-arm \\"
echo "    -M borzoi -m 64 \\"
echo "    -kernel built-modules/zImage-2.6.32-sharp-param \\"
echo "    -drive if=ide,file=qemu-debian-rootfs.img,format=raw \\"
echo '    -append "console=ttyS0,115200 root=/dev/sda rootfstype=ext2 rw rootwait init=/sbin/init loglevel=4" \'
echo "    -display sdl -serial stdio"
echo "======================================"
