# Диагноз: Linux 2.6.32 VFS Panic при root=/dev/hda

**Дата:** 2026-05-07  
**Ядро:** `zImage-2.6.32-headfix-0003-device` (patches 0001–0006 applied)  
**Статус:** ✅ Диагноз полный, решение готово к сборке

---

## Симптом

```
VFS: Cannot open root device "hda" or unknown-block(3,0)
Please append a correct "root=" boot option; here are the available partitions:
1f00   mtdblock0
1f01   mtdblock1
1f02   mtdblock2
Kernel panic - not syncing: VFS: Unable to mount root fs on unknown-block(3,0)
```

Ядро доходит до VFS (patches 0001+0003 починили head-sharpsl.S), но `/dev/hda`
не появляется, хотя QEMU получает `-drive if=ide,file=qemu-debian-rootfs.img`.

---

## Корневая причина

### Цепочка событий в QEMU boot log

```
pcmcia_socket pcmcia_socket0: pccard: PCMCIA card inserted into slot 0  ← QEMU сигналит карту
[...NAND scan: 1024 bad blocks...]
Uniform Multi-Platform E-IDE driver                                       ← IDE core init
ide-gd driver 1.18                                                        ← ide-gd init
[...ещё драйверы...]
pcmcia_socket pcmcia_socket1: pccard: PCMCIA card inserted into slot 1
[...audio, TCP...]
VFS: Cannot open root device "hda" or unknown-block(3,0)                  ← /dev/hda НЕТ
```

Ключевое: между "pccard: PCMCIA card inserted" и "VFS panic" **нет строки**
`ide-cs: hda: ...`. Это означает — `ide-cs` не забиндился к карте.

### Почему ide-cs не биндится

`ide-cs` (драйвер в `drivers/pcmcia/ide-cs.c`) биндится к PCMCIA карте через
таблицу `ide_ids[]`, которая требует CIS tuple `CISTPL_FUNCID = 4` (Fixed Disk).

QEMU при эмуляции CF/IDE через PCMCIA контроллер (`-drive if=ide` для borzoi)
**не генерирует этот CIS tuple**. В результате:

```
pcmcia_bus_match():
  card has no CISTPL_FUNCID tuple
  → PCMCIA_DEVICE_FUNC_ID(4) — NO MATCH
  → manufacturer IDs — NO MATCH (QEMU uses generic IDs not in ide_ids[])
  → ide-cs.probe() never called
  → /dev/hda never created
```

### Почему это не проблема для 3.11.3

В `3.11.3` используется `pata_pcmcia` (libata), а не `ide-cs`. `pata_pcmcia` в
3.11.3 содержит более широкий список manufacturer ID и имеет дополнительный
fallback механизм. Кроме того, в 3.11.3 PCMCIA bus matching был доработан для
работы с CF картами без полного CIS.

Статус из `STATUS.md`:
```
pata_pcmcia + IDE микро-drive (/dev/sda) | ✅ — основной путь для rootfs
```

---

## Конфиг-дельта: причина

| Параметр | 2.6.32 (сейчас) | 3.11.3 (работает) |
|---|---|---|
| `CONFIG_IDE` | `y` | `not set` |
| `CONFIG_BLK_DEV_IDECS` | `y` | `not set` |
| `CONFIG_ATA` | `not set` | `y` |
| `CONFIG_ATA_SFF` | `not set` | `y` |
| `CONFIG_PATA_PCMCIA` | `not set` | `y` |
| `CONFIG_PATA_PXA` | `not set` | `y` |
| `CONFIG_SCSI` | `not set` | `y` |
| `CONFIG_BLK_DEV_SD` | `m` | `y` |
| Имя устройства | `/dev/hda` (целевое) | `/dev/sda` (реальное) |

---

## Решение

### Вариант A: пересобрать 2.6.32 с pata_pcmcia (РЕКОМЕНДУЕТСЯ)

Переключиться с `ide-cs` на `pata_pcmcia` — тот же подход что в рабочем 3.11.3.

```bash
# В VM (или через wrapper):
cd /home/parallels/linux-2.6.32
sh /media/psf/zaurus/patches/kernel-2.6.32/0007-config-ide-to-pata-pcmcia.sh
yes '' | make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- oldconfig
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- \
     KCFLAGS="-fcommon -fgnu89-inline -Wno-error -Wno-implicit-function-declaration" \
     -j4 zImage modules
```

Или одной командой с Mac:
```bash
./build-2632-pata-in-vm.sh
```

