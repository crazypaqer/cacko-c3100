#!/bin/sh
# apply-on-cacko.sh — выполнить НА ЖИВОМ Zaurus после загрузки Cacko (или
# после первого boot hybrid'а). Делает следующее:
#
#   1. Кладёт rc.local.fix в /etc/rc.d/rc.local
#   2. Пробует разными способами заставить Cacko его вызывать
#   3. Создаёт backup'ы изменяемых файлов
#
# Использование на Z (через ssh):
#   scp ~/Downloads/cacko-c3100/cacko-fixes/{rc.local.fix,apply-on-cacko.sh} \
#       zaurus:/tmp/
#   ssh zaurus 'sh /tmp/apply-on-cacko.sh'

set -u

LOG=/tmp/apply-on-cacko.log
exec > "$LOG" 2>&1
echo "=== apply-on-cacko.sh start: $(date) ==="
echo "uname -r: $(uname -r)"

# 0. backup directory
BACKUP=/etc/.pre-rclocal-fix.bak
mkdir -p "$BACKUP"

# 1. Найти куда положить rc.local
TARGET=
for path in /etc/rc.d/rc.local /etc/rc.local; do
    if [ -d "$(dirname $path)" ]; then
        TARGET="$path"
        break
    fi
done
[ -z "$TARGET" ] && {
    echo "FAIL: не нашёл /etc/rc.d или /etc"
    exit 1
}
echo "Target rc.local path: $TARGET"

# 2. Если rc.local уже есть — backup
if [ -f "$TARGET" ]; then
    cp "$TARGET" "$BACKUP/rc.local.original"
    echo "Backed up existing $TARGET → $BACKUP/rc.local.original"
fi

# 3. Установить наш fix (предполагается /tmp/rc.local.fix рядом)
SRC=$(dirname "$0")/rc.local.fix
[ -f "$SRC" ] || SRC=/tmp/rc.local.fix
[ -f "$SRC" ] || {
    echo "FAIL: rc.local.fix не найден; ожидался рядом с этим скриптом или в /tmp/"
    exit 1
}
cp "$SRC" "$TARGET"
chmod 755 "$TARGET"
echo "Installed: $TARGET"

# 4. Хитрая часть — заставить Cacko его вызывать.
#    Cacko busybox-init читает /etc/inittab. Самый надёжный способ —
#    добавить ::once: запись.
INITTAB=/etc/inittab
if [ -f "$INITTAB" ]; then
    cp "$INITTAB" "$BACKUP/inittab.original"
    if grep -q "rc.local" "$INITTAB"; then
        echo "rc.local уже упомянут в /etc/inittab — пропускаю модификацию"
    else
        echo "" >> "$INITTAB"
        echo "# auto-added by apply-on-cacko.sh — call rc.local" >> "$INITTAB"
        echo "::once:$TARGET" >> "$INITTAB"
        echo "Appended ::once:$TARGET to /etc/inittab"
    fi
else
    echo "WARN: /etc/inittab не найден — Cacko использует другой init?"
fi

# 5. Альтернативный путь — добавить вызов в существующий sysinit-скрипт.
#    На многих Cacko setups это /etc/rc.d/rc.boot или /etc/rc.d/rc.startup.
for boot in /etc/rc.d/rc.boot /etc/rc.d/rc.startup /etc/rc.d/rc.M /etc/rc.d/rc.sysinit; do
    if [ -f "$boot" ]; then
        if grep -q "rc.local" "$boot"; then
            echo "$boot уже вызывает rc.local"
        else
            cp "$boot" "$BACKUP/$(basename $boot).original"
            echo "" >> "$boot"
            echo "# auto-added by apply-on-cacko.sh" >> "$boot"
            echo "[ -x $TARGET ] && $TARGET" >> "$boot"
            echo "Appended rc.local call to $boot"
        fi
        break
    fi
done

# 6. Сигнал init перечитать /etc/inittab
echo "Signaling init to reread /etc/inittab (kill -HUP 1)..."
kill -HUP 1 2>/dev/null || true

echo
echo "=== rollback ==="
echo "Если что-то пойдёт криво:"
echo "  cp $BACKUP/inittab.original /etc/inittab"
echo "  cp $BACKUP/rc.local.original /etc/rc.d/rc.local 2>/dev/null"
echo "  rm /etc/rc.d/rc.local              # если оригинала не было"
echo "  kill -HUP 1"
echo
echo "=== success ==="
echo "Лог: $LOG"
echo "Backup'ы: $BACKUP/"
