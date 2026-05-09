# WORKPLAN_NO_HW.md — Детальный план работ без железа
> Sharp Zaurus SL-C3100 Revival — только QEMU / VM / SSH  
> Составлен: 2026-05-07 · Источники: MEMORY.md · STATUS.md · PLAN_2632.md · COMPARISON.md

---

## Контекст и граница

**Что уже готово (не повторять):**

| Артефакт | Статус |
|---|---|
| `built-modules/zImage-2.6.32-pata` | ✅ собран, патчи 0001–0008 применены |
| `built-modules/zImage-3.11.3-p6slim-udcfix` | ✅ рекомендованный 3.11.3 |
| Cacko OABI rootfs в QEMU: bash/busybox работают | ✅ |
| `/tmp/cacko-rootfs.img` на VM — чистый Cacko без Debian | ✅ |
| `cacko-fixes/rc.rofilesys` — hddmount пропускается в QEMU | ✅ |
| `wifi-config/` — подготовлен | ✅ |
| `qpe-shim/qte_fb_shim.so` — готов (5.6 KB, без libc) | ✅ |
| `COMPARISON.md` | ✅ |

**Что падает в init при запуске чистого Cacko rootfs в QEMU:**

```
/dev/ram1       — ramdisk не создаётся (нет CONFIG_BLK_DEV_RAM в .config)
/boot/usr.bin   — squashfs v2.1 ROM не монтируется (ядро поддерживает только v4)
/home           — jffs2 монтирование NAND mtdblock: нет настоящего NAND в QEMU
/etc/fstab      — entries ссылаются на /dev/mtdblock*, /dev/hda* (NAND/HDD)
```

**Инструменты без железа:**
- Parallels VM (Debian 12 arm64, `ssh parallels@10.211.55.4`)
- QEMU 9.1.3 (Mac, Rosetta, `./run-qemu-borzoi.sh`)
- Файловые инструменты Mac: `debugfs`, `jefferson` (если нужен), `mksquashfs`
- Доступ к rootfs через `losetup` в VM

---

## Трек A — Cacko init в QEMU (без железа)

**Цель:** Cacko init полностью проходит до `login:` промпта в QEMU, без железа.  
**Входное условие:** `/tmp/cacko-rootfs.img` на VM готов.  
**Ключевая зависимость:** `zImage-2.6.32-pata` + QEMU с `-M borzoi`.

---

### A1. Починить `/dev/ram1` — ramdisk

**Что сломано:** `rc.rofilesys` делает:
```sh
dd if=/dev/zero of=/dev/ram1 bs=1024 count=128
mkfs.minix -i 512 /dev/ram1 128
mount -t minix /dev/ram1 /dev
```
`/dev/ram1` не существует: в `config-2.6.32-pata` нужно проверить `CONFIG_BLK_DEV_RAM`.

**Вариант 1 — Включить в kernel config (рекомендуется):**
```bash
# В VM, в linux-2.6.32:
grep BLK_DEV_RAM .config   # если не set или =m — пересобрать
```
Добавить в `.config`:
```
CONFIG_BLK_DEV_RAM=y
CONFIG_BLK_DEV_RAM_COUNT=16
CONFIG_BLK_DEV_RAM_SIZE=4096
```
После этого `DEVTMPFS` автоматически создаст `/dev/ram0`..`/dev/ram15`.

**Вариант 2 — Заменить ram1 на tmpfs в rc.rofilesys (без пересборки):**  
В `cacko-rootfs.img` отредактировать `/etc/rc.d/rc.rofilesys`:
```bash
# Заменить блок с ram1 / minix на:
mount -t tmpfs -o size=4m tmpfs /dev
# Потом tar xf /root/.dev_default.tar.gz в /dev
```
Это позволяет обойтись без пересборки ядра.

**Что делать конкретно:**
```bash
# На Mac — проверить config:
grep BLK_DEV_RAM built-modules/config-2.6.32-pata

# Если =m или not set — быстрый вариант без пересборки: правим rootfs
# Смонтировать rootfs в VM:
ssh parallels@10.211.55.4 << 'EOF'
sudo losetup /dev/loop0 /tmp/cacko-rootfs.img
sudo mount /dev/loop0 /mnt/cacko
# Отредактировать rc.rofilesys (заменить раздел ram1 → tmpfs)
sudo sed -i 's|dd if=/dev/zero of=/dev/ram1.*|mount -t tmpfs -o size=4m tmpfs /dev|' \
  /mnt/cacko/etc/rc.d/rc.rofilesys
sudo sed -i '/mkfs.minix.*ram1/d; /mount -t minix.*ram1/d' \
  /mnt/cacko/etc/rc.d/rc.rofilesys
sudo umount /mnt/cacko && sudo losetup -d /dev/loop0
EOF
```

**Зависимости:** нет  
**Сложность:** Easy  
**Без железа:** да  
**Оценка:** 0.5–1 час

---

### A2. Починить `/boot/usr.bin` — squashfs v2.1 → bind-mount

**Что сломано:** Cacko `usr.bin` — это squashfs v2.1 (2003 года). Ядро 2.6.32
с современным squashfs поддерживает только v4.0. Результат — `mount: wrong fs type`.

**rc.rofilesys строка:**
```sh
mount -n -r -t squashfs /boot/usr.bin /usr -o loop
```

**Вариант A — Перепаковать в squashfs v4 (чисто):**
```bash
# В VM: извлечь содержимое usr.bin (squashfs 2.1)
# Нужен старый unsquashfs для v2.1:
ssh parallels@10.211.55.4 << 'EOF'
sudo apt-get install -y squashfs-tools   # современный
# Попробовать современным:
sudo unsquashfs -d /tmp/usr-extracted /tmp/cacko-boot/usr.bin 2>&1 | head -5
# Если v2.1 rejected — использовать старый squashfs-2.1 из source:
# https://github.com/Distrotech/squashfs (archive)
# ИЛИ проще: у нас уже есть cacko-surgery/docs/ с инструментами
EOF
```

**Вариант B — Заменить mount на bind-mount из уже извлечённых /usr файлов (рекомендуется, без инструментов v2.1):**

