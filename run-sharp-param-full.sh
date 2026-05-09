#!/usr/bin/env bash
# =============================================================================
# run-sharp-param-full.sh — Полный цикл: сборка + тест QPe с патчем 0010
#
# Что делает:
#   1. Проверяет что VM запущена
#   2. Собирает zImage-2.6.32-sharp-param если не существует (patch 0010)
#   3. Запускает автоматическую QPe debug-сессию (qpe-debug-session.sh)
#      - QEMU borzoi + SDL дисплей
#      - Автологин → /setup-qpe-chroot.sh → chroot → QPe
#      - Screendump сохраняется в ./qpe-session-*/screen.png
#
# ИСПОЛЬЗОВАНИЕ:
#   bash run-sharp-param-full.sh          # полный цикл
#   bash run-sharp-param-full.sh build    # только сборка ядра
#   bash run-sharp-param-full.sh run      # только QEMU-сессия (ядро уже есть)
#   bash run-sharp-param-full.sh smoke    # быстрый тест: dmesg → sharp-param msg
#
# ТРЕБОВАНИЯ на Mac:
#   - Parallels VM "Debian GNU Linux 12.6 ARM64" запущена (для сборки)
#   - brew install expect  (для автоматической QPe сессии)
#   - nc (netcat) — уже есть в macOS
#
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

KERNEL="built-modules/zImage-2.6.32-sharp-param"
MODE="${1:-full}"

RED='\033[0;31m'; GREEN='\033[0;32m'; CYAN='\033[0;36m'; YELLOW='\033[1;33m'; RESET='\033[0m'
info()  { echo -e "${CYAN}[INFO]${RESET} $*"; }
ok()    { echo -e "${GREEN}[OK]${RESET}   $*"; }
warn()  { echo -e "${YELLOW}[WARN]${RESET} $*"; }
err()   { echo -e "${RED}[ERR]${RESET}  $*" >&2; }
sep()   { echo "═══════════════════════════════════════════════════════════"; }

# --------------------------------------------------------------------------
# Шаг 1: сборка ядра с patch 0010
# --------------------------------------------------------------------------
step_build() {
    sep
    info "ШАГ 1: Сборка zImage-2.6.32-sharp-param (patch 0010)"
    sep

    if [[ -f "$KERNEL" ]]; then
        ok "Ядро уже существует: $KERNEL ($(du -h "$KERNEL" | cut -f1))"
        ok "Сборка не нужна — пропускаем"
        return 0
    fi

    info "Запускаем build-2632-sharp-param-in-vm.sh..."
    bash build-2632-sharp-param-in-vm.sh

    if [[ -f "$KERNEL" ]]; then
        ok "Ядро собрано: $KERNEL ($(du -h "$KERNEL" | cut -f1))"
    else
        err "Ядро не появилось после сборки: $KERNEL"
        exit 1
    fi
}

# --------------------------------------------------------------------------
# Шаг 2: smoke-тест (dmesg проверка sharp-param сообщения)
# --------------------------------------------------------------------------
step_smoke() {
    sep
    info "ШАГ 2 (smoke): Проверка 'sharp-param: mapped zero page' в dmesg"
    sep

    if [[ ! -f "$KERNEL" ]]; then
        err "Ядро не найдено: $KERNEL"
        echo "  Запусти сначала: $0 build"
        exit 1
    fi

    info "Запускаем QEMU borzoi + init=/bin/sh, timeout 90 сек..."
    info "Ищем: sharp-param: mapped zero page at 0xef080000"
    echo ""

    QEMU="${SCRIPT_DIR}/qemu-build/qemu-9.1.3/build/qemu-system-arm"
    [[ -x "$QEMU" ]] || QEMU="qemu-system-arm"
    ROOTFS="qemu-debian-rootfs.img"

    APPEND="console=ttyS0,115200 root=/dev/sda rootfstype=ext2 rw rootwait init=/bin/sh loglevel=8"

    # Запускаем QEMU с таймаутом, ловим serial output
    SMOKE_LOG="/tmp/sharp-param-smoke-$$.log"
    timeout 90 "$QEMU" \
        -M borzoi -m 64 \
        -kernel "$KERNEL" \
        -drive "if=ide,file=$ROOTFS,format=raw" \
        -append "$APPEND" \
        -nographic 2>&1 | tee "$SMOKE_LOG" | \
    while IFS= read -r line; do
        echo "$line"
        # Ждём подтверждения патча и выходим
        if echo "$line" | grep -q "sharp-param: mapped zero page"; then
            echo ""
            echo -e "${GREEN}✅ ПАТЧ 0010 АКТИВЕН: zero-page замаппирован на 0xef080000${RESET}"
            echo -e "${GREEN}   font_entry_count=0 → QPe не будет падать с SIGSEGV${RESET}"
            echo ""
            # Отправляем команду выхода в следующий QEMU через фоновый процесс
            sleep 1
            pkill -f "qemu-system-arm.*borzoi" 2>/dev/null || true
            exit 0
        fi
        if echo "$line" | grep -qE "unhandled page fault.*ef08|SIGSEGV.*ef08"; then
            echo ""
            echo -e "${RED}❌ ОШИБКА: page fault at 0xef08 — патч не применился!${RESET}"
            pkill -f "qemu-system-arm.*borzoi" 2>/dev/null || true
            exit 1
        fi
    done || true

    echo ""
    if grep -q "sharp-param: mapped zero page" "$SMOKE_LOG" 2>/dev/null; then
        ok "SMOKE TEST PASSED: kernel log содержит sharp-param mapping"
    else
        warn "Сообщение 'sharp-param' не найдено в логе. Проверь:"
        grep -E "Booting Linux|Machine:|sharp|param|ef08|fault" "$SMOKE_LOG" 2>/dev/null | head -20 || true
    fi
    rm -f "$SMOKE_LOG"
}

# --------------------------------------------------------------------------
# Шаг 3: полная QPe сессия с screendump
# --------------------------------------------------------------------------
step_run() {
    sep
    info "ШАГ 3: QPe debug-сессия + screendump"
    sep

    if [[ ! -f "$KERNEL" ]]; then
        err "Ядро не найдено: $KERNEL"
        echo "  Запусти сначала: $0 build"
        exit 1
    fi

    # Проверяем expect
    if ! command -v expect >/dev/null 2>&1; then
        err "'expect' не установлен"
        echo ""
        echo "  Установи: brew install expect"
        echo ""
        echo "  Альтернатива (ручной режим):"
        echo "    ./run-qemu-borzoi.sh 2632-sharp-param"
        echo "    (SDL окно откроется, login: root, затем /setup-qpe-chroot.sh)"
        exit 1
    fi

    info "Запускаем qpe-debug-session.sh с ядром: $KERNEL"
    bash qpe-debug-session.sh "$KERNEL"
}

# --------------------------------------------------------------------------
# Диспетчер
# --------------------------------------------------------------------------
case "$MODE" in
    build)
        step_build
        ;;
    smoke)
        step_smoke
        ;;
    run)
        step_run
        ;;
    full)
        step_build
        echo ""
        step_smoke
        echo ""
        step_run
        ;;
    *)
        echo "Использование: $0 [full|build|smoke|run]"
        echo ""
        echo "  full   — полный цикл: сборка → smoke-тест → QPe сессия (по умолчанию)"
        echo "  build  — только сборка ядра (через Parallels VM)"
        echo "  smoke  — только проверка dmesg (ядро уже собрано)"
        echo "  run    — только QPe сессия (ядро уже собрано)"
        exit 1
        ;;
esac
