# FLASH_GUIDE — Sharp Zaurus SL-C3100 (borzoi)

Полная инструкция: что у нас есть, как подключить устройство, как прошить кастомное ядро, как откатиться, и как настроить периферию после загрузки.

Все артефакты собраны и лежат в `~/Downloads/cacko-c3100/`.

---

## 0. Inventory — что есть прямо сейчас

| Артефакт | Путь | Размер | Что это |
|---|---|---:|---|
| Кастомное ядро (full) | `built-modules/zImage-2.6.32` | 1.91 MB | 2.6.32 borzoi, все драйвера |
| Кастомное ядро (slim) | `built-modules/zImage-2.6.32-slim` | 1.82 MB | 2.6.32 borzoi, обрезанный, +libertas |
| Модули (slim) | `modules-2.6.32-borzoi-slim.tar.gz` | 1.5 MB | 134 .ko, готовы к раскладке в `/lib/modules/2.6.32/` |
| Cacko 1.23 распакованный | `cacko-extracted/` | ~36 MB | initrd.bin + tools.tar + updater.sh |
| NAND backup | `nand-restore/SYSTC310.DBK` | 132 MB | Полный дамп всех 4 партиций |
| kexecboot kit (ALARM) | `kexecboot/`, `sd-update-kexecboot/` | 1.5 MB | greguu r0 May2017 |
| SD-комплект (Cacko reflash) | `sd-update-slim/` | 36 MB | Заведомо устанавливает только сток Cacko |
| SD-комплект (kexecboot) | `sd-update-kexecboot/` | 1.5 MB | **Рекомендуемый путь** |
| SD-комплект (recovery) | `sd-recovery-dbk/` | 132 MB | NAND Flash Restore через SERVICE menu |
| Build env | Parallels VM `~/Parallels/Debian GNU Linux 12.6 ARM64.pvm` | — | `/home/parallels/linux-2.6.32/` |

---

## 1. Подключение Zaurus к Mac

Топология:
```
Mac  ──ssh──> Parallels VM (10.211.55.4) ──USB-net──> Zaurus (192.168.129.201)
              "zaurus-vm"                              "zaurus" (ProxyJump)
```

`~/.ssh/config` уже настроен: `Host zaurus` использует `ProxyJump zaurus-vm`. Команда `ssh zaurus` с Mac работает только при выполнении ВСЕХ условий:

1. **Parallels VM запущена** (Debian ARM64). Проверка с Mac:
   ```sh
   ssh zaurus-vm 'uptime'
   ```
2. **Zaurus подключён USB-кабелем к Mac** (стандартный sync-кабель)
3. **Parallels Desktop захватил USB-устройство Zaurus.** В Parallels: меню **Devices → USB & Bluetooth → Sharp Zaurus** (галочка). Без этого VM не видит устройство.
4. **Zaurus включён и USB-gadget активен.** В Cacko USB networking стартует при загрузке; в kexecboot/ALARM может потребоваться вручную.

Проверка в VM:
```sh
ssh zaurus-vm 'ip addr show usb0'
# Должно быть: usb0 ... inet 192.168.129.X/24 ...
```

Если `usb0 does not exist` — Parallels не пробросил USB. Дай Parallels claim устройство.

Когда `usb0` живой — `ssh zaurus` с Mac пройдёт через ProxyJump автоматически.

Cacko использует old dropbear → конфиг уже включает legacy-crypto:
`KexAlgorithms +diffie-hellman-group1-sha1`, `Ciphers +aes128-cbc`, `MACs +hmac-sha1`, `HostKeyAlgorithms +ssh-rsa`.

---

## 2. Способ A — переустановка Cacko через Maintenance Menu

**Статус: НЕ работает для обновления ядра.** Документировано здесь как baseline-recovery / expected-failure эксперимент.

Cacko `updater.sh` — закрытый бинарь, прошивающий kernel из `tools.tar`. Файл `zImage.bin` рядом он игнорирует. Запуск этой процедуры с нашим `zImage.bin` ≈ переустановка стокового Cacko 1.23 (2.4.20). Никакого продвижения.

Используй только если:
- Хочешь чисто восстановить Cacko 1.23 из заводского комплекта
- Решаешь экспериментально проверить (вдруг updater всё-таки берёт `zImage.bin`)

Процедура — см. `sd-update-slim/README.txt`. Краткая суть:
- Скопировать всё содержимое `sd-update-slim/` на FAT16 SD ≥256 MB.
- Maintenance Menu: AC out, battery 5 сек, battery in, **OK + power-on (внешний OK на крышке, держать)**, японское меню → **4 (Update)** → SD.

Если меню не появляется — пробуй D+M+Power (это уже другой, English SERVICE menu). Если оба отказывают — boot ROM не отвечает на твою комбинацию, физика-проблема.

---

## 3. Способ B — kexecboot (рекомендуется)

**Статус: проверено сообществом, есть publish C3100 boot evidence (greguu, danboid).**

### 3.1. Что это даёт

