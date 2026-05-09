#!/bin/bash
# ==========================================================
# write-sd-zaurus.sh — подготовка SD карты для SL-C3100
# Запускать: sudo bash ~/Downloads/cacko-c3100/write-sd-zaurus.sh
# ==========================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
BOOT_DIR="$SCRIPT_DIR/sd-test-boot"
DEBIAN_TGZ="$SCRIPT_DIR/debian-armel-squeeze-borzoi-configured.tar.gz"

RED='\033[0;31m'; YEL='\033[1;33m'; GRN='\033[0;32m'; CYN='\033[0;36m'; NC='\033[0m'
ok()   { echo -e "${GRN}  ✓ $*${NC}"; }
warn() { echo -e "${YEL}  ⚠ $*${NC}"; }
die()  { echo -e "${RED}  ✗ $*${NC}"; exit 1; }
hdr()  { echo -e "\n${CYN}=== $* ===${NC}"; }

# ── проверка прав ──────────────────────────────────────────
if [ "$(id -u)" -ne 0 ]; then
    die "Запусти с sudo: sudo bash $0"
fi

echo -e "${CYN}"
echo "  ╔═══════════════════════════════════════════════════╗"
echo "  ║  Zaurus SL-C3100 SD card prep                    ║"
echo "  ║  Boot: FAT32 64 MB  |  Rootfs: ext2 остаток      ║"
echo "  ╚═══════════════════════════════════════════════════╝"
echo -e "${NC}"

# ── проверка исходных файлов ───────────────────────────────
hdr "Проверка исходных файлов"
for f in "$BOOT_DIR/zImage" "$BOOT_DIR/initramfs.cpio.gz" "$BOOT_DIR/boot.cfg"; do
    [ -f "$f" ] && ok "$f" || die "Не найден: $f"
done
[ -f "$DEBIAN_TGZ" ] && ok "$DEBIAN_TGZ ($(du -sh "$DEBIAN_TGZ" | cut -f1))" || die "Не найден: $DEBIAN_TGZ"

# ── проверка mke2fs ────────────────────────────────────────
hdr "Поиск mke2fs (e2fsprogs)"
MKE2FS=""
for p in /opt/homebrew/opt/e2fsprogs/sbin /usr/local/opt/e2fsprogs/sbin \
          /opt/homebrew/sbin /usr/local/sbin /usr/sbin /usr/bin; do
    if [ -x "$p/mke2fs" ]; then MKE2FS="$p/mke2fs"; break; fi
done
if [ -z "$MKE2FS" ]; then
    warn "mke2fs не найден. Устанавливаю через brew..."
    if command -v brew &>/dev/null; then
        sudo -u "$(stat -f '%Su' /dev/console)" brew install e2fsprogs
        for p in /opt/homebrew/opt/e2fsprogs/sbin /usr/local/opt/e2fsprogs/sbin; do
            [ -x "$p/mke2fs" ] && MKE2FS="$p/mke2fs" && break
        done
    fi
    [ -z "$MKE2FS" ] && die "mke2fs не найден. Установи: brew install e2fsprogs"
fi
ok "mke2fs: $MKE2FS"

# ── выбор ext2 mount-стратегии ─────────────────────────────
hdr "Выбор метода монтирования ext2"
EXT2_METHOD=""
if command -v fuse-ext2 &>/dev/null;       then EXT2_METHOD="fuse-ext2"; ok "fuse-ext2 найден"
elif command -v ext4fuse &>/dev/null;      then EXT2_METHOD="ext4fuse";  ok "ext4fuse найден"
elif command -v docker   &>/dev/null && docker info &>/dev/null 2>&1; then
    EXT2_METHOD="docker"; ok "Docker найден (будет использован как fallback)"
else
    warn "Нет ни fuse-ext2, ни ext4fuse, ни Docker."
    warn "Установи один из:"
    warn "  brew install --cask macfuse && brew install fuse-ext2"
    warn "  или: brew install ext4fuse"
    warn "  или запусти Docker Desktop"
    echo ""
    read -r -p "Продолжить всё равно? (партиция будет создана, rootfs придётся писать вручную) [y/N]: " ANS
    [[ "${ANS,,}" == "y" ]] || exit 0
    EXT2_METHOD="manual"
