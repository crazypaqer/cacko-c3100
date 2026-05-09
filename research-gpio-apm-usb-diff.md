# GPIO / APM / USB init: Cacko 2.4.20 ↔ Linux 2.6.32 ↔ Linux 3.11.3

Сравнение ключевых init-путей для SL-C3100 (Borzoi). Цель — понять, чего не хватает нашему 2.6.32, чтобы Mac видел USB device, заряд показывался на иконке, а APM возвращал корректные значения.

---

## TL;DR

| Подсистема | 2.4.20 (Cacko/Sharp) | 2.6.32 (наш) | 3.11.3 (mainline) |
|---|---|---|---|
| MFP / pin config | ручной `pxa_gpio_mode()` per pin (sharpsl_pm.c, machine.c) | `pxa2xx_mfp_config()` блочно через `spitz_pin_config[]` — но **KSAFE subset**, исключены LCD/CS/PCMCIA/UART | full `spitz_pin_config[]`, без kexec issues |
| USB UDC mode | `UP2OCR = HXOE \| DPPUE` + `CKEN \|= CKEN11_USB` + clear `PSSR_OTGPH` | `pxa_set_udc_info(&spitz_udc_info)` с `.gpio_pullup = SPITZ_GPIO_USB_DEVICE`; UP2OCR не трогаем (попытки писать вешали kernel) | то же `pxa_set_udc_info`, плюс отдельный `spitz_udc_init()` |
| USB host (OHCI) | в Cacko не активирован параллельно с UDC | `spitz_ohci_init` пишет `UP2OCR = HXS \| HXOE \| DPPDE \| DMPDE` (HOST) | то же, но через `spitz_uhc_init()` |
| USB gadget driver | `usbd-net` (MDLM) с Sharp own stack — `CONFIG_USBD_NET`, `CONFIG_USBD_NET_MDLM` | `g_ether` (=m), стандартный gadget framework | `g_ether` |
| Charge / AC detect | `sharpsl_pm_pxa_init()` явно конфигурирует AC/BATFULL/BATLOCK/FATAL pin modes | `sharpsl_pm` есть (=y), но GPIO115 etc. остаются в alt-mode после kexec → `sharpsl_pm` читает мусор, AC LED не загорается | mainline `spitz_pm.c` инициализирует GPIO правильно при cold boot |
| APM ioctl set | Sharp проприетарные коды (`APM_IOCGEVTSRC`, `APM_IOC_GET_AC_STATUS`, и пр.) — реализованы в `arch/arm/mach-pxa/apm.c` (Cacko tree) | `apm-emulation` generic, без Sharp-specific ioctl. **Шим patches 0009/0010** добавлены ради QPe (atd, qpe) | mainline тоже generic, шимы не нужны (QPe не запускается на mainline) |
| Sharp Param page | физика `0xa0000a00` (или `0xa00000a0`?), маппится QPe через `/dev/mem` | shim patch 0010 — zero-page mapped at `0xef080000` для QPe legacy access | n/a |
| Keymatrix / клавиатура | Sharp custom corgikbd | `KEYBOARD_CORGI=n` (!), используем generic gpio-keys + matrix-keypad → нет `/`, `?` в keymap | `spitz_mkp_init()` + `spitz-keypad` (явный матричный driver) |
| Touchscreen | Sharp `corgi_ts` (`/dev/ts`) | `TOUCHSCREEN_ADS7846=y`, generic input event device — `/dev/ts` не существует, QPe ругается | `ads7846` standard, через input subsystem |

---

## 1. Pin / GPIO init

### 2.4.20 (Cacko)

`arch/arm/mach-pxa/sharpsl_pm.c::sharpsl_pm_pxa_init()` (примерно, на основе кода greguu и оригинальных Sharp tree):

```c
/* Examples from sharpsl_pm.c style — pin per pin, with explicit alt mode */
pxa_gpio_mode(SHARPSL_GPIO_AC_IN     | GPIO_IN);
pxa_gpio_mode(SHARPSL_GPIO_BATFULL   | GPIO_IN);
pxa_gpio_mode(SHARPSL_GPIO_BATLOCK   | GPIO_IN);
pxa_gpio_mode(SHARPSL_GPIO_FATAL_BAT | GPIO_IN);
pxa_gpio_mode(GPIO_CHRG_ON           | GPIO_OUT);
pxa_gpio_mode(GPIO_CHRG_FULL_ON      | GPIO_OUT);
/* и т.д. — несколько десятков пинов */
```