После установки в mtd1 будет лежать **kexecboot** — крошечный bootloader на базе 2.6.26-frankenstein. На старте устройства появится графическое меню «выбери kernel». kexecboot ищет `boot.cfg` и `zImage` на каждом разделе SD/CF и предлагает их к запуску.

Дальше любой апгрейд ядра — это просто **дроп `zImage` на SD/CF**, без записи в NAND. Брикнуть устройство больше нельзя (если только сама kexecboot прошивка не пройдёт криво — но даже тогда `SYSTC310.DBK` восстанавливает всё).

### 3.2. Установка kexecboot в NAND

См. `sd-update-kexecboot/README-LOCAL.txt`. Кратко:

```
1. Скопировать содержимое sd-update-kexecboot/ в корень FAT/ext2 SD.
2. Полное выключение Zaurus (battery out 5 сек), AC отключить.
3. Battery in, "Normal" position. AC ВСЁ ЕЩЁ отключён.
4. Зажать external OK (на крышке) и держать.
5. Воткнуть AC, нажать Power. OK не отпускать.
6. Серое японское меню → 4 → 3 (SD) или 4 (CF).
7. Прошивка ~30 сек, перезагрузка в kexecboot.
```

### 3.3. После установки kexecboot — загрузка нашего 2.6.32

1. На FAT-разделе SD/CF создать структуру:
   ```
   /zImage          (= built-modules/zImage-2.6.32-slim, переименовать)
   /boot.cfg        (см. ниже)
   ```

2. `boot.cfg`:
   ```
   LABEL=Linux 2.6.32 borzoi slim
   KERNEL=/zImage
   APPEND=root=/dev/mtdblock2 rootfstype=cramfs ro console=tty0
   ```
   `mtdblock2` = существующий Cacko cramfs root (не трогаем).

3. Положить SD в Z, перезагрузка → kexecboot menu → выбираем «Linux 2.6.32 borzoi slim» → kexec.

4. **Реальность первой загрузки:** Cacko Qtopia userspace в mtd2 собран под kernel 2.4.20. Драйверы / VFS / sysfs изменились между 2.4 и 2.6 — Qtopia скорее всего не поднимется без правки rootfs или своих модулей. Загрузка пройдёт до login console, но среда будет минимальной.

   Реалистичный путь — отдельный 2.6.32-совместимый rootfs (можно начать с Debian armel минимального tarball на microdrive partition или СD/CF). Это отдельная работа.

5. Альтернатива для проверки «kernel хотя бы стартует» — добавить в `boot.cfg`:
   ```
   APPEND=init=/bin/sh root=/dev/mtdblock2 rootfstype=cramfs ro
   ```
   Так получим минимум — exec /bin/sh из существующего Cacko (если 2.6.32 vs 2.4.20 ABI совместимы для глибца — обычно нет).

### 3.4. Раскладка наших модулей (когда дойдёшь до своего rootfs)

```sh
# на Mac:
scp ~/Downloads/cacko-c3100/modules-2.6.32-borzoi-slim.tar.gz zaurus:/tmp/

# на Zaurus (или в кросс-смонтированной rootfs):
cd /
tar xzf /tmp/modules-2.6.32-borzoi-slim.tar.gz
depmod -a 2.6.32   # на родном ARM
```

Получишь `/lib/modules/2.6.32/{kernel/...}`.

---

## 4. Откат — NAND Flash Restore из DBK

Если после прошивки kexecboot что-то пошло криво и kexecboot menu не появляется — восстанавливаем из бэкапа.

См. `sd-recovery-dbk/README.txt`. Кратко:
1. SD ≥256 MB, на корне один файл `SYSTC310.DBK`.
2. AC out, battery 5 сек, battery in, "Normal", AC out.
3. Зажать **D+M**, воткнуть AC, нажать Power.
4. English SERVICE / NAND DIAG menu (3 страницы).
5. Page 3/3 → пункт **10. NAND Flash Restore** → SD.
6. ~15 мин, перезагрузка в исходный Cacko 1.23.

---

## 5. Настройка периферии после загрузки нашего 2.6.32

Все драйверы — `=m` (модули). Грузим по необходимости. Список ключевых:

### 5.1. Wi-Fi WL-1100CF (Prism2 PCMCIA)

```sh
modprobe hostap_cs
# Карта определяется через PCMCIA pseudo-bus:
dmesg | tail -20    # должно быть hostap_cs: ... WL-1100CF
ifconfig wlan0 up
iwconfig wlan0 mode managed essid <SSID>
iwconfig wlan0 key <WEP>     # WPA2/AES Prism2 не умеет — открытая сеть или WEP
udhcpc -i wlan0
```

WPA-TKIP через `wpa_supplicant -Dwext -i wlan0 -c <conf>` тоже ок (драйвер hostap_cs ↔ WEXT API).

### 5.2. Wi-Fi Palm SD (Marvell 88W8385 → libertas)

```sh
modprobe libertas
modprobe libertas_sdio       # автоматически подтянет mmc_core, MMC_PXA
# firmware: положи /lib/firmware/libertas/sd8385_helper.bin и sd8385.bin
# (отдельно скачать; Marvell открытая публикация)
ifconfig wlan0 up           # имя интерфейса может отличаться
```

