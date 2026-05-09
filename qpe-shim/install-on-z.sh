#!/bin/sh
# install-on-z.sh — поставить qte_fb_shim + run-qpe в chroot /opt/cacko на Zaurus.
#
# Запустить локально на Mac (или в VM — где есть SSH к Z):
#   cd ~/Downloads/cacko-c3100/qpe-shim
#   bash install-on-z.sh [zaurus-host]
#
# По умолчанию хост zaurus-wifi (192.168.4.191).

set -eu

HOST="${1:-zaurus-wifi}"
echo "Deploying qte_fb_shim to $HOST..."

# 1. Проверить файлы
test -f qte_fb_shim.so || { echo "FAIL: qte_fb_shim.so not built (make pxa)"; exit 1; }
test -f run-qpe.sh    || { echo "FAIL: run-qpe.sh missing"; exit 1; }

# 2. Скопировать shim и launcher в /tmp на Z
scp qte_fb_shim.so run-qpe.sh "$HOST":/tmp/

# 3. Установить внутрь chroot
ssh "$HOST" '
    set -eu
    # путь к chroot — подразумевается /opt/cacko
    CR=/opt/cacko
    [ -d "$CR" ] || { echo "FAIL: $CR not found"; exit 1; }

    # положить shim в /usr/lib внутри chroot
    cp /tmp/qte_fb_shim.so "$CR/usr/lib/qte_fb_shim.so"
    chmod 755 "$CR/usr/lib/qte_fb_shim.so"
    echo "installed: $CR/usr/lib/qte_fb_shim.so"

    # положить launcher
    mkdir -p "$CR/usr/local/bin"
    cp /tmp/run-qpe.sh "$CR/usr/local/bin/run-qpe.sh"
    chmod 755 "$CR/usr/local/bin/run-qpe.sh"
    echo "installed: $CR/usr/local/bin/run-qpe.sh"

    # создать пустой log file внутри chroot чтобы shim начал писать
    touch "$CR/tmp/qte_fb_shim.log"
    chmod 666 "$CR/tmp/qte_fb_shim.log"
    echo "log file: $CR/tmp/qte_fb_shim.log"

    echo "deploy ok"
'

cat <<EOF

Готово. На Z для запуска:

    ssh $HOST
    chroot /opt/cacko /usr/local/bin/run-qpe.sh

Параллельно следить за shim:

    ssh $HOST tail -f /opt/cacko/tmp/qte_fb_shim.log

Откат: shim не модифицирует файлы Cacko — просто убери LD_PRELOAD
(стандартный qpe.sh не использует /usr/lib/qte_fb_shim.so).
EOF