fi

# ── diskutil list + выбор диска ───────────────────────────
hdr "Список дисков"
diskutil list
echo ""
echo -e "${YEL}Найди свою SD карту в списке выше.${NC}"
read -r -p "Введи идентификатор диска (например disk2): " DISK
DISK="${DISK// /}"
[[ "$DISK" =~ ^disk[0-9]+$ ]] || die "Некорректный идентификатор: '$DISK'"
DISK_DEV="/dev/$DISK"
[ -b "$DISK_DEV" ] || die "Блочное устройство $DISK_DEV не найдено"

# ── показ инфо о диске ─────────────────────────────────────
hdr "Информация о $DISK_DEV"
diskutil info "$DISK_DEV"
echo ""
echo -e "${YEL}Убедись, что это SD карта нужного размера.${NC}"
read -r -p "Это правильный диск? (yes/no): " CONFIRM
[[ "${CONFIRM,,}" == "yes" ]] || { echo "Отменено."; exit 0; }

echo ""
echo -e "${RED}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo -e "  ВСЕ ДАННЫЕ на $DISK_DEV БУДУТ УНИЧТОЖЕНЫ БЕЗВОЗВРАТНО"
echo -e "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
read -r -p "Напечатай ERASE для подтверждения: " FINAL
[[ "$FINAL" == "ERASE" ]] || { echo "Отменено."; exit 0; }

PART1_DEV="/dev/${DISK}s1"
PART2_DEV="/dev/${DISK}s2"

# ── шаг 1: размонтирование ────────────────────────────────
hdr "Шаг 1/6: Размонтирование $DISK_DEV"
diskutil unmountDisk force "$DISK_DEV" || true
ok "Размонтирован"

# ── шаг 2: разметка ───────────────────────────────────────
hdr "Шаг 2/6: Разметка MBR (FAT32 64MB + FAT32 placeholder для ext2)"
# Создаём 2 раздела; второй потом перепишем mke2fs
diskutil partitionDisk "$DISK_DEV" MBR \
    "MS-DOS FAT32" KBOOT    64M \
    "MS-DOS FAT32" ZAURUSEXT 0B
ok "Разметка выполнена"
diskutil list "$DISK_DEV"

# ── шаг 3: форматирование ext2 ────────────────────────────
hdr "Шаг 3/6: Форматирование $PART2_DEV как ext2"
diskutil unmountDisk force "$DISK_DEV" || true
sleep 1
# Отмонтируем именно второй раздел (macOS мог автомонтировать)
diskutil unmount force "$PART2_DEV" 2>/dev/null || true
"$MKE2FS" -t ext2 -L zaurus-debian -m 1 "$PART2_DEV"
ok "ext2 создан на $PART2_DEV"

# ── шаг 4: копирование boot файлов на FAT32 ───────────────
hdr "Шаг 4/6: Копирование boot-файлов на FAT32"
diskutil mount "$PART1_DEV" || true
sleep 2
# Ищем точку монтирования
MOUNT_FAT=""
for try_mp in /Volumes/KBOOT /Volumes/kboot /Volumes/NO\ NAME /Volumes/UNTITLED; do
    [ -d "$try_mp" ] && MOUNT_FAT="$try_mp" && break
done
if [ -z "$MOUNT_FAT" ]; then
    # Ищем по dev
    MOUNT_FAT=$(diskutil info "$PART1_DEV" 2>/dev/null | grep "Mount Point" | awk '{print $NF}')
fi
[ -d "$MOUNT_FAT" ] || die "Не удалось найти точку монтирования FAT32. diskutil info $PART1_DEV"
ok "FAT32 примонтирован: $MOUNT_FAT"

cp -v "$BOOT_DIR/zImage"           "$MOUNT_FAT/zImage"
cp -v "$BOOT_DIR/initramfs.cpio.gz" "$MOUNT_FAT/initramfs.cpio.gz"
cp -v "$BOOT_DIR/boot.cfg"         "$MOUNT_FAT/boot.cfg"
echo ""
echo "Содержимое FAT32 раздела:"
ls -lh "$MOUNT_FAT/"
diskutil unmount "$PART1_DEV" || true
ok "FAT32 заполнен и отмонтирован"