Карта — через SDIO transport на SD-слоте Zaurus (CONFIG_MMC_PXA встроен).

### 5.3. Bluetooth — DLink BT CF (BCM2035)

DLink BT CF — как правило UART-over-PCMCIA с BCM2035. Драйвер: `btuart_cs` (PCMCIA glue) + `bcm203x` (firmware loader для BCM2035) + ядро BT-стек.

```sh
modprobe bluetooth          # core
modprobe l2cap rfcomm
modprobe btuart_cs          # PCMCIA UART для BT-карт
modprobe bcm203x            # firmware loader
# вставить карту в CF слот
hciconfig hci0 up
hcitool scan
```

Если карта другая (HCI USB-CCS / serial-over-PCMCIA HCI без BCM-прошивки) — попробуй вместо `btuart_cs`:
- `bluecard_cs` (bluetooth Card via PCMCIA)
- `bt3c_cs` (3Com Bluetooth)
- `dtl1_cs` (Nokia DTL-1)

Все четыре собраны как модули.

### 5.4. Serial устройства — CF GPS, CF barcode reader

Любые serial-PCMCIA карты идут через `serial_cs` → создаются `/dev/ttyS{0..N}`:

```sh
modprobe serial_cs
# вставить CF GPS — появится /dev/ttyS1 или /dev/ttyS2
dmesg | tail -10            # подтвердит I/O port + IRQ
gpsd /dev/ttyS1            # для GPS
cat /dev/ttyS1             # для barcode reader (NMEA, ascii barcode)
```

USB-HID barcode reader (если у тебя HID-режим, не serial):
```sh
modprobe usbhid             # или CONFIG_USB_HID — он =m, его подсунет hub
# barcode появится как /dev/input/eventX, читай через evdev
```

### 5.5. SD/CF storage, microdrive (4 GB internal)

`BLK_DEV_IDECS=y` в build → microdrive автоматически как `/dev/hda`. SD/CF тоже автомонтируются через `pcmcia_pxa2xx` + ide-cs / mmc.

---

## 6. Полезные напоминания

- **Не экспериментируй с прошивкой пока Z не подтверждает что-то по `ssh zaurus`.** Сейчас USB не пробрашивается / Z выключен.
- **Снимай свежий NAND backup** до новой попытки — текущий DBK от 2026-05-04 00:12, после первого reflash он уже устареет.
- **Build env в VM сохрани snapshot'ом Parallels** — иначе при следующем reboot хоста может потеряться суспендированное состояние.
- **kexec-loaded ядро из Cacko-userspace** на 2.4.20 — отдельная история, не делал. ALARM userspace или Debian armel — да, есть.

---

## 6.5. USB networking — Zaurus прямо к Mac (без VM)

**TL;DR: после загрузки 2.6.32 + `modprobe g_ether` Mac увидит Zaurus как стандартный сетевой интерфейс БЕЗ установки драйверов или VM.**

### Почему сейчас нужен VM

Cacko 2.4.20 использует **Sharp-специфичный USB protocol** — предок CDC. Linux умеет говорить с ним через драйвер `usbnet` + `zaurus.ko`. macOS такого драйвера не имеет → текущая топология идёт через Parallels Linux VM, у которой `zaurus.ko` встроенно.

### Что меняется в 2.6.32

В нашей сборке (проверено `grep ETH .config`):

```
CONFIG_USB_ETH=m              ← gadget driver (g_ether)
CONFIG_USB_ETH_RNDIS=y        ← RNDIS добавлен в g_ether
CONFIG_USB_GADGET_PXA27X=y    ← UDC контроллер C3100
```

В 2.6.32 `g_ether` при наличии и `USB_ETH_RNDIS=y`, и базового CDC собирается **dual-config**: первый конфиг — RNDIS, второй — CDC-ECM. Хост подключается к тому, который поддерживает:
- **macOS (любой современный, ≥10.15 / Apple Silicon)** → CDC-ECM нативно через встроенный `AppleUSBCDCECMData` kext
- **Linux** → CDC-ECM через `cdc_ether` (стандарт ядра)
- **Windows ≥10** → RNDIS нативно

То есть после `modprobe g_ether` на Z один и тот же Zaurus работает с Mac/Linux/Windows без drivers.

### Команды на Zaurus

```sh
modprobe g_ether            # default = RNDIS+CDC dual-config
ifconfig usb0 192.168.129.201 netmask 255.255.255.0
# или DHCP server, если хочешь чтобы Z раздавал IP:
udhcpd /etc/udhcpd.conf
```

Для жёсткой ECM-only (если на Mac путаница):
```sh
modprobe g_ether use_eem=0   # disable EEM попытки
# или пересобрать с CONFIG_USB_ETH_RNDIS=n
```

### Команды на Mac

```sh
ifconfig | grep -A3 en       # появится новый en{N} интерфейс
# обычно DHCP клиент берёт IP сам; если статика:
sudo ifconfig enX 192.168.129.100 netmask 255.255.255.0
ping 192.168.129.201
ssh root@192.168.129.201
```

