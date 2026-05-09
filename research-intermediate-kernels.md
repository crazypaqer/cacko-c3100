# Промежуточные ядра 2.6.21 → 3.11.3 для Sharp Zaurus SL-C3100 (borzoi)

Дата: 2026-05-08. Цель — найти community-портированные ядра между 2.6.21 (Sharp OEM) и нашим 3.11.3, особенно те, что подтверждённо собирались/работали на железе SL-C3100.

## TL;DR

| Версия | Источник | Patches (поверх vanilla) | Тип патчей | HW-tested? |
|--------|----------|--------------------------|------------|------------|
| 2.6.21 | Sharp OEM / OE `linux-rp` | --- | OEM | да (Cacko) |
| 2.6.23 | OE `obsolete/linux-rp-2.6.23` | (small set, см. ниже) | hw drivers | вероятно |
| 2.6.24 | OE `obsolete/linux-kexecboot-2.6.24` + `linux-rp-2.6.24` | spitz/, defconfig | hw drivers | да (Adami) |
| 2.6.25/26 | OE `obsolete/linux-kexecboot-2.6.26` + `linux-rp-2.6.26` | `spitz_h_rewrite.patch`, `sharpsl-rc-r1.patch` и др. | hw drivers | да (Adami) |
| 2.6.29 | OE `obsolete/linux-kexecboot-2.6.29` | **только OMAP**, для spitz нет | --- | НЕТ |
| 2.6.32 | OE `recipes/linux/linux-kexecboot-2.6.32` | **только OMAP3** | --- | НЕТ (mainline-OE!) |
| 2.6.33 / 2.6.35 / 2.6.36 | OE git mainline (Adami commits) | defconfig + patchset | hw drivers | да (Adami, mailing list) |
| 2.6.37 | OE `obsolete/linux-kexecboot-2.6.37` | nanonote only | --- | НЕТ |
| **2.6.38** | OE `recipes/linux/linux-kexecboot-2.6.38` | **0 патчей** (только stable .2 + defconfig) | --- | очень вероятно (Adami maintainer) |
| **2.6.39** | OE `recipes/linux/linux-kexecboot-2.6.39` | **0 патчей** (только stable .4 + defconfig) | --- | очень вероятно (Adami maintainer) |
| **3.2.18** | LinuxPDA prebuilt installkit | OE Yocto Danny stack | + f2fs backport | **ДА** (Adami releases) |
| 3.4.y | LinuxPDA prebuilt installkit | OE Yocto Danny + f2fs | + f2fs backport | **ДА** (Adami releases) |
| 3.5 | greguu/linux-3.5-borzoi | vanilla только | --- | unconfirmed |
| **3.10.y** | LinuxPDA prebuilt installkit | OE Yocto Danny + f2fs | + f2fs backport | **ДА** (Adami releases) |
| meta-handheld 3.10/3.14/3.17 | OE meta-handheld layer | .cfg/.scc или defconfig+patches | hw cleanup, размер | косвенно (maintainer Adami) |
| **3.11.3** | greguu/linux-3.11.3-borzoi v0.2..v0.4 | ~8 файлов (мини-patchset) | hw drivers (LED, USB, sharp_param fix) | **ДА** (forum + release notes) |
| 4.2.3 | greguu/linux-4.2.3-c3x00 | 3 commits (LED/logo) | cosmetic | **ДА** (ALARM forum) |
| **4.4** | greguu/linux-4.4-cxx00 | 8 commits (mmc, cpufreq, USB, LED) | hw fixes | **ДА** (TheWalt forum) |

**Главный ответ на ключевой вопрос:** да, такие версии есть. Лучшие референсы — **2.6.39** (OE mainline-only, ноль out-of-tree патчей) и **3.10.y из meta-handheld Yocto Danny** (LinuxPDA prebuilt, прямо тестировался Andrea Adami на spitz/c7x0). Для нашего 2.6.32 порта это означает, что весь out-of-tree набор ядра 2.6.32 — историческая случайность отсутствия рецепта в OE: кода mach-pxa/spitz.c в самом mainline 2.6.32 уже хватало для борзоя, и патчи такого размера, как у нас (10+) не нужны.

---

## Детали по версиям

