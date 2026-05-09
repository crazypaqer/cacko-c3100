# 2.6.32 hardware-debug builds — patch 0002 hypothesis + LED markers

Дата: 2026-05-08
Цель: понять, почему 2.6.32 (build #10) запускается в QEMU borzoi,
но виснет на реальном SL-C3100 без видимого вывода (UART недоступен).

## Главная гипотеза: patch 0002 (early IO mapping)

**gcc-12 — НЕ виновен.** Опровергается напрямую:
2.6.21 (Sharp OEM ядро) собирается тем же gcc-12 на той же VM и
**успешно работает на реальном железе** SL-C3100. Если бы gcc-12
ломал ARM/PXA codegen, 2.6.21 тоже бы не загружалось — но оно
загружается. Значит gcc-12 не является корневой причиной.

Реальные различия между «работает на железе» (2.6.21) и
«не работает на железе» (2.6.32):

1. **2.6.21** — Sharp OEM kernel, патчи писались под реальное железо
   и оригинальную Sharp early-init цепочку. Он `head.S` не трогает
   и мапит full PXA I/O window как делает оригинальный ARM head.S
   loop.

2. **2.6.32** — наш бэкпорт + 10 numbered patches. Среди них особенно
   подозрителен **patch 0002** (`0002-arm-head-debug-io-do-not-clobber-high-vectors`):
   - модифицирует `arch/arm/kernel/head.S` строго для `CONFIG_ARCH_PXA`,
   - заменяет full I/O loop на запись **одной 1MB section** для
     раннего UART debug,
   - комментарий патча: «Mapping the full PXA I/O window up to
     0xffffffff clobbers the 0xffff0000 high-vectors slot before the
     real vectors page exists. One section is enough for the early
     UART block.»
   - Этот патч был написан, чтобы обойти QEMU-специфичный конфликт
     debug-IO mapping с high-vectors. На реальном железе:
       (a) этого конфликта может не быть в принципе (QEMU TCG
           иначе обрабатывает page table walks ARMv5);
       (b) ограничение early IO до одной секции **гарантированно**
           обрезает доступ к памяти за пределами 1MB от physio base
           (`r3 = MACHINFO_PHYSIO`), что для PXA270 — это весь
           memory-controller / NAND / SCOOP блок, который Sharp/OEM
           ядро мапит полностью.

   Реальный PXA270 в early-boot к моменту прохождения этого участка
   `head.S` ещё может ходить по тем самым 0xffff0000 high-vectors,
   которые «защищает» патч; на железе тот регион пуст и не используется,
   но ВЕРХНИЕ I/O windows нужны.

3. **Чистый образ без patch 0002 на железе никогда не тестировался.**
   Все hardware-тесты 2026-05-07 шли с уже-патченным head.S.

## Эксперимент: построить тест-образ без patch 0002

Конкретное предложение: собрать 2.6.32 со всеми патчами **кроме 0002**
+ LED debug маркерами. На железе:

- если зажигаются маркеры 1-4 (а раньше LED были молчаливыми) →
  patch 0002 однозначно виновен, исключаем его из patch queue;
- если LED по-прежнему молчат → копаем дальше (patch 0001 / machine
  ID, bootloader handoff, NAND tags).

Тестовый билд:
- `zImage-2.6.32-nopatch0002-led` — 2.6.32 - patch0002 + LED debug, gcc-8
- patch файл: `patches/led-debug-2.6.32-nopatch0002.patch`
  (содержит revert head.S из 0002 + добавление LED debug в spitz.c —
  применяется к текущему дереву где 0002 уже стоит).

## Toolchain notes (вспомогательное)

Изначальный план был использовать «более старый» toolchain как
независимую переменную для bisect. Сейчас, после опровержения
gcc-гипотезы, это просто страховка: gcc-8 даёт _чуть_ другой
кодген, но мы НЕ ожидаем, что от этого что-то поменяется на
железе. Если поменяется — узнаем что-то новое; если нет — норма.

**Установленный gcc-8:** Debian gcc-8.4.0-1cross1 из snapshot.debian.org
(deb от 2020-03-05), `arm-linux-gnueabi-gcc-8` под нативным aarch64.
Установлен через `dpkg -i` пятью deb-пакетами + symlink
`/usr/lib/aarch64-linux-gnu/libisl.so.23 → libisl.so.22`.
Доступен на VM как `/usr/bin/arm-linux-gnueabi-gcc-8` (parallels:`123wert`)
плюс wrapper `~/.local/bin/arm-linux-gnueabi-gcc → gcc-8` для kbuild.

Linaro 4.8 как просил пользователь — недоступен для arm64 host
(release.linaro.org/archive снёс папку, и для aarch64 они никогда
не выкладывали 4.x toolchains: только x86_64/i686 host).

## LED debug patches

Три патча для визуальной диагностики boot-progress без UART:

- `patches/led-debug-2.6.32.patch` — для 2.6.32 (с patches 0001-0010 включая 0002)
- `patches/led-debug-2.6.32-nopatch0002.patch` — combined: revert 0002 + LED debug
- `patches/led-debug-3.11.3.patch` — эталон-калибровка (3.11.3 точно бутается на железе)

Маркеры мигают обоими LED одновременно (PA11 = SCOOP_GPCR bit1 = green,
PA17 = bit7 = amber) на SCOOP1 @ 0x10800020 (GPCR direction) /
0x10800024 (GPWR data). Прямой ioremap, без зависимости от
gpio_led platform driver — срабатывают _до_ обычной GPIO-инициализации.

Маркер → число вспышек:
- 1 = после `pxa_map_io()` / `pxa27x_map_io()` (paging + iotable_init)
- 2 = после `pxa27x_init_irq()` (IRQ controller live)
- 3 = в конце `spitz_init()` (init_machine done) — только в 2.6.32
- 4 = `core_initcall` (subsys init reached)

## Build invocation

```sh
ssh parallels@10.211.55.4
export PATH=~/.local/bin:$PATH    # arm-linux-gnueabi-gcc → gcc-8
cd ~/linux-2.6.32

# Для теста patch 0002 hypothesis: revert 0002, оставить LED debug
patch -p1 -R < ~/Downloads/cacko-c3100/patches/kernel-2.6.32/0002-arm-head-debug-io-do-not-clobber-high-vectors.patch
# (LED debug уже применён в дереве)

cp /home/parallels/linux-2.6.32-codex/.config .config
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- oldconfig
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- KCFLAGS="-fgnu89-inline" -j2 zImage
```

`-fgnu89-inline` обязателен для 2.6.32 на любом gcc≥5 — без него
куча `extern inline` callsites валятся в `multiple definition`.

## Результаты сборок

### gcc-8 + LED debug + patch 0002 (control)

- gcc version: `arm-linux-gnueabi-gcc-8 (Debian 8.4.0-1) 8.4.0`
- Result: OK, 0 errors, 1086 warnings (бенайн)
- zImage size: 1 773 992 B, md5 `f39ff03442e3156547c1ba4ba8838962`
- Локально: `zImage-2.6.32-gcc8-led`
- QEMU smoke: ✓ kernel doходит до VFS panic на /dev/sda (см. `qemu-2632-gcc8-boot.log`)

### gcc-12 + LED debug + patch 0002 (control, current build)

- gcc version: `arm-linux-gnueabi-gcc (Debian 12.2.0-14) 12.2.0`
- Result: OK, 0 errors, 1109 warnings
- zImage size: 1 771 808 B, md5 `c842c6f454765d51e3f89c8586c6470a`
- Локально: `zImage-2.6.32-gcc12-led`
- QEMU smoke: ✓ identical boot path к gcc-8 build (см. `qemu-2632-gcc12-boot.log`,
  diff = 36/1129 строк, всё косметическое)

### gcc-8 + LED debug + БЕЗ patch 0002 (тест-билд гипотезы)

- gcc version: `arm-linux-gnueabi-gcc-8 (Debian 8.4.0-1) 8.4.0`
- Result: OK, 0 errors, 1086 warnings (тот же бенайн шум)
- zImage size: 1 773 992 B, md5 `f7569de9b0134ba8f400af698f4a7646`
- Локально: `zImage-2.6.32-nopatch0002-led`
- QEMU smoke: ✓ boots fully, тот же VFS panic на /dev/sda
  (см. `qemu-2632-nopatch0002-boot.log`).

**Diff QEMU-логов «с 0002» vs «без 0002» (gcc-8 vs gcc-8):**
12 различающихся строк из 1129 — все косметические:
- build timestamp (#1 vs #3),
- BogoMIPS calibration (3355 vs 2300 — gcc/init layout artifact),
- pfn shift в sharp-param (669803 vs 669XXX),
- адреса функций в стеке pre-existing GPIO-22 warning.

**В QEMU patch 0002 не нужен**: без него ядро бутается так же, как
с ним. Это значит, что либо QEMU 7.2.22 уже исправил тот баг,
ради которого 0002 был написан, либо 0002 был прецеденчной
страховкой, которая никогда не была обязательной.

Ключевой следующий шаг — **тестировать no-0002 на железе.**
Если на железе LED маркеры зажигаются дальше (или появляются
там, где раньше LED были молчаливыми) — patch 0002 однозначно
ломал early-boot на реальном PXA270, и его нужно дропнуть из
patch queue.

## Финальные артефакты

| File | md5 | Notes |
|------|-----|-------|
| `patches/led-debug-2.6.32.patch` | `53dfdc02d21798ecad780063a618b5e0` | LED debug к ванильному 2.6.32 spitz.c (works на любой 0001-0010 базе) |
| `patches/led-debug-2.6.32-nopatch0002.patch` | `1fc4e48f14805e3d1d170c05e58b21af` | combined: revert 0002 (head.S) + LED debug (spitz.c), `patch -p1` к текущему дереву с 0001-0010 |
| `patches/led-debug-3.11.3.patch` | `a2f2eabcf1fac46f7954828029e99f43` | LED debug к ванильному 3.11.3 spitz.c |
| `zImage-2.6.32-gcc8-led`         | `f39ff03442e3156547c1ba4ba8838962` | gcc-8.4 + LED + patch 0002, QEMU ✓ |
| `zImage-2.6.32-gcc12-led`        | `c842c6f454765d51e3f89c8586c6470a` | gcc-12.2 + LED + patch 0002, QEMU ✓ |
| `zImage-2.6.32-nopatch0002-led`  | `f7569de9b0134ba8f400af698f4a7646`    | gcc-8.4 + LED БЕЗ patch 0002 — **primary hardware test**, QEMU ✓ |
| `qemu-2632-gcc8-boot.log`        | — | 1129 строк QEMU borzoi serial |
| `qemu-2632-gcc12-boot.log`       | — | 1129 строк, identical path |
| `qemu-2632-nopatch0002-boot.log` | — | 1129 строк, identical path к with-0002 build |

## Дальнейшие шаги (revised)

1. **Калибровка на железе с 3.11.3 + LED debug.** Подтвердить, что
   SCOOP1-LED доступ корректен — LED 1→2→4 в ритме ~150ms.
2. **2.6.32 + LED + patch 0002 (gcc-8 или gcc-12 — любой).** Зафиксировать
   какие маркеры зажигаются на железе.
3. **2.6.32 + LED БЕЗ patch 0002.** Сравнить с шагом 2.
   - **Маркеры зажигаются дальше → patch 0002 виновен**, исключаем его
     из patch queue, продвигаем по обычной отладке поверх.
   - **Маркеры зажигаются так же** → patch 0002 не главный bottleneck,
     копаем в bootloader handoff (r1 machine ID — patch 0001),
     NAND tags, или ATAGs.
4. Если шаги 2-3 ничего не показали (LED полностью молчат) — это
   само по себе важная информация: значит ядро не доходит даже до
   `pxa_map_io()` (то есть зависает в decompressor / `head.S` /
   ARM IRQ vector setup). В этом случае единственный путь дальше —
   физический серийный кабель и UART boot debug.