# QEMU borzoi fidelity gaps

Дата: 2026-05-07

Этот файл фиксирует не просто "что не работает", а именно **где поведение QEMU borzoi расходится с реальным SL-C3100/Borzoi** и что стоит чинить в первую очередь.

## Цель

Сделать `QEMU borzoi` более полезным именно как **эталон для bring-up и userspace**, а не только как "машину, на которой иногда грузится 3.11".

Приоритеты ниже упорядочены по полезности для проекта `Cacko-like ROM`.

## P1 — LCD fidelity

Это один из самых важных gaps.

На реальном устройстве для нас критичны:

- правильный ранний вывод kernel console на LCD
- правильная работа `HSYNC`
- корректное поведение `fb0` для старого Qt/Embedded/QPe
- backlight/power path
- ротация и portrait/VGA/QVGA поведение

### Что видно в QEMU source

В [`qemu-build/qemu-9.1.3/hw/arm/spitz.c`](/Users/ivangirya/Downloads/cacko-c3100/qemu-build/qemu-9.1.3/hw/arm/spitz.c:945) прямо есть hack:

- `Bad hack: We toggle the LCD hsync GPIO on every GPIO status read`

То есть `HSYNC` сейчас не моделируется физически корректно, а подделывается ради старых guest'ов, которые busy-wait'ят на этом сигнале.

Также в той же машине есть упрощённая модель LCD/backlight logic:

- [`spitz_lcdtg_transfer()`](/Users/ivangirya/Downloads/cacko-c3100/qemu-build/qemu-9.1.3/hw/arm/spitz.c:615)
- [`spitz_bl_update()`](/Users/ivangirya/Downloads/cacko-c3100/qemu-build/qemu-9.1.3/hw/arm/spitz.c:592)
- wiring SCOOP → LCD backlight через GPIO inputs `bl_bit5` и `bl_power`

### Что реально ожидает `2.6.21`

Сравнение с [`sources/linux-2.6.21.tar.bz2`](/Users/ivangirya/Downloads/cacko-c3100/sources/linux-2.6.21.tar.bz2) показало, что на стороне guest это не "просто framebuffer":

- в `arch/arm/mach-pxa/spitz.c`:
  - `pxa_gpio_mode(SPITZ_GPIO_HSYNC | GPIO_IN)`
  - `set_pxa_fb_parent(&spitzssp_device.dev)`
  - `set_pxa_fb_info(&spitz_pxafb_info)`
  - `spitz_pxafb_info.pxafb_lcd_power = spitz_lcd_power`
- touchscreen stack `corgi-ts` получает callbacks:
  - `.get_hsync_len = spitz_get_hsync_len`
  - `.put_hsync = spitz_put_hsync`
  - `.wait_hsync = spitz_wait_hsync`
- в `drivers/input/touchscreen/corgi_ts.c` ADS7846 sampling делает:
  - busy-wait на `wait_hsync()`
  - потом считает timing через `pxafb_get_hsync_time()`

Иными словами, `HSYNC` для старого Sharp userspace/driver stack нужен не только для "красивого LCD", а ещё и для реалистичного touchscreen timing.

### Что ещё упрощено в LCDTG

В `2.6.21` есть отдельный [`arch/arm/mach-pxa/corgi_lcd.c`](/Users/ivangirya/Downloads/cacko-c3100/sources/linux-2.6.21.tar.bz2), где реализованы:

- power sequencing через `POWERREG0/1`, `PICTRL`, `POLCTRL`
- `lcdtg_hw_init()` для VGA/QVGA
- `lcdtg_suspend()`
- `spitz_lcd_power()` как board-specific hook для `pxafb`

В QEMU тот же `spitz-lcdtg` сейчас моделирует только малую часть поведения:

- `RESCTL` печатает "VGA/QVGA mode"
- `DUTYCTRL` меняет яркость
- `POWERREG0` фактически игнорируется
- нет правдоподобного state machine для `PICTRL/POWERREG1/POLCTRL`

