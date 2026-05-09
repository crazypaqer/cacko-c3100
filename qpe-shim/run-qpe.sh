#!/bin/sh
# run-qpe.sh — запуск QPe с LD_PRELOAD shim'ом.
# Положить в /opt/cacko/usr/local/bin/run-qpe.sh
# Использование: chroot /opt/cacko /usr/local/bin/run-qpe.sh

set -e

# Путь к shim'у внутри chroot
SHIM=/usr/lib/qte_fb_shim.so

# Окружение QPe (по образцу /home/QtPalmtop/bin/qpe.sh из Cacko)
export QTDIR=/home/QtPalmtop
export QPEDIR=/home/QtPalmtop
export HOME=/home/zaurus
export LD_LIBRARY_PATH=$QTDIR/lib:/usr/QtPalmtop.rom/lib:/usr/lib.rom:/lib

# Поворот экрана: Borzoi/Spitz — портретная панель 480x640, Qt2 ожидает альбомную
# Rot270 + VGA как в стоке Cacko 1.23
export QWS_DISPLAY="Transformed:Rot270:Vga:0"

# Размер дисплея для tslib calibrator
export QWS_SIZE="640x480"

# Тачскрин: ads7846 → /dev/input/event0 (зависит от загрузки модулей)
# Cacko использовал /dev/touchscreen, в 3.11 — evdev
if [ -e /dev/input/touchscreen0 ]; then
    export QWS_MOUSE_PROTO="LinuxTP:/dev/input/touchscreen0"
elif [ -e /dev/input/event0 ]; then
    export QWS_MOUSE_PROTO="Tslib:/dev/input/event0"
fi

export QWS_KEYBOARD="Buttons"

# Включить shim
export LD_PRELOAD=$SHIM

# Лог shim'а в файл (по умолчанию stderr идёт на консоль, что в chroot
# неудобно — направим в файл)
mkdir -p /tmp/qpe-log
exec /usr/QtPalmtop.rom/bin/qpe -qws 2>/tmp/qpe-log/qpe-shim.$$.log
