# Сравнение: Cacko ROM 1.23 vs Наша сборка
> Sharp Zaurus SL-C3100 / «Borzoi» Revival Project  
> Составлено: 2026-05-07 на основе MEMORY.md · STATUS.md · PLAN_2632.md · ROADMAP_2632_EXECUTION.md · GUI_AUDIT.md · KNOWLEDGE_BASE.md

---

## Условные обозначения

| Символ | Значение |
|--------|----------|
| ✅ | Паритет — работает так же, как в Cacko ROM |
| 🆕 | Лучше — наша сборка превосходит оригинал |
| ⚠️ | Хуже / деградация — оригинал работал лучше |
| ❓ | Неизвестно — не проверено на реальном железе |
| 🔧 | В процессе — работа ведётся |

---

## Часть 1 — Сравнительная таблица по категориям

### 1. Ядро (версия, стабильность, совместимость)

| Аспект | Cacko ROM 1.23 | Наша сборка | Статус |
|--------|---------------|-------------|--------|
| Версия ядра | Linux **2.4.20** (Sharp-fork, Cacko-патчи) | Linux **2.6.32** (цель) / **3.11.3** (R&D) | 🆕 |
| Компилятор сборки | GCC **2.95.3** (Cacko-native toolchain) | GCC **12.2.0** (Debian 12, Parallels VM) | 🆕 |
| Загрузка в QEMU borzoi | ❌ silent hang (2.4.20 не запускается в QEMU 9.1.3) | ✅ 3.11.3-final: полный boot до login; ✅ 2.6.32-headfix: boot до VFS | 🆕 |
| Загрузка на реальном железе | ✅ стабильно (нативный Sharp bootloader → NAND) | ✅ 3.11.3: подтверждено; 2.6.32: ⚠️ чёрный экран (причина: board bring-up, идёт отладка) | ⚠️ |
| Стабильность | ✅ production-ready, годами проверен сообществом | 3.11.3: пригоден для работы (SSH, WiFi); 2.6.32: pre-production | ⚠️ |
| ABI ядра | OABI (Old ABI), ARMv5TE | EABI5 с CONFIG_OABI_COMPAT=y + CONFIG_FPE_NWFPE=y | ✅ |
| Поддержка iWMMXt | ✅ включён | ❌ **выключен** (CONFIG_IWMMXT=n) — нестабильно на некоторых ревизиях C3100 | ⚠️ |
| Поддержка современных gcc/binutils | N/A | 10 патчей для совместимости с gcc 12 / binutils 2.40 (compiler-gcc stubs, -fcommon, fgnu89-inline, __asmeq fix, timeconst.pl fix) | 🆕 |
| Размер zImage | ~1.2–1.4 MB | 2.8–3.3 MB | ⚠️ |
| Число .ko модулей | ~60–80 (2.4 архитектура) | ~134 (2.6.32) / 445 (3.11.3) | 🆕 |

**Комментарий:** Cacko 2.4.20 — стабильный, проверенный временем, но устаревший: нет zram, нет современных FS, нет актуальных сетевых стеков. Наш 3.11.3 уже грузится на железе; 2.6.32 — основная цель, идёт bring-up.

---

### 2. Загрузка (kexecboot, SD boot)

| Аспект | Cacko ROM 1.23 | Наша сборка | Статус |
|--------|---------------|-------------|--------|
| Загрузчик | Sharp ROM (в NAND mtd1 «smf») | **kexecboot** (greguu, May 2017) установлен в Maintenance Menu | 🆕 |
| Метод boot | Sharp ROM → initrd из NAND → Cacko rootfs (NAND mtd2) | kexecboot → SD/CF → kexec → наш zImage → SD rootfs (ext2) | 🆕 |
| Меню выбора ядра | ❌ нет (один вариант — NAND) | ✅ boot.cfg на FAT-разделе SD: несколько пунктов (3.11.3 / 2.6.32 / Cacko smoketest) | 🆕 |
| Безопасность NAND | NAND перезаписывается при обновлении | ✅ **NAND не трогается** — ядро грузится только с SD | 🆕 |
| Recovery path | Maintenance Menu (D+M+Power → Service menu → NAND restore из DBK) | ✅ тот же Maintenance Menu остаётся доступным; Sharp ROM не затронут | ✅ |
| ATAGS / machine_id | Sharp ROM выставляет r1=831 (borzoi) | patch 0001 (`sharpsl-trust-bootloader-machine-id`): kexecboot передаёт r1=831, ядро ему доверяет и не делает MMIO probe | 🆕 |
| Время до menu | мгновенно после включения | kexecboot добавляет ~2–3 сек | ⚠️ |

---