После этого VM-промежуток не нужен. `~/.ssh/config` можно упростить — убрать `ProxyJump zaurus-vm` из `Host zaurus`. (Оставить только `HostName 192.168.129.201`.)

### При первой загрузке

USB networking может не подняться сам — Cacko стартовал zaurus-протокол, наш 2.6.32 — нет. Решения:
1. **Через kexecboot menu** добавить параметр загрузки `init=...` с автозагрузкой `/etc/init.d/usbnet` или эквивалента
2. Прописать `g_ether` в `/etc/modules` нового rootfs
3. На время отладки — заходить через CF/serial console (если есть serial-CF), или через PCMCIA Wi-Fi (`hostap_cs`)

---

## 6.6. Пакеты и репозитории — что живо в 2026

**Короткий ответ:** все исторические Zaurus-репозитории мертвы. Не настраивай `/etc/ipkg.conf` против внешних URL — все умерли. Используй Debian armel.

### Состояние известных репов (2026-05-04)

| Имя | URL | Статус |
|---|---|---|
| Cacko home info | `my-zaurus.narod.ru/cacko.html` | HTTP 200 (статика, не feed) |
| Cacko feed mirrors | `web.mol.ru`, `cacko.biz/feed`, `feed.openzaurus.org` | **Dead DNS / 404** |
| OESF Cacko-Crow archive | `oesf.org/repository/websites/cacko-crow/` | HTTP 403 index, файлы доступны через форум-ссылки — **read-only архив, не feed** |
| Ångström feeds | `feeds.angstrom-distribution.org` | **Dead DNS** (Wayback 2014 snapshot 200) |
| Killefiz Software Index | `killefiz.de/zaurus/` | **Dead DNS** (Wayback only). Был каталог, не feed |
| ALARM v5 official | `os.archlinuxarm.org/armv5/` | **HTTP 404** — ARMv5 dropped февраль 2022 |
| ALARM v5 community snapshot | `tardis.tiny-vps.com 2022.01.08_arm/` (через OESF mirror) | Замороженный snapshot 2022, ещё работает как `wget`-источник |
| **Debian armel — bookworm/trixie** | `ftp.debian.org/debian/dists/.../binary-armel/` | **HTTP 200, актуальный**. Полный современный userspace |

### Рекомендуемый workflow

**Не возись с ipkg.** Бери Debian armel.

1. **Bootstrap Debian armel в VM** (двухстадийный):
   ```sh
   sudo apt install -y debootstrap qemu-user-static
   sudo debootstrap --foreign --arch=armel bookworm /tmp/zrootfs http://deb.debian.org/debian
   sudo cp /usr/bin/qemu-arm-static /tmp/zrootfs/usr/bin/
   sudo chroot /tmp/zrootfs /debootstrap/debootstrap --second-stage
   # настройка fstab, hostname, network — внутри chroot
   sudo tar czf /tmp/debian-armel-borzoi.tar.gz -C /tmp/zrootfs .
   ```

2. **Перенос на Zaurus** (через kexecboot rootfs partition или microdrive):
   ```sh
   # на Mac: scp tarball на Z или на CF/SD
   scp zaurus-vm:/tmp/debian-armel-borzoi.tar.gz ~/Downloads/cacko-c3100/
   # на Z: распаковать в ext4-раздел microdrive
   ```

3. **На Z после загрузки Debian armel:**
   ```sh
   apt update
   apt install whatever-you-want
   ```
   Полный современный userspace, поддерживается до конца Debian trixie.

### Cacko package archive (если понадобятся старые .ipk-ы для Qtopia)

Скачай OESF архив целиком в локальную папку:
```sh
wget -r -np -nH --cut-dirs=3 https://www.oesf.org/repository/websites/cacko-crow/
# в Cacko на Z:
echo "src/gz local file:///mnt/cacko-archive" >> /etc/ipkg.conf
ipkg update
ipkg install <package>
```

Это путь на случай если ты хочешь жить в Cacko + ставить какие-то Qtopia-пакеты.

### Конкретные ссылки

