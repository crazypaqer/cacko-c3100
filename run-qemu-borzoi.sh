#!/usr/bin/env bash
# =============================================================================
# run-qemu-borzoi.sh — QEMU эмуляция Sharp Zaurus SL-C3100 (borzoi / PXA270)
# =============================================================================
#
# ИСПОЛЬЗОВАНИЕ:
#   ./run-qemu-borzoi.sh smoke        — smoke test: kernel + initramfs, init=/bin/sh
#   ./run-qemu-borzoi.sh debian       — Debian armel rootfs (sd-final.img)
#   ./run-qemu-borzoi.sh cacko        — Cacko hybrid (sd-raw-ext2 rootfs + 2.6.32-hybrid)
#   ./run-qemu-borzoi.sh info         — показать параметры borzoi машины и QEMU версию
#   ./run-qemu-borzoi.sh prep         — подготовить образы (gunzip, проверить)
#   ./run-qemu-borzoi.sh install      — проверить/поставить QEMU через Homebrew
#   ./run-qemu-borzoi.sh help         — эта справка
#
# БЫСТРЫЙ СТАРТ:
#   ./run-qemu-borzoi.sh install      # установить QEMU если нет
#   ./run-qemu-borzoi.sh prep         # распаковать образы
#   ./run-qemu-borzoi.sh smoke        # первый boot → serial console
#
# ФАЙЛЫ (все в том же каталоге что скрипт):
#   built-modules/zImage-2.6.32-hybrid  — основное тестовое ядро (EABI, OABI_COMPAT)
#   built-modules/zImage-2.6.32-slim    — slim вариант без части драйверов
#   sd-test-boot/boot/initramfs.cpio.gz — минимальный initramfs для smoke test
#   sd-final.img.gz                     — Debian armel SD образ (→ 2GB после gunzip)
#   sd-raw-ext2.img.gz                  — Cacko-derived ext2 rootfs (→ 240MB)
#
# =============================================================================
# ЧТО ЭМУЛИРУЕТ QEMU BORZOI (hw/arm/spitz.c в QEMU src):
# -----------------------------------------------------------------------------
#   ✅  PXA270 ARM XScale CPU (ARMv5TE, 416MHz → эмулируется как ARM926 ABI-совместимо)
#   ✅  64 MB RAM (CONFIG в PXA270, -m 64 передаём явно)
#   ✅  UART / serial (ttyS0) — для нас главное: весь kernel output через него
#   ✅  SD/MMC слот → /dev/mmcblk0 в ядре (-drive if=sd)
#   ✅  NAND flash (1 GB) → /dev/mtdblock0..3 в ядре (-drive if=mtd)
#   ✅  Framebuffer 640×480 (Corgi LCD ctrl) — виден с -display sdl/gtk, не с -nographic
#   ✅  ADS7846 touchscreen — эмулируется, но без дисплея бесполезен
#   ✅  PXA I2C, GPIO, interrupt controller
#   ✅  USB host (OHCI)
#
#   ❌  USB OTG / gadget (g_ether) — UDC pxa27x НЕ эмулируется → ifup usb0 провалится
#   ❌  Sharp-специфичные /dev: /dev/sharp_led, /dev/sharp_gsm, /dev/apm_bios (APM emul)
#   ❌  CF/PCMCIA слот → WL-1100CF WiFi, CF GPS, Serial CF — драйверы загрузятся, устройств нет
#   ❌  Bluetooth (/dev/ttyS1 + BCM2035) — физический UART есть, BT chip — нет
#   ❌  RTC (Sharp custom) — QEMU PXA RTC частичный, clock может быть неверным
#   ❌  Mic/Speaker (WM8750 codec) — sound subsystem не эмулируется
#
# ЧТО МОЖНО ТЕСТИРОВАТЬ:
#   ✅  Kernel boot / panic / oops диагностика через serial console
#   ✅  Работоспособность init системы (inittab, rc.local, mount)
#   ✅  OABI userspace совместимость (Cacko binaries через OABI_COMPAT)
#   ✅  Модульная загрузка через modprobe (без реального HW модули greet "no device")
#   ✅  Сетевые конфиги (eth0 через -netdev user если добавить)
#   ✅  Работа swap, fstab, sysfs, proc
#   ✅  Отладка init.d скриптов (rc.local, rc.sysinit)
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# --------------------------------------------------------------------------
# Цвета / вывод
# --------------------------------------------------------------------------
RED='\033[0;31m'; YELLOW='\033[1;33m'; GREEN='\033[0;32m'
CYAN='\033[0;36m'; BOLD='\033[1m'; RESET='\033[0m'

info()  { echo -e "${CYAN}[INFO]${RESET}  $*"; }
ok()    { echo -e "${GREEN}[OK]${RESET}    $*"; }
warn()  { echo -e "${YELLOW}[WARN]${RESET}  $*"; }
err()   { echo -e "${RED}[ERR]${RESET}   $*" >&2; }
die()   { err "$*"; exit 1; }
sep()   { echo -e "${BOLD}───────────────────────────────────────────────────────${RESET}"; }

# --------------------------------------------------------------------------
# Общие переменные
# --------------------------------------------------------------------------
# QEMU 9.1.3, собранный локально из исходников. Системный qemu (brew/macports
# 10+) удалил Spitz family из Kconfig, так что используем свой бинарник.
QEMU="$SCRIPT_DIR/qemu-build/qemu-9.1.3/build/qemu-system-arm"
[[ -x "$QEMU" ]] || QEMU="qemu-system-arm"
MACHINE="borzoi"
RAM_MB=64

