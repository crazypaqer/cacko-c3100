# Poky 2.6.21 Audit

Date: 2026-05-07

## What We Actually Know

- The working `2.6.21` baseline in QEMU is the prebuilt Poky kernel:
  - `poky-blinky/zImage-2.6.21-blinky-3.0-spitz.bin`
- We do **not** have the embedded `.config` inside that binary.
- We **do** now have the real Poky recipe inputs:
  - `poky-blinky/recipes/linux-rp_2.6.21.bb`
  - `poky-blinky/recipes/linux-rp.inc`
  - `poky-blinky/recipes/linux-rp-2.6.21/defconfig-spitz`

## What Poky Did For Spitz

From `linux-rp.inc` and `defconfig-spitz`:

- Base source: `linux-2.6.21.tar.bz2`
- Final `.config` was generated dynamically:
  1. start from `defconfig-spitz`
  2. remove `CONFIG_AEABI`, `CONFIG_OABI_COMPAT`, `CONFIG_CMDLINE`, `CONFIG_LOGO`
  3. inject Poky command line
  4. if EABI toolchain: add
     - `CONFIG_AEABI=y`
     - `CONFIG_OABI_COMPAT=y`
  5. run `yes '' | make oldconfig`

Important Spitz values from real Poky `defconfig-spitz`:

- `CONFIG_VECTORS_BASE=0xffff0000`
- `CONFIG_AEABI=y`
- `CONFIG_OABI_COMPAT=y`
- `CONFIG_FPE_NWFPE=y`
- `# CONFIG_FPE_NWFPE_XP is not set`
- `CONFIG_PREEMPT=y`
- `CONFIG_HZ=100`
- `CONFIG_PM=y`
- `CONFIG_APM_EMULATION=y`
- `CONFIG_PCMCIA_PXA2XX=y`
- `CONFIG_KEYBOARD_SPITZ=y`
- `CONFIG_BACKLIGHT_CORGI=y`
- `CONFIG_FB_PXA=y`
- `CONFIG_FRAMEBUFFER_CONSOLE=y`
- `CONFIG_FRAMEBUFFER_CONSOLE_ROTATION=y`
- `CONFIG_USB_GADGET=m`
- `CONFIG_USB_GADGET_PXA27X=y`
- `CONFIG_USB_PXA27X=m`
- `CONFIG_USB_ETH=m`
- `CONFIG_USB_ETH_RNDIS=y`
- `CONFIG_MMC_PXA=y`
- `CONFIG_MTD_NAND_SHARPSL=y`
- `CONFIG_DEBUG_KERNEL=y`
- `# CONFIG_DEBUG_LL is not set`

Poky Spitz command line:

```text
console=ttyS0,115200n8 console=tty1 noinitrd root=/dev/hda1 rootfstype=ext3 rootdelay=1 rw fbcon=rotate:1 dyntick=enable quiet
```

## What Our 2.6.32 Already Matches

Current build tree:

- `/home/parallels/linux-2.6.32-codex/.config`

Current `2.6.32` already matches Poky in several critical areas:

- `CONFIG_AEABI=y`
- `CONFIG_OABI_COMPAT=y`
- `CONFIG_FPE_NWFPE=y`
- `CONFIG_PREEMPT=y`
- `CONFIG_HZ=100`
- `CONFIG_PM=y`
- `CONFIG_PCMCIA_PXA2XX=y`
- `CONFIG_KEYBOARD_SPITZ=y`
- `CONFIG_FB_PXA=y`
- `CONFIG_MMC_PXA=y`
- `CONFIG_MTD_NAND_SHARPSL=y`
- `CONFIG_FRAMEBUFFER_CONSOLE=y`
- `CONFIG_FRAMEBUFFER_CONSOLE_ROTATION=y`
- `CONFIG_DEBUG_LL is not set`

This means the current `2.6.32` failure is **unlikely** to be caused by:

- EABI/OABI mismatch
- missing NWFPE
- missing framebuffer console
- missing PCMCIA/MMC/NAND base support

## Current 2.6.32 Differences That Still Look Suspicious

Compared to Poky `2.6.21`, the main meaningful differences are:

1. Backlight stack

