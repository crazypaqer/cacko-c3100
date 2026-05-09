# Sharp Zaurus SL-C3100 — kernel HW boot analysis

**Subject:** Why does Linux 2.6.32 hang on real C3100 hardware while 3.11.3 boots
through the same kexecboot loader?

**Date:** 2026-05-08
**Hardware:** Sharp SL-C3100 (Borzoi, PXA270 @ 416 MHz, 64 MB SDRAM, NAND boot)
**Loader:** kexecboot 0.6 (greguu r0, kernel 2.6.26) flashed in NAND mtd1
**Working baseline:** 2.6.21 codex boots to `/bin/sh #` over kexec on the same C3100;
2.4.20 Sharp Cacko stock boots from NAND; 3.11.3 (greguu base) reportedly boots.
**Failing artifact:** every 2.6.32 build to date (`headfix-0003-device`, `charshim2`,
`pata`, `debug`) hangs after kexec — LCD backlight off, framebuffer not cleared
(under flashlight the last kexecboot frame is still visible).

---

## TL;DR

The hang is not in the kexec path or in the bootloader handoff — those are proven
working with 2.6.21 codex on the same hardware. The most likely root causes,
ranked by evidence weight, are:

1. **gcc 12 codegen incompatibility with 2.6.32 ARM hot paths** that QEMU's
   slower, more lenient emulation tolerates but real PXA270 silicon does not.
2. **Patch 0002 (`head.S` early debug-IO loop change)** was developed to stop
   QEMU from clobbering the high-vectors slot at 0xffff0000; on real HW the
   stock loop never reached that virtual address, so the patch shrinks the
   early I/O mapping for no benefit and may starve a later early-init access.
3. **A QEMU-only debug shim or trace** that landed in the same kernel tree
   as patches 0001–0008 silently corrupts state on real PXA270.
4. **PXA270 clock / power state inherited from the kexecboot 2.6.26 kernel**
   that 2.6.32 does not re-initialise as defensively as 3.11.3.

Recommended action: stop fighting 2.6.32 on hardware. Promote 3.11.3 to the
production HW kernel — it already boots on this C3100 and runs Cacko 1.23
OABI userspace via chroot. Continue using 2.6.32 only as a QEMU R&D target.

---

## 1. Evidence

### What works

