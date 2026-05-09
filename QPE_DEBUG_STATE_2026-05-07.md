# QPe GUI debug session — 2026-05-07 state

## TL;DR
Sharp char shim driver, /proc/apm_bp/_bios/chg_status, touchscreen symlink — все
работает. **qpe-patched всё ещё segfaultит на том же адресе** — корневая
причина в libc-2.2.2 ABI mismatch с современным ARM, не в недостающих устройствах.

## Что добавлено и работает (артефакты на VM)

### Kernel patches (в `/home/parallels/linux-2.6.32/`)
- `kernel/signal.c` — printk `qpe-sigtrace:` логирует ВСЕ сигналы в qpe* процессы
  (sig + target pid/comm + sender pid/comm + si_code + group)
- `arch/arm/mm/fault.c` — printk `qpe-fault:` дампит pc/lr/sp + r0..r10/fp/ip
  при SEGV в qpe*
- `fs/open.c` — `qpe-trace: open(...)` (был раньше)
- `drivers/char/apm-emulation.c` — Sharp APM ioctl shim (был раньше)
- `drivers/video/pxafb.c` — Sharp pxafb ioctl shim (был раньше)
- **NEW**: `drivers/misc/sharp_char_shim.c` — character devices
  `/dev/sharp_{buz,led,fl,tm,kbdctl}` + procfs `/proc/apm_bp`,
  `/proc/apm_bios`, `/proc/driver/battery/chg_status`
- `drivers/misc/Makefile` — добавлено `obj-y += sharp_char_shim.o`

### Сборка
```
cd /home/parallels/linux-2.6.32
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- KCFLAGS=-fgnu89-inline -j$(nproc) zImage
```
**`-fgnu89-inline` обязателен** иначе gcc 12 emit'ит `return_address` дважды
(extern inline → C99 vs GNU semantics).

### zImage'ы
- `/tmp/zImage-2.6.32-sharp-shim` — старый (без sharp_char_shim, без reg dump)
- `/tmp/zImage-2.6.32-sigtrace` — + signal trace
- `/tmp/zImage-2.6.32-faulttrace` — + fault PC/LR
- `/tmp/zImage-2.6.32-charshim` — + sharp_char_shim
- **`/tmp/zImage-2.6.32-charshim2`** — текущий, charshim + full reg dump

### Rootfs
- `/tmp/cacko-rootfs.img` — original Cacko OABI 600M
- `/tmp/cacko-rootfs-debug.img` — debug copy с заменённым `S99qpe`

### Скрипты на VM
- `/tmp/qemu-charshim-launch.sh` — текущий launcher (zImage-charshim2 + loglevel=8)
- `/tmp/S99qpe-debug3.sh` — текущий init: дампит /proc/bus/input, fb0, sharp dev,
  /proc/apm_bp/_bios, запускает qpe-patched один раз
- `/tmp/sharp_char_shim.c` — копия модуля (на хосте Mac тоже есть)

### Локальные файлы (Mac)
- `/tmp/sharp_char_shim.c`
- `/tmp/S99qpe-debug3.sh`
- `/tmp/qemu-charshim-launch.sh`
- `/tmp/qpe-extract/qpe-patched` — извлечённый бинарь
- `/tmp/qpe-extract/lib{qpe,qte,sl,zdtm,c-2.2.2}.so*`

## Диагностика segfault

Аппаратный test pass:
```
/dev/input/event0      — ADS7846 Touchscreen (real, char 13:64)
/dev/sharp_buz/.../led — sharp_char_shim (char 10:dynamic)
/dev/ts → /dev/input/event0  (symlink)
/dev/fl → /dev/sharp_fl       (symlink)
/proc/apm_bp           — "1.16 1.2 0x03 0x01 0x00 0x00 100% -1 ?"
/proc/apm_bios         — то же
/proc/driver/battery/chg_status — "0"
```

Все теперь open() = success, но **qpe-patched падает на том же** PC=0x408126f0.

### Trace перед сегфолтом
```
sharp-apm-shim: cmd=0x800441cb nr=203 -> 0
sharp-apm-shim: cmd=0xc00441cc nr=204 -> 0
open /tmp/qcop-msg-/.../qpe-patched -2
sharp-apm-shim: cmd=0x413c (HINGE_STATE) -> 3
open /dev/fl = 9
sharp_char_shim: ioctl cmd=0x64 arg=0x0
open /proc/driver/battery/chg_status = 9
open /proc/apm = 10
open /proc/apm_bp = 10
open /proc/apm_bios = 10
qpe-fault: pid=535 sig=11 addr=0xef080000 fsr=0x5 pc=0x408126f0 lr=0x40508838
  r0=ef080000 r1=4072e818 r2=ef080000 r3=000070a0 r4=00000001 r5=0000709c r6=00000001
  r7=0009a0e8 r8=0000709c r9=00004dc0 r10=4075d374 fp=beacf0f0 ip=beacf0f4
```