### 3. LCD / поворот экрана

| Аспект | Cacko ROM 1.23 | Наша сборка | Статус |
|--------|---------------|-------------|--------|
| Framebuffer driver | pxafb (2.4.20, Sharp-патчи) | pxafb (CONFIG_FB_PXA=y), работает | ✅ |
| Разрешение | 480×640, 16bpp (RGB565) | 480×640, 16bpp | ✅ |
| Физическая работа fb0 | ✅ | ✅ fb0 принимает запись, `/dev/fb0` доступен | ✅ |
| Поворот экрана в Qt | ✅ через Sharp-fork QWS, нативно | `QWS_DISPLAY=Transformed:Rot270:0` (переменная окружения) | ✅ |
| Поворот через sysfs | N/A (2.4 нет sysfs) | `/sys/class/graphics/fb0/rotate` (если поддерживается pxafb 2.6.32) | 🆕 |
| Подсветка (backlight) | ✅ нативно через SCOOP GPIO | SPITZ_GPIO_BACKLIGHT (~89) через SCOOP; patch 0005 восстанавливает PGSR defaults | ✅ |
| LCD HSYNC | ✅ | patch 0005: `gpio_direction_input(SPITZ_GPIO_HSYNC)` восстановлен | ✅ |

---

### 4. Тачскрин

| Аспект | Cacko ROM 1.23 | Наша сборка | Статус |
|--------|---------------|-------------|--------|
| Драйвер | corgi_ts / ucb1400 (2.4.20) | **ads7846** (CONFIG_TOUCHSCREEN_ADS7846=y) | ✅ |
| В QEMU | N/A (2.4.20 не грузится) | ✅ эмулируется на SSP bus | ✅ |
| На реальном железе | ✅ | ❓ не тестировалось с 2.6.32/3.11.3 | ❓ |
| Интерфейс QPe | `/dev/ts` (Cacko-стиль) | `/dev/input/eventN` + нужен симлинк `ln -s /dev/input/event1 /dev/ts` | ⚠️ |
| tslib | встроен в Cacko | план: установить из Debian armel (libts-dev) | 🔧 |

---

### 5. WiFi (CF карта WL-1100CF Prism2)

| Аспект | Cacko ROM 1.23 | Наша сборка | Статус |
|--------|---------------|-------------|--------|
| Драйвер | hostap_cs (в 2.4.20 ядре) | hostap_cs (3.11.3): **пересобран** без SHN_COMMON символов (-fno-common fix) | ✅ |
| Статус на железе | ✅ работает | ✅ **подтверждено**: WiFi поднят, SSH по 192.168.4.191 работает (3.11.3) | ✅ |
| wpa_supplicant | 0.4.x, только WPA-TKIP | Debian wpa_supplicant ≥ 0.6.x: **WPA2-AES поддерживается** | 🆕 |
| WPA2-AES сети | ❌ не поддерживает | ✅ поддерживает (через новый wpa_supplicant) | 🆕 |
| Suspend workaround | ✅ APM hook (Cacko native) | ✅ **wifi-hook** написан (`/etc/apm/event.d/wifi-hook`): cardctl eject/insert вокруг suspend | ✅ |
| Прошивка (firmware) | нативно в Cacko rootfs | нужен `/etc/firmware/prism2_cs.hex` из Cacko rootfs | ✅ |
| helper wifiup | N/A | ✅ `/usr/local/bin/wifiup` — автоматическая загрузка модулей + ifup wlan0 | 🆕 |

---

### 6. Звук

| Аспект | Cacko ROM 1.23 | Наша сборка | Статус |
|--------|---------------|-------------|--------|
| Звуковой стек | OSS `/dev/dsp` (старый драйвер 2.4.20) | **ASoC** (Advanced Sound on Chip): WM8750 + PXA2xx I2S; CONFIG_SND_PXA2XX_SOC_SPITZ=y | ⚠️ |
| QPe совместимость | ✅ QPe пишет в /dev/dsp нативно | Нужны CONFIG_SND_OSSEMUL=y + CONFIG_SND_PCM_OSS=y (OSS emulation layer) | ⚠️ |
| Тест на железе | ✅ | ❓ не проверено (этап M6.2 — планируется) | ❓ |
| В QEMU | N/A | ✅ WM8750 эмулируется в QEMU borzoi (на I2S) | ✅ |
| OSS compat | нативный OSS | планируется patch `0010-wm8750-oss-compat.patch` (M6.2) | 🔧 |

---

### 7. PCMCIA / CF слот

