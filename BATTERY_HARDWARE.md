# Sharp Zaurus SL-C3100 (Borzoi) — Battery & Power Hardware Analysis

> Источники: `cacko-1.23-kernel-2.4.20` (arch/arm/mach-pxa/sharpsl_battery.c,
> sharpsl_power.c, include/asm-arm/arch-pxa/corgi.h), mainline kernel 2.6.35+
> spitz_battery.c, PORT_ROADMAP.md, PATCH_QUEUE.md, Yocto sharpsl patch.
> Метод: статический анализ исходников + web. Пайки нет.

---

## 1. Батарейный разъём (EA-BL08)

Батарея Sharp EA-BL08 (используется в SL-C1000/C3000/C3100) имеет **4 контакта**:

| Контакт | Назначение | Примечание |
|---------|-----------|------------|
| B+      | Плюс ячейки | ~3.7 В номинал, 4.2 В заряд |
| B−      | Минус (GND) | Общий |
| T       | Термистор NTC | Подключён к делителю → MAX1111 CH2 |
| ID      | Идентификация аккумулятора | Вероятно резистор к GND (resistance-based ID) |

**Контакт T — NTC термистор, не 1-Wire.**

Доказательство из исходника: `SCP_ADC_TEMP_ON` (SCOOP GPIO PA19) при включении
подаёт питание на делитель с NTC, после чего программа читает MAX1111 channel 2 через
`Get_DAC_Value(BATT_THM)`. Никакой 1-Wire / DS2760 шины в коде не задействовано.

**DS2760/DS2761 — отсутствует.** Это пассивный Li-Ion аккумулятор без смарт-логики.

---

## 2. MAX1111 ADC — каналы и назначение

MAX1111 — 8-канальный 8-bit SPI ADC (Maxim). На Borzoi подключён к SSP1 PXA270.
CS: GPIO 20 (в коде `GPIO_MAX1111_CS`), SPI bus CS1 (`CS_MAX1111 = 1`).

### Используемые каналы (из mainline spitz_pm.c / spitz_battery.c):

| Канал | Имя константы       | Назначение                          | Диапазон |
|-------|--------------------|------------------------------------|----------|
| **2** | `MAX1111_BATT_TEMP` / `BATT_THM` | Температура батареи через NTC термистор | 0–255 (165 = ~25°C порог) |
| **4** | `MAX1111_BATT_VOLT` / `BATT_AD`  | Напряжение батареи                | 0–255 → 0–4200 мВ |
| **6** | `MAX1111_ACIN_VOLT`              | Детектирование AC адаптера        | 0 / ~255 |

### Как читается температура (важно):

Перед чтением CH2 обязательно включить термисторный делитель:
```c
set_scoop_gpio(SCP_ADC_TEMP_ON);    // SCOOP PA19 = HIGH → питание на делитель
mdelay(SHARPSL_CHECK_BATTERY_WAIT_TIME_TEMP * 10);  // ~10-50 мс стабилизация
batt = Get_DAC_Value(BATT_THM);     // MAX1111 CH2
reset_scoop_gpio(SCP_ADC_TEMP_ON);  // PA19 = LOW → выключить делитель
```

### Перед чтением напряжения (CH4):

Если идёт зарядка — нужно выключить зарядник перед ADC-замером напряжения:
```c
// из sharpsl_get_MainBattery():
if (is_ac_adaptor) {
    CHARGE_OFF();           // SCP_CHRG_ON = HIGH
    mdelay(SHARPSL_WAIT_DISCHARGE_ON * 10);  // 100 мс разряд паразитного тока
}
voltage = Get_DAC_Value(BATT_AD);  // CH4
```

### Неиспользуемые каналы:

| Канал | Состояние |
|-------|-----------|
| 0 | Не используется (возможно не разведён) |
| 1 | Не используется |
| 3 | Не используется |
| 5 | Не используется |
| 7 | Не используется |

**Для coulomb counting через шунт** потребовался бы свободный канал MAX1111 (CH0/CH1/CH3)
и аппаратный шунт — то есть пайка. Программно без пайки невозможно.

### Преобразование ADC → напряжение:

```
voltage_mV = raw_adc * 4200 / 255
raw = 190  →  3129 мВ  (нормальный уровень разряда)
raw = 212  →  3490 мВ  (100%, из таблицы порогов)
raw = 185  →  3047 мВ  (критически мало, fatal shutdown)
```

---

## 3. Зарядный контроллер

**Отдельный зарядный чип не идентифицирован.** Зарядка управляется дискретно
через SCOOP GPIO и внешние транзисторы:

| SCOOP GPIO | Бит          | Функция                                       |
|------------|-------------|-----------------------------------------------|
| PA12       | `SCP_JK_B`  | Ток зарядки: HIGH = высокий (off-charge mode), LOW = нормальный |
| PA13       | `SCP_CHRG_ON` | Включение зарядки: **активный LOW** (0 = заряд идёт, 1 = выключен) |
| PA18       | `SCP_JK_A`  | Принудительный разряд (балансировка)           |

**Логика из sharpsl_battery.c (Spitz/Borzoi ветка):**

```c
// CHARGE_ON:
if (sharpsl_off_charge) {       // off-charge режим (высокий ток)
    set_scoop_gpio(SCP_JK_B);   // JK_B = HIGH = высокий ток
} else {
    reset_scoop_gpio(SCP_JK_B); // JK_B = LOW = нормальный ток
}
reset_scoop_gpio(SCP_CHRG_ON);  // CHRG_ON = LOW → зарядка включена

// CHARGE_OFF:
reset_scoop_gpio(SCP_JK_B);     // ток = нормальный (безопасно)
set_scoop_gpio(SCP_CHRG_ON);    // CHRG_ON = HIGH → зарядка выключена
```

Признак завершения зарядки: **GPIO 101** (`GPIO_BORZOI_nCHRG_FULL`, активный LOW).
Это вход с выхода зарядного транзистора/компаратора.

**USB vs AC:** в Cacko 2.4.20 различие USB/AC по уровню напряжения на AC_IN GPIO.
Переключение тока — через JK_B. Fast charge поддерживается через `off_charge` флаг
(JK_B = HIGH = высокий ток), но нет программного выбора по типу подключения
(USB 500 мА / AC 1А) — это задаётся хардварно профилем адаптера.

---

## 4. Что реально можно сделать программно (без пайки)

### Доступно:

| Параметр | Источник | Точность |
|----------|----------|---------|
| Напряжение батареи | `/sys/class/power_supply/main-battery/voltage_now` (MAX1111 CH4) | ±50 мВ (8-bit ADC) |
| Температура NTC | MAX1111 CH2 (требует ядро с правильным SCOOP init) | ±5°C |
| AC подключён | `/sys/class/power_supply/sharpsl-ac/online` | булево |
| Зарядка завершена | GPIO 101 (CHRG_FULL) | булево |
| % заряда (OCV lookup) | Таблица sharpsl (voltage → %) | ±10% |

### OCV таблица из Cacko (spitz, 8-bit ADC):

```
ADC raw | Напряжение | % заряда
 212    |  3490 мВ   | 100%
 211    |  3474 мВ   |  95%
 209    |  3441 мВ   |  90%
 207    |  3408 мВ   |  85%
 205    |  3374 мВ   |  80%
 203    |  3341 мВ   |  75%
 200    |  3290 мВ   |  68%
 195    |  3206 мВ   |  55%
 190    |  3129 мВ   |  38%
 187    |  3076 мВ   |  fatal (3.56 В с AC)
 185    |  3043 мВ   |  fatal (3.51 В без AC)
```

### Недоступно без пайки:

- Кулон-счётчик (нет шунта / нет DS2760)
- Ток заряда/разряда в реальном времени
- Оставшаяся ёмкость в мА·ч

### Программный кулон-счёт (приближение):

Единственный вариант — интегрировать `dV/dt * C_nominal` по времени.
Точность ±30% из-за нелинейности Li-Ion, но лучше чем ничего:

```python
# Псевдокод
import time, subprocess

def read_voltage_mv():
    return int(open('/sys/class/power_supply/main-battery/voltage_now').read()) // 1000

C_NOMINAL_MAH = 1700  # EA-BL08 номинальная ёмкость
prev_v, prev_t = read_voltage_mv(), time.time()
charge_mah = 0

while True:
    time.sleep(60)
    v = read_voltage_mv()
    t = time.time()
    dv = v - prev_v
    dt_h = (t - prev_t) / 3600
    # Грубое приближение: dQ ≈ C * dV / V_range
    dq = C_NOMINAL_MAH * dv / (4200 - 3000)
    charge_mah += dq
    prev_v, prev_t = v, t
```

---

## 5. SCOOP / Power Button

### Что такое SCOOP

SCOOP (Sharp COmpanion Chip) — фирменный ASIC, сидит на шине памяти PXA270 (CS5).

**Адрес:** `0x10800040`  
**Регистры:**