Каждый pin задаётся индивидуально, в **момент инициализации соответствующей подсистемы** (PM, USB, audio, MMC). Никакого блочного `MFP table` нет — это PXA255 era.

**Почему важно:** при cold boot после reset все pins в дефолте, поэтому `sharpsl_pm` сам их выставляет. На kexec'ed 2.6.32 наоборот — kexecboot 3.10 уже что-то сконфигурил, и нам нужно либо доверять, либо аккуратно перенастраивать.

### 2.6.32 (наш)

`arch/arm/mach-pxa/spitz.c`:

```c
static unsigned long spitz_pin_config[] __initdata = {
    /* full table 100+ pins — disabled in KSAFE subset */
    ...
};

/* KSAFE subset (current state): только Чип-неутральные pins —
 * исключены MMC/PCMCIA/CS/UART/LCD bus, потому что kexecboot
 * с них ещё стримит данные на момент re-config */

static void __init common_init(void)
{
    pxa2xx_mfp_config(ARRAY_AND_SIZE(spitz_pin_config));
    /* PWER/PFER/PRER/PGSR0..2 удалены — ломали kexec */
    ...
    pxa_set_udc_info(&spitz_udc_info);
    ...
}
```

**Что отсутствует** (по сравнению с 2.6.21 и 2.4):
- Прямой `pxa_gpio_mode(GPIO115_AC_IN | GPIO_IN)` для AC detect
- Прямой alt-mode для BATFULL/BATLOCK/FATAL
- Init `CHRG_ON`/`CHRG_FULL_ON` GPIOs as outputs

`sharpsl_pm` driver сам по себе **есть** (=y), но он рассчитывает что pin modes уже корректные. На kexec'ed kernel — нет.

### 3.11.3 (mainline)

`arch/arm/mach-pxa/spitz.c::spitz_init()`:

```c
spitz_scoop_init();
spitz_mkp_init();
spitz_keys_init();
spitz_leds_init();
spitz_mmc_init();
spitz_pcmcia_init();
spitz_irda_init();
spitz_uhc_init();    /* <-- USB host */
spitz_udc_init();    /* <-- USB device — alone */
spitz_lcd_init();
spitz_nor_init();
spitz_nand_init();
spitz_i2c_init();
```

Каждый `*_init()` сам делает `pxa2xx_mfp_config()` для своего блока pins, затем регистрирует platform device. Никаких kexec-ограничений (mainline всегда грузится cold).

---

## 2. USB UDC (device mode)

### 2.4.20 path

```c
/* arch/arm/mach-pxa/spitz.c (Cacko 2.4) — initializing as USB device */
CKEN |= CKEN11_USB;                          /* clock gate UDC */
UP2OCR = UP2OCR_HXOE | UP2OCR_DPPUE;         /* P2: D+ pull-up enabled */
PSSR |= PSSR_OTGPH;                          /* clear OTG Power-Hold */
```

В драйвере `drivers/usb/device/pxa2x0_udc.c`:
- `gpio_pullup` через `SPITZ_GPIO_USB_DEVICE` (GPIO 35)
- gadget driver `usbd-net` exporting MDLM class (Mobile Device Link Manager) — Sharp custom

### 2.6.32 (наш)

```c
/* spitz.c — current */
static struct pxa2xx_udc_mach_info spitz_udc_info __initdata = {
    .gpio_pullup = SPITZ_GPIO_USB_DEVICE,
};
...
pxa_set_udc_info(&spitz_udc_info);
```

В драйвере `drivers/usb/gadget/pxa27x_udc.c::dplus_pullup()`:
- читает `udc->mach->gpio_pullup`, дёргает GPIO35
- НО: UP2OCR не трогает — рассчитывает что bootloader/MFP table уже настроил
- В итоге Mac не enumerate'ит — D+ pull-up GPIO toggle'ится, но physical layer (P2 transceiver) в состоянии после kexec'a — возможно HOST mode (DPPDE).