| Аспект | Cacko ROM 1.23 | Наша сборка | Статус |
|--------|---------------|-------------|--------|
| PCMCIA init | нативно в 2.4.20 spitz platform code | patch 0004: `spitz_pcmcia_init()` с GPSR; patch 0006: GPIO48–GPIO57 в PCMCIA mode (pxa_gpio_mode calls) | ✅ |
| CF slot detection | ✅ | ✅ SCOOP GPIO init восстановлен патчами; CF CF-карта определяется | ✅ |
| pcmciautils | pcmcia-cs (2.4-стиль) | `pcmciautils` (Debian armel): `pccardctl` + legacy `cardctl` hook для совместимости | ✅ |

---

### 8. Microdrive / storage

| Аспект | Cacko ROM 1.23 | Наша сборка | Статус |
|--------|---------------|-------------|--------|
| Интерфейс | Legacy IDE-CS → `/dev/hda` (4GB Hitachi CF-IDE) | **libata pata_pcmcia** → `/dev/sda` | ⚠️ |
| Причина смены пути | — | QEMU не эмулирует CIS CISTPL_FUNCID=4 → ide-cs не матчится; pata_pcmcia имеет более широкий matching | — |
| В QEMU | N/A | ✅ pata_pcmcia работает (`/dev/sda`) — диагноз подтверждён (DIAGNOSIS_2632_IDE.md) | ✅ |
| На реальном железе | ✅ `/dev/hda`, стабильно | ❓ не тестировалось с 2.6.32/pata_pcmcia; `/dev/sda` вместо `/dev/hda` требует обновления boot.cfg | ❓ |
| Swap на microdrive | не настроен по умолчанию | ✅ 32MB swapfile на microdrive создаётся при первом boot через rc.local | 🆕 |

---

### 9. NAND (JFFS2)

| Аспект | Cacko ROM 1.23 | Наша сборка | Статус |
|--------|---------------|-------------|--------|
| NAND layout | mtd0 (6.7MB aux) · mtd1 (7MB kernel) · mtd2 (32MB JFFS2 rootfs) · mtd3 (88MB home) | тот же физический layout, CONFIG_MTD_BLOCK=y | ✅ |
| Чтение NAND | ✅ нативно | ✅ `/proc/mtd` виден, mount `/dev/mtdblock2` планируется в M4 | ✅ |
| boot с NAND rootfs | ✅ (основной путь) | ❌ не реализован (в плане M4) — нужен initrd-обёртка из-за devfs vs DEVTMPFS | 🔧 |
| devfs совместимость | devfs (Cacko init ссылается на `/dev/.initramfs`, devfsd) | DEVTMPFS_MOUNT=y вместо devfs; `devfs-fix/` — конвертация скриптов | ⚠️ |
| NAND запись | ✅ (обновление rootfs через updater.sh) | NAND намеренно не трогается (kexecboot с SD) | ✅ |
| Cacko rootfs на mtd2 | ✅ используется как основной | `cacko-surgery/` + `cacko-fixes/` — набор патчей для devfs→devtmpfs миграции | 🔧 |

---

### 10. QPe / QtPalmtop GUI

| Аспект | Cacko ROM 1.23 | Наша сборка | Статус |
|--------|---------------|-------------|--------|
| QPe бинари | ✅ на microdrive `/opt/QtPalmtop` (не в NAND backup) | ✅ получены: `cacko-qpe-chroot.tar.gz` (34MB) из `c8x0-rootfs.public.1.23.tar.bz2` | ✅ |
| Запуск QPe | ✅ нативный запуск под 2.4.20 | OABI_COMPAT=y + NWFPE работают; qpe-процесс стартует, проходит dynamic loading | ⚠️ |
| GUI инициализация | ✅ полностью | ❌ **блокер**: Qt2 / QWS / fb_pxa ioctl ABI mismatch на 3.11.3 — `FBIOPUT_VSCREENINFO` → EINVAL | ⚠️ |
| Решение fb ioctl | N/A | ✅ **qte_fb_shim.so** (LD_PRELOAD, 5.6KB, без libc-зависимостей): перехватывает FBIOPUT_VSCREENINFO, возвращает success | 🆕 |
| Совместимость shim с Cacko glibc 2.2.2 | N/A | ✅ shim собран с -nostdlib, прямые syscalls через inline asm; нет NEEDED libraries | 🆕 |
| QPe на 2.6.32 | N/A | 🔧 ожидается лучшая fb ioctl совместимость (тест — M2 в PLAN_2632.md) | 🔧 |
| Приложения (Calendar, Mail, etc.) | ✅ | ⚠️ бинари есть, но GUI не пройден — приложения недоступны | ⚠️ |
| Время старта QPe | ~3–5 сек (2.4.20, оптимизирован) | ❓ не измерено | ❓ |
| OPIE альтернатива | N/A | рассматривался и отвергнут (заморожен с 2012) | — |