Извлечь `/usr` из `c8x0-rootfs.public.1.23/SL-C3100/`:
```bash
# В VM: распакованный Cacko rootfs уже есть
ls /media/psf/zaurus/qpe-extract/c8x0-rootfs.public.1.23/SL-C3100/root_jffs2/root/usr/
# Скопировать /usr в наш rootfs:
ssh parallels@10.211.55.4 << 'EOF'
sudo losetup /dev/loop0 /tmp/cacko-rootfs.img
sudo mount /dev/loop0 /mnt/cacko
# Скопировать /usr из эталонного rootfs:
SRC=/media/psf/zaurus/qpe-extract/c8x0-rootfs.public.1.23/SL-C3100/root_jffs2/root/usr
sudo rsync -a "$SRC/" /mnt/cacko/usr/
# Заменить mount на no-op в rc.rofilesys:
sudo sed -i 's|mount -n -r -t squashfs /boot/usr.bin /usr.*|# QEMU: /usr populated directly|' \
  /mnt/cacko/etc/rc.d/rc.rofilesys
sudo umount /mnt/cacko && sudo losetup -d /dev/loop0
EOF
```

**Вариант C — Перепаковать usr.bin как squashfs v4:**
```bash
# Если удалось извлечь содержимое через unsquashfs старой версии:
mksquashfs /tmp/usr-extracted /tmp/usr-v4.bin -comp lzo -noI -noX
# Заменить /boot/usr.bin в rootfs на usr-v4.bin
```

**Что делать конкретно:**  
Идти по Варианту B — он не требует старого squashfs-tools и работает с уже имеющимися данными из `c8x0-rootfs.public.1.23`.

**Зависимости:** нет (данные уже в `qpe-extract/`)  
**Сложность:** Easy  
**Без железа:** да  
**Оценка:** 0.5–1 час

---

### A3. Починить `/home` — заменить jffs2 на ext2 loopback

**Что сломано:** 
```sh
mount -t jffs2 -o rw,noatime $RW_MTDBLK /home
```
`$RW_MTDBLK` вычисляется из `/proc/mtd` (ищет раздел "home"). В QEMU borzoi NAND эмулируется, `/proc/mtd` может показывать разделы, но JFFS2 содержимое в QEMU пустое/некорректное.

**Решение:** Создать ext2 loopback-образ для `/home` и mount-нуть его вместо jffs2.

```bash
# В VM: создать ext2-образ для /home
ssh parallels@10.211.55.4 << 'EOF'
# Создать 32 MB ext2 образ (как оригинальный NAND home)
dd if=/dev/zero of=/tmp/cacko-home.img bs=1M count=32
mkfs.ext2 /tmp/cacko-home.img
# Распаковать default home content (если есть .home_default.tar.gz в rootfs):
sudo losetup /dev/loop0 /tmp/cacko-rootfs.img
sudo mount /dev/loop0 /mnt/cacko
sudo losetup /dev/loop1 /tmp/cacko-home.img
sudo mount /dev/loop1 /mnt/home
# Распаковать дефолтный home:
if [ -f /mnt/cacko/root/.home_default.tar.gz ]; then
  sudo tar xzf /mnt/cacko/root/.home_default.tar.gz -C /mnt/home/
fi
# Скопировать home образ внутрь rootfs (в /boot или /root):
sudo cp /tmp/cacko-home.img /mnt/cacko/boot/home.img
sudo umount /mnt/home && sudo losetup -d /dev/loop1
# Заменить jffs2 mount на loopback ext2 в rc.rofilesys:
sudo sed -i 's|mount -t jffs2 -o rw,noatime.*\$RW_MTDBLK.*/home|mount -t ext2 -o loop /boot/home.img /home|g' \
  /mnt/cacko/etc/rc.d/rc.rofilesys
sudo umount /mnt/cacko && sudo losetup -d /dev/loop0
EOF
```

**Дополнительно:** скопировать `qtpalmtop-mtd3-home.tar.gz` в `/home/QtPalmtop/` внутри образа:
```bash
# Распаковать mtd3 home layer в home.img:
sudo mount -o loop /tmp/cacko-home.img /mnt/home
sudo tar xzf /media/psf/zaurus/qtpalmtop-mtd3-home.tar.gz -C /mnt/home/
sudo umount /mnt/home
```

**Зависимости:** нет  
**Сложность:** Easy  
**Без железа:** да  
**Оценка:** 0.5–1 час

---

### A4. Починить `/etc/fstab` — убрать NAND/HDD entries

**Что сломано:** Оригинальный `fstab` содержит строки вида:
```
/dev/mtdblock2   /        jffs2   defaults   1 1
/dev/hda1        /hdd1    ext3    defaults   0 0
```
В QEMU rootfs на `/dev/sda` (pata_pcmcia), NAND монтируется по-другому.

**Решение:** Написать QEMU-специфичный `fstab`:
```bash
ssh parallels@10.211.55.4 << 'EOF'
sudo losetup /dev/loop0 /tmp/cacko-rootfs.img
sudo mount /dev/loop0 /mnt/cacko
cat > /tmp/fstab-qemu << 'FSTAB'
# QEMU fstab — генерируется для среды без NAND/HDD
/dev/sda        /           ext2    defaults,noatime    1 1
tmpfs           /dev/shm    tmpfs   size=10m            0 0
proc            /proc       proc    defaults            0 0
sysfs           /sys        sysfs   defaults            0 0
# /home — через loopback, монтируется в rc.rofilesys
# /usr  — заполнен напрямую, не монтируется
FSTAB
sudo cp /tmp/fstab-qemu /mnt/cacko/etc/fstab
sudo umount /mnt/cacko && sudo losetup -d /dev/loop0
EOF
```

**Зависимости:** A3  
**Сложность:** Easy  
**Без железа:** да  
**Оценка:** 15–30 минут

---

### A5. Починить `/var/lib/pcmcia/stab` — mock для IDE1 detection

**Что сломано:** `rc.rofilesys` читает `/var/lib/pcmcia/stab` чтобы найти `IDE1`:
```sh
while [ "$IDE1" = "" ]; do
    IDE1=`get_dev_pcmcia_slot 1`
done
```
В QEMU PCMCIA stab не заполняется автоматически. Script зависает в бесконечном цикле.

**Решение — двойное:**