**Попытки фикса** (откатили):
- Прямая запись `UP2OCR = HXOE | DPPUE` в `common_init` — kernel hang
- Возможно нужно: configure UP2OCR **до** `pxa_set_udc_info`, и/или после `pxa_set_uart_info`, и/или с CKEN-gate handling

### 3.11.3 path

`spitz_udc_init()` идентичен — тот же `spitz_udc_info` с `.gpio_pullup = SPITZ_GPIO_USB_DEVICE`. Mainline тоже не пишет UP2OCR — но cold boot гарантирует дефолт регистра, который для PXA27x = device-friendly состояние (DPPUE off, HXS off — не HOST).

**Вывод:** наш 2.6.32 пишет UP2OCR корректно в драйвере udc *по запросу gadget*, но kexec'ed состояние bus заставляет регистр в HOST-like config от предыдущего ядра, и драйвер этот conflict не разрешает.

---

## 3. USB Host (OHCI)

### Cacko 2.4

OHCI часто disabled на C3100 в Cacko default config — UDC mode primary. `spitz_ohci_init` если вызывается — пишет `UP2OCR = HXS | HXOE | DPPDE | DMPDE` для HOST mode pull-DOWNs.

### 2.6.32 (наш)

Тот же `spitz_ohci_init` существует. `USB_OHCI_HCD=m`, не загружаем по умолчанию — потому что хотим device mode.

### 3.11.3

`spitz_uhc_init()` — отдельная функция, вызывает то же самое.

**Конфликт:** если ohci-pxa27x загружен (или его MFP кусок применён), он переписывает UP2OCR в HOST → UDC не работает. У нас сейчас не загружен, но kexecboot 3.10 мог. **Нужно проверить:** что именно kexecboot configures на момент handoff.

---

## 4. APM emulation

### Cacko 2.4

`arch/arm/mach-pxa/apm.c` (Sharp tree) — реализует **Sharp-specific** ioctl коды:

```c
#define APM_IOC_GET_AC_STATUS    _IOR('A', 0x01, int)
#define APM_IOC_GET_BATTERY_PCT  _IOR('A', 0x02, int)
#define APM_IOCGEVTSRC           _IOR('A', 0x03, int)
/* ... десяток sharp-only кодов */
```

QPe (atd, libqpe) ходит за этими ioctls в `/dev/apm_bios`, чтобы рисовать иконку батареи и AC.

### 2.6.32 (наш) — patch 0009/0010

`drivers/char/apm-emulation.c` — generic mainline driver, **не знает** Sharp ioctls. Patch 0009 добавляет shim handlers для `APM_IOC_*` так, чтобы возвращали `0`/non-error → atd и qpe не падают на ENOTTY/EINVAL.

Patch 0010 mapps zero-page at `0xef080000` (Sharp Param vaddr) — старый QPe `mmap(/dev/mem, 0xa0000a00)` находит non-fault address.

**Что не закрыто:** наши shim handlers возвращают 0/zeros — `атd` думает что батарея на 0%, AC unknown. Реальные значения нужно брать из `sharpsl_pm` sysfs/proc и подмешивать в shim.

### 3.11.3

Generic apm-emulation, никакой Sharp logic. QPe на mainline просто не запускается (libqte unavailable), так что моот.

---

## 5. Keymatrix / Touchscreen

### Cacko 2.4
- `corgikbd.c` — Sharp matrix keypad driver, в keymap есть `/`, `?`, hiragana toggle, function keys
- `corgi_ts.c` — Sharp touchscreen driver, exposes `/dev/ts` (legacy block-style read API)

### 2.6.32 (наш)
- `KEYBOARD_CORGI=n` (!) — **не включено**. Используем generic `gpio-keys` + `matrix-keypad`, keymap stub из console-keymaps. **Из-за этого нет `/`, `?` etc.** Workaround: `loadkeys borzoi.map.gz` после boot, кэш в `/etc/console-setup/cached.kmap.gz`
- `TOUCHSCREEN_ADS7846=y`, exposes `/dev/input/eventN`. **`/dev/ts` отсутствует**, QPe ругается `Cannot open /dev/ts`. Нужен либо `tslib` shim, либо kernel `evdev → /dev/ts` compat slab.

### 3.11.3
- `spitz_mkp_init()` + `pxa27x-keypad` driver — корректная матрица из коробки
- `ads7846` через input subsystem

---