- Poky `2.6.21`: `CONFIG_BACKLIGHT_CORGI=y`
- current `2.6.32`: `CONFIG_BACKLIGHT_GENERIC=y`

This lines up with the code delta:

- `2.6.21` uses old Sharp-specific LCD/SSP/backlight path
- `2.6.32` already moved to `corgi-lcd` + SPI + generic backlight

2. USB gadget linkage

- Poky `2.6.21`: `CONFIG_USB_GADGET=m`, `CONFIG_USB_PXA27X=m`
- current `2.6.32`: `CONFIG_USB_GADGET=y`, `CONFIG_USB_PXA27X=y`

Probably not the primary reason for the black screen after kernel handoff, but still a real config delta.

3. Built-in kernel command line

- Poky Spitz used `root=/dev/hda1 rootfstype=ext3 rootdelay=1 rw fbcon=rotate:1 ...`
- current `2.6.32` `.config` still carries the old mainline string for `mtdblock2`

`kexecboot` should override this via `APPEND`, but this should still be cleaned up later.

## Tooling Findings

### Confirmed bug we already hit

Image pack scripts originally compressed the raw image **before** `umount`/`losetup -d`.

Result:

- inode size for `boot.cfg` looked correct
- actual file blocks in the compressed image still contained stale garbage
- `kexecboot` silently dropped the menu entry

This has already been fixed for the current `2.6.32` SD path.

### Remaining confidence level

The confirmed bug means we should not blindly trust helper scripts.

However, current review suggests:

- `patch_current_sd_to_2632_single_in_vm.sh` now finalizes correctly
- `package_2632_prod_image_in_vm.sh` now finalizes correctly
- `package_3113_wifi_2632_prod_in_vm.sh` now finalizes correctly
- `fix_usbnet_image.sh` modifies the mounted image and exits after `sync`; it does not itself gzip the image
- `package_3113_ecmonly_in_vm.sh` still looks superficially similar, but it calls `fix_usbnet_image.sh` and only gzips afterwards, so it does not repeat the exact same bug

## Toolchain Findings

Inside the Debian VM we currently have:

- modern cross-compiler:
  - `/usr/bin/arm-linux-gnueabi-gcc`
  - version `12.2.0`
- very old Cacko toolchain:
  - `/home/parallels/cacko-toolchain/cross/arm/2.95.3/bin/arm-cacko-linux-gnu-gcc`

But the old Cacko compiler is an `i386` host binary and does not run in the current VM because:

```text
Could not open '/lib/ld-linux.so.2'
```

So at the moment:

- `2.6.32` is being built with a modern GCC 12 toolchain
- there is no known-good Poky-era ARM toolchain currently usable in the VM

This does **not** prove the compiler is the root cause, but it keeps toolchain drift on the suspect list.

## Why Rebuilding 2.6.21 Still Matters

A local `2.6.21` build is useful as a control experiment:

- if we rebuild a Poky-like `2.6.21` and it also fails on hardware, the problem is likely in:
  - our toolchain
  - our packaging
  - or our kernel build pipeline assumptions
- if a Poky-like `2.6.21` works, the problem is much more likely specific to:
  - `2.6.32` board glue
  - or `2.6.32` platform code transitions

## What Blocks A Faithful 2.6.21 Rebuild Right Now

The local Poky tree contains:

- recipe
- include logic
- Spitz defconfig
- recipe-local `file://` patches

But many recipe patches still point to old OpenZaurus archive URLs and are **not** present locally:

- `sharpsl_pm_fixes1-r0.patch`
- `usb_pxa27x_udc-r4.patch`
- `pxa_cf_initorder_hack-r1.patch`
- `pm_changes-r1.patch`
- `input_power-r7.patch`
- `pxa25x_cpufreq-r2.patch`
- and others

Direct access to the original `rpsys.net` archive now returns `404`.

The OpenEmbedded mirrors we checked still contain `.md5` entries for some of these filenames, but not the payload files themselves.

## Best Next Step

Do not assume we can already rebuild the exact Poky `2.6.21-r6`.

Instead:

1. recover as much of the missing `linux-rp` patchset as possible
2. reconstruct a closer Poky-like `2.6.21`
3. use that as a control hardware test
4. in parallel, keep treating `2.6.32` failure as most likely board-glue related rather than a random config mistake