---

### 11. OABI совместимость

| Аспект | Cacko ROM 1.23 | Наша сборка | Статус |
|--------|---------------|-------------|--------|
| ABI userspace | Нативный OABI (Old ABI) | OABI через CONFIG_OABI_COMPAT=y + CONFIG_FPE_NWFPE=y | ✅ |
| Cacko bash 3.00 в chroot | ✅ | ✅ **подтверждено**: `chroot /opt/cacko /bin/bash` работает (armv5tel-unknown-linux-gnu) | ✅ |
| busybox 0.60.4 | ✅ | ✅ работает (BusyBox v0.60.4 2003.04.15) | ✅ |
| glibc 2.2.2 | ✅ нативная | ✅ `ld-linux.so.2` разрешает libqpe.so.1 / libqte.so.2 / libsl.so.1 / libzdtm.so.1 | ✅ |
| FPU эмуляция | NWFPE в 2.4.20 | ✅ CONFIG_FPE_NWFPE=y + CONFIG_FPE_NWFPE_XP=y (для gcc 2.95 binaries с FPA traps) | ✅ |
| R_ARM_REL32 relocs | не нужен (gcc 2.95) | ✅ patch: `arch/arm/kernel/module.c` + `asm/elf.h` (gcc 12 emits REL32 relocs в modules) | 🆕 |

---

### 12. Suspend / Resume

| Аспект | Cacko ROM 1.23 | Наша сборка | Статус |
|--------|---------------|-------------|--------|
| Базовый suspend | ✅ `apm -s` работает | ❓ на 3.11.3 CONFIG_SHARPSL_PM=y есть; на железе не полностью тестировался | ❓ |
| Resume rootfs | ✅ NAND JFFS2 не теряется после wake | ⚠️ **проблема**: SD rootfs (ext2) теряется после wake — `ext2 superblock I/O error`, `Cannot read block bitmap` | ⚠️ |
| CONFIG_MMC_UNSAFE_RESUME | N/A (2.4) | ✅ установлен; диагностика pxamci_resume() глубже — отдельная задача | ⚠️ |
| WiFi при resume | ✅ Cacko native APM hook | ✅ **wifi-hook написан**: `cardctl eject 0` (suspend) / `cardctl insert 0` (resume) | ✅ |
| Кнопка питания (long-press) | ✅ аппаратный long-press → reboot | ✅ userspace демон **pwrkey-longpress.sh**: `≥5s → sync+reboot`, `≥10s → sysrq-b` через `/dev/input/eventN` | ✅ |
| sharpsl_pm / spitz_pm | ✅ в 2.4.20 нативный | CONFIG_SHARPSL_PM=y; `MMC_UNSAFE_RESUME=y`; pxamci_suspend/resume существуют | ⚠️ |
| PGSR (GPIO sleep state) | ✅ | patch 0005: PGSR0/1/2 defaults восстановлены (PGSR0=0x0158C000) | ✅ |

---

### 13. USB

| Аспект | Cacko ROM 1.23 | Наша сборка | Статус |
|--------|---------------|-------------|--------|
| USB стек | **USBD_NET + MDLM** (старый 2.4 стек) | **g_ether CDC-ECM** (modern Linux gadget framework) | 🆕 |
| Совместимость с Linux-хостом | ✅ через `usbnet/zaurus` модуль | ✅ CDC-ECM — стандарт, любой Linux видит без дополнительных модулей | 🆕 |
| Совместимость с macOS | ❌ MDLM не поддерживается macOS нативно | ✅ CDC-ECM поддерживается macOS нативно (AppleUSBEthernetControl) | 🆕 |
| UDC pullup bug | не было (нативный 2.4 драйвер) | 🔧 **найдено и исправлено**: в `spitz.c` не было `pxa_set_udc_info()` → D+ pullup (GPIO 35) не управлялся → reset loop. Patch: `spitz_udc_init()` добавлен | 🆕 |
| USB reset loop | N/A | ❌ на 3.11.3 без udc-fix: цикличный `pxa27x-udc: USB reset`. С fix (p6slim-udcfix): должен быть устранён | 🔧 |
| USB OHCI host (хост-режим) | ✅ | ✅ CONFIG_USB_OHCI_HCD=y | ✅ |
| USB Gadget в QEMU | N/A | ❌ не эмулируется в QEMU borzoi (тест только на железе) | ❓ |
| MAC_USBNET_SETUP | N/A | ✅ документация: `MAC_USBNET_SETUP.md` | 🆕 |

---

### 14. Батарея / APM

