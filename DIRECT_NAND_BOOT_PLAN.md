# Direct NAND Boot Plan

Date: 2026-05-09

## Decision

The final Cacko-like ROM should not depend on kexecboot. It should boot like
Cacko/Sharp: a predetermined kernel from the Sharp SMF kernel area and root from
NAND/microdrive according to a fixed command line.

kexecboot remains a development tool only.

## Why kexecboot Was Useful

- It avoided repeated risky writes to NAND while 2.6.32 was not proven.
- It gave a recovery-friendly menu for many broken kernel variants.
- It let us test kernels larger than the Sharp kernel window by loading them
  from SD/CF.
- It exposed an important issue: a kexec-launched kernel inherits live hardware
  state from the host kernel, so full PXA MFP reconfiguration can lock the bus.

## Why It Should Go Away

- It adds a visible extra boot layer and card scan delay.
- It changes the hardware state before our kernel starts.
- It hides cold-boot problems that the final firmware must solve.
- The installed system should not search cards or ask for a kernel choice.

## Direct Boot Mechanism

The open `zaurus-updater` path for SL-C3100 writes a kernel file to the Sharp SMF
kernel area:

```sh
/sbin/nandlogical $SMF_MTD WRITE 0xe0000 $DATASIZE $TARGETFILE
```

The updater accepts `zImage` or `zImage.bin`. For a direct pack we must not place
kexecboot as `zImage`; only the target kernel should be present as `zImage.bin`.

## Current Blocker

The Sharp updater code uses this kernel window:

```sh
MTD_PART_SIZE=0x13C000
```

That is 1294336 bytes. Current full 2.6.32 kernels are larger:

```text
zImage-2.6.32-headfix-0003-device    1811684 bytes
zImage-2.6.32-pata                   1811684 bytes
zImage-2.6.32-optimized              1732508 bytes
zImage-2.6.32-ksafe variants         1699244+ bytes
```

So direct flashing must wait for a slim cold-boot kernel, or we must deliberately
change the SMF layout/boot assumption after auditing it. Blindly flashing the
current 1.7-1.8 MB kernels into the normal kernel window is not safe.

## Kernel Split

We now need two explicit kernel profiles:

- `ksafe`: kexec-safe, avoids live MFP/LCD/external-bus reprogramming, useful for
  SD/CF experiments.
- `direct`: cold-boot/full-init, Cacko-style, must fit in the Sharp kernel window
  or come with a proven larger SMF layout.

## Direct Kernel Requirements

- Fits under `0x13c000` unless we prove a larger direct boot area.
- `CONFIG_MACH_SPITZ=y` and `CONFIG_MACH_BORZOI=y`.
- `CONFIG_AEABI=y` and `CONFIG_OABI_COMPAT=y` for old Cacko userspace.
- `CONFIG_CMDLINE` should include:

```text
console=ttyS0,115200n8 console=tty1 noinitrd root=/dev/mtdblock2 rootfstype=jffs2 debug
```

- NAND/JFFS2/root console must be built in, not modules.
- Keep LCD/framebuffer/input built in only if size allows; otherwise first direct
  test can boot shell/serial and add UI hardware back incrementally.

## Installer Work

Added safe generator:

```text
make_sd_update_direct_2632_nand_pack.sh
```

It creates a direct Cacko-style SD update pack only if the selected kernel fits
the Sharp updater kernel window. By default it refuses current oversized kernels
instead of producing a dangerous package.

To use later with a slim kernel:

```sh
KERNEL=/path/to/slim/zImage ./make_sd_update_direct_2632_nand_pack.sh
```

## First Direct Candidate

Built a first minimal cold-boot NAND candidate:

```text
/Users/ivangirya/Downloads/cacko-c3100/built-modules/zImage-2.6.32-direct-slim-nand
```

Size:

```text
1000028 bytes
```

This fits the Sharp updater kernel window with margin. It is intentionally a
minimal NAND-shell proof-of-boot kernel:

- no modules
- no network
- no USB
- no PCMCIA/ATA/SCSI/IDE
- no sound
- NAND/JFFS2, framebuffer console, basic input, SharpSL PM/MAX1111 are built in
- direct cmdline boots Cacko NAND root to `/bin/sh`

