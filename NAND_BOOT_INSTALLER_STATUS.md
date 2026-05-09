# NAND boot and installer status

Date: 2026-05-09

## Short answer

There are two different NAND-related jobs, and they must stay separate:

1. Install kexecboot into NAND.
2. Boot our 2.6.32 firmware directly from NAND.

The first one is the safe/recommended path today. The second one is the correct
final/product direction, but it is not ready yet.

## What is safe today

The known-safe NAND installer is the existing kexecboot installer:

```text
/Users/ivangirya/Downloads/cacko-c3100/sd-update-kexecboot/
```

It writes kexecboot into the Sharp kernel slot (`mtd1`). After that, kernels and
root filesystems are selected from SD/CF/microdrive by `boot.cfg`, so kernel
testing no longer requires rewriting NAND.

A Cacko-style combined SD update pack has also been prepared:

```text
/Users/ivangirya/Downloads/cacko-c3100/sd-update-ksafe-nand/
/Users/ivangirya/Downloads/cacko-c3100/codex-builds/sd-update-ksafe-nand-20260509.tar.gz
```

Copy its files to the root of an SD/CF card. The Maintenance Menu update step
starts a Cacko-like updater with a Partition Manager prompt. It can view,
resize, or erase the Sharp NAND root/home split. If Partition Manager is skipped,
the updater installs kexecboot into NAND; the same card already contains the
KSAFE 2.6.32 kernels and `boot.cfg` entries for booting the existing Cacko NAND
rootfs.

The installer is built from open meta-handheld `zaurus-updater` 2017.05 source
and encoded back into Sharp `updater.sh` format with `encdec-updater`. A readable
copy is included as:

```text
/Users/ivangirya/Downloads/cacko-c3100/sd-update-ksafe-nand/updater.sh.decoded
```

This is the current recommended installation model:

```text
NAND mtd1: kexecboot
SD/CF: zImage + boot.cfg
SD/CF/microdrive/NAND mtd2: selected rootfs
```

## What is not safe yet

Directly replacing the Sharp NAND kernel with our `zImage-2.6.32` is not ready.

Reasons:

1. The normal SL-Cxx00 updater kernel window is `0x13c000` bytes. Current 2.6.32
   zImages are 1.69-1.82 MB, so they do not fit the standard Cacko/Sharp kernel
   slot.
2. Sharp `mtd1` is not just a loose filesystem path. Kernel flashing goes
   through the SMF/update logical layout at offset `0xe0000`. We should not
   overwrite beyond the known kernel window until the SMF layout is audited.
3. The current proven 2.6.32 kernel is a kexec-safe build. It intentionally avoids
   reprogramming live MFP/LCD/external-bus pins because kexecboot leaves the
   device already running. A cold NAND boot may need a separate full-init path.
4. The current Debian + Cacko development rootfs is much larger than NAND `mtd2`.
   It belongs on SD/CF/microdrive for now.

This direct path now has a guarded generator:

```text
/Users/ivangirya/Downloads/cacko-c3100/make_sd_update_direct_2632_nand_pack.sh
```

It creates a direct Cacko-style pack only if the selected kernel fits. With the
current full kernel it intentionally stops:

```text
Size:   1811684 bytes
Limit:  1294336 bytes
```

The direct boot notes are in:

```text
/Users/ivangirya/Downloads/cacko-c3100/DIRECT_NAND_BOOT_PLAN.md
```

Two direct NAND candidates have now been built:

```text
/Users/ivangirya/Downloads/cacko-c3100/built-modules/zImage-2.6.32-direct-slim-nand
/Users/ivangirya/Downloads/cacko-c3100/built-modules/zImage-2.6.32-direct-modular-nand
```

Sizes:

```text
minimal: 1000028 bytes
modular: 1232816 bytes
limit:   1294336 bytes
```

Direct update packs:

```text
/Users/ivangirya/Downloads/cacko-c3100/sd-update-direct-2632-nand-minimal/
/Users/ivangirya/Downloads/cacko-c3100/codex-builds/sd-update-direct-2632-nand-minimal-20260509.tar.gz

/Users/ivangirya/Downloads/cacko-c3100/sd-update-direct-2632-nand-modular/
/Users/ivangirya/Downloads/cacko-c3100/codex-builds/sd-update-direct-2632-nand-modular-20260509.tar.gz
```