| Аспект | Cacko ROM 1.23 | Наша сборка | Статус |
|--------|---------------|-------------|--------|
| APM эмуляция | ✅ `/proc/apm` работает, QPe показывает уровень | CONFIG_SHARPSL_PM=y (включает APM_EMULATION); `sharpsl_apm_get_power_status` | ✅ |
| MAX1111 ADC | ✅ через SPI, читает V_bat (CH4), T_bat (CH2), AC detect (CH6) | MAX1111 эмулируется в QEMU (на I2C), CONFIG_MAX1111=y | ✅ |
| SCOOP GPIO для батареи | ✅ SCP_ADC_TEMP_ON (PA19) | SCOOP зарегистрирован: `spitz_scoop_1_setup` + `spitz_scoop_2_setup` в spitz.c | ✅ |
| Батарея EA-BL08 | пассивная Li-Ion (НЕ 1-Wire, НЕ DS2760) | ✅ задокументировано в `BATTERY_HARDWARE.md` (4 контакта: B+, B−, T, ID) | ✅ |
| spitz_battery driver | через старый power driver | в 3.11.3 `drivers/power/spitz_battery.c` не существует; APM через `sharpsl_apm_get_power_status` — P5 патч не нужен | ✅ |
| Тест на железе | ✅ | ❓ не верифицировалось с новым ядром | ❓ |

---

## Итоговая сводка по статусам

| Категория | Статус | Примечание |
|-----------|--------|------------|
| Ядро (версия/компилятор) | 🆕 | Современное ядро, gcc 12, но bring-up 2.6.32 ещё идёт |
| Загрузка (kexecboot) | 🆕 | Безопаснее, гибче, NAND не трогается |
| LCD / поворот | ✅ | fb0 работает; QPe поворот через env |
| Тачскрин | ❓ | ads7846 в конфиге, железо не проверено |
| WiFi (CF) | ✅ / 🆕 | Работает + WPA2-AES через новый wpa_supplicant |
| Звук | ❓ | ASoC план есть (M6.2), не тестировалось |
| PCMCIA / CF слот | ✅ | GPIO init патчи применены |
| Microdrive / storage | ❓ | /dev/sda вместо /dev/hda — путь изменился |
| NAND (JFFS2) | ⚠️ | Чтение ОК, boot с NAND — не реализован (M4) |
| QPe / QtPalmtop GUI | ⚠️ | OABI работает, GUI блокируется fb ioctl ABI — shim готов, не верифицирован |
| OABI совместимость | ✅ | Полный паритет: bash/busybox/glibc работают |
| Suspend / Resume | ⚠️ | SD rootfs теряется после wake; WiFi-hook написан |
| USB | 🆕 | CDC-ECM (macOS!) вместо MDLM; UDC fix найден |
| Батарея / APM | ✅ / ❓ | Конфиг корректен, железный тест нужен |

---

---

## Часть 2 — Список улучшений (планировались / обсуждались) vs Cacko ROM

### Категория A: Уже реализованные улучшения ✅

#### A1. kexecboot — загрузка с SD без прошивки NAND
**Источник:** MEMORY.md, KNOWLEDGE_BASE.md, FLASH_GUIDE.md  
Cacko требовал записи ядра в NAND mtd1 через proprietary Sharp updater. Наш подход: kexecboot из Maintenance Menu (OK+Power), затем SD/CF с `boot.cfg`. NAND никогда не перезаписывается. Смена ядра = копирование zImage на SD.

#### A2. Современный toolchain (GCC 12 вместо GCC 2.95.3)
**Источник:** STATUS.md, TOOLCHAIN_ANALYSIS.md  
GCC 12.2.0 + binutils 2.40 + Debian 12 arm64 VM. Применено 10+ патчей совместимости (compiler-gcc stubs, `-fcommon`, `-fgnu89-inline`, `__asmeq` fix, `defined(@val)→@val` в timeconst.pl). Результат: воспроизводимые сборки ядра 2.6.21/2.6.32/3.11.3 в 2026 году.

#### A3. OABI_COMPAT + NWFPE — нативный Cacko userspace на новом ядре
**Источник:** MEMORY.md, STATUS.md  
`CONFIG_OABI_COMPAT=y` + `CONFIG_FPE_NWFPE=y` позволяют запускать всю OABI-экосистему Cacko (bash 3.00, busybox 0.60.4, glibc 2.2.2, libqpe/libqte) под EABI kernel. Подтверждено на железе.

