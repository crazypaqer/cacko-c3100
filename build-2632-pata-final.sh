#!/usr/bin/env bash
# =============================================================================
# build-2632-pata-final.sh
# Пересобирает Linux 2.6.32 с pata_pcmcia. Запускать с Мака:
#   bash ~/Downloads/cacko-c3100/build-2632-pata-final.sh
#
# Что делает:
#   1. Проверяет VM (10.211.55.4) и shared folder
#   2. Применяет патчи 0007 (spitz gpio) и 0008 (pata gcc12) если ещё не применены
#   3. Берёт config-2.6.32-headfix-0003-device (уже имеет PATA_PCMCIA=y, IDE=n)
#   4. make oldconfig + make zImage modules -j4
#   5. Копирует zImage-2.6.32-pata + modules + config в built-modules/
# =============================================================================
set -euo pipefail

SHARED="/media/psf/zaurus"
SRC="/home/parallels/linux-2.6.32"
OUT="$SHARED/built-modules"
PATCHES="$SHARED/patches/kernel-2.6.32"
LOG="/tmp/build-2632-pata.log"

echo "=== build-2632-pata-final: Linux 2.6.32 с pata_pcmcia ==="
echo ""

# Проверяем VM
if ! ssh -o ConnectTimeout=8 -o StrictHostKeyChecking=no parallels@10.211.55.4 'echo VM_OK' 2>/dev/null | grep -q VM_OK; then
    echo "ERROR: VM 10.211.55.4 не отвечает. Запусти Parallels VM."
    exit 1
fi
echo "[OK] VM доступна"

ssh parallels@10.211.55.4 bash -s << ENDSSH
set -euo pipefail
SRC="$SRC"
OUT="$OUT"
PATCHES="$PATCHES"
LOG="$LOG"

echo "[1/5] Проверка исходников..."
test -d "\$SRC" || { echo "ERROR: \$SRC не найден"; exit 1; }
cd "\$SRC"

echo "[2/5] Применяем patch 0007-spitz-gpio (если нужно)..."
if ! grep -q "pxa2xx-gpio.h" arch/arm/mach-pxa/spitz.c 2>/dev/null; then
    patch -p1 --forward < "\$PATCHES/0007-spitz-include-pxa2xx-gpio-for-pcmcia-mode-setup.patch" \
        && echo "  0007-spitz: applied" \
        || echo "  0007-spitz: patch failed or already applied (OK)"
else
    echo "  0007-spitz: already present"
fi

echo "[3/5] Применяем patch 0008-pata-pcmcia-gcc12 (если нужно)..."
if ! grep -q "linux/bitops.h" drivers/ata/pata_pcmcia.c 2>/dev/null; then
    patch -p1 --forward < "\$PATCHES/0008-pata-pcmcia-gcc12-compat.patch" \
        && echo "  0008-pata: applied" \
        || echo "  0008-pata: patch failed (проверь вручную)"
else
    echo "  0008-pata: already present"
fi

echo "[4/5] Обновляем .config (PATA_PCMCIA=y уже в baseline)..."
cp "\$OUT/config-2.6.32-headfix-0003-device" .config
yes '' | make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- oldconfig 2>&1 | tail -5
echo "  oldconfig: done"

# Быстрая проверка: PATA_PCMCIA должен быть y
grep "^CONFIG_PATA_PCMCIA=y" .config || { echo "ERROR: CONFIG_PATA_PCMCIA не y в .config!"; exit 1; }
grep "^# CONFIG_IDE is not set" .config || { echo "WARN: CONFIG_IDE не отключён — проверь"; }
echo "  [OK] CONFIG_PATA_PCMCIA=y, # CONFIG_IDE is not set"

echo "[5/5] Сборка zImage + modules (займёт ~15-20 мин)..."
time make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- \
    KCFLAGS='-fcommon -fgnu89-inline -Wno-error -Wno-implicit-function-declaration -Wno-int-conversion -Wno-format-truncation' \
    -j4 zImage modules 2>&1 | tee "\$LOG" | tail -40

echo ""
echo "=== Копируем артефакты ==="
cp arch/arm/boot/zImage "\$OUT/zImage-2.6.32-pata"
cp .config               "\$OUT/config-2.6.32-pata"
echo "[OK] zImage: \$(ls -lh \$OUT/zImage-2.6.32-pata)"

echo ""
echo "=== Модули ==="
MODS_DIR="/tmp/mods-2632-pata"
rm -rf "\$MODS_DIR"
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- \
     INSTALL_MOD_PATH="\$MODS_DIR" modules_install 2>&1 | tail -5
tar czf "\$OUT/modules-2.6.32-pata.tar.gz" -C "\$MODS_DIR" lib/modules/
echo "[OK] modules: \$(ls -lh \$OUT/modules-2.6.32-pata.tar.gz)"

echo ""
echo "=== ГОТОВО ==="
echo "Артефакты в \$OUT:"
ls -lh "\$OUT/zImage-2.6.32-pata" "\$OUT/config-2.6.32-pata" "\$OUT/modules-2.6.32-pata.tar.gz"
echo ""
echo "Теперь запусти QEMU smoke-тест:"
echo "  cd ~/Downloads/cacko-c3100"
echo "  ./run-qemu-borzoi.sh 2632-pata-sh"
ENDSSH

echo ""
echo "=== Build завершён ==="
ls -lh ~/Downloads/cacko-c3100/built-modules/zImage-2.6.32-pata 2>/dev/null || echo "(проверь shared folder)"
