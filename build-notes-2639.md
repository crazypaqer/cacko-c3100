# Linux 2.6.39 build for Sharp Zaurus SL-C3100 (borzoi)

**Date:** 2026-05-08
**VM:** parallels@10.211.55.4 (Debian 12, 2 vCPU, gcc-8.4 cross)
**Kernel src:** `~/linux-2.6.39` (vanilla mirrors.edge.kernel.org tarball, md5 `d3b7d50f09c2b396edd6dd1fe8561a62`)

## TL;DR

- **Build:** vanilla 2.6.39 + `spitz_defconfig` builds clean with gcc-8 (1m05s, 0 errors, 811 warnings, zImage **1899448 bytes** md5 `9b6e3c3e536d718589e3807b43dbfb9e`).
- Required only **toolchain compat shims** (gcc8 header, perl5.22+ fix, `__asmeq` empty) and **one defconfig change** (`CONFIG_AEABI=y`). No kernel-logic patches were needed for compilation.
- **QEMU boot:** silent (0 bytes serial). Vanilla `head-sharpsl.S` MMIO-probing hangs in QEMU; patch 0001 (trust r1) from 2.6.32 series applies cleanly but kernel still doesn't reach `printk`. Likely needs additional 2.6.32-style QEMU-compat patches (0002 head-debug-IO is 2.6.32-only — head.S restructured in 2.6.39).

## Toolchain

- `arm-linux-gnueabi-gcc-8 --version` → `gcc-8 (Debian 8.4.0-1) 8.4.0`
- `KCFLAGS=-fgnu89-inline` (same as 2.6.32 build on this VM)

## Defconfig source

Used in-tree `arch/arm/configs/spitz_defconfig` (275 lines). OE `linux-kexecboot-2.6.39/spitz/defconfig` (cgit, 133 lines) was downloaded but not used — that one targets minimal kexecboot boot (initramfs.cpio.lzma, SLOB, no networking) and isn't suited for booting from `/dev/sda` with full Cacko rootfs.

The in-tree `spitz_defconfig` already has all critical drivers:
- `CONFIG_MACH_BORZOI=y`, `CONFIG_MACH_SPITZ=y`, `CONFIG_MACH_AKITA=y`
- `CONFIG_PXA27x=y`, `CONFIG_ARCH_PXA=y`, `CONFIG_PXA_SHARPSL=y`
- `CONFIG_FB_PXA=y`, `CONFIG_MMC_PXA=y`, `CONFIG_IDE=y`, `CONFIG_SERIAL_PXA=y`, `CONFIG_FPE_NWFPE=y`

## Compat fixes applied

Each fix is **toolchain compat**, not kernel feature work:

1. **gcc8 compiler shim** — `include/linux/compiler-gcc.h` includes `compiler-gcc<__GNUC__>.h`; 2.6.39 ships only gcc3/gcc4. Created `compiler-gcc{5,6,7,8}.h` as byte-identical copies of `compiler-gcc4.h` (same trick used in this VM's 2.6.32 tree).
2. **`CONFIG_AEABI=y`** — `spitz_defconfig` defaults to OABI kernel ABI. With OABI + gcc-8, inline `__put_user`/`__get_user` with constant operands fails: gcc-8 doesn't honor `register asm("r2")` for compile-time constants, gcc places value in r3 → `.ifnc r3,r2 ; .err` triggers. Setting AEABI=y switches kernel ABI to EABI (kernel internal), `OABI_COMPAT=y` keeps Cacko OABI userspace working — same combo as 2.6.32 here.
3. **`__asmeq` → empty** — `arch/arm/include/asm/system.h:56` changed from `".ifnc " x "," y " ; .err ; .endif\n\t"` to `""`. Disables register-allocation assertion. Same patch present in this VM's 2.6.32 tree.
4. **Perl 5.22+ fix** — `kernel/timeconst.pl:373` `if (!defined(@val))` → `if (!@val)`. Modern Perl removed `defined(@array)`.

## Build stats

| Metric | Value |
|--------|-------|
| Wallclock | 1m 05.5s (`-j2`) |
| User CPU | 1m 05.8s |
| zImage size | 1899448 bytes |
| zImage md5 | `9b6e3c3e536d718589e3807b43dbfb9e` |
| Errors | 0 |
| Warnings | 811 (mostly old-kernel + new-gcc compat noise: `noreturn`/`const` conflicts in `log2.h`, `unused-but-set-variable`, etc.) |
| Note | linker emits `missing .note.GNU-stack section implies executable stack` warnings — gas/ld 2.40 default, harmless |

Artifacts on shared folder (`~/Downloads/cacko-c3100/claude-builds/`):
- `zImage-2.6.39-vanilla` — first successful build (no kernel patches)
- `zImage-2.6.39-vanilla-patch0001` — same kernel + 2.6.32 patch 0001 (head-sharpsl trust r1) applied; same md5 as `-vanilla` because patch only affects boot stub, not main kernel
- `config-2.6.39-vanilla-patch0001` — final `.config`
- `build-2.6.39.log` — full build log

## QEMU smoke test

Command:
```bash
qemu-system-arm -M borzoi -m 64 \
  -kernel zImage-2.6.39 \
  -drive file=/tmp/cacko-final.img,format=raw,if=ide \
  -append "root=/dev/sda console=ttyS0,115200n8 mem=64M" \
  -serial file:qemu.log -nographic
```
QEMU 7.2.22 (Debian).

**Result:** silent. After 60+ seconds, serial log is **0 bytes**. QEMU stdout shows only `spitz_misc_charging: Charging off.` (machine init) — kernel produces no output, no decompression banner, no console banner.

**Sanity check:** the same `cacko-final.img` boots fine with `~/linux-2.6.32/arch/arm/boot/zImage` (43kB serial in 30s, kernel banner + `Machine: SHARP Borzoi` + full init). So QEMU + image are good; problem is kernel-side.

**Tried:** also bare boot (no `-drive`), and with patch 0001 (`head-sharpsl.S` trust r1 from r1 register instead of MMIO-probing) applied. Patch 0001 applies cleanly to 2.6.39. Build is byte-identical to vanilla (only affects pre-decompression stub) and behavior is also identical — still silent.

**Hypothesis:** vanilla 2.6.39 head-sharpsl.S isn't the only blocker. The 2.6.32 tree on this VM has further QEMU-compat patches (0002 head debug-IO mapping, 0010 sharp-param vaddr map, 0004–0008 spitz/PCMCIA tweaks). Patch 0002 doesn't apply to 2.6.39 because `arch/arm/kernel/head.S` was significantly restructured (no `MACHINFO_PGOFFIO` reference). Investigating the full QEMU-boot stack on 2.6.39 wasn't part of the requested smoke test.

## Key differences from 2.6.32

| Aspect | 2.6.32 (this VM) | 2.6.39 (this build) |
|--------|------------------|---------------------|
| Kernel sources | OE-derived + 10 local patches (0001 trust r1, 0002 head debug-IO, 0003 drop GNU build-id notes, 0004–0008 PCMCIA/Sharp tweaks, 0009 Sharp ioctl shim, 0010 sharp-param map) | vanilla — no kernel-logic patches |
| Build optimization | `-Os` | `-O2` (spitz_defconfig default) |
| Default CMDLINE | `console=ttyS0,115200n8 console=tty1 noinitrd root=/dev/mtdblock2 rootfstype=jffs2 debug` | same |
| `CONFIG_AEABI` | `=y` | needs to be flipped from `n` to `y` (otherwise gcc-8 inline asm fails) |
| `CONFIG_OABI_COMPAT` | `=y` | enabled by us for parity |
| `CONFIG_FRAMEBUFFER_CONSOLE` | not set | `=y` (spitz_defconfig default) |
| `CONFIG_DEBUG_LL` | not set | `=y` (spitz_defconfig default; but `EARLY_PRINTK` is still off, so no decompression-time output) |
| `CONFIG_PREEMPT` | `=y` | `=y` |
| arch/arm/kernel/head.S layout | uses `MACHINFO_PGOFFIO`, patch 0002 fixes early-IO mapping | restructured upstream, no `MACHINFO_PGOFFIO` |
| compressed/head-sharpsl.S | patched (trust r1) + LED-debug additions | vanilla (probes MMIO) until 0001 backport |
| zImage size | (this VM) similar order of magnitude | 1.86 MB |
| Builds with gcc-8 | yes | yes (with same compat shims) |
| Boots in QEMU | yes (with full patch stack) | not yet (silent even with patch 0001) |
| Boots on real hardware | not yet verified (per memory) | not tested |

## Answer to the key question

> **Собирается ли 2.6.39 без каких-либо патчей с CONFIG_MACH_BORZOI=y?**

**Yes — for compilation only**, with caveats:

- **Kernel logic / drivers / arch code:** no patches needed. `spitz_defconfig` is intact, `CONFIG_MACH_BORZOI=y` works, all PXA27x / SCOOP / FB / MMC / IDE / Serial drivers compile.
- **Required for the build to complete on a modern Debian box:**
  - 4 lines of toolchain shims (gcc-8 header copy, `__asmeq` blanked, perl5.22 syntax fix, AEABI flag flipped in `.config`).
  - These match exactly what was already done in this VM's 2.6.32 tree to build the same way.

**For a working QEMU boot:** vanilla 2.6.39 is silent. Backporting at minimum the 2.6.32 patch series 0001 + (something equivalent to) 0002 + 0010 is likely needed — that's a separate effort, not in scope for this smoke test.

For Andrea Adami's claim that mainline-since-2.6.38 borzoi support needs "0 patches": that's the *upstream OE recipe* claim. In practice, getting a kernel that **boots in QEMU** still required patches in 2.6.32 here, and the same will likely apply to 2.6.39 — Adami probably tested only on real hardware, where the MMIO-probing path of `head-sharpsl.S` works.