The direct SD update pack is:

```text
/Users/ivangirya/Downloads/cacko-c3100/sd-update-direct-2632-nand-minimal/
/Users/ivangirya/Downloads/cacko-c3100/codex-builds/sd-update-direct-2632-nand-minimal-20260509.tar.gz
```

It contains only `zImage.bin` as a kernel payload. There is no `zImage`,
`boot.cfg`, or kexecboot payload in this pack.

## First Modular Direct Candidate

Built a more useful direct candidate that still fits the Sharp kernel window:

```text
/Users/ivangirya/Downloads/cacko-c3100/built-modules/zImage-2.6.32-direct-modular-nand
```

Size:

```text
1232816 bytes
```

Margin:

```text
61376 bytes below 0x13c000
```

This keeps NAND/JFFS2/fb/console/input/PM built in, while moving larger hardware
blocks to modules:

- PCMCIA socket support
- `pata_pcmcia`
- HostAP Prism Wi-Fi (`hostap.ko`, `hostap_cs.ko`)
- `lib80211` crypto modules
- Spitz sound / WM8750 modules
- PCMCIA ethernet module

USB gadget was first tested as an additional direct profile:

```text
zImage-2.6.32-direct-modular-usb-nand = 1380492 bytes
```

That was 86156 bytes over the Sharp kernel window because the script re-enabled
too much built-in storage/USB host support. A corrected split now fits:

```text
/Users/ivangirya/Downloads/cacko-c3100/built-modules/zImage-2.6.32-direct-modular-usb2-nand
```

Size:

```text
1238968 bytes
```

This keeps `SCSI`, `sd_mod`, `libata`, `pata_pcmcia`, HostAP, sound, `usbcore`,
and `g_ether` as modules. The direct USB update pack is:

```text
/Users/ivangirya/Downloads/cacko-c3100/sd-update-direct-2632-nand-usb2/
/Users/ivangirya/Downloads/cacko-c3100/codex-builds/sd-update-direct-2632-nand-usb2-20260509.tar.gz
```

Important USB conclusion: this is not a Mac-native CDC-ECM solution. The
PXA27x UDC driver explicitly marks the CDC Ether altsetting endpoints as
non-working because multiple interfaces are broken on PXA, and
`gadget_supports_altsettings()` returns false for PXA27x. Therefore:

- CDC ECM / NCM-style Mac-native USB Ethernet should be treated as a hardware
  dead end on this controller.
- `g_ether` may still be useful only as RNDIS/CDC Subset experimentation, mainly
  for Linux hosts or HoRNDIS-like macOS setups.
- The realistic Mac-native emergency USB path is `g_serial`/CDC ACM, not USB
  Ethernet.

The modular direct SD update pack is:

```text
/Users/ivangirya/Downloads/cacko-c3100/sd-update-direct-2632-nand-modular/
/Users/ivangirya/Downloads/cacko-c3100/codex-builds/sd-update-direct-2632-nand-modular-20260509.tar.gz
```

This pack now contains a top-level `modules-2.6.32.tgz`. After flashing
`zImage.bin`, `updater.sh` mounts the NAND rootfs and installs the tarball into:

```text
/lib/modules/2.6.32
```

`artifacts/` still keeps debug copies of the modules tarball, config, and
System.map. The minimal direct pack has the same updater function, but no
top-level modules tarball, so it simply skips this step.

## Next Work

1. Test `sd-update-direct-2632-nand-minimal` first with DBK recovery ready.
2. If minimal boots to shell, test `sd-update-direct-2632-nand-modular`.
3. If modular boots, verify that `/lib/modules/2.6.32` exists on NAND rootfs,
   then bring up PCMCIA/Wi-Fi/sound.
4. If modular boots, test `sd-update-direct-2632-nand-usb2` only as a Linux-host
   or RNDIS/Subset experiment; do not spend more time trying to force CDC ECM on
   PXA27x.
5. Add a separate direct profile with `g_serial` for a Mac-native emergency
   console.
5. If direct boot fails, debug true cold-init rather than kexec inherited state.
6. If it boots, move rootfs/install work from kexecboot test SD into a Cacko-like
   updater flow.