#### A4. USB CDC-ECM (macOS совместимость)
**Источник:** MEMORY.md, MAC_USBNET_SETUP.md  
Cacko использовал USBD_NET/MDLM — Linux-специфичный стек, macOS не поддерживает нативно. Наш `g_ether` в режиме CDC-ECM поддерживается macOS без дополнительных kext. Исправлен критический баг: добавлен `spitz_udc_init()` с `pxa_set_udc_info()` — без него D+ pullup (GPIO 35) не управлялся → reset loop.

#### A5. WiFi WPA2-AES
**Источник:** KNOWLEDGE_BASE.md, MEMORY.md  
Cacko wpa_supplicant 0.4.x поддерживал только WPA-TKIP (Prism2 не умеет AES). Через Debian armel доступен современный wpa_supplicant (≥0.6.10), который умеет WPA2-AES через software crypto. Работает на тех же APов.

#### A6. zram swap с LZ4
**Источник:** MEMORY.md (P0 патч), STATUS.md  
Cacko не имел zram. Наш 3.11.3: `CONFIG_ZRAM=m`, zram0 устройство создаётся, `mkswap/swapon`. LZ4 заменяет LZO (P0 патч применён). Эффективный compressed swap на 64MB RAM машине.

#### A7. Swapfile на microdrive (32 MB)
**Источник:** GUI_AUDIT.md (OPT-1), KNOWLEDGE_BASE.md  
В rc.local при первом boot: `dd if=/dev/zero of=/swapfile bs=1M count=32; mkswap; swapon`. Microdrive ~8 MB/s — приемлемый swap. Устраняет OOM при нормальном использовании. Уже включено в `debian-armel-squeeze-borzoi-configured.tar.gz`.

#### A8. Исправление rc.local bug (Cacko + Debian)
**Источник:** KNOWLEDGE_BASE.md  
И Cacko 1.23, и Debian squeeze имеют баг: симлинки `S99rc.local` в `rc{2..5}.d/` отсутствуют → rc.local никогда не запускается. В нашем rootfs исправлено; симлинки добавлены.

#### A9. Power button long-press handler (userspace)
**Источник:** MEMORY.md (P9)  
Cacko имел аппаратный обработчик long-press. В 3.11.3 gpio_keys уже регистрирует KEY_POWER — параллельный IRQ handler создаст конфликт. Решение: `cacko-fixes/pwrkey-longpress.sh`: читает `/dev/input/eventN`, при `≥5s → sync+reboot`, при `≥10s → sysrq-b`. Авто-старт через rc.local.

#### A10. WiFi suspend/resume hook
**Источник:** KNOWLEDGE_BASE.md, MEMORY.md  
WL-1100CF Prism2 не переживает аппаратный suspend. APM hook `wifi-hook`: `cardctl eject 0` (перед suspend) / `cardctl insert 0; sleep 2; killall -HUP wpa_supplicant` (после resume). Включён в `debian-armel-squeeze-borzoi-configured.tar.gz`.

#### A11. R_ARM_REL32 patch для gcc 12 модулей
**Источник:** STATUS.md, MEMORY.md  
gcc 12 генерирует R_ARM_REL32 relocs в .ko файлах, которые ядро 3.11.3 не понимало. Patch: `arch/arm/kernel/module.c` + `arch/arm/include/asm/elf.h`. Без этого ни один .ko не загрузился бы.

#### A12. head-sharpsl.S MMIO probe fix (0001)
**Источник:** MEMORY.md, STATUS.md  
Оригинальный `2.6.32` crash в QEMU: `head-sharpsl.S` делал MMIO probe TC6393 по адресу `0x10000008` до готовности MMU → recursive abort. Patch 0001: если r7 содержит borzoi machine_id (831) → доверять bootloader, не делать MMIO probe. Критично и для реального железа (kexecboot передаёт r1=831).

#### A13. qte_fb_shim.so — LD_PRELOAD bridge для Qt2/fb ioctl
**Источник:** MEMORY.md  
Уникальное решение несовместимости Qt/Embedded 2.3.2 (2003) с fb_pxa 3.11.3: shim перехватывает `FBIOPUT_VSCREENINFO`, кэширует `FBIOGET_VSCREENINFO` и возвращает success вместо EINVAL. 5.6KB, без libc-зависимостей (прямые syscalls через `svc 0`). Совместим с Cacko glibc 2.2.2.

#### A14. PCMCIA GPIO init патчи (0004, 0005, 0006)
**Источник:** MEMORY.md  
В Linux 2.6.32 `spitz.c` потерял часть platform-specific кода, который был в более старых ядрах. Восстановлено:
- `spitz_pcmcia_init()` с GPSR (GPIO для CF слота)
- PGSR0/1/2 defaults (GPIO sleep state)
- `gpio_direction_input(SPITZ_GPIO_HSYNC)`
- GPIO48–GPIO57 в PCMCIA mode через `pxa_gpio_mode()` calls

