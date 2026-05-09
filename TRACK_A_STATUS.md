# Track A — статус (2026-05-07)

## Цель

Поднять Cacko OABI userspace через `/sbin/init` под QEMU borzoi до prompt
`zaurus login:` и работающего root-шелла.

## Готово ✅

Полностью достигнута основная цель Track A. Boot `init=/sbin/init` доходит
до `zaurus login:`, root логинится без пароля, выходит на `# ` busybox-shell,
`uname -a` отвечает `Linux zaurus 2.6.32 #23 PREEMPT ... armv5tel`.

**Что починено:**

- A1 ramdisk `/dev/ram1` → `mount -t tmpfs /dev/shm` в `home/etc/rc.d/rc.rofilesys`.
- A2 squashfs `/boot/usr.bin` v2.1 → `rc.rofilesys` пропускает монтирование;
  `/usr` остаётся пустым (только `QtPalmtop.rom`).
- A3 jffs2 `/home` → `rc.rofilesys` пропускает; `/home/etc` и `/home/system/var`
  предзапечены в rootfs из `.home_default.tar.gz` + `.var_default.tar.gz`.
- A4 пустой `/etc/fstab` → минимальный QEMU-friendly:
  `/dev/sda / ext2`, proc, sysfs, tmpfs `/dev/shm`, devpts `/dev/pts`.
- A5 PCMCIA stab → `home/system/var/lib/pcmcia/stab` (Socket 0/1 empty).
- `sltime` (NAND RTC, висит) → заменён на `exit 0`.
- `/etc/inittab` → `id:3:initdefault:` + `s0:2345:respawn:/sbin/getty -L 9600 ttyS0 vt100`,
  убраны `survive /sbin/launch` (QPe нет) и `pd:.../etc/sync/serialctl`.

**Где всё лежит:**

- `~/Downloads/cacko-c3100/patches/cacko-rootfs/` — README, build script,
  все патч-файлы (`home/etc/inittab`, `home/etc/fstab`,
  `home/etc/rc.d/rc.rofilesys` + `.orig`, `home/system/var/lib/pcmcia/stab`,
  `root/etc/HOSTNAME`, `sbin/sltime` + `.orig`, `usr/local/etc/console/`).
- `~/Downloads/cacko-c3100/patches/cacko-rootfs/qemu-baseline.log` — лог до патчей.
- `~/Downloads/cacko-c3100/patches/cacko-rootfs/qemu-boot-success.log` — лог
  успешной загрузки.
- VM (10.211.55.4): `/tmp/cacko-rootfs.img` (116 MB ext2, label `cacko`,
  пересобран с патчами), `/tmp/build-cacko-rootfs-qemu.sh` (рабочая копия).
- Memory: `cacko-init-qemu-recipe.md` (полная инструкция, как пересобрать).

**Команда запуска (на VM):**

```bash
qemu-system-arm -M borzoi -m 64 \
  -kernel /media/psf/zaurus/built-modules/zImage-2.6.32-pata \
  -drive if=ide,file=/tmp/cacko-rootfs.img,format=raw \
  -append 'console=ttyS0,115200 root=/dev/sda rootfstype=ext2 rw rootwait init=/sbin/init loglevel=4' \
  -nographic
```

Время до login ≈ 50 секунд.

## Осталось (по приоритету)

Эти пункты НЕ блокируют login, но делают систему пригодной для chroot/QPe и
полноценной работы userspace.

1. **Populate `/usr` из `/boot/usr.bin`** (squashfs v2.1, 27 MB, 3885 inodes).
   Содержит: bash 3.00, busybox 0.60.4, glibc utils, `inetd`, `rpc.portmap`,
   networking tools. Без этого `survive: /usr/sbin/inetd: No such file`,
   доступны только `/bin` и `/sbin` Cacko-бинарники.
   - VM не имеет `unsquashfs` и без `sudo` его не установить.
   - **Следующий шаг:** на Mac `brew install squashfs` →
     `unsquashfs -d /tmp/usr-extract /media/psf/zaurus/cacko-oabi-rootfs/boot/usr.bin`
     (по NFS или scp), `rsync -a /tmp/usr-extract/ parallels@10.211.55.4:/tmp/cacko-src/cacko/usr/`,
     перезапустить `/tmp/build-cacko-rootfs-qemu.sh`.
2. **Установить `/lib/modules/2.6.32/`** — `cardmgr` ругается, `depmod` падает.
   Архив есть: `~/Downloads/cacko-c3100/modules-2.6.32-borzoi-slim.tar.gz`.
   - **Шаг:** `tar -xzf modules-...tar.gz` в `/tmp/cacko-src/cacko/lib/modules/`,
     пересобрать. Скрипт `install_2632_modules_into_rootfs.sh` уже есть.
3. **`mkdir /dev/pts`** в rootfs → уберёт `mount: Mounting devpts on /dev/pts failed`.
   Тривиально, добавить в `build-cacko-rootfs-qemu.sh`.
4. **Bypass или починить depmod / writerominfo / `/proc/deviceinfo`** —
   только косметика логов.
5. **Track B follow-on:** OABI chroot `/opt/cacko` — текущий rootfs это и есть
   распакованный `/opt/cacko`, поэтому chroot тривиально работает изнутри.
   Когда /usr будет наполнен (п. 1), можно `chroot / /bin/bash` через QPe-style.
6. **Hardware test:** ничего из этого ещё не запускалось на реальном C3100.
   QEMU-патчи специфичны для borzoi и НЕ должны идти на железо без отдельной
   ветки rootfs (jffs2 `/home`, squashfs `/usr` нужны на устройстве).

## Конкретный следующий шаг

**Выполнить пункт 1 — извлечь `/boot/usr.bin` и положить содержимое в
`/tmp/cacko-src/cacko/usr/`, пересобрать образ, перезагрузить.**

Команды:

```bash
# на Mac
brew install squashfs
scp parallels@10.211.55.4:/media/psf/zaurus/cacko-oabi-rootfs/boot/usr.bin /tmp/usr.bin
mkdir -p /tmp/usr-extract && unsquashfs -d /tmp/usr-extract /tmp/usr.bin
rsync -a /tmp/usr-extract/ parallels@10.211.55.4:/tmp/cacko-src/cacko/usr/

# на VM
ssh parallels@10.211.55.4 '/tmp/build-cacko-rootfs-qemu.sh && \
  qemu-system-arm -M borzoi -m 64 \
  -kernel /media/psf/zaurus/built-modules/zImage-2.6.32-pata \
  -drive if=ide,file=/tmp/cacko-rootfs.img,format=raw \
  -append "console=ttyS0,115200 root=/dev/sda rootfstype=ext2 rw rootwait init=/sbin/init loglevel=4" \
  -nographic'
```

Если `unsquashfs` 4.x не возьмёт v2.1 — fallback: собрать
`squashfs-tools-ng` (поддерживает legacy) или взять старую `squashfs-tools 3.x`
из исходников. Или смонтировать `usr.bin` через `squashfuse` если у Mac есть macFUSE.

Готовность к продолжению: 100% — всё нужное (источники, fakeroot env,
рабочий kernel, скрипт пересборки) на местах.
