# Kernel patch comparison — greguu 3.11.3 vs OE 2.6.39 vs our 2.6.32

Date: 2026-05-08
Goal: identify which of our 2.6.32 patches are essential, which are QEMU-only / redundant, and what we are missing for real-hardware boot on Sharp Zaurus C3100 (borzoi/PXA270).

References:
- A — greguu/linux-3.11.3-borzoi (HW-tested on C3100). Single squash commit `5c388ec` "inital Zaurus patches" on top of vanilla 3.11.3.
  https://github.com/greguu/linux-3.11.3-borzoi/commit/5c388ecfe2395537ea1afa598f9ecfb7f47d8d46
- B — OE meta `recipes/linux/linux-kexecboot-2.6.39` and `linux-kexecboot-2.6.38` (HW-tested via Adami installkits). Verified: zero out-of-tree patches for spitz family, only `defconfig` per machine.
  https://github.com/openembedded/openembedded/tree/master/recipes/linux/linux-kexecboot-2.6.39
  https://github.com/openembedded/openembedded/tree/master/recipes/linux/linux-kexecboot-2.6.38
  Note: `linux-kexecboot-2.6.32` in the same OE tree is OMAP-only and does NOT carry a spitz subdir — i.e. OE jumped from 2.6.21-hh20 directly to 2.6.38 for spitz, skipping 2.6.32 entirely.
- C — our patches in `/Users/ivangirya/Downloads/cacko-c3100/patches/kernel-2.6.32/` (works in QEMU borzoi, hangs on real C3100 after kexec).

## Task 1 — greguu 3.11.3 patches (full enumeration)

All eight files come from a single commit `5c388ecfe2395537ea1afa598f9ecfb7f47d8d46`; greguu did not split them. Reconstructed list:

| # | Files touched | Purpose | HW or QEMU? | Maps to ours? |
|---|---|---|---|---|
| g1 | `arch/arm/common/sharpsl_param.c` | Comment out `memcpy(&sharpsl_param, (void *)PARAM_BASE, ...)` with note "Breaks boot -> needs fix !". The kernel-side Sharp-param fixup loader was crashing in 3.11.3 so greguu disabled it. | **HW-relevant** (greguu found this on real C3100) | Closely related to our **patch 0010** but at kernel level, not user-virt. Different address (0xa0000a00 PHYS vs our 0xef080000 USER-VIRT). Both indicate sharpsl_param machinery is broken on modern kernels. |
| g2 | `arch/arm/mach-pxa/spitz.c` | Three changes: (a) `default_trigger = "sharpsl-charge"` → `"heartbeat"` (charge-LED uses heartbeat trigger because the SharpSL charge driver is gone); (b) `default_trigger = "ide-disk"` → `"disk-activity"` (LED trigger renamed in mainline since PATA replaced IDE); (c) USB `power_budget = 150` → `180` (3% extra to handle picky USB sticks/hubs). | HW (USB), kernel-version-bridge (LED names) | **Not in ours.** We still use IDE/PATA in 2.6.32 era so trigger names differ. USB 180 mA is HW polish. |
| g3 | `drivers/ata/libata-core.c` | Add `#include <linux/leds.h>` and `ledtrig_disk_activity()` call in `ata_qc_complete()`. | Cosmetic (HDD LED) | n/a |
| g4 | `drivers/leds/ledtrig-disk.c` (new file, 64 lines) | New LED trigger named `disk-activity` registered as a generic LED trigger that is poked by the libata-core hook. | Cosmetic | n/a |
| g5 | `drivers/leds/trigger/Kconfig` | Rename `LEDS_TRIGGER_IDE_DISK` → `LEDS_TRIGGER_DISK`, broaden depends `IDE_GD_ATA` → `IDE_GD_ATA \|\| ATA`. | Build config | n/a |
| g6 | `drivers/leds/trigger/Makefile` | Wire new ledtrig-disk.o under `CONFIG_LEDS_TRIGGER_DISK`. | Build config | n/a |
| g7 | `drivers/leds/trigger/ledtrig-disk.c` (duplicate of g4) | Same file copy under `trigger/` subdir. Greguu accidentally added this file in two locations (`drivers/leds/` and `drivers/leds/trigger/`). | n/a | n/a |
| g8 | `include/linux/leds.h` | Rename `ledtrig_ide_activity()` → `ledtrig_disk_activity()`. | Build config | n/a |