### Распределение библиотек (из /proc/PID/maps, ловится в S99qpe-debug.sh)
```
00008000-0008e000 qpe-patched .text
00095000-0009a000 qpe-patched .data
40000000-40019000 ld-2.2.2.so
40022000-4019e000 libqpe.so.1.5.0
401b1000-401b7000 libcrypt-2.2.2.so
401e6000-40349000 libsl.so.1.1.0       (libsl)
4035c000-40740000 libqte.so.2.3.2      (Qt/Embedded)
4076a000-4078f000 libm-2.2.2.so
40798000-408a1000 libc-2.2.2.so        ← PC и LR здесь
408b3000-408f3000 libzdtm.so.1.0.0
40923000-40925000 libdl-2.2.2.so
40cb3000-40d49000 /dev/fb0 (mmap, 0x96000=480*640*2 ✓)
bed7f000-bed9a000 [stack]
```

### Локализация PC и LR
- **PC=0x408126f0** = libc base 0x40798000 + offset 0xae6f0
- LR=0x40508838 = libqte 0x4035c000 + offset 0x1ac838
  → **`refFont__14QMemoryManagerRC8QFontDef`** (Qt/E font cache lookup)

### libc функция содержащая PC
Безымянная internal функция между `re_set_syntax` (0xac8d0) и
`re_compile_pattern` (0xb133c). Function prologue at 0xac908:
```
ac908:  push  {r4-r10, fp, ip, lr, pc}
ac914:  sub   sp, sp, #2192    @ 2200 byte stack frame
```
Это `regex_compile()` — древний glibc 2.2 internal.

### Точка краша — disasm
```asm
ae6e8:  add  r0, r0, #1             ; r0++
ae6ec:  cmp  r0, r4
ae6f0:  bcs  ae704                  ← reported faulting PC (но это branch!)
ae6f4:  ldr  r2, [ip, r0, lsl #2]
ae6f8:  ldr  r3, [r9, r0, lsl #2]
```
PC=branch, но регистры показывают r0=0xef080000, r2=0xef080000.
Это значит что **при предыдущей итерации** `cmp r0, r4` уже компарил
"плохое" значение, и краш на самом деле в загрузке `r2` или `r3` где-то выше.

**Ключевое**: r0 = 0xef080000 — это явно НЕ счётчик цикла а pointer
который был передан как вход. Значит regex_compile получает плохой
pattern от `QMemoryManager::refFont`.

### Гипотеза
Qt/E refFont передаёт в glibc regex compile `QFontDef` member (имя шрифта)
который указывает на 0xef080000 — uninitialized или corrupt.

Возможные причины:
1. `QFontDef` struct layout mismatch между Qt/E build vs нашим Cacko binary
2. Sharp 2.4 ядро мапило память в 0xef000000 для font cache, на которой
   Qt/E полагается; на нашем 2.6.32 это unmapped
3. `_IO_FILE` struct из glibc 2.2 имеет другой layout под Sharp's libc и
   refFont читает stale указатель

`/proc/iomem` подтверждает что **0xef000000 регион не существует**
в нашей системе — System RAM 0xa0000000–0xa3ffffff.

## Следующие шаги (приоритет ↓)

### 1. Запустить qpe-patched под gdb / strace
- Установить `gdb`/`strace` в rootfs (debugfs write)
- `gdb -batch -ex 'run -qws' -ex bt -ex 'info reg'` поймает stack trace
  что именно вызывает regex compile из refFont

### 2. Посмотреть на содержимое 0xef080000 которое qpe-patched ОЖИДАЕТ
- Проверить Sharp 2.4 kernel: `grep -rn '0xef080000\|EF080000' /home/parallels/cacko-1.23-kernel-2.4.20`
- Если это font cache / param block — добавить kernel module который
  делает `ioremap`+`vm_insert_page` на этот VA для qpe-patched

### 3. Альтернатива: заменить qpe-patched на rebuilt qpe
- Найти OPIE / vanilla Qt/Embedded 2.3.x для PXA270
- Или собрать qpe из исходников Cacko с нашими 2.6.32 заголовками

### 4. Проверить pxafb stride (TODO from user plan)
- В QEMU `cat /sys/class/graphics/fb0/stride` (мы уже видели size 0x96000)
- Сравнить с Sharp 2.4 ожиданием (640*2 vs 480*2 в portrait)

### 5. Тест touchscreen независимо от QPe
- evtest /dev/input/event0
- VNC :22 + click → check ABS_X, ABS_Y events

## Файлы для очистки (если переходим к новому подходу)
- `/tmp/qpe-{trace,sigtrace,faulttrace,charshim}.log` — старые логи
- `/tmp/cacko-rootfs-{debug,patched-smoke,pre-init}.img` — снэпшоты
- `/tmp/zImage-2.6.32-{sharp-shim,sigtrace,faulttrace,charshim}` — старые

## Команда быстрого возобновления
```bash
ssh parallels@10.211.55.4 "
  pkill -9 qemu-system-arm
  bash /tmp/qemu-charshim-launch.sh
  sleep 50
  grep -aE 'qpe-fault|qpe-trace|sharp' /tmp/qpe-charshim.log | tail -40
"
```