### 2.6.21 — Sharp OEM (baseline)

- Это наш текущий стабильный baseline на железе (Cacko).
- В OE: `linux-rp_2.6.21*` и `linux-kexecboot-2.6.21-hh20`.
- `linux-kexecboot-2.6.21-hh20/` в OE содержит ТОЛЬКО iPAQ/HTC (asus620, h3600..h5000, htc*, magician, rx*) — НЕТ spitz/borzoi/akita. Отсюда → OE для borzoi на 2.6.21 базируется на `linux-rp_2.6.21.bb`, а не kexecboot.
- URL: https://github.com/openembedded/openembedded/tree/master/recipes/obsolete/linux/linux-kexecboot-2.6.21-hh20

### 2.6.23 / 2.6.24 / 2.6.25+rc / 2.6.26 — OE linux-rp + linux-kexecboot

OE `recipes/obsolete/linux/` содержит:
- `linux-rp-2.6.23/`
- `linux-rp-2.6.24/`
- `linux-rp-2.6.25+2.6.26-rc4/`
- `linux-rp-2.6.26/`
- `linux-kexecboot-2.6.24/spitz/defconfig` (отдельный defconfig, патчи общие сверху)
- `linux-kexecboot-2.6.26/spitz/defconfig` + `linux-kexecboot-2.6.26/akita/defconfig`

`linux-rp-2.6.26/` патчи (включая то, что применяется к spitz):
- `spitz_h_rewrite.patch` — переписать spitz_h header (mach-зависимый)
- `sharpsl-rc-r1.patch` — поддержка Sharp CE-RH2 на spitz
- `pxafb.patch`, `pxa_fb_overlay.patch` — pxafb fixes
- `pxa-serial-hack.patch`
- `zaurus-i2c-init.patch`
- `usb-gadget27bp.patch`
- `binutils-buildid-arm.patch`
- `new-make.patch` (build fixes)
- defconfig-{akita,c7x0,collie,htcuniversal,hx2000,poodle,qemuarm,qemux86,spitz,zylonite}

URLs:
- https://github.com/openembedded/openembedded/tree/master/recipes/obsolete/linux/linux-rp-2.6.26
- https://github.com/openembedded/openembedded/tree/master/recipes/obsolete/linux/linux-kexecboot-2.6.26/spitz
- https://github.com/openembedded/openembedded/tree/master/recipes/obsolete/linux/linux-kexecboot-2.6.26/akita
- https://git.yoctoproject.org/meta-extras/plain/recipes-kernel/linux/linux-rp-2.6.26/sharpsl-rc-r1.patch

Hardware: maintainer OE — Andrea Adami, тестировал на c7x0 и spitz (см. MAINTAINERS).

### 2.6.29 — НЕТ поддержки spitz в OE

`recipes/obsolete/linux/linux-kexecboot-2.6.29/` содержит только OMAP/beagleboard/dss2/musb. Spitz отсутствует.
URL: https://github.com/openembedded/openembedded/tree/master/recipes/obsolete/linux/linux-kexecboot-2.6.29

### 2.6.32 — OE recipe ТОЛЬКО OMAP3

Парадокс: `recipes/linux/linux-kexecboot-2.6.32/` существует, но там только `beagleboard/`, `cm-t35/`, `dss2/`, `madc/`, `usb/` + 0001..0009-OMAP-патчи + `ARM-LZMA-compressed-kernel-images.patch`. **Никаких spitz/borzoi defconfig'ов в этом рецепте нет.**

Это объясняет, почему наш 2.6.32 порт сделан с нуля и требует ~10+ патчей: в OE/mainline инфраструктуре 2.6.32 для spitz никто не собирал, использовалось `linux-kexecboot-2.6.31_git` или прыгали через 2.6.32-rc3 → 2.6.33-rc3 → 2.6.35 (см. mailing list 2010-01).

URL: https://github.com/openembedded/openembedded/tree/master/recipes/linux/linux-kexecboot-2.6.32

### 2.6.33-rc3 / 2.6.35 / 2.6.36 — OE mainline через `linux-kexecboot_git.bb`

