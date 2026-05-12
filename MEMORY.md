# Zaurus SL-C3100 Revival — MEMORY.md
_Последнее обновление: 2026-05-07 (Cacko QEMU boot check + QEMU fidelity work)_

---

## История сессии — 2026-05-07 (QEMU fidelity: LCD/HSYNC audit)

### Что подтвердили по QEMU borzoi source

После аудита `qemu-build/qemu-9.1.3/hw/arm/spitz.c`,
`hw/display/pxa2xx_lcd.c` и `hw/arm/pxa2xx_gpio.c` стало ясно, что
основной LCD gap не сводится к одной строке про `HSYNC`.

#### 1. `HSYNC` в QEMU сейчас заведомо неточный

В `spitz_gpio_setup()` есть прямой hack:

- `pxa2xx_gpio_read_notifier(cpu->gpio, lcd_hsync);`
- `pxa2xx_lcd_vsync_notifier(cpu->lcd, lcd_hsync);`

Комментарий в исходнике буквально говорит:

> `Bad hack: We toggle the LCD hsync GPIO on every GPIO status read`

То есть GPIO22 (`SPITZ_GPIO_HSYNC`) дёргается:
- при каждом чтении `GPLR`
- и ещё при `VSYNC`

Это compatibility hack, а не правдоподобная модель сигнала.

#### 2. В `2.6.21` `HSYNC` нужен не только LCD, но и touchscreen stack

По `sources/linux-2.6.21.tar.bz2`:

- `spitz.c` регистрирует `SPITZ_GPIO_HSYNC` как input
- `corgi-ts` получает:
  - `get_hsync_len`
  - `put_hsync`
  - `wait_hsync`
- `drivers/input/touchscreen/corgi_ts.c` реально делает busy-wait на
  `wait_hsync()` перед ADS7846 sampling window

Вывод: грубый `HSYNC` hack искажает не только LCD timing, но и поведение
touchscreen/SSP пути в старых ядрах.

#### 3. LCDTG/power path в QEMU тоже сильно упрощён

В `2.6.21` отдельный `arch/arm/mach-pxa/corgi_lcd.c` реализует:

- `lcdtg_hw_init()`
- `lcdtg_suspend()`
- power sequencing через `POWERREG0/1`, `PICTRL`, `POLCTRL`
- `spitz_lcd_power()` как board-specific hook для `pxafb`

В QEMU `spitz-lcdtg` сейчас по сути умеет только:

- логгировать `VGA/QVGA`
- менять `backlight intensity`
- принимать `bl_bit5` и `bl_power`

Полноценного state machine LCDTG там нет.

### Практический вывод

Для улучшения `QEMU fidelity` по `SL-C3100/Borzoi` LCD надо рассматривать
как две отдельные задачи:

1. `HSYNC semantics`
2. `LCDTG/power sequencing`

Следующий разумный patch target в QEMU:

- ввести `strict LCD mode`
- перестать дёргать `HSYNC` от каждого `GPLR` read
- оставить compatibility mode как fallback
- расширить `spitz-lcdtg` хотя бы до сохранения/реакции на
  `PICTRL/POWERREG1/POLCTRL`

Это зафиксировано также в:
- [QEMU_FIDELITY_GAPS.md](/Users/ivangirya/Downloads/cacko-c3100/QEMU_FIDELITY_GAPS.md:1)

### Что уже внесено в локальный QEMU source

В [`qemu-build/qemu-9.1.3/hw/arm/spitz.c`](/Users/ivangirya/Downloads/cacko-c3100/qemu-build/qemu-9.1.3/hw/arm/spitz.c:1)
добавлен machine-property:

- `strict-lcd=on|off`

Режимы:

- `off` — прежний compatibility behavior
- `on` — отключает `pxa2xx_gpio_read_notifier()` hack, оставляя `HSYNC`
  driven только от LCD event path

Минимальный compile-check выполнен:

```bash
cd qemu-build/qemu-9.1.3/build
ninja libcommon.a.p/hw_arm_spitz.c.o
```

`spitz.c` после патча компилируется без ошибок.

### Проверка загрузки Cacko-пути в QEMU

Проверен актуальный launcher:

- `/Users/ivangirya/Downloads/cacko-c3100/run-qemu-borzoi.sh cacko`

Важно: этот режим — не "чистый Cacko rootfs", а:

- ядро: `built-modules/zImage-3.11.3-final`
- rootfs: `qemu-debian-rootfs.img`
- Cacko userspace: `chroot /opt/cacko`

Прогон через:

```bash
timeout 120 ./run-qemu-borzoi.sh cacko
```

подтвердил:

- `kernel -> INIT -> runlevel 2` проходят
- стартуют `udevd`, `rsyslogd`, `cron`, `sshd`
- serial log доходит до `zaurus login:`

Итог:

- **Cacko-путь в QEMU грузится как минимум до login prompt**
- главный remaining issue здесь уже не boot, а то, что serial console после
  login быстро забивается спамом `spitz_misc_orange_led: Orange LED on/off`

Артефакт:

- `codex-builds/qemu-cacko-boot.log`

---

## История сессии — 2026-05-07 (QPe 0xef080000 root cause analysis)

### Цель сессии

Найти и исправить причину segfault QPe при старте в QEMU borzoi.
Контекст от предыдущих запусков:
- `zImage-2.6.32-sharp-shim` (патч 0009) уже собран, APM и pxafb ioctls shimmed
- `qpe-patched` (APM-exit отключён) падает с segfault FSR=0x5 на 0xef080000
- Оригинальный `qpe` делает `raise(SIGTERM)` (APM exit, теперь исправлен)

### Диагноз segfault: корневая причина найдена

**Адрес**: `0xef080000` — в **kernel virtual space** (выше `0xC0000000`)

**Где хранится**: бинарный поиск `00 00 08 ef` (LE = 0xef080000) нашёл в:
- `libqte.so.2.3.2` — 2 вхождения (offset 0x1ac848 и 0x1acad8)
- `libsl.so.1.1.0` — 1 вхождение
- `libqpe.so.1.5.0` — 2 вхождения  
- `liben.so.1.1.0` — 1 вхождение

**Код в libqte**: функция `QMemoryManager::refFont()` (0x1abb88):

```
1ac820: ldr r3, [pc]       ; r3 = global var offset 0x000070a0
1ac824: ldr r1, [sl, r3]   ; r1 = *global_var (Qt global state ptr)
1ac828: cmp r1, #0
1ac82c: beq 1ac84c         ; if NULL → else branch
1ac830: ldr r0, [pc, #16]  ; r0 = 0xef080000     ← literal pool
1ac834: bl  c16d4          ; call some_fn(0xef080000) → lookup/attach shm?
1ac838: b   1ac854         ; join
1ac84c: ...                ; else: compute fallback = 0x10f80000
1ac854: cmp r0, #0
1ac858: bne 1acae4         ; if non-zero → success path (all good)
1ac85c: ldr r6, [pc, #628] ; r6 = 0xef080000     ← CRASH PATH
1ac86c: ldr r2, [r6, #16]  ; READ from 0xef080010 ← SEGFAULT HERE
```

**Сценарий краша**:
1. Qt global pointer != NULL → вызов `some_fn(0xef080000)`
2. Функция возвращает 0 (не удалось найти shared memory по ключу 0xef080000)
3. Код загружает `r6 = 0xef080000` из literal pool
4. `ldr r2, [r6, #16]` → читает из `0xef080010` → translation fault → SIGSEGV

**Физическая природа**: Под Cacko 2.4.20 ядро Sharp маппировало "Sharp Parameter
Area" (данные шрифтов/дисплея из NAND) в kernel virtual space с USER-read
доступом, по аналогии с ARM exception vectors в 0xffff0000. В 2.6.32 этот
маппинг отсутствует.

**Что читается из 0xef080000**:
- `[0xef080010]` (offset +16) = `font_entry_count` (u32)  
- `[0xef080014 + i*4]` = font entry pointers (array)
- Всё в пределах одной 4KB страницы 0xef080000–0xef080fff

С zero-filled страницей: font_entry_count = 0 → цикл пропускается → выполнение продолжается.

### Исправление: патч 0010 — kernel mapping

**Файл**: `patches/kernel-2.6.32/0010-sharp-param-vaddr-map.patch`

Добавляет новый файл `arch/arm/mach-pxa/spitz_sharp_compat.c`:
- Аллоцирует zero-filled page при boot
- Вставляет PTE в `init_mm` (kernel master page table) на 0xef080000
- Флаги: `L_PTE_PRESENT | L_PTE_YOUNG | L_PTE_USER | L_PTE_READ`
- USER без WRITE = read-only для userspace (AP = 10b = privileged RW, user RO)
- Работает для всех процессов автоматически (kernel PTE shared across processes)
- Срабатывает через `device_initcall`

**Сборка**: `./build-2632-sharp-param-in-vm.sh`
**Результат**: `built-modules/zImage-2.6.32-sharp-param`

### Следующий ожидаемый барьер

Когда 0xef080000 fixed → QPe продолжит инициализацию. Вероятные следующие блокеры:
1. **QWS shared memory**: Qt/E создаёт `/tmp/qtembedded-0` или IPC ключ для
   server↔client communication. Если server нет → client зависает.
2. **/dev/sharp_led, /dev/sharp_buz, /dev/sharp_kbdctl**: QPe открывает их;
   в QEMU не существуют. Ошибки non-fatal (open fails silently), но могут
   вызвать другие проблемы.
3. **Шрифты**: QMemoryManager с zero font count, QPe может не отрисовать текст.
   Но QPe сначала загружает .qpf файлы из `/home/QtPalmtop/fonts/` — ROM fonts
   из cramfs, которые есть.
4. **QCop**: Inter-process communication bus. QPe сканирует `/proc/*/cmdline`
   для нахождения peer apps. Без них некоторые функции недоступны, но core
   GUI должен показаться.

### Артефакты сессии

| Файл | Описание |
|------|----------|
| `patches/kernel-2.6.32/0010-sharp-param-vaddr-map.patch` | **НОВЫЙ**: kernel zero-page @ 0xef080000 |
| `build-2632-sharp-param-in-vm.sh` | Сборка zImage-2.6.32-sharp-param в VM |
| `qpe-debug-session.sh` | Автоматическая QPe debug сессия (expect) |
| `built-modules/zImage-2.6.32-sharp-param` | Готовый kernel (после сборки) |

### Стек вызова для нового запуска

```bash
# 1. Собрать новый kernel в VM
./build-2632-sharp-param-in-vm.sh

# 2. Обновить run-qemu-borzoi.sh KERNEL_2632_FIXED на sharp-param
# Или запустить напрямую:
./qemu-build/qemu-9.1.3/build/qemu-system-arm \
  -M borzoi -m 64 \
  -kernel built-modules/zImage-2.6.32-sharp-param \
  -drive if=ide,file=qemu-debian-rootfs.img,format=raw \
  -append "console=ttyS0,115200 root=/dev/sda rootfstype=ext2 rw rootwait init=/sbin/init loglevel=8" \
  -display sdl -serial stdio \
  -monitor unix:/tmp/qemu.sock,server,nowait

# 3. После login, в guest:
mount --bind /proc /opt/cacko/proc
mount --bind /dev /opt/cacko/dev
mount --bind /sys /opt/cacko/sys

# 4. Запустить QPe:
chroot /opt/cacko /bin/sh -c '
  export HOME=/home/zaurus
  export QTDIR=/home/QtPalmtop
  export QPEDIR=/home/QtPalmtop
  export LD_LIBRARY_PATH=/home/QtPalmtop/lib:/usr/QtPalmtop.rom/lib:/usr/lib.rom:/lib
  export LD_PRELOAD=/usr/lib/qte_fb_shim.so
  export QWS_DISPLAY=LinuxFb:/dev/fb0:0
  /usr/QtPalmtop.rom/bin/qpe -qws 2>&1 | tee /tmp/qpe.log &
  sleep 1; cat /proc/$(pgrep qpe | head -1)/maps
'

# 5. Screendump (в другом терминале):
echo "screendump /tmp/screen.ppm" | nc -U /tmp/qemu.sock
ppm=/tmp/screen.ppm
convert "$ppm" ~/Downloads/cacko-c3100/qpe-screen-new.png
```

---

---

## История сессии — 2026-05-06 (вечер: «доделывание» 3.11.3)

### Цель сессии

«Доделать 3.11.3» — закрыть открытые пункты `PATCH_QUEUE.md` (P0–P9) и
закрыть три практических блокера, которые мешали считать ядро готовым:
QPe ABI mismatch (Path A), USB‑net reset loop, suspend/resume на SD.

### Аудит PATCH_QUEUE.md vs реальное состояние source tree

После реального grep'а в `~/linux-3.11.3-borzoi/` оказалось, что
большая часть P0–P4 либо **уже применена**, либо **не нужна** в 3.11.3
mainline (т.к. описанные API уже удалены из исходников):

| Patch | Описание | Реальный статус в 3.11.3-borzoi |
|-------|----------|---------------------------------|
| P0 | zram LZO→LZ4 | ✅ применён (Kconfig + zram_drv.c) |
| P1 | borzoi.c: убрать IRQF_DISABLED | ✅ применён в `sharpsl_pm.c` (нет `borzoi.c` в 3.11) |
| P2 | borzoi.c: убрать `__devinit/__devexit` | ➖ не нужен (3.11 уже без них) |
| P3 | strict_strtol → kstrtol | ➖ не нужен (нет вхождений) |
| P4 | gpio_request_one migration | ✅ применён в `spitz.c::spitz_ohci_init` |
| P5 | spitz_battery platform_data | ➖ `drivers/power/spitz_battery.c` не существует в 3.11.3 mainline; `/proc/apm` через `sharpsl_apm_get_power_status` уже работает |
| P6 | .config slim | ✅ применён (см. ниже) |
| P7 | sharpsl_pm/spitz_pm аудит | ✅ MMC_UNSAFE_RESUME=y; deeper нужна железная диагностика |
| P9-ext | SCOOP ASIC init | ✅ уже зарегистрированы 2 SCOOP device в spitz.c (`spitz_scoop_1_setup`, `spitz_scoop_2_setup`) |
| P9 | Power button long-press | ➖ kernel путь конфликтует с уже зарегистрированным `gpio_keys` для `KEY_POWER` → реализовано в **userspace** |

**Главный вывод:** `PATCH_QUEUE.md` был написан в предположении что есть
отдельный `arch/arm/mach-pxa/borzoi.c`. В реальности 3.11.3 mainline
объединяет Spitz/Akita/Borzoi в один `spitz.c` с `machine_is_borzoi()`
ветками. Источник `borzoi.c` не существует — все правки автоматически
применены к нужным файлам через mainline cleanup.

### P6 — .config slim применён

Что было изменено относительно baseline:
- `# CONFIG_CGROUPS is not set` (было `=y`)
- `# CONFIG_SCHED_AUTOGROUP is not set` (было `=y`)
- `# CONFIG_SYSFS_DEPRECATED is not set`
- Подтверждены: `CONFIG_SLOB=y`, `CONFIG_PREEMPT=y`, `CONFIG_CC_OPTIMIZE_FOR_SIZE=y`

Не получилось:
- `CONFIG_TINY_PREEMPT_RCU` отсутствует в 3.11.3 (был удалён в v3.10).
  С `PREEMPT=y` остаётся только `TREE_PREEMPT_RCU=y`. Не блокер.

Артефакты:
- `built-modules/zImage-3.11.3-p6slim` (2.9 MB)
- `built-modules/modules-3.11.3-p6slim.tar.gz` (3.6 MB, 445 .ko)
- `built-modules/config-3.11.3-p6slim`
- `.config.bak-pre-p6` — откат

### USB-net pxa27x_udc reset loop — НАЙДЕНА И ИСПРАВЛЕНА ПРИЧИНА

**Симптом:** после загрузки `g_ether ready`, на устройстве `usb0`
поднимается, но `pxa27x-udc: USB reset` циклически повторяется и Mac
никогда не видит CDC‑ECM device.

**Корневая причина:** `arch/arm/mach-pxa/spitz.c` **не вызывал**
`pxa_set_udc_info(...)`. Без зарегистрированного
`pxa2xx_udc_mach_info.gpio_pullup` драйвер `pxa27x_udc.c::dplus_pullup()`
никогда не управляет резистором pull‑up на D+ (GPIO 35,
`SPITZ_GPIO_USB_DEVICE`). Хост видит только электрический "висячий"
device → постоянный reset.

В `corgi.c` это правильно: `udc_info.gpio_pullup = CORGI_GPIO_USB_PULLUP;`
+ `pxa_set_udc_info(&udc_info);`. В `spitz.c` — отсутствует.

**Patch:** добавлено в `arch/arm/mach-pxa/spitz.c`:

```c
#include <mach/udc.h>

/* USB Device (gadget) — pullup GPIO 35 (Spitz/Borzoi/Akita) */
static struct pxa2xx_udc_mach_info spitz_udc_info __initdata = {
    .gpio_pullup = SPITZ_GPIO_USB_DEVICE,
};

static void __init spitz_udc_init(void)
{
    pxa_set_udc_info(&spitz_udc_info);
}

/* в spitz_init(): */
spitz_uhc_init();
spitz_udc_init();   // ← новое
```

Артефакты после применения:
- `built-modules/zImage-3.11.3-p6slim-udcfix` (2.9 MB)
- `built-modules/modules-3.11.3-p6slim-udcfix.tar.gz`

**Тест на железе:** загрузить `3.11.3-p6slim+udc + Debian armel`
из меню kexecboot, после `modprobe g_ether` Mac должен увидеть
CDC-ECM устройство БЕЗ reset loop.

### Path A — LD_PRELOAD ioctl shim для QPe готов

Реализован минимальный shim `qpe-shim/qte_fb_shim.c`:
- Перехватывает `ioctl()` на `/dev/fb*` (major=29).
- `FBIOPUT_VSCREENINFO` который fb_pxa в 3.11 отвергает (`EINVAL`) —
  shim возвращает success, подставляя кэшированные `fb_var_screeninfo`
  из предыдущего `FBIOGET_VSCREENINFO`.
- Все остальные ioctl — passthrough через прямой `syscall(SYS_ioctl, ...)`.

**Ключевое решение:** shim собран с `-nostdlib -ffreestanding`, прямые
syscalls через inline asm `svc 0`. Никаких NEEDED libraries.
**Совместим со старой Cacko glibc 2.2.2** в chroot — потому что
вообще не зависит от libc.

```
$ arm-linux-gnueabi-objdump -p qpe-shim/qte_fb_shim.so | grep NEEDED
(пусто)
$ arm-linux-gnueabi-nm -D qpe-shim/qte_fb_shim.so
00000494 T ioctl
```

Артефакты:
- `qpe-shim/qte_fb_shim.so` (5.6 KB) — сам shim
- `qpe-shim/qte_fb_shim.c` — source (~250 строк, 1 файл)
- `qpe-shim/Makefile` — `make pxa CROSS=arm-linux-gnueabi-`
- `qpe-shim/run-qpe.sh` — launcher с правильным окружением QPe
- `qpe-shim/install-on-z.sh` — деплой через ssh+scp

**Логирование:** shim пишет в `/tmp/qte_fb_shim.log` если файл
существует на старте (`touch` его в chroot).

### P9 — power button long-press через userspace

Кнопка питания на Spitz/Borzoi уже зарегистрирована в spitz.c
через `gpio_keys` как `KEY_POWER`. Параллельный kernel IRQ handler
(P9 как описан в PATCH_QUEUE) дал бы конфликт `IRQF_SHARED`.

**Решение:** userspace демон `cacko-fixes/pwrkey-longpress.sh`,
который читает `/dev/input/eventN` (auto-detect через `/sys/class/input`),
ловит `EV_KEY KEY_POWER`, и при удержании ≥5s делает `sync + reboot`,
≥10s — `echo b > /proc/sysrq-trigger`.

Авто-старт через `/etc/rc.local`. Не блокирует штатный suspend
короткого нажатия.

### P7 — suspend/resume mmc0 — диагностика отложена

Текущее состояние:
- `CONFIG_MMC_UNSAFE_RESUME=y` ✓
- `pxamci.c::pxamci_suspend/resume` существуют, вызывают
  `mmc_suspend_host/mmc_resume_host`.
- `spitz_mci_platform_data.gpio_card_detect = SPITZ_GPIO_nSD_DETECT`.

Вопрос почему `ext2 superblock I/O error` после wake — нужна
живая диагностика на железе (dmesg сразу после resume, состояние
PXA MMC clock register). Это **отдельная задача**, не блокирует
готовность 3.11.3-p6slim-udcfix.

### Артефакты этой сессии

| Файл | Размер | Назначение |
|------|--------|------------|
| `built-modules/zImage-3.11.3-p6slim-udcfix` | 2.9 MB | **Текущий рекомендованный kernel** |
| `built-modules/modules-3.11.3-p6slim-udcfix.tar.gz` | 3.6 MB | 445 .ko, depmod готов |
| `built-modules/config-3.11.3-p6slim-udcfix` | 81 KB | финальный .config |
| `qpe-shim/qte_fb_shim.so` | 5.6 KB | LD_PRELOAD shim для QPe |
| `qpe-shim/run-qpe.sh` | 1.5 KB | QPe launcher с shim'ом |
| `qpe-shim/install-on-z.sh` | 1.4 KB | деплой shim'а в /opt/cacko/ |
| `cacko-fixes/pwrkey-longpress.sh` | 4.6 KB | userspace power-button handler |
| `qpe-shim-v1.tar.gz` | 8 KB | tarball всего qpe-shim/ |
| `install-3113-p6slim-on-z.sh` | 3.2 KB | один-команда-деплой всего |
| `sd-test-boot/boot/boot.cfg` | — | обновлено: первый entry — p6slim+udc |
| `sd-test-boot/boot/zImage-3113-p6slim-udc` | — | копия kernel'а в SD boot |

### Следующие шаги для пользователя

1. Записать обновлённый `sd-test-boot/` на SD (или скопировать только
   `boot/zImage-3113-p6slim-udc` + `boot/boot.cfg`).
2. На Z: загрузиться в первый entry «3.11.3-p6slim+udc + Debian armel».
3. Удалённо запустить `bash install-3113-p6slim-on-z.sh zaurus-wifi`
   — поставит kernel+modules+shim+pwrkey разом.