## 6. Charge / AC detection — corollary

В 2.6.21 (которая работает на железе через тот же kexecboot) `sharpsl_pm` в init-time делает:

```c
/* sharpsl_pm.c::sharpsl_pm_pxa_init */
pxa_gpio_mode(sharpsl_pm.machinfo->gpio_acin    | GPIO_IN);
pxa_gpio_mode(sharpsl_pm.machinfo->gpio_batfull | GPIO_IN);
pxa_gpio_mode(sharpsl_pm.machinfo->gpio_batlock | GPIO_IN);
pxa_gpio_mode(sharpsl_pm.machinfo->gpio_fatal   | GPIO_IN);
pxa_gpio_mode(GPIO_CHRG_ON      | GPIO_OUT);
pxa_gpio_mode(GPIO_CHRG_FULL_ON | GPIO_OUT);
```

В 2.6.32 этот код **тоже есть** в `drivers/power/sharpsl_pm.c::sharpsl_pm_init()`, но:
1. GPIO115 (AC_IN на Borzoi) находится в одном GPDR3 регистре с активными LCD pins (96-127). Если пытаемся переписать — ломается рендер. (См. `2632-cacko-hw-working-state-2026-05-09.md`.)
2. KSAFE-MFP subset **исключает** эти pins, а `sharpsl_pm_init()` вызывается до того, как machine-specific MFP применился — но kexec'd alt-mode остаётся.

**Что делать:** локально в `spitzpm.c` (или machine spitz.c) после `pxa2xx_mfp_config(KSAFE_table)` сделать **точечный** `pxa_gpio_mode(GPIO115 | GPIO_IN)` без затрагивания соседних pins. Возможно через прямую RMW в GAFR3/GPDR3 с маской только нужного бита.

---

## 7. Что предпринять следующим шагом

### Приоритет 1 — USB device enumeration
- Подсмотреть в kexecboot 3.10 source: что он configures на UP2OCR на handoff
- Перед `pxa_set_udc_info()` сделать explicit reset:
  ```c
  UP2OCR = 0;  /* clear all pulls */
  PSSR = PSSR_OTGPH;  /* W1C OTG Power-Hold */
  CKEN |= (1 << 11);  /* gate UDC clock — для PXA27x: clk_pxa27x_udc */
  ```
  Если hang — попробовать вне `common_init`, в late_initcall

### Приоритет 2 — AC detect
- В spitzpm.c::spitz_pxa_pm_init() добавить:
  ```c
  pxa_gpio_mode(GPIO_CHRG_ON      | GPIO_OUT);
  pxa_gpio_mode(GPIO_CHRG_FULL_ON | GPIO_OUT);
  /* GPIO115 — точечно через GAFR rmw */
  ```

### Приоритет 3 — keymap fix
- Включить `CONFIG_KEYBOARD_CORGI=y` (или `_SPITZ`) и убрать generic gpio-keys для матричных пинов

### Приоритет 4 — QPe rendering
- Disable fbcon на tty1: `echo 0 > /sys/class/vtconsole/vtcon1/bind` (или CONFIG_FRAMEBUFFER_CONSOLE=n + rebuild)
- Альтернатива: запускать QPe из shell entry boot.cfg, без getty

---

## Файлы / источники

- `/home/parallels/linux-2.6.32/arch/arm/mach-pxa/spitz.c` — наш текущий
- `/home/parallels/linux-2.6.32/drivers/power/sharpsl_pm.c` — PM driver
- `/home/parallels/linux-2.6.32/drivers/usb/gadget/pxa27x_udc.c` — UDC driver (`dplus_pullup`)
- 3.11.3: `arch/arm/mach-pxa/spitz.c`, `spitz_pm.c`, `pxa27x_udc.c`
- Cacko 2.4: greguu github mirror — `arch/arm/mach-pxa/{spitz.c,sharpsl_pm.c,apm.c}`, `drivers/usb/device/pxa2x0_udc.c`

## Связанные memories

- `2632-mfp-config-kexec-regression.md`
- `2632-ksafe-mfp-cacko-boot-working.md`
- `2632-cacko-hw-working-state-2026-05-09.md`
- `sharpsl-save-param-disable.md`
- `sharp-ioctl-shim-2.6.32.md`
- `sharp-param-0010-2.6.32.md`