Из OE weekly changelog:
- 2010-01: «linux-kexecboot: update Zaurus clamshells defconfigs for 2.6.32/2.6.33-rc3 ... use the spitz defconfig for akita too» (Andrea Adami)
- 2010-09: «linux-kexecboot_2.6.35: update to latest stable patchset (7)»
- 2010-10: «linux(-kexecboot)_git: bump SRCREV for 2.6.36-rc6» (Martin Jansa)
- zaurus-devel mailing list, обсуждение «tosa 2.6.36»: «CONFIG_KEYBOARD_MATRIX works fine on Borzoi / Akita / Spitz» — прямое подтверждение, что 2.6.36 запускался на этих машинах с матричной клавиатурой.

Эти промежуточные kernel snapshot'ы жили в `linux-kexecboot_git.bb` (с SRCREV bump'ом) и обычно не сохранены отдельной директорией; нужно копать git history OE по веткам того периода.

URL: https://www.mail-archive.com/zaurus-devel@lists.linuxtogo.org/msg00382.html

### 2.6.37 — нет поддержки

`linux-kexecboot-2.6.37/` содержит только `ben-nanonote/`. Spitz отсутствует.
URL: https://github.com/openembedded/openembedded/tree/master/recipes/obsolete/linux/linux-kexecboot-2.6.37

### **2.6.38 — чистый mainline + defconfig (рекомендуется как референс!)**

`recipes/linux/linux-kexecboot-2.6.38/` структура:
```
akita/defconfig
c7x0/defconfig
collie/defconfig
poodle/defconfig
spitz/defconfig
tosa/defconfig
```
**0 патч-файлов.** SRC_URI = vanilla 2.6.38 + stable patch 2.6.38.2 + defconfig.