- [Cacko ROM home (narod.ru)](https://my-zaurus.narod.ru/cacko.html)
- [OESF Cacko-Crow archive](https://www.oesf.org/repository/websites/cacko-crow/)
- [Debian wiki: ArmEabiHowto](https://wiki.debian.org/ArmEabiHowto)
- [Debian wiki: QemuUserEmulation](https://wiki.debian.org/QemuUserEmulation)
- [Debian armel binary index](http://ftp.debian.org/debian/dists/trixie/main/binary-armel/)

---

## 6.8. Совместимость Cacko 1.23 rootfs с Linux 2.6.32

### TL;DR

**Cacko cramfs rootfs (mtd2) НЕ заработает с нашим 2.6.32 ядром без переделки.** Используй Debian armel как параллельный rootfs на microdrive/CF — это и быстрее, и проще, чем reverse-engineering Sharp-формата.

### Почему

1. **`initrd.bin` — Sharp proprietary container.** Magic `SHARP!1.20`. Не cramfs, не ext2, не gzip-tar. Никакой публичной утилиты для распаковки нет. `mount -o loop` не работает. То же самое с `tools.tar` и `updater.sh` — все обёрнуты в этот формат.
2. **Cacko 1.23 = эпоха devfs.** Сборка 2005-2006, kernel 2.4.20. Девайс-нодинг через **devfs/devfsd**. Devfs удалён из mainline в 2.6.18 (август 2006). Наш 2.6.32 (декабрь 2009) его уже не содержит — `CONFIG_DEVFS_FS` отсутствует в Kconfig.
3. **Что произойдёт при попытке загрузить 2.6.32 + Cacko cramfs (mtd2) как root:**
   - Kernel стартует, mount cramfs ро на /, exec /sbin/init
   - `/dev/console` отсутствует (devfs пуст, статических нодов в Cacko cramfs скорее всего нет)
   - init не может открыть консоль → KERNEL PANIC: `Unable to open initial console: -ENOENT`
   - Если повезло и в Cacko есть статический `/dev/console` — init запустится, но дальше Qtopia/init.d стартует `devfsd`, его нет → каскадный завал
4. **Theoretical fix через mdev/udev injection** в Cacko rootfs — потребует:
   - Получить writable копию rootfs (mtd2 read-only cramfs)
   - Конвертировать в ext4
   - Вписать `/sbin/mdev` или удев в S00-startup
   - Поправить `/etc/fstab` (убрать `devfs /dev devfs`)
   - Уговорить Sharp-specific scripts работать с современной файловой структурой
   
   Объём работы — недели. Намного проще запустить параллельный rootfs.

### Решение — Debian armel

**Почему Debian armel:**
- `armel` baseline = ARMv4T + EABI soft-float — точно подходит PXA270
- Активно поддерживается в bookworm и trixie (HTTP 200, проверено)
- `debootstrap` создаёт полноценный chroot — стандартный, документированный путь
- userspace модерн, имеет современный wpa_supplicant, OpenSSL и т.д.

**Версия Debian:**
- **Squeeze (Debian 6, 2011)** — выбран как primary baseline. Pre-systemd, sysvinit, glibc 2.11, gcc 4.4. Отлично подходит для 64 MB RAM. Доступен через `archive.debian.org/debian` (key signing уже истекли, нужен `--no-check-gpg`)
- **Wheezy/Jessie** — fallback если squeeze не качается
- **Bookworm/Trixie** — самые свежие, но systemd хочет ≥80 MB resident (на 64 MB RAM Zaurus борьба за ОЗУ)

### Двухстадийный bootstrap (выполняется в нашей VM сейчас)

```sh
# Stage 1 (выполнено как фоновая задача, ID b8nt1wnzh):
sudo debootstrap --no-check-gpg --foreign --arch=armel squeeze \
     /home/parallels/debian-armel-stage \
     http://archive.debian.org/debian

# Stage 2 (после stage 1):
sudo cp /usr/bin/qemu-arm-static /home/parallels/debian-armel-stage/usr/bin/
sudo chroot /home/parallels/debian-armel-stage /debootstrap/debootstrap --second-stage

# Tar:
sudo tar czf /home/parallels/debian-armel-squeeze-borzoi.tar.gz \
     -C /home/parallels/debian-armel-stage .
```

### На Zaurus после kexecboot

Для запуска Debian вместо Cacko из kexecboot menu:

1. **Подготовить ext4-раздел на microdrive** (4 GB internal):
   ```sh
   # на Z, или на mac когда USB подключишь:
   parted /dev/hda   # cfdisk /dev/hda
   # создать ext4-раздел /dev/hda1
   mkfs.ext4 /dev/hda1
   ```

2. **Раскатать Debian rootfs:**
   ```sh
   mount /dev/hda1 /mnt
   tar xzf /tmp/debian-armel-squeeze-borzoi.tar.gz -C /mnt/
   # положить наши модули рядом:
   tar xzf /tmp/modules-2.6.32-borzoi-slim.tar.gz -C /mnt/
   ```

3. **Добавить в kexecboot `boot.cfg` (на FAT-разделе SD/CF):**
   ```
   LABEL=Debian armel squeeze on hda1
   KERNEL=/zImage
   APPEND=root=/dev/hda1 rootfstype=ext4 rw console=tty0
   ```

4. **Выбираешь в kexecboot menu → загружается Debian armel + наше 2.6.32 ядро.**

### Скрипты в комплекте

- `~/Downloads/cacko-c3100/modules-load.sh` — auto-load модулей (Wi-Fi, BT, serial, USB gadget) после первой загрузки. Положить на новый rootfs в `/etc/init.d/` или вызвать вручную.

### wpa_supplicant

В Cacko 1.23 rootfs он есть — версия **0.4.x** (старая). Поддерживает только драйверы `wext`/`hostap` и WEP/WPA-TKIP. Для WPA2-AES нужен ≥0.5.x.

В Debian armel squeeze:
```sh
apt install wpasupplicant   # 0.6.10 — поддержка WPA2 + wext
```

Для нашего hostap_cs (Prism2) — `wext` driver:
```ini
# /etc/wpa_supplicant/wpa_supplicant.conf
ctrl_interface=/var/run/wpa_supplicant
network={
    ssid="ZAURUS-LINK"
    key_mgmt=NONE       # open network from m5-zaurus-ap (или WPA-TKIP по нашему mode)
}
```

```sh
wpa_supplicant -B -Dwext -iwlan0 -c /etc/wpa_supplicant/wpa_supplicant.conf
udhcpc -i wlan0
```

Prism2 не умеет AES → если AP на M5Stack вернуть `WPA_AUTH_PSK` + `TKIP` (как в коде [m5-zaurus-ap/src/main.cpp](Documents/m5-zaurus-ap/src/main.cpp:74)), то:
```ini
network={
    ssid="ZAURUS-LINK"
    psk="..."
    proto=WPA
    key_mgmt=WPA-PSK
    pairwise=TKIP
    group=TKIP
}
```

---

## 6.9. Быстрое тестирование без риска для устройства

Цель — итерация ядро/rootfs **без перезаписи NAND**, без потери baseline (Cacko в NAND как fallback). Четыре варианта по приоритету:

### Вариант 1 (рекомендуется): kexecboot + SD-карта

После установки kexecboot в NAND (раздел 3 этого guide) Z всегда стартует в kexecboot menu. Каждый цикл итерации:

1. На Mac/VM меняешь `zImage` или rootfs-tarball
2. Копируешь на SD/CF
3. Вставляешь в Z, перезагружаешь
4. В kexecboot menu выбираешь нужный entry
5. Если упало — извлекаешь SD, перезагружаешь → kexecboot снова показывает menu, выбираешь NAND fallback

NAND не пишется НИ В ОДНОЙ итерации после первой kexecboot прошивки.

**SD структура — `~/Downloads/cacko-c3100/sd-test-boot/` (готова):**

```
sd-test-boot/                  ← всё в КОРЕНЬ FAT16-раздела SD
├── zImage                     ← 2.6.32-slim
├── boot.cfg                   ← 5 menu entries (smoketest + Debian armel варианты)
└── README.txt                 ← подробная инструкция как писать на SD
```

`boot.cfg` содержит entries:
1. **smoketest**: загрузка с Cacko cramfs, `init=/bin/sh` — проверяет что ядро вообще стартует и LCD/console живы
2. **Debian armel на SD p2**: rootfs на втором разделе SD
3. **Debian armel на microdrive (hda1)**: rootfs на встроенном 4 GB
4. **Debian armel на CF (sda1)**: rootfs на CF-карте
5. **NFS root** (закомментирован): см. вариант 4 ниже

Команды записи на SD на Mac:
```sh
diskutil list                    # найди /dev/diskN твоей SD
diskutil unmountDisk /dev/diskN
diskutil eraseDisk MS-DOS ZAURUS MBR /dev/diskN
cp ~/Downloads/cacko-c3100/sd-test-boot/* /Volumes/ZAURUS/
sync
diskutil unmountDisk /dev/diskN
```

### Вариант 2 (быстрее всего, до устройства не доходим): qemu-arm chroot в VM

Полезен для проверки что `wpa_supplicant.conf`, init-скрипты, `modules-load.sh` синтаксически работают, что rootfs-tarball распаковывается чисто. **Не тестирует ядро 2.6.32 и hardware** — только userspace.

После debootstrap (см. 6.8) в VM:

```sh
# В нашей VM (binfmt-misc qemu-arm уже зарегистрирован):
ssh zaurus-vm
sudo chroot /home/parallels/debian-armel-stage /bin/bash
# теперь ты в armel chroot, qemu-arm-static прозрачно эмулирует ARM
file /bin/bash             # ARM EABI5
uname -m                   # qemu pretends armv7l (host kernel ABI)
apt update                 # archive.debian.org → squeeze
apt install wpasupplicant openssh-server
exit
```

Чем тестируется:
- ✅ Все armel-binaries запускаются (можно проверить .ko можно `modinfo` через qemu)
- ✅ apt и пакетная установка работают
- ✅ Скрипты, init-уровни
- ❌ Драйверы (нет нашего ядра в qemu)
- ❌ Hardware (нет железа)
- ❌ ABI 2.6.32 (qemu эмулирует через нативный 6.1 ядро хоста)

### Вариант 3: chroot Debian с SD на живом Cacko (промежуточный)

Загрузить Z в Cacko (NAND), вставить SD с распакованной Debian armel rootfs, выполнить `chroot /mnt/sd /bin/bash`. Получишь Debian userspace на Cacko **2.4.20 ядре**.

```sh
# на Z (Cacko 2.4.20):
mount /dev/mmcblk0p1 /mnt
chroot /mnt /bin/bash
# теперь armel + 2.4.20 kernel (не 2.6.32!)
apt install wpasupplicant   # будет ругаться на старое ядро, но базовое userspace ок
```

Чем тестируется:
- ✅ rootfs распаковался верно, библиотеки совместимы
- ✅ старое ядро + новое userspace частично работает
- ❌ Не тестирует наше 2.6.32 ядро
- ❌ Многие новые программы откажутся (требуют sysfs / cgroups / etc post-2.4)

### Вариант 4: NFS root — итерация без записи на SD

Самый быстрый цикл «правка на Mac → boot на Z». Z грузится с kexecboot, ядро монтирует rootfs по NFS прямо с Mac. Файлы меняются на Mac, на Z видны мгновенно без перезаписи SD.

**Подготовка на Mac:**

```sh
# 1. Распакуй Debian armel rootfs в локальную директорию:
mkdir -p /srv/zaurus-rootfs
sudo tar xzf ~/Downloads/cacko-c3100/debian-armel-squeeze-borzoi.tar.gz -C /srv/zaurus-rootfs

# 2. Включи NFS-сервер на Mac:
sudo nfsd enable
echo "/srv/zaurus-rootfs -alldirs -mapall=root -network 192.168.129.0 -mask 255.255.255.0" | sudo tee -a /etc/exports
sudo nfsd restart
sudo nfsd checkexports

# 3. На Mac в /etc/exports должно быть видно через showmount:
showmount -e
```

**На Z в kexecboot:**

В `boot.cfg` раскомментируй entry 5 «NFS root». Параметры ядра:
```
root=/dev/nfs nfsroot=192.168.129.100:/srv/zaurus-rootfs ip=dhcp
```

(IP `192.168.129.100` — то что Mac получит через USB-gadget link от Z).

Чем тестируется:
- ✅ Полная итерация: правка на Mac → reboot Z → новое поведение
- ✅ Реальное 2.6.32 ядро + реальное hardware
- ✅ Файлы в `/srv/zaurus-rootfs` ↔ rootfs на Z синхронны
- ❌ Требует отлаженный USB-gadget networking сразу при boot (не всегда стартует автоматически в нашем 2.6.32 без modules-load — chicken-and-egg для NFS root)
- Workaround: использовать PCMCIA Wi-Fi (hostap_cs) или CF Ethernet адаптер — оба загружаются раньше в pcmcia subsystem

### Рекомендация по последовательности

1. **Стартуем с smoketest** (kexecboot menu, entry 1) — kernel + console
2. Если smoketest жив → `chroot Debian armel в VM` (вариант 2) — проверить tarball
3. После 2 → собрать SD с Debian (entry 2 в boot.cfg)
4. Когда Debian запустился — настроить wpa_supplicant, hostap_cs, остальные модули
5. NFS root (вариант 4) — для последующих быстрых итераций конфигурации

---

## 6.10. Hybrid: Cacko rootfs + 2.6.32 kernel + OABI compat

Альтернатива «полностью своему Debian armel» — оставить **Cacko 1.23 jffs2 rootfs (mtd2) на месте**, поднять его на нашем **новом 2.6.32 ядре**. Старый Cacko-софт продолжит работать, ядро — современное.

Возможно благодаря трём флагам в текущем kernel (`zImage-2.6.32-hybrid`):
- **`CONFIG_AEABI=y`** — kernel внутри EABI
- **`CONFIG_OABI_COMPAT=y`** — kernel также принимает OABI syscalls (Cacko binaries — OABI)
- **`CONFIG_DEVTMPFS_MOUNT=y`** — kernel сам монтирует `devtmpfs` на `/dev` ДО запуска init и автоматически создаёт device-нодики (компенсация отсутствия devfs из 2.4.20)

### Что нового про Cacko rootfs из исследования DBK

`SYSTC310.DBK` — Sharp proprietary container, header `[I]JFFS2TOP:` подтверждает, что внутри **JFFS2** для всех 4 партиций (не cramfs!). Что важно:

- mtd2 «root» = **JFFS2**, **read-write** (можно править после первого boot)
- mtd1 «smf» = `kernel + gzipped initrd`, упакованные Sharp-форматом (вот почему mtd1 раздельно нельзя dd'ить)
- В `boot.cfg` правильный `rootfstype=jffs2`, **не** cramfs (моя прошлая ошибка)

Чисто извлечь mtd2 jffs2 из DBK без специальных Sharp tools не получается — header формата `[I]JFFS2TOP:` не описан публично. Поэтому глубокий offline-анализ Cacko init.d / inittab невозможен; смотрим уже на boot'е устройства.

### Три уровня сложности hybrid-схемы

#### Уровень 1 — без initramfs (попробовать первым)

Самый простой путь: kexecboot загружает только `zImage`, kernel сам монтирует `mtd2` jffs2, exec `/sbin/init` Cacko.

`boot.cfg` entry (уже в `sd-test-boot/boot.cfg`):

```
LABEL=Hybrid: Cacko mtd2 + 2.6.32 (no initramfs, devtmpfs only)
KERNEL=/zImage
APPEND=root=/dev/mtdblock2 rootfstype=jffs2 ro console=tty0
```

Что произойдёт:
1. Kernel стартует, инициализирует PXA, NAND, MTD
2. Mount `mtdblock2` jffs2 как rootfs
3. **DEVTMPFS_MOUNT** автоматически монтирует `devtmpfs` на `/dev` и создаёт `console`, `null`, `tty`, `mtdblock0..3`, `mmcblk*`, `sda`, `hda`, etc.
4. Exec `/sbin/init` Cacko (busybox-init, OABI binary — работает через OABI_COMPAT)
5. Cacko init читает `/etc/inittab`, запускает `/etc/init.d/rc.sysinit` и далее
6. **Точки потенциального завала:**
   - Скрипт `mount -t devfs devfs /dev` → fails (devfs нет), but devtmpfs уже там
   - Запуск `devfsd` → command not found (devfsd нет в наших модулях)
   - Любой Cacko-specific kernel module (`sharp_pm.ko`, `apm.ko` и т.п.) — наших нет
   - Apps опирающиеся на `/proc/sharp_*` — Sharp procfs entries отсутствуют
7. Если init не делает `set -e` — boot продолжится с warning'ами; X/Qtopia может не подняться, но получим login console

**Если получили login console — успех.** Если init умирает раньше — переходим на уровень 2.

#### Уровень 2 — с initramfs wrapper

Когда первого уровня не хватает: control over /dev population, mount sequence, env-vars до запуска Cacko init. Делается через initramfs.cpio.gz.

Файлы: `~/Downloads/cacko-c3100/devfs-fix/`:
- `init.sh` — `/init` для initramfs (готов; делает proc/sys/dev/mdev mount → mount mtd2 → switch_root)
- `README.md` — пошаговая сборка cpio.gz

Команды сборки initramfs.cpio.gz (выполнять в нашей VM):

```sh
ssh zaurus-vm '
mkdir -p /tmp/initramfs/{bin,sbin,proc,sys,dev,newroot}
'
scp ~/Downloads/cacko-c3100/devfs-fix/init.sh zaurus-vm:/tmp/initramfs/init
ssh zaurus-vm '
chmod +x /tmp/initramfs/init
echo "123wert" | sudo -S chroot /home/parallels/debian-armel-stage \
                  apt-get install -y busybox-static 2>&1 | tail -3
echo "123wert" | sudo -S cp /home/parallels/debian-armel-stage/bin/busybox \
                            /tmp/initramfs/bin/busybox
cd /tmp/initramfs/bin && for c in sh mount mknod mdev switch_root chroot; do ln -sf busybox $c; done
echo "123wert" | sudo -S mknod -m 622 /tmp/initramfs/dev/console c 5 1
echo "123wert" | sudo -S mknod -m 666 /tmp/initramfs/dev/null    c 1 3
(cd /tmp/initramfs && find . | cpio -o -H newc | gzip -9) > /tmp/initramfs.cpio.gz
ls -lh /tmp/initramfs.cpio.gz
'
scp zaurus-vm:/tmp/initramfs.cpio.gz ~/Downloads/cacko-c3100/sd-test-boot/initramfs.cpio.gz
```

`boot.cfg` entry:

```
LABEL=Hybrid: Cacko mtd2 + 2.6.32 + initramfs wrapper
KERNEL=/zImage
INITRD=/initramfs.cpio.gz
APPEND=root=/dev/mtdblock2 rootfstype=jffs2 ro console=tty0 init=/init
```

#### Уровень 3 — патчить Cacko jffs2 (после первого boot, опционально)

После успешного запуска уровня 1 или 2: mtd2 jffs2 read-write. Можно прямо на устройстве:
- mount remount rw: `mount -o remount,rw /dev/mtdblock2 /`
- Удалить failing devfsd-вызовы из Cacko init.d
- Добавить `/etc/init.d/modules-load` с нашими модулями (hostap_cs, libertas, etc.)
- Перенастроить `/etc/inittab` чтобы не запускать Sharp-specific tty

Это «полу-Cacko» — старая Qtopia + новые модули. Долгосрочно сложно поддерживать, но как промежуточный шаг — норм.

### Что взять, чего избегать

✅ **Брать hybrid если:**
- Хочешь сохранить Cacko Qtopia UI / приложения с минимумом усилий
- Мы достигаем уровня 1 (зашёл в login без падения init)

❌ **НЕ брать hybrid если:**
- Cacko init умирает на чём-то фундаментальном (sharp_pm и подобное)
- Нужен современный wpa_supplicant, openssl 3.x, etc — Cacko 2005-2006 lib stack не вытянет
- Нужно гонять 2026-современные приложения

В таком случае — переключение на чистый Debian armel rootfs (раздел 6.8).

---

## 7. Что точно НЕ работает (стенки прошлой сессии)

- `eraseall + writerominfo + dd` в `/dev/mtdblock1` руками из Cacko: layout mtd1 ("smf") неизвестен (kernel + initrd + padding + trailer?), без точного offset любая запись = риск частичного брика.
- `kexec_load` syscall в Cacko 2.4.20: его в этом ядре нет (kexec появился в 2.6.13+).
- Подмена `zImage.bin` рядом с Cacko `updater.sh` (Способ A): пробовалось в прошлой сессии, эффекта не дало.

Используем kexecboot — проверенный community-путь.