So greguu's patch set is, functionally:
1. **Disable broken kernel sharpsl_param fixup** (1 file)
2. **LED rename / disk-activity trigger** (5 files, all cosmetic)
3. **USB power_budget 150 → 180** (1 line in spitz.c)
4. **Charge LED on heartbeat** (1 line in spitz.c, because sharpsl-charge driver gone)

That's it. No PCMCIA fixes, no head.S changes, no machine-ID work, no Sharp ioctl shims, no userspace param-area mapping.

## Task 2 — OE 2.6.39 / 2.6.38 patch verification

Confirmed by directory listings:
- `recipes/linux/linux-kexecboot-2.6.39/` contains only `linux-kexecboot_2.6.39.bb` and `<machine>/defconfig` for akita, c7x0, collie, poodle, spitz, tosa.
- Same for `linux-kexecboot-2.6.38/`. **Zero out-of-tree patches** for spitz.
- `linux-kexecboot-2.6.32/` exists but has NO spitz subdir — it carries only OMAP3/Beagleboard recipes. The OE Sharp series jumps from 2.6.21-hh20 to 2.6.38.

The 2.6.39 spitz `defconfig` (134 lines) selects: `CONFIG_ARCH_PXA=y`, `CONFIG_MACH_AKITA=y`, `CONFIG_MACH_BORZOI=y`, `CONFIG_PCMCIA_PXA2XX=y`, `CONFIG_ATA=y`, `CONFIG_APM_POWER=y`, `CONFIG_LEDS_TRIGGER_HEARTBEAT=y`. Notably absent: `CONFIG_LEDS_TRIGGER_DISK` (because mainline 2.6.39 doesn't have it; greguu added it later for 3.11.3).

So for 2.6.38/2.6.39, vanilla mainline + a defconfig is enough for HW boot. No backporting work needed at that era because PCMCIA + spitz_pcmcia_init + machine_init were already stable in mainline by then.

## Task 3 — Comparison table

✓ = present and active, ✗ = absent, ~ = partial / different mechanism, n/a = not applicable

| Concern | greguu 3.11.3 | OE 2.6.39 (vanilla) | our 2.6.32 |
|---|---|---|---|
| machine-ID trust from bootloader (skip TC6393 probe) | ✗ relies on mainline auto-probe in head-sharpsl.S | ✗ same | ✓ **patch 0001** trusts r1 if it matches a known SharpSL ID |
| head-sharpsl.S has BORZOIID branch | ✓ (mainline since pre-2.6.32) | ✓ | ✓ (mainline already has it; our patch adds bypass on top) |
| early head.S debug-IO mapping respects high vectors | n/a (mainline head.S restructured in 2.6.36-37, no longer has the lookup-machine-type code our patch modifies) | n/a (different head.S) | ✓ **patch 0002** (suspected to break HW per memory `2632-hardware-boot-suspect-patch0002.md`) |
| vmlinux.lds drops `.note.gnu.build-id` | ✗ | ✗ | ✓ **patch 0003** (toolchain bridge — newer binutils emit build-id, kernel doesn't expect it) |
| `spitz_pcmcia_init()` exists in spitz.c | ✓ (since 2.6.39) | ✓ | ✗ in vanilla 2.6.32; ✓ via **patches 0004, 0006, 0007** (backport) |
| Disable `gpio_keys_device` early in spitz.c | ✗ | ✗ | ✓ **patch 0004** (commented out as "bring-up quirk" — borzoi reads KEY_SUSPEND immediately) |
| `PWER/PFER/PRER/PGSR0..2` set in common_init | ✗ | ✗ | ✓ **patch 0005** (forces 2.4-era PM defaults; mainline left them at reset value) |
| `gpio_direction_input(SPITZ_GPIO_HSYNC)` early | ✗ (HSYNC GPIO is configured later via mfp_config) | ✗ | ✓ **patch 0005** |
| `pxa_gpio_mode(...)` for PCMCIA pins in spitz_pcmcia_init | ✗ (mainline 2.6.39 spitz_pcmcia_init only sets `num_devs`/`platform_scoop_config`; pin muxing is in spitz_pin_config table fed through `pxa2xx_mfp_config()`) | ✗ | ✓ **patches 0006, 0007** (extra belt-and-braces; with proper MFP table this should be redundant) |
| pata_pcmcia gcc-12 implicit-decl shim | n/a (3.11 toolchain works with gcc-4.4 era) | n/a (gcc-4.4) | ✓ **patch 0008** (only needed because we build on Debian 12 + gcc-12) |
| Sharp-userspace APM/F ioctl shims (return 0 for `_IOC_TYPE='A'`/`'F'`) | ✗ | ✗ | ✓ **patch 0009** (Cacko Qt/E 2.3.2 binary compat — pure userspace problem) |
| 0xef080000 zero-page user-virt mapping (Sharp Param Area for QtPalmtop) | ✗ | ✗ | ✓ **patch 0010** (font-table virt addr hardcoded into libqte 2.3.2) |
| sharpsl_param kernel fixup (`sharpsl_save_param()` from 0xa0000a00) | ✗ disabled by greguu (memcpy commented out, "Breaks boot") | ✓ unchanged from mainline (active) | ✓ unchanged from mainline (active) |
| LED `disk-activity` trigger | ✓ new file ledtrig-disk.c | ✗ (mainline still uses ide-disk) | ✗ (we use ide-disk via stock 2.6.32 LED triggers) |
| LED charge default = `heartbeat` (because sharpsl-charge gone) | ✓ | ✗ (sharpsl-charge still alive in 2.6.39) | ✗ (sharpsl-charge present in 2.6.32) |
| USB `power_budget = 180` mA | ✓ | ✗ (150 in mainline 2.6.39) | ✗ (150 in mainline 2.6.32) |
| sharpsl_pm.c battery driver | ✓ mainline | ✓ mainline | ✓ mainline |
| LZMA/LZO compressed kernel + LZMA initramfs | configured via custom `arch-kexecboot` build | inherited from `linux-kexecboot.inc` (CONFIG_KERNEL_LZMA=y, INITRAMFS_COMPRESSION_LZMA) | n/a — not a mainline patch issue |

## Task 4 — deep-dives

### (a) sharpsl_param / 0xef080000

Two distinct things conflated by the file path naming:

1. **Kernel-side SharpSL parameter block** — `arch/arm/common/sharpsl_param.c`. Reads from physical `0xa0000a00` (`PARAM_BASE`) via simple `memcpy` in `sharpsl_save_param()`, called from `spitz.c::common_init()`. Goal: pull LCD-comadj/UUID/touch-cal/AD-cal/PHAD-cal from the area the bootloader populated.
   - Files in 2.6.32 mainline: `arch/arm/common/sharpsl_param.c`, `arch/arm/include/asm/mach/sharpsl_param.h`. Source verified identical between v2.6.32 and v2.6.39 in torvalds tree (both 63 lines, byte-for-byte).
   - greguu's 3.11.3 patch comments out the actual `memcpy` line with the note "Breaks boot -> needs fix !". This means by 3.11.3 era the memcpy from `0xa0000a00` either page-faults (no early static mapping) or returns zeros that confuse later code. greguu's workaround is to skip it entirely, accepting that touch-cal/comadj fall back to `-1`.
   - In 2.6.32 mainline this code path is still intact and works in QEMU because QEMU's spitz.c memory model includes RAM at that physical address with usable content.
   - There is no SHARPSL_* config knob that disables this code; you either patch it out or live with whatever's mapped at PHYS 0xa0000a00.
   - **Implication for our 2.6.32**: `sharpsl_save_param()` may be a real-HW boot blocker too. greguu's comment is direct evidence. Worth testing the same memcpy disable on our 2.6.32 — it costs nothing (just default `-1` for cal values) and removes one early DRAM access during machine_init.

2. **Userspace virtual `0xef080000` Sharp Parameter Area** — what our patch 0010 maps. This is something **completely different**: it's a userspace-readable mapping that Sharp's stock 2.4.20 kernel exposed for QPe/QtPalmtop to read font tables and other params. It is **not present in any mainline kernel** (2.6.32, 2.6.39, 3.11.3) — neither greguu nor OE address it because they never run Sharp's binary Qt/E userspace; they ship clean OE/Arch userspace built against modern Qt or framebuffer stacks.
   - Therefore patch 0010 is purely a Cacko-userspace compatibility shim, not redundant with anything mainline does.
   - Not removable while we run libqte.so.2.3.2 from Cacko 1.23.

### (b) early-boot mapping / patch 0002

Our patch 0002 modifies `arch/arm/kernel/head.S` around line 296 (post-`__lookup_machine_type`) to map only one section of PXA I/O instead of the loop that walks up to `0xffffffff`. Goal: don't clobber the high-vectors slot at `0xffff0000`.

Diff between mainline `arch/arm/kernel/head.S` v2.6.32 and v2.6.39 shows the file was **massively restructured** between those versions:
- 2.6.32: linear flow, `__lookup_machine_type` at the top, then a single DEBUG-LL I/O map loop right after.
- 2.6.39: refactored into `__create_page_tables` subroutine. `__lookup_machine_type` is gone; r8 carries phys_offset; identity mapping created via `__enable_mmu_loc`. The DEBUG-LL window is set up using `addruart` macro from `mach/debug-macro.S` rather than inline.

Specifically the loop our patch limits ("Mapping the full PXA I/O window up to 0xffffffff clobbers the 0xffff0000 high-vectors slot") is **absent** in 2.6.39. The relevant rewrite landed in commit-series for ARM_PATCH_PHYS_VIRT (2.6.36) and the `__HEAD` restructure (2.6.36/37). So:
- The bug pattern our patch addresses is a 2.6.32-era artifact.
- It simply does not occur in 2.6.39+ because the I/O mapping no longer overruns up to 0xffffffff.
- Combined with memory note `2632-hardware-boot-suspect-patch0002.md` (gcc-12 ruled out, 0002 suspected on real HW), patch 0002 may be:
   - **necessary** in QEMU because QEMU's PXA debug UART is at a particular offset that triggers the overflow,
   - **wrong** on real C3100 because the mapping it creates is incomplete (single section vs the full DEBUG_LL window the bootloader expects to be live).

Two ways to verify: (a) build a 2.6.32 zImage with patch 0002 reverted and try on QEMU (memory note already confirms a no-0002 zImage exists for the HW test); (b) inspect bootloader → kernel handoff: kexecboot enters at the kernel start with MMU off; if our patch 0002 leaves part of the I/O space unmapped, any `printk()`/`add_preferred_console()` call that reaches `addruart` before `paging_init()` will fault.

## Recommendations for our 2.6.32

Concrete actions, ranked by likely HW-boot impact:

1. **Test patch 0002 reverted on real HW.** Memory `2632-hardware-boot-suspect-patch0002.md` already prepared a no-0002 zImage. Mainline restructured this code in 2.6.36+ and OE 2.6.38/2.6.39 vanilla boots fine, so the patch is QEMU-shaped and may be the HW hang root cause.
2. **Try greguu's `sharpsl_save_param` memcpy disable on 2.6.32.** Comment out the `memcpy(&sharpsl_param, (void *)PARAM_BASE, ...)` line in `arch/arm/common/sharpsl_param.c`. Cost: comadj/touch fall back to -1 (touchscreen calibration handled later by user-space). Benefit: removes the same early-DRAM access that greguu found broken on real C3100.
3. **Verify patch 0001 doesn't break HW.** Sharp ROM does not pass r1, so on real C3100 `r7=0` after head.S preamble. Our `cmp r0, .POODLEID` etc. all fail and we fall through to mainline auto-detect — should be fine. But: if kexecboot is the bootloader (it is in the HW test path), it does pass r1=`MACH_TYPE_BORZOI` in r1, so the bypass triggers. That's the intended path. Keep this patch.
4. **Patches 0006, 0007 likely redundant on a clean MFP table.** 2.6.39 mainline does NOT do explicit `pxa_gpio_mode()` for PCMCIA pins in `spitz_pcmcia_init`; the pin muxing is done by `pxa2xx_mfp_config(spitz_pin_config)`. If our 2.6.32 `spitz_pin_config` table contains the right MFP entries (it does, from mainline), 0006/0007 are belt-and-braces. They shouldn't break anything, but they are not the gap that mainline 2.6.39 fills.
5. **Patch 0005 (PWER/PFER/PRER/PGSR0..2 + HSYNC)** — mainline 2.6.39 does NOT touch these registers. They retain reset defaults. Our patch forces 2.4-era values that may or may not be correct for borzoi. Risk-of-removal: low; benefit unclear. Worth A/B testing.
6. **Patch 0010 (0xef080000 user-virt) — keep as-is.** Pure Cacko userspace compatibility, not addressed anywhere upstream. No mainline alternative exists.
7. **Patch 0009 (Sharp APM/pxafb ioctl shims) — keep as-is.** Same reason. Cacko-userspace specific. Note: it also contains diagnostic printks in `kernel/exit.c` and `fs/open.c` that should be stripped before any production build (per memory `qpe-launcher-rendering-2026-05-08.md` rendering is now working under QEMU; the prints are spammy on HW).
8. **Patch 0008 (gcc-12 pata_pcmcia)** — strictly toolchain-driven. Keep while building under Debian 12. Drop when cross-compiling with gcc-4.4 era (linaro / OE squeeze chroot path described in `vm-debian-access.md`).
9. **What we are missing vs greguu — none of it is HW-essential for boot:**
   - `power_budget = 180` mA — comfort, not a boot blocker.
   - `sharpsl-charge` → `heartbeat` LED rename — only relevant in 3.11+ where `sharpsl-charge` driver was removed; 2.6.32 still has it.
   - `disk-activity` LED trigger — purely cosmetic.
10. **What we are missing vs OE 2.6.39 — also nothing**: OE just runs vanilla. Our patches 0004/0005/0006/0007 are essentially backporting the 2.6.39 spitz.c upgrades to 2.6.32 manually. The cleanest alternative is to upgrade base kernel to 2.6.38/2.6.39 vanilla, which by Adami's evidence boots HW with zero patches — but that's a separate re-baseline effort outside the scope of this comparison.

### Top single suggestion
If we want one experiment to unblock HW boot today, it is **(1) revert patch 0002** and rebuild. The mainline-rewrite story plus the existing suspicion in `2632-hardware-boot-suspect-patch0002.md` plus the no-0002 zImage already on the SD make this the cheapest decisive test.

If that does not boot, the second test is **(2) disable `sharpsl_save_param` memcpy** (greguu's exact change). Two-line patch, no functional regression beyond default-`-1` cal values which hardware-specific drivers handle gracefully.