# Ядра. Build #10 (3.11.3-fpe / -final) — основное рабочее ядро.
# Конфиг: AEABI + OABI_COMPAT + NWFPE + ZSMALLOC=y + R_ARM_REL32 patch + -fno-pic
# Включает запуск Cacko OABI бинарей через chroot /opt/cacko (см. mode_cacko).
#
#   ✅ KERNEL_FPE   (3.11.3 + NWFPE + REL32 + fno-pic) — рекомендуется
#   ✅ KERNEL_3113  (Linux 3.11.3-c3x00 базовая) — без NWFPE, OABI бинари упадут с SIGILL
#   ❌ KERNEL_HYBRID/SLIM/FULL (Linux 2.6.32) — silent hang в QEMU
#                  (recursive abort 0xffff000c, см. PATCH_QUEUE.md диагноз)
#   ❌ KERNEL_2420 (Cacko 2.4.20) — silent hang same family
KERNEL_FPE="built-modules/zImage-3.11.3-final"   # ✅ основной (NWFPE + REL32 + fno-pic + ZSMALLOC)
KERNEL_3113="sd-test-boot/boot/zImage-3113"      # ✅ базовый 3.11.3
KERNEL_2420="sd-test-boot/boot/zImage-2420"      # ❌ silent hang
KERNEL_HYBRID="built-modules/zImage-2.6.32-hybrid"  # ❌ data abort
KERNEL_SLIM="built-modules/zImage-2.6.32-slim"      # ❌ data abort
KERNEL_FULL="built-modules/zImage-2.6.32"           # ❌ data abort
KERNEL_OPTIMIZED="built-modules/zImage-2.6.32-optimized"  # ❌ data abort (build #9)
# ✅ ИСПРАВЛЕННЫЙ 2.6.32: headfix patches 0001+0003 устранили рекурсивный abort в head-sharpsl.S
#    Краш был НЕ от SCOOP init, а от TC6393 MMIO probe (0x10000008) в compressed/head-sharpsl.S.
#    После patch 0001 (trust bootloader machine_id) + patch 0003 (drop .note.gnu.build-id):
#    → ядро проходит head-sharpsl → __mmap_switched → VFS (нужен root=)
KERNEL_2632_FIXED="built-modules/zImage-2.6.32-headfix-0003-device"  # ✅ boots to VFS in QEMU
# ⚠️  ПРОБЛЕМА с KERNEL_2632_FIXED: CONFIG_IDE + ide-cs НЕ биндится к QEMU CF slot.
#    QEMU не эмулирует CIS CISTPL_FUNCID=4 → ide-cs matching fails → /dev/hda нет → VFS panic.
#    РЕШЕНИЕ: пересобрать с pata_pcmcia (libata) → /dev/sda, как в 3.11.3.
#    Скрипт: ./build-2632-pata-in-vm.sh   Конфиг: 0007-config-ide-to-pata-pcmcia.sh
KERNEL_2632_PATA="built-modules/zImage-2.6.32-pata"  # ✅ pata_pcmcia build (после build-2632-pata-in-vm.sh)
# ✅ ПАТЧ 0010: zero-page mapped at 0xef080000 for QPe/libqte.so.2.3.2 compat.
#    libqte.so.2.3.2 hardcodes reads from 0xef080010 (font_entry_count) and
#    0xef080014 (font array ptr). Sharp 2.4.20 had this mapped; upstream 2.6.x
#    removed it → SIGSEGV/translation-fault (FSR=0x5) on QPe startup.
#    Patch spitz_sharp_compat.c maps a zero-filled page at 0xef080000 at boot
#    so font_entry_count=0 → empty table → loop skipped → QPe continues.
#    Build: ./build-2632-sharp-param-in-vm.sh
KERNEL_2632_SHARP_PARAM="built-modules/zImage-2.6.32-sharp-param"

# Образы.
#   sd-final.img       — Debian armel SD (2 раздела: boot 50MB + Debian rootfs 1.9GB)
#                        QEMU MMC (mmcblk0) ломается на partition table → используем
#                        режим debian, который через extract_part2 + IDE микро-drive
#                        даёт стабильную загрузку.
#   sd-raw-ext2.img    — На самом деле это BOOT партиция (kernels), НЕ Cacko rootfs.
#                        Истинный Cacko rootfs — в SYSTC310.DBK (Sharp NAND container).
INITRD="sd-test-boot/boot/initramfs.cpio.gz"
SD_FINAL_GZ="sd-final.img.gz"
SD_FINAL="sd-final.img"
SD_CACKO_GZ="sd-raw-ext2.img.gz"
SD_CACKO="sd-raw-ext2.img"

# Извлечённый Debian рутfs из sd-final.img p2 (создаётся mode 'extract')
DEBIAN_ROOTFS_IMG="$SCRIPT_DIR/qemu-debian-rootfs.img"

# --------------------------------------------------------------------------
# Вспомогательные функции
# --------------------------------------------------------------------------
check_qemu() {
    if ! command -v "$QEMU" &>/dev/null; then
        err "qemu-system-arm не найден"
        echo ""
        echo "  Установить через Homebrew:"
        echo "    brew install qemu"
        echo ""
        echo "  Или через MacPorts:"
        echo "    sudo port install qemu +target_arm"
        echo ""
        echo "  После установки снова запусти: $0 $*"
        exit 1
    fi
    ok "QEMU найден: $(command -v "$QEMU")"
}

check_kernel() {
    local k="$1"
    if [[ ! -f "$k" ]]; then
        die "Ядро не найдено: $k"
    fi
    ok "Ядро: $k ($(du -h "$k" | cut -f1))"
}

check_initrd() {
    if [[ ! -f "$INITRD" ]]; then
        die "Initramfs не найден: $INITRD  (ожидается в sd-test-boot/boot/)"
    fi
    ok "Initramfs: $INITRD ($(du -h "$INITRD" | cut -f1))"
}

need_image() {
    # need_image <gz-file> <raw-file>
    local gz="$1" raw="$2"
    if [[ -f "$raw" ]]; then
        ok "Образ готов: $raw ($(du -h "$raw" | cut -f1))"
        return 0
    fi
    if [[ -f "$gz" ]]; then
        warn "Нужно распаковать: $gz → $raw"
        echo "  Запусти:  $0 prep   или вручную:  gunzip -k \"$gz\""
        return 1
    fi
    die "Образ не найден: $gz (и $raw)"
}

print_controls() {
    sep
    echo -e "${BOLD}Управление QEMU:${RESET}"
    echo "  Ctrl-A X    — выйти из QEMU (при -nographic)"
    echo "  Ctrl-A C    — QEMU monitor (debug команды)"
    echo "  Ctrl-A ?    — список hotkeys"
    sep
}

# --------------------------------------------------------------------------
# РЕЖИМ: install
# --------------------------------------------------------------------------
mode_install() {
    sep
    info "Проверка QEMU ARM..."
    sep
    if command -v "$QEMU" &>/dev/null; then
        ok "Уже установлен: $(command -v "$QEMU")"
        "$QEMU" --version
        echo ""
        info "Доступные Zaurus машины:"
        "$QEMU" -machine help 2>&1 | grep -iE "borzoi|spitz|terrier|akita|tosa" || echo "  (grep не нашёл — проверь вручную: qemu-system-arm -machine help)"
    else
        warn "qemu-system-arm не найден"
        echo ""
        if command -v brew &>/dev/null; then
            info "Homebrew найден, устанавливаем QEMU..."
            brew install qemu
            ok "QEMU установлен"
            "$QEMU" --version
        else
            die "Homebrew не найден. Установи вручную:\n  /bin/bash -c \"\$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)\"\n  brew install qemu"
        fi
    fi
}

# --------------------------------------------------------------------------
# РЕЖИМ: info
# --------------------------------------------------------------------------
mode_info() {
    sep
    info "Информация о QEMU borzoi машине"
    sep
    check_qemu

    echo ""
    info "Версия QEMU:"
    "$QEMU" --version

    echo ""
    info "Zaurus-совместимые машины:"
    "$QEMU" -machine help 2>&1 | grep -iE "borzoi|spitz|terrier|akita|tosa" || warn "Не найдено — QEMU может быть слишком старым (нужен >= 2.0)"

    echo ""
    info "Borzoi CPU:"
    "$QEMU" -M borzoi -cpu help 2>&1 | head -20 || true

    echo ""
    info "Файлы в рабочем каталоге ($SCRIPT_DIR):"
    echo "  Ядра:"
    for k in built-modules/zImage*; do
        [[ -f "$k" ]] && printf "    %-45s %s\n" "$k" "$(du -h "$k" | cut -f1)"
    done
    echo "  Образы:"
    for img in sd-final.img.gz sd-final.img sd-raw-ext2.img.gz sd-raw-ext2.img sd-test-boot/boot/initramfs.cpio.gz; do
        [[ -f "$img" ]] && printf "    %-45s %s\n" "$img" "$(du -h "$img" | cut -f1)"
    done
    sep
}

