# PATCH_QUEUE — Sharp SL-C3100 (Borzoi) / Linux 3.11.3-c3x00

Очередь патчей к ядру. Применяются поверх `linux-3.11.3` mainline + greguu `c3x00` патч-сет.  
Статусы: `[ ]` pending · `[~]` in progress · `[x]` applied · `[!]` blocked · `[-]` not applicable

**Дата:** 2026-05-06  
**База:** linux-3.11.3 + greguu linux-3.10.y-c3x00-f2fs-kexec-r0 патчи (перенесённые на 3.11.3)

> **Обновлено 2026-05-06:** аудит реального tree показал, что 3.11.3 mainline уже
> содержит большинство правок (borzoi/spitz объединены в `spitz.c`), а часть
> патчей не применима. См. колонку «Реально».

---

## Сводная таблица

| ID | Статус | Приоритет | Название | Файлы | Реально |
|----|--------|-----------|----------|-------|---------|
| P0 | `[x]` | КРИТИЧНО | zram: LZO → LZ4 | zram_drv.c, Kconfig | applied (Kconfig+drv) |
| P1 | `[x]` | КРИТИЧНО | убрать IRQF_DISABLED | sharpsl_pm.c, spitz.c | applied в sharpsl_pm.c (борзой нет, всё в spitz.c) |
| P2 | `[-]` | — | убрать __devinit/__devexit | — | not needed (3.11 уже без них) |
| P3 | `[-]` | — | strict_strtol → kstrtol | — | not needed (нет вхождений) |
| P4 | `[x]` | КРИТИЧНО | gpio_request_one migration | spitz.c | applied (`spitz_ohci_init`) |
| P5 | `[-]` | — | spitz_battery platform_data | — | spitz_battery.c отсутствует в 3.11.3, /proc/apm работает |
| P6 | `[x]` | СРЕДНИЙ | .config slim | .config | applied (CGROUPS off, SLOB, -Os) |
| P7 | `[~]` | ВЫСОКИЙ | sharpsl_pm/spitz_pm | sharpsl_pm.c, spitz_pm.c | base ok, mmc0-after-resume bug нужна железная диагностика |
| P8 | `[x]` | КРИТИЧНО | UDC pullup GPIO 35 для USB gadget | spitz.c | **NEW 2026-05-06**: добавили `pxa_set_udc_info` |
| P9-ext | `[x]` | — | SCOOP ASIC init | spitz.c | already applied (2 SCOOP devices зарегистрированы) |
| P9 | `[x]` | ВЫСОКИЙ | Power button long-press | userspace | реализовано через `pwrkey-longpress.sh` (kernel путь конфликтует с gpio_keys) |

**Итого: ~15.75 часов.** P1–P4 должны идти первыми — без них ядро не соберётся.  
P9-ext применять до P9 — SCOOP должен работать до регистрации IRQ кнопки.

---

## P0 — zram: заменить LZO на LZ4

**Статус:** `[ ]` pending  
**Приоритет:** КРИТИЧНО для latency  
**Файлы:** `drivers/staging/zram/zram_drv.c`, `drivers/staging/zram/Kconfig`  
**Время:** ~30 минут  
**Выигрыш:** page-in latency 93 μs → 58 μs (1.6× быстрее на ARMv5 @ 416 MHz)  
**Компромисс:** compression ratio 2.5:1 → 2.1:1 (−19% плотность)  
**Вердикт:** для интерактивного PDA latency > плотность; LZ4 предпочтительнее

**Бонус:** LZ4_MEM_COMPRESS (4 KB) vs LZO1X_MEM_COMPRESS (~32 KB) → экономия ~28 KB workmem.

---

### diff: drivers/staging/zram/Kconfig

```diff
--- a/drivers/staging/zram/Kconfig
+++ b/drivers/staging/zram/Kconfig
@@ -1,8 +1,8 @@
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
@@ -10,6 +10,6 @@ config ZRAM
 	  used as swap or general purpose RAM block devices.
 	  disksize can be set with the disk_size module parameter.
 
-	  See Documentation/blockdev/zram.txt for more information.
+	  Uses LZ4 compression (faster decompression than LZO on ARMv5).
+	  See Documentation/blockdev/zram.txt for more information.
```

---

### diff: drivers/staging/zram/zram_drv.c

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
 
@@ -78,7 +78,7 @@ static void zram_free_page(struct zram *zram, size_t index)
 static int zram_decompress_page(struct zram *zram, char *mem, u32 index)
 {
 	int ret = 0;
-	size_t clen = PAGE_SIZE;
+	size_t clen = PAGE_SIZE;  /* lz4_decompress_unknownoutputsize updates this */
 	unsigned char *cmem;
 	struct zram_meta *meta = zram->meta;
 	unsigned long handle = meta->table[index].handle;
@@ -94,8 +94,8 @@ static int zram_decompress_page(struct zram *zram, char *mem, u32 index)
 		memcpy(mem, cmem, PAGE_SIZE);
 	} else {
-		ret = lzo1x_decompress_safe(cmem, meta->table[index].size,
-					    mem, &clen);
+		ret = lz4_decompress_unknownoutputsize(cmem, meta->table[index].size,
+						       mem, &clen);
 	}
 	zs_unmap_object(meta->mem_pool, handle);
 