То есть LCD fidelity сейчас расходится с железом по двум отдельным линиям:

1. `HSYNC` semantics
2. `LCDTG/power sequencing`

### Почему это важно для нас

Мы уже видели два независимых класса проблем, где fidelity LCD реально влияет на выводы:

1. `2.6.32` vs hardware bring-up:
   - на железе при выборе ядра экран просто гаснет
   - в QEMU поведение LCD path может маскировать ранние board/display расхождения

2. `QPe` / Qt/E:
   - старый userspace чувствителен к `fb0`, stride, hsync/poll loops и вообще к old Sharp display expectations

### Что проверять / улучшать

- Реальный `HSYNC`, а не hack через toggle-on-read
- Сверка `fb0 stride`, geometry, timing и rotate semantics с железом
- Проверка, соответствует ли модель LCDTG тому, что ждут `2.4/2.6.21` SharpSL kernels
- Проверка, достаточно ли точно моделируется backlight/power sequencing

### Практический patch plan для QEMU

Первый реалистичный шаг не обязательно "идеально эмулировать горизонтальную развёртку". Для проекта полезнее staged-подход:

1. Ввести **strict LCD mode** для `borzoi/spitz`, где `HSYNC` больше не дёргается от каждого `GPLR` read.
2. Оставить временный compatibility mode с текущим hack, чтобы не потерять старые гостевые сценарии.
3. В strict mode подавать `HSYNC` только от `LCD` event path, а не от `pxa2xx_gpio_read_notifier()`.
4. Расширить `spitz-lcdtg` так, чтобы он хотя бы хранил и применял состояние `PICTRL`, `POWERREG1`, `POLCTRL`, а не только `RESCTL/DUTYCTRL`.
5. После этого отдельно сравнить поведение:
   - `2.6.21-control`
   - `2.6.32`
   - `QPe` touchscreen/font path

Это даст измеримый выигрыш в fidelity без попытки сразу сделать полный cycle-accurate LCD controller.

### Что уже сделано локально

В локальном дереве `QEMU 9.1.3` добавлен machine-property:

- `strict-lcd=on|off`

Файл:
- [`qemu-build/qemu-9.1.3/hw/arm/spitz.c`](/Users/ivangirya/Downloads/cacko-c3100/qemu-build/qemu-9.1.3/hw/arm/spitz.c:1)

Поведение:

- `strict-lcd=off` — старый compatibility mode:
  - `HSYNC` дёргается и от `VSYNC`, и от `GPLR` reads
- `strict-lcd=on` — первый fidelity-oriented режим:
  - hack через `pxa2xx_gpio_read_notifier()` отключён
  - `GPIO22/HSYNC` driven только от LCD event path (`VSYNC` callback)

Пример запуска:

```bash
./qemu-system-arm -M borzoi,strict-lcd=on ...
```

Это пока не "идеальная LCD эмуляция", но уже полезный первый переключатель для сравнения гостевого поведения с и без самого грубого HSYNC compatibility hack.

## P1 — Power / suspend / wake fidelity

Сейчас это второй главный gap.

На железе у нас уже были реальные расхождения по suspend/resume:

- после wake на `3.11.3` сыпались `EXT2-fs` ошибки
- `mmc0: card aaaa removed`
- циклы ошибок на `mmcblk0p2`

### Что видно в QEMU source

- в [`qemu-build/qemu-9.1.3/hw/arm/pxa2xx_gpio.c`](/Users/ivangirya/Downloads/cacko-c3100/qemu-build/qemu-9.1.3/hw/arm/pxa2xx_gpio.c:100) есть общий bitmap wake GPIO
- логика wake-up там generic, не sharp-specific
- в [`qemu-build/qemu-9.1.3/hw/arm/pxa2xx.c`](/Users/ivangirya/Downloads/cacko-c3100/qemu-build/qemu-9.1.3/hw/arm/pxa2xx.c:308) есть комментарии про suspend return address, но это далеко не полная модель Sharp power path