# --------------------------------------------------------------------------
# РЕЖИМ: prep (распаковка образов)
# --------------------------------------------------------------------------
mode_prep() {
    sep
    info "Подготовка образов для QEMU"
    sep

    # sd-final.img (Debian armel, ~2GB)
    if [[ ! -f "$SD_FINAL" ]]; then
        if [[ -f "$SD_FINAL_GZ" ]]; then
            warn "$SD_FINAL не найден, распаковываем из $SD_FINAL_GZ (~2 GB, может занять минуты)"
            gunzip -k "$SD_FINAL_GZ"
            ok "Готово: $SD_FINAL ($(du -h "$SD_FINAL" | cut -f1))"
        else
            warn "$SD_FINAL_GZ не найден — Debian режим недоступен"
        fi
    else
        ok "$SD_FINAL уже есть ($(du -h "$SD_FINAL" | cut -f1))"
    fi

    # sd-raw-ext2.img (Cacko rootfs, ~240MB)
    if [[ ! -f "$SD_CACKO" ]]; then
        if [[ -f "$SD_CACKO_GZ" ]]; then
            warn "$SD_CACKO не найден, распаковываем из $SD_CACKO_GZ (~240 MB)"
            gunzip -k "$SD_CACKO_GZ"
            ok "Готово: $SD_CACKO ($(du -h "$SD_CACKO" | cut -f1))"
        else
            warn "$SD_CACKO_GZ не найден — Cacko режим недоступен"
        fi
    else
        ok "$SD_CACKO уже есть ($(du -h "$SD_CACKO" | cut -f1))"
    fi

    # Проверка ядер
    echo ""
    info "Проверка ядер:"
    for k in "$KERNEL_HYBRID" "$KERNEL_SLIM" "$KERNEL_FULL"; do
        if [[ -f "$k" ]]; then
            fmt=$(file "$k" | grep -o "ARM.*")
            printf "    %-45s %s\n" "$k" "${fmt:-$(du -h "$k" | cut -f1)}"
        else
            printf "    %-45s %s\n" "$k" "(отсутствует)"
        fi
    done

    # Проверка initramfs
    echo ""
    info "Initramfs:"
    if [[ -f "$INITRD" ]]; then
        ok "$INITRD ($(du -h "$INITRD" | cut -f1))"
    else
        warn "$INITRD не найден — smoke режим требует его"
    fi

    sep
    ok "Prep завершён. Можно запускать: $0 smoke / $0 debian / $0 cacko"
}

# --------------------------------------------------------------------------
# РЕЖИМ: smoke — быстрый тест ядра 3.11.3 БЕЗ rootfs (только kernel boot)
# --------------------------------------------------------------------------
# ВАЖНО: используем 3.11.3, потому что 2.6.32 (-hybrid/-slim/full) даёт
# silent data abort в early MMU init на QEMU borzoi и ничего не выводит.
# 3.11.3 проходит весь kernel boot до VFS и панически падает на отсутствии
# root device — это нормально для smoke теста.
mode_smoke() {
    sep
    info "РЕЖИМ: smoke — kernel boot test (Linux 3.11.3, без rootfs)"
    info "Ожидаем: ARM unpack → 'Booting Linux' → 'Machine: SHARP Borzoi'"
    info "         → драйверы → VFS panic 'Cannot open root device' (НОРМА)"
    sep

    check_qemu
    check_kernel "$KERNEL_3113"

    # console=ttyS0    — все kernel logs идут к нам через serial0 = FFUART
    # init=/bin/sh     — будет проигнорирован (нет rootfs), но не помешает
    # panic=5          — kernel перезагрузится через 5 сек после panic
    APPEND="console=ttyS0,115200 init=/bin/sh panic=5 loglevel=8"

    echo ""
    sep
    info "Команда запуска:"
    echo "  $QEMU \\"
    echo "    -M $MACHINE -m $RAM_MB \\"
    echo "    -kernel $KERNEL_3113 \\"
    echo "    -append \"$APPEND\" \\"
    echo "    -nographic"
    sep

    print_controls

    info "Запускаем..."
    exec "$QEMU" \
        -M "$MACHINE" \
        -m "$RAM_MB" \
        -kernel "$KERNEL_3113" \
        -append "$APPEND" \
        -nographic
}

# --------------------------------------------------------------------------
# РЕЖИМ: extract — извлечение Debian rootfs partition в файл для IDE drive
# --------------------------------------------------------------------------
# QEMU borzoi MMC контроллер ломается при чтении partition table (timeout
# на r/w cmd). Поэтому Debian rootfs (sd-final.img p2, ~1.9GB ext2) приходится
# извлекать в отдельный raw образ и подключать через IDE микро-drive.
mode_extract() {
    sep
    info "extract — вытащить /tmp/part2.img из sd-final.img p2 (Debian rootfs)"
    sep

    if ! need_image "$SD_FINAL_GZ" "$SD_FINAL"; then
        die "Сначала запусти: $0 prep"
    fi

    if [[ -f "$DEBIAN_ROOTFS_IMG" ]] && [[ "$DEBIAN_ROOTFS_IMG" -nt "$SD_FINAL" ]]; then
        ok "Уже извлечён: $DEBIAN_ROOTFS_IMG ($(du -h "$DEBIAN_ROOTFS_IMG" | cut -f1))"
        return 0
    fi

    # Партиции sd-final.img (анализ через fdisk):
    #   p1: sectors 2048..104447    (50MB)  — boot ext2 (kernels)
    #   p2: sectors 104448..4095999 (~1.9GB) — Debian armel rootfs ext2
    info "Извлекаем p2 (Debian rootfs) → $DEBIAN_ROOTFS_IMG ..."
    dd if="$SD_FINAL" of="$DEBIAN_ROOTFS_IMG" \
        bs=512 skip=104448 count=3991552 status=progress 2>&1 | tail -3
    ok "Готово: $DEBIAN_ROOTFS_IMG ($(du -h "$DEBIAN_ROOTFS_IMG" | cut -f1))"
}

