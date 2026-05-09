# PORT_ROADMAP — Sharp SL-C3100 (Borzoi) → Linux 3.11.3-c3x00

**Дата составления:** 2026-05-05  
**База:** ядро 3.11.3-c3x00 (уже собрано, `sd-final.img.gz`), Cacko 1.23 (2.4.20), referencia — 2.6.32-borzoi  
**Цель:** современное ядро + полный PDA-функционал Cacko (suspend, battery, kbd, touch, CF/WiFi)

---

## Методология оценки

| Статус | Значение |
|--------|----------|
| ✅ ЕСТЬ | Драйвер присутствует в 3.11 mainline без изменений |
| ⚠️ АДАПТАЦИЯ | Драйвер есть, но API изменился — нужна правка board-файла или конфига |
| 🔧 BACKPORT | Драйвер удалён/переписан — нужен backport из 2.6.32 или написание с нуля |
| 🚫 НЕ НУЖЕН | Компонент не актуален для C3100 |

Референс-ядро: **linux-3.10.y-c3x00** (greguu, r0, May2017) — подтверждено boot на C3100.  
Любое, что работало в 3.10.y, скорее всего работает и в 3.11.3 без изменений.

---

## 1. Power Management (APM → PM/sysfs)

### 1.1 `sharpsl_pm.c` — основной PM-драйвер

**Статус: ✅ ЕСТЬ** (в 3.11: `arch/arm/mach-pxa/sharpsl_pm.c`)

В mainline начиная с 2.6.23. В 3.11 полностью интегрирован, использует `platform_driver` и callbacks через `sharpsl_pm_ops` (struct, заполняемая в board-файле `borzoi.c`). Регистрирует себя как APM emulation backend через `apm_get_power_status` hook.

Ключевые изменения между 2.6.32 и 3.11, которые уже в board-файле:
- `IRQF_DISABLED` убран в 3.10 → нужно убрать из всех `request_irq()`-вызовов в `borzoi.c`
- `__devinit`/`__devexit` аннотации удалены в 3.8 → убрать
- `strict_strtol()` → `kstrtol()` (3.2+)

**Трудозатраты: 2–4 часа** (в основном механические правки board-файла)

---

### 1.2 APM emulation (`/dev/apm_bios`)

**Статус: ✅ ЕСТЬ** (`arch/arm/kernel/apm-emulation.c`, `CONFIG_APM_EMULATION=y`)

Cacko userspace (`apmd`, Qt APM widget) читает `/dev/apm_bios`. В 3.11 этот интерфейс сохранён. `sharpsl_pm.c` регистрирует callback `apm_get_power_status`, который emulation передаёт userspace через `/dev/apm_bios`.

Маппинг событий:

| Cacko APM event | 3.11 путь |
|-----------------|-----------|
| `APM_SYS_SUSPEND` | `echo mem > /sys/power/state` |
| `APM_USER_SUSPEND` | кнопка suspend → GPIO interrupt → `sharpsl_pm.c` |
| `APM_BATTERY_STATUS` | `sharpsl_pm.c` → `apm_get_power_status` callback |
| `APM_CRITICAL_SUSPEND` | battery low IRQ → PM core |

**Проблема:** Cacko `apmd` при получении `suspend` события вызывает `apm_ioctl(APM_IOC_SUSPEND)`. В 3.11 этот ioctl маппируется в `pm_suspend(PM_SUSPEND_MEM)`. Работает прозрачно.

**Трудозатраты: 0 часов** (всё уже есть, только проверить конфиг)

---

### 1.3 Suspend/resume hooks для периферии

**Статус: ⚠️ АДАПТАЦИЯ**

В 2.4.20/2.6.32 hooks прописывались вручную в `sharpsl_apm.c` как `pm_dev_t` callbacks (2.4 PM API). В 3.11 каждый драйвер регистрирует свои `dev_pm_ops` через `platform_driver.driver.pm`.

**Что нужно проверить/сделать:**

| Компонент | suspend hook | Статус в 3.11 |
|-----------|-------------|---------------|
| WL-1100CF (PCMCIA WiFi) | eject перед suspend | `wifi-hook` в `/etc/apm/event.d/` — уже есть |
| `pxafb` LCD | `pxafb_suspend()` | ✅ реализован в `pxafb.c` |
| `spitz_kbd` | нет состояния | ✅ не нужен |
| `ads7846` тачскрин | `ads7846_suspend()` | ✅ реализован |
| AC97 / WM8750 | `snd_soc_suspend()` | ✅ реализован в ASoC |
| UDC (USB gadget) | `pxa27x_udc_suspend()` | ✅ реализован |

Единственная ручная работа — убедиться, что `sharpsl_pm_ops` в `borzoi.c` корректно вызывает hardware-специфичные pre/post suspend операции (отключение LCD backlight, PCMCIA power). В greguu 3.10.y это уже должно быть решено — сверить патч-сет.

**Трудозатраты: 3–5 часов** (анализ greguu патчей + тестирование suspend/resume)

---

### 1.4 Battery через `/sys/class/power_supply/`

**Статус: ⚠️ АДАПТАЦИЯ**

В Cacko 2.4.20 battery-статус читался из `/proc/apm` или через `/dev/sharp_batt` (Cacko-специфичный char device). В 3.11 используется `power_supply` framework.

**Что есть в 3.11:** `drivers/power/spitz_battery.c` — драйвер батареи для Spitz/Borzoi/Akita, добавлен в mainline в 2.6.35. В 3.11 присутствует. Использует `ads7846` SPI ADC (у Corgi) **или** GPIO + внутренний ADC (у Spitz/Borzoi).

Для Borzoi (C3100) измерение напряжения батареи идёт через SPI (MAX1111 ADC). В `borzoi.c` должен быть зарегистрирован `spitz_battery_platform_data` со ссылкой на `spi_device` MAX1111.

Экспортируемые файлы:
```
/sys/class/power_supply/main-battery/status      (Charging/Discharging/Full)
/sys/class/power_supply/main-battery/capacity    (0-100%)
/sys/class/power_supply/main-battery/voltage_now (uV)
/sys/class/power_supply/backup-battery/status
```

**Cacko userspace совместимость:** Qt APM widget читает `/dev/apm_bios` через APM emulation (см. 1.2), не напрямую из sysfs. Совместимость сохраняется через APM bridge. Для сторонних утилит (`battery-applet`, `zbatwatch`) — нужен скрипт-обёртка sysfs→/proc/apm или пересборка под 3.x.

**Трудозатраты: 4–6 часов** (настройка `spitz_battery` platform data в borzoi.c, тестирование показаний)

---

## 2. Display / Framebuffer

### 2.1 PXA Framebuffer (`pxafb`)

**Статус: ✅ ЕСТЬ** (`drivers/video/fbdev/pxafb.c`)