1. Создать mock `/var/lib/pcmcia/stab` для QEMU:
```bash
# В rootfs (через loopback в VM):
mkdir -p /mnt/cacko/var/lib/pcmcia/
cat > /mnt/cacko/var/lib/pcmcia/stab << 'STAB'
# QEMU mock stab — hddmount section will be skipped
STAB
```

2. В `rc.rofilesys` уже есть фикс "hddmount пропускается" — убедиться что весь блок
   с `get_dev_pcmcia_slot` + `mount /hdd1/hdd2/hdd3` пропускается через переменную
   `QEMU_MODE=1` или через проверку наличия `/dev/sda`:
```bash
# Добавить в начало rc.rofilesys после #!/bin/bash:
if [ -e /dev/sda ] && [ ! -e /proc/mtd ]; then
    echo "QEMU mode: skipping HDD/PCMCIA/NAND mounts"
    exit 0  # или перейти к tail секции
fi
```

**Зависимости:** A1, A3  
**Сложность:** Easy  
**Без железа:** да  
**Оценка:** 30 минут

---

### A6. Проверка: полный прогон init в QEMU

**После A1–A5:** запустить чистый Cacko rootfs в QEMU и проверить boot.

```bash
# На Mac — запустить QEMU с исправленным rootfs:
./qemu-build/qemu-9.1.3/build/qemu-system-arm \
  -M borzoi -m 64 \
  -kernel built-modules/zImage-2.6.32-pata \
  -drive if=ide,file=/path/to/cacko-rootfs.img,format=raw \
  -append "console=ttyS0,115200 root=/dev/sda rw rootwait init=/sbin/init loglevel=7" \
  -nographic 2>&1 | tee qemu-logs/cacko-init-test.log
```

**Ожидаемый прогресс (проверять лог):**
```
Starting filesystem: ...     ← rc.rofilesys начал
/usr populated               ← A2 сработал
/home mounted                ← A3 сработал
Starting network: ...        ← rc.network
zaurus login:                ← ЦЕЛЬ ✅
```

**Если зависает** — искать последнюю строку перед зависанием:
```bash
grep -n "Starting\|Error\|mount\|failed\|zaurus login" qemu-logs/cacko-init-test.log | tail -20
```

**Зависимости:** A1 + A2 + A3 + A4 + A5  
**Сложность:** Medium (отладка)  
**Без железа:** да  
**Оценка:** 1–3 часа (включая итерации)

---

### A7. Добавить QEMU-специфичный rc.qemu-compat (опционально)

Вместо патчинга `rc.rofilesys` напрямую — создать отдельный hook:

```bash
# /etc/rc.d/rc.qemu-compat — запускается перед rc.rofilesys
# Определяет QEMU-окружение и настраивает переменные:
cat > /mnt/cacko/etc/rc.d/rc.qemu-compat << 'EOF'
#!/bin/bash
# Определить среду выполнения
if grep -q "QEMU" /proc/cpuinfo 2>/dev/null || \
   [ -e /sys/bus/platform/devices/qemu-cpuhotplug ]; then
    export QEMU_ENV=1
    export ZAURUS_RESET="SW"   # избегать HARD reset path
fi
# Mock NAND: если нет /proc/mtd записей — создать dummy
if ! grep -q "home" /proc/mtd 2>/dev/null; then
    # Монтировать home из loopback образа уже выполнено в A3
    export RW_MTDBLK=/dev/null   # null device → jffs2 mount упадёт тихо
fi
EOF
chmod +x /mnt/cacko/etc/rc.d/rc.qemu-compat
```

**Цель трека A:** `zaurus login:` в QEMU без железа.

**Зависимости:** A6  
**Сложность:** Easy  
**Без железа:** да  
**Оценка:** 30 минут

---

## Трек B — QPe GUI в QEMU

**Цель:** QPe стартует в QEMU, окно видно в SDL/VNC, тачскрин работает.  
**Входное условие:** Трек A завершён (init доходит до login:).

---

### B1. Проверить статус qte_fb_shim.so в rootfs

**Что нужно:** убедиться что shim установлен и доступен из Cacko rootfs (не только из Debian chroot).

```bash
# Проверить наличие в cacko-rootfs.img:
ssh parallels@10.211.55.4 << 'EOF'
sudo losetup /dev/loop0 /tmp/cacko-rootfs.img
sudo mount /dev/loop0 /mnt/cacko
ls -la /mnt/cacko/opt/QtPalmtop/lib/qte_fb_shim.so 2>/dev/null || echo "NOT FOUND"
ls -la /mnt/cacko/usr/local/lib/qte_fb_shim.so 2>/dev/null || echo "NOT FOUND"
sudo umount /mnt/cacko && sudo losetup -d /dev/loop0
EOF
```

**Если не найден — установить:**
```bash
ssh parallels@10.211.55.4 << 'EOF'
sudo losetup /dev/loop0 /tmp/cacko-rootfs.img
sudo mount /dev/loop0 /mnt/cacko
# Скопировать shim из Mac:
sudo cp /media/psf/zaurus/qpe-shim/qte_fb_shim.so /mnt/cacko/opt/QtPalmtop/lib/
sudo cp /media/psf/zaurus/qpe-shim/run-qpe.sh /mnt/cacko/usr/local/bin/
sudo chmod +x /mnt/cacko/usr/local/bin/run-qpe.sh
sudo umount /mnt/cacko && sudo losetup -d /dev/loop0
EOF
```

**Проверить что shim не нужен libc** (это важно для OABI Cacko glibc 2.2.2):
```bash
arm-linux-gnueabi-readelf -d qpe-shim/qte_fb_shim.so | grep NEEDED
# Ожидается: пусто (shim собран без -lc)
```

**Зависимости:** Трек A (A6)  
**Сложность:** Easy  
**Без железа:** да  
**Оценка:** 30 минут

---

### B2. QEMU framebuffer — правильный режим для SDL окна

**Проблема:** QEMU borzoi использует `pxa2xx_lcd` framebuffer. По умолчанию
`run-qemu-borzoi.sh` запускает с `-nographic` (нет FB). Для QPe нужен SDL/GTK вывод.