# --------------------------------------------------------------------------
# РЕЖИМ: debian — Debian armel squeeze rootfs (РАБОЧАЯ конфигурация)
# --------------------------------------------------------------------------
mode_debian() {
    sep
    info "РЕЖИМ: debian — Debian armel squeeze + Linux 3.11.3 (РАБОТАЕТ ✅)"
    info "Ядро:    $KERNEL_3113 (Linux 3.11.3-c3x00)"
    info "Rootfs:  $DEBIAN_ROOTFS_IMG (sd-final.img p2 → IDE микро-drive)"
    info "         подключается как /dev/sda (через pata_pcmcia + libata)"
    sep

    check_qemu
    # Предпочитаем KERNEL_FPE (build #10 с NWFPE), fallback на KERNEL_3113
    local KERNEL="$KERNEL_FPE"
    [[ -f "$KERNEL_FPE" ]] || KERNEL="$KERNEL_3113"
    check_kernel "$KERNEL"

    # Гарантируем что rootfs извлечён
    if [[ ! -f "$DEBIAN_ROOTFS_IMG" ]]; then
        warn "$DEBIAN_ROOTFS_IMG не найден — извлекаем автоматически"
        mode_extract
    fi

    # console=ttyS0          → kernel и init logs идут на наш terminal
    # root=/dev/sda          → 3.11.3 видит микро-drive (raw ext2 без partition table)
    # rootfstype=ext2        → ext2 без журнала (так создан образ)
    # rw rootwait            → ждём появления /dev/sda
    # init=/sbin/init        → штатный Debian sysv-init → login: prompt
    APPEND="console=ttyS0,115200 root=/dev/sda rootfstype=ext2 rw rootwait init=/sbin/init loglevel=4"

    echo ""
    sep
    info "Команда запуска:"
    echo "  $QEMU \\"
    echo "    -M $MACHINE -m $RAM_MB \\"
    echo "    -kernel $KERNEL \\"
    echo "    -drive if=ide,file=$DEBIAN_ROOTFS_IMG,format=raw \\"
    echo "    -append \"$APPEND\" \\"
    echo "    -nographic"
    sep

    echo ""
    info "Ожидаем: kernel boot → libata → /dev/sda → /sbin/init → 'zaurus login:'"
    info "Логин: root  (без пароля, согласно squeeze image)"
    warn "USB g_ether (ifup usb0) — упадёт в QEMU (UDC PXA27X не эмулируется)"
    warn "MMC (mmcblk0p2) НЕ работает: QEMU pxa2xx-mmci ломается на partition table"
    warn "→ используем IDE микро-drive вместо SD"

    print_controls

    info "Запускаем..."
    exec "$QEMU" \
        -M "$MACHINE" \
        -m "$RAM_MB" \
        -kernel "$KERNEL" \
        -drive "if=ide,file=$DEBIAN_ROOTFS_IMG,format=raw" \
        -append "$APPEND" \
        -nographic
}

# --------------------------------------------------------------------------
# РЕЖИМ: cacko — Cacko OABI userspace через chroot на Debian + 3.11.3-fpe
# --------------------------------------------------------------------------
# Запускаем Debian rootfs (как в mode_debian) + ядро 3.11.3-fpe с NWFPE.
# Cacko OABI userspace (bash 3.00, busybox 0.60.4, glibc 2.2.2 от 2001 года)
# установлен в /opt/cacko/. Запуск через chroot переключает /lib/ld-linux.so.2
# на OABI-вариант, и kernel OABI_COMPAT обрабатывает старые SWI syscalls.
#
# После загрузки и login:
#   chroot /opt/cacko /bin/bash       — OABI bash 3.00
#   chroot /opt/cacko /bin/busybox    — Cacko BusyBox
#   chroot /opt/cacko /bin/sh -c '..' — любая OABI команда
mode_cacko() {
    sep
    info "РЕЖИМ: cacko — 3.11.3-fpe + Debian rootfs + Cacko OABI в /opt/cacko/"
    info "Kernel:   $KERNEL_FPE  (NWFPE + REL32 patch + ZSMALLOC + OABI_COMPAT)"
    info "Rootfs:   $DEBIAN_ROOTFS_IMG (Debian Squeeze armel + /opt/cacko/)"
    info "Userspace: bash 3.00, busybox 0.60.4, glibc 2.2.2 (Cacko 1.23, OABI)"
    sep

    check_qemu
    check_kernel "$KERNEL_FPE"

    if [[ ! -f "$DEBIAN_ROOTFS_IMG" ]]; then
        warn "$DEBIAN_ROOTFS_IMG не найден — извлекаем"
        mode_extract
    fi

    APPEND="console=ttyS0,115200 root=/dev/sda rootfstype=ext2 rw rootwait init=/sbin/init loglevel=4"

    echo ""
    sep
    info "Команда запуска:"
    echo "  $QEMU \\"
    echo "    -M $MACHINE -m $RAM_MB \\"
    echo "    -kernel $KERNEL_FPE \\"
    echo "    -drive if=ide,file=$DEBIAN_ROOTFS_IMG,format=raw \\"
    echo "    -append \"$APPEND\" \\"
    echo "    -nographic"
    sep

    echo ""
    info "Ожидаем: kernel boot → /sbin/init → 'zaurus login:' (~70 сек в QEMU)"
    info "Логин: root (без пароля)"
    info ""
    info "Тест OABI после login:"
    info "  chroot /opt/cacko /bin/echo 'OABI WORKS'"
    info "  chroot /opt/cacko /bin/bash --version    # Bash 3.00.16"
    info "  chroot /opt/cacko /bin/busybox           # BusyBox 0.60.4 (2003)"
    info ""
    warn "Полный QPE/QtPalmtop НЕ извлечён (живёт на microdrive, не в NAND backup)."
    warn "Доступны: bash, ash, busybox, ldconfig, glibc utils, networking tools."

    print_controls

    info "Запускаем..."
    exec "$QEMU" \
        -M "$MACHINE" \
        -m "$RAM_MB" \
        -kernel "$KERNEL_FPE" \
        -drive "if=ide,file=$DEBIAN_ROOTFS_IMG,format=raw" \
        -append "$APPEND" \
        -nographic
}

# --------------------------------------------------------------------------
# РЕЖИМ: qpe — QPe / QtPalmtop graphical environment (Corgi LCD framebuffer)
# --------------------------------------------------------------------------
# Boots with SDL display so /dev/fb0 is available inside the VM.
# After boot: run /setup-qpe-chroot.sh as root to bind-mount /dev + launch QPe.
#
# Pre-requisites (already done):
#   qemu-debian-rootfs.img contains:
#     /opt/cacko/home/QtPalmtop/   — full QtPalmtop tree (45 MB, real binaries)
#     /opt/cacko/usr/QtPalmtop.rom/ — ROM layer (bins + libs)
#     /setup-qpe-chroot.sh         — Debian-side launcher (bind-mounts /dev, chrootss)
#     /opt/cacko/home/QtPalmtop/launch-qpe-qemu.sh — in-chroot QPe launcher
mode_qpe() {
    sep
    info "РЕЖИМ: qpe — QPe/QtPalmtop + Corgi LCD framebuffer (SDL окно)"
    info "Kernel:   $KERNEL_FPE  (NWFPE + OABI_COMPAT + REL32)"
    info "Rootfs:   $DEBIAN_ROOTFS_IMG (Debian + /opt/cacko/ + QtPalmtop)"
    info "Display:  SDL — QEMU откроет окно 640×480 для Corgi LCD"
    sep

    check_qemu
    check_kernel "$KERNEL_FPE"

    if [[ ! -f "$DEBIAN_ROOTFS_IMG" ]]; then
        warn "$DEBIAN_ROOTFS_IMG не найден — извлекаем"
        mode_extract
    fi

    APPEND="console=ttyS0,115200 root=/dev/sda rootfstype=ext2 rw rootwait init=/sbin/init loglevel=4"

    echo ""
    sep
    info "Команда запуска:"
    echo "  $QEMU \\"
    echo "    -M $MACHINE -m $RAM_MB \\"
    echo "    -kernel $KERNEL_FPE \\"
    echo "    -drive if=ide,file=$DEBIAN_ROOTFS_IMG,format=raw \\"
    echo "    -append \"$APPEND\" \\"
    echo "    -display sdl \\"
    echo "    -serial stdio"
    sep

    echo ""
    info "После появления 'zaurus login:' (serial console в этом терминале):"
    info "  1. Логин: root  (без пароля)"
    info "  2. chmod +x /setup-qpe-chroot.sh && /setup-qpe-chroot.sh"
    info "     → bind-монтирует /dev, /proc, /sys в chroot"
    info "     → запускает chroot /opt/cacko /home/QtPalmtop/launch-qpe-qemu.sh"
    info "  3. QPe откроется в SDL окне (480×640 portrait, Rot270)"
    echo ""
    warn "Если SDL окно не открывается — QEMU собран без SDL. Попробуй:"
    warn "  -display gtk   или   -display cocoa  (macOS)"
    warn "  или установи QEMU с SDL: brew reinstall qemu"
    echo ""
    warn "Если QPe выдаёт 'cannot open /dev/fb0': убедись что SDL окно открылось"
    warn "до запуска /setup-qpe-chroot.sh — это означает что fbdrv загрузился."

    print_controls

    info "Запускаем с SDL дисплеем..."
    exec "$QEMU" \
        -M "$MACHINE" \
        -m "$RAM_MB" \
        -kernel "$KERNEL_FPE" \
        -drive "if=ide,file=$DEBIAN_ROOTFS_IMG,format=raw" \
        -append "$APPEND" \
        -display sdl \
        -serial stdio 2>/dev/null || \
    exec "$QEMU" \
        -M "$MACHINE" \
        -m "$RAM_MB" \
        -kernel "$KERNEL_FPE" \
        -drive "if=ide,file=$DEBIAN_ROOTFS_IMG,format=raw" \
        -append "$APPEND" \
        -display cocoa \
        -serial stdio
}

