#!/bin/sh
# pwrkey-longpress.sh — userspace handler для long-press кнопки питания.
# Заменяет ядерный P9 (который конфликтует с gpio_keys регистрацией KEY_POWER).
#
# Логика:
#   - Короткое нажатие < 2 сек: ничего, ядро/apmd сами обработают как suspend.
#   - Удержание ≥ 5 сек: graceful reboot через /sbin/reboot (sync → reboot).
#   - Удержание ≥ 10 сек: emergency reboot через sysrq-trigger 'b'.
#
# Установка:
#   cp pwrkey-longpress.sh /usr/local/bin/pwrkey-longpress.sh
#   chmod +x /usr/local/bin/pwrkey-longpress.sh
#   # Запуск из rc.local или как systemd-сервис:
#   /usr/local/bin/pwrkey-longpress.sh &
#
# Зависит от: evtest или прямого чтения /dev/input/eventN.
# В этом скрипте используем простой read вместо evtest для минимальных
# зависимостей busybox.

LONG_THRESHOLD=5      # секунд → kernel_restart
EMERG_THRESHOLD=10    # секунд → emergency_restart (sysrq b)

# Найти eventN device на котором висит KEY_POWER
find_pwrkey_device() {
    for ev in /sys/class/input/event*; do
        [ -d "$ev" ] || continue
        name=$(cat "$ev/device/name" 2>/dev/null || echo "")
        case "$name" in
            *gpio-keys*|*pwr*|*Power*|*power*)
                echo "/dev/input/$(basename "$ev")"
                return 0
                ;;
        esac
    done
    return 1
}

DEV=$(find_pwrkey_device)
if [ -z "$DEV" ] || [ ! -r "$DEV" ]; then
    echo "pwrkey-longpress: KEY_POWER device not found" >&2
    exit 1
fi
echo "pwrkey-longpress: watching $DEV" >&2

# Включить sysrq на случай emergency
echo 1 > /proc/sys/kernel/sysrq 2>/dev/null

press_time=0
while true; do
    # Каждый input_event — 16 байт (32-bit) или 24 байта (64-bit платформа,
    # но мы на ARMv7-32). Структура:
    #   struct input_event {
    #       struct timeval time;  // 8 bytes на 32-bit
    #       __u16 type;           // 2
    #       __u16 code;           // 2
    #       __s32 value;          // 4
    #   };  итого 16 на 32-bit
    #
    # На glibc kernel >= 5.x перешли на 64-bit timestamp, но 3.11 ещё 32-bit.

    # Используем od для парсинга (busybox имеет od)
    # Проще: через python если есть, иначе hex parsing.
    # busybox dd для чтения по 16 байт + hexdump для type/code/value:

    HEX=$(dd if="$DEV" bs=16 count=1 2>/dev/null | od -An -tx1 | tr -d ' \n')
    [ -n "$HEX" ] || { sleep 0.1; continue; }

    # bytes 8-9: type (LE), 10-11: code (LE), 12-15: value (LE)
    type_lo=${HEX:16:2}; type_hi=${HEX:18:2}
    code_lo=${HEX:20:2}; code_hi=${HEX:22:2}
    val_b0=${HEX:24:2}; val_b1=${HEX:26:2}; val_b2=${HEX:28:2}; val_b3=${HEX:30:2}

    type=$((0x${type_hi}${type_lo}))
    code=$((0x${code_hi}${code_lo}))
    value=$((0x${val_b3}${val_b2}${val_b1}${val_b0}))

    # type 1 (EV_KEY), code 116 (KEY_POWER)
    [ "$type" = "1" ] || continue
    [ "$code" = "116" ] || continue

    if [ "$value" = "1" ]; then
        # press
        press_time=$(date +%s)
        echo "pwrkey: pressed at $press_time" >&2
        # Запускаем фоновый watchdog
        (
            sleep $LONG_THRESHOLD
            # Проверить что ещё нажато (через grep на /sys/...keys/value
            # если доступно; иначе — таймер просто срабатывает)
            cur=$(cat /tmp/.pwrkey-state 2>/dev/null || echo released)
            if [ "$cur" = "pressed" ]; then
                logger "pwrkey-longpress: held ${LONG_THRESHOLD}s → reboot"
                /bin/sync
                /sbin/reboot &
                # Если /sbin/reboot тоже завис — emergency через 5 сек
                sleep $((EMERG_THRESHOLD - LONG_THRESHOLD))
                cur2=$(cat /tmp/.pwrkey-state 2>/dev/null || echo released)
                if [ "$cur2" = "pressed" ]; then
                    logger "pwrkey-longpress: held ${EMERG_THRESHOLD}s → SYSRQ b"
                    echo b > /proc/sysrq-trigger
                fi
            fi
        ) &
        echo pressed > /tmp/.pwrkey-state
    elif [ "$value" = "0" ]; then
        # release
        echo released > /tmp/.pwrkey-state
        echo "pwrkey: released" >&2
    fi
done