| Регистр | Offset | Назначение |
|---------|--------|-----------|
| `SCP_MCR`  | 0x00 | Mode Control — включая аппаратный poweroff |
| `SCP_CDR`  | 0x04 | Clock Divider |
| `SCP_CPR`  | 0x0C | Clock Prescaler |
| `SCP_CCR`  | 0x10 | Clock Control |
| `SCP_IRM`  | 0x14 | Interrupt Routing |
| `SCP_IMR`  | 0x18 | Interrupt Mask |
| `SCP_ISR`  | 0x1C | Interrupt Status |
| `SCP_GPCR` | 0x20 | GPIO Direction (1 = output) |
| `SCP_GPWR` | 0x24 | GPIO Output Level |
| `SCP_GPRR` | 0x28 | GPIO Read (input) |

### SCOOP GPIO карта (Spitz / Borzoi)

| Бит GPCR/GPWR | Имя            | Направление | Назначение |
|--------------|----------------|-------------|-----------|
| PA11 (bit 1) | `SCP_LED_GREEN`   | OUTPUT | Зелёный LED (заряд) |
| PA12 (bit 2) | `SCP_JK_B`        | OUTPUT | Ток зарядки (H=высокий) |
| PA13 (bit 3) | `SCP_CHRG_ON`     | OUTPUT | Зарядка (активный LOW) |
| PA14 (bit 4) | `SCP_MUTE_L`      | OUTPUT | Mute L канал |
| PA15 (bit 5) | `SCP_MUTE_R`      | OUTPUT | Mute R канал |
| PA16 (bit 6) | `SCP_CF_POWER`    | OUTPUT | Питание CF слота |
| PA17 (bit 7) | `SCP_LED_ORANGE`  | OUTPUT | Оранжевый LED |
| PA18 (bit 8) | `SCP_JK_A`        | OUTPUT | Разряд (балансировка) |
| PA19 (bit 9) | `SCP_ADC_TEMP_ON` | OUTPUT | Питание термистора NTC |

```c
SCP_IO_DIR = LED_GREEN | JK_B | CHRG_ON | MUTE_L | MUTE_R |
             LED_ORANGE | CF_POWER | JK_A | ADC_TEMP_ON
SCP_IO_OUT = CHRG_ON | MUTE_L | MUTE_R   // начальное: заряд OFF, muteы ON
```

### Кнопка питания и hard poweroff

**Кнопка питания:** GPIO 0 (`GPIO_ON_KEY`) — вход PXA270, активный LOW.
SCOOP напрямую кнопку питания **не обрабатывает**.

**Аппаратный poweroff** идёт через SCOOP следующим образом:

```c
/* sharpsl_power.c — sharpsl_corgi_fataloff() (прямой аналог для Borzoi): */
SCP_MCR  = 0x0140;   // сброс SCOOP
SCP_MCR  = 0x0100;   // нормальный режим
SCP_CDR  = 0x0000;
SCP_CPR  = 0x0000;
SCP_CCR  = 0x0000;
SCP_IMR  = 0x0000;
SCP_IRM  = 0x00FF;
SCP_ISR  = 0x0000;
SCP_IRM  = 0x0000;
SCP_GPCR = SCP_IO_DIR;
SCP_GPWR = 0x0000;   // ← все GPIO LOW → снимается питание с периферии → poweroff
```

Цепочка: `machine_power_off()` → `sharpsl_fataloff()` → обнуляет SCP_GPWR →
аппаратные цепи питания теряют управляющий сигнал → система отключается.

### Проблема с greguu 3.11 ядром

**Симптом:** длинное удержание кнопки питания не даёт жёсткого выключения.

**Причина:** если `borzoi_scoop_device` не зарегистрирован в `borzoi.c` (или
зарегистрирован с неверным адресом/битами), то `scoop_probe()` не выполняется,
и SCOOP остаётся непроинициализированным. В этом случае:

1. `write_scoop_reg()` обращается к невалидному MMIO → silent failure или Oops
2. `machine_power_off` → `sharpsl_fataloff()` → SCP_GPWR не меняется
3. Аппаратная цепь poweroff не срабатывает
4. Кнопка питания (GPIO 0) генерирует обычный interrupt → только soft shutdown

**Проверка состояния в greguu 3.11:**

```sh
# На устройстве:
dmesg | grep -i scoop        # должно быть "sharp-scoop: ... registered"
ls /sys/bus/platform/devices/ | grep scoop   # должен быть sharp-scoop.0
cat /proc/interrupts           # проверить что GPIO 0 зарегистрирован

# В исходниках:
grep 'sharp-scoop\|scoop_config\|borzoi_scoop' arch/arm/mach-pxa/borzoi.c
grep -n 'borzoi_devices\[\]' arch/arm/mach-pxa/borzoi.c
# SCOOP device должен быть ПЕРВЫМ в массиве (до sharpsl_pm)
```

**Дополнительная проблема:** конфликт GPIO_ON_KEY между `gpio-keys` и PM driver.