**Правильные флаги QEMU для framebuffer:**
```bash
# Добавить в run-qemu-borzoi.sh режим 2632-qpe:
./qemu-build/qemu-9.1.3/build/qemu-system-arm \
  -M borzoi -m 64 \
  -kernel built-modules/zImage-2.6.32-pata \
  -drive if=ide,file=/path/to/cacko-rootfs.img,format=raw \
  -append "console=ttyS0,115200 root=/dev/sda rw rootwait loglevel=4" \
  -display sdl \       # ← SDL окно (640x480)
  -serial stdio        # ← консоль в терминале
```

**Проверить что framebuffer работает:**
```bash
# После boot в QEMU (через серийную консоль):
cat /sys/class/graphics/fb0/bits_per_pixel   # 16
cat /sys/class/graphics/fb0/virtual_size      # 480,640
# Тест записи — SDL окно должно зашуметь:
dd if=/dev/urandom of=/dev/fb0 bs=4096 count=50
```

**Ориентация экрана:**  
SL-C3100 — landscape 480×640. QPe ожидает portrait с поворотом:
```bash
export QWS_DISPLAY="Transformed:Rot270:0"
# Или попробовать:
export QWS_DISPLAY="LinuxFb:mmWidth47:mmHeight35:/dev/fb0:0"
```

**Добавить в `run-qemu-borzoi.sh` режим `2632-qpe`:**
```bash
# В скрипте — новый режим:
mode_2632_qpe() {
    $QEMU -M borzoi -m 64 \
      -kernel built-modules/zImage-2.6.32-pata \
      -drive if=ide,file="$CACKO_ROOTFS",format=raw \
      -append "console=ttyS0,115200 root=/dev/sda rw rootwait" \
      -display sdl \
      -serial stdio
}
```

**Зависимости:** B1  
**Сложность:** Easy  
**Без железа:** да  
**Оценка:** 30 минут

---

### B3. LD_LIBRARY_PATH и окружение для QPe

**Что нужно:** правильное окружение при запуске `qpe` из Cacko shell.

`run-qpe.sh` уже создан (`qpe-shim/run-qpe.sh`), но нужно проверить что
пути корректны для нового rootfs (не chroot-путей):

```bash
#!/bin/sh
# /usr/local/bin/run-qpe.sh в cacko-rootfs
QTDIR=/usr/QtPalmtop.rom
QTPEDIR=/home/QtPalmtop
export LD_LIBRARY_PATH=/usr/QtPalmtop.rom/lib:/home/QtPalmtop/lib:/lib:/usr/lib
export LD_PRELOAD=/opt/QtPalmtop/lib/qte_fb_shim.so
export QWS_DISPLAY="Transformed:Rot270:0"
export QPEDIR=$QTPEDIR
export HOME=/home/zaurus

# Включить лог shim если нужна диагностика:
# touch /tmp/qte_fb_shim.log

exec /usr/QtPalmtop.rom/bin/qpe -qws 2>&1 | tee /tmp/qpe.log
```

**Проверить пути в rootfs:**
```bash
# В QEMU после boot:
ls /usr/QtPalmtop.rom/bin/qpe     # должен быть
ls /usr/QtPalmtop.rom/lib/        # libqpe.so.1, libqte.so.2, libsl.so.1
ls /home/QtPalmtop/lib/           # user-layer libs (из qtpalmtop-mtd3-home.tar.gz)
```

**Проверить что strace доступен для диагностики:**
```bash
cp /media/psf/zaurus/strace-armel-new /mnt/cacko/bin/strace
# Или через VM mount:
sudo cp /media/psf/zaurus/strace-armel-new \
  /mnt/cacko/bin/strace && sudo chmod +x /mnt/cacko/bin/strace
```

**Зависимости:** B1, B2  
**Сложность:** Easy  
**Без железа:** да  
**Оценка:** 30 минут

---

### B4. Запуск QPe под 2.6.32 в QEMU

**Процесс:**
```bash
# 1. Запустить QEMU с SDL:
./run-qemu-borzoi.sh 2632-qpe

# 2. Залогиниться (root, пустой пароль):
zaurus login: root

# 3. Включить shim-лог:
touch /tmp/qte_fb_shim.log

# 4. Запустить QPe:
/usr/local/bin/run-qpe.sh &

# 5. Следить за шим-логом:
tail -f /tmp/qte_fb_shim.log
# Ожидаемые строки:
# [qte_fb_shim] FBIOGET_VSCREENINFO: cached 480x640 16bpp
# [qte_fb_shim] FBIOPUT_VSCREENINFO: intercepted, returning success

# 6. Если QPe не стартует — strace:
strace -e ioctl,open,mmap /usr/QtPalmtop.rom/bin/qpe -qws 2>&1 | tee /tmp/qpe-strace.log
```

**Диагностика ошибок:**

| Симптом | Причина | Решение |
|---------|---------|---------|
| `SIGILL` сразу при старте | OABI binary, нет OABI_COMPAT | Проверить `CONFIG_OABI_COMPAT=y` в config-2.6.32-pata |
| `FBIOPUT_VSCREENINFO: EINVAL` (в strace) | shim не подхватился | Проверить LD_PRELOAD путь; `ldd /proc/$(pidof qpe)/exe` |
| `cannot open /dev/fb0` | fb не инициализирован | `cat /sys/class/graphics/fb0/bits_per_pixel` |
| `cannot open /dev/ts` | touchscreen symlink нет | `ln -sf /dev/input/event0 /dev/ts` |
| QPe segfault в Qt init | Неверный `QWS_DISPLAY` | Попробовать `QWS_DISPLAY=LinuxFb:/dev/fb0:0` |
| SDL окно чёрное | Framebuffer есть, QPe не рисует | Попробовать `echo 0 > /sys/class/graphics/fb0/rotate` |
| "No such plugin: Transformed" | qt-plugins путь неверный | Проверить `/usr/QtPalmtop.rom/plugins/` |

**Критерий успеха B4:**
- [ ] SDL окно открывается в QEMU
- [ ] QPe taskbar виден (хотя бы частично)
- [ ] Нет crash / segfault при старте
- [ ] shim-лог показывает перехваченные FBIOPUT_VSCREENINFO

**Зависимости:** B1 + B2 + B3  
**Сложность:** Medium  
**Без железа:** да  
**Оценка:** 2–4 часа (включая отладку)