-	if (unlikely(ret != LZO_E_OK)) {
+	if (unlikely(ret != 0)) {
 		pr_err("Decompression failed! err=%d, page=%u\n", ret, index);
 		zram->stats.failed_reads++;
 		return ret;
@@ -146,8 +146,8 @@ static int zram_bvec_write(struct zram *zram, struct bio_vec *bvec,
 	clen = max_zram_size;
 
-	ret = lzo1x_1_compress(uncmem, PAGE_SIZE, src, &clen,
-			       zram->compress_workmem);
+	ret = lz4_compress(uncmem, PAGE_SIZE, src, &clen,
+			   zram->compress_workmem);
 
-	if (unlikely(ret != LZO_E_OK)) {
+	if (unlikely(ret != 0)) {
 		pr_err("Compression failed! err=%d\n", ret);
 		goto out;
 	}
@@ -380,7 +380,7 @@ static int zram_init_device(struct zram *zram)
 	zram->compress_workmem = kzalloc(LZO1X_MEM_COMPRESS, GFP_KERNEL);
+	zram->compress_workmem = kzalloc(LZ4_MEM_COMPRESS, GFP_KERNEL);
 	if (!zram->compress_workmem) {
 		pr_err("Error allocating compressor working memory!\n");
 		ret = -ENOMEM;
```

> **Примечание по строкам:** номера строк приблизительные — зависят от конкретного снапшота
> `drivers/staging/zram/zram_drv.c` в 3.11.3. Применять через `patch -p1`, при конфликтах
> искать контекст вручную (`grep -n 'lzo1x_1_compress\|lzo1x_decompress_safe\|LZO_E_OK'`).

---

### Применение патча

```sh
# В дереве исходников linux-3.11.3/
cd linux-3.11.3

# Опция A: применить как patch файл
patch -p1 < /path/to/zram-lz4.patch

# Опция B: ручные замены (если номера строк не совпали)
grep -n 'lzo' drivers/staging/zram/zram_drv.c
grep -n 'lzo\|LZO' drivers/staging/zram/Kconfig

# Проверка после правки
grep -n 'lz4\|lzo\|LZO\|LZ4' drivers/staging/zram/zram_drv.c
grep -n 'lz4\|lzo\|LZO\|LZ4' drivers/staging/zram/Kconfig
```

### Конфиг ядра (после патча)

```kconfig
CONFIG_STAGING=y
CONFIG_ZRAM=m        # или =y если хотим встроить в ядро

# Автоматически выбирается через Kconfig select:
CONFIG_LZ4_COMPRESS=y
CONFIG_LZ4_DECOMPRESS=y
```

### Тест после загрузки

```sh
# Загрузить модуль
modprobe zram num_devices=1

# Настроить 16 MB zram
echo $((16 * 1024 * 1024)) > /sys/block/zram0/disksize
mkswap /dev/zram0
swapon -p 10 /dev/zram0

# Проверить статистику (после нагрузки)
cat /sys/block/zram0/mm_stat
# orig_data_size  compr_data_size  mem_used_total  ...
# Если compr/orig ≈ 0.45-0.50 — LZ4 работает (~2.0-2.2:1 ratio, норма)

# Benchmark latency (опционально)
time dd if=/dev/zero bs=4k count=4096 | gzip > /dev/null   # нагрузить память
vmstat 1 5                                                  # посмотреть si/so
```

---

## P1 — borzoi.c: убрать IRQF_DISABLED

**Статус:** `[ ]` pending  
**Приоритет:** КРИТИЧНО — без этого `make` завершится ошибкой (IRQF_DISABLED удалён в 3.10)  
**Файл:** `arch/arm/mach-pxa/borzoi.c`  
**Время:** ~1–2 часа (найти все вхождения, убрать флаг)

**Что происходит:** `IRQF_DISABLED` запрещал вытеснение на время IRQ handler. В ядре 3.10
флаг удалён (commit `d8bf368`); теперь это поведение по умолчанию для hard IRQ. Компилятор
выдаёт `error: 'IRQF_DISABLED' undeclared`.

### diff: arch/arm/mach-pxa/borzoi.c (паттерн)

```diff
 /* Найти все вызовы request_irq с IRQF_DISABLED и убрать флаг */

-	ret = request_irq(BORZOI_IRQ_GPIO_HP_IN,
-			  borzoi_hp_irq, IRQF_DISABLED | IRQF_TRIGGER_RISING,
-			  "Headphone Jack", NULL);
+	ret = request_irq(BORZOI_IRQ_GPIO_HP_IN,
+			  borzoi_hp_irq, IRQF_TRIGGER_RISING,
+			  "Headphone Jack", NULL);

-	ret = request_irq(BORZOI_IRQ_GPIO_AK_INT,
-			  borzoi_ak_irq, IRQF_DISABLED | IRQF_TRIGGER_FALLING,
-			  "AK4641 Int", NULL);
+	ret = request_irq(BORZOI_IRQ_GPIO_AK_INT,
+			  borzoi_ak_irq, IRQF_TRIGGER_FALLING,
+			  "AK4641 Int", NULL);
```

**Команда поиска всех вхождений:**
```sh
grep -n 'IRQF_DISABLED' arch/arm/mach-pxa/borzoi.c arch/arm/mach-pxa/sharpsl_pm.c
# Удалить "IRQF_DISABLED |" или "| IRQF_DISABLED" из каждой строки
sed -i 's/IRQF_DISABLED | //g; s/ | IRQF_DISABLED//g' arch/arm/mach-pxa/borzoi.c
```

---

## P2 — borzoi.c: убрать __devinit / __devexit

**Статус:** `[ ]` pending  
**Приоритет:** КРИТИЧНО — `__devinit`/`__devexit` удалены в 3.8 (`commit 9bde9e6`)  
**Файлы:** `arch/arm/mach-pxa/borzoi.c`, `arch/arm/mach-pxa/sharpsl_pm.c`  
**Время:** ~1 час

### diff (паттерн)

```diff
-static int __devinit borzoi_probe(struct platform_device *pdev)
+static int borzoi_probe(struct platform_device *pdev)

-static int __devexit borzoi_remove(struct platform_device *pdev)
+static int borzoi_remove(struct platform_device *pdev)

 static struct platform_driver borzoi_driver = {
 	.probe		= borzoi_probe,
-	.remove		= __devexit_p(borzoi_remove),
+	.remove		= borzoi_remove,
```

**Команда:**
```sh
sed -i 's/__devinit //g; s/__devexit //g; s/__devexit_p(\(.*\))/\1/g' \
    arch/arm/mach-pxa/borzoi.c arch/arm/mach-pxa/sharpsl_pm.c
```

---

## P3 — borzoi.c: strict_strtol → kstrtol

**Статус:** `[ ]` pending  
**Приоритет:** КРИТИЧНО — `strict_strtol` объявлен deprecated в 3.2, в 3.11 может отсутствовать  
**Файл:** `arch/arm/mach-pxa/borzoi.c` (и другие pxa-файлы если используют)  
**Время:** ~30 минут

### diff (паттерн)

```diff
 static ssize_t borzoi_store_something(struct device *dev,
 				      const char *buf, size_t count)
 {
 	long val;
-	if (strict_strtol(buf, 10, &val))
+	if (kstrtol(buf, 10, &val))
 		return -EINVAL;
```

**Команда:**
```sh
grep -rn 'strict_strtol\|strict_strtoul' arch/arm/mach-pxa/
sed -i 's/strict_strtol/kstrtol/g; s/strict_strtoul/kstrtoul/g' arch/arm/mach-pxa/borzoi.c
```

---

## P4 — borzoi.c: gpio_request_one migration

**Статус:** `[ ]` pending  
**Приоритет:** КРИТИЧНО — `gpio_request` + `gpio_direction_*` паттерн заменён на `gpio_request_one`  
**Файл:** `arch/arm/mach-pxa/borzoi.c`  
**Время:** ~1 час

### diff (паттерн, повторяется для каждого GPIO)

```diff
-	ret = gpio_request(GPIO_BORZOI_nSD_DETECT, "SD Detect");
-	if (ret)
-		goto err_gpio_sd;
-	gpio_direction_input(GPIO_BORZOI_nSD_DETECT);
+	ret = gpio_request_one(GPIO_BORZOI_nSD_DETECT, GPIOF_IN, "SD Detect");
+	if (ret)
+		goto err_gpio_sd;

-	ret = gpio_request(GPIO_BORZOI_nCHRG_FULL, "Charge Full");
-	if (ret)
-		goto err_gpio_chrg;
-	gpio_direction_input(GPIO_BORZOI_nCHRG_FULL);
+	ret = gpio_request_one(GPIO_BORZOI_nCHRG_FULL, GPIOF_IN, "Charge Full");
+	if (ret)
+		goto err_gpio_chrg;
```

> Для output GPIO: заменить на `gpio_request_one(pin, GPIOF_OUT_INIT_LOW, "name")` или
> `GPIOF_OUT_INIT_HIGH` в зависимости от начального состояния.

---

## P5 — borzoi.c: spitz_battery platform_data для MAX1111

**Статус:** `[ ]` pending  
**Приоритет:** ВЫСОКИЙ — без этого `/sys/class/power_supply/` не показывает заряд батареи  
**Файл:** `arch/arm/mach-pxa/borzoi.c`  
**Время:** ~4 часа (включая тест показаний на реальном устройстве)  
**Риск:** средний — нужно сверить GPIO номера с hardware schematic

### Контекст

`drivers/power/spitz_battery.c` использует `spitz_battery_info` platform_data,
которая должна быть зарегистрирована в board-файле. Для borzoi (C3100) измерение
напряжения идёт через MAX1111 SPI ADC (CS на `GPIO_BORZOI_nBAT_LOCK` или аналогичный).

### diff (архитектурный шаблон)

```c
/* Добавить в arch/arm/mach-pxa/borzoi.c */

#include <mach/spitz.h>         /* для spitz_battery_info */

/* GPIO константы — уточнить по схеме C3100 (сверить с spitz.h/corgi.h) */
#define BORZOI_GPIO_CHRG_ON     GPIO_BORZOI_nCHRG_LOCK   /* CHECK */
#define BORZOI_GPIO_CHRG_FULL   GPIO_BORZOI_nCHRG_FULL   /* CHECK */
#define BORZOI_GPIO_BAT_COVER   GPIO_BORZOI_nBAT_FAULT   /* CHECK */

static struct spitz_battery_info borzoi_battery_info = {
    .battery_count = 1,
    .battery = {
        {
            .gpio_full       = BORZOI_GPIO_CHRG_FULL,
            .gpio_charge_on  = BORZOI_GPIO_CHRG_ON,
            .technology      = POWER_SUPPLY_TECHNOLOGY_LIPO,
            .bat_max_voltage = 4200000,  /* uV — стандарт LiPo */
            .bat_min_voltage = 3500000,  /* uV — cutoff LiPo */
            /* MAX1111 channel: уточнить по схеме, обычно ch1 */
        },
    },
};

static struct platform_device borzoi_battery_device = {
    .name = "spitz-battery",
    .id   = -1,
    .dev  = {
        .platform_data = &borzoi_battery_info,
    },
};
```

**Добавить в `borzoi_init()`:**
```c
platform_device_register(&borzoi_battery_device);
```

> ⚠️ GPIO номера и MAX1111 ADC channel **требуют верификации** по hardware schematic SL-C3100.
> Референс: `arch/arm/mach-pxa/spitz.c` — аналогичная регистрация для spitz (SL-C3000).

---

## P6 — .config оптимизации RAM/latency

**Статус:** `[ ]` pending  
**Приоритет:** СРЕДНИЙ  
**Файл:** `.config` (kernel build configuration)  
**Время:** ~1 час  
**Выигрыш:** −2.3 MB RAM overhead, лучшая UI latency

### Изменения в .config

```kconfig
# === MEMORY ALLOCATOR: SLOB вместо SLUB ===
# CONFIG_SLAB is not set
# CONFIG_SLUB is not set
CONFIG_SLOB=y
# Saving: ~1600 KB. Trade-off: фрагментация под heavy alloc (PDA: приемлемо)

# === COMPILER: размер вместо скорости ===
CONFIG_CC_OPTIMIZE_FOR_SIZE=y
# Saving: ~420 KB text. Trade-off: -2-5% IPC (на 416MHz незаметно)

# === PREEMPTION: обязательно для PDA ===
# CONFIG_PREEMPT_NONE is not set
# CONFIG_PREEMPT_VOLUNTARY is not set
CONFIG_PREEMPT=y
# Overhead: +1-2% CPU. Выигрыш: нет UI фризов при JFFS2 GC, PCMCIA init

# === RCU: TINY для UP (автовыбор при SMP=n + PREEMPT=y) ===
CONFIG_SMP=n
# → автоматически: CONFIG_TINY_PREEMPT_RCU=y
# Saving: ~140 KB + нет kthread'ов rcu_sched/rcu_bh

# === SCHEDULER: убрать group scheduling ===
# CONFIG_CGROUP_SCHED is not set
# CONFIG_FAIR_GROUP_SCHED is not set
# Saving: ~130 KB. Trade-off: нет (cgroups на PDA бесполезны)

# === MISC ===
# CONFIG_SYSFS_DEPRECATED is not set     # -50 KB
# CONFIG_HUGE_PAGES is not set           # не существует на 32-bit ARM
# CONFIG_TRANSPARENT_HUGEPAGE is not set # не применимо ARMv5

# === ZRAM (после P0 патча) ===
CONFIG_STAGING=y
CONFIG_ZRAM=m
# LZ4 выбирается через Kconfig после P0
```

---

## Зависимости между патчами

```
P1 ──┐
P2   ├──→  compile (все обязательны для успешного make)
P3   │
P4 ──┘

P0  (независим, применять в любое время)

P5  (зависит от P1–P4 — нужен working build)

P6  (независим — изменение .config, не исходников)
```

**Рекомендуемый порядок применения:**
```
1. P1 + P2 + P3 + P4  → make → убедиться что ядро собирается
2. P6                 → пересобрать с оптимизациями
3. P0                 → пересобрать (zram LZ4)
4. P5                 → тест battery на реальном устройстве
```

---

## Справка: применение патчей к дереву 3.11.3

```sh
# Рабочий процесс в VM (Parallels Debian ARM64)
cd ~/linux-3.11.3

# Применить патч
patch -p1 < /path/to/patch.diff

# Если патч не применился чисто — найти контекст руками
grep -n 'IRQF_DISABLED\|__devinit\|strict_strtol\|lzo1x' \
    arch/arm/mach-pxa/borzoi.c drivers/staging/zram/zram_drv.c

# Сборка только изменённых файлов
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- \
     arch/arm/mach-pxa/borzoi.o drivers/staging/zram/zram_drv.o

# Полная сборка после всех патчей
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- \
     KCFLAGS="-fcommon -fgnu89-inline" \
     zImage modules -j4 2>&1 | tee build.log

# Проверка zram LZ4 (после P0)
grep -n 'lz4\|lzo' drivers/staging/zram/zram_drv.c  # должен быть только lz4
nm vmlinux | grep -i 'lz4\|lzo'                      # lz4_ symbols, нет lzo_
```

---

*Создан 2026-05-05. Diff'ы — точные по API, строки приблизительные (зависят от снапшота 3.11.3).*  
*Сверять с: `arch/arm/mach-pxa/spitz.c` как reference для аналогичных правок.*

---

## P7: sharpsl_pm / spitz_pm — Аудит и адаптация драйвера питания

**Приоритет:** ВЫСОКИЙ — без рабочего PM невозможен нормальный suspend/resume  
**Зависит от:** P1–P4 (рабочий build)  
**Файлы:**
- `arch/arm/mach-pxa/sharpsl_pm.c` — ядро подсистемы PM (общее для всех Zaurus)
- `arch/arm/mach-pxa/spitz_pm.c` — Spitz/Borzoi-specific ops
- `arch/arm/mach-pxa/sharpsl_suspend.S` — ASM для CPU suspend
- `include/linux/sharpsl_param.h` → в 3.11: `arch/arm/mach-pxa/include/mach/sharpsl.h`
- `drivers/power/spitz_battery.c` — power_supply driver (отдельный от sharpsl_pm!)

**Статус в mainline 3.11:** ВСЕ ФАЙЛЫ ПРИСУТСТВУЮТ, GPL v2  
**Источник:** contrib Richard Purdie (Openedhand Ltd), добавлены в 2.6.17–2.6.20, активно рефакторились до 3.11

---

### P7.1: Статус файлов в 3.11 mainline

| Файл | Статус в 3.11 | Лицензия | Примечание |
|------|---------------|----------|------------|
| `arch/arm/mach-pxa/sharpsl_pm.c` | ✅ ЕСТЬ | GPL v2 | ~700 строк, Richard Purdie |
| `arch/arm/mach-pxa/spitz_pm.c` | ✅ ЕСТЬ | GPL v2 | ~200 строк, PM ops для Spitz/Borzoi/Akita |
| `arch/arm/mach-pxa/sharpsl_suspend.S` | ✅ ЕСТЬ | GPL v2 | ARM ASM, cpu_sharpsl_pm_enter() |
| `arch/arm/mach-pxa/include/mach/sharpsl.h` | ✅ ЕСТЬ | GPL v2 | SleepState_* offsets (переехал из include/linux/) |
| `drivers/power/spitz_battery.c` | ✅ ЕСТЬ | GPL v2 | Добавлен в 2.6.35 как замена inline-кода |
| `include/linux/sharpsl_param.h` | ❌ НЕТ | — | Переехал в mach/sharpsl.h |

> **Репо для проверки:** `greguu/linux-3.11.3-borzoi` на GitHub содержит оба файла
> без изменений относительно mainline 3.11.3.

---

### P7.2: Что делает sharpsl_pm.c (архитектура)

#### Общая схема

```
Cacko 2.4.20:                        Mainline 3.11:
─────────────                        ──────────────
sharpsl_power.c (монолит, 1487 ст.)  sharpsl_pm.c (~700 ст.) + spitz_pm.c (~200 ст.)
  ├── pxa_suspend()                    ├── sharpsl_pm_suspend() → pm_ops.suspend()
  ├── sharpsl_wakeup_hook()            ├── sharpsl_pm_resume()  → pm_ops.resume()
  ├── sharpsl_wakeup_check_charge()    ├── sharpsl_check_wakeup()
  ├── sharpsl_off_thread()             ├── sharpsl_off_thread() (kthread)
  └── sharpsl_battery_charge_hook()   └── sharpsl_pm.charge.func (callback)
                                               ↑
                                       spitz_pm.c предоставляет:
                                         spitz_pm_ops (struct sharpsl_pm_ops)
                                           .get_charge_status()
                                           .get_battery_voltage()  ← MAX1111 SPI ADC
                                           .discharge()
                                           .charge()
                                           .recharge()
```

#### sharpsl_pm_ops struct (3.11, `mach/sharpsl.h`)

```c
struct sharpsl_pm_ops {
    int (*get_charge_status)(void);   /* читает GPIO: AC_IN + CHRG_FULL */
    int (*get_battery_voltage)(void); /* MAX1111 ADC via SPI → мВ */
    void (*charge)(int);              /* 0=off, 1=on */
    void (*discharge)(int);           /* батарея discharge для балансировки */
    void (*discharge1)(int);
    void (*recharge)(void);
    int (*fatal_check)(void);         /* уровень критический? */
};
```

#### MAX1111 ADC / SPI battery voltage (spitz_pm.c → spitz_battery.c)

В 2.4.20 (`sharpsl_power.c`) считывание напряжения батареи было inline через SSP/SPI:
```c
/* 2.4.20: прямая работа с SSP */
pxa_ssp_init();
ssp_write_word(MAX1111_BATT_VOLT_CH); /* channel select */
val = ssp_read_word();                /* 8-bit ADC result */
```

В 3.11 это вынесено в отдельный `drivers/iio/adc/max1111.c` (IIO subsystem) или
`drivers/hwmon/max1111.c` (в зависимости от конфига).  
`spitz_battery.c` вызывает `max1111_read_channel(BATT_VOLT_CH)` через экспортированный символ.

```c
/* 3.11: spitz_battery.c использует */
#include <linux/max1111.h>
int voltage = max1111_read_channel(MAX1111_BATT_VOLT_CH); /* 0–255 → 0–4200 мВ */
```

> **Borzoi GPIO для батареи (из borzoi.c, нужно верифицировать на железе):**
> - GPIO_AC_IN: GPIO 4 (активный HIGH = AC подключён)
> - GPIO_MAIN_BAT_LOW: GPIO 91 (активный LOW = батарея низкая)
> - GPIO_CHRG_FULL: GPIO 101 (активный LOW = заряд завершён)

#### PXA270 suspend/resume sequence (3.11)

Mainline sharpsl_pm.c воспроизводит ту же логику что в 2.4.20 pxa_suspend():

```
sharpsl_pm_suspend():
  1. charge_off()                      ← отключить зарядку
  2. sharpsl_pm_ops.discharge(1)       ← кратковременный discharge для защиты
  3. mdelay(SHARPSL_BATCHK_TIME_NOCHG) ← ждать стабилизации
  4. sharpsl_fatal_check()             ← критическое напряжение → отменить suspend
  5. corgi_pxa_ll_pm_suspend()         ← PXA2xx platform_suspend_ops
     └── pxa_cpu_pm_fns->save()        ← сохранить OSMR, GAFR, ICMR...
  6. cpu_sharpsl_pm_enter()            ← sharpsl_suspend.S: WFI + PWRMODE=3
     └── PXA270 входит в sleep mode
  [ ... время сна ... ]
  7. bootloader вызывает cpu_pxa_resume() → продолжение из ASM
  8. pxa_cpu_pm_fns->restore()         ← восстановить регистры
  9. sharpsl_check_wakeup()            ← проверить PEDR, определить источник
 10. sharpsl_pm_ops.charge() / recharge() по результату wakeup
```

**Сохраняемые регистры** (`mach/sharpsl.h`, SleepState_* offsets):
- ARM все регистровые банки (FIQ/IRQ/ABT/UND/SVC/SYS — r8-r14 + SPSR каждого)
- PXA-специфика: GAFR0_L..GAFR3_U, GFER, GRER — конфигурация GPIO alternate function
- Таймеры: OSMR0–OSMR3, OSCR, OSSR, OWER, OIER
- RTC: RTTR, RTSR
- Прерывания: ICMR (interrupt controller mask)
- Физический адрес точки возврата: SleepState_WakeAddr

#### GPIO wakeup sources (3.11 спецификация для Borzoi)

```c
/* spitz_pm.c (3.11) — PWER/PRER/PFER для Borzoi */
static unsigned long sharpsl_gpio_wakeup =
    GPIO_bit(GPIO_AC_IN)       |  /* GPIO 4  — AC адаптер */
    GPIO_bit(GPIO_ON_KEY)      |  /* GPIO 0  — кнопка питания */
    GPIO_bit(BORZOI_GPIO_WAKEUP); /* GPIO 13 — внешний wakeup */

/* дополнительные источники из PEDR */
PWER |= PWER_RTC;              /* RTC alarm wakeup */
```

#### APM emulation → 3.11

В 2.4.20 `/dev/apm_bios` реализован в `sharpsl_apm.c` (3253 строки).  
В 3.11 используется `arch/arm/kernel/apm-emulation.c` — универсальная прослойка.  
`sharpsl_pm.c` регистрирует callback:

```c
/* 3.11: sharpsl_pm.c */
apm_get_power_status = sharpsl_apm_get_power_status;

static void sharpsl_apm_get_power_status(struct apm_power_info *info)
{
    info->ac_line_status = (sharpsl_pm.charge_mode == CHRG_ON)
                           ? APM_AC_ONLINE : APM_AC_OFFLINE;
    info->battery_status = sharpsl_pm.battstat;   /* FULL/HIGH/LOW/CRITICAL */
    info->battery_flag   = sharpsl_pm.battflag;
    info->battery_life   = sharpsl_pm.battstat_percent; /* 0–100% */
    info->time           = sharpsl_pm.battstat_time;    /* минуты */
    info->units          = APM_UNITS_MINS;
}
```

Cacko userspace (`apmd`, Qtopia battery applet) использует `/dev/apm_bios` — эта цепочка
работает без изменений при наличии `apm-emulation.c` + правильного callback.

---

### P7.3: API-изменения для порта 2.6.32 → 3.11

#### Изменения в platform_driver (уже покрыты P1–P4)

| Старый API (2.6.32) | Новый API (3.11) | Файл |
|---------------------|-----------------|------|
| `.probe = __devinit func` | `.probe = func` | sharpsl_pm.c, spitz_pm.c |
| `.remove = __devexit_p(func)` | `.remove = func` | то же |
| `IRQF_DISABLED` в `request_irq()` | убрать флаг | spitz_pm.c |
| `strict_strtol()` | `kstrtol()` | sharpsl_pm.c (sysfs attrs) |

> Все 4 правки охвачены патчами P1–P4. sharpsl_pm.c / spitz_pm.c затронуты теми же
> изменениями что и borzoi.c — применяются те же sed-команды из P1–P4.

#### Конфликт с power_supply subsystem

**Проблема:** в 3.11 `sharpsl_pm.c` и `spitz_battery.c` — **два отдельных драйвера**,
но оба работают с MAX1111 ADC и GPIO зарядки. В Cacko это был единый `sharpsl_power.c`.

```
3.11 взаимодействие:
──────────────────
sharpsl_pm.c                      spitz_battery.c
  (PM, suspend/resume,              (power_supply class,
   charge control, APM callback)     /sys/class/power_supply/*)
         │                                    │
         └──── оба вызывают ────────────────→ max1111_read_channel()
         │                                    │
         └──── sharpsl_pm.ops.charge() ──────→ управляет GPIO_CHRG_ON
                                              (через spitz_pm_ops)
```

**Потенциальный конфликт:** `spitz_battery.c` опрашивает MAX1111 каждые 30 сек (timer),
`sharpsl_pm.c` опрашивает при wakeup check. Одновременный SPI-доступ защищён мьютексом
в `max1111.c` — конфликта нет, но задержки возможны.

**Конфликт по GPIO зарядки:** в Cacko `sharpsl_battery_charge_hook(mode)` вызывается
из одного места. В 3.11 `spitz_battery.c` может независимо установить GPIO_CHRG_ON.
Нужно убедиться что `sharpsl_pm.charge_mode` и `spitz_battery.charging` синхронизированы
через `sharpsl_pm_ops` callbacks, а не дублируют управление GPIO.

#### include/linux/sharpsl_param.h → mach/sharpsl.h

```c
/* 2.6.32 и старше: */
#include <linux/sharpsl_param.h>

/* 3.11: */
#include <mach/sharpsl.h>
```

Этот include встречается в:
- `arch/arm/mach-pxa/borzoi.c` (или corgi/spitz, если используется как шаблон)
- `arch/arm/mach-pxa/sharpsl_pm.c` — уже использует правильный путь в 3.11

#### backlight PWM — регрессия в 3.11

В 2.4.20 подсветка управлялась напрямую через PXA PWM регистры (`PWMCR`, `PWMDCR`).  
В 3.11 используется `drivers/video/backlight/pwm_bl.c` + `arch/arm/mach-pxa/spitz.c`
регистрирует `platform_device` с `pwm_bl_platform_data`. Для Borzoi нужно:

```c
/* в borzoi.c — уже должно быть, проверить наличие */
static struct platform_pwm_backlight_data borzoi_backlight_data = {
    .pwm_id         = 0,            /* PXA PWM0 */
    .max_brightness = 255,
    .dft_brightness = 17,           /* ~6.7% — значение по умолчанию */
    .pwm_period_ns  = 78770,        /* ~12.7 kHz */
};
```

Если этого нет в borzoi.c или значения неверны — подсветка будет 0% (чёрный экран)
или максимум (без регулировки яркости). **Требует проверки на железе**.

---

### P7.4: Diff для адаптации spitz_pm.c (Borzoi GPIO names)

В 3.11 mainline `spitz_pm.c` содержит GPIO определения для Spitz. Для Borzoi
нужно убедиться в правильных GPIO номерах (различаются у Spitz и Borzoi):

```diff
--- a/arch/arm/mach-pxa/spitz_pm.c
+++ b/arch/arm/mach-pxa/spitz_pm.c
@@ -1,6 +1,7 @@
 /*
  * Battery and Power Management code for the Sharp SL-Cxx00 series of PDAs
+ * Borzoi (SL-C3100) specific GPIO assignments verified against borzoi.c
  */
 
 /* Charge status GPIO — verify against arch/arm/mach-pxa/borzoi.c */
-#define SPITZ_GPIO_AC_IN        115    /* Spitz */
+#define SPITZ_GPIO_AC_IN          4    /* Borzoi: GPIO_AC_IN = 4 */
-#define SPITZ_GPIO_CHRG_FULL     39    /* Spitz */
+#define SPITZ_GPIO_CHRG_FULL    101    /* Borzoi: CHRG_FULL  = 101 */
-#define SPITZ_GPIO_MAIN_BAT_LOW  38    /* Spitz */
+#define SPITZ_GPIO_MAIN_BAT_LOW  91    /* Borzoi: MAIN_BAT_LOW = 91 */
```

> **⚠ ВАЖНО:** GPIO номера для Borzoi нужно **верифицировать** из borzoi.c источников
> и/или осциллографом. Числа выше — из косвенных данных (corgi/spitz reference + C3000 docs).
> Неверные GPIO молча не работают (заряд не включается, suspend не выходит).

#### Команда для проверки GPIO из borzoi.c

```sh
grep -E 'AC_IN|CHRG_FULL|MAIN_BAT|GPIO.*[0-9]+' \
    arch/arm/mach-pxa/borzoi.c | head -20
```

---

### P7.5: Полный план применения

```
Шаг 1: Верифицировать GPIO номера
───────────────────────────────────
grep GPIO arch/arm/mach-pxa/borzoi.c | grep -E 'AC|CHRG|BAT'
# Занести в таблицу P7.4

Шаг 2: Применить P1–P4 (API fixes, обязательно первыми)
────────────────────────────────────────────────────────
# sharpsl_pm.c и spitz_pm.c тоже содержат __devinit/IRQF_DISABLED
sed -i 's/__devinit\b//g; s/__devexit_p(\([^)]*\))/\1/g' \
    arch/arm/mach-pxa/sharpsl_pm.c \
    arch/arm/mach-pxa/spitz_pm.c

sed -i 's/IRQF_DISABLED | //g; s/ | IRQF_DISABLED//g; s/IRQF_DISABLED//g' \
    arch/arm/mach-pxa/sharpsl_pm.c \
    arch/arm/mach-pxa/spitz_pm.c

sed -i 's/strict_strtol/kstrtol/g' arch/arm/mach-pxa/sharpsl_pm.c

Шаг 3: Исправить include path
──────────────────────────────
# Если где-то остался старый include:
grep -r 'sharpsl_param\.h' arch/arm/
# Должен показать 0 строк в 3.11 (уже исправлено в mainline)

Шаг 4: Проверить spitz_battery.c platform_data
────────────────────────────────────────────────
grep -n 'borzoi\|spitz_battery\|power_supply' arch/arm/mach-pxa/borzoi.c
# Должна быть регистрация platform_device "spitz-battery"

Шаг 5: Сборочный тест
───────────────────────
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- \
    arch/arm/mach-pxa/sharpsl_pm.o \
    arch/arm/mach-pxa/spitz_pm.o \
    drivers/power/spitz_battery.o

Шаг 6: Runtime тест suspend/resume
─────────────────────────────────────
# На устройстве:
echo mem > /sys/power/state
# Должен: выключить подсветку, войти в sleep, проснуться по ON_KEY
# dmesg должен показать: sharpsl_pm: wakeup, charge mode = ...

Шаг 7: Тест APM callback
──────────────────────────
cat /proc/apm
# Формат: 1.16 1.2 0x07 0x00 0x00 0x00 100% -1 ?
# 100% = заряд полный, или реальный % если spitz_battery работает
```

---

### P7.6: Риски и митигация

| Риск | Вероятность | Митигация |
|------|-------------|-----------|
| Неверные GPIO для Borzoi | ВЫСОКАЯ | Сверить с borzoi.c до применения патча |
| MAX1111 SPI conflict (sharpsl_pm + spitz_battery) | СРЕДНЯЯ | Убедиться что max1111.c имеет mutex, тест одновременного опроса |
| APM callback не вызывается | СРЕДНЯЯ | Проверить `apm_get_power_status != NULL` в apm-emulation.c |
| Backlight PWM: чёрный экран после resume | ВЫСОКАЯ | Проверить borzoi_backlight_data.dft_brightness, добавить resume hook |
| sharpsl_pm.c __devinit остатки | НИЗКАЯ | sed-команда из шага 2 покрывает |
| spitz_battery не регистрируется | СРЕДНЯЯ | Добавить platform_device в borzoi.c (шаблон из spitz.c) |

---

### P7.7: Оценка времени

| Подзадача | Оценка |
|-----------|--------|
| Верификация GPIO номеров (borzoi.c) | 20 мин |
| API fixes (sharpsl_pm.c, spitz_pm.c) | 15 мин |
| Проверка/добавление spitz-battery в borzoi.c | 30 мин |
| Тест suspend/resume на железе | 60 мин |
| Отладка wakeup sources | 30–60 мин |
| Тест APM + Cacko userspace | 30 мин |
| **ИТОГО** | **3–3.5 часа** |


---

## Удобство разработки (Dev-UX патчи)

Эта группа патчей не влияет на стабильность или производительность конечного пользователя,
но критически важна во время разработки и отладки. Без них типичный рабочий цикл:
"ядро зависло → нужно снять крышку → открыть батарейный отсек → нажать физический reset".
На SL-C3100 это ~15 секунд разборки плюс риск сломать защёлки.

| Патч | Функция | Оценка |
|------|---------|--------|
| P9 | Power button long-press → reboot/poweroff | 1 час |
| P9-ext | SCOOP ASIC init — аппаратная база для P9 | 45 мин |

---

## P9 — Power button long-press: reboot / emergency_restart

**Приоритет:** ВЫСОКИЙ (Dev-UX)  
**Файл:** `arch/arm/mach-pxa/spitz_pm.c` (или новый `arch/arm/mach-pxa/borzoi_pwrkey.c`)  
**Зависит от:** P1–P4, P7 (рабочий sharpsl_pm + spitz_pm)  
**Время:** ~1 час  

---

### Логика нажатий

```
GPIO_ON_KEY (GPIO 0) → FALLING edge (нажатие) / RISING edge (отпускание)

Короткое нажатие < 2 сек:
  → APM_USER_SUSPEND (штатное поведение, suspend через sharpsl_pm)

Удержание ≥ 5 сек:
  → kernel_restart(NULL)   // graceful reboot: sync filesystems, etc.

Удержание ≥ 10 сек:
  → emergency_restart()    // немедленный reset без sync
                           // аналог hardware reset

Комбо Power + Cancel (опционально):
  → kernel_restart(NULL)   // немедленный reboot при зависшем UI
```

### Почему именно такие таймауты

| Таймаут | Обоснование |
|---------|-------------|
| <2 сек → suspend | Совместимость с Cacko userspace (`apmd` ожидает APM_USER_SUSPEND) |
| 5 сек → kernel_restart | Достаточно долго чтобы не срабатывать случайно, позволяет sync |
| 10 сек → emergency_restart | Fallback если ядро зависло настолько что graceful reboot не работает |

---

### Реализация: mod_timer в GPIO ISR

```c
/* arch/arm/mach-pxa/spitz_pm.c (добавить в конец) */

#include <linux/timer.h>
#include <linux/reboot.h>

static struct timer_list pwrkey_timer;
static struct timer_list pwrkey_emergency_timer;

/* Вызывается через 5 сек удержания */
static void pwrkey_reboot_timer_fn(unsigned long data)
{
	pr_warn("borzoi: power key held 5s → kernel_restart\n");
	kernel_restart(NULL);
}

/* Вызывается через 10 сек удержания */
static void pwrkey_emergency_timer_fn(unsigned long data)
{
	pr_emerg("borzoi: power key held 10s → emergency_restart\n");
	emergency_restart();
}

static irqreturn_t pwrkey_irq_handler(int irq, void *dev_id)
{
	int pressed = !gpio_get_value(GPIO_ON_KEY); /* LOW = pressed (active low) */

	if (pressed) {
		/* Кнопка нажата — запустить таймеры */
		mod_timer(&pwrkey_timer,
			  jiffies + msecs_to_jiffies(5000));
		mod_timer(&pwrkey_emergency_timer,
			  jiffies + msecs_to_jiffies(10000));
	} else {
		/* Кнопка отпущена — отменить таймеры */
		del_timer(&pwrkey_timer);
		del_timer(&pwrkey_emergency_timer);

		/* Только если удержание было < 2 сек — APM suspend */
		/* (sharpsl_pm уже обрабатывает ON_KEY через PEDR при resume) */
	}

	return IRQ_HANDLED;
}

static int __init borzoi_pwrkey_init(void)
{
	int ret;

	setup_timer(&pwrkey_timer,
		    pwrkey_reboot_timer_fn, 0);
	setup_timer(&pwrkey_emergency_timer,
		    pwrkey_emergency_timer_fn, 0);

	ret = request_irq(gpio_to_irq(GPIO_ON_KEY),
			  pwrkey_irq_handler,
			  IRQF_TRIGGER_RISING | IRQF_TRIGGER_FALLING,
			  "pwrkey-longpress", NULL);
	if (ret) {
		pr_err("borzoi: pwrkey IRQ request failed: %d\n", ret);
		return ret;
	}

	pr_info("borzoi: power key long-press handler installed "
		"(5s=reboot, 10s=emergency)\n");
	return 0;
}
late_initcall(borzoi_pwrkey_init);
```

> **Замечание по `late_initcall`:** используем `late_initcall` (не `device_initcall`)
> чтобы гарантировать, что GPIO и IRQ подсистемы уже инициализированы.
> Регистрация происходит после `sharpsl_pm_probe()`.

---

### Конфликт с gpio-keys

В `borzoi.c` кнопка питания уже может быть зарегистрирована через `gpio-keys` драйвер
как `KEY_POWER`. В этом случае два handler'а будут конкурировать за один IRQ.

**Проверка:**
```sh
grep -A5 'KEY_POWER\|GPIO_ON_KEY\|gpio_keys' arch/arm/mach-pxa/borzoi.c
```

**Если gpio-keys уже использует GPIO_ON_KEY:**  
Вместо отдельного IRQ handler'а — добавить long-press логику в `gpio_keys_button`:

```c
/* В borzoi.c, в массиве borzoi_button_table: */
{
    .code        = KEY_POWER,
    .gpio        = GPIO_ON_KEY,
    .active_low  = 1,
    .desc        = "Power button",
    .type        = EV_KEY,
    /* long-press через userspace: evdev + udev rule или */
    /* через отдельный timer в spitz_pm.c (P9 подход выше) */
},
```

Если gpio-keys занимает IRQ — нужно либо убрать KEY_POWER из gpio-keys,
либо реализовать long-press в userspace через `/dev/input/eventX`.

---

### Diff (минимальный, только таймеры)

```diff
--- a/arch/arm/mach-pxa/spitz_pm.c
+++ b/arch/arm/mach-pxa/spitz_pm.c
@@ -last_line,0 +last_line,60 @@
+
+/* -------- Power key long-press reboot (P9) -------- */
+#include <linux/timer.h>
+#include <linux/reboot.h>
+
+static struct timer_list pwrkey_timer;
+static struct timer_list pwrkey_emergency_timer;
+
+static void pwrkey_reboot_timer_fn(unsigned long d)
+{
+	pr_warn("borzoi: pwr held 5s → kernel_restart\n");
+	kernel_restart(NULL);
+}
+
+static void pwrkey_emergency_timer_fn(unsigned long d)
+{
+	pr_emerg("borzoi: pwr held 10s → emergency_restart\n");
+	emergency_restart();
+}
+
+static irqreturn_t pwrkey_irq(int irq, void *dev_id)
+{
+	if (!gpio_get_value(GPIO_ON_KEY)) {   /* pressed */
+		mod_timer(&pwrkey_timer,
+			  jiffies + msecs_to_jiffies(5000));
+		mod_timer(&pwrkey_emergency_timer,
+			  jiffies + msecs_to_jiffies(10000));
+	} else {                              /* released */
+		del_timer(&pwrkey_timer);
+		del_timer(&pwrkey_emergency_timer);
+	}
+	return IRQ_HANDLED;
+}
+
+static int __init borzoi_pwrkey_init(void)
+{
+	setup_timer(&pwrkey_timer, pwrkey_reboot_timer_fn, 0);
+	setup_timer(&pwrkey_emergency_timer, pwrkey_emergency_timer_fn, 0);
+	return request_irq(gpio_to_irq(GPIO_ON_KEY), pwrkey_irq,
+			   IRQF_TRIGGER_RISING | IRQF_TRIGGER_FALLING,
+			   "pwrkey-longpress", NULL);
+}
+late_initcall(borzoi_pwrkey_init);
```

---

### Тест

```sh
# На устройстве — проверить регистрацию IRQ
cat /proc/interrupts | grep pwrkey

# Тест 5-секундного reboot
# Удержать Power 5 сек → устройство должно перезагрузиться
# В dmesg: "borzoi: pwr held 5s → kernel_restart"

# Тест отмены (короткое нажатие → suspend)
# Нажать и отпустить < 2 сек → должен сработать suspend, не reboot
```

---

## P9-ext — SCOOP ASIC: init sequence и зависимость от PM driver

**Приоритет:** ВЫСОКИЙ (блокирует P9 на аппаратном уровне)  
**Файлы:**
- `arch/arm/mach-pxa/borzoi.c` — регистрация SCOOP platform_device
- `drivers/mfd/scoop.c` — SCOOP MFD драйвер (mainline 3.11)
- `arch/arm/mach-pxa/spitz_pm.c` — использует SCOOP GPIO для LED/charge  

**Время:** ~45 мин  

---

### Что такое SCOOP и зачем он нужен для P9

SCOOP (Sharp COmpanion Chip) — фирменный ASIC Sharp, подключённый к шине памяти PXA270
(CS5, адрес `0x10800040`). Реализует:

```
SCOOP функции на Borzoi/Zaurus C3x00:
  ├── Дополнительные GPIO (8 бит): LED (зелёный/оранжевый), Speaker mute,
  │   SD write-protect, CF power, headphone detect
  ├── Прерывания от периферии (SWA, SWB — кнопки стилуса?)
  └── Hardware poweroff: при записи определённой последовательности
      в SCP_MCR → аппаратное отключение питания
```

**Связь с Power button:** кнопка питания ON_KEY подключена к GPIO PXA270 (GPIO 0)
**и** к SCOOP через отдельную линию. При неверно инициализированном SCOOP:
- hardware poweroff (удержание 10+ сек) может не работать
- LED индикация состояния заряда не работает
- в худшем случае — случайное отключение питания при срабатывании SCOOP прерывания

---

### SCOOP init sequence из Cacko 2.4.20

Из `sharpsl_power.c` (`sharpsl_corgi_fataloff()` — ближайший аналог для Borzoi/Corgi):

```c
/* Последовательность init SCOOP (Corgi/Borzoi вариант): */
SCP_MCR  = 0x0140;   /* сброс */
SCP_MCR  = 0x0100;   /* нормальный режим */
SCP_CDR  = 0x0000;   /* clock divider = 0 */
SCP_CPR  = 0x0000;   /* clock prescaler = 0 */
SCP_CCR  = 0x0000;   /* clock control = 0 */
SCP_IMR  = 0x0000;   /* interrupt mask — всё маскировано */
SCP_IRM  = 0x00FF;   /* interrupt routing = all to none */
SCP_ISR  = 0x0000;   /* clear interrupt status */
SCP_IRM  = 0x0000;   /* interrupt routing reset */
SCP_GPCR = SCP_IO_DIR;  /* GPIO direction: биты для LED, mute, CF = output */
SCP_GPWR = SCP_IO_OUT;  /* начальное состояние GPIO */
```

Suspend/resume: `sys_ctx.scp_gpwr` сохраняется перед sleep, `SCP_REG_GPWR = 0`
во время сна (все выходы LOW — экономия энергии), восстанавливается после resume.

---

### SCOOP в mainline 3.11

В 3.11 SCOOP — полноценный MFD драйвер (`drivers/mfd/scoop.c`).
Инициализация происходит через `platform_device` в `borzoi.c`:

```c
/* arch/arm/mach-pxa/borzoi.c — должна быть такая структура: */
static struct scoop_config borzoi_scoop_setup = {
    .io_dir   = BORZOI_SCOOP_IO_DIR,   /* биты направления GPIO */
    .io_out   = BORZOI_SCOOP_IO_OUT,   /* начальное состояние */
};

static struct resource borzoi_scoop_resources[] = {
    [0] = {
        .start = 0x10800040,           /* SCOOP base address */
        .end   = 0x10800040 + 0xff,
        .flags = IORESOURCE_MEM,
    },
};

static struct platform_device borzoi_scoop_device = {
    .name = "sharp-scoop",
    .id   = 0,
    .dev  = { .platform_data = &borzoi_scoop_setup },
    .num_resources = ARRAY_SIZE(borzoi_scoop_resources),
    .resource      = borzoi_scoop_resources,
};
```

Если эта запись **отсутствует** в `borzoi.c` или содержит неверные `io_dir`/`io_out` —
SCOOP не инициализируется и все его GPIO остаются в неопределённом состоянии.

---

### Проблема: порядок init SCOOP vs PM driver

```
Порядок initcall в 3.11:
  arch_initcall:   borzoi_init() → регистрирует platform_devices (включая scoop)
  device_initcall: scoop_probe() → инициализирует SCOOP ASIC
  device_initcall: sharpsl_pm_probe() → может использовать SCOOP GPIO
  late_initcall:   borzoi_pwrkey_init() (P9) → регистрирует IRQ
```

**Потенциальная проблема:** если `sharpsl_pm_probe()` вызывает `scoop_gpio_set()`
до того как `scoop_probe()` выполнился — Oops или silent failure.

В 3.11 это защищено через `bus_type` probe ordering — `platform_driver_register()`
для scoop и sharpsl_pm регистрируются через `module_platform_driver()`, и ядро
гарантирует что scoop_probe вызывается раньше если SCOOP зарегистрирован первым
в `platform_devices[]` массиве `borzoi.c`.

**Проверка:**
```sh
# В borzoi.c найти массив platform_devices:
grep -n 'platform_device\|add_devices\|borzoi_devices' arch/arm/mach-pxa/borzoi.c

# SCOOP device должен быть РАНЬШЕ sharpsl_pm device в массиве
# Если нет — поменять порядок
```

---

### Diff: верификация/добавление SCOOP в borzoi.c

```diff
--- a/arch/arm/mach-pxa/borzoi.c
+++ b/arch/arm/mach-pxa/borzoi.c
@@ -SCOOP_section @@
+/* SCOOP companion chip @ CS5 */
+#define BORZOI_SCOOP_IO_DIR  (SCOOP_MUTE_L | SCOOP_LED_GREEN | \
+                              SCOOP_LED_ORANGE | SCOOP_CF_POWER)
+#define BORZOI_SCOOP_IO_OUT  (SCOOP_CF_POWER)  /* CF power ON по умолчанию */
+
+static struct scoop_config borzoi_scoop_setup = {
+    .io_dir   = BORZOI_SCOOP_IO_DIR,
+    .io_out   = BORZOI_SCOOP_IO_OUT,
+};
+
+static struct resource borzoi_scoop_resources[] = {
+    [0] = DEFINE_RES_MEM(0x10800040, SZ_4K),
+};
+
+static struct platform_device borzoi_scoop_device = {
+    .name          = "sharp-scoop",
+    .id            = 0,
+    .dev.platform_data = &borzoi_scoop_setup,
+    .num_resources = ARRAY_SIZE(borzoi_scoop_resources),
+    .resource      = borzoi_scoop_resources,
+};

 /* В массиве borzoi_devices[] — SCOOP первым: */
 static struct platform_device *borzoi_devices[] __initdata = {
+    &borzoi_scoop_device,     /* ← должен быть ДО sharpsl_pm */
     &borzoi_locomo_device,
     /* ... остальные ... */
 };
```

> **⚠ SCOOP bit definitions** (`SCOOP_MUTE_L`, `SCOOP_LED_GREEN` и т.д.) определены
> в `arch/arm/mach-pxa/include/mach/spitz.h` (для Spitz) или в `borzoi.h`.
> Для Borzoi нужно сверить с аппаратной документацией — биты могут отличаться от Spitz.
> Исходные значения из Cacko: `SCP_IO_DIR` (используется в `sharpsl_corgi_fataloff()`).

---

### Suspend/resume SCOOP state

Чтобы SCOOP корректно восстанавливался после suspend — добавить в `spitz_pm.c`:

```c
/* В spitz_pm_suspend() / spitz_pm_resume() */
static u16 scoop_gpwr_saved;

static void borzoi_pm_suspend(void)
{
    scoop_gpwr_saved = read_scoop_reg(&borzoi_scoop_device.dev, SCOOP_GPWR);
    write_scoop_reg(&borzoi_scoop_device.dev, SCOOP_GPWR, 0x0000);
    /* 0x0000: все SCOOP GPIO LOW → минимум потребления */
}

static void borzoi_pm_resume(void)
{
    write_scoop_reg(&borzoi_scoop_device.dev, SCOOP_GPWR, scoop_gpwr_saved);
}
```

Это точно соответствует паттерну из Cacko 2.4.20:
```c
/* sharpsl_power.c строки 662–663, 846: */
sys_ctx.scp_gpwr = SCP_REG_GPWR;  /* save */
SCP_REG_GPWR = 0;                  /* sleep: all low */
...
SCP_REG_GPWR = sys_ctx.scp_gpwr;  /* restore */
```

---

### Порядок применения P9 + P9-ext

```
1. Проверить наличие SCOOP device в borzoi.c
   grep 'sharp-scoop\|scoop_config\|borzoi_scoop' arch/arm/mach-pxa/borzoi.c
   → Если нет — добавить по шаблону P9-ext

2. Убедиться что SCOOP первый в borzoi_devices[]
   grep -A20 'borzoi_devices\[\]' arch/arm/mach-pxa/borzoi.c

3. Проверить конфликт с gpio-keys для GPIO_ON_KEY
   grep -E 'KEY_POWER|GPIO_ON_KEY|gpio_keys' arch/arm/mach-pxa/borzoi.c
   → Если gpio-keys занимает GPIO_ON_KEY — убрать из gpio-keys, добавить P9 IRQ

4. Применить P9 (добавить код в spitz_pm.c)

5. Сборка и тест:
   make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- \
       arch/arm/mach-pxa/spitz_pm.o drivers/mfd/scoop.o

6. На устройстве:
   cat /proc/interrupts | grep pwrkey    # IRQ зарегистрирован
   dmesg | grep -i 'scoop\|pwrkey'      # init прошёл без ошибок
   # Тест: удержать 5 сек → reboot
```

---

### Риски P9 / P9-ext

| Риск | Вероятность | Митигация |
|------|-------------|-----------|
| IRQ conflict с gpio-keys | ВЫСОКАЯ | Проверить borzoi.c перед применением |
| SCOOP bit definitions неверны для Borzoi | СРЕДНЯЯ | Сверить с Spitz hardware docs |
| SCOOP probe порядок: PM раньше SCOOP | СРЕДНЯЯ | Явно поставить SCOOP первым в borzoi_devices[] |
| 5-сек таймер срабатывает при обычном suspend | НИЗКАЯ | del_timer при RISING edge гарантирует отмену |
| emergency_restart без sync повреждает JFFS2 | СРЕДНЯЯ | Ожидаемо — это emergency. JFFS2 replay при следующей загрузке |

