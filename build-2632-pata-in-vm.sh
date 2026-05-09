#!/usr/bin/env bash
# =============================================================================
# build-2632-pata-in-vm.sh
# Пересобирает Linux 2.6.32 с pata_pcmcia вместо ide-cs для QEMU/реального HW.
#
# ЗАПУСК: на Mac, в ~/Downloads/cacko-c3100/
#   ./build-2632-pata-in-vm.sh
#
# Или руками в VM:
#   ssh parallels@10.211.55.4
#   bash /media/psf/zaurus/build-2632-pata-in-vm.sh --local
#
# РЕЗУЛЬТАТ:
#   built-modules/zImage-2.6.32-pata (через shared folder /media/psf/zaurus/)
#   built-modules/modules-2.6.32-pata.tar.gz
#   built-modules/config-2.6.32-pata
# =============================================================================
set -euo pipefail

LOCAL=0
[[ "${1:-}" == "--local" ]] && LOCAL=1

VM_CMD() {
    if [[ $LOCAL -eq 1 ]]; then
        bash -c "$1"
    else
        ssh parallels@10.211.55.4 "$1"
    fi
}

VM_SHARED="/media/psf/zaurus"
MAC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "=== build-2632-pata: Linux 2.6.32 with pata_pcmcia ==="
echo ""

# 1. Проверка что VM отвечает (только с Mac)
if [[ $LOCAL -eq 0 ]]; then
    if ! ssh -q -o ConnectTimeout=5 parallels@10.211.55.4 'echo VM_OK' 2>/dev/null | grep -q VM_OK; then
        echo "ERROR: VM не отвечает (10.211.55.4)"
        echo "Запусти VM в Parallels и повтори"
        exit 1
    fi
    echo "[OK] VM доступна"
fi

# 2. Проверка исходников
VM_CMD "test -d /home/parallels/linux-2.6.32 || { echo 'ERROR: /home/parallels/linux-2.6.32 not found'; exit 1; }"
echo "[OK] Исходники linux-2.6.32 есть"

# 3. Применяем config-патч 0007 (IDE → pata_pcmcia)
VM_CMD "
cd /home/parallels/linux-2.6.32

# Копируем текущий production config как базу
if [ -f ${VM_SHARED}/built-modules/config-2.6.32-headfix-0003-device ]; then
    cp ${VM_SHARED}/built-modules/config-2.6.32-headfix-0003-device .config
    echo '[OK] .config из production baseline'
else
    echo '[WARN] baseline config не найден, используем текущий .config'
fi

# Применяем config-switch
sh ${VM_SHARED}/patches/kernel-2.6.32/0007-config-ide-to-pata-pcmcia.sh .config

# Принимаем новые опции (yes '' = default N для неизвестных)
yes '' | make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- oldconfig 2>&1 | tail -20
echo '[OK] oldconfig done'
"

# 4. Сборка zImage + modules
echo ""
echo "=== Сборка (займёт ~15-20 мин в VM) ==="
VM_CMD "
cd /home/parallels/linux-2.6.32
time make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- \
     KCFLAGS='-fcommon -fgnu89-inline -Wno-error -Wno-implicit-function-declaration -Wno-int-conversion -Wno-format-truncation' \
     -j4 zImage modules 2>&1 | tee /tmp/build-2632-pata.log | tail -30
"

# 5. Копируем артефакты в shared folder → Mac
VM_CMD "
KVER=\$(cat /home/parallels/linux-2.6.32/include/config/kernel.release 2>/dev/null || echo '2.6.32')
echo 'Kernel release: '\$KVER

cp /home/parallels/linux-2.6.32/arch/arm/boot/zImage \
   ${VM_SHARED}/built-modules/zImage-2.6.32-pata
cp /home/parallels/linux-2.6.32/.config \
   ${VM_SHARED}/built-modules/config-2.6.32-pata
echo '[OK] zImage copied'

make -C /home/parallels/linux-2.6.32 \
     ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- \
     INSTALL_MOD_PATH=/tmp/mods-2632-pata \
     modules_install 2>&1 | tail -5

tar czf ${VM_SHARED}/built-modules/modules-2.6.32-pata.tar.gz \
    -C /tmp/mods-2632-pata lib/modules/
echo '[OK] modules archived'
"

echo ""
echo "=== ГОТОВО ==="
echo "Артефакты:"
ls -lh "$MAC_DIR/built-modules/zImage-2.6.32-pata" 2>/dev/null || echo "  (ещё не скопировались — подожди)"
ls -lh "$MAC_DIR/built-modules/modules-2.6.32-pata.tar.gz" 2>/dev/null || echo "  (ещё не скопировались)"
echo ""
echo "Тест в QEMU:"
echo "  ./run-qemu-borzoi.sh 2632-pata"
echo ""
echo "Root device: /dev/sda (pata_pcmcia + libata → sd_mod)"