```sh
grep -E 'KEY_POWER|GPIO_ON_KEY|gpio_keys' arch/arm/mach-pxa/borzoi.c
```

Если `gpio-keys` занимает GPIO 0 для генерации `KEY_POWER` в input subsystem —
при этом `sharpsl_pm` пытается сам обрабатывать тот же GPIO → double-request → fail.
Решение: убрать GPIO 0 из `gpio_keys`, оставить только в `sharpsl_pm`.

### SCOOP init sequence для 3.11 (минимально необходимое в borzoi.c)

```c
/* Добавить в arch/arm/mach-pxa/borzoi.c: */

#define BORZOI_SCOOP_IO_DIR  (SCOOP_LED_GREEN | SCOOP_JK_B | SCOOP_CHRG_ON | \
                               SCOOP_MUTE_L | SCOOP_MUTE_R | SCOOP_LED_ORANGE | \
                               SCOOP_CF_POWER | SCOOP_JK_A | SCOOP_ADC_TEMP_ON)
#define BORZOI_SCOOP_IO_OUT  (SCOOP_CHRG_ON | SCOOP_MUTE_L | SCOOP_MUTE_R)

static struct scoop_config borzoi_scoop_setup = {
    .io_dir = BORZOI_SCOOP_IO_DIR,
    .io_out = BORZOI_SCOOP_IO_OUT,
};

static struct resource borzoi_scoop_resources[] = {
    [0] = DEFINE_RES_MEM(0x10800040, SZ_4K),
};

static struct platform_device borzoi_scoop_device = {
    .name          = "sharp-scoop",
    .id            = 0,
    .dev.platform_data = &borzoi_scoop_setup,
    .num_resources = ARRAY_SIZE(borzoi_scoop_resources),
    .resource      = borzoi_scoop_resources,
};

/* В массиве borzoi_devices[] — SCOOP ПЕРВЫМ (до sharpsl_pm): */
static struct platform_device *borzoi_devices[] __initdata = {
    &borzoi_scoop_device,   /* ← первым */
    /* ... остальные ... */
};
```

### Suspend/resume SCOOP (из Cacko 2.4.20 — нужно воспроизвести в spitz_pm.c)

```c
static u16 scoop_gpwr_saved;

static void borzoi_pm_suspend(void) {
    scoop_gpwr_saved = read_scoop_reg(&borzoi_scoop_device.dev, SCOOP_GPWR);
    write_scoop_reg(&borzoi_scoop_device.dev, SCOOP_GPWR, 0x0000);
    // все GPIO LOW → минимум тока в suspend
}

static void borzoi_pm_resume(void) {
    write_scoop_reg(&borzoi_scoop_device.dev, SCOOP_GPWR, scoop_gpwr_saved);
}
```

### Вывод: почему длинный удержание питания не работает

```
Длинное удержание кнопки питания (>5 сек):

Аппаратная цепь:
  ON_KEY (GPIO 0) → PXA270 GPIO → IRQ → sharpsl_pm → machine_power_off()
                                                           ↓
                                               sharpsl_fataloff()
                                                           ↓
                                       write SCOOP: SCP_GPWR = 0
                                                           ↓
                             [если SCOOP не инициализирован → SILENT FAIL]
                                                           ↓
                                       питание НЕ снимается → зависание

Программная цепь (если SCOOP работает):
  long_press → orderly_poweroff(force=1) → shutdown syscall → init → poweroff
```

Если SCOOP не инициализирован — `machine_power_off` не работает. Система либо зависает,
либо пытается сделать soft-shutdown (который может застрять на умирающем userspace).

---

## Итого: список возможного без пайки

| Задача | Возможно? | Как |
|--------|-----------|-----|
| Читать напряжение батареи | ✅ | `/sys/class/power_supply/main-battery/voltage_now` |
| Читать температуру (NTC) | ✅ | MAX1111 CH2 через `spitz_battery` (нужен правильный SCOOP init) |
| Детектировать AC | ✅ | GPIO_AC_IN / `/sys/class/power_supply/sharpsl-ac/online` |
| Детектировать окончание зарядки | ✅ | GPIO 101 (nCHRG_FULL) |
| % заряда по OCV таблице | ✅ | Таблица из sharpsl_battery.c (точность ±10%) |
| Coulomb counting | ⚠️ | Только приближённый через dV/dt (точность ±30%) |
| Реальный ток заряда/разряда | ❌ | Требует шунт + свободный ADC канал (пайка) |
| Ёмкость в мА·ч | ❌ | Требует кулон-счётчик (DS2760 или шунт + ADC) |
| Hard poweroff программно | ✅ | Если SCOOP инициализирован в borzoi.c |