Результат: `built-modules/zImage-2.6.32-pata`, root device = `/dev/sda`.

**QEMU тест:**
```bash
./run-qemu-borzoi.sh 2632-pata-sh   # smoke: до shell
./run-qemu-borzoi.sh 2632-pata      # полный init boot
```

**Реальное железо (kexecboot):** `root=/dev/sda2` для SD, `root=/dev/sda`
для microdrive (Hitachi 4GB CF-ATA).

### Вариант B: патч ide-cs для более агрессивного matching

Добавить в `ide_ids[]` catch-all запись для карт без FUNCID:

```c
/* drivers/pcmcia/ide-cs.c */
static struct pcmcia_device_id ide_ids[] = {
    PCMCIA_DEVICE_FUNC_ID(4),
+   /* Fallback: cards without CISTPL_FUNCID (e.g. QEMU emulated CF) */
+   PCMCIA_DEVICE_FUNC_ID(0),
    ...
    PCMCIA_DEVICE_END,
};
```

Это менее чистое решение — может привести к конфликтам с non-IDE PCMCIA картами.
Кроме того, сохраняет старый IDE stack с его ограничениями.

**Вариант A предпочтительнее.**

---

## Изменение имени устройства (важно!)

| Контекст | Старое (ide-cs) | Новое (pata_pcmcia) |
|---|---|---|
| QEMU root | `root=/dev/hda` | `root=/dev/sda` |
| Реальный HW microdrive | `root=/dev/hda` | `root=/dev/sda` |
| Реальный HW SD p2 | (не менялось) | `root=/dev/sda2` |
| kexecboot `boot.cfg` | `root=…hda` | `root=…sda` / `root=…sda2` |
| Cacko init scripts | могут ссылаться на `/dev/hda` | нужно проверить |

### Что проверить в Cacko init после смены

Cacko 1.23 userspace ссылается на `/dev/hda` в нескольких местах:

```bash
grep -r '/dev/hda' /opt/cacko/etc/ 2>/dev/null
grep -r '/dev/hda' /opt/cacko/usr/lib/opie/ 2>/dev/null
```

Типичные файлы для правки:
- `/etc/fstab` — строка с microdrive mount
- `/etc/mtab.default`
- QPe storage manager config

В рамках нашего сценария (chroot Cacko в Debian) — fstab Debian управляет
монтированием. Cacko chroot видит уже примонтированный `/dev/sda` через `/`.
Никаких изменений в Cacko userspace не требуется для базового chroot теста.

---

## Файлы изменённые этим диагнозом

| Файл | Что |
|---|---|
| `patches/kernel-2.6.32/0007-config-ide-to-pata-pcmcia.sh` | Script: IDE→pata_pcmcia конфиг |
| `patches/kernel-2.6.32/0008-pata-pcmcia-gcc12-compat.patch` | gcc12 compat для pata_pcmcia.c |
| `build-2632-pata-in-vm.sh` | Wrapper: сборка pata build в VM |
| `run-qemu-borzoi.sh` | +режимы `2632-pata` и `2632-pata-sh` |
| `sd-test-boot/boot/boot.cfg` | +записи для pata_pcmcia (/dev/sda) |
| `DIAGNOSIS_2632_IDE.md` | Этот файл |

---

## Ожидаемый boot log после fix

```
[    2.8] pata_pcmcia 0.0: version 0.1.2
[    2.9] pata_pcmcia 0.0: configured port 0 at 0x...
[    3.1] ata1: PATA max UDMA/100 cmd 0x... ctl 0x... bmdma 0x... irq ...
[    3.3] ata1.00: ATA-6: QEMU HARDDISK, ...
[    3.5] ata1.00: 3907584 sectors, multi 16: LBA48
[    3.7] ata1.00: configured for UDMA/100
[    3.9] scsi 0:0:0:0: Direct-Access     ATA  QEMU HARDDISK    ...
[    4.0] sd 0:0:0:0: [sda] 3907584 512-byte logical blocks
[    4.1] sd 0:0:0:0: [sda] Write Protect is off
[    4.2] sd 0:0:0:0: [sda] Assuming drive cache: write through
[    4.3]  sda: <nothing>  (raw image, no partition table)
[    4.4] sd 0:0:0:0: [sda] Attached SCSI disk
...
[    5.x] EXT2-fs (sda): mounted filesystem with ordered data mode
[    5.x] VFS: Mounted root (ext2 filesystem) on device 8:0.
[    5.x] Freeing init memory: 112K
[    6.x] init started: BusyBox v...
```