---

### B5. Тест QPe под 3.11.3 в QEMU (параллельно)

Если QPe под 2.6.32 упирается в ABI-проблемы, попробовать под 3.11.3 (уже работающим в QEMU):
```bash
# Режим уже есть:
./run-qemu-borzoi.sh qpe   # mode_qpe из run-qemu-borzoi.sh
# Этот режим использует 3.11.3-fpe + Debian rootfs + /opt/cacko chroot
```

Под 3.11.3 основной блокер — `FBIOPUT_VSCREENINFO → EINVAL` — решается тем же shim'ом.
Но 2.6.32 ближе к эпохе Qt2, поэтому ABI-мисматч там может быть меньше.

**Цель треков A+B:** Cacko Qtopia GUI работает в QEMU, полностью без железа.

**Зависимости:** B1  
**Сложность:** Easy (режим уже готов)  
**Без железа:** да  
**Оценка:** 30 минут

---

## Трек C — 3.11.3 улучшения (параллельно с A и B)

**Цель:** Закрыть открытые пункты для 3.11.3, которые можно делать без железа.  
**Принцип:** Всё что требует живого suspend/resume — откладываем до железа. Остальное — сейчас.

---

### C1. Аудит sharpsl_pm suspend/resume в QEMU (частично)

**Что можно без железа:**

1. Проверить что механизм suspend вообще компилируется и регистрируется:
```bash
# В QEMU с 3.11.3-p6slim-udcfix:
cat /sys/power/state              # должно быть: freeze mem disk
cat /sys/class/power_supply/*/    # APM emulation
# Попытка suspend (не настоящий, но не должна повесить QEMU):
echo mem > /sys/power/state       # QEMU скорее вернёт ENODEV, это OK
```

2. Проверить регистрацию sharpsl_pm platform device:
```bash
ls /sys/bus/platform/devices/ | grep sharp
cat /sys/bus/platform/devices/sharpsl-pm/power/
dmesg | grep -i "sharpsl\|spitz.*pm\|SCOOP"
```

3. Проверить APM emulation:
```bash
cat /proc/apm
# Ожидается: 1.16 1.2 0x03 0x00 0x00 0x00 100% -1 ?
```

**Что требует железа:** реальный `echo mem > /sys/power/state` и проверка
что MMC+WiFi поднимаются после resume. В QEMU suspend не работает аппаратно.

**Вывод:** В QEMU только проверяем что `sharpsl_pm` зарегистрирован и `/proc/apm`
не пустой. Полный тест suspend/resume — только на железе (Трек D → пост-флеш).

**Зависимости:** нет  
**Сложность:** Easy (только диагностика)  
**Без железа:** частично (диагностика да, полный тест нет)  
**Оценка:** 30 минут

---

### C2. Power button long-press — проверить pwrkey-longpress.sh в QEMU

**Демон уже написан:** `cacko-fixes/pwrkey-longpress.sh`

**Проверить в QEMU (3.11.3):**
```bash
# В QEMU:
ls /sys/class/input/   # найти нужный eventN
# Запустить демон:
bash /etc/rc.d/rc.local  # если там есть автостарт
# Или напрямую:
bash /usr/local/bin/pwrkey-longpress.sh &
# Имитировать нажатие кнопки питания через QEMU monitor:
# (Ctrl+Alt+2 → monitor: sendkey power)
```

**Что проверить:**
- [ ] Скрипт находит `/dev/input/eventN` с KEY_POWER
- [ ] Скрипт не падает при старте
- [ ] `cat /dev/input/eventN | xxd` показывает события при нажатии power в QEMU

**Если KEY_POWER не генерируется в QEMU:** это нормально (нет GPIO кнопки).
Скрипт должен стартовать и ждать событий без ошибок.

**Зависимости:** нет  
**Сложность:** Easy  
**Без железа:** да (частично — тест нажатия только с реальной кнопкой)  
**Оценка:** 30 минут

---

### C3. Звук OSS compat — аудит конфига

**Что нужно для QPe:** QPe обращается к `/dev/dsp` и `/dev/mixer` (OSS-стиль).
В 3.11.3-p6slim-udcfix нужно проверить OSS emulation layer.

**Проверить в config-3.11.3-p6slim-udcfix:**
```bash
grep -E 'SND_OSS|SND_PCM_OSS|SND_MIXER_OSS|SND_PXA2XX|SND_SOC_SPITZ|SND_SOC_WM8750' \
  built-modules/config-3.11.3-p6slim-udcfix
```

**Ожидаемый минимум для QPe звука:**
```kconfig
CONFIG_SND=y
CONFIG_SND_SOC=y
CONFIG_SND_PXA2XX_SOC=y
CONFIG_SND_PXA2XX_SOC_SPITZ=y         # spitz/borzoi ASoC machine driver
CONFIG_SND_SOC_WM8750=y               # codec
CONFIG_SND_OSSEMUL=y                   # OSS emulation subsystem
CONFIG_SND_PCM_OSS=y                   # /dev/dsp
CONFIG_SND_MIXER_OSS=y                 # /dev/mixer
```

**Если какие-то опции отсутствуют:**
```bash
# В VM — добавить в config и пересобрать только sound modules:
ssh parallels@10.211.55.4 << 'EOF'
cd /home/parallels/linux-3.11.3-borzoi
# Включить OSS compat:
scripts/config --enable SND_OSSEMUL --enable SND_PCM_OSS --enable SND_MIXER_OSS
yes '' | make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- oldconfig 2>/dev/null
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- \
  KCFLAGS='-fcommon -fgnu89-inline' \
  -j4 sound/ M=sound/ 2>&1 | tail -10
cp sound/soc/pxa/*.ko /media/psf/zaurus/built-modules/sound-3113-oss/
EOF
```

**Тест в QEMU (3.11.3):**
```bash
# После загрузки:
modprobe snd-soc-spitz    # или snd-soc-pxa2xx-spitz в 3.11
modprobe snd-pcm-oss
ls /dev/dsp /dev/mixer    # должны появиться
aplay -l                  # card0: spitz
```

**Зависимости:** нет  
**Сложность:** Easy (конфиг), Medium (если нужна пересборка)  
**Без железа:** да (конфиг + сборка), тест звука только с динамиком (железо)  
**Оценка:** 1–2 часа