### Что это значит

QEMU может быть достаточно хорош для обычного boot, но пока почти точно не является достоверной моделью:

- suspend sequencing
- wake GPIO sources
- storage stability across sleep
- interaction SCOOP / power rails / SD / CF after resume

## P1 — Storage fidelity

Storage для нас критичен, и тут расхождения уже известны.

### CF / microdrive

В [`qemu-build/qemu-9.1.3/hw/arm/spitz.c`](/Users/ivangirya/Downloads/cacko-c3100/qemu-build/qemu-9.1.3/hw/arm/spitz.c:748) microdrive просто жёстко прикручивается через:

- `spitz_microdrive_attach()`
- `pxa2xx_pcmcia_attach(cpu->pcmcia[slot], md)`

Это полезно для boot, но всё ещё упрощённая модель CF/PCMCIA мира.

### SD / MMC

QEMU wiring SD host есть:

- [`pxa2xx_mmci_handlers(cpu->mmc, ...)`](/Users/ivangirya/Downloads/cacko-c3100/qemu-build/qemu-9.1.3/hw/arm/spitz.c:956)

Но по историческим логам и нашим тестам:

- SD path в QEMU менее надёжен, чем IDE microdrive path
- поведение вокруг partition table / timeouts / sleep state заметно отличается от железа

### Что это значит

Для kernel bring-up и базового boot `IDE/CF` в QEMU пока полезнее, чем `SD/MMC`, но для настоящей ROM на C3100 это недостаточно.

## P2 — USB device / gadget fidelity

Это отдельный крупный gap.

### Что видно по source

В `spitz.c` есть только USB host/OHCI wiring, а не полноценный PXA27x UDC gadget path.

По факту мы уже подтвердили практически:

- `g_ether` / `pxa27x_udc` на железе можно хотя бы загружать
- в QEMU gadget-side эквивалентного real path нет

### Что это ломает

- тестирование `usb0` / CDC-ECM / RNDIS в эмуляторе
- отладку `pxa27x_udc`
- сравнение `USB reset` циклов между железом и эмуляцией

Для нашего проекта это важно, но после LCD/power/storage.

## P2 — Boot ROM / pre-kernel init fidelity

Это старый, но всё ещё важный gap.

Даже после прогресса с `2.6.32`, сама машина по-прежнему не моделирует полноценно ту pre-kernel среду, на которую рассчитывали старые SharpSL ядра.

Практически это означает:

- старые ядра могут ломаться в QEMU раньше или иначе, чем на железе
- часть bring-up различий относится к отсутствующей ROM/pre-boot инициализации, а не к самому Linux

## P3 — Input / special device fidelity

Сюда относятся:

- touchscreen realism beyond "device exists"
- lid/tablet/power key semantics
- LED / charger / battery finer semantics
- Sharp-specific `/dev/*` expectations

Это важно для `QPe` и polishing, но пока не первый блокер.

## Что уже достаточно хорошо

Несмотря на gaps, QEMU borzoi уже полезен и не нулевой:

- PXA270 CPU + базовый SoC
- NAND boot path
- CF microdrive boot path
- framebuffer как таковой
- keyboard matrix
- SCOOP базового уровня
- touchscreen presence

Этого уже хватает для:

- boot/path bring-up
- сравнения `2.6.21` и `2.6.32`
- userspace экспериментов
- `QPe` forensic debugging

## Практический приоритет работ

1. Улучшить **LCD fidelity**
2. Улучшить **power/suspend/wake fidelity**
3. Улучшить **storage fidelity**, особенно `SD/MMC`
4. Потом уже gadget USB

## Что считать первым успешным улучшением

Хороший первый deliverable для QEMU fidelity — это не "идеальная машина", а один конкретный measurable gain, например:

- убрать hacky `HSYNC` path и получить более реалистичное LCD поведение
или
- добиться более правдоподобного `MMC/SD` поведения на boot/resume

Это даст больше пользы, чем сразу пытаться чинить всё сразу.
