# Cacko C3100 — Project Status

**Last update:** 2026-05-07
**Working tree:** `~/Downloads/cacko-c3100/`
**VM:** `Debian GNU Linux 12.6 ARM64` (Parallels) — kernel build, JFFS2 mount
**QEMU:** locally built `qemu-9.1.3` (x86_64 under Rosetta) с восстановленной `borzoi` machine

---

## 1. Working environment

### 1.1 Toolchains

| Tool | Version | Where | Notes |
|---|---|---|---|
| `arm-linux-gnueabi-gcc` | 12.2.0 (Debian 12.2.0-14) | VM | основной cross-compiler |
| `arm-linux-gnueabi-ld` | binutils 2.40 | VM | strict `.ifnc/.err`, deprecates RWX segments |
| `make` | 4.3 | VM | "mixed implicit and normal rules" в старых Makefile |
| `python3` | 3.11.2 | VM | для kbuild scripts |
| `qemu-system-arm` | 9.1.3 (наша сборка) | Mac | x86_64 под Rosetta. Спритц/борзой ушли в 10.0+ |
| `arm-none-eabi-gdb` | 15.2 (xpack) | Mac | для kernel debug через -gdb stub |
| `jefferson` | 0.4.7 | Mac | JFFS2 metadata extraction (content broken) |
| `mtd-utils jffs2dump/reader` | 2.1.5 | VM | надёжный путь для JFFS2 |
| `e2fsprogs debugfs` | 1.47.4 | Mac | чтение Debian rootfs ext2 |
| `bsdcpio` | 3.5.3 (libarchive) | Mac | модификация initramfs.cpio.gz (есть проблемы с dev/console) |

### 1.2 Cacko native toolchain (не используется напрямую)

| File | Size | Notes |
|---|---|---|
| `sources/cross-2.95.3.tar.bz2` | 36 MB | gcc 2.95.3 для OABI userspace builds |
| `sources/arm-cacko-linux-gnu-toolchain.tar.bz2` | 24 MB | Cacko-specific cross-tools |

Эти потребуются только для пересборки OABI приложений с нуля. Текущий путь — chroot в готовый OABI userspace.

---

## 2. Kernels — built artifacts

### 2.1 Working kernels (load в QEMU borzoi и/или на железе)