---

### C4. Обновить modules в qemu-debian-rootfs.img для 3.11.3-p6slim-udcfix

**Что нужно:** Debian rootfs сейчас содержит модули build #10. Нужно убедиться
что там актуальные `modules-3.11.3-p6slim-udcfix.tar.gz`.

```bash
# Проверить версию modules в rootfs:
./run-qemu-borzoi.sh 2632-pata-sh   # boot к shell
ls /lib/modules/   # какие версии там есть?

# Если нет p6slim-udcfix — обновить через loopback в VM:
ssh parallels@10.211.55.4 << 'EOF'
sudo losetup -P /dev/loop0 /media/psf/zaurus/qemu-debian-rootfs.img
sudo mount /dev/loop0p2 /mnt/debian   # p2 — rootfs раздел
# Распаковать новые modules:
sudo tar xzf /media/psf/zaurus/built-modules/modules-3.11.3-p6slim-udcfix.tar.gz \
  -C /mnt/debian/
sudo depmod -a -b /mnt/debian/ 3.11.3-p6slim-udcfix
sudo umount /mnt/debian && sudo losetup -d /dev/loop0
EOF
```

**Зависимости:** нет  
**Сложность:** Easy  
**Без железа:** да  
**Оценка:** 30 минут

---

## Трек D — Финальная упаковка (подготовка к железу)

**Цель:** Собрать production SD образ готовый к прошивке на реальный C3100.  
**Принцип:** Всё делается без железа в VM/QEMU.

---

### D1. Собрать production SD образ: 2.6.32-pata + Cacko rootfs + WiFi + modules

**Структура итогового образа:**
```
SD-card:
  /dev/mmcblk0p1  (FAT16, 50 MB) — kexecboot boot partition
    /boot/
      boot.cfg
      zImage-2632-pata      ← 2.6.32-pata
      zImage-3113-p6slim-udc ← 3.11.3 R&D
      initramfs.cpio.gz     ← минимальный initrd для cacko init (из devfs-fix/)
  /dev/mmcblk0p2  (ext2, остаток) — Debian armel rootfs
    /lib/modules/2.6.32-pata/    ← модули 2.6.32
    /lib/modules/3.11.3-p6slim-udcfix/ ← модули 3.11.3
    /opt/cacko/                  ← Cacko OABI chroot (уже есть)
    /etc/wpa_supplicant/wpa_supplicant.conf ← WiFi конфиг
```

**Скрипт сборки** (написать `package_2632_final_prod_in_vm.sh`):
```bash
#!/bin/bash
# package_2632_final_prod_in_vm.sh — финальный production SD образ

ssh parallels@10.211.55.4 << 'EOF'
BASE=/media/psf/zaurus
IMG=/tmp/sd-cacko-prod.img

# 1. Создать образ SD (2 раздела):
dd if=/dev/zero of=$IMG bs=1M count=2048
parted -s $IMG mklabel msdos
parted -s $IMG mkpart primary fat16 1MiB 51MiB
parted -s $IMG mkpart primary ext2 51MiB 100%

# 2. Форматировать:
sudo losetup -P /dev/loop0 $IMG
sudo mkfs.vfat -F 16 -n BOOT /dev/loop0p1
sudo mkfs.ext2 -L ROOTFS /dev/loop0p2

# 3. Заполнить boot раздел:
sudo mount /dev/loop0p1 /mnt/boot
sudo mkdir /mnt/boot/boot
sudo cp $BASE/built-modules/zImage-2.6.32-pata /mnt/boot/boot/zImage-2632-pata
sudo cp $BASE/built-modules/zImage-3.11.3-p6slim-udcfix /mnt/boot/boot/zImage-3113-udc
# initramfs (если собран):
[ -f /tmp/initramfs.cpio.gz ] && sudo cp /tmp/initramfs.cpio.gz /mnt/boot/boot/

# 4. Записать boot.cfg:
sudo tee /mnt/boot/boot/boot.cfg << 'BOOTCFG'
# Sharp Zaurus SL-C3100 — Production boot config
# Generated: 2026-05-07

title=Cacko 1.23 + Linux 2.6.32-pata (MAIN)
kernel=/boot/zImage-2632-pata
initrd=/boot/initramfs.cpio.gz
root=/dev/mtdblock2 rootfstype=jffs2 rw rootwait console=tty1 init=/sbin/init

title=Debian armel + Linux 2.6.32-pata (debug/SSH)
kernel=/boot/zImage-2632-pata
root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait console=ttyS0,115200n8

title=Debian armel + Linux 3.11.3-p6slim-udcfix (R&D)
kernel=/boot/zImage-3113-udc
root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait console=ttyS0,115200n8
BOOTCFG
sudo umount /mnt/boot

# 5. Заполнить rootfs раздел (Debian + modules + WiFi):
sudo mount /dev/loop0p2 /mnt/rootfs
sudo tar xzf $BASE/debian-armel-squeeze-borzoi-configured.tar.gz -C /mnt/rootfs/
# 2.6.32 modules:
sudo tar xzf $BASE/built-modules/modules-2.6.32-pata.tar.gz -C /mnt/rootfs/
# 3.11.3 modules:
sudo tar xzf $BASE/built-modules/modules-3.11.3-p6slim-udcfix.tar.gz -C /mnt/rootfs/
# depmod для обоих:
sudo depmod -a -b /mnt/rootfs/ 2.6.32-pata 2>/dev/null
sudo depmod -a -b /mnt/rootfs/ 3.11.3-p6slim-udcfix 2>/dev/null
# WiFi конфиг:
sudo bash $BASE/wifi-config/install-wifi-config.sh /mnt/rootfs/
# Cacko chroot (если не вмещается — без него, только Debian):
# sudo tar xzf $BASE/cacko-qpe-chroot.tar.gz -C /mnt/rootfs/opt/cacko/ ...
sudo umount /mnt/rootfs
sudo losetup -d /dev/loop0

# 6. Сжать образ:
gzip -9 -k $IMG
cp ${IMG}.gz $BASE/sd-final-2.6.32-cacko-prod.img.gz
echo "DONE: $(ls -lh $BASE/sd-final-2.6.32-cacko-prod.img.gz)"
EOF
```

