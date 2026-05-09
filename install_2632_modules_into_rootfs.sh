#!/usr/bin/env bash
# =============================================================================
# install_2632_modules_into_rootfs.sh
# Устанавливает модули Linux 2.6.32-headfix-0003 в qemu-debian-rootfs.img
# чтобы 'modprobe' работал при загрузке 2.6.32 в QEMU.
#
# ЗАПУСК: в Debian VM (Parallels) когда /media/psf/zaurus/ доступна:
#   ssh parallels@10.211.55.4
#   bash /media/psf/zaurus/install_2632_modules_into_rootfs.sh
#
# ЧТО ДЕЛАЕТ:
#   1. Монтирует qemu-debian-rootfs.img через loop device
#   2. Распаковывает built-modules/modules-2.6.32-headfix-0003-device.tar.gz
#      в /lib/modules/ внутри образа
#   3. Запускает depmod для построения modules.dep
#   4. Размонтирует
#
# ПОСЛЕ: ./run-qemu-borzoi.sh 2632 — modprobe не будет падать с "Module not found"
# =============================================================================
set -euo pipefail

PSFS="/media/psf/zaurus"
ROOTFS_IMG="$PSFS/qemu-debian-rootfs.img"
MODULES_TGZ="$PSFS/built-modules/modules-2.6.32-headfix-0003-device.tar.gz"

echo "=== install_2632_modules_into_rootfs ==="

# 1. Проверяем файлы
[[ -f "$ROOTFS_IMG"   ]] || { echo "ERROR: $ROOTFS_IMG не найден";   exit 1; }
[[ -f "$MODULES_TGZ"  ]] || { echo "ERROR: $MODULES_TGZ не найден";  exit 1; }

# 2. Находим свободный loop device
LOOP=$(sudo losetup -f)
echo "[1] Монтируем $ROOTFS_IMG как $LOOP"
sudo losetup "$LOOP" "$ROOTFS_IMG"

MNT=$(mktemp -d /tmp/rootfs-mnt-XXXX)
echo "[2] Монтируем ext2 в $MNT"
sudo mount -t ext2 "$LOOP" "$MNT"

cleanup() {
    echo "[cleanup] размонтируем..."
    sudo umount "$MNT" 2>/dev/null || true
    sudo losetup -d "$LOOP" 2>/dev/null || true
    rmdir "$MNT" 2>/dev/null || true
}
trap cleanup EXIT

# 3. Определяем kernel release из архива
KRELEASE=$(tar -tzf "$MODULES_TGZ" | grep -o 'lib/modules/[^/]*' | head -1 | cut -d/ -f3)
echo "[3] Kernel release в архиве: $KRELEASE"

# Удаляем старый вариант если был
if [[ -d "$MNT/lib/modules/$KRELEASE" ]]; then
    echo "    Удаляем старый $MNT/lib/modules/$KRELEASE"
    sudo rm -rf "$MNT/lib/modules/$KRELEASE"
fi

# 4. Распаковываем
echo "[4] Распаковываем модули в $MNT/"
sudo tar -xzf "$MODULES_TGZ" -C "$MNT" --no-same-owner
echo "    Готово: $(ls "$MNT/lib/modules/")"

# 5. depmod
echo "[5] Запускаем depmod $KRELEASE"
# depmod нужен ARM cross-depmod или qemu-user-static для chroot
if command -v qemu-arm-static &>/dev/null && [[ -f "$MNT/sbin/depmod" ]]; then
    sudo cp "$(command -v qemu-arm-static)" "$MNT/usr/bin/qemu-arm-static" 2>/dev/null || true
    sudo chroot "$MNT" /sbin/depmod "$KRELEASE" 2>&1 || \
        echo "    WARNING: depmod через chroot не сработал (попробуй после boot 2.6.32: depmod -a)"
else
    echo "    WARNING: qemu-arm-static не найден — depmod пропускаем"
    echo "    После первого boot 2.6.32: depmod -a"
fi

echo ""
echo "=== ГОТОВО ==="
echo "Модули установлены: $MNT/lib/modules/$KRELEASE/"
echo "Теперь: ./run-qemu-borzoi.sh 2632"
echo "После login: modprobe <module> должен работать"