# --------------------------------------------------------------------------
# РЕЖИМ: cacko-nand — Cacko jffs2 из NAND backup (продвинутый)
# --------------------------------------------------------------------------
mode_cacko_nand() {
    sep
    info "РЕЖИМ: cacko-nand — Cacko jffs2 rootfs из NAND (SYSTC310.DBK)"
    info "Статус: ⚠️  ЭКСПЕРИМЕНТАЛЬНЫЙ — требует ручной подготовки"
    sep

    echo ""
    echo "NAND layout C3100 (из DBK header анализа):"
    echo "  mtd0: 0x006B0000 (6.69 MB)  — Aux FS"
    echo "  mtd1: 0x00700000 (7.00 MB)  — SMF / kernel+initrd (Sharp container)"
    echo "  mtd2: 0x02000000 (32.00 MB) — JFFS2 rootfs ← нам нужен этот"
    echo "  mtd3: 0x05900000 (88.00 MB) — NAND home"
    echo ""

    # Проверяем наличие DBK
    local DBK="nand-restore/SYSTC310.DBK"
    if [[ ! -f "$DBK" ]]; then
        die "$DBK не найден"
    fi
    info "SYSTC310.DBK найден ($(du -h "$DBK" | cut -f1))"

    echo ""
    echo "ПРОБЛЕМА: DBK использует Sharp '[I]JFFS2TOP:' проприетарный контейнер."
    echo "Прямое dd не работает — нужно найти и пропустить заголовки."
    echo ""
    echo "ПУТЬ 1 (рекомендованный) — извлечь jffs2 через binwalk:"
    echo "  brew install binwalk"
    echo "  binwalk -e nand-restore/SYSTC310.DBK"
    echo "  # → создаст _SYSTC310.DBK.extracted/ с jffs2 разделами"
    echo ""
    echo "ПУТЬ 2 — построить MTD образ для QEMU из извлечённого jffs2:"
    echo "  # Создать пустой 134MB NAND образ:"
    echo "  dd if=/dev/zero of=borzoi-nand.img bs=1M count=134"
    echo "  # Записать jffs2 в позицию mtd2 (offset = mtd0+mtd1 = 6.69+7 = 13.69 MB):"
    echo "  OFFSET=\$(( (0x6B0000 + 0x700000) ))"
    echo "  dd if=_SYSTC310.DBK.extracted/mtd2.jffs2 of=borzoi-nand.img bs=1 seek=\$OFFSET conv=notrunc"
    echo ""
    echo "ПУТЬ 3 — запуск с готовым nand.img:"
    echo "  $QEMU \\"
    echo "    -M $MACHINE \\"
    echo "    -m $RAM_MB \\"
    echo "    -kernel $KERNEL_HYBRID \\"
    echo "    -drive if=mtd,file=borzoi-nand.img \\"
    echo "    -append \"console=ttyS0,115200 root=/dev/mtdblock2 rootfstype=jffs2 ro mem=64M\" \\"
    echo "    -nographic"
    echo ""
    echo "АЛЬТЕРНАТИВА (проще): использовать режим 'cacko' с ext2 образом вместо jffs2"
    sep
}

# --------------------------------------------------------------------------
# РЕЖИМ: lcd — запуск с графическим дисплеем (framebuffer)
# --------------------------------------------------------------------------
mode_lcd() {
    sep
    info "РЕЖИМ: lcd — smoke test с SDL/GTK дисплеем (Corgi LCD 640×480)"
    warn "Требует: QEMU собран с SDL или GTK поддержкой"
    warn "На macOS может понадобиться: brew install qemu (SDL уже включён)"
    sep

    check_qemu
    check_kernel "$KERNEL_HYBRID"
    check_initrd

    # С framebuffer дисплеем:
    # - console=tty0: вывод на LCD вместо serial
    # - fbcon=rotate:1: поворот 90° (C3100 portrait → landscape в окне)
    # - НЕ используем -nographic
    APPEND="console=ttyS0,115200 console=tty0 fbcon=rotate:1 init=/bin/sh panic=5 loglevel=8 mem=64M"

    echo ""
    sep
    info "Команда запуска:"
    echo "  $QEMU \\"
    echo "    -M $MACHINE \\"
    echo "    -m $RAM_MB \\"
    echo "    -kernel $KERNEL_HYBRID \\"
    echo "    -initrd $INITRD \\"
    echo "    -append \"$APPEND\" \\"
    echo "    -display sdl"
    sep

    info "Запускаем с SDL дисплеем..."
    exec "$QEMU" \
        -M "$MACHINE" \
        -m "$RAM_MB" \
        -kernel "$KERNEL_HYBRID" \
        -initrd "$INITRD" \
        -append "$APPEND" \
        -display sdl 2>/dev/null || {
            warn "SDL не сработал, пробуем cocoa (macOS native)..."
            exec "$QEMU" \
                -M "$MACHINE" \
                -m "$RAM_MB" \
                -kernel "$KERNEL_HYBRID" \
                -initrd "$INITRD" \
                -append "$APPEND" \
                -display cocoa
        }
}