4. После reboot:
   - `modprobe g_ether` → проверить, что Mac видит CDC‑ECM
     **без reset loop** (это валидация UDC fix'а).
   - `chroot /opt/cacko /usr/local/bin/run-qpe.sh` → должен пройти
     mode-set (shim соврёт ядру). Параллельно:
     `tail -f /opt/cacko/tmp/qte_fb_shim.log`.

---

## История сессии — 2026-05-05 (вечер)

### Что подтвердили на железе

- `Linux 3.11.3-c3x00` грузится на реальном `SL-C3100/Borzoi` до root shell с SD rootfs (`/dev/mmcblk0p2`).
- Старый пункт меню с `root=LABEL=ROOTFS` был проблемой. В новых образах первая строка `kexecboot` переведена на явный:
  `root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait`.
- Suspend/resume на `3.11.3` с rootfs на SD пока **небезопасен**:
  после wake-up теряется `mmc0`, и `ext2` на `mmcblk0p2` начинает сыпать `I/O error to superblock`, `Cannot read block bitmap`, `ext2_get_inode`.

### Что сделали по USB gadget (`3.11.3`)

- Исправили модульный набор `3.11.3` так, чтобы `g_ether`, `pxa27x_udc`, `libcomposite` и связанные gadget-модули вообще грузились без `Invalid module format`.
- Проверили на устройстве:
  `usb0` поднимается, получает `192.168.2.2`, `g_ether ready` виден в логах.
- Протестировали несколько вариантов USB networking для Mac:
  - обычный `usbnetfix`
  - `macecm`
  - `gadgetonly`
  - `ecmonly`
- Главный наблюдаемый симптом на железе:
  после инициализации `g_ether` контроллер уходит в цикл
  `pxa27x-udc pxa27x-udc: USB reset`.
- На Mac при этом не появляется рабочий USB Ethernet интерфейс; максимум виден неактивный кандидат (`en7`) и incomplete ARP.

### Что выяснили технически по USB

- Старый рабочий `Cacko 1.23 / 2.4.20` использовал **не** современный `g_ether`, а старый стек:
  `CONFIG_USBD_NET` + `CONFIG_USBD_NET_MDLM`, который Linux-хост понимал через `usbnet/zaurus`, а macOS — нет.
- В `3.11.3` долго мешала скрытая проблема сборки:
  `g_ether` продолжал тянуть `RNDIS`, даже когда `.config` уже был переключён на ECM-only.
- Причина: для этого дерева нужно обновлять конфигурацию через `make silentoldconfig`, а не через `oldconfig`, иначе `include/generated/autoconf.h` и `include/config/auto.conf` оставались со старым `CONFIG_USB_ETH_RNDIS=y`.
- После исправления сборочного процесса удалось получить **чистый ECM-only** вариант:
  зависимость `g_ether.ko` в архиве стала:
  `u_ether.ko libcomposite.ko udc-core.ko`
  без `u_rndis.ko` и `usb_f_rndis.ko`.
- Несмотря на это, цикл `USB reset` на Mac полностью не исчез; значит текущий блокер уже ниже сетевого уровня, на стыке `pxa27x_udc` и USB enumeration с macOS.

### Что сделали по Wi‑Fi (`3.11.3`)

- Подтвердили, что Wi‑Fi в старых ручных сборках действительно работал, а текущая поломка не "историческая", а сборочная.
- На устройстве `hostap_cs` падал с:
  `please compile with -fno-common` / `Invalid module format`.
- Разобрали причину:
  это сообщение печатает `kernel/module.c`, когда в `.ko` есть `SHN_COMMON` symbols.
  То есть такие модули были собраны **с** `-fcommon` и потому отвергались загрузчиком модулей.
- Пересобрали без `COMMON`-символов следующие модули `3.11.3`:
  - `drivers/net/wireless/hostap/hostap.ko`
  - `drivers/net/wireless/hostap/hostap_cs.ko`
  - `net/wireless/lib80211.ko`
  - `net/wireless/lib80211_crypt_wep.ko`
  - `net/wireless/lib80211_crypt_tkip.ko`
  - `net/wireless/lib80211_crypt_ccmp.ko`
  - `net/wireless/cfg80211.ko`
  - `net/rfkill/rfkill.ko`
  - `net/ipv6/ipv6.ko`
- Добавили helper:
  `/usr/local/bin/wifiup`
  который делает `modprobe rfkill/lib80211/hostap/hostap_cs`, затем `ifup wlan0` или `wopen Home_guest`.

### Что сделали по `2.6.32`

- Появился новый production-комплект под реальный `SL-C3100/Borzoi`:
  - `built-modules/zImage-2.6.32-headfix-0003-device`
  - `built-modules/modules-2.6.32-headfix-0003-device.tar.gz`
  - `built-modules/config-2.6.32-headfix-0003-device`
  - `built-modules/kexecboot-2.6.32-headfix-0003-device-bootbundle.tar.gz`
- Этот комплект рассматривается как новый baseline для реального железа вместо старых debug/debugll вариантов.
- В новый комбинированный SD-образ добавлены явные `kexecboot` entries:
  - `Debian armel + 2.6.32-headfix-0003-device`
  - `2.6.32-headfix-0003-device smoketest (init=/bin/sh on Cacko mtd2)`
  - `2.6.32-headfix-0003-device + Cacko mtd2 + cacko-surgery`

### Новые артефакты, собранные в эту сессию

- `build_3113_gadgetonly_in_vm.sh`
- `package_3113_ecmonly_in_vm.sh`
- `package_3113_wifi_2632_prod_in_vm.sh`
- `patch_2632_device_image.sh`
- `sd-final-3.11.3-gadgetonly.img.gz`
- `sd-final-3.11.3-ecmonly.img.gz`
- `modules-3.11.3-ecmonly.tar.gz`
- `modules-3.11.3-ecmonly-wififix.tar.gz`
- `sd-final-3.11.3-ecmonly-wififix-2632prod.img.gz`

### Текущий рекомендованный образ

- Для следующего железного прогона использовать:
  `sd-final-3.11.3-ecmonly-wififix-2632prod.img.gz`

Он содержит одновременно:
- `3.11.3` с исправленной первой строкой меню
- обновлённые `Wi‑Fi` модули
- helper `wifiup`
- production `2.6.32-headfix-0003-device` в меню

### Следующие практические шаги

- Сначала попробовать на этом образе `3.11.3` + `wifiup` и получить вход по Wi‑Fi.
- После этого отдельно прогнать `2.6.32-headfix-0003-device`:
  - Debian rootfs entry
  - smoketest на `mtd2`
- USB gadget на `3.11.3` считать **не закрытым**: сеть с Mac пока не заведена, хотя `ECM-only` стек уже собран корректно.

---

## История сессии — 2026-05-06 (QPe / Cacko userspace)

### Что подтвердили

- `Wi-Fi` на устройстве поднят, SSH доступ есть через `192.168.4.191`.
- `inittab` восстановлен, `tty1 getty` снова жив.
- `chroot /opt/cacko/` сохранён на месте и остаётся доступен для экспериментов.
- `OABI_COMPAT` в `3.11.3-c3x00` действительно работает:
  Cacko `OABI` userspace внутри `chroot` стартует.
- `ld-linux.so.2` (OABI dynamic linker) успешно разрешает зависимости `QPe`:
  - `libqpe.so.1`
  - `libqte.so.2`
  - `libsl.so.1`
  - `libzdtm.so.1`
  - `libjpeg.so.62`
  - `libcrypt`, `libm`, `libc`, `libdl`
- Бинарь `qpe` стартует как процесс, проходит dynamic loading, чтение конфигов и разбор аргументов.
- `/dev/fb0` физически работает:
  framebuffer доступен ядру и принимает запись (`480x640`, portrait, `16bpp`).
- `chroot`-окружение доведено до рабочего состояния:
  - библиотеки — реальные ELF, не битые symlink'и
  - `/etc` → symlink на `/home/etc`
  - `/tmp` и `/var` выведены наружу

### Где упёрлись

- Основной блокер — не `OABI`, не `ld.so` и не `fb0` как таковой.
- Упираемся в несовместимость `Qt/Embedded 2.3.2` (эпоха 2003) с framebuffer ioctl ABI современного `Linux 3.11.3 fb_pxa`.
- При попытке запуска `QPe` один из framebuffer mode-setting ioctl (`FBIOPUT_VSCREENINFO` или близкий к нему) возвращает `EINVAL`.
- Были проверены варианты:
  - `QWS_DISPLAY=:0`
  - `QWS_DISPLAY=Transformed:Rot270:0`
  - `QWS_DISPLAY=Transformed:Rot270:Vga:0`
  - `QWS_DISPLAY=LinuxFb:/dev/fb0:0`
  - kernel-side rotation через `/sys/class/graphics/fb0/rotate`
- Все варианты упираются в тот же `ioctl: Invalid argument`.
- `strace` на устройстве на момент теста отсутствует, поэтому точный номер упавшего ioctl пока не зафиксирован.

### Вывод

- `QPe` на `3.11.3` **механически возможен**:
  userspace жив, `OABI` работает, зависимости закрыты, framebuffer есть.
- Но `Qt2 / QWS / fb_pxa` ABI уже не совпадает настолько, что GUI не проходит инициализацию дисплея.
- Это уже отдельная исследовательская задача, а не "доложить ещё пару библиотек".

### Вероятные пути дальше

1. Загрузить родной `2.4.20` kernel (`zImage-2420`) и проверить, стартует ли `QPe` там в штатном окружении.
   Это лучший контрольный тест, потому что именно под этот ioctl ABI `Qt 2.3.2` и писался.
2. Поставить `strace` на текущий Debian/3.11.3 и точно поймать, какой именно framebuffer ioctl валится.
   Это лучший путь, если цель — именно заставить `QPe` жить на `3.11.3`.
3. Пересобирать `Qt/Embedded 2.3.x` под новые framebuffer headers.
   Это большой объём работы и не первый следующий шаг.
4. Смотреть в сторону `OPIE`, если нужен не исторический `QPe`, а практический GUI на новом ядре.

### Рекомендация

- Следующим шагом сначала сделать короткий контрольный прогон на `2.4.20`.
- Если `QPe` оживает там, это окончательно подтверждает, что проблема именно в `Qt2 framebuffer ioctl ABI` против `3.11.3`, а не в нашем `chroot/OABI` слое.

---

## Железо

- **Sharp Zaurus SL-C3100 ("borzoi"):** PXA270 ARMv5TE @ 416 MHz, 64 MB RAM, 128 MB NAND, 4 GB microdrive (IDE)
- **QEMU машина:** `qemu-system-arm -M borzoi`
- **Machine ID:** 831 (0x33F) — подтверждено совпадение QEMU ↔ kernel (`r1=831` при kexec)
- **Слоты расширения:** CF + SD, оба рабочие

### NAND layout (подтверждено из DBK header)

| mtd | МБ | Имя | Содержимое |
|-----|----|-----|------------|
| mtd0 | 6.7 | Filesystem | вспомогательный FS |
| mtd1 | 7.0 | smf | kernel + initrd (Sharp container, `[I]JFFS2TOP:`) |
| mtd2 | 32 | root | JFFS2 r/w rootfs |
| mtd3 | 88 | home | NAND home |

**Важно:** `/opt/QtPalmtop` живёт на microdrive (`/dev/hda`), **не** в NAND. В NAND backup (`SYSTC310-CACKO-FRESH.DBK`) QPe **отсутствует**.

---

## Файлы на Маке (`~/Downloads/cacko-c3100/`)

### Ядра (готовые бинари в `built-modules/`)

| Файл | Размер | Статус | Описание |
|------|--------|--------|----------|
| `zImage-3.11.3-fpe` | ~3.0 MB | ✅ **РАБОЧИЙ** | OABI_COMPAT+NWFPE+REL32+ZSMALLOC+fno-pic fix |
| `zImage-3.11.3-final` | — | ✅ | Аналог fpe, финальный вариант |
| `zImage-3.11.3-oabi` | — | ⚠️ | Без REL32 fix |
| `zImage-3.11.3-rel32fix` | — | ✅ | С REL32 patch |
| `zImage-2.6.32` | 1.91 MB | ⚠️ QEMU crash | Все драйвера, borzoi-full |
| `zImage-2.6.32-slim` | 1.82 MB | ⚠️ QEMU crash | Обрезанный + libertas |
| `zImage-2.6.32-optimized` | — | ⚠️ QEMU crash | С оптимизациями |
| `zImage-2632-with-2621-head` | — | 🧪 experimental | 2.6.32 с 2.6.21 entry point |

### Модули

| Файл | Содержимое |
|------|------------|
| `modules-3.11.3-final.tar.gz` | .ko для 3.11.3-final |
| `modules-3.11.3-oabi.tar.gz` | .ko для 3.11.3-oabi |
| `modules-2.6.32-borzoi-slim.tar.gz` | 134 .ko для 2.6.32-slim |
| `modules-2.6.32-optimized.tar.gz` | .ko для оптимизированного 2.6.32 |

### SD образы (готовые к записи)

| Файл | Описание |
|------|----------|
| `sd-test-boot/` | **Текущий рабочий образ**: kexecboot + boot.cfg |
| `sd-test-boot/boot/boot.cfg` | Конфиг kexecboot (обновлён, есть entries для 3.11.3 и 2.6.32) |
| `sd-final.img.gz` | Финальный SD образ |
| `sd-final-2.6.32-optimized.img.gz` | SD с 2.6.32-optimized |
| `sd-recovery-dbk/` | Recovery через SERVICE menu (NAND restore) |
| `sd-update-kexecboot/` | Установка kexecboot |
| `sd-update-slim/` | Переустановка стока Cacko |

### Rootfs / userspace

| Файл/папка | Содержимое |
|------------|------------|
| `SYSTC310-CACKO-FRESH.DBK` | NAND backup 132 MB: kernel+rootfs, **НЕ** содержит /opt/QtPalmtop |
| `cacko-oabi-rootfs/` | Cacko OABI userspace извлечён из initrd.bin (bash 3.00, busybox 0.60.4, glibc 2.2.2) |
| `cacko-extracted/` | initrd.bin распакованный (~36 MB) + tools.tar + updater.sh |
| `qemu-debian-rootfs.img` | 1.9 GB Debian Squeeze + `/opt/cacko` chroot с OABI userspace |
| `debian-armel-squeeze-borzoi-configured.tar.gz` | Debian armel + wifi-hook + swap fixes |

### Инструменты

| Файл | Описание |
|------|----------|
| `run-qemu-borzoi.sh` | Запуск QEMU (режимы: cacko, debian, help) |
| `write-sd-zaurus.sh` | Запись SD образа |
| `kernel-2.6.32.config` | .config для 2.6.32 |
| `kernel-2.6.32-config-fixes.sh` | Скрипт применения фиксов конфига |
| `modules-load.sh` | Скрипт загрузки модулей |

### Документация (все .md файлы)

| Файл | Содержимое |
|------|------------|
| `MEMORY.md` | **Этот файл** — главный контекст проекта |
| `PATCH_QUEUE.md` | Очередь патчей P0–P9 для 3.11.3 (детальные diff'ы) |
| `PORT_ROADMAP.md` | Дорожная карта порта: статус каждого драйвера |
| `TOOLCHAIN_ANALYSIS.md` | Анализ toolchain, причины краша в QEMU |
| `KNOWLEDGE_BASE.md` | Kernel config, hardware facts, WiFi workaround |
| `GUI_AUDIT.md` | Аудит GUI стека Cacko, источники QPe/OPIE |
| `FLASH_GUIDE.md` | Инструкция прошивки, инвентарь артефактов |
| `VM_ACCESS.md` | Доступ к Parallels VM (SSH, prlctl, shared folder) |
| `BATTERY_HARDWARE.md` | Анализ батарейного железа (MAX1111, NTC, SCOOP GPIO) |
| `MAC_USBNET_SETUP.md` | Настройка USB networking Mac ↔ Zaurus |

---

## Parallels VM (среда сборки)

- **VM:** Debian GNU Linux 12.6 ARM64
- **IP:** `10.211.55.4` (Parallels NAT, постоянный)
- **User:** `parallels` / sudo пароль `123wert`
- **Toolchain:** `/bin/arm-linux-gnueabi-gcc 12.2.0`
- **Kernel sources:** `/home/parallels/linux-2.6.32/`
- **Shared folder:** VM `/media/psf/zaurus/` ↔ Mac `~/Downloads/cacko-c3100/`

```bash
# Доступ к VM с Mac
ssh parallels@10.211.55.4
prlctl exec "Debian GNU Linux 12.6 ARM64" "ls /media/psf/zaurus/"

# Сборка ядра в VM
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- \
     KCFLAGS="-fcommon -fgnu89-inline" \
     zImage modules -j4 2>&1 | tee build.log
```

### Топология SSH к Zaurus

```
Mac  ──ssh──> Parallels VM (10.211.55.4) ──USB-net──> Zaurus (192.168.129.201)
```
`~/.ssh/config`: `Host zaurus` использует `ProxyJump zaurus-vm`. Требует:
1. Parallels VM запущена
2. USB sync-кабель подключён
3. Parallels захватил USB-устройство (Devices → USB → Sharp Zaurus)
4. Zaurus включён с активным USB gadget

---

## Статус ядер

### Linux 3.11.3-fpe ✅ ГОТОВ К ТЕСТАМ НА ЖЕЛЕЗЕ

- ✅ Загружается в QEMU borzoi
- ✅ `CONFIG_OABI_COMPAT=y` + `CONFIG_FPE_NWFPE=y` — Cacko OABI бинари работают через chroot
- ✅ zram swap работает (исправлен GOT bug: `-fno-pic` в `arch/arm/Makefile`)
- ✅ R_ARM_REL32 patch в `arch/arm/kernel/module.c`
- ✅ boot.cfg в `sd-test-boot/` содержит entry для этого ядра
- ❌ `/opt/QtPalmtop` / QPe — не установлен (живёт на microdrive, не в NAND backup)

**Применённые патчи к 3.11.3:**
1. R_ARM_REL32 в `arch/arm/kernel/module.c`
2. `CONFIG_FPE_NWFPE=y` + `CONFIG_FPE_NWFPE_XP=y`
3. `CONFIG_ZSMALLOC=y` (built-in для zram)
4. `KBUILD_CFLAGS += -fno-pic` в `arch/arm/Makefile` (GOT fix)
5. LZO→LZ4 в zram (P0 — статус в PATCH_QUEUE: ещё не применён)

### Linux 2.6.32 ✅ QEMU РАБОТАЕТ (headfix-0003-device)

- ✅ **QEMU boot:** `zImage-2.6.32-headfix-0003-device` проходит до VFS panic (нужен `root=`)
- ✅ GCC 12 patches применены (`compiler-gcc`, `-fcommon`, `-fgnu89-inline`, `__asmeq`)
- ✅ `boot.cfg` обновлён — kexecboot показывает 2.6.32 в меню
- ✅ `run-qemu-borzoi.sh 2632-sh` — новый режим для QEMU теста
- ⏳ Тест на реальном железе — следующий шаг

**Реальная причина краша (ИСПРАВЛЕНО):** НЕ SCOOP driver, а `arch/arm/boot/compressed/head-sharpsl.S`:
```asm
mov  r1, #0x10000000   ; TC6393 base (Tosa detection)
ldrh r3, [r1, #8]      ; читает 0x10000008 — этого адреса НЕТ в QEMU borzoi
```
Это MMIO probe для автодетекта Tosa. Адрес `0x10000008` (TC6393) не эмулируется → rejected
→ data abort ДО того как MMU/exception tables готовы → recursive abort в high-vectors.

**Исправление:** патч `0001-sharpsl-trust-bootloader-machine-id.patch` — если `r7` содержит
известный SharpSL machine_id (в т.ч. borzoi=831), доверяем ему и пропускаем MMIO probe.
Патч `0003-arm-drop-gnu-build-id-notes.patch` — убирает `.note.gnu.build-id` смещение.

**SCOOP в QEMU:** эмулируется (`0x10800000` + `0x08800040` ✅ по STATUS.md). Драйвер
`arch/arm/common/scoop.c` проберётся нормально — может дать неверные начальные GPIO
состояния, но НЕ крашится.

**Для QEMU запуска:**
```bash
./run-qemu-borzoi.sh 2632-sh   # init=/bin/sh, быстро
./run-qemu-borzoi.sh 2632      # полный /sbin/init
# ВАЖНО: root=/dev/hda (CONFIG_IDE=y, НЕ /dev/sda как в 3.11.3!)
```

---

## QPe / /opt/QtPalmtop — РЕШЕНО (2026-05-06)

**Статус:** ✅ полные QPe binaries для SL-C3100 на хосте.

Источник: `https://katastrophos.net/zaurus/mirrors/cacko/cacko/source/c8x0-rootfs.public.1.23.tar.bz2` (47 MB) — public Cacko sources содержат `SL-C3100/root_cramfs/usr/QtPalmtop.rom/` с полным набором binary+lib+plugins.

**Готовый chroot-комплект:** [`cacko-qpe-chroot.tar.gz`](cacko-qpe-chroot.tar.gz) — 34 MB, развёрнутый в `cacko-qpe-chroot/`. Содержит:
- Cacko OABI base (`/lib/ld-2.2.2.so`, `/lib/libc-2.2.2.so`, `/bin/bash`, `/bin/busybox`)
- `/usr/QtPalmtop.rom/` — `qpe`, `libqpe.so.1.5.0`, `libqte.so.2.3.2`, `libsl.so.1.1.0`, `libdb.so`, `libzdtm.so`, plugins (datebook, qtmail, appearance, qinstall, etc.)
- `/home/QtPalmtop/` template
- `/opt/QtPalmtop → /home/QtPalmtop` symlink

**Дополнительные источники на хосте:**
- `c8x0-rootfs.public.1.23.tar.bz2` (47 MB) — полные SL-C700/C3100/C3200 source rootfs
- `SL-C3100-Qtopia-1.23-1029311005.zip` (33 MB) — Sharp ROM image (запакованный)
- `SL-C3100-Qtopia-1.23-lite-1539311005.zip` (20 MB) — lite вариант
- `cacko-1.23-kernel-2.4.20.tar.gz` (38 MB) — kernel source
- `qpe-mtd3-full.tar.gz` (563 KB) — customization layer с реального устройства (mtd3 home jffs2)
- `qtpalmtop-mtd3-home.tar.gz` (96 KB) — только QtPalmtop из mtd3
- `feed-cacko-help_1.22-2_arm.ipk`

**Запуск (план):**
```
# на Z в Debian armel (с 3.11.3-fpe kernel + OABI_COMPAT):
mkdir -p /opt/cacko
tar xzf /tmp/cacko-qpe-chroot.tar.gz -C /opt/cacko --strip-components=1
mount --bind /dev /opt/cacko/dev
mount --bind /proc /opt/cacko/proc
mount --bind /sys /opt/cacko/sys
chroot /opt/cacko /usr/QtPalmtop.rom/bin/qpe
```

Требуется: framebuffer работает (CONFIG_FB_PXA=y подтверждено), touchscreen (`ads7846` загружен), OABI_COMPAT в kernel (3.11.3-fpe ✓).

---

## Старая запись (оставлена для контекста)

QPe изначально живёт на microdrive (HDD), не в NAND. `SYSTC310-CACKO-FRESH.DBK` не содержит `/opt/QtPalmtop`.

### Источники QPe (приоритет)

1. **Online mirrors (попробовать первыми):**
   - `https://storage.atari-source.org/atari/mirrors/zaurus/www.zaurus.org.uk/download/cacko/`
   - `https://www.katastrophos.net/zaurus/mirrors/`
   - Там есть IPK пакеты: `qpe`, `libqpe`, `libqte` + ROM images
2. **С живого Zaurus'а** (если удастся загрузить в Cacko):
   ```bash
   tar czf /mnt/sd/qtpalmtop.tar.gz /opt/QtPalmtop
   ```
3. **IPK пакеты:** `ipkg install qpe libqpe libqte` из Cacko feed
4. **ROM installer:** содержит `opt.tar.gz` с microdrive содержимым

### GUI стек Cacko (что нужно)

```
QPE (Qtopia PDA Edition) — shell + launcher + taskbar
  libqpe.so · libqtopia.so · Qt/Embedded 2.3.x (libqte)
    ↓ QWS (Qt Window System, без X11)
  matchbox-window-manager (LGPL, доступен!)
    ↓ /dev/fb0 (CONFIG_FB_PXA)
  pxafb framebuffer · LCD 640×480 · tslib (тачскрин)
```

**Открытая альтернатива:** OPIE — форк Qtopia GPL (`github.com/opieproject/opie`), API совместим.

---

## Очередь патчей (PATCH_QUEUE.md)

Все патчи для linux-3.11.3. Статус: **все pending** (ни один не применён к исходникам).

| ID | Приоритет | Статус | Название | Время |
|----|-----------|--------|----------|-------|
| P0 | КРИТИЧНО | `[ ]` | zram: LZO → LZ4 | 0.5h |
| P1 | КРИТИЧНО | `[ ]` | borzoi.c: убрать IRQF_DISABLED | 2h |
| P2 | КРИТИЧНО | `[ ]` | borzoi.c: убрать __devinit/__devexit | 1h |
| P3 | КРИТИЧНО | `[ ]` | borzoi.c: strict_strtol → kstrtol | 0.5h |
| P4 | КРИТИЧНО | `[ ]` | borzoi.c: gpio_request_one migration | 1h |
| P5 | ВЫСОКИЙ | `[ ]` | spitz_battery platform_data (батарея) | 4h |
| P6 | СРЕДНИЙ | `[ ]` | .config оптимизации (SLOB/-Os/PREEMPT) | 1h |
| P7 | ВЫСОКИЙ | `[ ]` | sharpsl_pm / spitz_pm — PM драйвер | 3.5h |
| P9-ext | ВЫСОКИЙ | `[ ]` | SCOOP ASIC init и порядок init | 0.75h |
| P9 | ВЫСОКИЙ | `[ ]` | Power button long-press → reboot | 1h |

**Порядок применения:** P1+P2+P3+P4 → P6 → P0 → P5 → P7 → P9-ext → P9

**Итого: ~15.75 часов.** Детальные diff'ы с кодом — в `PATCH_QUEUE.md`.

---

## Toolchain

| Параметр | Значение |
|----------|----------|
| Компилятор | `arm-linux-gnueabi-gcc 12.2.0 (Debian 12.2.0-14)` |
| ABI | EABI5 |
| Poky оригинал | GCC 4.1.2 / EABI4 (совместимо) |
| Build флаги | `KCFLAGS="-fcommon -fgnu89-inline"` |
| Применённые патчи | `compiler-gcc{5..15}.h` stubs, `__asmeq → ""`, `defined(@val) → @val` в timeconst.pl |

**На Маке нет ARM toolchain.** Все сборки — в Parallels VM.

---

## Boot path (реальное железо)

```
Sharp ROM → kexecboot (SD Card) → kexec → наш kernel
kexec: r0=0, r1=831 (machine_id borzoi), r2=atags_ptr
```

Sharp ROM **не** настраивает железо для нашего ядра — SCOOP и периферию инициализирует само ядро. Kexecboot: greguu r0 May2017.

### Команды QEMU

```bash
# Запуск с Cacko OABI chroot
./run-qemu-borzoi.sh cacko
# После login: chroot /opt/cacko /bin/bash

# Справка по режимам
./run-qemu-borzoi.sh help
```

---

## Критический kernel config (ключевые опции)

```kconfig
CONFIG_MACH_BORZOI=y          # сама плата SL-C3100
CONFIG_MACH_SPITZ=y           # sister model, общий код
CONFIG_OABI_COMPAT=y          # Cacko OABI userspace через compat
CONFIG_FPE_NWFPE=y            # эмуляция FPU для OABI (libm, Qtopia)
CONFIG_DEVTMPFS_MOUNT=y       # автомонтирование /dev без devfs
CONFIG_BLK_DEV_IDECS=y        # microdrive через legacy IDE-CS
CONFIG_TOUCHSCREEN_ADS7846=y  # тач (НЕ corgi_ts/ucb1400)
CONFIG_FB_PXA=y               # LCD framebuffer 640×480
CONFIG_USB_GADGET_PXA27X=y    # UDC (НЕ PXA25X!)
CONFIG_USB_ETH=m              # g_ether → CDC-ECM + RNDIS
CONFIG_SHARPSL_PM=y           # Sharp PM + APM emulation
CONFIG_IWMMXT=n               # ⚠️ ВЫКЛЮЧИТЬ — нестабильно на C3100 ревизиях
CONFIG_ZRAM=m                 # zram swap (после P0: LZ4)
```

---

## Battery hardware (BATTERY_HARDWARE.md)

- **MAX1111:** 8-ch 8-bit SPI ADC, CS → GPIO 20, bus SPI CS1
  - CH2: температура батареи (NTC термистор, управляется через SCOOP PA19)
  - CH4: напряжение батареи (0–255 → 0–4200 мВ)
  - CH6: детект AC адаптера
- **Батарея EA-BL08:** пассивная Li-Ion (НЕ 1-Wire, НЕ DS2760), 4 контакта (B+, B−, T-термистор, ID)
- **SCOOP GPIO:** `SCP_ADC_TEMP_ON` (PA19) — включает делитель перед ADC замером температуры

---

## WiFi workaround (KNOWLEDGE_BASE.md)

WL-1100CF Prism2 не переживает hardware suspend. APM hook:

```sh
# /etc/apm/event.d/wifi-hook (уже в debian-armel-squeeze-borzoi-configured.tar.gz)
case "$1" in
    suspend|hibernate) cardctl eject 0 ;;
    resume|thaw)       cardctl insert 0; sleep 2
                       killall -HUP wpa_supplicant 2>/dev/null ;;
esac
```

---

## Что делать дальше (приоритет)

### СЕЙЧАС (ближайшие сессии)

1. **Достать QPe/QtPalmtop** — скачать IPK с atari-source.org или katastrophos.net
2. **Тест 2.6.32 на реальном железе** — SD с boot.cfg готова, SCOOP реальный → должно работать
3. **Установить QPe через ipkg** в rootfs (как только получим пакеты)

### ЗАТЕМ (после QPe)

4. Применить P1–P4 к исходникам 3.11.3 (механические API fixes, ~4.5ч)
5. Применить P7 (sharpsl_pm) — suspend/resume на 3.11.3
6. Применить P9-ext (SCOOP init) + P9 (power button reboot)
7. Применить P5 (battery via /sys/class/power_supply/)
8. Собрать финальный SD image с полным GUI

### НИЗКИЙ ПРИОРИТЕТ

- P6 (.config оптимизации — SLOB, -Os, PREEMPT)
- P0 (zram LZ4 — уже почти работает, minor)

---

## Источники пакетов Cacko

- `https://storage.atari-source.org/atari/mirrors/zaurus/www.zaurus.org.uk/download/cacko/`
- `https://www.katastrophos.net/zaurus/mirrors/`
- `https://sourceforge.net/projects/qtopia-gpl/` (GPL Qtopia исходники)
- `https://github.com/opieproject/opie` (OPIE — открытый Qtopia fork)
- `https://internet archive` → sharp-zaurus-collection (IPK + часть исходников)

---

_Сессионный контекст: проект активен с 2026-05-05. Все патчи описаны в PATCH_QUEUE.md, статус железа и конфигов — в KNOWLEDGE_BASE.md, доступ к VM — в VM_ACCESS.md._

---

## Update 2026-05-07 (вечер) — 2.6.32 pata_pcmcia build

### Корневая причина VFS panic (ide-cs → pata_pcmcia)

`zImage-2.6.32-headfix-0003-device` доходит до VFS но падает с
`Cannot open root device "hda"`. Диагноз (DIAGNOSIS_2632_IDE.md):

- `ide-cs` не биндится к QEMU CF-слоту — QEMU не эмулирует `CIS CISTPL_FUNCID=4`
- `pata_pcmcia` (libata) работает с тем же QEMU borzoi: более широкий
  matching, fallback для CF без полного CIS — **как в 3.11.3**

### Что было подготовлено

Все патчи и скрипты для перехода с `ide-cs` → `pata_pcmcia`:

| Файл | Назначение |
|------|-----------|
| `patches/kernel-2.6.32/0007-config-ide-to-pata-pcmcia.sh` | Переключение .config: IDE=n, ATA=y, PATA_PCMCIA=y |
| `patches/kernel-2.6.32/0007-spitz-include-pxa2xx-gpio-for-pcmcia-mode-setup.patch` | spitz.c: добавить `#include <mach/pxa2xx-gpio.h>` |
| `patches/kernel-2.6.32/0008-pata-pcmcia-gcc12-compat.patch` | pata_pcmcia.c: `#include <linux/bitops.h>` + PCMCIA_RELEASE_CONF_IRQ macro |
| `build-2632-pata-in-vm.sh` | Сборка через SSH в VM (оригинальный) |
| `build-2632-pata-final.sh` | Уточнённый скрипт: проверки + модули + правильный порядок патчей |

**Важно:** `built-modules/config-2.6.32-headfix-0003-device` уже содержит
`PATA_PCMCIA=y` и `# CONFIG_IDE is not set` — config был обновлён ранее,
но бинарник `zImage-2.6.32-pata` ещё не собирался.

В `run-qemu-borzoi.sh` уже добавлены режимы `2632-pata` и `2632-pata-sh`.

### Патчи в VM (состояние на 2026-05-07)

| Патч | Статус в VM sources |
|------|---------------------|
| 0001 sharpsl trust bootloader machine-id | ✅ applied (headfix-0003) |
| 0002 head debug io no clobber high vectors | ✅ applied |
| 0003 arm drop gnu build-id notes | ✅ applied |
| 0004 spitz restore pcmcia-init disable early gpio suspend | ✅ applied |
| 0005 spitz restore early hsync pm defaults | ✅ applied |
| 0006 spitz add missing pcmcia gpio mode setup | ✅ applied |
| 0007 spitz include pxa2xx-gpio | ⏳ нужно применить перед сборкой |
| 0007 config ide-to-pata-pcmcia (sh) | ✅ результат уже в config |
| 0008 pata-pcmcia gcc12-compat | ⏳ нужно применить перед сборкой |

### Команда сборки (запускать с Мака)

```bash
bash ~/Downloads/cacko-c3100/build-2632-pata-final.sh
# или вручную одной командой:
ssh parallels@10.211.55.4 bash -s << 'EOF'
cd /home/parallels/linux-2.6.32
grep -q "pxa2xx-gpio.h" arch/arm/mach-pxa/spitz.c || \
  patch -p1 < /media/psf/zaurus/patches/kernel-2.6.32/0007-spitz-include-pxa2xx-gpio-for-pcmcia-mode-setup.patch
grep -q "linux/bitops.h" drivers/ata/pata_pcmcia.c || \
  patch -p1 < /media/psf/zaurus/patches/kernel-2.6.32/0008-pata-pcmcia-gcc12-compat.patch
cp /media/psf/zaurus/built-modules/config-2.6.32-headfix-0003-device .config
yes '' | make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- oldconfig 2>&1 | tail -3
time make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- \
  KCFLAGS='-fcommon -fgnu89-inline -Wno-error -Wno-implicit-function-declaration -Wno-int-conversion -Wno-format-truncation' \
  -j4 zImage modules 2>&1 | tee /tmp/build-2632-pata.log | tail -20
cp arch/arm/boot/zImage /media/psf/zaurus/built-modules/zImage-2.6.32-pata
cp .config /media/psf/zaurus/built-modules/config-2.6.32-pata
echo "DONE: $(ls -lh /media/psf/zaurus/built-modules/zImage-2.6.32-pata)"
EOF
```

### QEMU smoke-тест

```bash
cd ~/Downloads/cacko-c3100
./run-qemu-borzoi.sh 2632-pata-sh
# или с таймаутом 90s и логом:
timeout 90 ./qemu-build/qemu-9.1.3/build/qemu-system-arm \
  -M borzoi -m 64 \
  -kernel built-modules/zImage-2.6.32-pata \
  -drive if=ide,file=qemu-debian-rootfs.img,format=raw \
  -append "console=ttyS0,115200 root=/dev/sda rootfstype=ext2 rw rootwait init=/bin/sh loglevel=8" \
  -nographic 2>&1 | tee /tmp/qemu-2632-pata.log || true
grep -E "pata_pcmcia|/dev/sda|VFS|panic|# " /tmp/qemu-2632-pata.log | head -20
```

Ожидаемый результат: `pata_pcmcia: configured port` → `/dev/sda` →
shell prompt `#`. Root device: `/dev/sda` (libata, не `/dev/hda`).

### Результат QEMU теста

⏳ **Ожидает сборки** — `zImage-2.6.32-pata` ещё не собран.
После сборки обновить эту секцию результатом `grep -E "pata_pcmcia|/dev/sda|panic" /tmp/qemu-2632-pata.log`.

---

## Update 2026-05-07 — 2.6.21 control baseline

### Почему пошли в 2.6.21

После нескольких итераций стало ясно, что `2.6.32` на реальном C3100 всё ещё уходит в ранний чёрный экран: подсветка гаснет, новых логов на LCD не видно, под фонариком остаётся старое меню `kexecboot`. Чтобы отделить проблемы `board glue` от проблем нашего современного toolchain/packaging, был собран контрольный `2.6.21`, максимально близкий к историческому Poky `blinky-3.0`.

### Найден настоящий Poky config

Найден и сохранён реальный Poky recipe/config:

- recipe: `poky-blinky/src/poky-src/meta/packages/linux/linux-rp_2.6.21.bb`
- common logic: `poky-blinky/src/poky-src/meta/packages/linux/linux-rp.inc`
- config: `poky-blinky/recipes/linux-rp-2.6.21/defconfig-spitz`

Ключевой вывод: исторический Poky `2.6.21` уже использовал

- `CONFIG_AEABI=y`
- `CONFIG_OABI_COMPAT=y`
- `CONFIG_FPE_NWFPE=y`
- `# CONFIG_DEBUG_LL is not set`

Это сильно ослабило гипотезу, что наш `2.6.32` ломается просто из-за “не тех” базовых ABI/FPU/debug опций.

### Контрольная сборка 2.6.21

Собран отдельный контрольный build:

- kernel: `codex-builds/zImage-2.6.21-poky-defconfig-control`
- config: `codex-builds/config-2.6.21-poky-defconfig-control`
- System.map: `codex-builds/System.map-2.6.21-poky-defconfig-control`
- modules: `codex-builds/modules-2.6.21-poky-defconfig-control.tar.gz`

Скрипт сборки:

- `build_poky_2621_control_in_vm.sh`

Он теперь делает не только `make oldconfig`, но и повторяет важную часть `linux-rp.inc do_configure`:

- переписывает `CONFIG_CMDLINE`
- включает `CONFIG_AEABI=y`
- включает `CONFIG_OABI_COMPAT=y`
- выключает `CONFIG_LOGO`

### Какие проблемы modern toolchain реально всплыли

При сборке `2.6.21` на Debian 12 / `gcc 12.2.0` понадобились реальные fixes:

- `scripts/mod/sumversion.c` — добавить `#include <limits.h>` (`PATH_MAX`)
- `include/asm-arm/system.h` — ослабить старый `__asmeq` check под GCC 12
- `arch/arm/nwfpe/fpa11.inl` — перевести `extern __inline__` в `static inline`
- `sound/soc/codecs/wm8750.c` — исправить `GFP_KRENEL` → `GFP_KERNEL` (это missing Poky patch `asoc_fix_typo-r0`)
- `arch/arm/kernel/sys_arm.c` — убрать `inline` с `do_mmap2`, иначе линковка
- `arch/arm/boot/compressed/Makefile` — добавить `-fno-builtin -fno-builtin-memset -ffreestanding`

Итого: современные тулзы действительно создают шум, но не делают сборку `2.6.21` невозможной.

### Что показал QEMU

Сохранены логи:

- `codex-builds/qemu-2621-poky.log`
- `codex-builds/qemu-2621-control.log`

Исторический Poky `2.6.21` и наш локально собранный `2.6.21-control` в `QEMU borzoi` ведут себя почти одинаково:

- оба поднимают `Sharp Scoop`
- оба включают `fb`
- оба проходят `PCMCIA`
- оба видят `hda` через `ide-cs`
- оба падают на `VFS: Cannot open root device "hda1"`

Это очень важный контрольный результат:

- наш современный pipeline уже умеет собирать жизнеспособный `2.6.21`
- значит основной риск `2.6.32` теперь ещё сильнее смещается в `board/platform bring-up`, а не в общий toolchain или image tooling

### Что уже выяснили по 2.6.32

Ранее для `2.6.32` уже были возвращены platform-specific куски, которые были в старых ядрах:

- `spitz_pcmcia_init()`
- `.pcmcia_init = spitz_pcmcia_init`
- временно убран ранний `gpio-keys` suspend-риск
- вручную восстановлены `PMCR/PWER/PFER/PRER/PGSR*` defaults и `gpio_direction_input(SPITZ_GPIO_HSYNC)` в `spitz.c`

Но даже после этих изменений поведение на железе у `2.6.32` пока не поменялось: всё тот же ранний чёрный экран.

### SD-образы 2.6.21

Собраны и проверены readback-style single-variant образы:

- Debian boot: `codex-builds/current-sd-2621-single-short.img.gz`
- shell debug: `codex-builds/current-sd-2621-shell.img.gz`

Оба образа содержат корректный `boot.cfg`, и теперь уже точно упаковываются **после** `umount/losetup -d`, чтобы не повторять старый баг с “грязным” образом и мусорным `boot.cfg`.

### Результат на реальном железе

`2.6.21-poky-defconfig-control` на C3100 грузится **сильно дальше**, чем `2.6.32`:

- ядро стартует
- LCD-консоль жива
- rootfs монтируется достаточно далеко для запуска userspace
- затем panic: `No init found`

Это тоже очень сильный результат:

- ранний bring-up (`kexecboot -> kernel -> LCD -> mmc/ext2`) у `2.6.21` на железе жив
- значит проблема уже не “всё чёрное и мёртвое”
- следующий шаг по `2.6.21` — debug с `init=/bin/sh`

Проверка rootfs показала:

- `/sbin/init` существует
- это `ARM EABI5` ELF
- interpreter: `/lib/ld-linux.so.3`
- `/dev/console`, `/dev/null`, `/dev/tty` на rootfs есть

Из этого следует, что panic `No init found` — это уже не тривиальное отсутствие файла.

### Чистка VM

После накопления временных raw-образов VM снова упёрлась в `100%`.

Безопасно удалены:

- временные `2.0G–2.4G` raw images в `/tmp`
- промежуточные `current-sd*`, `codex-current-sd*`, `sd-final-*`
- одноразовые unpack/root staging dirs
- старые raw `3.11` образы в `/home/parallels`
- `flash_test.bin`
- `apt` cache

Состояние после чистки:

- было: `62G / 59G / 0 avail / 100%`
- стало: `62G / 22G / 37G avail / 38%`

### Практический вывод на конец сессии

1. `2.6.21-control` стал новым рабочим hardware-control baseline.
2. Современный toolchain больше нельзя считать главным неизвестным — он уже дал живой `2.6.21`.
3. `2.6.32` по-прежнему выглядит как проблема именно `platform/board bring-up`.
4. Ближайшие полезные шаги:
   - проверить `2.6.21 shell` (`init=/bin/sh`) на железе
   - после этого продолжать сужать блокер `2.6.32` через сравнение с живым `2.6.21`

## 2026-05-07: возврат к 2.6.32 и второй баг в tooling

После того как `2.6.21-control` показал живой hardware bring-up, фокус вернули обратно на `2.6.32`.

### Новый найденный баг в наших тулсах

Кроме уже найденного бага с `gzip` до `umount`, вскрылся ещё один инструментальный дефект:

- `apply-kernel-2.6.32-qemu-fix.sh` раньше вызывал `patch -N` сразу
- на "почти патченном" дереве `patch` мог частично применить hunk #1 и при этом завалить остальные
- именно так мы получили дублированный `spitz_pcmcia_init()` в `arch/arm/mach-pxa/spitz.c`

Исправление:

- `apply-kernel-2.6.32-qemu-fix.sh` теперь сначала делает `patch --dry-run -N`
- patch применяется только если dry-run проходит целиком
- если хотя бы один hunk не совпадает, весь patch cleanly skip'ается и дерево не трогается

Это критично для воспроизводимости дальнейших `2.6.32` rebuild'ов.

### Что именно сломалось в patchset

Patch `0004-spitz-restore-pcmcia-init-and-disable-early-gpio-suspend.patch` был логически и технически кривым:

- в него случайно попали `pxa_gpio_mode(...)`, которые должны жить только в `0006`
- первый hunk имел неверный `+count`, из-за чего patch был malformed
- на уже модифицированном `spitz.c` это приводило к partial/ложному reappply

Исправлено:

- `0004` теперь снова содержит только:
  - чистый `spitz_pcmcia_init()` с `GPSR(...)`
  - `.pcmcia_init = spitz_pcmcia_init`
  - временное отключение `spitz_gpio_keys_device`
- `0006` содержит только missing `pxa_gpio_mode(...)`
- `0007` содержит только `#include <mach/pxa2xx-gpio.h>`

### Состояние рабочего дерева 2.6.32

Рабочее дерево `/home/parallels/linux-2.6.32` было восстановлено из sane-копии `linux-2.6.32-codex`, после чего:

- в `spitz.c` подтверждён ровно один `spitz_pcmcia_init()`
- включён `#include <mach/pxa2xx-gpio.h>`
- стоят:
  - `pxa_gpio_mode(GPIO48_nPOE_MD)` ... `GPIO104_pSKTSEL_MD`
  - `.pcmcia_init = spitz_pcmcia_init`
  - отключён ранний `spitz_gpio_keys_device`
  - ранние `PMCR/PWER/PFER/PRER/PGSR*` defaults и `gpio_direction_input(SPITZ_GPIO_HSYNC)` сохранены

### Новый успешный rebuild 2.6.32

После фикса tooling и patchset свежая сборка `2.6.32` снова прошла полностью.

Новые артефакты:

- `built-modules/zImage-2.6.32-headfix-0003-device` — timestamp `2026-05-07 09:33`
- `built-modules/modules-2.6.32-headfix-0003-device.tar.gz` — timestamp `2026-05-07 09:34`
- `built-modules/config-2.6.32-headfix-0003-device` — timestamp `2026-05-07 09:34`

Сборка прошла через:

- `tmp/build-2632-device-bundle.sh`
- modern toolchain `arm-linux-gnueabi-gcc 12.2`
- `KCFLAGS='-fcommon -fgnu89-inline'`

### Важное замечание по config

`kernel-2.6.32-config-fixes.sh` всё ещё автоматически переключает storage path:

- `CONFIG_IDE=y` -> `# CONFIG_IDE is not set`
- `CONFIG_ATA=y`
- `CONFIG_PATA_PCMCIA=y`
- `CONFIG_PATA_PXA=y`

Это было введено для QEMU/CF path, но для hardware bring-up C3100 это надо держать под подозрением.
На данном этапе это **не доказанный главный блокер**, но это важное отличие от Poky `2.6.21`, где был классический `IDE` path.

### Свежий SD-кандидат 2.6.32

После rebuild заново перепакован single-variant образ:

- `codex-builds/current-sd-2632-single-short.img.gz`

Это образ с:

- одним пунктом `Debian armel + 2.6.32-headfix-0003-device`
- `KERNEL=/zImage-2632`
- matching `2.6.32` modules в rootfs

### Практический вывод

Состояние на этот момент:

1. `2.6.21-control` доказал, что local pipeline + gcc12 могут дать живой hardware boot.
2. `2.6.32` больше не упирается в broken patch tooling.
3. Следующий unknown уже снова честно лежит в `2.6.32 platform/board bring-up`, а не в упаковке/patch-скриптах.

### Update 2026-05-10 - known-good baseline for Opie bring-up

Подтвержден новый рабочий hardware baseline для текущей Opie-ветки:

- SD image: `codex-builds/current-sd-2632-opie-acfix-20260510.img.gz`
- boot entry: `Debian armel + 2.6.32-opie-acfix (#39)`
- kernel file inside image: `/zImage-2632`
- kernel artifact source: `built-modules/zImage-2.6.32-opie-acfix`
- kernel md5: `3cfb9e5993dce8027c3b569a80c5dfb7`
- running kernel string: `Linux zaurus 2.6.32 #39 PREEMPT Sun May 10 11:58:29 MSK 2026 armv5tel`

Важно:

- это именно старая рабочая `current-sd` база с точечной заменой ядра и модулей на `opie-acfix`;
- это не `KSAFE` ветка и не `headfix-0003-device` образ от `2026-05-07`;
- при любых следующих экспериментах по PM, fbcon, launcher и Opie UI возвращаться нужно сначала к этому baseline.

Позднее уточнение того же дня:

- этот image подтвердился только как boot baseline;
- как полный userspace/Wi-Fi baseline он недостаточен, потому что на нем снова
  проявился старый `hostap: please compile with -fno-common`;
- для single-image возврата к последнему реально рабочему состоянию дня собран
  отдельный consolidated image:
  `codex-builds/current-sd-2632-opie-knownworking-20260510.img.gz`;
- у него kernel тот же `#39`, image md5
  `4a5ab16972c977383bf8e41a253e73e7`, а `hostap.ko` внутри подтвержден как
  fixed (`b5eb2c90bf6d7c18948f183b123e45d2`).

Отдельный список подтвержденных и неподтвержденных вариантов ведется в:

- `WORKING_VARIANTS_2026-05-10.md`

### Сравнение 2.6.21 vs 2.6.32 vs 3.11.3 (новые выводы)

По `spitz.c` и связанным драйверам подтверждено:

- `2.6.21` использует старый Sharp-specific LCD/backlight путь:
  - `spitzssp_device`
  - `corgi_ssp_set_machinfo()`
  - `spitz_bl_machinfo`
  - `corgi-bl`
  - `pxafb_lcd_power = spitz_lcd_power`
  - `set_pxa_fb_parent(&spitzssp_device.dev)`
- `2.6.32` уже переключён на новый стек:
  - `ads7846` по SPI
  - `corgi-lcd` по SPI
  - `generic_bl`
  - без `pxafb_lcd_power`
  - без `set_pxa_fb_parent()`
- Рабочий `3.11.3` использует **тот же новый класс стека**, что и `2.6.32`:
  - `ads7846` + `corgi-lcd` + `generic_bl`

Практический вывод:

- слепой backport всего старого `2.6.21` LCD/backlight пути в `2.6.32` не выглядит первым лучшим шагом;
- сначала надо вычистить явные рассинхроны между **текущим** `2.6.32 spitz.c` и его `.config`.

### Найденные config/board-file рассинхроны в 2.6.32

Подтверждено, что текущий `2.6.32 spitz.c` уже создаёт устройства нового стиля, а `.config` частично остался старым:

- `spitz.c` использует `matrix-keypad`, но `.config` имел:
  - `# CONFIG_KEYBOARD_MATRIX is not set`
  - `CONFIG_KEYBOARD_SPITZ=y`
- `spitz.c` регистрирует `leds-gpio`, но `.config` имел:
  - `# CONFIG_NEW_LEDS is not set`

Это не гарантирует починку раннего чёрного экрана само по себе, но это уже доказанные ошибки конфигурации.

Исправлено в:

- `kernel-2.6.32-config-fixes.sh`

Добавлены sanity-fixes:

- `CONFIG_KEYBOARD_SPITZ=n`
- `CONFIG_KEYBOARD_MATRIX=y`
- `CONFIG_NEW_LEDS=y`
- `CONFIG_LEDS_CLASS=y`
- `CONFIG_LEDS_GPIO=y`
- `CONFIG_LEDS_TRIGGERS=y`

### 2026-05-07 late: LCD/backlight diagnostic after hardware test

Аппаратный тест `matrixled` carrier показал:

- все 3 варианта `2.6.32` выключают подсветку/экран;
- под фонариком видно, что картинка kexecboot не просто очищается, а плавно исчезает;
- загрузочных логов после выбора пункта не видно;
- контрольный `2420 CTL` из того же carrier через kexecboot запускается, показывает Sharp splash и доходит до Cacko userspace.

Это усиливает гипотезу, что `2.6.32` забирает управление и рано выключает LCD/backlight через новый стек `corgi-lcd`/`generic_bl`, либо зависает сразу после того, как этот стек гасит BL GPIO.

Собран диагностический kernel:

- `built-modules/zImage-2.6.32-headfix-0003-device-nolcdpwr`
- `built-modules/Image-2.6.32-headfix-0003-device-nolcdpwr`
- `built-modules/modules-2.6.32-headfix-0003-device-nolcdpwr.tar.gz`

Ключевые config отличия:

- `# CONFIG_LCD_CORGI is not set`
- `# CONFIG_BACKLIGHT_GENERIC is not set`
- `CONFIG_FB_PXA_OVERLAY=y`
- сохранены `CONFIG_KEYBOARD_MATRIX=y` и `CONFIG_LEDS_GPIO=y`

При сборке зафиксирован ещё один gcc12-era риск: без `-fgnu89-inline` старый `extern inline return_address()` из `arch/arm/include/asm/ftrace.h` эмитится в `armksyms.o` и конфликтует с `return_address.o`. В `build_2632_nolcdpwr_in_vm.sh` добавлено:

- `KCFLAGS="-fgnu89-inline -fno-pic -fno-pie -fno-PIE"`

Готов тестовый SD image:

- `codex-builds/current-sd-2632-cacko-carrier-nolcdpwr.img.gz`

Проверено внутри образа:

- `/boot.cfg` текстовый и читаемый;
- пункты меню: `NOLCD SD`, `NOLCD SH`, `NOLCD NAND`, `CHAR SD`, `NOLCD IMG`, `2420 CTL`;
- rootfs содержит matching modules для `2.6.32-headfix-0003-device-nolcdpwr`;
- образ построен после явного `sync/umount/losetup -d`, не повторяет старую ошибку грязного gzip до unmount.

### 2026-05-08 early: 2.6.32 fade-out narrowed below fbcon/pxafb

Аппаратный симптом уточнён:

- после выбора `2.6.32` картинка kexecboot плавно гаснет/fade out;
- `init=/bin/sh` не помогает;
- вариант `nodetect + nofb` тоже гасит экран;
- значит первичный виновник уже не обычный `pxafb/fbcon` и не userspace init.

Проверка platform-specific ASM:

- `arch/arm/mach-pxa/sleep.S` и `standby.S` у `2.6.21` и `2.6.32` для PXA27x близки и не должны исполняться при обычном boot после kexec;
- `arch/arm/boot/compressed/head-sharpsl.S` в последних `2.6.32 nodetect` сборках не линкуется: `compressed/Makefile` переведён на `CONFIG_PXA_SHARPSL_DETECT_MACH_ID`, а эта опция выключена, как в рабочем `3.11.3`;
- следовательно, текущий fade-out почти наверняка происходит уже в `spitz.c`/SCOOP/MFP/PM init, а не в SharpSL decompressor ASM.

Собраны два A/B ядра для изоляции:

- `built-modules/zImage-2.6.32-headfix-0003-device-nopm-nofb`
  - `nofb`;
  - без ранних `PWER/PFER/PRER/PGSR0/PGSR1/PGSR2`;
  - без принудительного `gpio_direction_input(SPITZ_GPIO_HSYNC)`.
- `built-modules/zImage-2.6.32-headfix-0003-device-noscp2-nofb`
  - `nofb`;
  - без `platform_device_register(&spitzscoop2_device)`;
  - проверяет гипотезу, что probe/reset второго SCOOP меняет active-low backlight lines.

Собран короткий проверочный SD image:

- `codex-builds/sd-2632-small-pm-scoop-ab.img.gz`
- размер gzip: ~75 MiB, raw: 768 MiB;
- `boot.cfg` проверен через raw loop mount после распаковки gzip.

Пункты меню:

- `NOSCP2 SH` — тестировать первым;
- `NOPM SH` — вторым;
- `NOPM SD`;
- `NOPM IMG`;
- `2420`.

Интерпретация теста:

- если `NOSCP2 SH` не гасит экран, виноват ранний reset/probe `spitzscoop2_device` или начальное состояние `SPITZ_SCP2_BACKLIGHT_*`;
- если `NOPM SH` не гасит экран, виноваты ранние PM/PGSR/HSYNC правки;
- если оба гаснут, следующий слой для изоляции: `pxa2xx_mfp_config(spitz_pin_config)`, отдельные LCD pin mux entries и порядок `platform_add_devices()`.

Hardware result:

- `NOSCP2 SH` still fades out, so second SCOOP probe/reset is not the sole primary cause.
- `NOPM SH` turns the screen off without fade-out, so the early `PWER/PFER/PRER/PGSR*` blast affects the analog LCD/backlight fade behaviour.

New code comparison finding:

- `2.6.32 spitz_pin_config` manually lists LCD pins only through `GPIO76_LCD_PCLK`.
- working `3.11.3 spitz_pin_config` uses `GPIOxx_LCD_TFT_16BPP`, which expands to the same 16bpp LCD data pins plus `GPIO77_LCD_BIAS`.
- working `3.11.3` also includes `GPIO16_GPIO` for `SPITZ_GPIO_SYNC` and wake config on both `GPIO0` and `GPIO1`, while current `2.6.32` only had `GPIO1_GPIO | WAKEUP_ON_EDGE_RISE`.

Built next test:

- `built-modules/zImage-2.6.32-headfix-0003-device-pinfix-fb`
- changes:
  - keep SharpSL decompressor autodetect disabled;
  - remove early `PWER/PFER/PRER/PGSR*` writes;
  - remove forced `gpio_direction_input(SPITZ_GPIO_HSYNC)`;
  - add `GPIO77_LCD_BIAS`;
  - add `GPIO16_GPIO`;
  - use `GPIO0_GPIO | WAKEUP_ON_EDGE_RISE` and `GPIO1_GPIO | WAKEUP_ON_EDGE_FALL`;
  - re-enable `CONFIG_FB_PXA`, `CONFIG_FRAMEBUFFER_CONSOLE`, `CONFIG_LCD_CORGI`, `CONFIG_BACKLIGHT_GENERIC`.

Packaged image:

- `codex-builds/sd-2632-small-pinfix-fb.img.gz`
- menu:
  - `PINFB SH`
  - `PINFB SD`
  - `NOPM NOFB`
  - `PINFB IMG`
  - `2420`
- verified via decompressed raw loop mount; `boot.cfg` is readable.

### 2026-05-08 early: old 2.6.21 decompressor path and iWMMXt parity

User-side LED debug reported:

- passed `ldmia` / stack setup in the compressed kernel;
- stuck before `wont_overwrite`;
- this places the suspected failure in the zImage relocation/cache-on path, before normal `start_kernel`.

To follow the older working path without adding more LED markers, built:

- `built-modules/zImage-2.6.32-headfix-0003-device-old2621head-pinfix-fb`
- `built-modules/Image-2.6.32-headfix-0003-device-old2621head-pinfix-fb`
- `built-modules/modules-2.6.32-headfix-0003-device-old2621head-pinfix-fb.tar.gz`

Changes:

- copied `arch/arm/boot/compressed/head.S` from `2.6.21`;
- kept only mechanical 2.6.32 include/name fixes:
  - `<asm/arch/debug-macro.S>` -> `<mach/debug-macro.S>`;
  - `CONFIG_S3C2410_LOWLEVEL_UART_PORT` -> `CONFIG_S3C_LOWLEVEL_UART_PORT`;
- kept the `pinfix-fb` board changes:
  - no SharpSL decompressor autodetect;
  - no early `PWER/PFER/PRER/PGSR*` blast;
  - add `GPIO77_LCD_BIAS`;
  - add `GPIO16_GPIO`;
  - GPIO0/GPIO1 wake config like 3.11.3.

Packaged:

- `codex-builds/sd-2632-small-old2621head-pinfix.img.gz`
- menu:
  - `OLDH SH`
  - `OLDH SD`
  - `PINFB SH`
  - `OLDH IMG`
  - `2420`

QEMU sanity:

- `built-modules/zImage-2.6.32-headfix-0003-device-old2621head-pinfix-fb` boots in QEMU borzoi to `init=/bin/sh`.
- log saved: `codex-builds/qemu-2632-old2621head-pinfix.log`.
- Therefore the 2.6.21 compressed `head.S` substitution is not inherently broken.

New config parity finding:

- Poky `2.6.21 defconfig-spitz`: `CONFIG_IWMMXT=y`
- working `3.11.3-p6slim`: `CONFIG_IWMMXT=y`
- all current `2.6.32` test builds before this point: `# CONFIG_IWMMXT is not set`

This is a real PXA270 mismatch. QEMU tolerated it, but the real CPU reports iWMMXt support and both known-good kernel lines enable context switching for it.

Built next test:

- `built-modules/zImage-2.6.32-headfix-0003-device-old2621head-pinfix-iwmmxt-fb`
- `built-modules/Image-2.6.32-headfix-0003-device-old2621head-pinfix-iwmmxt-fb`
- `built-modules/modules-2.6.32-headfix-0003-device-old2621head-pinfix-iwmmxt-fb.tar.gz`

Packaged:

- `codex-builds/sd-2632-small-old2621head-iwmmxt.img.gz`
- menu:
  - `IWMX SH`
  - `IWMX SD`
  - `OLDH SH`
  - `IWMX IMG`
  - `2420`

QEMU sanity:

- `IWMX` boots in QEMU borzoi to `init=/bin/sh`;
- log saved: `codex-builds/qemu-2632-old2621head-iwmmxt.log`;
- QEMU log now says `XScale iWMMXt coprocessor detected.` instead of `detected, but kernel support is missing.`

Recommended next hardware order:

1. Test `IWMX SH`.
2. If still fade/hang, test `OLDH SH`.
3. If both still fade/hang, keep this result: decompressor old path and iWMMXt parity are not sufficient; next suspect remains the exact kexec relocation/cache environment or early PXA board power state.

Even stronger decompressor finding:

- Working `3.11.3` has a safety check before early `cache_on`: if the temporary page table would overlap the current zImage placement, it skips cache setup and marks `r4` with bit 0.
- Old `2.6.21` and `2.6.32` always execute `bl cache_on` before the `wont_overwrite` decision.
- User LED debug said the failing 2.6.32 path reaches stack setup and stops before `wont_overwrite`, which matches a possible failure inside that unconditional early `cache_on`.

Built test that skips this early cache/MMU setup unconditionally:

- `built-modules/zImage-2.6.32-headfix-0003-device-old2621head-iwmmxt-nocache-fb`
- `built-modules/Image-2.6.32-headfix-0003-device-old2621head-iwmmxt-nocache-fb`
- `built-modules/modules-2.6.32-headfix-0003-device-old2621head-iwmmxt-nocache-fb.tar.gz`

This keeps:

- old 2.6.21 compressed `head.S`;
- `CONFIG_IWMMXT=y`;
- `pinfix-fb`;
- no SharpSL decompressor autodetect;
- no LED markers.

Packaged:

- `codex-builds/sd-2632-small-old2621head-nocache.img.gz`
- menu:
  - `NOC SH`
  - `NOC SD`
  - `IWMX SH`
  - `NOC IMG`
  - `2420`

QEMU sanity:

- `NOC` boots in QEMU borzoi to `init=/bin/sh`;
- log saved: `codex-builds/qemu-2632-old2621head-nocache.log`.

Recommended next hardware order is now:

1. `NOC SH` first.
2. If it still fades/hangs, `IWMX SH`.
3. Then `OLDH SH`.

kexecboot note:

- OpenEmbedded Layer Index still shows `kexecboot` version `0.6`, with modern branches using `0.6+git`.
- There does not appear to be a newer numbered release than 0.6; the maintained path is the git recipe from `meta-initramfs`.
- Source/reference checked: <https://layers.openembedded.org/layerindex/recipe/43018/>

### 2026-05-08 early: cache_clean_flush isolated on real PXA270

Hardware tests narrowed the 2.6.32 silent/fade failure further:

- `NOC SH` result: backlight off, framebuffer image stays. This is progress compared to previous fade-out: skipping early `cache_on` changes the failure mode.
- Separate LED-marker path reported: GREEN only, hang inside `cache_clean_flush` on real PXA270 CP15 cache flush.

Compared decompressor control flow:

- `2.6.21`/`2.6.32` old `head.S` always call `cache_clean_flush` during relocation and again at `call_kernel`, even if we skipped early `cache_on`.
- working `3.11.3` has a cache-skipped marker in `r4` and conditionally skips at least the relocation flush (`bleq cache_clean_flush`).

Built next no-marker test:

- `built-modules/zImage-2.6.32-headfix-0003-device-old2621head-iwmmxt-nocache-noflush-fb`
- `built-modules/Image-2.6.32-headfix-0003-device-old2621head-iwmmxt-nocache-noflush-fb`
- `built-modules/modules-2.6.32-headfix-0003-device-old2621head-iwmmxt-nocache-noflush-fb.tar.gz`

Patch behaviour:

- starts from 2.6.21 compressed `head.S`;
- skips early `cache_on`;
- skips both `cache_clean_flush` calls;
- skips final `cache_off`;
- keeps `CONFIG_IWMMXT=y` and the previous Spitz/Borzoi pinfixes;
- keeps normal LCD/backlight stack.

QEMU sanity:

- `NOFLUSH` enters the real kernel in QEMU and reaches device init;
- QEMU panic was only due to using `/dev/sda1` for a raw rootfs that appears as `/dev/sda`;
- log saved as `codex-builds/qemu-2632-old2621head-nocache-noflush.log`.

Also built a backlight-control A/B variant:

- `built-modules/zImage-2.6.32-headfix-0003-device-old2621head-iwmmxt-nocache-noflush-nobl-fb`
- same no-flush decompressor path;
- `CONFIG_LCD_CORGI` and `CONFIG_BACKLIGHT_GENERIC` disabled, while keeping `FB_PXA` and fbconsole.

Packaged hardware test image:

- `codex-builds/sd-2632-small-old2621head-nocache-noflush-ab.img.gz`
- raw size: 768 MiB; gzip size: about 76 MiB.
- verified by decompressing and inspecting with VM `inspect_sd_image.sh`.

Menu:

- `NOFL SH` - no cache-on, no cache flush/off, normal LCD/backlight, `init=/bin/sh`.
- `NOFL SD` - same kernel, normal init.
- `NOFL NOBL SH` - same no-flush kernel but without `LCD_CORGI/BACKLIGHT_GENERIC`.
- `NOFL IMG` - uncompressed Image variant of no-flush.
- `2420` - control Cacko/Sharp 2.4.20 boot.

Recommended next hardware order:

1. Test `NOFL SH`.
2. If it reaches kernel logs but backlight goes dark, test `NOFL NOBL SH`.
3. If `NOFL SH` still hangs exactly like `NOC SH`, the failure is not only the final flush call; next compare should be the exact PXA270 cache flush implementation/table entry and kexecboot CPU state.

Follow-up hardware result:

- `NOFL SH`: backlight off, framebuffer stays. Same symptom as `NOC SH`.
- Therefore skipping the final decompressor flush/off is not sufficient by itself.

Built a more diagnostic console/LCD isolation image:

- `codex-builds/sd-2632-small-old2621head-nocache-noflush-console-ab.img.gz`
- raw size: 768 MiB; gzip size: about 76 MiB.
- verified with `inspect_sd_image.sh`.

Menu:

- `NOFL SH ALLTTY` - normal no-flush framebuffer build, consoles on `ttyS0`, `ttyS1`, `ttyS2`, `tty1`.
- `NOFL SD ALLTTY` - same kernel, normal init.
- `NOFL NOBL SH` - no-flush, framebuffer kept, but `LCD_CORGI` and `BACKLIGHT_GENERIC` disabled.
- `NOFL NOFB SH` - no-flush, `FB_PXA`/fbconsole/LCD/backlight disabled; this should avoid touching the LCD stack and rely on serial/UART consoles.
- `2420` - control.

Recommended next hardware order:

1. `NOFL NOBL SH` from the already-written AB image if available, or from the new console image.
2. `NOFL NOFB SH` if NOBL still turns the backlight off.

Additional source comparison note:

- 3.11 decompressor has more modern cache-skip control flow and additional flush variants such as `__armv5tej_mmu_cache_flush`.
- Old 2.6.21/2.6.32 decompressor tables usually route ARMv5TE/ARMv5TEJ through the older `__armv4_mmu_cache_flush`.
- This is a candidate for a later precise patch, but current `NOFL SH` result says the visible symptom is not fixed merely by deleting final flush calls.

Follow-up hardware results:

- `NOFL NOBL SH`: backlight off, framebuffer stays.
- `NOFL NOFB SH`: backlight off, framebuffer stays.

This rules out:

- `corgi_lcd`;
- `BACKLIGHT_GENERIC`;
- `FB_PXA`;
- fbconsole.

The backlight is being turned off earlier, most likely by registering `spitzscoop2_device`.
In 2.6.32 `SPITZ_SCP2_IO_OUT` is:

- `SPITZ_SCP2_AKIN_PULLUP | SPITZ_SCP2_RESERVED_1`

so the second SCOOP probe writes output state without `SPITZ_SCP2_BACKLIGHT_ON`. Old 2.6.21 later calls `spitz_bl_set_intensity(0x1f)`, which sets:

- `SPITZ_SCP2_BACKLIGHT_ON = 1`
- `SPITZ_SCP2_BACKLIGHT_CONT = 0` for intensity below bit 5

Built BLON test:

- `built-modules/zImage-2.6.32-headfix-0003-device-old2621head-iwmmxt-nocache-noflush-blon-fb`
- `built-modules/zImage-2.6.32-headfix-0003-device-old2621head-iwmmxt-nocache-noflush-blon-nofb`
- corresponding `Image`, `vmlinux`, `System.map`, config and modules tarballs.

Patch behaviour:

- same `NOFL` decompressor path;
- keeps all previous pinfix/IWMMXT changes;
- changes only first `SPITZ_SCP2_IO_OUT` definition to include `SPITZ_SCP2_BACKLIGHT_ON`;
- `BACKLIGHT_CONT` remains low, matching old default intensity below bit 5.

Packaged image:

- `codex-builds/sd-2632-small-old2621head-nocache-noflush-blon-ab.img.gz`
- raw size: 768 MiB; gzip size: about 76 MiB.
- verified with `inspect_sd_image.sh`.

Menu:

- `BLON SH` - no-cache/no-flush + forced SCOOP2 backlight-on + framebuffer.
- `BLON SD` - same, normal init.
- `BLON NOFB SH` - same forced backlight-on, but no framebuffer/LCD/backlight stack.
- `BLON IMG` - uncompressed Image variant.
- `2420` - control.

Recommended next order:

1. `BLON SH`
2. If still no backlight, `BLON NOFB SH`

## 2026-05-08: 2.6.32 common_init LED marker narrowed hang

Hardware LED-marker result from the parallel test:

- `2x amber then off`;
- this is marker `3.1`, start of `common_init()`;
- marker `3.2` after `spitz_init_spi()` was not reached.

Therefore this build is no longer stuck in decompressor/cache path; it reaches
`common_init()` and hangs somewhere between:

- NAND partition `machine_is_*` if/else;
- `PMCR = 0x00`;
- local 2.4-era `PWER/PFER/PRER/PGSR0..2` writes;
- `PCFR |= PCFR_OPDE`;
- `pxa2xx_mfp_config(spitz_pin_config)`;
- local `gpio_direction_input(SPITZ_GPIO_HSYNC)`;
- `spitz_init_spi()`.

Comparison with 2.6.29 and 2.6.39:

- both have `PMCR`, `PCFR`, `pxa2xx_mfp_config`, SPI init;
- neither writes `PWER/PFER/PRER/PGSR0..2` in spitz init;
- neither calls `gpio_direction_input(SPITZ_GPIO_HSYNC)` after MFP config.

Current suspicion ranking:

1. `PWER/PFER/PRER/PGSR0..2` block: highest suspicion, local to our 2.6.32 guess.
2. `pxa2xx_mfp_config(spitz_pin_config)`: next suspicion, because the 2.6.32 pin table differs from 2.6.39.
3. `gpio_direction_input(SPITZ_GPIO_HSYNC)`: local guess, absent from 2.6.29/2.6.39.
4. `spitz_init_spi()`: less suspicious; function body is small and similar to 2.6.39.

Created note:

- `COMMON_INIT_2632_LED_DIAG_2026-05-08.md`

Generated comparison report:

- `KERNEL_2629_2632_2639_COMPARE_2026-05-08.md`

Built PMLESS A/B image based on that conclusion:

- build script: `build_2632_pmless_ab_in_vm.sh`
- package script: `package_2632_pmless_small_in_vm.sh`
- kernels:
  - `built-modules/zImage-2.6.32-headfix-0003-device-pmless-fb`
  - `built-modules/zImage-2.6.32-headfix-0003-device-pmless-nofb`
  - corresponding `Image`, `System.map`, `vmlinux`, config and modules tarballs
- image:
  - `codex-builds/sd-2632-small-pmless-ab.img.gz`
  - raw size: 384 MiB
  - gzip size: about 76 MiB

Image verified by mounting raw decompressed image:

- p1 label `BOOT`, ext2;
- p2 label `ROOTFS`, ext2;
- `boot.cfg` readable and mirrored as `/boot.cfg` and `/boot/boot.cfg`;
- menu entries:
  - `PMLESS SH`
  - `PMLESS SD`
  - `PMLESS NOFB SH`
  - `PMLESS IMG`
  - `2420`

PMLESS patch semantics:

- removes only local 2.4-era `PWER/PFER/PRER/PGSR0..2` writes;
- removes only local `gpio_direction_input(SPITZ_GPIO_HSYNC)`;
- keeps framebuffer in `PMLESS SH`;
- keeps a `NOFB` control variant;
- does not touch `/home/parallels/linux-2.6.32` LED-marker tree.

Hardware result:

- `PMLESS SH`: no backlight, framebuffer stays, no boot.

So PM/PGSR and the HSYNC override are not sufficient to explain the
`common_init()` hang.

Important correction:

- locally built 2.6.29 and 2.6.39 were both tested on real hardware and both
  also failed with backlight off + silence;
- therefore local 2.6.29/2.6.39 builds are not trusted hardware baselines;
- they remain useful only as source-code references;
- trusted anchors are now: Cacko/Sharp 2.4.20 on hardware, greguu/current
  3.11.3 on hardware, Poky 2.6.21 in QEMU, and LED markers from our real
  2.6.32 tests.

Built next common-init isolation image:

- build script: `build_2632_commoninit_isolate_in_vm.sh`
- package script: `package_2632_commoninit_small_in_vm.sh`
- image: `codex-builds/sd-2632-small-commoninit-ab.img.gz`
- raw size: 384 MiB; gzip size: about 76 MiB
- image verified by mounting decompressed raw image.

Menu:

- `NOMFP SH`: PMLESS base plus `pxa2xx_mfp_config()` skipped.
- `NOSPI SH`: PMLESS base plus `spitz_init_spi()` skipped.
- `NOMFP SD`: normal init for NOMFP.
- `NOMFP IMG`: uncompressed Image variant for NOMFP.
- `2420`: control.

Recommended order:

1. `NOMFP SH`
2. `NOSPI SH`
3. only if `NOMFP SH` behaves differently, try `NOMFP IMG`.

Hardware results:

- `NOMFP SH`: black screen, no backlight, framebuffer stays.
- `NOSPI SH`: black screen, no backlight, framebuffer stays.

Interpretation:

- skipping `pxa2xx_mfp_config()` alone does not improve boot;
- skipping `spitz_init_spi()` alone does not improve boot;
- without LED markers these two tests no longer split the failing interval.

Also noted:

- locally built 2.6.29 and 2.6.39 images were tested on real hardware;
- both failed with backlight off and silence;
- therefore they must not be treated as working hardware baselines.

Built one last non-marker isolation image:

- script: `build_2632_nodev_isolate_in_vm.sh`
- package: `package_2632_nodev_small_in_vm.sh`
- image: `codex-builds/sd-2632-small-nodev.img.gz`
- raw size: 384 MiB; gzip size: about 72 MiB
- verified by mounting decompressed raw image.

Menu:

- `NODEV SH`: PMLESS base, skips monolithic `platform_add_devices()` and
  separate `spitzscoop2_device` registration; keeps SD/MMC and framebuffer
  setup calls.
- `NODEV SD`
- `NODEV IMG`
- `2420`

If `NODEV SH` is identical to `NOMFP/NOSPI`, stop making non-marker variants:
the next useful data must come from finer LED markers or early serial.

2026-05-08 late: kexec-safe MFP hypothesis
-------------------------------------------

Key conclusion from the LED-marker line:

- the failure is strongly kexec-context dependent, not simply "2.6.32 cannot
  run on PXA270";
- kexecboot 0.6 starts our 2.6.32 as a second-stage kernel while LCD, SCOOP,
  PCMCIA/CF, memory-controller chip selects, and GPIO alternate functions are
  already live;
- 2.6.32 `spitz_common_init()` behaves like a cold-boot kernel and calls
  `pxa2xx_mfp_config(spitz_pin_config)` on live external-bus pins;
- the first pin in the original table is `GPIO78_nCS_2` (SCOOP2 chip select);
- changing that pin's alternate function under a live kexecboot state is the
  best current explanation for the bus lockup / backlight fade / no console.

So the working assumption is not "never use kexec", but:

- this 2.6.32 tree is not yet kexec-safe;
- either it must avoid destructive reprogramming of already-live platform pins,
  or it must be booted through a true cold-boot path that leaves hardware in the
  state expected by the old board init code.

Built a new test image from `/home/parallels/linux-2.6.32-codex`:

- build script: `build_2632_ksafe_mfp_in_vm.sh`
- package script: `package_2632_ksafe_mfp_small_in_vm.sh`
- image: `codex-builds/sd-2632-small-ksafe-mfp.img.gz`
- raw size: 384 MiB; gzip size: about 76 MiB
- image verified by mounting decompressed raw image with
  `inspect_sd_image.sh`.

Patch intent:

- keep PMLESS behavior: do not rewrite `PWER/PFER/PRER/PGSR`, do not force
  `SPITZ_GPIO_HSYNC`;
- replace the full `spitz_pin_config` call with a conservative
  `spitz_kexec_safe_pin_config`;
- skip live external-bus chip selects: `GPIO78_nCS_2`, `GPIO79_nCS_3`,
  `GPIO80_nCS_4`;
- skip live LCD pins and PCMCIA/CF pins;
- keep safer pins needed for SD/root and basic board operation: MMC/SD, I2C,
  keypad matrix, selected GPIOs, I2S, wake GPIOs.

Menu in the generated image:

- `KSAFE SH`
- `KSAFE SD`
- `KSAFE NOFB SH`
- `KSAFE IMG`
- `2420`

Recommended hardware test order:

1. `KSAFE SH`
2. if no visible progress, `KSAFE NOFB SH`
3. if kexecboot can load uncompressed images reliably, `KSAFE IMG`

Expected useful signals:

- any difference from "backlight fades and kexecboot image remains/vanishes"
  means we moved past the original live-pin lockup;
- if still identical, the destructive access is earlier than, or independent
  of, the filtered MFP table and we should instrument/register-diff around
  `pxa2xx_mfp_config()` rather than keep making large SD images.

Hardware result:

- `KSAFE SH` boots successfully to `/bin/sh`.
- Console output reaches normal late boot:
  - LEDs registered: `spitz:amber:charge`, `spitz:green:hddactivity`;
  - ALSA/WM8750 registered;
  - SDHC card detected as `mmcblk0` with `p1 p2`;
  - internal CF disk detected as `sda` with `sda1 sda2 sda3`;
  - root mounted from `mmcblk0p2` as ext2 (`VFS: Mounted root (ext2 filesystem) on device 179:2`);
  - `Freeing init memory`;
  - shell prints `sh: can't access tty; job control turned off`, expected for
    `init=/bin/sh`.

Interpretation:

- the old failure was not a generic 2.6.32 impossibility;
- the kexec-safe MFP subset moved the kernel past the previous early hang;
- the strongest current root cause remains destructive reprogramming of live
  platform pins/chip-selects by the original full `spitz_pin_config`;
- next step is to collect `/proc/cmdline`, `/proc/modules`, `dmesg`, and then
  test `KSAFE SD` to see whether normal `/sbin/init` and Cacko userspace come
  up.

Built network-access image because the Zaurus keyboard layout is unusable for
manual diagnostics:

- script: `package_2632_ksafe_debian_autowifi_in_vm.sh`
- image: `codex-builds/sd-2632-ksafe-debian-autowifi.img.gz`
- raw size: 768 MiB; gzip size: about 137 MiB
- base rootfs: `debian-armel-squeeze-borzoi-configured.tar.gz`
- kernel/modules: current `2.6.32-headfix-0003-device-ksafe-mfp-fb`
- verified by mounting decompressed image.

Menu:

- `KSAFE Debian AutoWiFi`
- `KSAFE Debian shell`
- `KSAFE Debian normal init`
- `KSAFE Debian NOFB AutoWiFi`
- `2420`

`KSAFE Debian AutoWiFi` uses:

- `init=/root/autowifi.sh`;
- mounts `/proc`, `/sys`, `/dev/pts`;
- starts `pcmciautils`;
- loads `lib80211*`, `hostap`, `hostap_cs`;
- runs `wpa_supplicant -Dwext` with open SSID `Home_guest`;
- runs `dhclient`;
- starts `sshd`;
- prints the detected IP to `/dev/console` every 10 seconds.

Verified files inside rootfs:

- `/root/autowifi.sh`
- `/sbin/wpa_supplicant`
- `/sbin/dhclient`
- `/sbin/pccardctl`
- `/usr/sbin/sshd`
- `/lib/modules/2.6.32/.../hostap_cs.ko`
- `/etc/wpa_supplicant/wpa_supplicant-home_guest.conf`

Root password in this Debian rootfs is confirmed to be `zaurus`.

Updated `sd-2632-ksafe-debian-autowifi.img.gz` after first hardware Wi-Fi
test:

- hardware showed `wifi0: LinkStatus=1 (Connected)` and BSSID, so Prism2/hostap
  association works;
- DHCP did not assign/keep an address (`NO_DHCP_YET`);
- `modprobe` repeatedly printed `Module index: unexpected error: EOF`, caused
  by incompatible/bad `modules.*.bin` indexes for this old userspace.

Image/script fixes:

- removed `/lib/modules/2.6.32/*.bin` from the image and delete them again at
  boot;
- stopped relying on `depmod`/`modprobe` for Wi-Fi and load hostap modules via
  explicit `insmod` paths;
- set static `wlan0` address `192.168.4.191/24` with default gateway
  `192.168.4.1`;
- start `sshd` directly with `UsePAM no`, `UsePrivilegeSeparation no`,
  `PasswordAuthentication yes`;
- start emergency `/bin/nc -l -p 2323 -e /bin/sh` fallback;
- console now prints `WiFi wlan0 IP=192.168.4.191 SSH=root@192.168.4.191
  password=zaurus nc=192.168.4.191:2323`.

Second network image update:

- SSH port 22 opens but the old OpenSSH server resets modern client handshakes;
- the one-shot `nc -l -p 2323 -e /bin/sh` was consumed by a port probe;
- changed `autowifi.sh` so tcp/2323 shell restarts in a loop;
- added tcp/2324 diagnostic dump service that prints uname, cmdline,
  ifconfig, route, modules, dmesg tail, and `/root/autowifi.log`;
- console now prints `shell=<ip>:2323 diag=<ip>:2324`.

Live hardware audit over Wi-Fi:

- `ping 192.168.4.191` works with 0% packet loss.
- tcp/2324 diagnostic dump works and was saved locally as
  `codex-builds/zaurus-ksafe-diag-full-*.log`.
- tcp/2323 emergency shell works and was used to run a full audit saved as
  `codex-builds/zaurus-ksafe-audit-*.log`.
- SSH tcp/22 listens, but OpenSSH handshake from modern macOS client is reset;
  keep using tcp/2323/tcp/2324 until replaced with a newer/dropbear server or
  further debugged.

Working on 2.6.32 KSAFE-MFP:

- kernel boots on real SL-C3100/Borzoi via kexecboot;
- rootfs mounts from `/dev/mmcblk0p2` ext2 rw;
- `/proc`, `/sys`, `/dev`, `/dev/pts` mounted in the autowifi test image;
- SD detected: `mmcblk0` 14.8 GiB with `p1 p2`;
- internal microdrive detected through `pata_pcmcia` as `sda` with
  `sda1 sda2 sda3`;
- NAND MTD partitions detected: System Area, Root Filesystem, Home Filesystem;
- PCMCIA socket 0: Wi-Fi card bound to `hostap_cs`;
- PCMCIA socket 1: microdrive bound to `pata_pcmcia`;
- Wi-Fi card initializes (`wifi0`/`wlan0`), associates, DHCP ACKs from
  `192.168.4.1`, and address is `192.168.4.191`;
- framebuffer `/dev/fb0` works: PXA, 480x640, 16 bpp;
- console on framebuffer works;
- matrix keyboard input is registered as `/dev/input/event0`;
- ADS7846 touchscreen is registered as `/dev/input/event1`;
- ALSA WM8750 card is registered with playback/capture devices;
- LEDs are registered under `/sys/class/leds`;
- `/proc/apm` exists and reports battery-like status.

Not working / not trusted yet:

- suspend/resume: not tested on the new KSAFE image and must be considered
  unsafe; older tests showed SD/ext2 I/O errors after wake, so do not use sleep
  as working yet;
- normal console login is not part of the current autowifi boot path because
  `init=/root/autowifi.sh`; a getty was manually started over netcat and login
  appeared, but next image should use `/sbin/init` plus autowifi as a service;
- SSH listens but resets modern client handshakes;
- USB gadget/usbnet is not loaded and still not considered working;
- QPe/Cacko GUI has not been started on this KSAFE 2.6.32 boot;
- framebuffer ABI compatibility with old Qt/QPe is still unresolved;
- Wi-Fi has some hostap warnings (`hfa384x_set_rid ... failed`) and link
  status transitions, though data path and DHCP work;
- TX counters for `wlan0` show 0 despite working network traffic, so netdev
  statistics may be unreliable.

2026-05-09 KSAFE development image update:

- rebuilt `codex-builds/sd-2632-ksafe-debian-autowifi.img.gz`;
- raw image size is 768 MiB, gzip is about 137 MiB;
- verified image by mounting it in the Debian VM and reading back `boot.cfg`;
- verified `e2fsck -fn` on both partitions: no filesystem errors;
- first kexecboot entry is now `KSAFE Debian normal init + WiFi` and uses
  `init=/sbin/init`;
- second entry remains `KSAFE Debian AutoWiFi emergency` with
  `init=/root/autowifi.sh`;
- `ksafe-net` is installed as a SysV service in rc2/rc3/rc4/rc5 and starts
  Wi-Fi, SSH attempt, emergency nc shell, diagnostic nc dump, and update
  receiver;
- tcp/2323: emergency `/bin/sh` shell loop;
- tcp/2324: diagnostic dump loop;
- tcp/2325: development update channel. It mounts `/dev/mmcblk0p1` at
  `/mnt/boot` and extracts a gzip tar stream at `/`, allowing boot.cfg,
  zImage, modules, scripts, and rootfs changes without rewriting the whole SD;
- added Mac helper `zaurus-net-update.sh` for the tcp/2325 workflow.

Development workflow after this image boots:

1. Use `nc 192.168.4.191 2324` for diagnostics.
2. Use `printf 'command\nexit\n' | nc -w 20 192.168.4.191 2323` for emergency
   shell commands while SSH remains incompatible.
3. Stage updates locally under target paths such as `mnt/boot/zImage-ksafe`,
   `mnt/boot/boot.cfg`, or `lib/modules/2.6.32/...`.
4. Run `HOST=192.168.4.191 ./zaurus-net-update.sh STAGING_DIR`.
5. Reboot from the Zaurus/kexecboot menu and choose the updated entry.

Board init direction:

- current successful 2.6.32 boot is explicitly a kexecboot-safe path;
- kexecboot leaves LCD/SCOOP/PCMCIA/external-bus state live, so 2.6.32 must not
  blindly reprogram all MFP/GAFR/GPDR/PGSR pins as if it was a cold boot;
- if/when testing a direct flash/cold boot kernel, keep a separate full-init
  path instead of deleting the original board initialization;
- practical safe production path is still kexecboot in NAND plus kernels/rootfs
  on SD/CF until the Sharp `mtd1` SMF kernel+initrd container is fully
  understood.

2026-05-09 source cleanup:

- moved KSAFE-MFP from the temporary Python rewrite in
  `build_2632_ksafe_mfp_in_vm.sh` into the actual source tree:
  `/home/parallels/linux-2.6.32-codex/arch/arm/mach-pxa/spitz.c`;
- added `spitz_kexec_safe=1` default mode, preserving kexecboot PM/PGSR state
  and using a reduced MFP table that avoids live external-bus/LCD/PCMCIA pins;
- added `spitz_full_init` and `spitz_kexec_safe=0` cmdline escape hatches for a
  future direct flash/cold-boot experiment;
- build script no longer rewrites `spitz.c` on every build;
- build script now removes its own `/tmp/configfix-*`, `/tmp/oldconfig-*`,
  `/tmp/clean-*`, and `/tmp/build-*` logs before each build so stale root-owned
  temporary files do not break future runs;
- rebuilt both `fb` and `nofb` kernel/module artifacts successfully from the
  cleaned source.
- saved the reproducible source patch as
  `patches/kernel-2.6.32/0010-spitz-kexec-safe-board-init.patch`.

2026-05-09 remote-access/dev image update:

- added a development `telnetd` shell on tcp/2326 using the existing static ARM
  busybox applet;
- kept tcp/2323 netcat shell as fallback;
- kept tcp/2324 diagnostic dump;
- kept tcp/2325 tar update receiver for no-dd iteration;
- added `/usr/local/sbin/ksafe-hw-audit` to collect uname/cmdline/mounts/block
  devices/MTD/PCMCIA/network/framebuffer/input/sound/LED/power/RTC/dmesg;
- tcp/2324 diagnostic dump now includes `ksafe-hw-audit`;
- added `/usr/local/sbin/ksafe-suspend-test` as a manual, guarded
  suspend/resume log collector. It refuses to run unless called with
  `--i-know-this-can-break-sd` because suspend is still unsafe for SD-rootfs;
- rebuilt `codex-builds/sd-2632-ksafe-debian-autowifi.img.gz` and read back the
  image to confirm `spitz_kexec_safe=1`, `ksafe-hw-audit`,
  `ksafe-suspend-test`, and ports 2323/2324/2325/2326 are present.

2026-05-09 Cacko/QPe prep in KSAFE image:

- ported `drivers/misc/sharp_char_shim.c` into
  `/home/parallels/linux-2.6.32-codex` and built it in via
  `drivers/misc/Makefile` (`obj-y += sharp_char_shim.o`);
- rebuilt `fb` and `nofb` kernels; readback of `vmlinux` confirms
  `sharp_char_shim` and kexec-safe init strings are present;
- saved reproducible patch as
  `patches/kernel-2.6.32/0011-sharp-char-proc-shim.patch`;
- packaged `cacko-qpe-chroot` into the development image at `/opt/cacko`;
- added `/usr/local/sbin/ksafe-cacko-prep` to mount/bind `/proc`, `/sys`,
  `/dev`, `/dev/pts`, `/tmp` into the chroot and create Cacko device symlinks;
- added `/usr/local/sbin/ksafe-qpe-run` to run QPe once with a timestamped log
  under `/root/qpe-*.log`;
- no hardware/QPe run was performed in this pass by request; this is prep only;
- final dev image for this pass:
  `codex-builds/sd-2632-ksafe-debian-autowifi.img.gz`, 768 MiB raw / about
  177 MiB gzip, root partition about 50% used with about 331 MiB free.

2026-05-09 USBNet prep:

- current live Zaurus responded to ping at `192.168.4.191`, but only tcp/22 was
  open; tcp/2323/2324/2325/2326 were refused, so the live system was not the
  new KSAFE dev image;
- old `sshd` on the live image still resets modern OpenSSH during handshake,
  even with old KEX/cipher options;
- added manual USB gadget helpers to the KSAFE dev image:
  `/usr/local/sbin/ksafe-usbnet-start` and
  `/usr/local/sbin/ksafe-usbnet-stop`;
- `ksafe-usbnet-start` loads
  `/lib/modules/2.6.32/kernel/drivers/usb/gadget/g_ether.ko`, configures
  `usb0` as `192.168.2.2/24`, uses fixed gadget/host MAC addresses, and logs to
  `/root/usbnet.log`;
- USBNet is intentionally not autostarted so Wi-Fi boot and diagnostics remain
  the primary recovery path;
- rebuilt and read back
  `codex-builds/sd-2632-ksafe-debian-autowifi.img.gz`; confirmed
  `ksafe-usbnet-start`, `ksafe-usbnet-stop`, and `g_ether.ko` are present.

2026-05-09 Mac-compatible SSH prep:

- confirmed current live Zaurus image at `192.168.4.191` is an older image:
  ping works, tcp/22 opens, but OpenSSH handshake is reset by the old server;
  dev ports tcp/2323/2324/2325/2326 are not open on that live image;
- built modern Dropbear `2026.90` against an extracted Debian Squeeze armel
  sysroot instead of Buildroot. Buildroot output was rejected because it was
  armhf and targeted a much newer kernel/glibc;
- build constraints that worked: `armv5te`, soft-float, `/lib/ld-linux.so.3`,
  `--disable-harden`, `--disable-largefile`, no zlib/PAM/utmp/wtmp, bundled
  libtomcrypt/libtommath;
- saved reproducible builder as
  `build_dropbear_armel_squeeze_in_vm.sh`;
- saved remote-access handoff notes as `ZAURUS_REMOTE_ACCESS.md`;
- generated stripped binaries under
  `codex-builds/dropbear-armel-squeeze/`:
  `dropbear`, `dropbearkey`, `dbclient`, `dropbearconvert`;
- ABI check: ARM EABI5, interpreter `/lib/ld-linux.so.3`, GNU/Linux 2.6.18,
  `dropbear` and `dbclient` require only `GLIBC_2.4`, key utilities require
  up to `GLIBC_2.7`, dependency is only `libc.so.6`;
- `qemu-arm-static` smoke test of `dropbear -h` succeeds with the Squeeze armel
  sysroot and confirms `-R` and repeated `-p` listen options are supported;
- updated `package_2632_ksafe_debian_autowifi_in_vm.sh` to install Dropbear
  into the image, generate ed25519/ecdsa/rsa host keys if missing, kill old
  `sshd`, and start Dropbear on tcp/22 plus tcp/2222;
- rebuilt `codex-builds/sd-2632-ksafe-debian-autowifi.img.gz` and verified the
  raw image contains Dropbear, updated `autowifi.sh`, updated README, and the
  expected `boot.cfg`.
- fixed module-index packaging in the same image: package-time `depmod -b`
  now creates valid `modules.dep.bin`, `modules.alias.bin`, and
  `modules.symbols.bin`; empty `modules.builtin*.bin` files are removed because
  old `modprobe` can report `Module index: unexpected error: EOF` on them;
  runtime `autowifi.sh` no longer deletes or regenerates module indexes.

2026-05-09 firmware packaging hardening:

- reduced the default KSAFE Debian dev image from 768 MiB raw to 512 MiB raw
  via `IMG_SIZE_MIB=${IMG_SIZE_MIB:-512}` in
  `package_2632_ksafe_debian_autowifi_in_vm.sh`; root partition readback shows
  about 306 MiB used and 89 MiB free;
- fixed root password packaging for Dropbear: `/etc/shadow` now contains a
  classic MD5-crypt hash for password `zaurus`
  (`$1$zaurus$sImWRkuGA3m0LkycaCO6E.`). This matters because the source rootfs
  had `root:!$y$...`, i.e. a locked account and a too-new yescrypt-style hash;
- added a build-time assertion so image packaging fails if the root hash is not
  written correctly;
- disabled all legacy Squeeze OpenSSH `S*ssh` rc symlinks. The package remains
  installed, but Dropbear is now the primary SSH path;
- added `/etc/ksafe-release` manifest inside the image with image name, build
  date, raw size, kernel/rootfs/remote-access summary, and password note;
- added `/usr/local/sbin/ksafe-status`, a compact status helper for release,
  kernel/cmdline, storage, network/listeners, Wi-Fi, QPe/Cacko, and recent logs;
- tcp/2324 diagnostic dump now includes `ksafe-status` in addition to the full
  hardware audit.
- added `CURRENT_KSAFE_BUILD.md` as the short operator-facing handoff for the
  latest image, write commands, test commands, and no-SD-rewrite update path;
- created ready-made network update tarball
  `codex-builds/update-ksafe-remote-access-20260509.tgz` with Dropbear,
  updated `/root/autowifi.sh`, status/audit helpers, `/etc/ksafe-release`, and
  the fixed `/etc/shadow`. It can be streamed into tcp/2325 of an already
  running KSAFE image.

2026-05-09 direct NAND updater/module integration:

- changed `make_sd_update_direct_2632_nand_pack.sh` so generated direct NAND
  packs install `modules-2.6.32.tgz` into NAND rootfs after flashing
  `zImage.bin`;
- the updater now creates `/dev/mtdblock$RO_MTD_NO` if needed, mounts the root
  JFFS2 partition, replaces `/lib/modules/2.6.32`, extracts the module tarball
  with bundled `gnu-tar`, syncs, and unmounts;
- regenerated:
  `sd-update-direct-2632-nand-minimal-20260509.tar.gz` (no modules tarball, so
  the module installer returns immediately);
- regenerated:
  `sd-update-direct-2632-nand-modular-20260509.tar.gz` with top-level
  `modules-2.6.32.tgz` containing HostAP/PCMCIA/sound/libata modules and valid
  `modules.dep*` indexes;
- fixed the USB direct build script: the old attempt accidentally rebuilt
  libata/SCSI as built-ins and lost `CONFIG_NETDEVICES`; the corrected split
  keeps storage/network/sound/USB gadget as modules;
- built
  `built-modules/zImage-2.6.32-direct-modular-usb2-nand` (1238968 bytes, fits
  the 0x13c000 Sharp kernel window) plus
  `modules-2.6.32-direct-modular-usb2-nand.tar.gz` containing `g_ether.ko`;
- generated:
  `sd-update-direct-2632-nand-usb2-20260509.tar.gz`, a direct NAND candidate
  with PCMCIA/Wi-Fi/sound plus USB gadget modules installed into NAND rootfs;
- updated `DIRECT_NAND_BOOT_PLAN.md`, `NAND_BOOT_INSTALLER_STATUS.md`, and
  `CURRENT_KSAFE_BUILD.md` with the new direct/module/USB state.

2026-05-09 PXA27x USB gadget conclusion:

- verified the PXA27x UDC limitation directly in
  `/home/parallels/linux-2.6.32-codex/drivers/usb/gadget/pxa27x_udc.c`;
- the driver says endpoints for CDC Ether altsetting are present only for
  completion and "won't never work" because multiple interfaces are broken on
  PXA;
- `UDCCR_AIN` stores only one active interface number, and the driver matching
  logic relies on one `last_interface`/`last_alternate` pair;
- `gadget_supports_altsettings()` returns false for PXA27x, and
  `can_support_ecm()` returns false when altsettings are unsupported;
- therefore Mac-native CDC ECM / NCM-style USB Ethernet is a hardware/driver
  dead end for this controller, not a normal software bug in our build;
- nuance: RNDIS is not blocked by `can_support_ecm()` and the PXA endpoint table
  has RNDIS/serial endpoints, so `g_ether` can remain a Linux/RNDIS/CDC Subset
  experiment, but it should not be our Mac-native remote-access plan;
- practical decision: Wi-Fi + Dropbear is the main remote-access path, and the
  next USB fallback worth building is `g_serial`/CDC ACM for a Mac-visible
  emergency console.

2026-05-11 Opie/netfix baseline promoted:

- New baseline image to treat as the working base for further firmware work:
  `codex-builds/current-sd-2632-opie-knownworking-netfix-autostart-20260511.img.gz`;
  md5 `f3348d08c30b837a63b8db0fba64bb1a`.
- Kernel/runtime confirmed on real SL-C3100:
  `Linux zaurus 2.6.32 #39 PREEMPT Sun May 10 11:58:29 MSK 2026 armv5tel`.
- Wi-Fi confirmed working on `wlan0` with static/DHCP result
  `192.168.4.191`; `wpa_supplicant -Dwext` completes association to
  `Home_guest`.
- Dropbear confirmed working; `root`/`zaurus` login succeeds on TCP `2222`,
  and the same process listens on TCP `22` and `2222`. Old OpenSSH SysV service
  is disabled via `/etc/ssh/sshd_not_to_be_run` and removed from runlevel
  `S*ssh` symlinks because it fails with `ssh: Permission denied` and creates
  misleading boot failures.
- Root cause found for the earlier "black screen + network gone" symptom:
  several stale plain-file copies of old `rc.local` existed under
  `/etc/init.d/rc.local` and `/etc/rc[2-5].d/S03rc.local`/`S99rc.local`.
  They still launched `qpe-launch-host`, which cleared/unbound the framebuffer
  before the new rescue `/etc/rc.local` gating could take effect.
- Runtime policy after cleanup: one owner for Wi-Fi/remote access
  (`/root/autowifi.sh`), one owner for Opie startup (`/etc/rc.local`), and Opie
  starts after `/var/run/autowifi.done` unless `/etc/opie-disable-autostart`
  exists.
- Opie confirmed starting and staying alive with
  `/opt/QtPalmtop/bin/qpe -nodaemon`; launcher tabs/applets build.
- Touchscreen config live-fix confirmed: old `/etc/ts.conf` referenced missing
  tslib filters (`pthres`, `variance`, `dejitter`, `linear`), causing
  `Cannot configure touchscreen`. Current working config is minimal:
  `module_raw ads7846`.
- Added known-good `/etc/pointercal`:
  `-67 -8967 34273256 12191 55 -2364452 65536`.
- Added/restored `/usr/lib/libts-0.0.so.0 -> libts-0.0.so.0.1.1`; missing
  soname link caused `qpe` to fail before the final live fix.
- Live system and image scripts were updated with these fixes:
  `tools/rootfs-overlays/opie-experimental/etc/rc.local`,
  `tools/rootfs-overlays/opie-experimental/root/autowifi.sh`,
  `opie-stage/etc/ts.conf`, `opie-stage/etc/pointercal`,
  `opie-stage/opt/QtPalmtop/qpe.sh`,
  `make_opie_delta.sh`, and
  `scripts/fix_network_boot_image_in_vm.sh`.
- This baseline is now the base for regression comparison. Next task is to
  audit later experimental branches/artifacts and selectively port only useful
  fixes not yet included, especially keyboard hard-key mappings, Opie app
  bundles, PM/AC handling, framebuffer-console cleanup, faster test workflow,
  and installer/NAND work.

2026-05-11 Baseline audit started:

- Detailed audit written to `BASELINE_AUDIT_2026-05-11.md`.
- The promoted image was inspected read-only via the Debian VM. Confirmed inside
  the image: Dropbear, `autowifi.sh`, appliance `rc.local`, minimal
  `module_raw ads7846` tslib config, pointercal, fixed `libts-0.0.so.0`
  symlink, normalized stale `rc.local` duplicates, and fixed HostAP module set.
- Important guardrail: current `opie-stage` is newer than the promoted image and
  must not be packed wholesale. Baseline image has `libqte.so.2.3.10` md5
  `263c16989b36af89375dad67ccdfc374`; current staging has md5
  `253a5a494cdcadee83e00aef84a05103`. Baseline image has 13 launcher entries;
  current staging has 29. Import later fixes as small deltas only.

2026-05-11 Repeated known-good Opie touch/apps path on live Zaurus:

- Source record for the working path: `OPIE_RUNTIME_STATE_2026-05-10.md`,
  `OPIE_INPUT_QT_PROGRESS_2026-05-10.md`, `WORKING_VARIANTS_2026-05-10.md`,
  and `codex-builds/opie-delta-20260510-170324.tgz`.
- Reapplied the useful Opie/application/libqte delta live over Wi-Fi, but did
  not reapply the old network scripts from that delta. This keeps the promoted
  Dropbear/Wi-Fi boot path intact.
- Current live key hashes after repeat:
  `libqte.so.2.3.10` = `263c16989b36af89375dad67ccdfc374`,
  `libqpe.so.1.5.0` = `57499e45b8bc85c54176672469deba64`,
  `/usr/lib/ts0/ads7846.so` = `20f3241543d32a5f39eee1a52e3cfe51`.
- `ts.conf` is intentionally minimal: `module_raw ads7846`. The old working
  delta's `pthres`/`variance`/`dejitter`/`linear` filters are not present in
  this rootfs and must not be referenced until those modules are packaged.
- The new `ads7846.so` applies `/etc/pointercal` internally, so calibration is
  honored even with the minimal `ts.conf`.
- Ran `/usr/local/sbin/touch-reset` live. It reset calibration, set
  `FirstUse = 1`, and restarted Opie. qpe/quicklauncher are alive and launcher
  tabs/applets are being built. User should now complete the on-device
  calibration/first-use flow and report whether stylus taps launch apps.

2026-05-11 SD image rebuilt from the current working Opie/touch baseline:

- Built and verified:
  `codex-builds/current-sd-2632-opie-netfix-touchapps-20260511-0945.img.gz`;
  md5 `c23814d0660455371b70ab1063aa4e42`.
- Raw image kept next to it for faster flashing:
  `codex-builds/current-sd-2632-opie-netfix-touchapps-20260511-0945.img`.
- Source base:
  `codex-builds/current-sd-2632-opie-knownworking-netfix-noopie-20260511.img`
  plus filtered `opie-delta-170324-touchapps-fixedts-clean.tgz`.
- Image inspection confirmed: one readable kexecboot menu entry, ext2
  BOOT/ROOTFS, OpenSSH disabled, Dropbear path preserved, appliance `rc.local`
  starts Wi-Fi/Dropbear before Opie, `ts.conf = module_raw ads7846`,
  pointercal present, and md5s match the live working set:
  `libqte=263c16989b36af89375dad67ccdfc374`,
  `libqpe=57499e45b8bc85c54176672469deba64`,
  `ads7846=20f3241543d32a5f39eee1a52e3cfe51`.
- Real-device reboot note: `/sbin/reboot` is a symlink to `halt` in this
  rootfs and did not reliably reboot. Use `sync; /sbin/telinit 6`.

2026-05-11 USB gadget live-reload test result:

- After the EEM/RNDIS/SubSet experiments, macOS no longer showed the Zaurus in
  System Report USB at all, even after physical replug. Parallels also stopped
  offering the device for passthrough.
- Live Zaurus state over Wi-Fi remained healthy: `wlan0=192.168.4.191`,
  Dropbear alive on 22/2222, Opie processes alive (`qpe`, `quicklauncher`,
  `qss`).
- `g_ether` could be unloaded and reinserted, and `usb0` could be configured
  as `192.168.7.2/24`, but `/sys/class/net/usb0/carrier` stayed `0` and
  rx/tx packet counters stayed `0`.
- `dmesg` showed no new `USB reset` or `full speed config` after the live
  reload; only the old boot-time EEM enumeration appeared. `/sys` in this old
  2.6.32 tree exposes `/sys/devices/platform/pxa27x-udc/gadget`, but no usable
  `bind`/`unbind` or soft-connect control for reinitializing the UDC from
  userspace.
- Conclusion: do not treat live `rmmod/insmod g_ether` mode switching as a
  valid USB test on this platform. Future USB tests must use a clean boot with
  the desired gadget mode preconfigured, or a kernel-side UDC reset/pullup hook
  must be added first.

2026-05-11 Debian VM cleanup:

- Cleaned stale raw SD/rootfs images from `/tmp` in the Debian VM.
- Root filesystem recovered from about `9.5G` free / `84%` used to about
  `33G` free / `44%` used. `/tmp` is now about `2.9G`.

2026-05-11 USB EEM vs non-EEM host behavior:

- Clean reboot with boot-time EEM showed the expected device-side sequence:
  `pxa27x-udc: USB reset` followed by
  `g_ether gadget: full speed config #1: CDC Ethernet (EEM)`.
- macOS `ioreg` showed `Ethernet Gadget` as VID/PID `1d6b:0102`,
  class `02/0c/07`, but it was owned by Parallels:
  `UsbExclusiveOwner = prl_vm_app`. Therefore macOS did not create a BSD
  `enX` network interface while the VM owned it.
- Debian VM saw the same device as `Linux Foundation EEM Gadget` and bound
  `cdc_eem`, creating `usb0`.
- After assigning VM `usb0=192.168.7.1/24` and Zaurus `usb0=192.168.7.2/24`,
  ping failed. Host TX packets increased and Zaurus RX packets increased, but
  Zaurus TX did not reach the host (`cdc_eem` RX stayed zero, neighbor entry
  failed). This narrows the current EEM failure to the Zaurus→host transmit
  path, not enumeration or IP setup.
- Clean boot with `g_ether use_eem=0` changed the descriptor to VID/PID
  `049f:505a`, class `ff/00/00`. macOS showed it as raw `Ethernet Gadget`,
  but no network interface appeared and Debian did not bind a useful network
  driver. Device-side `usb0` stayed carrier 0. Restore EEM as the preferred
  default test mode.
- Live rootfs now has `/etc/modprobe.d/g_ether.conf` restored to:
  `options g_ether use_eem=1 dev_addr=02:00:00:00:07:02 host_addr=02:00:00:00:07:01`.
- Next USB work should focus on either fixing PXA27x UDC/g_ether IN endpoint
  behavior for EEM or switching to a non-network fallback such as `g_serial`
  CDC ACM for a Mac-visible emergency console.

2026-05-11 Opie app/settings fill progress:

- Built `codex-builds/opie-more-apps-20260511-105856/`; this finally includes
  the missing PIM apps `datebook` and `todolist`, plus `sysinfo`.
- Fixed `build_opie_more_apps_in_vm.sh` header staging for Opie PIM/UI headers:
  `otimepicker*`, `opimrecurrence*`, and `oholidayplugin*`.
- Created focused live update packages that avoid replacing `qpe`, `libqte`,
  `qss`, or `quicklauncher`:
  `codex-builds/opie-apps-delta-20260511-1100-pimfill.tgz` and
  `codex-builds/opie-settings-delta-20260511-1125-settings.tgz`.
- Installed both packages live over Wi-Fi on `root@192.168.4.191`.
  New apps: `datebook`, `todolist`, `sysinfo`.
  New Settings utilities: `appearance`, `doctab`, `language`,
  `launchersettings`, `mediummount`, `security`, `sound`, and `qcop`.
- Native `LD_TRACE_LOADED_OBJECTS=1` checks on the Zaurus showed no missing
  libraries for the new apps/settings utilities.
- `qcop QPE/Launcher reload()` now works and triggered an Opie launcher rescan.
  Live filesystem now has 23 `.desktop` entries under `/opt/QtPalmtop/apps`.
- Current PM snapshot on kernel `#39`: `sharpsl-pm/ac_online=1`,
  `/proc/apm=1.13 1.2 0x02 0x01 0x03 0x08 100% -1 ?`,
  but `/proc/apm_bp`/`apm_bios` still report different legacy fields and
  `chg_status=0`. `acin_voltage` sysfs is still missing, so patch
  `0015-sharpsl-pm-ac-sanity-via-max1111.patch` is not in the booted kernel.
- Detailed state: `OPIE_APPS_PM_STATE_2026-05-11.md`.

2026-05-11 handover after session slowdown:

- User reported after app expansion: `appearance` has no icon and likely kills
  Opie/QPE when launched; `Konsole` has no icon and does not work; keymap is
  not loaded; `sysinfo` storage tab is broken and benchmarks crash/hang;
  `security` does not launch.
- Live recovery: moved `appearance.desktop` outside `/opt/QtPalmtop/apps`,
  removed accidental `Settings.disabled` launcher tab, copied several root icon
  aliases, and restarted Opie. `qpe`, `quicklauncher`, and `qss` were alive
  afterward.
- Created detailed next-session handover:
  `HANDOVER_2026-05-11_OPIE_APPS_PM.md`.