**Зависимости:** Трек A завершён (cacko-rootfs.img исправлен), D2  
**Сложность:** Medium  
**Без железа:** да  
**Оценка:** 2–3 часа

---

### D2. Написать финальный boot.cfg с двумя ядрами

**Структура `boot.cfg`** (обновить `sd-test-boot/boot/boot.cfg`):
```
# =================================================================
# Sharp Zaurus SL-C3100 — kexecboot boot menu
# Production build — 2026-05-07
# =================================================================

# --- ГЛАВНЫЙ ENTRY: Cacko 1.23 + 2.6.32 ---
title=Cacko 1.23 + 2.6.32-pata [MAIN]
kernel=/boot/zImage-2632-pata
initrd=/boot/initramfs.cpio.gz
root=/dev/mtdblock2 rootfstype=jffs2 rw rootwait
console=tty1 fbcon=rotate:1 init=/sbin/init

# --- SMOKETEST: Cacko NAND shell ---
title=Cacko NAND shell [debug]
kernel=/boot/zImage-2632-pata
initrd=/boot/initramfs.cpio.gz
root=/dev/mtdblock2 rootfstype=jffs2 rw rootwait
console=ttyS0,115200n8 init=/bin/sh

# --- DEBIAN armel + 2.6.32 ---
title=Debian armel + 2.6.32-pata [SSH/debug]
kernel=/boot/zImage-2632-pata
root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait
console=ttyS0,115200n8

# --- R&D: 3.11.3 + Debian ---
title=Debian armel + 3.11.3-p6slim-udcfix [R&D]
kernel=/boot/zImage-3113-udc
root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait
console=ttyS0,115200n8

# --- RECOVERY: 2.6.21 control baseline ---
title=2.6.21-poky-control [recovery]
kernel=/boot/zImage-2621-control
root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait
console=ttyS0,115200n8 init=/bin/sh
```

**Что делать конкретно:**
```bash
# На Mac:
cat > sd-test-boot/boot/boot.cfg << 'EOF'
[вставить содержимое выше]
EOF
# Скопировать ядра в sd-test-boot/boot/:
cp built-modules/zImage-2.6.32-pata sd-test-boot/boot/zImage-2632-pata
cp built-modules/zImage-3.11.3-p6slim-udcfix sd-test-boot/boot/zImage-3113-udc
cp codex-builds/zImage-2.6.21-poky-defconfig-control sd-test-boot/boot/zImage-2621-control
```

**Зависимости:** нет (независимо)  
**Сложность:** Easy  
**Без железа:** да  
**Оценка:** 30 минут

---

### D3. Собрать initramfs.cpio.gz для Cacko init wrapper

**Зачем:** Cacko `/sbin/init` запускается из NAND `mtdblock2` (jffs2). Нам нужен
initramfs-wrapper который монтирует devtmpfs, потом делает `switch_root` в Cacko.

```bash
# В VM (инструкция из devfs-fix/README.md):
ssh parallels@10.211.55.4 << 'EOF'
mkdir -p /tmp/initramfs/{bin,sbin,proc,sys,dev,newroot}

# Static busybox для armel:
apt-get download busybox-static:armel 2>/dev/null || \
  cp /media/psf/zaurus/cacko-oabi-rootfs/bin/busybox /tmp/initramfs/bin/
chmod +x /tmp/initramfs/bin/busybox

# Симлинки:
for cmd in sh mount umount mknod switch_root; do
  ln -sf busybox /tmp/initramfs/bin/$cmd
done

# Минимальные device nodes:
mknod /tmp/initramfs/dev/console c 5 1
mknod /tmp/initramfs/dev/null c 1 3

# init-скрипт:
cp /media/psf/zaurus/devfs-fix/init.sh /tmp/initramfs/init
chmod +x /tmp/initramfs/init

# Запаковать:
(cd /tmp/initramfs && find . | cpio -o -H newc | gzip -9) > \
  /media/psf/zaurus/sd-test-boot/boot/initramfs.cpio.gz
ls -lh /media/psf/zaurus/sd-test-boot/boot/initramfs.cpio.gz
EOF
```

**Проверить в QEMU** что initramfs правильно передаёт управление:
```bash
./qemu-build/qemu-9.1.3/build/qemu-system-arm \
  -M borzoi -m 64 \
  -kernel built-modules/zImage-2.6.32-pata \
  -drive if=ide,file=qemu-debian-rootfs.img,format=raw \
  -initrd sd-test-boot/boot/initramfs.cpio.gz \
  -append "console=ttyS0 root=/dev/sda rootfstype=ext2 rw rootwait init=/init" \
  -nographic 2>&1 | head -30
```

**Зависимости:** Трек A (A1–A5)  
**Сложность:** Easy  
**Без железа:** да  
**Оценка:** 1 час

---

### D4. Финальный MEMORY.md — обновление

**Что обновить в MEMORY.md:**

1. Секция «Статус ядер» — добавить `zImage-2.6.32-pata` как ✅ QEMU ГОТОВ
2. Секция «Следующие шаги» — обновить после завершения трека A/B
3. Таблица «Артефакты» — добавить все новые файлы трека D
4. Секция «Userspace» — добавить что cacko-rootfs.img исправлен

**Шаблон обновления:**
```markdown
## Update 2026-05-07 — Cacko init QEMU fixes

### Трек A: Cacko init в QEMU — ЗАВЕРШЁН ✅

Исправления в cacko-rootfs.img:
- /dev/ram1 → tmpfs mount (A1)
- /boot/usr.bin squashfs v2.1 → bind из c8x0-rootfs (A2)  
- /home jffs2 → ext2 loopback /boot/home.img (A3)
- /etc/fstab переписан под QEMU (A4)
- PCMCIA stab mock (A5)

Результат: `zaurus login:` в QEMU без железа.

### Трек B: QPe GUI в QEMU — [статус]
[заполнить после тестирования]

### Артефакты Трека D:
| Файл | Размер | Назначение |
|------|--------|-----------|
| `sd-final-2.6.32-cacko-prod.img.gz` | ~600 MB | Production SD для C3100 |
| `sd-test-boot/boot/initramfs.cpio.gz` | ~700 KB | initramfs wrapper для Cacko init |
| `sd-test-boot/boot/boot.cfg` | 1 KB | 5 boot entries |
```