| Kernel | Size | Boot in QEMU | Boot on hardware | Назначение |
|---|---|---|---|---|
| **`zImage-3.11.3-final`** | 2.8 MB | ✅ полный boot до login | ⏳ не пробовалось | основной для QEMU (build #10): NWFPE + REL32 + ZSMALLOC + fno-pic |
| `zImage-3.11.3-fpe` | 3.0 MB | ✅ | ⏳ | предыдущий вариант (без -fno-pic, zram сломан) |
| `zImage-3.11.3-p6slim-udcfix` | 2.8 MB | ✅ | ⏳ | RECOMMENDED для железа (kexecboot SD) |
| `zImage-3.11.3-p6slim` | 2.8 MB | ✅ | ⏳ | fallback без UDC fix |
| `sd-test-boot/boot/zImage-3113` | 2.9 MB | ✅ | ✅ | базовая 3.11.3 от greguu (наш entry point) |
| **`zImage-2.6.21-poky-rebuilt`** | 1.28 MB | ✅ identically Poky orig | ⏳ | **NEW**: Poky 2.6.21 пересобран нашим gcc 12 |
| `poky-blinky/zImage-2.6.21-blinky-3.0-spitz.bin` | 1.2 MB | ✅ | ⏳ | Poky orig (gcc 4.1.2, Aug 2007) |
| **`Image-2.6.32-headfix-0003-device`** | 3.3 MB | ✅ через head-fix patches | ⏳ M1 next | 2.6.32 после серии headfix patches |

### 2.2 Non-working kernels (silent hang в QEMU без headfix)

| Kernel | Status |
|---|---|
| `zImage-2.6.32` (build #1, без OABI, +iWMMXt) | ❌ silent hang |
| `zImage-2.6.32-slim` (build #3) | ❌ silent hang |
| `zImage` (build #6, +DEVTMPFS) | ❌ silent hang |
| `zImage-2.6.32-hybrid` (build #7, OABI+DEVTMPFS) | ❌ silent hang |
| `zImage-2.6.32-optimized` (build #9) | ❌ silent hang |
| `zImage-2.6.32-debugll` | ❌ silent hang (DEBUG_LL=y не помог) |
| `zImage-2.6.32-vecmap` | ❌ silent hang (vectors map patch недостаточен) |
| `zImage-2632-with-2621-head` | ❌ silent hang (head.S substitution от 2.6.21 не помог) |
| `sd-test-boot/boot/zImage-2420` (Cacko 2.4.20) | ❌ silent hang |

---

## 3. QEMU borzoi setup — что работает

### 3.1 Boot chain

```
Mac Apple Silicon (Rosetta x86_64)
└── qemu-system-arm 9.1.3 (наша сборка из source)
    └── -M borzoi -m 64
        └── zImage-3.11.3-final
            └── Debian Squeeze armel rootfs (qemu-debian-rootfs.img — IDE микро-drive)
                └── /sbin/init → zaurus login: root → bash
                    └── chroot /opt/cacko /bin/bash → OABI bash 3.00 ✅
```

### 3.2 Что эмулируется в QEMU borzoi (из QEMU 9.1.3 docs + наших experiments)

| Компонент | Status |
|---|---|
| PXA270 CPU (XScale ARMv5TE) | ✅ Полная |
| FFUART → ttyS0 console | ✅ Полная |
| NAND flash (Samsung 128 MB) | ✅ С искусственными bad blocks |
| Sharp NAND controller (sharpsl-nand) | ✅ |
| Sharp SCOOP @ 0x10800000 + scoop2 @ 0x08800040 | ✅ |
| LCD framebuffer (Corgi 640×480) | ✅ через `-display sdl` |
| ADS7846 touchscreen | ✅ (на SSP bus) |
| MAX1111 ADC | ✅ (на I2C) |
| WM8750 audio | ✅ (на I2S) |
| GPIO keyboard + LEDs | ✅ |
| pata_pcmcia + IDE микро-drive (`/dev/sda`) | ✅ — основной путь для rootfs |
| pxa2xx-mmci SD/MMC | ⚠️ ломается на partition table (timeout) |
| USB OHCI host controller | ✅ |
| USB UDC PXA27X (gadget) | ❌ не эмулируется |
| Sharp boot ROM @ 0x00000000 (8 MB) | ❌ пуст в QEMU (mask ROM не дампился) |

---

## 4. Userspace

### 4.1 Debian rootfs (основной для QEMU)

| File | Size | Что |
|---|---|---|
| `qemu-debian-rootfs.img` | 1.9 GB | Debian Squeeze armel + наши patches |
| | | • `/etc/inittab` T0 line: `getty -L ttyS0 115200 vt100` enabled |
| | | • `/etc/shadow`: root password cleared |
| | | • `/lib/modules/3.11.3-c3x00/`: build #10 modules (zram + lz4 working) |
| | | • `/opt/cacko/`: 36 MB Cacko OABI userspace |

### 4.2 Cacko OABI userspace

| Path | Что | Status |
|---|---|---|
| `cacko-oabi-rootfs/` (на Mac) | Извлечено из `cacko-extracted/initrd.bin` через jefferson | ✅ |
| | bash 3.00.16, ash, busybox 0.60.4 (2003), glibc 2.2.2 (2001), ld-2.2.2.so | ✅ |
| | networking: route, iwconfig, dhcpcd | ✅ |
| `/opt/QtPalmtop/bin/qpe` | Полный Qtopia GUI | ❌ не извлечено |
| | Живёт на microdrive (не в NAND backup), нет в нашем initrd.bin | |
| `c8x0-rootfs.public.1.23/` | Скачан альтернативный rootfs (49 MB tar.bz2 распакован) | 🟡 не интегрирован |

### 4.3 OABI execution proof

```bash
$ chroot /opt/cacko /bin/echo 'OABI WORKS'
OABI WORKS

$ chroot /opt/cacko /bin/bash --version | head -1
GNU bash, version 3.00.16(6)-release (armv5tel-unknown-linux-gnu)

$ chroot /opt/cacko /bin/busybox | head -3
BusyBox v0.60.4 (2003.04.15-01:23+0000) multi-call binary

$ modprobe zram num_devices=1; ls /sys/block/zram0
# zram0 device exists
$ echo $((16*1024*1024)) > /sys/block/zram0/disksize
$ mkswap /dev/zram0 && swapon /dev/zram0 -p 10
$ cat /proc/swaps
/swapfile  file       32764  0  -1
/dev/zram0 partition  16380  0  10
```

---

## 5. Kernel patches (3.11.3 build #10)

### 5.1 Patches в `/home/parallels/linux-3.11.3-borzoi/` (VM)

| File | Изменение | Why |
|---|---|---|
| `arch/arm/include/asm/elf.h` | `+ #define R_ARM_REL32 3` | symbol для module loader |
| `arch/arm/kernel/module.c` | `+ case R_ARM_REL32: *loc += sym->st_value - (Elf32_Addr)loc` | gcc 12 emits REL32 relocs in modules |
| `arch/arm/Makefile` | `KBUILD_CFLAGS += -fno-pic` | избежать R_ARM_GOT_BREL / `_GLOBAL_OFFSET_TABLE_` |

### 5.2 Config additions

```
CONFIG_FPE_NWFPE=y               # обязательно для Cacko OABI (gcc 2.95 binaries → FPA traps)
CONFIG_FPE_NWFPE_XP=y            # extended precision
CONFIG_OABI_COMPAT=y             # OABI syscall translation
CONFIG_AEABI=y                   # AEABI ABI
CONFIG_ZSMALLOC=y                # built-in (зависимость zram)
CONFIG_ZRAM=m                    # compressed swap
CONFIG_LZ4_COMPRESS=m
CONFIG_LZ4_DECOMPRESS=m
```

### 5.3 Build команда

```bash
cd /home/parallels/linux-3.11.3-borzoi
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- \
     KCFLAGS='-fcommon -fgnu89-inline' \
     -j8 zImage modules
```

---

## 6. Recent work — Poky 2.6.21 rebuild на gcc 12 (вариант B)

### 6.1 Source

- Recipe: `poky-blinky/recipes/linux-rp_2.6.21.bb` (PR=r6, Poky blinky-3.0)
- Config: `poky-blinky/recipes/linux-rp-2.6.21/defconfig-spitz` (1780 lines)
- Base kernel: `linux-2.6.21.tar.bz2` от kernel.org
- Patches:
  - 17 точных версий из `downloads.yoctoproject.org/mirror/sources`
  - 10 newer версий (для 11 нет точных)
  - 4 file:// patches из poky tree
  - 5 missing (asoc_fix_typo, logo_oz, pxa_timerfix, qemuarm_scsi_fix, sharpsl_pm_debug)

### 6.2 gcc 12 / binutils 2.40 / make 4.3 fixes (10 patches к 2.6.21)

| File | Изменение |
|---|---|
| `Makefile:415,1440` | split mixed implicit+normal rules |
| `include/linux/compiler.h` | `__GNUC__ > 4` accept (map на gcc4 header) |
| `scripts/mod/sumversion.c` | `+#include <limits.h>` |
| `include/asm-arm/system.h` | `__asmeq` → no-op (binutils 2.40 stricter) |
| `arch/arm/nwfpe/fpa11.inl` | `extern __inline__` → `static inline` |
| `arch/arm/kernel/sys_arm.c` | remove `inline` from `do_mmap2` (asm refs) |
| `arch/arm/boot/compressed/Makefile` | `-fno-tree-loop-distribute-patterns` |
| `arch/arm/Makefile` | `+= -fno-pic` |
| `.config` CONFIG_CMDLINE | `quiet` → `debug` |
| KCFLAGS | base set: `-fcommon -fgnu89-inline -Wno-error -Wno-implicit-function-declaration -Wno-int-conversion -Wno-builtin-declaration-mismatch -Wno-format-truncation -Wno-incompatible-pointer-types` |

### 6.3 Result

- `built-modules/zImage-2.6.21-poky-rebuilt` (1.28 MB, md5 `48ddae6e...`)
- Boot output: 39085 bytes (≈ Poky orig 39060 bytes)
- Поведение: identical Poky path, panics на отсутствии rootfs

---

## 7. Recent work — 2.6.32 head-fix series + VFS/IDE diagnosis

### 7.1 Текущее состояние

- **`zImage-2.6.32-headfix-0003-device`** (3.3 MB) — boots past head-sharpsl.S в QEMU (patches 0001–0007 applied)
- **VFS panic при `root=/dev/hda` — ДИАГНОСТИРОВАН (2026-05-07):**
  - `ide-cs` не биндится к QEMU CF slot — QEMU не генерирует CIS `CISTPL_FUNCID=4`
  - `/dev/hda` не создаётся → VFS panic `unknown-block(3,0)`
  - **Fix:** переключить на `pata_pcmcia` (libata) → `/dev/sda`, как в рабочем 3.11.3
  - Подробно: `DIAGNOSIS_2632_IDE.md`

### 7.2 Следующий шаг (требует VM)

```bash
# Пересборка с pata_pcmcia:
./build-2632-pata-in-vm.sh
# Тест:
./run-qemu-borzoi.sh 2632-pata-sh   # до shell
./run-qemu-borzoi.sh 2632-pata      # полный init
```

Ожидаемый результат: `pata_pcmcia: configured port → /dev/sda → VFS mount → login`

### 7.3 Config delta (ide-cs → pata_pcmcia)

| Параметр | Было (не работает) | Стало (fix) |
|---|---|---|
| `CONFIG_IDE` | `y` | `n` |
| `CONFIG_BLK_DEV_IDECS` | `y` | `n` |
| `CONFIG_ATA` | `not set` | `y` |
| `CONFIG_PATA_PCMCIA` | `not set` | `y` |
| `CONFIG_SCSI` | `not set` | `y` |
| `CONFIG_BLK_DEV_SD` | `m` | `y` |
| Root device | `/dev/hda` | `/dev/sda` |

Скрипт: `patches/kernel-2.6.32/0007-config-ide-to-pata-pcmcia.sh`  
Сборка: `build-2632-pata-in-vm.sh`  
См. также: `apply-kernel-2.6.32-qemu-fix.sh`, `kernel-2.6.32-config-fixes.sh`

---

## 8. Helper scripts

| Script | Что делает |
|---|---|
| `run-qemu-borzoi.sh` | основной QEMU launcher (+режимы `2632-pata`, `2632-pata-sh` для pata_pcmcia build) |
| `build-2632-pata-in-vm.sh` | пересборка 2.6.32 с pata_pcmcia вместо ide-cs (fix VFS/hda) |
| `build_3113_macecm_modules_in_vm.sh` | пересборка 3.11.3 modules с CDC ECM USB-net |
| `build_3113_mmcresume_in_vm.sh` | патч для MMC resume |
| `build_3113_gadgetonly_in_vm.sh` | gadget-only build |
| `build_poky_2621_control_in_vm.sh` | control-rebuild Poky 2.6.21 (вариант B) |
| `apply-kernel-2.6.32-qemu-fix.sh` | apply head-fix patches к 2.6.32 |
| `write-sd-zaurus.sh` | прошивка SD карты для C3100 |
| `wifi-hook` | hostap/libertas WiFi setup |
| `modules-load.sh` | модульная загрузка для Cacko hybrid path |

---

## 9. Documentation files

| File | Что |
|---|---|
| `KNOWLEDGE_BASE.md` | основные технические факты C3100 (NAND layout, kernel configs) |
| `PATCH_QUEUE.md` | очередь патчей для всех ядер (большой файл) |
| `PORT_ROADMAP.md` | план перехода 2.4→3.11 |
| `ROADMAP_2632_EXECUTION.md` | план M0-M3 для 2.6.32 (M0 done — QEMU boot) |
| `FLASH_GUIDE.md` | как прошивать NAND/SD на C3100 |
| `BATTERY_HARDWARE.md` | анализ цепи батареи |
| `GUI_AUDIT.md` | план GUI поверх Debian |
| `MAC_USBNET_SETUP.md` | USB net на Mac↔Zaurus |
| `MEMORY.md` | сводка приоритетных вещей (38 KB) |
| `POKY_2621_AUDIT.md` | анализ Poky 2.6.21 |
| `QEMU_2632_FIX.md` | заметки по 2.6.32 fix в QEMU |
| `QPE_SOURCES.md` | источники Cacko Qtopia |
| `TOOLCHAIN_ANALYSIS.md` | анализ toolchain (gcc 2.95 vs 12 etc.) |
| `VM_ACCESS.md` | как обращаться к VM |
| **`STATUS.md`** | **этот файл — текущий снимок проекта** |

---

## 10. Critical "next steps"

### 10.1 Priority M1 (высокий)
1. **Тест `Image-2.6.32-headfix-0003-device` на реальном железе C3100** через kexecboot.
   - Если загрузится — у нас есть рабочий 2.6.32 baseline для дальнейшей работы
   - Если silent hang → headfix обошёл проблему только в QEMU, на железе bug глубже

2. **Установить Cacko OABI userspace на физический C3100** — как в QEMU, через chroot из Debian (или via initrd.bin extract → Cacko native install)

### 10.2 Priority M2 (средний)
1. **Извлечь полный QtPalmtop binaries** для запуска QPE GUI в QEMU/железе:
   - либо через mounted Cacko microdrive backup (если он есть у пользователя)
   - либо через Cacko IPK packages из архивных зеркал

2. **Тест полного boot path** на реальном железе: kexecboot SD → headfix-0003 → Cacko init → QPE

### 10.3 Priority M3 (низкий)
1. Регрессионные тесты обоих 2.6.32-headfix и 3.11.3 на железе с одинаковой Cacko userspace
2. Документация для community: "How to run Cacko 1.23 + modern kernel on Sharp Zaurus C3100 in 2026"

---

## 11. Tool version pinning recommendations

Для воспроизводимости build #10 заморозить:
```bash
# В VM:
sudo apt-mark hold gcc-arm-linux-gnueabi binutils-arm-linux-gnueabi linux-image-$(uname -r)
# На Mac: не обновлять Rosetta-build qemu-9.1.3 (текущий `~/Downloads/cacko-c3100/qemu-build/qemu-9.1.3/build/qemu-system-arm`)
```

Если binutils 2.41+ → возможны errors из RWX/.note.GNU-stack warnings (см. TOOLCHAIN_ANALYSIS.md).