# --------------------------------------------------------------------------
# РЕЖИМ: help
# --------------------------------------------------------------------------
mode_help() {
    cat << 'EOF'

  run-qemu-borzoi.sh — QEMU эмуляция Sharp Zaurus SL-C3100 (borzoi)

  ИСПОЛЬЗОВАНИЕ:
    ./run-qemu-borzoi.sh <режим>

  РЕЖИМЫ:
    install      Проверить/установить qemu-system-arm через Homebrew
    info         Показать доступные машины и файлы проекта
    prep         Распаковать .gz образы (sd-final.img, sd-raw-ext2.img)
    extract      Извлечь Debian rootfs из sd-final.img p2 в IDE-образ

    smoke        Kernel boot test: 3.11.3 без rootfs (быстрая проверка ядра)

    2632-sh      Linux 2.6.32 headfix-0003 + init=/bin/sh (smoke test).
                 Ядро: zImage-2.6.32-headfix-0003-device (patches 0001–0005 applied).
                 root=/dev/hda (CONFIG_IDE=y, НЕ /dev/sda как в 3.11.3!).
                 Быстрая проверка: доходит ли 2.6.32 до shell, статус SCOOP probe.

    2632         Linux 2.6.32 headfix-0003 + Debian armel (full /sbin/init boot).
                 Те же параметры что 2632-sh, но с полным init. Ждать ~90 сек.
                 Предупреждение: /lib/modules/2.6.32.*/ не установлены → modprobe errors
                 (не блокируют boot, см. install_2632_modules_into_rootfs.sh).

    debian       Debian armel + 3.11.3 → полный boot до 'zaurus login:'
                 Авто-выбор: KERNEL_FPE если есть, иначе KERNEL_3113.

    cacko        Debian + Cacko OABI userspace через chroot /opt/cacko/.
                 Нужен 3.11.3-fpe (с NWFPE) и Cacko OABI bins в /opt/cacko/.
                 После login: chroot /opt/cacko /bin/bash

    qpe          Debian + QPe/QtPalmtop с графическим дисплеем (SDL окно).
                 Boots с -display sdl, framebuffer /dev/fb0 доступен в chroot.
                 После login: /setup-qpe-chroot.sh → QPe открывается в SDL окне.
                 QtPalmtop установлен: /opt/cacko/home/QtPalmtop/ (45MB).

    cacko-nand   Инструкция по извлечению Cacko jffs2 из NAND backup (SYSTC310.DBK)
                 и созданию MTD образа для QEMU. Ручной процесс.

    lcd          Smoke test с SDL/GTK дисплеем (640×480 framebuffer)
                 Показывает Corgi LCD. Требует QEMU с SDL поддержкой.

    help         Эта справка

  ПРИМЕРЫ WORKFLOW:
    # Первый запуск:
    ./run-qemu-borzoi.sh install
    ./run-qemu-borzoi.sh smoke           # быстрая проверка ядра

    # Полный Debian boot (~70 сек до login):
    ./run-qemu-borzoi.sh prep            # распаковать sd-final.img
    ./run-qemu-borzoi.sh extract         # вытащить p2 в IDE образ
    ./run-qemu-borzoi.sh debian          # boot до 'zaurus login: root'

    # Cacko OABI тест (chroot после login):
    ./run-qemu-borzoi.sh cacko           # boot, потом:
    #   root@zaurus# chroot /opt/cacko /bin/bash
    #   bash-3.00# busybox | head        # OABI BusyBox 0.60.4 (2003)

  ВЫХОД ИЗ QEMU:
    Ctrl-A X    (держи Ctrl, нажми A, потом X)

  ФАЙЛЫ ПРОЕКТА (~/Downloads/cacko-c3100/):
    built-modules/zImage-3.11.3-final     ✅ Главное ядро (build #10)
                                          NWFPE + REL32 patch + ZSMALLOC + fno-pic
    built-modules/zImage-3.11.3-oabi      Базовая 3.11.3 OABI_COMPAT (без NWFPE)
    sd-test-boot/boot/zImage-3113         3.11.3 без OABI (для kexecboot SD)
    sd-test-boot/boot/zImage-2420         Cacko 2.4.20 (silent hang в QEMU)
    built-modules/zImage-2.6.32-hybrid    2.6.32 (silent hang в QEMU)
    qemu-debian-rootfs.img                Debian Squeeze armel + /opt/cacko/
    cacko-oabi-rootfs/                    Cacko OABI userspace (bash, ld-2.2.2.so)
    sd-final.img.gz                       Полный Debian SD (2GB)
    nand-restore/SYSTC310.DBK             Sharp NAND backup (132MB)

EOF
}

# --------------------------------------------------------------------------
# РЕЖИМ: 2632-sh — Linux 2.6.32 headfix-0003, boot до shell (быстрая диагностика)
# --------------------------------------------------------------------------
# Использует zImage-2.6.32-headfix-0003-device (содержит patches 0001–0005):
#   0001: head-sharpsl.S доверяет bootloader machine_id → пропускает TC6393 MMIO probe
#   0003: убирает .note.gnu.build-id (смещение Image в zImage не ломается)
#   0004+0005: spitz.c pcmcia/PM defaults
#
# ВАЖНО про /dev/hda: CONFIG_IDE=y + #CONFIG_ATA_is_not_set в 2.6.32.
# Это старый IDE драйвер, не libata. QEMU -drive if=ide → /dev/hda, НЕ /dev/sda.
# (3.11.3 использует libata → /dev/sda — разные ядра, разные имена!)
mode_2632_sh() {
    sep
    info "РЕЖИМ: 2632-sh — Linux 2.6.32 headfix-0003 + init=/bin/sh (smoke test)"
    info "Kernel:  $KERNEL_2632_FIXED"
    info "Root:    /dev/hda (CONFIG_IDE=y, старый IDE driver — НЕ libata!)"
    info "Rootfs:  $DEBIAN_ROOTFS_IMG (Debian Squeeze ext2, IDE drive)"
    info "Ожидаем: ARM unpack → PXA init → SCOOP probe → /dev/hda монтируется → # shell"
    sep

    check_qemu
    check_kernel "$KERNEL_2632_FIXED"

    if [[ ! -f "$DEBIAN_ROOTFS_IMG" ]]; then
        warn "$DEBIAN_ROOTFS_IMG не найден — извлекаем автоматически"
        mode_extract
    fi

    # Переопределяем built-in CONFIG_CMDLINE (там root=/dev/mtdblock2 rootfstype=jffs2)
    # loglevel=8: максимум лога чтобы видеть где останавливается
    APPEND="console=ttyS0,115200 root=/dev/hda rootfstype=ext2 rw rootwait init=/bin/sh loglevel=8"

    echo ""
    sep
    info "Команда запуска:"
    echo "  $QEMU \\"
    echo "    -M $MACHINE -m $RAM_MB \\"
    echo "    -kernel $KERNEL_2632_FIXED \\"
    echo "    -drive if=ide,file=$DEBIAN_ROOTFS_IMG,format=raw \\"
    echo "    -append \"$APPEND\" \\"
    echo "    -nographic"
    sep

    echo ""
    info "После появления # — проверить:"
    info "  uname -a                      # должно быть 2.6.32"
    info "  cat /proc/cpuinfo             # ARM XScale PXA270"
    info "  ls /sys/bus/platform/devices/ # SCOOP devices"
    info "  dmesg | grep -i scoop         # SCOOP probe статус"
    warn "SCOOP: QEMU эмулирует частично → GPIO init может дать неожиданные значения"
    warn "       Не должно крашить — просто неверные начальные состояния GPIO/LCD"

    print_controls

    info "Запускаем..."
    exec "$QEMU" \
        -M "$MACHINE" \
        -m "$RAM_MB" \
        -kernel "$KERNEL_2632_FIXED" \
        -drive "if=ide,file=$DEBIAN_ROOTFS_IMG,format=raw" \
        -append "$APPEND" \
        -nographic
}

# --------------------------------------------------------------------------
# РЕЖИМ: 2632 — Linux 2.6.32 headfix-0003, полный boot с /sbin/init
# --------------------------------------------------------------------------
mode_2632() {
    sep
    info "РЕЖИМ: 2632 — Linux 2.6.32 headfix-0003 + Debian armel (full init)"
    info "Kernel:  $KERNEL_2632_FIXED"
    info "Root:    /dev/hda (CONFIG_IDE=y, НЕ /dev/sda как в 3.11.3)"
    info "Rootfs:  $DEBIAN_ROOTFS_IMG (Debian Squeeze armel)"
    sep

    check_qemu
    check_kernel "$KERNEL_2632_FIXED"

    if [[ ! -f "$DEBIAN_ROOTFS_IMG" ]]; then
        warn "$DEBIAN_ROOTFS_IMG не найден — извлекаем автоматически"
        mode_extract
    fi

    APPEND="console=ttyS0,115200 root=/dev/hda rootfstype=ext2 rw rootwait init=/sbin/init loglevel=4"

    echo ""
    sep
    info "Команда запуска:"
    echo "  $QEMU \\"
    echo "    -M $MACHINE -m $RAM_MB \\"
    echo "    -kernel $KERNEL_2632_FIXED \\"
    echo "    -drive if=ide,file=$DEBIAN_ROOTFS_IMG,format=raw \\"
    echo "    -append \"$APPEND\" \\"
    echo "    -nographic"
    sep

    echo ""
    warn "МОДУЛИ: /lib/modules/2.6.32.*/ не установлены в rootfs."
    warn "        modprobe будет падать с 'Module not found' (не блокирует boot)."
    warn "        Для установки: VM online → tar xzf built-modules/modules-2.6.32-headfix-0003-device.tar.gz"
    warn "                        sudo chroot \$ROOTFS_MOUNT /sbin/depmod 2.6.32..."
    warn ""
    warn "LOGИН: root (без пароля, Debian Squeeze)"
    warn "После login: uname -a  →  должно быть Linux ... 2.6.32 ..."

    print_controls

    info "Запускаем..."
    exec "$QEMU" \
        -M "$MACHINE" \
        -m "$RAM_MB" \
        -kernel "$KERNEL_2632_FIXED" \
        -drive "if=ide,file=$DEBIAN_ROOTFS_IMG,format=raw" \
        -append "$APPEND" \
        -nographic
}

# --------------------------------------------------------------------------
# РЕЖИМ: 2632-pata — Linux 2.6.32 pata_pcmcia build (ПРАВИЛЬНОЕ РЕШЕНИЕ)
# --------------------------------------------------------------------------
# Использует ядро собранное с CONFIG_ATA + CONFIG_PATA_PCMCIA вместо ide-cs.
# pata_pcmcia биндится к QEMU CF slot → /dev/sda (как в 3.11.3).
# Требует предварительной сборки: ./build-2632-pata-in-vm.sh
mode_2632_pata() {
    sep
    info "РЕЖИМ: 2632-pata — Linux 2.6.32 pata_pcmcia + Debian armel"
    info "Kernel:  $KERNEL_2632_PATA  (CONFIG_ATA + PATA_PCMCIA, root=/dev/sda)"
    info "Rootfs:  $DEBIAN_ROOTFS_IMG"
    info ""
    info "ДИАГНОЗ ide-cs failure (старый режим 2632):"
    info "  ide-cs не биндится к QEMU CF slot — QEMU не эмулирует CIS FUNCID=4."
    info "  pata_pcmcia (libata) работает — тот же драйвер что в 3.11.3 (✅ проверено)."
    sep

    check_qemu

    if [[ ! -f "$KERNEL_2632_PATA" ]]; then
        err "Ядро не найдено: $KERNEL_2632_PATA"
        echo ""
        echo "  Сначала пересобери ядро с pata_pcmcia:"
        echo "    ./build-2632-pata-in-vm.sh"
        echo ""
        echo "  (VM должна быть запущена, исходники в /home/parallels/linux-2.6.32/)"
        exit 1
    fi
    check_kernel "$KERNEL_2632_PATA"

    if [[ ! -f "$DEBIAN_ROOTFS_IMG" ]]; then
        warn "$DEBIAN_ROOTFS_IMG не найден — извлекаем"
        mode_extract
    fi

    # root=/dev/sda — pata_pcmcia + libata → sd_mod → /dev/sda
    APPEND="console=ttyS0,115200 root=/dev/sda rootfstype=ext2 rw rootwait init=/sbin/init loglevel=4"

    echo ""
    sep
    info "Команда запуска:"
    echo "  $QEMU \\"
    echo "    -M $MACHINE -m $RAM_MB \\"
    echo "    -kernel $KERNEL_2632_PATA \\"
    echo "    -drive if=ide,file=$DEBIAN_ROOTFS_IMG,format=raw \\"
    echo "    -append \"$APPEND\" \\"
    echo "    -nographic"
    sep

    echo ""
    info "Ожидаем: pata_pcmcia: configured port → /dev/sda → /sbin/init → login"
    info "После login: uname -a  →  Linux ... 2.6.32 ..."
    info "             chroot /opt/cacko /bin/bash  →  OABI Cacko shell"
    warn "Модули 2.6.32-pata: установи через install_2632_modules_into_rootfs.sh"

    print_controls

    info "Запускаем..."
    exec "$QEMU" \
        -M "$MACHINE" \
        -m "$RAM_MB" \
        -kernel "$KERNEL_2632_PATA" \
        -drive "if=ide,file=$DEBIAN_ROOTFS_IMG,format=raw" \
        -append "$APPEND" \
        -nographic
}

# --------------------------------------------------------------------------
# РЕЖИМ: 2632-pata-sh — Linux 2.6.32 pata_pcmcia + init=/bin/sh (smoke)
# --------------------------------------------------------------------------
mode_2632_pata_sh() {
    sep
    info "РЕЖИМ: 2632-pata-sh — Linux 2.6.32 pata_pcmcia + init=/bin/sh"
    info "Kernel:  $KERNEL_2632_PATA  (pata_pcmcia → /dev/sda)"
    sep

    check_qemu

    if [[ ! -f "$KERNEL_2632_PATA" ]]; then
        err "Ядро не найдено: $KERNEL_2632_PATA"
        echo "  Запусти: ./build-2632-pata-in-vm.sh"
        exit 1
    fi
    check_kernel "$KERNEL_2632_PATA"

    if [[ ! -f "$DEBIAN_ROOTFS_IMG" ]]; then
        warn "$DEBIAN_ROOTFS_IMG не найден — извлекаем"
        mode_extract
    fi

    APPEND="console=ttyS0,115200 root=/dev/sda rootfstype=ext2 rw rootwait init=/bin/sh loglevel=8"

    print_controls
    info "Запускаем..."
    exec "$QEMU" \
        -M "$MACHINE" \
        -m "$RAM_MB" \
        -kernel "$KERNEL_2632_PATA" \
        -drive "if=ide,file=$DEBIAN_ROOTFS_IMG,format=raw" \
        -append "$APPEND" \
        -nographic
}

# --------------------------------------------------------------------------
# РЕЖИМ: 2632-sharp-param — Linux 2.6.32 + patch 0010 (zero-page at 0xef080000)
# --------------------------------------------------------------------------
# QPe / libqte.so.2.3.2 читает 0xef080010 и 0xef080014 хардкодом.
# Без патча → translation fault FSR=0x5 → SIGSEGV → QPe умирает.
# Патч 0010 (spitz_sharp_compat.c) маппирует zero-page при boot:
#   font_entry_count = 0 → пустая таблица → loop skipped → QPe выживает.
mode_2632_sharp_param() {
    sep
    info "РЕЖИМ: 2632-sharp-param — Linux 2.6.32 + patch 0010 + Debian armel"
    info "Kernel:  $KERNEL_2632_SHARP_PARAM  (patches 0001-0010, pata_pcmcia, zero-page compat)"
    info "Rootfs:  $DEBIAN_ROOTFS_IMG  (Debian + /opt/cacko/ + QtPalmtop)"
    info ""
    info "Патч 0010: spitz_sharp_compat.c маппирует zero-page на 0xef080000"
    info "  → libqte.so.2.3.2 читает font_entry_count=0 вместо SIGSEGV"
    info "  → QPe продолжает boot вместо падения с translation fault"
    info ""
    info "Для автоматической сессии с screendump используй:"
    info "  ./qpe-debug-session.sh built-modules/zImage-2.6.32-sharp-param"
    sep

    check_qemu

    if [[ ! -f "$KERNEL_2632_SHARP_PARAM" ]]; then
        err "Ядро не найдено: $KERNEL_2632_SHARP_PARAM"
        echo ""
        echo "  Сначала собери ядро с patch 0010:"
        echo "    ./build-2632-sharp-param-in-vm.sh"
        echo ""
        echo "  (Parallels VM 'Debian GNU Linux 12.6 ARM64' должна быть запущена)"
        exit 1
    fi
    check_kernel "$KERNEL_2632_SHARP_PARAM"

    if [[ ! -f "$DEBIAN_ROOTFS_IMG" ]]; then
        warn "$DEBIAN_ROOTFS_IMG не найден — извлекаем"
        mode_extract
    fi

    APPEND="console=ttyS0,115200 root=/dev/sda rootfstype=ext2 rw rootwait init=/sbin/init loglevel=4"

    echo ""
    sep
    info "Команда запуска:"
    echo "  $QEMU \\"
    echo "    -M $MACHINE -m $RAM_MB \\"
    echo "    -kernel $KERNEL_2632_SHARP_PARAM \\"
    echo "    -drive if=ide,file=$DEBIAN_ROOTFS_IMG,format=raw \\"
    echo "    -append \"$APPEND\" \\"
    echo "    -display sdl -serial stdio"
    sep

    echo ""
    info "После появления 'zaurus login:' → root → /setup-qpe-chroot.sh"
    info "В dmesg проверь: sharp-param: mapped zero page at 0xef080000"
    info ""
    warn "Если QPe всё ещё падает с SIGSEGV — смотри /proc/<pid>/maps на 0xef080000"
    warn "Для автоматического теста + screendump: ./qpe-debug-session.sh"

    print_controls

    info "Запускаем с SDL дисплеем..."
    exec "$QEMU" \
        -M "$MACHINE" \
        -m "$RAM_MB" \
        -kernel "$KERNEL_2632_SHARP_PARAM" \
        -drive "if=ide,file=$DEBIAN_ROOTFS_IMG,format=raw" \
        -append "$APPEND" \
        -display sdl \
        -serial stdio 2>/dev/null || \
    exec "$QEMU" \
        -M "$MACHINE" \
        -m "$RAM_MB" \
        -kernel "$KERNEL_2632_SHARP_PARAM" \
        -drive "if=ide,file=$DEBIAN_ROOTFS_IMG,format=raw" \
        -append "$APPEND" \
        -display cocoa \
        -serial stdio
}

# --------------------------------------------------------------------------
# РЕЖИМ: 2632-sharp-param-sh — init=/bin/sh smoke test (быстрая проверка патча)
# --------------------------------------------------------------------------
mode_2632_sharp_param_sh() {
    sep
    info "РЕЖИМ: 2632-sharp-param-sh — Linux 2.6.32 patch 0010 + init=/bin/sh"
    info "Kernel:  $KERNEL_2632_SHARP_PARAM"
    info "Цель: проверить dmesg → 'sharp-param: mapped zero page at 0xef080000'"
    sep

    check_qemu

    if [[ ! -f "$KERNEL_2632_SHARP_PARAM" ]]; then
        err "Ядро не найдено: $KERNEL_2632_SHARP_PARAM"
        echo "  Запусти: ./build-2632-sharp-param-in-vm.sh"
        exit 1
    fi
    check_kernel "$KERNEL_2632_SHARP_PARAM"

    if [[ ! -f "$DEBIAN_ROOTFS_IMG" ]]; then
        warn "$DEBIAN_ROOTFS_IMG не найден — извлекаем"
        mode_extract
    fi

    APPEND="console=ttyS0,115200 root=/dev/sda rootfstype=ext2 rw rootwait init=/bin/sh loglevel=8"

    echo ""
    info "После shell появится — проверь:"
    info "  dmesg | grep sharp-param"
    info "  # Ожидаем: 'sharp-param: mapped zero page at 0xef080000 (pfn NNN) for Cacko/QPe compat'"
    info "  cat /proc/iomem | grep ef08"
    info "  # Ожидаем: ef080000-ef080fff в списке"
    echo ""

    print_controls
    info "Запускаем..."
    exec "$QEMU" \
        -M "$MACHINE" \
        -m "$RAM_MB" \
        -kernel "$KERNEL_2632_SHARP_PARAM" \
        -drive "if=ide,file=$DEBIAN_ROOTFS_IMG,format=raw" \
        -append "$APPEND" \
        -nographic
}

# --------------------------------------------------------------------------
# Диспетчер
# --------------------------------------------------------------------------
MODE="${1:-help}"
case "$MODE" in
    install)              mode_install ;;
    info)                 mode_info ;;
    prep)                 mode_prep ;;
    extract)              mode_extract ;;
    smoke)                mode_smoke ;;
    debian)               mode_debian ;;
    cacko)                mode_cacko ;;
    qpe)                  mode_qpe ;;
    cacko-nand)           mode_cacko_nand ;;
    lcd)                  mode_lcd ;;
    2632)                 mode_2632 ;;
    2632-sh)              mode_2632_sh ;;
    2632-pata)            mode_2632_pata ;;
    2632-pata-sh)         mode_2632_pata_sh ;;
    2632-sharp-param)     mode_2632_sharp_param ;;
    2632-sharp-param-sh)  mode_2632_sharp_param_sh ;;
    help|--help|-h)       mode_help ;;
    *)
        err "Неизвестный режим: $MODE"
        mode_help
        exit 1
        ;;
esac
