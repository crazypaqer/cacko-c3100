#!/bin/sh
# install-3113-p6slim-on-z.sh — поставить 3.11.3-p6slim-udcfix kernel + modules +
# qpe-shim + pwrkey-longpress на живой Zaurus.
#
# Запустить локально на Mac:
#   bash ~/Downloads/cacko-c3100/install-3113-p6slim-on-z.sh [zaurus-host]
#
# По умолчанию хост zaurus-wifi.

set -eu

HOST="${1:-zaurus-wifi}"
BASE="$(cd "$(dirname "$0")" && pwd)"

echo "=== Pre-flight ==="
test -f "$BASE/built-modules/zImage-3.11.3-p6slim-udcfix"      || { echo FAIL zImage missing; exit 1; }
test -f "$BASE/built-modules/modules-3.11.3-p6slim-udcfix.tar.gz" || { echo FAIL modules missing; exit 1; }
test -f "$BASE/qpe-shim/qte_fb_shim.so"                 || { echo FAIL shim missing; exit 1; }
test -f "$BASE/qpe-shim/run-qpe.sh"                     || { echo FAIL run-qpe missing; exit 1; }
test -f "$BASE/cacko-fixes/pwrkey-longpress.sh"         || { echo FAIL pwrkey missing; exit 1; }
echo "ok"

echo "=== Copy kernel + modules to /boot on Z (SD boot partition) ==="
scp "$BASE/built-modules/zImage-3.11.3-p6slim-udcfix" "$HOST":/boot/zImage-3113-p6slim-udc
scp "$BASE/built-modules/modules-3.11.3-p6slim-udcfix.tar.gz" "$HOST":/tmp/

echo "=== Install modules ==="
ssh "$HOST" '
    set -eu
    cd /lib/modules
    tar xzf /tmp/modules-3.11.3-p6slim-udcfix.tar.gz
    depmod -a 3.11.3-c3x00
    echo "modules installed"
    ls -la /lib/modules/3.11.3-c3x00/ | head -5
'

echo "=== Deploy strace (для диагностики) ==="
if [ -f "$BASE/strace-armel" ]; then
    scp "$BASE/strace-armel" "$HOST":/usr/local/bin/strace
    ssh "$HOST" 'chmod 755 /usr/local/bin/strace && ls -la /usr/local/bin/strace'
fi

echo "=== Deploy qpe-shim ==="
bash "$BASE/qpe-shim/install-on-z.sh" "$HOST"

echo "=== Deploy debug-qpe wrapper ==="
scp "$BASE/qpe-shim/debug-qpe.sh" "$HOST":/usr/local/bin/debug-qpe.sh
ssh "$HOST" 'chmod 755 /usr/local/bin/debug-qpe.sh'

echo "=== Deploy pwrkey-longpress.sh ==="
scp "$BASE/cacko-fixes/pwrkey-longpress.sh" "$HOST":/usr/local/bin/pwrkey-longpress.sh
ssh "$HOST" '
    chmod 755 /usr/local/bin/pwrkey-longpress.sh
    # Auto-start через rc.local — не запускаем сейчас если уже запущен
    grep -q pwrkey-longpress /etc/rc.local 2>/dev/null || \
        echo "/usr/local/bin/pwrkey-longpress.sh &" >> /etc/rc.local
    echo "pwrkey-longpress installed (will autostart on next boot)"
'

echo "=== Deploy diagnostic helper ==="
scp "$BASE/cacko-fixes/diag-on-z.sh" "$HOST":/usr/local/bin/diag-on-z.sh
ssh "$HOST" 'chmod 755 /usr/local/bin/diag-on-z.sh'

cat <<EOF

=== Готово ===

Установлено:
  /boot/zImage-3113-p6slim-udc           — новое ядро 3.11.3-p6slim-udcfix
  /lib/modules/3.11.3-c3x00/             — обновлённые .ko (445 шт.)
  /opt/cacko/usr/lib/qte_fb_shim.so      — LD_PRELOAD shim для QPe
  /opt/cacko/usr/local/bin/run-qpe.sh    — лаунчер QPe с shim'ом
  /usr/local/bin/strace                  — strace 4.5.20 для диагностики
  /usr/local/bin/debug-qpe.sh            — wrapper "QPe под strace"
  /usr/local/bin/pwrkey-longpress.sh     — userspace handler для long-press
  /usr/local/bin/diag-on-z.sh            — собиратель диагностики

Сценарии тестов:

1) USB-net (валидация UDC fix'а):
     reboot → kexecboot menu → «3.11.3-p6slim-udcfix + Debian armel»
     После загрузки:  modprobe g_ether
     На Mac:          ifconfig | grep -B1 'usb\|cdc'
     Должно появиться CDC-ECM устройство БЕЗ "USB reset" циклов в dmesg.

2) QPe (Path A валидация):
     touch /opt/cacko/tmp/qte_fb_shim.log     # включить shim лог
     chroot /opt/cacko /usr/local/bin/run-qpe.sh
     # параллельно:
     tail -f /opt/cacko/tmp/qte_fb_shim.log

3) Если QPe всё ещё не запускается — strace покажет упавший syscall:
     /usr/local/bin/debug-qpe.sh fb
     # → /tmp/qpe-strace-<ts>.log
     grep -E 'ioctl.*=.*-1' /tmp/qpe-strace-*.log | head -10

4) Long-press: удержать power 5 сек → reboot, 10 сек → sysrq emergency.

5) Sanity snapshot железа в любой момент:
     /usr/local/bin/diag-on-z.sh
     # → /tmp/zaurus-diag-<ts>.tar.gz, забери:  scp $HOST:/tmp/zaurus-diag-*.tar.gz .

Откат:
  - boot menu имеет старые kernel'ы (3113-fpe, 2632-headfix, 2420)
  - shim не модифицирует Cacko файлы (rm /opt/cacko/usr/lib/qte_fb_shim.so)
  - pwrkey-longpress: vi /etc/rc.local

EOF
