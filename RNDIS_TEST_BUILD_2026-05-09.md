# RNDIS test build, 2026-05-09

Goal: prepare a PXA27x/RNDIS candidate that does not require typing commands on
the Zaurus keyboard. The kernel starts `/sbin/rndis-init`, which loads
`usbcore.ko` and `g_ether.ko use_eem=0`, raises `usb0`, and starts sshd when the
rootfs provides it.

## Build inputs

- Kernel tree: `/home/parallels/linux-2.6.32-codex`
- Base config: `built-modules/config-2.6.32-direct-modular-usb2-nand`
- Build script: `build_2632_rndis_variants_in_vm.sh`
- Pack script: `package_2632_rndis_test_in_vm.sh`

The RNDIS config explicitly has:

```text
CONFIG_USB_ETH=m
CONFIG_USB_ETH_RNDIS=y
# CONFIG_USB_ETH_EEM is not set
```

## Outputs

SD smoke-test image:

```text
codex-builds/sd-2.6.32-rndis-rndis-test.img.gz
```

Direct NAND updater pack:

```text
codex-builds/sd-update-direct-2.6.32-rndis-rndis-nand-20260509.tar.gz
```

Raw build artifacts:

```text
built-modules/zImage-2.6.32-rndis-sdtest
built-modules/zImage-2.6.32-rndis-nand
built-modules/modules-2.6.32-rndis.tar.gz
built-modules/config-2.6.32-rndis-sdtest
built-modules/config-2.6.32-rndis-nand
```

Kernel sizes:

```text
2.6.32-rndis-sdtest: 1258012 bytes
2.6.32-rndis-nand:   1258000 bytes
Sharp window:        1294336 bytes
```

Both fit the conservative Sharp SL-Cxx00 SMF kernel window.

## Expected network

Zaurus side:

```text
usb0 = 192.168.7.2/24
```

Host side:

```text
RNDIS / USB Ethernet = 192.168.7.1/24
ssh root@192.168.7.2
password: zaurus
```

Important: macOS normally does not provide a native RNDIS network driver. For a
real RNDIS test, attach the USB device to a Linux/Windows host or to the Debian
VM in Parallels. On macOS, the device may appear in USB inventory without a new
network interface.

## Verification already done

- `gzip -t` passed for the SD image and NAND updater tarball.
- SD image partition table is DOS/MBR:
  - p1 ext2 boot, 32 MiB, bootable
  - p2 ext2 rootfs, remainder of 512 MiB image
- Boot partition contains `zImage-rndis`, `/boot.cfg`, and `/boot/boot.cfg`.
- Rootfs contains `/sbin/rndis-init`, `usbcore.ko`, and `g_ether.ko`.
- NAND updater tarball contains `updater.sh`, `updater.sh.decoded`, `zImage.bin`,
  `modules-2.6.32.tgz`, and debug artifacts.

## Write commands

SD smoke test:

```sh
diskutil list external
diskutil unmountDisk force /dev/disk6
gzip -cd /Users/ivangirya/Downloads/cacko-c3100/codex-builds/sd-2.6.32-rndis-rndis-test.img.gz | sudo dd of=/dev/rdisk6 bs=4m status=progress
sync
diskutil eject /dev/disk6
```

NAND updater pack:

```sh
mkdir -p /Volumes/BOOT
tar xzf /Users/ivangirya/Downloads/cacko-c3100/codex-builds/sd-update-direct-2.6.32-rndis-rndis-nand-20260509.tar.gz -C /Volumes/BOOT
```

Then copy the contents of the extracted
`sd-update-direct-2.6.32-rndis-rndis-nand/` directory to the root of the updater
SD card for the Sharp Maintenance Menu update.