**Зависимости:** все треки A, B, C  
**Сложность:** Easy  
**Без железа:** да  
**Оценка:** 30 минут

---

### D5. Верификация production образа в QEMU

**Обязательный шаг перед прошивкой железа:**

```bash
# Тест boot.cfg entry 1 (Cacko + 2.6.32 через initramfs):
./qemu-build/qemu-9.1.3/build/qemu-system-arm \
  -M borzoi -m 64 \
  -kernel sd-test-boot/boot/zImage-2632-pata \
  -initrd sd-test-boot/boot/initramfs.cpio.gz \
  -drive if=ide,file=qemu-debian-rootfs.img,format=raw \
  -append "root=/dev/sda rootfstype=ext2 rw rootwait console=ttyS0" \
  -nographic 2>&1 | tee qemu-logs/prod-verify.log

# Проверить:
grep -E "login:|panic|Error" qemu-logs/prod-verify.log | head -10

# Тест entry 2 (Debian + 2.6.32):
./run-qemu-borzoi.sh 2632-pata

# Тест entry 4 (Debian + 3.11.3):
./run-qemu-borzoi.sh 3113-fpe   # или аналогичный режим
```

**Чек-лист финального образа:**
- [ ] Все 4 boot entries корректно прописаны в boot.cfg
- [ ] zImage-2632-pata < 4 MB (входит в NAND mtd1 если нужно)
- [ ] modules-2.6.32-pata.tar.gz распакован в rootfs
- [ ] WiFi конфиг (`/etc/wpa_supplicant/wpa_supplicant.conf`) присутствует
- [ ] cacko-surgery скрипт доступен в rootfs (для железного прогона)
- [ ] initramfs.cpio.gz проходит в QEMU без kernel panic

**Зависимости:** D1 + D2 + D3  
**Сложность:** Easy  
**Без железа:** да  
**Оценка:** 1 час

---

## Сводная таблица

| ID | Трек | Задача | Сложность | Без железа | Зависит от | Оценка |
|----|------|--------|-----------|------------|-----------|--------|
| **A1** | A | /dev/ram1 → tmpfs в rc.rofilesys | Easy | ✅ Да | — | 0.5–1ч |
| **A2** | A | /boot/usr.bin squashfs v2.1 → bind-mount | Easy | ✅ Да | — | 0.5–1ч |
| **A3** | A | /home jffs2 → ext2 loopback | Easy | ✅ Да | — | 0.5–1ч |
| **A4** | A | /etc/fstab переписать под QEMU | Easy | ✅ Да | A3 | 15–30м |
| **A5** | A | PCMCIA stab mock + HDD skip | Easy | ✅ Да | A1,A3 | 30м |
| **A6** | A | Тест: полный Cacko init до login: | Medium | ✅ Да | A1–A5 | 1–3ч |
| **A7** | A | rc.qemu-compat hook (опционально) | Easy | ✅ Да | A6 | 30м |
| **B1** | B | Проверить/установить qte_fb_shim.so | Easy | ✅ Да | A6 | 30м |
| **B2** | B | QEMU framebuffer SDL + режим 2632-qpe | Easy | ✅ Да | B1 | 30м |
| **B3** | B | LD_LIBRARY_PATH + run-qpe.sh в rootfs | Easy | ✅ Да | B1,B2 | 30м |
| **B4** | B | Запуск QPe под 2.6.32 в QEMU (отладка) | Medium | ✅ Да | B1–B3 | 2–4ч |
| **B5** | B | QPe под 3.11.3 в QEMU (параллельно) | Easy | ✅ Да | B1 | 30м |
| **C1** | C | sharpsl_pm: проверка регистрации в QEMU | Easy | ⚠️ Частично | — | 30м |
| **C2** | C | pwrkey-longpress.sh тест в QEMU | Easy | ⚠️ Частично | — | 30м |
| **C3** | C | Звук OSS compat — аудит + пересборка | Easy/Med | ✅ Да | — | 1–2ч |
| **C4** | C | Обновить modules в debian-rootfs.img | Easy | ✅ Да | — | 30м |
| **D1** | D | Production SD образ (скрипт) | Medium | ✅ Да | A6, D2 | 2–3ч |
| **D2** | D | Финальный boot.cfg (5 entries) | Easy | ✅ Да | — | 30м |
| **D3** | D | initramfs.cpio.gz для Cacko init | Easy | ✅ Да | A6 | 1ч |
| **D4** | D | MEMORY.md финальное обновление | Easy | ✅ Да | A,B,C | 30м |
| **D5** | D | Верификация production образа в QEMU | Easy | ✅ Да | D1–D3 | 1ч |

**Итого:** ~16–22 часа (с учётом отладки в Треке B)  
**Критический путь (в порядке):** A1→A2→A3→A4→A5→A6→B1→B2→B3→B4→D3→D1→D2→D5→D4

---

## Быстрый старт (следующая сессия)

Трек A — первое что делать:

```bash
# 1. Смонтировать cacko-rootfs.img в VM и применить патчи A1–A5:
ssh parallels@10.211.55.4 'sudo losetup /dev/loop0 /tmp/cacko-rootfs.img && sudo mount /dev/loop0 /mnt/cacko'

# 2. Применить A1 (ram1 → tmpfs):
ssh parallels@10.211.55.4 'sudo sed -i "s|dd if=/dev/zero of=/dev/ram1.*|mount -t tmpfs -o size=4m tmpfs /dev|" /mnt/cacko/etc/rc.d/rc.rofilesys'

# 3. Применить A2 (/usr bind):
# ... (rsync из qpe-extract/c8x0-rootfs.public.1.23/)

# 4. Тест:
./run-qemu-borzoi.sh 2632-pata   # или специальный режим с cacko rootfs
```

Трек C можно делать параллельно — независим от A и B:
```bash
grep -E 'SND_OSS|SND_PCM_OSS|SND_MIXER_OSS' built-modules/config-3.11.3-p6slim-udcfix
```

---

_Составлен: 2026-05-07 · Проект: Sharp Zaurus SL-C3100 Revival · Только QEMU/VM/SSH_