Важно: spitz/defconfig содержит `CONFIG_MACH_BORZOI=y` + `CONFIG_MACH_AKITA=y` (то есть фактически собирает ядро для **borzoi**, а не для spitz; имя «spitz» — просто historical machine family, делящееся между всеми clamshell'ами cxx00).

`recipes/linux/linux-kexecboot_2.6.38.bb` ставит `DEFAULT_PREFERENCE = "1"` для akita, c7x0, collie, poodle, spitz, tosa — то есть OE считал это рекомендуемым ядром для всех Zaurus clamshell'ов.

URL: https://github.com/openembedded/openembedded/tree/master/recipes/linux/linux-kexecboot-2.6.38

### **2.6.39 — то же самое, чистый mainline + defconfig (рекомендуется!)**

Идентичная структура с 2.6.38, на ядре 2.6.39 + stable .4. Тоже 0 out-of-tree патчей. spitz/defconfig тоже использует `CONFIG_MACH_BORZOI=y` + `CONFIG_MACH_AKITA=y`.

URL: https://github.com/openembedded/openembedded/tree/master/recipes/linux/linux-kexecboot-2.6.39

### 3.2.18 / 3.4.y / 3.10.y — LinuxPDA precompiled (Adami)

`github.com/LinuxPDA/linux-kexecboot/zaurus/` содержит installkits для:
- `kernel-2.6.2x/installkit-{akita,c7x0,collie,poodle,spitz,tosa}.tar.gz`
- `kernel-3.2.18/installkit-{akita,c7x0,poodle,spitz,tosa}.tar.gz`
- `kernel-3.4.y-f2fs/installkit-{akita,c7x0,poodle,spitz,tosa}.tar.gz`
- `kernel-3.10.y-f2fs/installkit-{akita,c7x0,poodle,spitz,tosa}.tar.gz`
- `kernel-4.4.8/...`

Это **выпущенные production-сборки** maintainer'а OE Andrea Adami, собранные из OE Yocto Danny через meta-handheld + meta-initramfs (см. `zaurus/sources/danny-3.x/README` — указывает на конкретные SRCREV для воспроизводимой сборки на Ubuntu 12.4.5 LTS).

Коммиты:
- 2017-06-13: kernel 3.10.y official f2fs backport
- 2017-06-14: kernel 3.4.y official f2fs backport
- 2017-06-13: testing kernel 3.2.47 with f2fs backport
- 2019-03-27: «linux-kexecboot: add older sources used for Zaurus 3.x kernels»
- 2017-06-07: «remove broken 3.x kernels (bad gcc version)» — прямое указание, что промежуточные сборки тестировались и отбраковывались.

initramfs-3.x содержит timestamped билды 2017-06-13 (`initramfs-kexecboot-klibc-image-spitz-20170613141551.rootfs.cpio.gz`) — то есть spitz initramfs прошёл через build chain для production.

URLs:
- https://github.com/LinuxPDA/linux-kexecboot
- https://github.com/LinuxPDA/linux-kexecboot/tree/master/zaurus/kernel-3.10.y-f2fs
- https://github.com/LinuxPDA/linux-kexecboot/tree/master/zaurus/kernel-3.4.y-f2fs
- https://github.com/LinuxPDA/linux-kexecboot/tree/master/zaurus/kernel-3.2.18
- https://github.com/LinuxPDA/linux-kexecboot/tree/master/zaurus/sources/danny-3.x

### 3.5 — greguu/linux-3.5-borzoi

«Experimental Linux Kernel 3.5 for Sharp Zaurus C3100 (Borzoi)». На GitHub только 1 коммит с пометкой «inital commit vanilla kernel 3.5» — то есть ядро vanilla без патчей. Hardware confirmation отсутствует. Скорее всего это просто заготовка под будущие патчи, ничего полезного.

URL: https://github.com/greguu/linux-3.5-borzoi

### meta-handheld linux-yocto-3.10 / 3.14 / 3.17

Активная ветка OE для Zaurus после 2014:
- `recipes-kernel/linux/linux-yocto-3.10/zaurus-non-hardware.cfg` — config fragment для уменьшения размера (без yaffs, reiserfs, btrfs; NFS modular).
- `recipes-kernel/linux/linux-yocto_3.14.bbappend` (ветки `dizzy`, `fido`).
- defconfig'и для akita, c7x0, collie, poodle, spitz, tosa.
- Patches в `linux-yocto-3.14`: `zaurus: config serial 8250 as module` (2014-07), и пр.

Это уже не «новый порт», а maintenance-патчи поверх уже работающего mainline. Если нужно «эталонное чистое ядро для borzoi» — это самые поздние OE рецепты, всё ещё активные.

URLs:
- https://git.openembedded.org/meta-handheld/tree/recipes-kernel/linux/linux-yocto-3.10/zaurus-non-hardware.cfg
- https://git.openembedded.org/meta-handheld/tree/recipes-kernel/linux/linux-yocto_3.14.bbappend?h=dizzy
- https://www.openembedded.org/pipermail/openembedded-devel/2014-July/172974.html
- https://www.openembedded.org/pipermail/openembedded-devel/2014-June/096359.html

### 3.11.3 — greguu/linux-3.11.3-borzoi (наш текущий!)

Коммит `5c388ec` («inital Zaurus patches») поверх vanilla 3.11.3:
- `arch/arm/common/sharpsl_param.c` — закомментирован `sharpsl_save_param()` memcpy с пометкой «Breaks boot -> needs fix!»
- `arch/arm/mach-pxa/spitz.c` — orange LED `sharpsl-charge` → `heartbeat`; USB power 150mA → 180mA; green LED `ide-disk` → `disk-activity`
- `drivers/leds/ledtrig-disk.c` (новый файл; ATA disk activity trigger)
- `drivers/leds/trigger/{Kconfig,Makefile,ledtrig-disk.c}` — переход с IDE-only к ATA disk activity trigger
- `drivers/ata/libata-core.c` — вызов `ledtrig_disk_activity()` в complete callback
- `include/linux/leds.h` — declarations

Релизы:
- v0.2 (2015-06-08): «Tested on Sharp Zaurus C3100 (Borzoi). Compatible with ArchLinux ARM, requires kexecboot»
- v0.3 (2015-10-08): + WiFi PCMCIA/CF/USB modules, .config, firmware
- v0.4 (2015-10-12): + arch-kexecboot kernel based on kexecboot 0.6 + Linux 3.5; ALARM logo, CPU heartbeat LED

URL: https://github.com/greguu/linux-3.11.3-borzoi

### 4.2.3 — greguu/linux-4.2.3-c3x00

Коммиты:
- 2015-10-15: vanilla
- 2015-10-18: alarm boot logo
- 2015-10-18: CF LED activity
ALARM forum: «4.2.3 has minor issues but looking good» (https://archlinuxarm.org/forum/viewtopic.php?f=27&t=9381). Подтверждено на железе SL-C3100.

URL: https://github.com/greguu/linux-4.2.3-c3x00

### 4.4 — greguu/linux-4.4-cxx00 (последняя итерация greguu)

Коммиты (Jan 2016):
- vanilla 4.4
- ALARM logo
- USB power 180mA
- CF LED trigger / CPU heartbeat
- hardcoded 624MHz CPU overclock
- fixed CF LED trigger
- fix mmc read-only issue (ported pxamci driver)
- CVE-2016-0728 patch
- + позже: Atheros 9k USB drivers, secure computing для systemd

ALARM forum (TheWalt): «full install working on my C3100». Это самый свежий community-port, прямо подтверждённый на borzoi.

URLs:
- https://github.com/greguu/linux-4.4-cxx00
- https://github.com/greguu/linux-4.4-cxx00/releases
- https://archlinuxarm.org/forum/viewtopic.php?f=27&t=9381

---

## Замечание об архитектуре spitz/borzoi в mainline

Один и тот же файл `arch/arm/mach-pxa/spitz.c` в mainline покрывает **spitz, akita, borzoi и terrier** через `MACHINE_START(BORZOI, ...)` / `MACHINE_START(SPITZ, ...)` etc. То есть «out-of-tree patches под borzoi» в большинстве случаев на самом деле — общие патчи под всё семейство spitz, и они уже в mainline начиная с 2.6.14 (см. https://www.spinics.net/lists/arm-kernel/msg29257.html, Aug 2005, Richard Purdie).

Это значит: **на ядрах 2.6.38 и выше у вас УЖЕ есть полная поддержка borzoi в vanilla mainline.** Если 2.6.32 требует 10+ патчей у вас — это, скорее всего, регрессии mainline между 2.6.32 (LTS, не главное Adami target) и 2.6.36 (рабочий kexecboot mainline).

OE расшифровка ваших QEMU-нюансов:
- `linux-kexecboot-2.6.32` рецепт OE **никогда** не собирался для spitz/borzoi (он чисто OMAP3).
- Adami в январе 2010 апдейтил defconfig'и на 2.6.32/2.6.33-rc3, но это было через `linux-kexecboot_git.bb`, а потом основной фокус сместился на 2.6.35.
- Поэтому 2.6.32 для borzoi — это малопротёртый stable, и часть патчей у вас, вероятно, бэкпорт из 2.6.36/.38.

---

## Финальная рекомендация

Для целей «найти минимальный hardware patch set для borzoi и использовать как референс для нашего 2.6.32 порта»:

1. **Эталон №1 — OE `linux-kexecboot-2.6.39` defconfig**. 0 out-of-tree патчей, чистый stable 2.6.39.4 + defconfig с `CONFIG_MACH_BORZOI=y`. Если что-то у вас в 2.6.32 — _не_ defconfig, оно лишнее или должно быть бэкпортом из 2.6.33..2.6.39 mainline.
   - https://github.com/openembedded/openembedded/tree/master/recipes/linux/linux-kexecboot-2.6.39

2. **Эталон №2 — OE `linux-kexecboot-2.6.38`**. Та же история, ядро на год моложе. Полезно для diff'а 2.6.38 vs 2.6.39 чтобы понять, чего не хватает в 2.6.32 mainline.
   - https://github.com/openembedded/openembedded/tree/master/recipes/linux/linux-kexecboot-2.6.38

3. **Эталон №3 — LinuxPDA prebuilt 3.10.y-f2fs**. Реально собранный через meta-handheld Yocto Danny, **выпущенный для установки на железо** (initkit-spitz.tar.gz timestamped 2017-06-13). Сорсы фиксированы в `zaurus/sources/danny-3.x/{conf,meta-handheld,meta-initramfs}.tar.gz` — точно воспроизводимая сборка.
   - https://github.com/LinuxPDA/linux-kexecboot/tree/master/zaurus/kernel-3.10.y-f2fs
   - https://github.com/LinuxPDA/linux-kexecboot/tree/master/zaurus/sources/danny-3.x

4. **Контрольная точка для greguu — 4.4** (greguu/linux-4.4-cxx00) даёт минимальный hardware fix list (mmc RO, CF LED, USB power, cpufreq), которые всё ещё актуальны и для 2.6.32. Совпадение с нашим 3.11.3 patch set'ом — практически зеркальное.

**Гипотеза для 2.6.32 проекта:** если взять OE `recipes/obsolete/linux/linux-rp-2.6.26/` defconfig-spitz и сравнить с OE `recipes/linux/linux-kexecboot-2.6.38/spitz/defconfig`, разница покажет, какие config-флаги нужно проверить. Существенная часть out-of-tree патчей в нашем 2.6.32 — это либо QEMU compat (которые в реальном hw не нужны), либо backports чего-то, что в 2.6.36+ уже было mainline. Кандидатура для удаления — `0002` (head.S early-IO, suspect по MEMORY) и патчи `0010+` (Sharp param 0xef08 — в 2.6.38+ это Sharp APM mainline).

## Источники

- [openembedded/openembedded recipes/linux on GitHub](https://github.com/openembedded/openembedded/tree/master/recipes/linux)
- [openembedded recipes/obsolete/linux on GitHub](https://github.com/openembedded/openembedded/tree/master/recipes/obsolete/linux)
- [meta-handheld @ git.openembedded.org](https://git.openembedded.org/meta-handheld/tree/recipes-kernel/linux)
- [LinuxPDA/linux-kexecboot (Adami precompiled kernels)](https://github.com/LinuxPDA/linux-kexecboot)
- [zaurus.inc — OE machine config](https://github.com/openembedded/openembedded/blob/master/conf/machine/include/zaurus.inc)
- [linux-kexecboot.inc — OE base recipe](https://github.com/openembedded/openembedded/blob/master/recipes/linux/linux-kexecboot.inc)
- [zaurus-devel: tosa 2.6.36 thread](https://www.mail-archive.com/zaurus-devel@lists.linuxtogo.org/msg00382.html)
- [OE weekly 2010-01-11..18 (kexecboot 2.6.32/2.6.33-rc3 spitz defconfig)](https://www.openembedded.org/pipermail/openembedded-devel/2010-January/061706.html)
- [OE weekly 2010-09-27..10-04 (linux-kexecboot_2.6.35 update)](https://www.mail-archive.com/openembedded-devel@lists.openembedded.org/msg11254.html)
- [Richard Purdie: New PXA Machines spitz/akita/borzoi (Aug 2005)](https://www.spinics.net/lists/arm-kernel/msg29257.html)
- [greguu/linux-3.11.3-borzoi](https://github.com/greguu/linux-3.11.3-borzoi)
- [greguu/linux-3.11.3-borzoi releases (HW-tested v0.2)](https://github.com/greguu/linux-3.11.3-borzoi/releases)
- [greguu/linux-3.5-borzoi](https://github.com/greguu/linux-3.5-borzoi)
- [greguu/linux-4.2.3-c3x00](https://github.com/greguu/linux-4.2.3-c3x00)
- [greguu/linux-4.4-cxx00](https://github.com/greguu/linux-4.4-cxx00)
- [ALARM forum: ALARM on Sharp Zaurus C3x00 (HW-tested reports)](https://archlinuxarm.org/forum/viewtopic.php?f=27&t=9381)
- [meta-handheld linux-yocto_3.14.bbappend (dizzy)](https://git.openembedded.org/meta-handheld/tree/recipes-kernel/linux/linux-yocto_3.14.bbappend?h=dizzy)
- [meta-handheld zaurus.inc](https://git.openembedded.org/meta-handheld/tree/conf/machine/include/zaurus.inc)
- [meta-handheld linux-yocto-3.10/zaurus-non-hardware.cfg](https://git.openembedded.org/meta-handheld/tree/recipes-kernel/linux/linux-yocto-3.10/zaurus-non-hardware.cfg)
- [meta-extras sharpsl-rc-r1.patch (linux-rp-2.6.26)](https://git.yoctoproject.org/meta-extras/plain/recipes-kernel/linux/linux-rp-2.6.26/sharpsl-rc-r1.patch)