# ── шаг 5: распаковка Debian rootfs на ext2 ───────────────
hdr "Шаг 5/6: Распаковка Debian rootfs на ext2"
MOUNT_EXT="/tmp/zaurus-ext2-$$"
mkdir -p "$MOUNT_EXT"

case "$EXT2_METHOD" in
fuse-ext2)
    fuse-ext2 -o rw+,allow_other "$PART2_DEV" "$MOUNT_EXT"
    sleep 1
    echo "Распаковка (может занять несколько минут)..."
    tar -xzf "$DEBIAN_TGZ" -C "$MOUNT_EXT"
    ok "Rootfs распакован"
    echo "Содержимое ext2:"
    ls "$MOUNT_EXT/"
    umount "$MOUNT_EXT" 2>/dev/null || diskutil unmount "$MOUNT_EXT" 2>/dev/null || true
    ;;
ext4fuse)
    # ext4fuse обычно read-only, нужна хитрость — через temp образ
    warn "ext4fuse поддерживает только чтение. Используем dd-трюк:"
    echo "  1) Создаём ext2-образ в памяти"
    echo "  2) Распаковываем rootfs в образ через hdiutil"
    # Определяем размер раздела
    PART2_SIZE_MB=$(( $(diskutil info "$PART2_DEV" | grep "Disk Size" | grep -oE '[0-9]+ Bytes' | grep -oE '[0-9]+') / 1048576 ))
    warn "Для ext4fuse требуется Linux-окружение. Рекомендую использовать Docker:"
    EXT2_METHOD="docker"
    ;;&  # fallthrough
docker)
    if ! command -v docker &>/dev/null || ! docker info &>/dev/null 2>&1; then
        die "Docker недоступен. Установи Docker Desktop или fuse-ext2 и повтори шаг 5 вручную."
    fi
    echo "Монтирование через Docker (ubuntu)..."
    # Нужен raw диск — передаём через --device
    docker run --rm --privileged \
        -v "$DEBIAN_TGZ:/rootfs.tar.gz:ro" \
        ubuntu:22.04 bash -c "
            set -e
            mkdir -p /mnt/sd
            mount -t ext2 $PART2_DEV /mnt/sd
            echo 'Extracting rootfs...'
            tar -xzf /rootfs.tar.gz -C /mnt/sd
            echo 'Top-level of ext2:'
            ls /mnt/sd/
            umount /mnt/sd
        "
    ok "Rootfs распакован через Docker"
    ;;
manual)
    warn "Пропускаем запись rootfs (нет инструмента для монтирования ext2)."
    warn "Запусти вручную после установки fuse-ext2:"
    warn "  sudo fuse-ext2 -o rw+,allow_other $PART2_DEV /mnt/sd"
    warn "  sudo tar -xzf '$DEBIAN_TGZ' -C /mnt/sd"
    warn "  sudo umount /mnt/sd"
    ;;
esac
rmdir "$MOUNT_EXT" 2>/dev/null || true

# ── шаг 6: финальная проверка ─────────────────────────────
hdr "Шаг 6/6: Финальная проверка"
diskutil list "$DISK_DEV"
echo ""

# Быстрая проверка FAT32
diskutil mount "$PART1_DEV" 2>/dev/null || true
sleep 1
MOUNT_FAT2=$(diskutil info "$PART1_DEV" 2>/dev/null | grep "Mount Point" | awk '{print $NF}')
if [ -d "$MOUNT_FAT2" ]; then
    echo "Boot раздел ($PART1_DEV) — содержимое:"
    ls -lh "$MOUNT_FAT2/"
    for f in zImage initramfs.cpio.gz boot.cfg; do
        [ -f "$MOUNT_FAT2/$f" ] && ok "$f на месте" || warn "$f ОТСУТСТВУЕТ"
    done
    diskutil unmount "$PART1_DEV" || true
fi

echo ""
echo -e "${GRN}╔══════════════════════════════════════════════╗"
echo -e "║  ✅  SD карта готова для Zaurus SL-C3100!   ║"
echo -e "║  Вставь в устройство и включи питание.      ║"
echo -e "║  kexecboot покажет меню из boot.cfg         ║"
echo -e "╚══════════════════════════════════════════════╝${NC}"
