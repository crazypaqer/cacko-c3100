# Linux 2.6.32 SharpSL QEMU Fix

## Что ломалось

`zImage` падал в `qemu-system-arm -M borzoi` ещё до входа в normal kernel.

Точная причина: `arch/arm/boot/compressed/head-sharpsl.S` игнорирует уже
переданный bootloader'ом `machine_id` и начинает autodetect через прямые MMIO
пробы. Самая первая проба:

```asm
mov   r1, #0x10000000
ldrh  r3, [r1, #8]
```

Это чтение ревизии `TC6393` для Tosa. На `borzoi` в QEMU это окно не
эмулируется, поэтому получается `Invalid read at addr 0x10000008` и загрузка
обрывается ещё в `zImage`.

Это была только первая проблема. После её исправления всплыл второй, уже глубже
в обычном ARM startup:

- современный `ld` автоматически добавлял `.note.gnu.build-id` в начало
  `vmlinux`;
- raw `Image` этот note не содержит;
- из-за этого link-time адреса normal kernel уезжали на `0x40`, и после
  `MMU on` ядро прыгало в неверное место внутри `__mmap_switched`.

Симптом был такой: вместо нормального пролога `__mmap_switched` исполнялся
`stm r7, {r0, r4}` по неправильному адресу, после чего происходил немедленный
`data abort` на `0xffff0010`.

## Что меняют патчи

Патч `patches/kernel-2.6.32/0001-sharpsl-trust-bootloader-machine-id.patch`
сначала доверяет уже переданному `machine_id`, если это один из известных
SharpSL типов (`poodle/corgi/shepherd/husky/tosa/spitz/akita/borzoi`).

Если bootloader не передал валидный ID, старый probe-path остаётся как fallback.

Это даёт два полезных эффекта:

- `qemu borzoi` перестаёт падать на пустом `CS4` окне.
- `kexecboot` на реальном устройстве тоже идёт по безопасному пути, потому что
  уже передаёт корректный `machine_id`.

Патч `patches/kernel-2.6.32/0003-arm-drop-gnu-build-id-notes.patch` выбрасывает
`.note.gnu.build-id` из linker script'ов normal kernel и compressed wrapper,
чтобы старое ARM-ядро собиралось корректно современным binutils.

Именно сочетание `0001 + 0003` даёт рабочую загрузку `2.6.32` в `qemu`.

## Как применить

Если дерево ядра лежит, например, в `/home/parallels/linux-2.6.32`:

```bash
/Users/ivangirya/Downloads/cacko-c3100/apply-kernel-2.6.32-qemu-fix.sh /home/parallels/linux-2.6.32
```

## Что пересобрать

Минимально:

```bash
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- oldconfig
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- KCFLAGS="-fcommon -fgnu89-inline" zImage
```

Если нужны модули:

```bash
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- KCFLAGS="-fcommon -fgnu89-inline" modules
```

## Как проверить в QEMU

```bash
./qemu-build/qemu-9.1.3/build/qemu-system-arm \
  -M borzoi -m 64 \
  -kernel /path/to/your/zImage \
  -append "console=ttyS0,115200 init=/bin/sh panic=1 loglevel=8" \
  -nographic
```

Ожидаемое отличие от старого поведения: ядро должно уйти дальше раннего
`head-sharpsl`, пройти `__mmap_switched` и начать обычную загрузку.

С текущим patched образом в `qemu` подтверждён уже нормальный boot до VFS panic
на отсутствии `root=`:

```text
VFS: Cannot open root device "<NULL>" or unknown-block(0,0)
Kernel panic - not syncing: VFS: Unable to mount root fs on unknown-block(0,0)
```

То есть ранний ARM handoff уже исправлен; дальше нужен только корректный
`root=`/initramfs/rootfs для полного userspace boot.

## Как проверить на устройстве

Через `kexecboot`/SD boot:

- заменить `zImage` в boot-разделе на пересобранный;
- загрузить entry для `2.6.32`;
- смотреть serial/log по возможности.

На устройстве этот патч не должен ломать старый ROM fallback: если `machine_id`
не пришёл, код продолжит старый autodetect.
