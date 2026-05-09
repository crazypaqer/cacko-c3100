#!/bin/sh
# /init for initramfs.cpio.gz — wrapper for booting Cacko 1.23 rootfs on Linux 2.6.32
#
# Назначение: компенсировать отсутствие devfs в 2.6.32, корректно подмонтировать
# Cacko jffs2 root (mtd2) и передать управление /sbin/init Cacko-userspace.
#
# Используется только когда CONFIG_DEVTMPFS_MOUNT=y НЕ хватило (Cacko init умер
# на каком-нибудь /dev/sharp_xxx или devfsd-вызове). Для большинства случаев —
# kernel сам справится через DEVTMPFS, и initramfs не нужен.
#
# Этот скрипт работает в initramfs ENVIRONMENT (cpio.gz, развёрнутый в RAM
# до запуска real init). Здесь /dev пуст, /proc и /sys ещё не смонтированы.

set -x   # для дебага — оставит лог на console

# === 1. Ранний bootstrap ===
[ -e /proc ] || mkdir -p /proc
[ -e /sys ]  || mkdir -p /sys
mount -t proc proc /proc
mount -t sysfs sysfs /sys

# === 2. /dev — populate ===
# Kernel-side CONFIG_DEVTMPFS_MOUNT=y уже монтирует devtmpfs на /dev в init.
# Если по каким-то причинам нет — fallback на tmpfs + mdev:
mount -t devtmpfs devtmpfs /dev 2>/dev/null || {
    mount -t tmpfs tmpfs /dev -o size=2m,mode=755
    # Хотя бы консоль и базовое:
    [ -e /dev/console ] || mknod -m 622 /dev/console c 5 1
    [ -e /dev/null ]    || mknod -m 666 /dev/null    c 1 3
    [ -e /dev/tty ]     || mknod -m 666 /dev/tty     c 5 0
    [ -e /dev/zero ]    || mknod -m 666 /dev/zero    c 1 5
    [ -e /dev/random ]  || mknod -m 444 /dev/random  c 1 8
    [ -e /dev/urandom ] || mknod -m 444 /dev/urandom c 1 9
    # Если есть busybox mdev — натравить на /sys
    [ -x /sbin/mdev ]   && mdev -s
}

# === 3. Найти и смонтировать Cacko jffs2 (mtd2 = "root") ===
# В 2.6.32 mtd partitions появляются как /dev/mtd*, /dev/mtdblock*.
# CONFIG_MTD_BLOCK=y → mtdblock даёт нам блочный доступ.
[ -e /dev/mtdblock2 ] || {
    echo "PANIC: /dev/mtdblock2 missing — kernel did not register Sharp NAND partitions"
    echo "Drop to shell:"
    exec /bin/sh
}

mkdir -p /newroot
mount -t jffs2 -o ro /dev/mtdblock2 /newroot 2>&1
if [ $? -ne 0 ]; then
    echo "PANIC: mount mtd2 jffs2 ro failed"
    exec /bin/sh
fi

# === 4. Прокинуть /proc /sys /dev в новый root ===
mount --move /proc /newroot/proc 2>/dev/null || mount -t proc  proc  /newroot/proc
mount --move /sys  /newroot/sys  2>/dev/null || mount -t sysfs sysfs /newroot/sys
mount --move /dev  /newroot/dev  2>/dev/null || true

# === 5. switch_root в Cacko и exec реального init ===
# real-init у Cacko = /sbin/init (busybox).
# При желании передать аргументы (single и т.п.) — берём из cmdline.
exec switch_root /newroot /sbin/init "$@" || {
    echo "switch_root failed; trying chroot fallback"
    exec chroot /newroot /sbin/init "$@"
}

# Если оба не сработали — оставляем shell для отладки
exec /bin/sh