#### A15. 2.6.21 control baseline — верификация toolchain
**Источник:** MEMORY.md  
Пересобран Poky 2.6.21 на gcc 12: поведение идентично историческому. Это доказало, что современный toolchain не является главным неизвестным в проблемах 2.6.32 bring-up.

#### A16. Документация toolchain/hardware
**Источник:** Все .md файлы  
`BATTERY_HARDWARE.md` (MAX1111, NTC, SCOOP GPIO схема), `MAC_USBNET_SETUP.md`, `VM_ACCESS.md`, `KNOWLEDGE_BASE.md`, `TOOLCHAIN_ANALYSIS.md`, `FLASH_GUIDE.md`, `GUI_AUDIT.md` — полная документация для воспроизведения сборки в 2026 году.

---

### Категория B: В процессе / частично реализованы 🔧

#### B1. QPe GUI на новом ядре (2.6.32)
**Источник:** PLAN_2632.md (M5), ROADMAP_2632_EXECUTION.md (M4)  
Cacko QPe бинари получены, OABI работает, shim написан. Блокер: 2.6.32 на железе ещё не прошёл полный boot. Как только M3 (boot на железе) пройдёт, QPe тест — следующий шаг (M5).  
**Ожидаемое улучшение:** QPe на ядре 2.6.32 при меньшем риске fb ioctl ABI mismatch (ядро 2.6 ближе к эпохе Qt2).

#### B2. Debian armel как современная база
**Источник:** ROADMAP_2632_EXECUTION.md (M3), STATUS.md  
Debian Squeeze armel (+ Wheezy path) рядом с Cacko OABI chroot: `apt`, современные пакеты, FBReader, vim, mc, Python, SSH, Nethack. Базовый rootfs готов (qemu-debian-rootfs.img, 1.9GB). Модули 2.6.32 нужно доустановить.

#### B3. USB CDC-ECM без reset loop (3.11.3 + udc fix)
**Источник:** MEMORY.md (UDC fix)  
Patched kernel `zImage-3.11.3-p6slim-udcfix` собран. Валидация на железе: `modprobe g_ether` → Mac должен увидеть CDC-ECM без reset loop. Не верифицировано на железе.

#### B4. NAND rootfs boot (2.6.32 + Cacko mtd2 JFFS2)
**Источник:** PLAN_2632.md (M4)  
Самый аутентичный режим: загрузка с Cacko native init из NAND mtd2 (JFFS2). Требует initrd-обёртки (devfs→DEVTMPFS миграция). `devfs-fix/` и `cacko-surgery/` наборы патчей написаны. Ожидает M3.

#### B5. GUI оптимизации для 64 MB RAM
**Источник:** GUI_AUDIT.md  
Детально спланированы 5 оптимизаций:
- OPT-1: Swap (✅ уже применён)
- OPT-2: Отключить лишние Qt плагины (imageformats, inputmethods) — экономия 2–4 MB
- OPT-3: Пересборка matchbox-wm с `-Os` + `--enable-standalone` — уменьшение с 88KB до 44KB binary
- OPT-4: Strip + prelink shared libs (libqte, libqpe) — ускорение старта QPe на 0.3–0.8с
- OPT-5: QPe deferred autostart — экономия 3–6 MB RSS при старте

#### B6. pata_pcmcia build (2.6.32)
**Источник:** MEMORY.md, STATUS.md, PLAN_2632.md (M1)  
Патчи 0007+0008 написаны, скрипт `build-2632-pata-in-vm.sh` готов. Ожидает сборки → QEMU тест → железный тест. Цель: `/dev/sda` вместо проблемного `/dev/hda`.

---

### Категория C: Запланированы, ещё не начаты 📋

#### C1. Звук: OSS compat для QPe на 2.6.32
**Источник:** PLAN_2632.md (M6.2), MEMORY.md  
QPe обращается к `/dev/dsp` (OSS-стиль). В 2.6.32: ASoC (WM8750 + PXA SSI). Нужны `CONFIG_SND_OSSEMUL=y` + `CONFIG_SND_PCM_OSS=y`. Планируется patch `0010-wm8750-oss-compat.patch`.

#### C2. Стабильный suspend/resume с SD rootfs
**Источник:** PLAN_2632.md (M6.3), MEMORY.md  
Проблема: `ext2 superblock I/O error` после wake — теряется mmc0. Диагностика: dmesg сразу после resume + PXA MMC clock register. Планируется patch `0011-mmc-resume-pxamci-clock.patch` (дополнительный `clk_enable(host->clk)` в `pxamci_resume()`).