These packs have no kexecboot and no `boot.cfg`. Each contains only
`zImage.bin`, which the Sharp/OpenEmbedded updater flashes through the normal
SL-C3100 kernel path.

The modular build includes PCMCIA, `pata_pcmcia`, HostAP Wi-Fi, `lib80211`, and
Spitz/WM8750 sound as modules. The modular direct pack now includes
`modules-2.6.32.tgz` at the top level; after flashing the kernel, `updater.sh`
mounts the NAND rootfs and installs it into `/lib/modules/2.6.32`. `artifacts/`
keeps a debug copy.

USB gadget first failed as a direct profile because the config accidentally made
too much storage/USB-host support built in:

```text
zImage-2.6.32-direct-modular-usb-nand: 1380492 bytes
```

A corrected USB-gadget modular direct build now fits:

```text
/Users/ivangirya/Downloads/cacko-c3100/built-modules/zImage-2.6.32-direct-modular-usb2-nand
size: 1238968 bytes

/Users/ivangirya/Downloads/cacko-c3100/sd-update-direct-2632-nand-usb2/
/Users/ivangirya/Downloads/cacko-c3100/codex-builds/sd-update-direct-2632-nand-usb2-20260509.tar.gz
```

It includes `g_ether.ko` and `usbcore.ko` in `modules-2.6.32.tgz`, installed by
the updater into NAND rootfs.

This does not mean Mac-native CDC-ECM is expected to work. Source inspection of
the 2.6.32 PXA27x UDC driver confirms the hardware/driver limitation:

```text
drivers/usb/gadget/pxa27x_udc.c:
  CDC Ether endpoints are tagged as non-working because multiple interfaces are
  broken on PXA.

drivers/usb/gadget/gadget_chips.h:
  gadget_supports_altsettings() returns false for PXA27x.

drivers/usb/gadget/u_ether.h:
  can_support_ecm() returns false when altsettings are unsupported.
```

So USB Ethernet for macOS is no longer a primary target. Keep Wi-Fi/SSH as the
main remote-access path, use `g_serial` as the likely Mac-native emergency USB
path, and treat `g_ether` as Linux/RNDIS/CDC-Subset experimentation only.

## New safe test mode

The SD packaging script now adds two hybrid entries:

```text
KSAFE Cacko NAND shell
KSAFE Cacko NAND init
```

These do not write NAND. They load the KSAFE 2.6.32 kernel from SD, then mount
the existing Cacko NAND rootfs:

```text
root=/dev/mtdblock2 rootfstype=jffs2 ro
```

Use these entries to test how much of the original Cacko NAND root can boot
under 2.6.32 before we consider any real NAND installer work.

The file-copy installer pack contains the same NAND-root tests plus a NOFB
fallback and a 2.4.20 shell fallback:

```text
KSAFE 2.6.32 + Cacko NAND shell
KSAFE 2.6.32 + Cacko NAND init
KSAFE 2.6.32 NOFB + Cacko NAND shell
Sharp/Cacko 2.4.20 NAND shell fallback
```

## Practical next steps

1. Keep kexecboot as the NAND-resident boot manager.
2. Use Partition Manager only deliberately. Resize exits and needs a reboot,
   then run the updater again to install kexecboot.
3. Test `KSAFE Cacko NAND shell` first. Expected result: shell from Cacko root.
4. Test `KSAFE Cacko NAND init` second. Expected result: likely init/devfs/Qtopia
   failures, but useful logs.
5. Test the minimal direct pack first only when DBK recovery is ready. It flashes
   the kernel slot directly.
6. If minimal reaches shell, test the modular direct pack.
7. If modular reaches shell, verify `/lib/modules/2.6.32`, then bring up
   PCMCIA, Wi-Fi, and sound.
8. If modular is stable, test `sd-update-direct-2632-nand-usb2` only for
   Linux-host/RNDIS/Subset behavior, not for Mac-native CDC ECM.
9. Build a `g_serial` direct profile for Mac-native USB emergency console.
10. After networking is reliable, move to suspend/resume and GUI work.
11. Do not flash our current oversized full 2.6.32 into `mtd1`.
