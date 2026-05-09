# devfs-fix — initramfs wrapper for hybrid Cacko + 2.6.32

## TL;DR — три варианта boot, в порядке простоты

1. **Без initramfs.** В нашем ядре 2.6.32 включён `CONFIG_DEVTMPFS_MOUNT=y` — kernel **сам** монтирует `devtmpfs` на `/dev` до запуска init и автоматически создаёт device-нодики. Cacko `/sbin/init` стартует, открывает `/dev/console` (он есть), запускает `/etc/init.d/`. Скрипты, явно зовущие `mount -t devfs ...`, упадут, но если они без `set -e` — boot продолжится. **Попробуй сначала этот вариант.**

2. **С initramfs (этот wrapper).** Если без initramfs Cacko init умирает на чём-то devfs-специфичном (`devfsd`, `/proc/bus/usb`, etc) — initramfs даёт нам контроль над окружением до передачи в Cacko init. Скрипт `init.sh` в этом каталоге = `/init` в initramfs.

3. **Полный pivot на Debian armel** (см. секцию 6.8 FLASH_GUIDE). Не зависит от Cacko вообще.

## Что делает init.sh

```
1. Mount /proc и /sys
2. Mount devtmpfs (или tmpfs+mdev) на /dev
3. Создать минимальные device nodes (console, null, tty, ...)
4. Mount Cacko jffs2 (/dev/mtdblock2) на /newroot read-only
5. Перенести /proc, /sys, /dev в /newroot
6. switch_root /newroot /sbin/init — передача в Cacko userspace
```

## Как собрать initramfs.cpio.gz

В нашей VM есть всё нужное:

```sh
# 1. Создать staging директорию
ssh zaurus-vm 'mkdir -p /tmp/initramfs/{bin,sbin,proc,sys,dev,newroot}'

# 2. Положить /init (наш скрипт)
scp ~/Downloads/cacko-c3100/devfs-fix/init.sh zaurus-vm:/tmp/initramfs/init
ssh zaurus-vm 'chmod +x /tmp/initramfs/init'

# 3. Скопировать минимум busybox + linker. Варианты:
#    a) Если в Cacko jffs2 есть busybox/sh — initramfs может быть пустым (kernel
#       найдёт /sbin/init после switch_root). Но нашему /init нужен /bin/sh для
#       sh-скрипта — без него kernel ругается "Failed to exec /init".
#    b) Static busybox для armel — установить в chroot:
ssh zaurus-vm 'echo "123wert" | sudo -S chroot /home/parallels/debian-armel-stage \
                 apt-get install -y busybox-static 2>&1 | tail -3'
ssh zaurus-vm 'echo "123wert" | sudo -S cp \
                 /home/parallels/debian-armel-stage/bin/busybox \
                 /tmp/initramfs/bin/busybox'

# 4. Создать ссылки (sh, mount, switch_root, mknod)
ssh zaurus-vm 'cd /tmp/initramfs/bin && \
  for cmd in sh mount umount mknod mdev switch_root chroot; do \
    ln -sf busybox $cmd; \
  done'

# 5. Создать минимальные статические device nodes (для совсем early)
ssh zaurus-vm 'cd /tmp/initramfs/dev && echo "123wert" | sudo -S mknod -m 622 console c 5 1'
ssh zaurus-vm 'cd /tmp/initramfs/dev && echo "123wert" | sudo -S mknod -m 666 null c 1 3'

# 6. Запаковать в cpio.gz
ssh zaurus-vm '(cd /tmp/initramfs && find . | cpio -o -H newc | gzip -9) > /tmp/initramfs.cpio.gz'
ssh zaurus-vm 'ls -lh /tmp/initramfs.cpio.gz'

# 7. Скопировать на хост и в SD-комплект
scp zaurus-vm:/tmp/initramfs.cpio.gz ~/Downloads/cacko-c3100/sd-test-boot/initramfs.cpio.gz
```

Размер итогового initramfs.cpio.gz ожидается ~700 KB - 1 MB (busybox-static armel ~700 KB).

## Использование в boot.cfg (для kexecboot)

```
LABEL=Cacko jffs2 + 2.6.32 kernel + initramfs wrapper
KERNEL=/zImage
INITRD=/initramfs.cpio.gz
APPEND=root=/dev/mtdblock2 rootfstype=jffs2 ro console=tty0 init=/init
```

`init=/init` — указывает kernel'у запустить наш wrapper из initramfs. Он сам потом
сделает switch_root и запустит реальный `/sbin/init` Cacko.

## Известные ограничения

- Initramfs `/init` стартует с EABI ABI (наш kernel AEABI=y). Когда switch_root
  передаёт управление Cacko `/sbin/init` (OABI), он работает через
  `OABI_COMPAT=y`. Между двумя ABI можно ходить через exec — kernel разбирается.
- `/dev/mtdblock2` появляется только если `CONFIG_MTD_BLOCK=y` (включён). Проверь
  в .config.
- Cacko `/sbin/init` busybox-init читает `/etc/inittab`. Если там ссылки на
  устройства, которых нет на 2.6.32 (`/dev/sharp_misc`, `/dev/touchscreen` и
  т.п.) — будут warning'и. Большинство Cacko init-скриптов толерантны.