#### C3. Production SD образ (финальный)
**Источник:** PLAN_2632.md (M7), ROADMAP_2632_EXECUTION.md (M5)  
Финальный образ с 3 boot entries:
1. `2.6.32-pata + Cacko NAND rootfs` (главный)
2. `2.6.32-pata + Debian armel` (recovery/debug)
3. `3.11.3-p6slim-udcfix + Debian armel` (R&D)

#### C4. Community документация
**Источник:** STATUS.md (Priority M3.3)  
«How to run Cacko 1.23 + modern kernel on Sharp Zaurus C3100 in 2026» — регрессионные тесты, flash guide, known issues. Планируется как финальный шаг M7.5.

#### C5. Font subsetting для QPe
**Источник:** GUI_AUDIT.md  
Убрать лишние `.qpf` файлы из `/opt/QtPalmtop/lib/fonts/` — оставить только Helvetica + Fixed + unifont. Экономия 0.5–1 MB RSS.

#### C6. prelink для Qt библиотек
**Источник:** GUI_AUDIT.md (OPT-4)  
`prelink -a -R /opt/QtPalmtop/lib/` после установки: предварительное разрешение символов, ускорение старта Qt-приложений на 200–500ms.

#### C7. Стек Bluetooth (CF адаптер)
**Источник:** KNOWLEDGE_BASE.md  
`CONFIG_BT_HCIUART=m` + `CONFIG_BT_HCIBCM203X=m` (DLink BT CF, BCM2035 + UART). В Cacko работало. В нашей сборке не тестировалось — не приоритет.

---

### Итоговая таблица улучшений

| # | Улучшение | Статус | Категория |
|---|-----------|--------|-----------|
| A1 | kexecboot SD-boot, NAND защита | ✅ Готово | Загрузка |
| A2 | GCC 12 toolchain + 10 compat-патчей | ✅ Готово | Сборка |
| A3 | OABI_COMPAT + NWFPE (Cacko apps на новом ядре) | ✅ Готово | Совместимость |
| A4 | USB CDC-ECM + UDC pullup fix (macOS!) | ✅ Готово | USB |
| A5 | WiFi WPA2-AES через новый wpa_supplicant | ✅ Готово | WiFi |
| A6 | zram swap с LZ4 | ✅ Готово | Память |
| A7 | Swapfile 32MB на microdrive при первом boot | ✅ Готово | Память |
| A8 | rc.local bug fix (Cacko + Debian) | ✅ Готово | Userspace |
| A9 | Power button long-press → reboot (userspace) | ✅ Готово | HW control |
| A10 | WiFi suspend/resume APM hook | ✅ Готово | Suspend |
| A11 | R_ARM_REL32 patch (gcc 12 .ko) | ✅ Готово | Ядро |
| A12 | head-sharpsl.S MMIO probe fix | ✅ Готово | Boot |
| A13 | qte_fb_shim.so (Qt2/fb ioctl bridge) | ✅ Готово | GUI |
| A14 | PCMCIA GPIO init patches (0004/0005/0006) | ✅ Готово | Hardware |
| A15 | 2.6.21 control baseline (toolchain верификация) | ✅ Готово | Сборка |
| A16 | Полная документация проекта (.md) | ✅ Готово | Документация |
| B1 | QPe GUI на 2.6.32 | 🔧 В процессе | GUI |
| B2 | Debian armel как современная база | 🔧 В процессе | Userspace |
| B3 | USB CDC-ECM без reset loop (валидация) | 🔧 В процессе | USB |
| B4 | NAND rootfs boot (devfs→DEVTMPFS) | 🔧 В процессе | Boot |
| B5 | GUI оптимизации (RAM 64MB, QPe старт) | 🔧 Спланировано | GUI |
| B6 | pata_pcmcia build 2.6.32 | 🔧 В процессе | Storage |
| C1 | Звук: OSS compat (WM8750 + QPe /dev/dsp) | 📋 Запланировано | Звук |
| C2 | Стабильный suspend/resume с SD rootfs | 📋 Запланировано | Suspend |
| C3 | Production SD образ (финальный) | 📋 Запланировано | Артефакт |
| C4 | Community документация | 📋 Запланировано | Документация |
| C5 | Font subsetting для QPe | 📋 Запланировано | GUI |
| C6 | prelink для Qt библиотек | 📋 Запланировано | GUI |
| C7 | Bluetooth CF адаптер | 📋 Запланировано | Hardware |

---

_Составлено: 2026-05-07 · Источники: MEMORY.md · STATUS.md · PLAN_2632.md · ROADMAP_2632_EXECUTION.md · GUI_AUDIT.md · KNOWLEDGE_BASE.md · PATCH_QUEUE.md_