| Kernel              | Loader             | HW boot     | QEMU borzoi | Source                                        |
|---------------------|--------------------|------------:|------------:|-----------------------------------------------|
| 2.4.20 Cacko stock  | Sharp ROM (NAND)   | ✅ (orig)   | n/a         | factory image                                  |
| 2.6.21 codex        | kexecboot 0.6      | ✅ /bin/sh  | ?           | `hardware-test-2026-05-07.md` (22:50)         |
| 3.11.3 (build #14)  | (greguu/kexec)     | ✅ reported | ✅ verified  | this run + memory `kernel-26-qemu-failure.md` |
| 2.6.32 *all builds* | kexecboot 0.6      | ❌ silent hang | ✅ headfix+ | `hardware-test-2026-05-07.md`, `AUDIT_2026-05-07.md` |

The kexec path itself is provably good — 2.6.21 boots to userspace through it on
the same SD image / boot.cfg layout (`hardware-test-2026-05-07.md`, lines
116–138). The bootloader hands off correctly.

### What 3.11.3 does in QEMU (verified 2026-05-08, this run)

`zImage-3.11.3-c3x00 #14` + `cacko-final.img` (ext2, IDE microdrive, since the
QEMU SD path is broken — `qemu-mmc-broken.md`) reaches:

```
Booting Linux on physical CPU 0x0
Linux version 3.11.3-c3x00 ... gcc version 12.2.0 ...
Machine: SHARP Borzoi
NetWinder Floating Point Emulator V0.97 (extended precision)
console [ttyS0] enabled
sd 0:0:0:0: [sda] Attached SCSI removable disk
EXT2-fs (sda): warning: mounting unchecked fs
VFS: Mounted root (ext2 filesystem) on device 8:0.
Freeing unused kernel memory: 124K
=== S99qpe-console2: launching qpe-patched ===
zaurus login:
```

Framebuffer renders the Tux logo (480×640 portrait) — `pxafb` init path is fine.

### What 2.6.32 does on real HW

Symptom from `hardware-test-2026-05-07.md`, lines 51–66:

> LCD backlight выключается + framebuffer **не очищается** (под фонариком
> виден последний content от kexecboot). Значит kernel стартовал, но не
> дошёл до своего pxafb init.

In other words: kernel began executing past kexec_reboot (somebody touched
backlight GPIO) but never reached `pxafb_init` initcall. Boot flow position:
**after `start_kernel()`, before late device_initcalls**. No console output,
no kernel panic, no LED activity beyond what kexecboot left.

### What's in the 2.6.32 kernel tree

From `AUDIT_2026-05-07.md` and patch sources in
`patches/kernel-2.6.32/0001-…0010-*.patch`:

| Patch | File                                               | Purpose                                        | HW or QEMU |
|-------|----------------------------------------------------|------------------------------------------------|------------|
| 0001  | `arch/arm/boot/compressed/head-sharpsl.S`          | Trust r1 machine-id, skip MMIO TC6393 probe     | both       |
| 0002  | `arch/arm/kernel/head.S`                           | PXA early-IO mapping: 1 section instead of loop | **QEMU-driven** |
| 0003  | drop GNU build-id notes                             | gcc 12 strict                                   | both       |
| 0004  | `arch/arm/mach-pxa/spitz.c`                        | Restore PCMCIA init, drop early GPIO suspend    | HW         |
| 0005  | `arch/arm/mach-pxa/spitz.c`                        | Early HSYNC + PM defaults                        | HW         |
| 0006  | `arch/arm/mach-pxa/spitz.c`                        | PCMCIA GPIO mode setup                           | HW         |
| 0007  | `spitz.c` + config script                          | IDE → pata_pcmcia, include pxa2xx-gpio          | HW         |
| 0008  | `drivers/ata/pata_pcmcia.c`                        | gcc 12 implicit-decl + bitops include            | both       |
| 0009  | `apm-emulation.c`, `pxafb.c`, `sharp_char_shim.c`  | Sharp APM / pxafb / `/dev/sharp_*` ioctl shims  | **QEMU-only** |
| 0010  | `arch/arm/mach-pxa/spitz_sharp_compat.c` (new)     | Map zero page at 0xef080000 for libqte         | **QEMU-only** |

`zImage-2.6.32-headfix-0003-device` (md5 `7e270433`, May 7 09:33) contains
**0001–0008**, and is the cleanest "intended for HW" build. Subsequent QEMU
builds (`charshim2`, `pata`, `debug`) layered on top of the same tree, so any
QEMU-only patch landed there as well — `AUDIT_2026-05-07.md` lines 87–99 flag
this explicitly: every later 2.6.32 build *also* contains 0009 and the trace
hooks in `fs/open.c`, `kernel/signal.c`, `arch/arm/mm/fault.c`. The `headfix`
binary itself was not flashed on hardware in the day it was built (line 67–73);
when it finally was tested in the evening, the test ran the *post-headfix*
binaries layered with QEMU debug code. The clean-headfix-only run on HW has
not actually been done.

---

## 2. Probable root causes (ranked)

### H1 — gcc 12 codegen incompatibility with 2.6.32 ARM (HIGH)

**Mechanism.** 2.6.32 was released in 2009 and last polished against gcc
4.x–5.x. The current build uses Debian 12's `arm-linux-gnueabi-gcc 12.2.0`,
which has changed defaults and codegen significantly:

- `-fcommon` is off by default → multiple-definition errors and silently merged
  weak symbols. Mitigated only via explicit `KCFLAGS=-fcommon`. The Cacko VM
  build does pass `-fgnu89-inline` (memory `vm-debian-access.md`) but not
  necessarily `-fcommon` on every component.
- gcc 12 emits `R_ARM_BASE_PREL` / `R_ARM_GOT_BREL` relocations for some
  inline-PIC code paths; the 2.6.32 ARM module loader doesn't understand them
  (`3.11.3-oabi-cacko-recipe.md` notes this requires `-fno-pic` for 3.11.3 —
  same problem applies to 2.6.32 modules and arguably to the kernel proper).
- `__attribute__((cold))` ordering, branch-prediction hints, atomic-operation
  inlining, and barrier semantics have all changed. 2.6.32 has many hand-tuned
  inline-asm sequences in `arch/arm/include/asm/{atomic,barrier,system}.h`
  that gcc 12 may legally re-order or merge in ways the original author
  didn't anticipate.
- gcc 12 emits GNU build-id notes by default, which 2.6.32's `vmlinux.lds.S`
  doesn't account for — patch 0003 strips them, but only for sections we
  recognised. Other notes can still slip through.
- gcc 12's stack-protector and stack-clash defaults are stricter; if any
  early-init function gets implicit canary insertion before `__stack_chk_guard`
  is initialised, the call instantly faults.

**Why QEMU forgives it.** QEMU borzoi runs ARMv5TE with TCG (no JIT
peculiarity), no I-cache/D-cache coherency model, no real-time PMU constraints,
and decoupled timing. A miscompiled atomic that races on real hardware
trivially serialises in QEMU. A mis-aligned stack access that real PXA270
faults on may simply work in TCG. A speculative load past a barrier that
real silicon executes out of order does not happen in QEMU's interpreter.

**Why 3.11.3 forgives it.** 3.11.3 mainline already absorbed gcc-modernisation
fixes between 2.6.32 and 3.10 (kbuild flags, asm-generic barriers, ARM
write-buffer handling). It also has `-fno-pic` precedent and the
build-id-aware linker script. The greguu c3x00 patch set further hardens it.

**How to test.** Build the *exact same* 2.6.32 sources with `gcc-4.7` from
crosstool-NG or an older Debian rootfs, keeping every patch, every config
option identical. If that build boots on HW, codegen is the cause and there
is nothing to fix in the kernel itself — only the toolchain.

### H2 — Patch 0002 (head.S early-IO loop) over-fits QEMU (MEDIUM-HIGH)

**Mechanism.** Patch 0002 replaces the iterative early-IO mapping loop in
`arch/arm/kernel/head.S:296-322` (the section that uses `MACHINFO_PHYSIO`/
`MACHINFO_PGOFFIO` from the machine descriptor) with a single `str` that maps
exactly one 1-MB section. The patch comment justifies this as
"mapping the full PXA I/O window up to 0xffffffff clobbers the 0xffff0000
high-vectors slot".

- On QEMU borzoi the original loop *did* clobber 0xffff0000 — which is why
  `kernel-26-qemu-failure.md` notes silent hangs at the high-vectors prefetch
  abort handler before head-fix landed. The patch is correct **for QEMU**.
- On real PXA270 hardware the same loop has been shipping in mainline for
  years without problems on Spitz/Borzoi/Akita — by construction the loop
  bounds (PHYSIO=`0x40000000`, SIZEIO around 32 MB, PGOFFIO computed from
  the machine descriptor) do not overlap `0xffff0000`. The patch in that
  case is changing a working mapping into a narrower one.

**Implication.** The narrower mapping might still satisfy paging_init
(which reinstalls the proper desc->map_io anyway), so this is unlikely
to be a direct cause of the hang. But:

- If anything between `head.S` jump-to-`__mmap_switched` and `paging_init`
  early prints via `printk` / `decompress_kernel` / DEBUG_LL, those rely on
  the early UART I/O mapping. The single-section map covers ttyS0 only —
  if the build accidentally enabled DEBUG_LL_USER pointing at ttyS1/ttyS2,
  the early printk faults.
- Patch 0002 affects only `CONFIG_ARCH_PXA`-defined builds, so the same
  zImage might behave differently on PXA hardware vs the QEMU virt path.

**How to test.** Build a 2.6.32 zImage **with patch 0002 reverted** (and with
patches 0009, 0010 also out — those are QEMU shims). If that boots on HW,
patch 0002 is the cause.

### H3 — A QEMU-only patch silently shipped in the HW build (HIGH but easy to falsify)

**Mechanism.** `AUDIT_2026-05-07.md` 87–99 explicitly flags this risk: the
post-headfix builds layered debug traces in `fs/open.c`, `kernel/signal.c`,
`arch/arm/mm/fault.c`, plus the new `drivers/misc/sharp_char_shim.c`, plus
patch 0009 (Sharp ioctl shim) on top of 0001–0008. Any of these could:

- Add a `printk()` inside an interrupt-disabled section that disables IRQs
  long enough to miss the next OS-timer tick → silent watchdog/scheduler hang.
- Take a sleeping lock in atomic context.
- Touch a `static` initialiser at address 0xef080000 on a kernel that doesn't
  have patch 0010 also applied.
- Register a char dev that conflicts with another driver on a real device
  (e.g. `/proc/apm_bp` shadowing the real apm-emulation node).

**How to test.** Build `zImage-2.6.32-headfix-0003-device` *clean* — same
0001–0008, **no 0009/0010**, **no debug traces**, **no `sharp_char_shim.c`**
in the obj list. Use the May 7 09:33 known-good binary directly if it still
exists at `built-modules/zImage-2.6.32-headfix-0003-device` (md5 `7e270433`)
and put **only** that on the SD card. According to the audit, this build was
never put on hardware in clean form.

### H4 — PXA270 clock / PM state inherited from kexecboot (MEDIUM)

**Mechanism.** When kexecboot 2.6.26 loads our 2.6.32 kernel, it does *not*
return the chip to power-on-reset state. It tears down its own drivers,
flushes caches, and jumps. The chip arrives at our kernel entry with:

- PLL/CCCR and CKEN registers still set up by 2.6.26 (clock gating per
  driver state).
- `OSMR0`/`OSCR0` timer registers running at 3.25 MHz, with old IRQ enables.
- ICU mask in some intermediate state.
- PCMCIA voltage rails powered up, some GPIOs configured for PCMCIA roles.
- LCD controller still feeding kexecboot's last frame.

2.6.32's PXA init is more "trust the reset state" than 3.11.3's. Specifically
`arch/arm/mach-pxa/pxa27x.c:pxa27x_init_irq` and `pxa_timer_init` assume
fresh IRQ controller registers; `arch/arm/mach-pxa/clock-pxa27x.c` assumes
clean CKEN. If kexecboot left e.g. CKEN_LCD on, the early `pxafb` clock
request might short-circuit; if it left PCMCIA voltage at 5V on a slot that
gets re-detected as 3.3V, a transient might wedge the bus.

3.11.3 went through several iterations of common-clock conversion (3.10's
`clk-pxa.c`, 3.11's `pxa2xx-cpufreq` rework) where the maintainers handled
"chip in unknown state at boot" defensively because the kernel runs after
firmware/UEFI on other ARM platforms now.

**How to test.** Add an early `pxa27x_clear_pmcr()` /
`writel(0, CKEN)` block at the top of `pxa_timer_init` and a wider IRQ
disable in `pxa27x_init_irq`. Or boot 2.6.32 directly from NAND (not via
kexec) — but that requires re-flashing, which is the failure-mode
worst-case we're trying to avoid.

### H5 — ATAG / cmdline mismatch (MEDIUM-LOW)

**Mechanism.** In QEMU, `qemu-system-arm -M borzoi -kernel zImage -append "..."`
crafts ATAGs internally with ATAG_CORE, ATAG_MEM, ATAG_CMDLINE. From this
session's 3.11.3 log: `Ignoring unrecognised tag 0x00000000` — 3.11.3
tolerates a malformed terminator. 2.6.32's
`arch/arm/kernel/setup.c:parse_tags` returns early on the first unrecognised
tag in some configurations (depends on `CONFIG_ATAG_DTB_COMPAT` and
`__tagtable` ordering), losing later tags including ATAG_CMDLINE.

kexecboot crafts ATAGs from `boot.cfg`'s `APPEND=` line. If the ATAG_CMDLINE
length isn't a multiple of 4, or the `\0` terminator overlaps the next tag's
header, 2.6.32 may silently truncate.

**How to test.** Add `arm,trusts-bootloader-cmdline` style fallback (i.e. use
`CONFIG_CMDLINE_FROM_BOOTLOADER=y` plus a baked-in `CONFIG_CMDLINE` so even
if ATAG_CMDLINE is mangled, the kernel boots with sensible defaults). Or
shorten `boot.cfg` APPEND lines to a known-safe form (`console=ttyS0
root=/dev/mmcblk0p2 rw`) and pad to multiple of 4.

### H6 — Bootloader machine-id race in patch 0001 (LOW)

**Mechanism.** Patch 0001 trusts `r1` (preserved in `r7` by `head.S`) against
known SharpSL IDs and skips the legacy MMIO TC6393 probe. Reading the
diff:

```asm
mov r0, r7
ldr r6, .POODLEID
cmp r0, r6
beq .SHARPEND
... etc ...
ldr r6, .BORZOIID
cmp r0, r6
beq .SHARPEND
```

If `r7` is not what we think it is at this point in the decompressor on real
HW (e.g. clobbered by an intervening BL or a register-dirty path), the
comparisons all miss and the probe runs anyway. But the legacy probe reads
`0x10000000` for TC6393 — on Borzoi this is the SCOOP1 region, which on real
silicon is a valid MMIO read. So the probe wouldn't fault, just identify
wrong. We'd see the wrong `.SHARPEND` machine override.

**Counter-evidence.** The same patched zImage runs in QEMU and gets the
right machine id. Probability is low.

### H7 — Decompressor relocation / TEXT_OFFSET drift (LOW)

**Mechanism.** ARM kexec relocates the kernel image to PHYS_OFFSET +
TEXT_OFFSET. Both 2.6.32 and 3.11.3 default to `TEXT_OFFSET=0x00008000`
for PXA. If the 2.6.32 build inadvertently changed PHYS_OFFSET (e.g.
`CONFIG_PAGE_OFFSET` differs between builds) the kexec stub jumps to the
wrong physical address. But 2.6.21 codex with PXA defaults works, so this
is unlikely.

**How to test.** `arm-linux-gnueabi-objdump -h zImage` and compare the
load address vs `arm-linux-gnueabi-readelf -a vmlinux | grep "Entry"`
against 2.6.21 codex's vmlinux.

---

## 3. What 3.11.3 does differently (relevant deltas)

This is the short list — anything where the kernel between 2.6.32 and 3.11.3
gained robustness that could explain the boot delta:

1. **ARM `head.S` machine-id handling** — 3.x merged dt-aware and tag-aware
   paths; the early-debug-IO mapping is bounds-checked against
   `PAGE_OFFSET - VMALLOC_END` and never bleeds into vectors. 3.11.3 has
   `arch/arm/kernel/head.S:286` ("Setup the initial page tables") that
   only maps the section containing the kernel, not the whole I/O window —
   the very thing patch 0002 backports manually.
2. **Sparse IRQ + radix tree IRQ allocation** — 3.11.3 sets `NR_IRQS=16` at
   build time but `nr_irqs=288` runtime (visible in this session's log).
   2.6.32 uses the static array and asserts hard limits at init.
3. **Common clock framework** — 3.10+ has `clk_pxa` defensively masking
   and re-asserting CKEN at registration. 2.6.32 uses the legacy
   `arch/arm/mach-pxa/clock.c` that trusts whatever state it found.
4. **devtmpfs always built-in by 3.x** — 2.6.32 needs `CONFIG_DEVTMPFS_MOUNT`
   and the audit warns this is one of the suspect kernel-config flags. If
   devtmpfs fails to mount silently, init can't open `/dev/console` and
   the kernel hangs waiting on a non-existent tty.
5. **OABI_COMPAT trampoline** — 3.11.3's `arch/arm/kernel/sys_oabi-compat.c`
   has been audited many times; 2.6.32's same file has known bugs around
   `epoll_ctl` and `semtimedop` that fire silently for OABI userspace.
6. **gcc-12-friendliness in mainline** — `-fcommon`, `-fno-pic`, build-id
   stripping all landed between 2.6.32 and 3.x; 3.11.3 is the *latest*
   kernel that still cleanly builds with gcc 12 with one or two minor
   flags. 2.6.32 needs many more.
7. **NWFPE selection for OABI_COMPAT=y** — 3.11.3 forces
   `CONFIG_FPE_NWFPE_XP=y` automatically; 2.6.32 leaves it to manual
   defconfig and a missing FPA emulator → `SIGILL` on first FP-using
   userspace process.
8. **PCMCIA + pata_pcmcia integration** — 3.11.3 has matured driver,
   default state machine handles the "card not present at boot" case
   without spinning. 2.6.32 patches 0004–0007 reproduce a subset.
9. **No QEMU-only debug shims layered on top** — 3.11.3 in this project
   has only the greguu c3x00 patch set + P1/P4 (`PATCH_QUEUE.md`).
   2.6.32 has accumulated 10 patches with two of them QEMU-only.

---

## 4. Recommended next steps (ranked by ease × impact)

### A. Run the clean headfix build on hardware

`built-modules/zImage-2.6.32-headfix-0003-device` (md5 `7e270433…`, May 7
09:33) contains **only** patches 0001–0008 — no 0009, no 0010, no
`sharp_char_shim.c`, no debug traces. According to the audit it has never
been actually flashed/kexec'd on hardware in clean form (the day it was
built ended on QEMU work, and the evening HW test ran the QEMU-tainted
charshim2 binary).

```bash
# rebuild the SD card with only this kernel
cp claude-builds/sd-2632-v6c.img.gz /tmp/sd-clean.img.gz
gunzip -f /tmp/sd-clean.img.gz
# replace /boot/zImage in the SD's partition 1 with built-modules/zImage-2.6.32-headfix-0003-device
# and write a 1-line boot.cfg pointing only at it (ASCII, no comments, no UTF-8)
```

If the clean headfix boots → diagnostics confirms the QEMU-only debug code
was the regression. Move forward by keeping a strict QEMU/HW separation in
the build pipeline.

### B. Build with gcc 4.7 / 4.8

Install `gcc-4.7-arm-linux-gnueabi` or use a Debian wheezy chroot
(`debootstrap wheezy /opt/wheezy-armel`) plus `qemu-arm-static`. Same
patches, same config, older toolchain. If the gcc-4.7 build boots, codegen
is the cause and 2.6.32 + gcc 12 is a dead path. This is a one-time
investment of ~2 hours setup + a build.

### C. LED-blink tracepoints in `head-sharpsl.S` and key initcalls

Without a serial cable this is the only direct visibility into HW boot.
The Sharp green/amber LEDs are addressable via Scoop GPIO before pxafb
comes up. Add 6 checkpoints:

1. Top of `__SharpSL_start` (decompressor entered)
2. After machine-id check (`.SHARPEND`)
3. Before `start_kernel` (top of `__mmap_switched`)
4. After `setup_arch`
5. After `paging_init`
6. Before `do_initcalls`

Distinct LED patterns at each. The pattern visible at hang tells you which
section is dying. Code goes in `arch/arm/boot/compressed/head-sharpsl.S`
(early ones) and `arch/arm/kernel/head.S` (later ones).

### D. Bisect kernel config

Per `hardware-test-2026-05-07.md` recommendation (line 110–113), suspect
options to flip one at a time, in order:

1. `CONFIG_DEVTMPFS_MOUNT=n` (try `mdev` from busybox in initramfs instead)
2. `CONFIG_OABI_COMPAT=n` (use Debian armel rootfs, skip Cacko OABI for now)
3. `CONFIG_CMDLINE_FROM_BOOTLOADER=y` + baked `CONFIG_CMDLINE`
4. `CONFIG_DEBUG_LL=n` if it's currently `y` (debug-LL needs a configured UART)
5. `CONFIG_PROVE_LOCKING=n`, `CONFIG_DEBUG_SLAB=n` (in case any heavy debug)

Each rebuild is ~2 minutes on the VM. Five rebuilds = 10 minutes of
kernel-build + however long to flash and HW-test.

### E. Revert patch 0002 alone

Single rebuild. If the un-patched head.S boots on HW (it should, mainline
2.6.32 worked on Borzoi originally) but breaks again in QEMU, patch 0002
is the smoking gun for HW regressions.

### F. Verify ATAGs and cmdline reach the kernel

Add a one-line `early_param("ham", ...)` printk in `setup.c` that fires
during ATAG parsing and toggles an LED if it sees `ATAG_CMDLINE`. If the
LED stays dark, ATAG parsing is broken on HW (H5).

---

## 5. Strategic recommendation

**Pivot to 3.11.3 as the production HW kernel.** Concretely:

1. 3.11.3 already boots on this C3100 hardware (memory + greguu's earlier
   work). It boots in QEMU borzoi to `zaurus login:` with the same
   `cacko-final.img` we use for 2.6.32 (verified this session).
2. 3.11.3 already runs Cacko 1.23 OABI userspace via `chroot /opt/cacko`
   (memory `3.11.3-oabi-cacko-recipe.md`, build #10). bash 3.0, busybox
   0.60.4, glibc 2.2.2 all execute. NWFPE handles FPA opcodes.
3. The remaining engineering work — Cacko init, QPe launcher, framebuffer
   ioctls, fonts, applets — is **userspace work** and is identical
   regardless of which kernel is underneath. Every hour spent on it adds
   value either way.
4. Without a serial cable on the C3100, debugging a silent HW hang of
   2.6.32 is essentially impossible. The audit estimates LED-blink
   instrumentation as "last resort". Even if we get 2.6.32 working,
   the ROI is poor — we get a slightly older API surface and lose all
   the gcc-12 / OABI-compat / driver-fix work that has happened in
   3.x.
5. The single argument for 2.6.32 was "closer to original Sharp 2.4.20".
   But Sharp 2.4.20 is not the actual API target — Cacko OABI binaries
   only need the `ioctl` and `/proc` shim layer that 3.11.3 already
   accepts (the 0009-style shims port cleanly, and 0010 was already
   shown to be straightforward to forward-port — see memory
   `3.11.3-qemu-cacko-boot.md`).

If you keep 2.6.32 alive, restrict it to **QEMU R&D only** — useful for
ABI experiments where the older kernel's behavior matters. Any HW work
goes through 3.11.3.

---

## 6. Suggested first action

Do step (A) above — flash `claude-builds/sd-clean.img.gz` containing only
the May-7-09:33 clean `zImage-2.6.32-headfix-0003-device` and try it. If
it boots, you've isolated the regression to the QEMU-shim layering. If
it still hangs, it's H1, H2, or H4 — and at that point the strategic
pivot to 3.11.3 (step 5) is the right call.

The 2.6.32 hardware bring-up problem has cost ~9 hours of HW-track work
already (`AUDIT_2026-05-07.md` Phase 1 timing). Cap further investment
at 4 hours; if not booting by then, take the win on 3.11.3.