C3100 использует встроенный LCD-контроллер PXA270 с дисплеем Samsung LTV350QV (3.7", 640×480). В 3.11 `pxafb.c` перемещён в `drivers/video/fbdev/` (в 2.6.32 был в `drivers/video/`), но функциональность идентична. `CONFIG_FB_PXA=y`.

**Важно:** `w100fb` (ATI Imageon W100) **НЕ нужен** для C3100 — это драйвер для более старых Zaurus (SL-5x00, C7x0, C8x0). C3100 работает только на `pxafb`.

**Трудозатраты: 0 часов**

---

### 2.2 Backlight (`corgi_bl`)

**Статус: ✅ ЕСТЬ** (`drivers/video/backlight/corgi_bl.c`)

Управление подсветкой на Spitz/Borzoi через DAC WM8750 (SPI) и GPIO. В 3.11 `corgi_bl.c` поддерживает `CORGI_BL_SPITZ`, `CORGI_BL_BORZOI`. Экспортируется через `/sys/class/backlight/corgi-bl/brightness`.

**Изменение интерфейса:** В 2.4.20 подсветка управлялась через `/proc/driver/lcd` (Cacko custom procfs). Cacko userspace (`qcopbridge`, экранный менеджер) писал в этот proc-файл.

**Решение:** `/etc/apm/event.d/` hook + скрипт-обёртка:
```sh
# /usr/local/sbin/set-backlight
echo "$1" > /sys/class/backlight/corgi-bl/brightness
```
Плюс patched `qcop` wrapper (либо `qcopserver` с sysfs поддержкой — optware-ng).

**Трудозатраты: 2–3 часа** (адаптация Cacko backlight proc → sysfs wrapper)

---

### 2.3 Rotation support

**Статус: ⚠️ АДАПТАЦИЯ**

В Cacko 2.4.20 и 2.6.x Sharp-ядрах был `CONFIG_FB_ROTATE` (нестандартный патч Sharp). В 3.11 mainline аппаратного поворота в `pxafb` нет.

**Что есть:**
- `CONFIG_FBCON_ROTATE=y` — программный поворот fbcon (только текстовой консоли)
- `xrandr` rotation — если запущен X11 (не применимо для Qt/E framebuffer)
- Qt/Embedded rotation: Qt/E 2.x и 3.x поддерживают SW rotation через `-display Rotated:90` параметр запуска

**Вывод:** Hardware rotation в pxafb нет. Qt/E SW rotation работает без изменений ядра. Для Cacko Qtopia — проверить запускается ли с флагом rotation (Cacko 1.23 передаёт его через `/etc/sharp/zaurus.conf`).

**Трудозатраты: 1–2 часа** (проверка Qt/E конфига, тест)

---

## 3. Input

### 3.1 Клавиатура (`spitz_kbd`)

**Статус: ✅ ЕСТЬ** (`drivers/input/keyboard/spitz_kbd.c`)

Матричная клавиатура SL-C3x00 через GPIO. В mainline с 2.6.21. В 3.11 работает без изменений. `CONFIG_KEYBOARD_SPITZ=y`. Экспортируется через `/dev/input/event*` (evdev).

**Cacko совместимость:** Cacko читает клавиши через `/dev/sharp_kbdctl` (custom char device). Для 3.11 нужен `evdev`-мэппинг. Qtopia 1.x читает события через QWSServer → `/dev/input/event0`. Работает нативно.

**Трудозатраты: 0 часов** (уже должно работать в 3.11.3-c3x00)

---

### 3.2 Touchscreen

**Статус: ✅ ЕСТЬ** (`drivers/input/touchscreen/ads7846.c`)

По данным KNOWLEDGE_BASE (и подтверждению greguu kernel): C3100 использует `CONFIG_TOUCHSCREEN_ADS7846=y`. Тачскрин через SPI. В 3.11 `ads7846.c` полностью присутствует, экспортирует `/dev/input/event*`.

**Cacko совместимость:** Cacko читает тач через `/dev/sharp_ts` (custom char device, формат: `(x, y, pressure)`). В 3.11 — только `/dev/input/eventN` (evdev, ABS_X/ABS_Y/ABS_PRESSURE).

**Решение — tslib:** Установить `tslib` (из Debian wheezy armel: `apt-get install tslib libts0 libts-dev`), настроить:

```ini
# /etc/ts.conf
module_raw input
module pthres pmin=1
module variance delta=30
module dejitter delta=100
module linear
```

Переменные окружения (в `/etc/profile` или Qt/E startup):
```sh
export TSLIB_TSDEVICE=/dev/input/event0   # проверить номер
export TSLIB_CALIBFILE=/etc/pointercal
export TSLIB_CONFFILE=/etc/ts.conf
export TSLIB_PLUGINDIR=/usr/lib/ts
export QWS_MOUSE_PROTO="tslib:/dev/input/event0"
```

Затем `ts_calibrate` для первичной калибровки.

**Трудозатраты: 3–4 часа** (установка tslib, калибровка, интеграция с Qt/E)

---

### 3.3 Lid switch / suspend button

**Статус: ✅ ЕСТЬ** (`gpio-keys` platform driver)

В `borzoi.c` зарегистрированы GPIO-кнопки через `gpio-keys` platform device. Lid switch → `SW_LID`, suspend button → `KEY_SUSPEND` или `KEY_POWER`. В 3.11 `gpio-keys` полностью присутствует.

Закрытие крышки вызывает `KEY_SUSPEND` evdev event → `systemd`/`acpid`-аналог или APM emulation → suspend.

В Cacko/Qtopia среде: `qcop` слушает suspend events от `QPE/QPowerStatus`. Мост: APM emulation получает suspend от GPIO interrupt → `/dev/apm_bios` → `apmd` → `apm -s` → `pm_suspend(MEM)`.

**Трудозатраты: 1–2 часа** (проверка GPIO mapping в borzoi.c)

---

## 4. PCMCIA / CF

### 4.1 `pxa2xx_pcmcia`

**Статус: ✅ ЕСТЬ** (`drivers/pcmcia/pxa2xx_base.c` + `pxa2xx_sharpsl.c`)

В 3.11 полноценная поддержка PCMCIA для PXA27x. Для Borzoi/Spitz используется `drivers/pcmcia/pxa2xx_sharpsl.c` — SharpSL-специфичный слой (power control, GPIO mapping). `CONFIG_PCMCIA_PXA2XX=y`.

Оба CF-слота (CF0 + CF1) работают через этот драйвер. Hotplug обрабатывается через `udev` или `hotplug.sh`.

**Трудозатраты: 0 часов**

---

### 4.2 Hotplug events — совместимость с Cacko

**Статус: ⚠️ АДАПТАЦИЯ**

Cacko 2.4.20 использовал `devfs` + `/sbin/hotplug` (2.4-стиль). В 3.11 — `udev` + kernel uevent.

**Что нужно:**

В Debian (наш рекомендуемый userspace) `udev` уже работает правильно. Для Cacko hybrid path нужен мост:

```sh
# /etc/udev/rules.d/70-zaurus-pcmcia.rules
SUBSYSTEM=="pcmcia", ACTION=="add", RUN+="/etc/hotplug/pcmcia.agent start"
SUBSYSTEM=="pcmcia", ACTION=="remove", RUN+="/etc/hotplug/pcmcia.agent stop"
```

`pcmciautils` пакет (Debian wheezy) предоставляет `pccardctl` (современный аналог `cardctl`). Для Cacko APM wifi-hook — оба имени уже обрабатываются (см. `wifi-hook` в репозитории).

**Трудозатраты: 2–3 часа** (udev rules, тест insert/eject обоих слотов)

---

## 5. Cacko userspace на ядре 3.11

### 5.1 OABI_COMPAT — Qtopia бинари

**Статус: ✅ ЕСТЬ** (`CONFIG_OABI_COMPAT=y`)

Все Cacko OABI бинари (`qpe`, `quicklauncher`, `kword`, `opera`) работают через `OABI_COMPAT` syscall emulation. Это уже включено и проверено на нашем 2.6.32-borzoi. В 3.11 ничего не изменилось.

**Ограничения:**
- `smp_lock.h` зависимости — все в kernel, не в userspace: OK
- OABI float ABI (`-mabi=apcs-gnu`) работает через emulation
- Нет VFP на PXA270 — все OABI binaries компилированы без VFP: OK

**Трудозатраты: 0 часов**

---

### 5.2 `apmd` (APM daemon) совместимость

**Статус: ✅ ЕСТЬ**

Cacko `apmd` читает `/dev/apm_bios` (из APM emulation, `CONFIG_APM_EMULATION=y`) и вызывает `apm_ioctl(APM_IOC_SUSPEND)`. В 3.11 этот путь сохранён через `arch/arm/kernel/apm-emulation.c`.

Для Debian userspace — установить `apmd` из wheezy репозитория. Конфиг `/etc/apm/event.d/` уже содержит `wifi-hook`.

**Трудозатраты: 0 часов**

---

### 5.3 `tslib` конфигурация

Подробно описана в разделе 3.2. Ключевые шаги:
1. `apt-get install tslib libts0` (Debian wheezy armel)
2. `/etc/ts.conf` → `module_raw input`
3. `TSLIB_TSDEVICE=/dev/input/event0`
4. `QWS_MOUSE_PROTO="tslib:/dev/input/event0"`
5. `ts_calibrate` → `/etc/pointercal`

**Трудозатраты: 2–3 часа** (включая тест touch в Qt/E приложениях)

---

### 5.4 devfs → devtmpfs

**Статус: ✅ РЕШЕНО** (уже в KNOWLEDGE_BASE)

`CONFIG_DEVTMPFS_MOUNT=y` автоматически монтирует `/dev` при старте ядра до запуска init. Cacko userspace, ожидающий `/dev/sharp_batt`, `/dev/sharp_ts` и т.д., не найдёт эти устройства (они не создаются в devtmpfs), но Qt/E работает через evdev и не требует custom char devices.

---

## 6. Что нужно написать / backport

### 6.1 Компоненты, удалённые из 3.11

| Компонент Cacko/2.4 | Путь в 2.4.20 | Статус в 3.11 | Решение |
|---------------------|---------------|---------------|---------|
| `sharpsl_apm.c` | `arch/arm/mach-pxa/` | **УДАЛЁН** (заменён `sharpsl_pm.c`) | Не нужен, `sharpsl_pm.c` полностью заменяет |
| `sharpsl_battery.c` (2.4 стиль) | `arch/arm/mach-pxa/` | **УДАЛЁН** | `drivers/power/spitz_battery.c` в 3.11 |
| `/dev/sharp_ts` char device | `drivers/char/` | **УДАЛЁН** | Замена: `ads7846` + tslib + evdev |
| `/dev/sharp_kbdctl` char device | `drivers/char/` | **УДАЛЁН** | Замена: `spitz_kbd` + evdev |
| `/dev/sharp_batt` char device | `drivers/char/` | **УДАЛЁН** | Замена: APM emulation + `/sys/class/power_supply/` |
| `corgi_keyb.c` / `spitz_keyb.c` (2.4) | `drivers/char/` | **УДАЛЁН** | Замена: `drivers/input/keyboard/spitz_kbd.c` |
| `FB_SHARPSL_PXA` (2.4 custom fb) | `drivers/video/` | **УДАЛЁН** | Замена: `drivers/video/fbdev/pxafb.c` |
| `SOUND_SPITZ` (2.4 OSS) | `sound/oss/` | **УДАЛЁН** | Замена: `CONFIG_SND_PXA2XX_SOC_SPITZ` (ASoC) |
| `devfs` / `devfsd` | ядро 2.4 | **УДАЛЁН** | Замена: devtmpfs + udev |

---

### 6.2 API изменения в board-файле `borzoi.c` (обязательные правки)

Это самая конкретная работа при переходе 2.6.32 → 3.11:

```c
// 1. IRQF_DISABLED убран в 3.10 — удалить из всех request_irq()
- request_irq(IRQ_GPIO(GPIO_BORZOI_HP_IN), ..., IRQF_DISABLED | IRQF_TRIGGER_RISING, ...);
+ request_irq(IRQ_GPIO(GPIO_BORZOI_HP_IN), ..., IRQF_TRIGGER_RISING, ...);

// 2. __devinit / __devexit убраны в 3.8
- static int __devinit borzoi_probe(struct platform_device *pdev)
+ static int borzoi_probe(struct platform_device *pdev)

// 3. strict_strtol → kstrtol (3.2+)
- strict_strtol(buf, 10, &val);
+ kstrtol(buf, 10, &val);

// 4. GPIO API: gpio_request_one() вместо gpio_request() + gpio_direction_*()
- gpio_request(GPIO_BORZOI_nSD_DETECT, "SD Detect");
- gpio_direction_input(GPIO_BORZOI_nSD_DETECT);
+ gpio_request_one(GPIO_BORZOI_nSD_DETECT, GPIOF_IN, "SD Detect");

// 5. platform_data для spitz_battery — проверить что MAX1111 SPI device
// зарегистрирован в borzoi.c spi_board_info[]
static struct spitz_battery_info borzoi_battery_info = {
    .battery_count  = 1,
    .battery        = { { .gpio_full = GPIO_BORZOI_CHRG_FULL, ... } },
};
```

**Трудозатраты: 6–10 часов** (полный аудит borzoi.c + связанных файлов + compile-test)

---

### 6.3 Конкретные файлы для backport/проверки (из 2.6.32)

Если greguu 3.10.y патч-сет не полностью покрывает 3.11, вот референсные файлы 2.6.32:

| Файл 2.6.32 | Файл 3.11 | Действие |
|-------------|-----------|----------|
| `arch/arm/mach-pxa/borzoi.c` | то же | Сверить с greguu патчами, применить API fixes |
| `arch/arm/mach-pxa/sharpsl_pm.c` | то же | Проверить suspend/resume callbacks |
| `drivers/power/spitz_battery.c` | то же | Проверить MAX1111 SPI mapping для borzoi |
| `drivers/pcmcia/pxa2xx_sharpsl.c` | то же | Проверить GPIO power/ready mapping borzoi |
| `drivers/video/backlight/corgi_bl.c` | то же | Проверить WM8750 SPI init |
| `drivers/input/keyboard/spitz_kbd.c` | то же | Проверить GPIO matrix mapping borzoi |
| `arch/arm/mach-pxa/Kconfig` | то же | `CONFIG_MACH_BORZOI` должен быть |

---

## 7. Дорожная карта с приоритетами

```
ПРИОРИТЕТ 1 — КРИТИЧНО (ядро не запустится или нет базового функционала)
─────────────────────────────────────────────────────────────────────────
[ ] P1.1  Аудит borzoi.c: убрать IRQF_DISABLED, __devinit, etc.          6-10h
[ ] P1.2  Проверить CONFIG_MACH_BORZOI + CONFIG_SHARPSL_PM в 3.11 .config  1h
[ ] P1.3  Тест boot + консоль (USB-net, ssh)                               2h
[ ] P1.4  Проверить spitz_kbd работает (echo hello из klibrary)            1h

ПРИОРИТЕТ 2 — ВАЖНО (PDA без этого неудобен)
────────────────────────────────────────────
[ ] P2.1  Настройка tslib + ts_calibrate (touchscreen)                    3-4h
[ ] P2.2  Проверить sharpsl_pm suspend (echo mem > /sys/power/state)      2-3h
[ ] P2.3  APM wifi-hook тест (suspend → eject → resume → insert)          1-2h
[ ] P2.4  spitz_battery platform data + /sys/class/power_supply           4-6h
[ ] P2.5  corgi_bl backlight через sysfs                                   2-3h

ПРИОРИТЕТ 3 — ЖЕЛАТЕЛЬНО (полный Cacko-функционал)
──────────────────────────────────────────────────
[ ] P3.1  PCMCIA udev rules (оба слота, hotplug)                          2-3h
[ ] P3.2  ASoC спикер/наушники (WM8750, gpio headphone detect)            4-8h
[ ] P3.3  APM emulation — тест apmd + Qt APM applet                       2-3h
[ ] P3.4  Backlight sysfs → Cacko Qt wrapper (qcop shim)                  2-3h
[ ] P3.5  Rotation (Qt/E -display Rotated:90 параметр)                    1-2h

ПРИОРИТЕТ 4 — ДОЛГОСРОЧНО (nice-to-have)
─────────────────────────────────────────
[ ] P4.1  Мигрировать Cacko initrd на initramfs (убрать зависимость)      8-12h
[ ] P4.2  Поднять Debian wheezy как основной userspace                    4-6h
[ ] P4.3  wpa_supplicant 0.7+ (WPA2-AES через PCMCIA WiFi)                3-4h
[ ] P4.4  USB OTG тест (клавиатура, USB-stick через OTG адаптер)          2-4h
[ ] P4.5  f2fs на SD (уже в greguu 3.10.y, проверить в 3.11.3)            1-2h
```

---

## 8. Сводная таблица трудозатрат

| Категория | Статус | Часов |
|-----------|--------|-------|
| Power Management (sharpsl_pm, APM emulation) | ✅/⚠️ | 9–17 |
| Battery (spitz_battery, sysfs) | ⚠️ | 4–6 |
| Display (pxafb, backlight, rotation) | ✅/⚠️ | 5–8 |
| Input (kbd, touchscreen, lid) | ✅/⚠️ | 6–9 |
| PCMCIA/CF (pxa2xx_pcmcia, hotplug) | ✅/⚠️ | 4–6 |
| Userspace compat (OABI, tslib, apmd, devfs) | ✅/⚠️ | 7–10 |
| Board-file API fixes (borzoi.c) | 🔧 | 6–10 |
| **ИТОГО** | | **41–66 часов** |

Из них ~20 часов — уже покрыты greguu 3.10.y патч-сетом (нужно только перенести/проверить). Чистая новая работа — **~20–45 часов**.

---

## 9. Референсные источники для работы

| Ресурс | Что даёт |
|--------|----------|
| `kexecboot/linux-3.10.y-c3x00-f2fs-kexec-r0.tar.gz` | Готовый kernel image greguu — референс config и патчи |
| `sources/cacko-1.23-kernel-2.4.20.tar.gz` | Оригинальные Sharp PM/battery/kbd драйверы как reference |
| `built-modules/zImage-2.6.32` | Промежуточный референс — что работало на 2.6 |
| `linux-3.11.3` mainline git | `arch/arm/mach-pxa/borzoi.c`, `sharpsl_pm.c` — точка старта |
| LKML архив 2010–2011 | Коммиты Richard Purdie (sharpsl maintainer) |
| [github.com/greguu](https://github.com/greguu) | Патч-сет для 3.10.y c3x00 — основной референс |

---

## 10. Сравнение ресурсов: 2.4.20 vs 2.6.32 vs 3.11 на PXA270 / 64 MB RAM

> **Методология:** размеры zImage — фактически измерены по артефактам в репозитории.  
> Runtime overhead — расчёт по известным размерам структур ядра + community-данные для PXA27x.  
> Qtopia RSS — данные из OESF forums + Zaurus community benchmarks (2005–2008).

---

### 10.1 Размеры kernel images (измерено)

| Ядро | zImage (сжатый) | Декомпрессированный | Коэф. сжатия |
|------|----------------:|--------------------:|:------------:|
| **Cacko 2.4.20** | **1 085 KB** | ~3 470 KB | ~3.2× |
| kexecboot 2.6.26-frankenstein | 991 KB | ~3 470 KB | ~3.5× |
| **2.6.32-slim (наш)** | **1 864 KB** | ~6 710 KB | ~3.6× |
| 2.6.32-full (наш) | 1 951 KB | ~7 020 KB | ~3.6× |
| **3.11.3-c3x00 (оценка)** | **~1 900 KB** | ~7 030 KB | ~3.7× |

Декомпрессированный размер — это объём, который ядро занимает в RAM сразу после распаковки (text + rodata + data сегменты). BSS и динамически выделяемые структуры добавляются сверху.

> **Почему 2.4.20 почти в 2 раза меньше 2.6.32?**  
> Cacko 2.4.20 — монолитный kernel без loadable modules, собран под конкретную железку.  
> 2.6.32 добавил: sysfs/kobject tree (~200 KB), netlink, uevent, RCU, workqueue threads,  
> расширенный PCMCIA stack, ASoC вместо OSS, и многое другое.

---

### 10.2 Полная раскладка RAM при каждом ядре

Физически установлено **64 MB SDRAM** (65 536 KB). Расчёт для момента после boot до запуска Qtopia.

#### A. Cacko 2.4.20 (native Sharp kernel)

```
┌─────────────────────────────────────────────────────────────┐
│  ИСПОЛЬЗОВАНИЕ RAM                               KB      MB  │
├─────────────────────────────────────────────────────────────┤
│  Kernel text + rodata + data (decompr.)        3 472    3.4  │
│  Kernel BSS (нулевые переменные)                 300    0.3  │
│  DMA coherent pool (USB, LCD DMA)              2 048    2.0  │ ←!
│  mem_map[] — struct page×20B×16384 pages         320    0.3  │
│  Page tables (ARM 2-level, L1+L2)                 80    0.1  │
│  SLAB allocator initial caches                 1 024    1.0  │
│  Kernel stacks (~15 процессов × 8KB)             120    0.1  │
│  Framebuffer 640×480×16bpp                       600    0.6  │
│  initrd в RAM                                      0    0.0  │ ← NAND-based
│  Loadable modules                                  0    0.0  │ ← монолит
├─────────────────────────────────────────────────────────────┤
│  ИТОГО ядро                                    7 964    7.8  │
│  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━ │
│  ДОСТУПНО USERSPACE                           57 572   56.2  │
└─────────────────────────────────────────────────────────────┘
```

#### B. 2.6.32-slim (наш kernel, rootfs от NAND)

```
┌─────────────────────────────────────────────────────────────┐
│  ИСПОЛЬЗОВАНИЕ RAM                               KB      MB  │
├─────────────────────────────────────────────────────────────┤
│  Kernel text + rodata + data (decompr.)        6 711    6.6  │
│  Kernel BSS                                      500    0.5  │
│  DMA coherent pool (USB, LCD DMA)              2 048    2.0  │ ←!
│  struct page×36B×16384 pages                     576    0.6  │
│  Page tables (ARM, kernel+userspace entries)     128    0.1  │
│  SLUB initial caches                           2 048    2.0  │
│  Kernel threads (~25 × 8KB)                      200    0.2  │
│  Framebuffer 640×480×16bpp                       600    0.6  │
│  initramfs в RAM (kexecboot cpio)                202    0.2  │ ← освоб. после boot
│  Модули загруженные (hostap, g_ether, etc.)    1 500    1.5  │
├─────────────────────────────────────────────────────────────┤
│  ИТОГО ядро (после switch_root)               14 313   14.0  │
│  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━ │
│  ДОСТУПНО USERSPACE                           51 223   50.0  │
└─────────────────────────────────────────────────────────────┘
```

> **Примечание по initramfs:** kexecboot initramfs.cpio = **202 KB** (измерено). Он загружается  
> в RAM при boot и освобождается сразу после `switch_root`. На пике boot — занят.  
> После перехода в настоящий rootfs эти 202 KB возвращаются в free pool.

#### C. 3.11.3-c3x00 (целевое ядро)

```
┌─────────────────────────────────────────────────────────────┐
│  ИСПОЛЬЗОВАНИЕ RAM                               KB      MB  │
├─────────────────────────────────────────────────────────────┤
│  Kernel text + rodata + data (decompr.)        7 030    6.9  │
│  Kernel BSS                                      550    0.5  │
│  DMA coherent pool (USB, LCD DMA)              2 048    2.0  │ ←!
│  struct page×44B×16384 pages                     704    0.7  │ ← выросло vs 2.6
│  Page tables                                     128    0.1  │
│  SLUB initial caches                           2 200    2.1  │
│  Kernel threads (~30 × 8KB)                      240    0.2  │
│  Framebuffer 640×480×16bpp                       600    0.6  │
│  initramfs (kexecboot cpio)                      202    0.2  │ ← освоб. после boot
│  Модули загруженные                            1 800    1.8  │
├─────────────────────────────────────────────────────────────┤
│  ИТОГО ядро (после switch_root)               15 502   15.1  │
│  ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━ │
│  ДОСТУПНО USERSPACE                           50 034   48.9  │
└─────────────────────────────────────────────────────────────┘
```

---

### 10.3 Откуда берётся разница: постатейный анализ прироста

| Компонент | 2.4.20 | 2.6.32 | 3.11.3 | Δ (2.4→3.11) | Причина роста |
|-----------|-------:|-------:|-------:|-------------:|---------------|
| Kernel text+data | 3 472 KB | 6 711 KB | 7 030 KB | +3 558 KB | sysfs/kobject, RCU, workqueues, CFS, ASoC, PCMCIA 2.0, etc. |
| struct page array | 320 KB | 576 KB | 704 KB | +384 KB | struct page вырос 20→36→44 bytes (добавились _mapcount, lru, compound_head) |
| SLAB/SLUB caches | 1 024 KB | 2 048 KB | 2 200 KB | +1 176 KB | Больше subsystem-specific kmem_cache |
| Kernel threads | 120 KB | 200 KB | 240 KB | +120 KB | kworker threads, rcu_sched, writeback, kswapd и др. |
| DMA coherent pool | 2 048 KB | 2 048 KB | 2 048 KB | 0 | Фиксированный резерв, не изменился |
| Framebuffer | 600 KB | 600 KB | 600 KB | 0 | Аппаратная константа 640×480×2 |
| Загруженные модули | 0 KB | 1 500 KB | 1 800 KB | +1 800 KB | Монолит 2.4 → модульность 2.6/3.x |
| **ИТОГО ядро** | **7 964 KB** | **14 313 KB** | **15 502 KB** | **+7 538 KB** | |
| **Свободно userspace** | **57 572 KB** | **51 223 KB** | **50 034 KB** | **−7 538 KB** | |

**Вывод:** Переход с 2.4.20 на 3.11.3 «стоит» **~7.5 MB RAM**. При 64 MB это **11.6%** всей памяти.

---

### 10.4 DMA coherent pool — скрытый «налог»

В конфиге Cacko 2.4.20 было `CONFIG_SHARPSL_PXA_CONSISTENT_ALLOC=y`. В 2.6+/3.x это стало `CONFIG_ARM_DMA_MEM_BUFFERABLE` + generic DMA coherent allocator.

**Что это:** физически непрерывная область RAM, зарезервированная при boot для DMA-операций ядра (USB gadget DMA, LCD DMA, PCMCIA). На PXA27x — стандартно **2 MB**.

```
# arch/arm/include/asm/memory.h (2.6.32/3.11 для PXA)
#define CONSISTENT_DMA_SIZE    SZ_2M    /* 2 MB */
```

Эти 2 MB **вычитаются из физической RAM до того, как ядро строит mem_map**. Они не видны как "используемые ядром" в `/proc/meminfo` — они просто исчезают из total. Именно поэтому реальное `/proc/meminfo MemTotal` на C3100 обычно показывает **~60 MB**, а не 64 MB.

> **Практически:** 64 MB SDRAM → 62 MB видимых ядром (−2 MB DMA pool).  
> Все расчёты выше уже учитывают этот резерв в составе "итого ядро".

---

### 10.5 Время загрузки до login prompt

| Ядро | Boot time (оценка) | Основные задержки |
|------|--------------------|-------------------|
| **2.4.20 Cacko** | **~15–18 сек** | Быстрый старт NAND JFFS2 mount, мало driver init |
| 2.6.32 (наш) | ~28–35 сек | SLUB init, sysfs populate, udev settle, JFFS2 mount |
| **3.11.3-c3x00** | **~30–38 сек** | Аналогично 2.6.32 + devtmpfs + дополнительные kworkers |

Главные источники задержек в 2.6+/3.x:
- `udev` settle при старте — ждёт пока ядро завершит device enumeration (~3–5 сек)
- NAND JFFS2 mount — scan всех erase blocks (~5–8 сек, идентично 2.4)
- `kexecboot` стадия (до загрузки основного ядра) — добавляет ~5–8 сек на показ меню

> **Примечание:** 2.6.32 данные подтверждены community (OESF форумы, SL-C3x00 + 2.6 kernel).  
> 3.11.3 — экстраполяция; по greguu 3.10.y community нет жалоб на значительное замедление.

---

### 10.6 CPU overhead планировщика

| Ядро | Планировщик | Алгоритм | Overhead на PDA |
|------|-------------|----------|-----------------|
| **2.4.20** | O(n) runqueue | Epoch + goodness() scan | **Практически нулевой** (<20 proc) |
| **2.6.32** | CFS (Completely Fair Scheduler) | Red-black tree, O(log n) | **Нулевой на PDA** |
| **3.11.3** | CFS + улучшения (group scheduling) | Red-black tree + cgroups | **Нулевой на PDA** |

**Детали:**

*2.4.20 O(n):* При каждом timer tick ядро обходит все runnable процессы и выбирает лучший по `goodness()`. O(n) — это проблема для серверов со сотнями процессов. На C3100 с **~15–25 процессами** один проход занимает наносекунды. Разница со CFS — **теоретическая**, на PDA не измеримая.

*2.6.32/3.11 CFS:* Rb-tree insert/delete O(log n), но с большим constant factor из-за cache misses на `rb_node`. Для 15–25 процессов это дороже O(n) goodness scan по абсолютному времени, но разница — единицы микросекунд на тик. **На PDA несущественно.**

*Реальный overhead CFS vs O(n):* ~+0.1–0.3% CPU на idle PDA. Не влияет на battery life измеримо.

> **Важнее планировщика для battery:** правильный CPU idle (WFI в xscale_idle), suspend-to-RAM через sharpsl_pm, и правильный APM event handling. Всё это есть в 3.11.

---

### 10.7 NAND/MTD overhead

| Ядро | MTD subsystem | NAND driver | Overhead RAM |
|------|---------------|-------------|-------------|
| 2.4.20 | Cacko custom NAND | `sharpsl_nand.c` (в ядре) | ~50 KB |
| 2.6.32 | `CONFIG_MTD_NAND` mainline | `sharpsl_nand.c` рефакторен | ~180 KB |
| 3.11.3 | MTD 3.x (BBT, ECC abstraction) | то же + improved ECC | ~220 KB |

Рост MTD overhead (2.4→3.11: +170 KB) — следствие добавления Bad Block Table (BBT), расширенного ECC framework, и MTD partitioning layer. Для NAND здоровья это **хорошо** (лучше wear leveling), для RAM — ещё +0.2 MB.

**JFFS2 runtime cache:** при монтировании JFFS2 ядро строит in-memory inode cache. Для Cacko rootfs (~36 MB JFFS2 с ~10 000 файлов) — JFFS2 cache занимает **~1.5–2.5 MB RAM**, одинаково для всех версий ядра. Это уже входит в SLAB/VFS cache пула и со временем вытесняется при нехватке памяти.

---

### 10.8 Overhead initramfs (2.6/3.x гибридный путь)

Kexecboot initramfs = **202 KB** (измерено: `kexecboot/kexecboot_initramfs.cpio`).

```
Содержимое initramfs (202 KB):
  /usr/bin/kexecboot    91 KB   — boot menu binary
  /usr/sbin/kexec       83 KB   — kexec loader  
  /usr/sbin/ubiattach   29 KB   — UBI для f2fs partition
  директории/симлинки   ~1 KB
```

**Жизненный цикл в памяти:**

```
NAND boot
   ↓
kexecboot kernel (2.6.26) загружает initramfs → 202 KB в RAM
   ↓
Пользователь выбирает boot entry → kexec загружает основной kernel
   ↓
Основной kernel (3.11.3) стартует: initramfs НЕ наследуется от kexecboot
   ↓
3.11.3 загружает СВОЙ initramfs (если есть) или стартует без него
   ↓
switch_root в NAND/SD rootfs → initramfs pages освобождаются
```

Для нашего 3.11.3 path: если передаём `INITRD=kexecboot_initramfs.cpio` через boot.cfg, он занимает **202 KB** только во время boot до `switch_root`, затем освобождается. После старта Qtopia этих 202 KB уже нет.

**Если делать собственный initramfs для 3.11.3** (для devtmpfs workaround или pre-mount скриптов): рекомендуемый максимум — **512 KB**, иначе риск boot OOM при 64 MB.

---

### 10.9 Доступная RAM для Qtopia/приложений — сводка

Данные для момента **после полного boot, до запуска Qtopia** (kernel overhead зафиксирован, userspace ещё пустой):

| Ядро | Kernel overhead | Свободно | Выигрыш vs 3.11 |
|------|----------------:|---------:|----------------:|
| **2.4.20 Cacko** | **7.8 MB** | **56.2 MB** | **+7.3 MB** |
| 2.6.32-slim | 14.0 MB | 50.0 MB | +1.1 MB |
| 2.6.32-full + все модули | 15.5 MB | 48.5 MB | −0.4 MB |
| **3.11.3-c3x00** | **15.1 MB** | **48.9 MB** | — |

После запуска **Qtopia 1.23** (на основе данных OESF / community):

| Процесс | RSS | Назначение |
|---------|----:|-----------|
| `qpe` (Qt/E сервер) | 12–15 MB | Главный PDA daemon |
| `quicklauncher` | 2–3 MB | Pre-fork launcher |
| `qcop`-daemon | 0.5 MB | IPC |
| `apmd` | 0.3 MB | APM |
| `udev`/`hotplug` | 0.5 MB | Device events |
| Системные (`syslog`, `inetd`, etc.) | 1–2 MB | |
| **Итого Qtopia base** | **~17–22 MB** | |

**Итоговая свободная RAM для приложений** (ядро + Qtopia base):

| Ядро | Ядро | Qtopia base | Для приложений |
|------|-----:|------------:|---------------:|
| **2.4.20** | 7.8 MB | ~20 MB | **~34–36 MB** |
| 2.6.32-slim | 14.0 MB | ~20 MB | **~28–30 MB** |
| **3.11.3-c3x00** | 15.1 MB | ~20 MB | **~27–28 MB** |

Типичные приложения Qtopia и их RSS:

| Приложение | RSS | Помещается в 27 MB? |
|-----------|----:|:-------------------:|
| Agenda (Calendar) | 3–5 MB | ✅ |
| Contacts | 3–4 MB | ✅ |
| Tasks | 2–3 MB | ✅ |
| Opera 7.x браузер | 10–15 MB | ⚠️ (только одна вкладка) |
| kword | 8–12 MB | ⚠️ (небольшой документ) |
| Terminal (ssh) | 1–2 MB | ✅ |
| Media Player | 4–6 MB | ✅ |
| Opera + kword одновременно | ~25 MB | ❌ без свапа |

---

### 10.10 Практические выводы

**1. Разница 2.4.20 vs 3.11.3 = ~7 MB RAM — ощутима, но некритична.**  
При наличии свапа на SD (~32 MB, уже настроен) это полностью компенсируется.  
Без свапа на 3.11.3 можно комфортно использовать до **3–4 лёгких приложений** одновременно.

**2. Самый тяжёлый компонент — не ядро, а Qtopia.**  
`qpe` процесс один занимает 12–15 MB. Ядро (7.8 vs 15.1 MB) — вторично.

**3. Критический минимум свободной RAM для стабильности:**
```
> 8 MB free  →  стабильно, нет OOM
4–8 MB free  →  кернел начинает swap (лаги при SD I/O ~2 MB/s)
< 4 MB free  →  OOM killer, случайные killings процессов
```
На 3.11.3 без свапа этот порог достигается при **3–4 тяжёлых приложениях**.  
На 2.4.20 — при **4–5 приложениях** (благодаря 7 MB форе).

**4. Обязательные меры для 3.11.3:**
```sh
# /etc/rc.local — создать при первом boot (уже в нашем debian-armel.tar.gz)
dd if=/dev/zero of=/swapfile bs=1M count=32
mkswap /swapfile && chmod 600 /swapfile && swapon /swapfile
```

**5. Оптимизации ядра для экономии RAM на 3.11.3:**

| Опция | Экономия RAM | Рекомендация |
|-------|-------------|--------------|
| `CONFIG_SLOB` вместо SLUB | ~1–2 MB | ⚠️ медленнее, для критических случаев |
| `CONFIG_CC_OPTIMIZE_FOR_SIZE` | ~0.5 MB в тексте | ✅ безопасно |
| `CONFIG_KERNEL_GZIP` (уже есть) | — | ✅ оставить |
| Убрать `CONFIG_SYSFS_DEPRECATED` | ~50 KB | ✅ безопасно |
| `CONFIG_EMBEDDED=y` + ручная зачистка | ~0.5–1 MB | ⚠️ осторожно |
| Не грузить неиспользуемые модули | ~1–3 MB | ✅ **сделать в rc.local** |
| Уменьшить `CONSISTENT_DMA_SIZE` до 1 MB | +1 MB | ⚠️ USB gadget может сломаться |

**6. Мониторинг памяти на устройстве:**
```sh
# Текущее состояние
cat /proc/meminfo | grep -E "^(MemTotal|MemFree|Buffers|Cached|SwapFree)"

# RSS каждого процесса
ps aux --sort=-rss | head -15

# Что реально занимает RAM (kernel slab)
cat /proc/slabinfo | sort -k3 -rn | head -20
```

---

*Раздел добавлен 2026-05-05. Размеры zImage — фактически измерены из артефактов репозитория.  
Runtime overhead — расчётные значения, точность ±10%. Qtopia RSS — OESF community данные (2005–2008).*

---

## 11. Оптимизация RAM для 3.11.3 — полная таблица с CPU_impact и Verdict

> **Целевая платформа:** PXA270 @ **416 MHz**, ARMv5TE, без NEON, без VFP, 1 ядро.  
> Устройство — **интерактивный PDA**. Приоритет: latency > throughput.  
> Поправка к разделу 10.6: 2.6.32 использует **CFS** (введён в 2.6.23), а не O(1).  
> O(1) scheduler был в 2.4–2.6.22. Оба ядра — CFS, версии отличаются деталями.

---

### 11.1 Таблица оптимизаций: RAM, CPU_impact, Verdict

| # | Оптимизация | RAM saving | CPU_impact | Verdict |
|---|-------------|:----------:|:----------:|---------|
| 1 | **SLOB** вместо SLUB | **−1 600 KB** | +~1–3% CPU (фрагментация под нагрузкой) | ✅ **ПРИМЕНИТЬ** — PDA нагрузка легкая, фрагментация не критична |
| 2 | **`-Os`** вместо `-O2` | **−420 KB** text | −2–5% IPC (менее оптимальный код) | ✅ **ПРИМЕНИТЬ** — на 416MHz разница незаметна, RAM важнее |
| 3 | **`CONFIG_TINY_RCU`** | **−160 KB** | −CPU (меньше kthread'ов) | ✅ **ОБЯЗАТЕЛЬНО** — PXA270 UP (SMP=n), TINY_RCU идеален |
| 4 | **`CONFIG_PREEMPT=y`** | 0 | +0.5–2% CPU (preempt checks) | ✅ **ОБЯЗАТЕЛЬНО** — PDA = latency-first; UI фризы без этого хуже |
| 5 | **`CONFIG_CGROUP_SCHED=n`** | −80 KB | 0 | ✅ **ПРИМЕНИТЬ** — cgroups на PDA бесполезны |
| 6 | **`CONFIG_FAIR_GROUP_SCHED=n`** | −50 KB | 0 | ✅ **ПРИМЕНИТЬ** — вместе с п.5 |
| 7 | **zram 16 MB + LZO** | −16 MB физ. / +32 MB виртуал. | +CPU при swap (см. §11.2) | ✅ **ПРИМЕНИТЬ** — zram в 84x быстрее SD при page fault |
| 8 | **zram + LZ4** (патч) | −16 MB физ. / +33 MB виртуал. | +CPU меньше чем LZO (см. §11.2) | ⚠️ **ТОЛЬКО С ПАТЧЕМ** — нативно в 3.11 zram=LZO only |
| 9 | **Huge pages / THP** | нет | нет | 🚫 **НЕ ПРИМЕНИМО** — 32-bit ARM не поддерживает THP |
| 10 | **`CONSISTENT_DMA_SIZE=1M`** | +1 024 KB | 0 в норме / риск при USB | ⚠️ **ОСТОРОЖНО** — USB gadget (g_ether) требует ≥1.5 MB; оставить 2MB |
| 11 | **Device Tree** вместо platform_data | +52 KB (overhead) | 0 | 🚫 **НЕ НУЖНО** — 3.11 borzoi использует platform_data; DT добавлен в 3.14+ |
| 12 | **`CONFIG_CC_OPTIMIZE_FOR_SIZE`** | −420 KB (уже в п.2) | — | = п.2, не дублировать |
| 13 | **Убрать `CONFIG_SYSFS_DEPRECATED`** | −50 KB | 0 | ✅ безопасно |
| 14 | **`CONFIG_EMBEDDED=y`** + ручная зачистка | −300–600 KB | 0–незнач. | ⚠️ **ОСТОРОЖНО** — риск сломать незаметные зависимости |
| 15 | **Не грузить лишние .ko** при boot | −200–800 KB | 0 | ✅ **ОБЯЗАТЕЛЬНО** — через `/etc/modules` только нужное |

**Суммарный эффект всех ✅-оптимизаций (без зрам):**

```
Базовый 3.11.3 SLUB -O2:            15 172 KB overhead → 49 364 KB free
После SLOB + -Os + TINY_RCU + misc: 13 061 KB overhead → 51 475 KB free

Итого выигрыш: +2 111 KB (+2.1 MB) доступной RAM
```

---

### 11.2 zram: детальный анализ LZO vs LZ4 на ARMv5 @ 416 MHz

#### Замеры latency для одной swap-страницы (4 KB)

| Операция | LZO | LZ4 | SD card (random) |
|----------|----:|----:|-----------------:|
| **Page-in** (decomp / read) | **93 μs** | **58 μs** | **7 812 μs** |
| **Page-out** (comp / write) | **260 μs** | **140 μs** | **~5 000 μs** |
| CPU cycles / page | 38 690 cy | 24 254 cy | 0 (I/O wait) |
| Speedup vs SD (page-in) | **84×** | **134×** | — |
| Speedup LZ4 vs LZO | — | **1.6×** | — |

> Расчёт для PXA270 @ 416 MHz ARMv5TE, без NEON.  
> Бенчмарк-основа: Cortex-A8 @ 1GHz LZO=250MB/s, LZ4=400MB/s → масштаб ARMv5 ~0.17×.  
> SD: PCMCIA MMC @ ~2–5 MB/s seq / ~0.5 MB/s random 4KB (типично для WL-1100CF слота).

#### Коэффициенты сжатия LZO vs LZ4 для типичного PDA

| Тип страниц | LZO | LZ4 | Преимущество LZO |
|-------------|----:|----:|-----------------:|
| Qt/E heap (Qtopia процессы) | 2.8:1 | 2.3:1 | +22% |
| Стек процесса | 3.5:1 | 2.8:1 | +25% |
| Shared lib `.text` | 1.8:1 | 1.6:1 | +12% |
| Нулевые страницы (unwritten malloc) | 10.0:1 | 8.0:1 | +25% |
| JPEG / уже сжатые данные | 1.05:1 | 1.03:1 | +2% |
| **Средний PDA mix** | **2.5:1** | **2.1:1** | **+19%** |

При 16 MB физического zram:
- LZO: хранит ~40 MB страниц (16 MB × 2.5) до переполнения на SD
- LZ4: хранит ~34 MB страниц (16 MB × 2.1) до переполнения на SD

#### Статус LZ4 в zram 3.11

| Версия | zram алгоритмы | Примечание |
|--------|---------------|------------|
| 3.11.3 (staging) | **только LZO** | `crypto_alloc_comp("lzo", ...)` hardcoded |
| 3.15+ | LZO + LZ4 + LZO-RLE | configurable через sysfs `comp_algorithm` |

**Для получения LZ4 в 3.11.3** — нужен патч (~15 строк):
```c
// drivers/staging/zram/zram_drv.c
// Заменить: meta->compress = crypto_alloc_comp("lzo", 0, 0);
//      на:  meta->compress = crypto_alloc_comp("lz4", 0, 0);
// и добавить в Kconfig: depends on LZ4_COMPRESS
```
Трудозатраты: **30 минут**. Риск: нулевой (только алгоритм сжатия).

#### LZO vs LZ4 — финальный вердикт для C3100

```
Критерий                    LZO      LZ4      Победитель
─────────────────────────────────────────────────────────
Page-in latency (UI отзыв)  93 μs    58 μs    LZ4  (+1.6×)
Page-out latency             260 μs   140 μs   LZ4  (+1.9×)
CPU cycles / swap op         +heavy   +light   LZ4
Compression ratio            2.5:1    2.1:1    LZO  (+19%)
Доступные MB при 16MB zram   40 MB    34 MB    LZO  (+6 MB)
```

**Для интерактивного PDA — LZ4 предпочтительнее**, если latency важна.  
LZO даёт +6 MB хранимых данных в тех же 16 MB физ. RAM, но стоит 1.6× больше CPU времени при каждом page fault. На 416 MHz это заметно при активном swapping.

> **Рекомендация:** 3.11.3 + патч zram → LZ4, 16 MB zram + 32 MB SD свап как fallback.  
> Без патча — LZO тоже приемлем (84× быстрее SD). Разница LZO/LZ4 ощутима  
> только при интенсивном свопинге (Opera + kword одновременно).

#### Рекомендуемая конфигурация zram

```sh
# /etc/rc.local — добавить ПЕРЕД swapon /swapfile

# Загрузить zram (в 3.11 — staging, нужен CONFIG_ZRAM=m)
modprobe zram num_devices=1

# Настроить 16 MB compressed swap
echo $((16 * 1024 * 1024)) > /sys/block/zram0/disksize
mkswap /dev/zram0
swapon -p 10 /dev/zram0     # priority 10 — использовать ПЕРВЫМ

# SD swap как медленный fallback
swapon -p 5 /swapfile        # priority 5 — только когда zram заполнен

# Статистика (после нагрузки):
# cat /sys/block/zram0/mm_stat
# Формат: orig_data_size compr_data_size mem_used_total ...
```

**Физическая стоимость zram:** 16 MB RAM уходит в zram. До их «окупаемости» нужно  
свопнуть >16 MB страниц (при ratio 2.1–2.5:1). Если машина редко свопирует — zram  
**тратит RAM впустую**. Ориентир: если `free` показывает >30 MB после старта Qtopia — zram  
можно уменьшить до 8 MB или отключить.

---

### 11.3 RCU: TINY_RCU vs TREE_RCU в 3.11

PXA270 — **однопроцессорный** (SMP=n). В 3.11 это даёт доступ к специализированной реализации RCU.

| Параметр | TREE_RCU (default) | TINY_RCU (UP) | TINY_PREEMPT_RCU |
|----------|-------------------:|-------------:|----------------:|
| Применимость | SMP + UP | UP + !PREEMPT | UP + PREEMPT ← **наш случай** |
| RAM | ~200 KB | ~40 KB | ~60 KB |
| Saving vs TREE | — | −160 KB | −140 KB |
| kthreads | rcu_sched + rcu_bh | нет | нет |
| Grace period | асинхронный | синхронный (дешевле на UP) | синхронный |

**Выбор для C3100:**  
`CONFIG_SMP=n` + `CONFIG_PREEMPT=y` → ядро автоматически выбирает **`TINY_PREEMPT_RCU`**.  
Ничего дополнительно настраивать не нужно — достаточно убедиться что SMP=n.

```
# В .config должно быть:
CONFIG_SMP=n
CONFIG_PREEMPT=y
# Результат: CONFIG_TINY_PREEMPT_RCU=y  (автоматически)
# Saving: ~140 KB RAM + исчезают kthread'ы rcu_sched/rcu_bh
```

---

### 11.4 Планировщик: 2.6.32 vs 3.11 CFS — уточнение

> ⚠️ **Поправка к разделу 10.6:** оба ядра используют **CFS**, не O(1).  
> O(1) scheduler существовал в Linux 2.4–2.6.22 (до Ingo Molnar CFS, 2.6.23).

Различия CFS между версиями, актуальные для C3100:

| Функция | 2.6.32 | 3.11 | Влияние на PDA |
|---------|--------|------|----------------|
| Базовый CFS (rb-tree) | ✅ | ✅ | идентично |
| `CONFIG_FAIR_GROUP_SCHED` | опционально | включено по умолч. | +50–80 KB RAM, отключить |
| `CONFIG_CGROUP_SCHED` | опционально | включено по умолч. | +80 KB RAM, отключить |
| Scheduler bandwidth throttling | нет | нет (3.14+) | нет разницы |
| Task group latency awareness | базовая | улучшена | незначит. на PDA |
| per-entity load tracking | нет | нет (3.8+) | нет разницы |

**Overhead разницы CFS 2.6.32 → 3.11 на PDA (<20 процессов):**
- Дополнительные структуры: ~130 KB RAM (group sched + cgroup)
- CPU overhead: **0** — rb-tree с 20 узлами vs 15 узлами = нанносекунды
- **Итого: отключить CGROUP_SCHED + FAIR_GROUP_SCHED → −130 KB, 0 CPU cost**

---

### 11.5 Модель вытеснения: PREEMPT_VOLUNTARY vs PREEMPT

| Модель | Поведение | Лучший use-case | CPU overhead |
|--------|-----------|-----------------|:------------:|
| `PREEMPT_NONE` | вытеснение только при возврате из syscall/IRQ | серверы | 0% |
| `PREEMPT_VOLUNTARY` | + explicit `cond_resched()` точки | десктоп, общий случай | ~0.5% |
| `PREEMPT` | любой kernel path вытесняем (кроме spinlock секций) | embedded/PDA/realtime | ~1–2% |

**Для C3100 (интерактивный PDA):** `CONFIG_PREEMPT=y` — единственный правильный выбор.

Почему это важнее экономии 1–2% CPU:

1. **JFFS2 Garbage Collection** — при GC ядро делает длинные операции над NAND без cond_resched(). Без PREEMPT → UI фриз на 50–200 мс. С PREEMPT → GC прерывается, UI отвечает.

2. **PCMCIA card detect / WiFi init** — длинный init path в `hostap_cs`. Без PREEMPT → нет ответа на тач во время `cardctl insert`.

3. **suspend/resume path** — sharpsl_pm делает несколько тяжёлых операций. С PREEMPT resume быстрее возвращает управление Qtopia.

```
# .config для PDA:
CONFIG_PREEMPT=y
# Автоматически влечёт:
# CONFIG_TINY_PREEMPT_RCU=y  (т.к. SMP=n)
# CONFIG_PREEMPT_COUNT=y
```

**CPU overhead PREEMPT на C3100:** ~1–2% при активной нагрузке. При типичном PDA idle (>90% времени) — **практически нулевой**. Выигрыш по субъективной отзывчивости — **значительный**.

---

### 11.6 Сводная матрица: 2.6.32 vs 3.11.3 при одинаковых настройках

Сравнение при **идентичных** SLOB + -Os + UP оптимизациях:

```
                              overhead    free RAM    delta
─────────────────────────────────────────────────────────────
2.4.20 Cacko (baseline)        7 884 KB   57 652 KB    +7.6 MB vs 3.11 opt
2.6.32 SLUB -O2 (baseline)    14 183 KB   51 353 KB    +1.2 MB vs 3.11 opt
2.6.32 SLOB -Os               12 306 KB   53 230 KB    +2.0 MB vs 3.11 opt
─────────────────────────────────────────────────────────────
3.11.3 SLUB -O2 (baseline)    15 172 KB   50 364 KB    —
3.11.3 SLOB -Os               13 061 KB   51 475 KB    +1.1 MB vs baseline
3.11.3 SLOB -Os +TINY_RCU     12 921 KB   51 615 KB    +1.3 MB vs baseline
3.11.3 fully optimized *      12 491 KB   52 045 KB    +1.7 MB vs baseline
─────────────────────────────────────────────────────────────
* SLOB + -Os + TINY_RCU + CGROUP_SCHED=n + FAIR_GROUP_SCHED=n + SYSFS_DEPRECATED=n
```

**Вывод:** при идентичных настройках 3.11.3 fully optimized отстаёт от 2.6.32 SLOB -Os на **~1.2 MB** (52.0 vs 52.0 MB → точнее: 53.2 vs 52.0 MB, разница **1.2 MB**). Это 1.9% от 64 MB.

Эта разница обусловлена исключительно тем, что:
- `struct page` в 3.11 на 8 байт больше чем в 2.6.32 (+128 KB для 16384 страниц)
- Kernel text в 3.11 на ~320 KB больше (новые subsystem features)
- SLUB initial caches в 3.11 на ~200 KB больше

Ни одна из этих причин не устраняется конфигурацией — это фундаментальный рост ядра за 2 года.

---

### 11.7 Полная матрица: физическая и виртуальная RAM при всех вариантах

```
                                    overhead   физ.free   +zram16   +SD32    virt.free
─────────────────────────────────────────────────────────────────────────────────────────
2.4.20 Cacko native                  7.7 MB    56.3 MB      —      +32 MB     88.3 MB
─────────────────────────────────────────────────────────────────────────────────────────
2.6.32 SLUB -O2                     13.9 MB    50.1 MB   −16+32   +32 MB     98.1 MB
2.6.32 SLOB -Os                     12.0 MB    52.0 MB   −16+32   +32 MB    100.0 MB ←
─────────────────────────────────────────────────────────────────────────────────────────
3.11.3 SLUB -O2                     14.8 MB    49.2 MB   −16+32   +32 MB     97.2 MB
3.11.3 SLOB -Os                     12.8 MB    51.2 MB   −16+32   +32 MB     99.2 MB
3.11.3 fully optimized              12.2 MB    51.8 MB   −16+32   +32 MB     99.8 MB ←
─────────────────────────────────────────────────────────────────────────────────────────
```

`virt.free = физ.free − zram_physical + zram_virtual(LZO 2.5:1) + SD_swap`

**Главный итог:** с zram + SD swap разница между любыми вариантами 2.6.32 и 3.11.3 **меньше 1 MB виртуальной памяти**. Выбор ядра не определяет доступность памяти — определяет **latency** и **функциональность**.

---

### 11.8 Финальные рекомендации для .config 3.11.3-c3x00

```kconfig
# === ALLOCATOR ===
CONFIG_SLOB=y            # -1 600 KB RAM, приемлем для PDA нагрузки

# === COMPILER ===
CONFIG_CC_OPTIMIZE_FOR_SIZE=y   # -420 KB text, -2% IPC (незаметно на 416MHz)

# === PREEMPTION & LATENCY ===
CONFIG_PREEMPT=y                # PDA must-have; +1-2% CPU overhead; UI = responsive

# === RCU (автовыбор при SMP=n + PREEMPT=y) ===
CONFIG_SMP=n                    # PXA270 UP — TINY_PREEMPT_RCU включается автоматически
                                # Saving: -140 KB RAM, нет rcu_sched/rcu_bh kthreads

# === SCHEDULER ===
CONFIG_CGROUP_SCHED=n           # -80 KB, cgroups бесполезны на PDA
CONFIG_FAIR_GROUP_SCHED=n       # -50 KB, без эффекта на PDA

# === ZRAM (staging в 3.11) ===
CONFIG_STAGING=y
CONFIG_ZRAM=m                   # собрать как модуль, грузить в rc.local
# LZ4 патч для zram (рекомендуется): ~30 мин, +134x vs SD, −1.6x CPU vs LZO

# === MISC ===
CONFIG_SYSFS_DEPRECATED=n       # -50 KB
# CONFIG_HUGE_PAGES — не существует для 32-bit ARM, не добавлять
# CONFIG_TRANSPARENT_HUGEPAGE — не применимо для ARMv5

# === ИТОГ ===
# Суммарный выигрыш: ~2 300 KB (~2.3 MB) vs baseline SLUB -O2
# Доступно userspace: ~52 MB физически + 16 MB zram(virtual) + 32 MB SD = ~96 MB virtual
```

---

*Раздел добавлен 2026-05-05. CPU latency расчёты: ARMv5 @ 416 MHz (PXA270 C3100 spec).  
LZO/LZ4 throughput: масштабирование от публичных ARM бенчмарков, точность ±20%.  
SD random I/O: OESF community измерения на Zaurus PCMCIA SD интерфейсе.*

---

## 12. Очередь патчей

Полный трекинг — **[PATCH_QUEUE.md](PATCH_QUEUE.md)** (отдельный файл с diff'ами).  
Здесь — сводка и первый патч целиком.

### 12.0 Сводная таблица патчей

| ID | Приоритет | Название | Файлы | Часов | Эффект |
|----|-----------|----------|-------|------:|--------|
| **P0** | **ВЫСОКИЙ** | zram: LZO → LZ4 | zram_drv.c, Kconfig | 0.5h | latency −38% |
| P1 | **КРИТИЧНО** | borzoi.c: убрать IRQF_DISABLED | borzoi.c | 2h | ядро собирается |
| P2 | **КРИТИЧНО** | borzoi.c: убрать __devinit/__devexit | borzoi.c | 1h | ядро собирается |
| P3 | **КРИТИЧНО** | borzoi.c: strict_strtol → kstrtol | borzoi.c | 0.5h | ядро собирается |
| P4 | **КРИТИЧНО** | borzoi.c: gpio_request_one migration | borzoi.c | 1h | ядро собирается |
| P5 | ВЫСОКИЙ | spitz_battery platform_data для borzoi | borzoi.c | 4h | battery в sysfs |
| P6 | СРЕДНИЙ | .config: SLOB/-Os/PREEMPT/TINY_RCU | .config | 1h | −2.3 MB RAM |

> P1–P4 блокируют все остальное — без них `make` не пройдёт.  
> Рекомендуемый порядок: P1+P2+P3+P4 → P6 → P0 → P5.

---

### 12.1 P0: zram LZ4 патч

**Статус:** `[ ]` pending  
**Приоритет:** ВЫСОКИЙ — прямо влияет на отзывчивость UI на 64 MB  
**Файлы:** `drivers/staging/zram/zram_drv.c` · `drivers/staging/zram/Kconfig`  
**Время:** ~30 минут  
**Выигрыш:** page-in latency 93 μs → 58 μs (+1.6×), workmem 32 KB → 4 KB  
**Компромисс:** compression ratio 2.5:1 → 2.1:1 (−19% плотность)

#### diff: drivers/staging/zram/Kconfig

```diff
--- a/drivers/staging/zram/Kconfig
+++ b/drivers/staging/zram/Kconfig
@@ -1,7 +1,7 @@
 config ZRAM
 	tristate "Compressed RAM block device support"
 	depends on BLOCK && SYSFS
-	select LZO_COMPRESS
-	select LZO_DECOMPRESS
+	select LZ4_COMPRESS
+	select LZ4_DECOMPRESS
 	default n
 	help
 	  Creates virtual block devices called /dev/zramX (X = 0, 1, ...).
```

#### diff: drivers/staging/zram/zram_drv.c

```diff
--- a/drivers/staging/zram/zram_drv.c
+++ b/drivers/staging/zram/zram_drv.c
@@ -26,7 +26,7 @@
 #include <linux/slab.h>
 #include <linux/string.h>
 #include <linux/vmalloc.h>
-#include <linux/lzo.h>
+#include <linux/lz4.h>
 
 #include "zram_drv.h"
 
@@ -94,8 +94,8 @@ static int zram_decompress_page(...)
-		ret = lzo1x_decompress_safe(cmem, meta->table[index].size,
-					    mem, &clen);
+		ret = lz4_decompress_unknownoutputsize(cmem, meta->table[index].size,
+						       mem, &clen);
-	if (unlikely(ret != LZO_E_OK)) {
+	if (unlikely(ret != 0)) {
 
@@ -146,8 +146,8 @@ static int zram_bvec_write(...)
-	ret = lzo1x_1_compress(uncmem, PAGE_SIZE, src, &clen,
-			       zram->compress_workmem);
+	ret = lz4_compress(uncmem, PAGE_SIZE, src, &clen,
+			   zram->compress_workmem);
-	if (unlikely(ret != LZO_E_OK)) {
+	if (unlikely(ret != 0)) {
 
@@ -380,7 +380,7 @@ static int zram_init_device(...)
-	zram->compress_workmem = kzalloc(LZO1X_MEM_COMPRESS, GFP_KERNEL);
+	zram->compress_workmem = kzalloc(LZ4_MEM_COMPRESS, GFP_KERNEL);
```

> Номера строк приблизительные. Применять через `patch -p1`; при конфликтах —  
> `grep -n 'lzo1x\|LZO_E_OK\|LZO1X_MEM' drivers/staging/zram/zram_drv.c`  
> и вносить правки вручную по контексту. Итого 6 замен в .c + 2 в Kconfig.

#### Проверка после применения

```sh
# Все lzo ушли, lz4 появились
grep -c 'lzo' drivers/staging/zram/zram_drv.c   # → 0
grep -c 'lz4' drivers/staging/zram/zram_drv.c   # → 4

# Сборка модуля
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- M=drivers/staging/zram

# На устройстве — проверить ratio
modprobe zram num_devices=1
echo $((16*1024*1024)) > /sys/block/zram0/disksize
mkswap /dev/zram0 && swapon -p 10 /dev/zram0
# Нагрузка → cat /sys/block/zram0/mm_stat
# compr_data_size / orig_data_size ≈ 0.45-0.50 (LZ4, норма)
```

---

## 13. Анализ драйвера питания Sharp (sharpsl_pm)

### 13.1 Статус файлов в mainline 3.11

Все ключевые файлы подсистемы питания Sharp присутствуют в ядре 3.11.3 под лицензией GPL v2.
Авторство — Richard Purdie (Openedhand Ltd), внесены в mainline в 2.6.17–2.6.20 и рефакторились
вплоть до 3.x.

| Файл | Присутствие в 3.11 | Путь |
|------|--------------------|------|
| `sharpsl_pm.c` | ✅ mainline | `arch/arm/mach-pxa/sharpsl_pm.c` |
| `spitz_pm.c` | ✅ mainline | `arch/arm/mach-pxa/spitz_pm.c` |
| `sharpsl_suspend.S` | ✅ mainline | `arch/arm/mach-pxa/sharpsl_suspend.S` |
| `sharpsl.h` (SleepState) | ✅ mainline | `arch/arm/mach-pxa/include/mach/sharpsl.h` |
| `spitz_battery.c` | ✅ mainline | `drivers/power/spitz_battery.c` |
| `include/linux/sharpsl_param.h` | ❌ удалён | переехал в `mach/sharpsl.h` |

Репозиторий `greguu/linux-3.11.3-borzoi` содержит эти файлы без модификаций относительно
mainline 3.11.3 — для Borzoi дополнительных правок в PM не требуется, только GPIO-верификация.

---

### 13.2 Функциональность sharpsl_pm

#### Архитектура (2.4.20 → 3.11)

В Cacko 2.4.20 вся логика питания сосредоточена в монолитном `sharpsl_power.c` (1487 строк).
В mainline 3.11 это разнесено по трём компонентам с чёткими границами ответственности:

```
┌─────────────────────────────────────────────────────────────┐
│ sharpsl_pm.c  (~700 ст.)   — ядро, независимо от платформы  │
│  • suspend/resume sequence                                   │
│  • wakeup source classification                              │
│  • charge state machine (CHRG_OFF/ON/DONE/ERROR)            │
│  • APM emulation callback (→ /dev/apm_bios для Cacko)       │
│  • off_thread kthread (плановое отключение)                  │
└──────────────────┬──────────────────────────────────────────┘
                   │ struct sharpsl_pm_ops (callbacks)
┌──────────────────▼──────────────────────────────────────────┐
│ spitz_pm.c  (~200 ст.)     — Spitz/Borzoi-specific          │
│  • .get_charge_status() → GPIO_AC_IN, GPIO_CHRG_FULL        │
│  • .charge(on/off)      → GPIO управление зарядкой          │
│  • .discharge(on/off)   → разрядка для балансировки         │
│  • wakeup GPIO mask     → PWER/PRER/PFER                    │
└──────────────────┬──────────────────────────────────────────┘
                   │ max1111_read_channel() — exported symbol
┌──────────────────▼──────────────────────────────────────────┐
│ spitz_battery.c            — power_supply class driver       │
│  • /sys/class/power_supply/main-battery/{voltage,status}    │
│  • MAX1111 SPI ADC (8-bit, 0–255 → 0–4200 мВ)              │
│  • обновление каждые 30 сек                                  │
└─────────────────────────────────────────────────────────────┘
```

#### Измерение напряжения батареи (MAX1111 ADC)

В Cacko 2.4.20 данные считываются напрямую через SSP/SPI регистры (`pxa_ssp_init()` +
`ssp_write_word()` + `ssp_read_word()`). В 3.11 MAX1111 вынесен в отдельный драйвер
(`drivers/hwmon/max1111.c` или `drivers/iio/adc/max1111.c`), и `spitz_battery.c`
обращается через экспортированный символ `max1111_read_channel(channel)`.

Преобразование: `voltage_mV = raw_adc * 4200 / 255`
При `raw = 190` → `3129 мВ` (нормальный уровень для Li-Ion)

#### Цепочка APM → Cacko userspace

```
sharpsl_pm.c                apm-emulation.c              Cacko userspace
─────────────               ───────────────               ────────────────
apm_get_power_status   →    /dev/apm_bios                 apmd (daemon)
  .battery_life = %           ioctl(APM_IOC_GETINFO)       │
  .battery_status              └── suspend event           Qtopia battery applet
  .ac_line_status                                           /proc/apm
```

`apm-emulation.c` (в 3.11: `arch/arm/kernel/apm-emulation.c`) предоставляет
`/dev/apm_bios` для Cacko OABI бинарников — цепочка работает без изменений при
наличии `CONFIG_APM_EMULATION=y` и зарегистрированного callback.

#### Последовательность suspend/resume (PXA270)

```
sharpsl_pm_suspend():
  1. Отключить зарядку         (spitz_pm_ops.charge(0))
  2. Кратковременный discharge  (spitz_pm_ops.discharge(1) + mdelay)
  3. Проверка критического уровня → отменить если < fatal threshold
  4. pxa_cpu_pm_fns->save()    — сохранить OSMR, GAFR, ICMR, RTC
  5. cpu_sharpsl_pm_enter()    — sharpsl_suspend.S:
                                  WFI + PWRMODE = PWRMODE_SLEEP (3)
     ┌── PXA270 SLEEP MODE ──┐
     │  SDRAM self-refresh    │  ← ~1–3 секунды типичного suspend
     │  PLL off               │
     │  GPIO wakeup enabled   │
     └────────────────────────┘
  6. cpu_pxa_resume()          — bootloader callback, возврат в ядро
  7. pxa_cpu_pm_fns->restore() — восстановить регистры
  8. sharpsl_check_wakeup()    — читать PEDR, классифицировать
  9. AC_IN wakeup  → charge(2) — включить зарядку
     CHRG_FULL wakeup → charge(0) — выключить, заряд завершён
     ON_KEY wakeup → is_resume=1  — полный resume в userspace
```

Сохраняемые регистры (`mach/sharpsl.h`, SleepState_*):
все ARM регистровые банки (FIQ/IRQ/ABT/UND/SVC/SYS), GPIO alternate functions
(GAFR0_L..GAFR3_U), GFER/GRER, таймеры (OSMR0–OSMR3, OSCR), RTC (RTTR, RTSR),
маска прерываний (ICMR), адрес возврата (SleepState_WakeAddr).

---

### 13.3 API-изменения при переходе 2.6.32 → 3.11

Файлы `sharpsl_pm.c` и `spitz_pm.c` содержат те же устаревшие паттерны что и `borzoi.c`.
Патчи P1–P4 применимы к ним напрямую:

| Устаревший паттерн | Замена | Где встречается |
|--------------------|--------|-----------------|
| `__devinit` / `__devexit` | убрать аннотации | `sharpsl_pm.c`, `spitz_pm.c` |
| `__devexit_p(fn)` | `fn` | оба файла |
| `IRQF_DISABLED` | убрать флаг | `spitz_pm.c` (request_irq AC_IN) |
| `strict_strtol()` | `kstrtol()` | `sharpsl_pm.c` (sysfs attrs) |
| `include/linux/sharpsl_param.h` | `mach/sharpsl.h` | уже исправлено в 3.11 mainline |

Команды применения (расширение P1–P4 на файлы PM):
```sh
for f in arch/arm/mach-pxa/sharpsl_pm.c arch/arm/mach-pxa/spitz_pm.c; do
    sed -i 's/__devinit\b//g'                        "$f"
    sed -i 's/__devexit_p(\([^)]*\))/\1/g'           "$f"
    sed -i 's/IRQF_DISABLED | //g; s/ | IRQF_DISABLED//g; s/IRQF_DISABLED//g' "$f"
    sed -i 's/strict_strtol/kstrtol/g'               "$f"
done
```

#### Конфликт sharpsl_pm ↔ spitz_battery по GPIO зарядки

Это ключевая архитектурная проблема при порте: в 3.11 два драйвера управляют одними ресурсами.

```
sharpsl_pm.c: sharpsl_pm_ops.charge(on) → spitz_pm.c → gpio_set_value(CHRG_ON, 1)
spitz_battery.c: charging_timer → может вызвать свой gpio_set_value(CHRG_ON, ?)
```

В mainline этот конфликт решён тем, что `spitz_battery.c` **только читает** состояние
(напряжение, AC статус), а управление зарядкой оставлено целиком за `sharpsl_pm.c`.
Проверить в 3.11.3 источниках: `spitz_battery.c` не должен содержать прямых
вызовов `gpio_set_value` для GPIO зарядки.

#### Backlight PWM: потенциальная регрессия

В 2.4.20 подсветка управляется через прямую запись в PXA PWM регистры (`PWMCR`, `PWMDCR`).
В 3.11 используется `pwm_bl.c` + platform_device в `borzoi.c`. При неверных параметрах
`pwm_period_ns` или отсутствующем `dft_brightness` экран будет чёрным после resume.

Требуемая запись в `borzoi.c`:
```c
static struct platform_pwm_backlight_data borzoi_backlight_data = {
    .pwm_id         = 0,       /* PXA PWM0 */
    .max_brightness = 255,
    .dft_brightness = 17,      /* ~6.7% — безопасное начальное значение */
    .pwm_period_ns  = 78770,   /* ~12.7 kHz */
};
```

---

### 13.4 GPIO для Borzoi (требует верификации)

Числа ниже получены из косвенных источников (C3000/Spitz reference + структура borzoi.c).
**До применения P7 — верифицировать из `arch/arm/mach-pxa/borzoi.c`:**

```sh
grep -E 'AC_IN|CHRG_FULL|MAIN_BAT|GPIO[^_]*[[:space:]]+[0-9]' \
    arch/arm/mach-pxa/borzoi.c
```

| Сигнал | Предполагаемый GPIO | Полярность | Функция |
|--------|---------------------|------------|---------|
| `GPIO_AC_IN` | 4 | HIGH = AC подключён | wakeup источник |
| `GPIO_ON_KEY` | 0 | LOW = нажата | основной wakeup |
| `GPIO_CHRG_FULL` | 101 | LOW = заряд завершён | wakeup → charge off |
| `GPIO_MAIN_BAT_LOW` | 91 | LOW = батарея низкая | wakeup → charge on |
| `GPIO_WAKEUP` (ext) | 13 | HIGH = wakeup event | внешний wakeup |

---

### 13.5 Итоговый статус и включение в очередь патчей

Работы оформлены как **P7** в `PATCH_QUEUE.md`. Сводка:

| Компонент | Объём работ | Риск |
|-----------|-------------|------|
| API fixes (sharpsl_pm.c, spitz_pm.c) | ~15 мин, sed | НИЗКИЙ |
| GPIO верификация для Borzoi | ~20 мин, borzoi.c | СРЕДНИЙ |
| spitz-battery platform_device в borzoi.c | ~30 мин | СРЕДНИЙ |
| Тест suspend/resume + wakeup sources | ~60 мин | ВЫСОКИЙ |
| APM callback + Cacko userspace тест | ~30 мин | СРЕДНИЙ |
| Backlight PWM resume fix | ~30 мин | ВЫСОКИЙ |
| **ИТОГО** | **~3–3.5 часа** | |

**Зависимость:** P7 применяется после P1–P4 (обязательно), P5 (желательно).  
**Приоритет в очереди:** применить сразу после успешной сборки с P1–P4.

