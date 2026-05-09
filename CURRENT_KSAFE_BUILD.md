# Current KSAFE Build

Current image:

```text
/Users/ivangirya/Downloads/cacko-c3100/codex-builds/sd-2632-ksafe-debian-autowifi.img.gz
```

NAND/kexecboot status:

```text
Safe NAND path: install kexecboot into NAND, keep kernels/rootfs on SD/CF/microdrive.
Final target: direct Cacko-style NAND boot, no kexecboot.
Current blocker: present 2.6.32 zImages are larger than the standard Sharp
SL-Cxx00 updater kernel window (0x13c000 bytes).
Details: /Users/ivangirya/Downloads/cacko-c3100/NAND_BOOT_INSTALLER_STATUS.md
Direct plan: /Users/ivangirya/Downloads/cacko-c3100/DIRECT_NAND_BOOT_PLAN.md
Guarded direct pack generator: /Users/ivangirya/Downloads/cacko-c3100/make_sd_update_direct_2632_nand_pack.sh
```

First direct NAND candidate:

```text
/Users/ivangirya/Downloads/cacko-c3100/built-modules/zImage-2.6.32-direct-slim-nand
size: 1000028 bytes, fits 0x13c000
/Users/ivangirya/Downloads/cacko-c3100/sd-update-direct-2632-nand-minimal/
/Users/ivangirya/Downloads/cacko-c3100/codex-builds/sd-update-direct-2632-nand-minimal-20260509.tar.gz
```

This direct pack is not kexecboot-based. It flashes `zImage.bin` into the normal
Sharp/OpenEmbedded SL-C3100 kernel path. It is a minimal NAND-shell proof, not a
full hardware build yet.

First modular direct candidate:

```text
/Users/ivangirya/Downloads/cacko-c3100/built-modules/zImage-2.6.32-direct-modular-nand
size: 1232816 bytes, fits 0x13c000 with 61376 bytes margin
/Users/ivangirya/Downloads/cacko-c3100/sd-update-direct-2632-nand-modular/
/Users/ivangirya/Downloads/cacko-c3100/codex-builds/sd-update-direct-2632-nand-modular-20260509.tar.gz
```

This keeps PCMCIA, `pata_pcmcia`, HostAP Wi-Fi, `lib80211`, and Spitz/WM8750
sound as modules. The pack now has a top-level `modules-2.6.32.tgz`; its updater
mounts NAND rootfs after kernel flashing and installs the modules into
`/lib/modules/2.6.32`.

USB gadget direct candidate:

```text
/Users/ivangirya/Downloads/cacko-c3100/built-modules/zImage-2.6.32-direct-modular-usb2-nand
size: 1238968 bytes, fits 0x13c000
/Users/ivangirya/Downloads/cacko-c3100/sd-update-direct-2632-nand-usb2/
/Users/ivangirya/Downloads/cacko-c3100/codex-builds/sd-update-direct-2632-nand-usb2-20260509.tar.gz
```

This adds `usbcore` + `g_ether` as modules while keeping the kernel under the
Sharp direct-flash size limit.

USB status correction:

```text
PXA27x UDC cannot provide Mac-native CDC ECM reliably.
```

The source confirms that PXA27x has broken altsetting/multiple-interface
support, and CDC ECM depends on that path. Treat `g_ether` as Linux/RNDIS/CDC
Subset experimentation only. The realistic Mac-native USB fallback should be a
future `g_serial`/CDC ACM profile.

Cacko-style SD update pack:

```text
/Users/ivangirya/Downloads/cacko-c3100/sd-update-ksafe-nand/
/Users/ivangirya/Downloads/cacko-c3100/codex-builds/sd-update-ksafe-nand-20260509.tar.gz
```

Copy files from `sd-update-ksafe-nand/` to the root of an SD/CF card. Maintenance
Menu update starts a Cacko-like updater with Partition Manager support. If
Partition Manager is skipped, it installs kexecboot into NAND; after reboot, the
same card provides KSAFE 2.6.32 NAND-root test entries.

Image contents:

```text
raw size: 512 MiB
boot: ext2, 64 MiB
root: ext2, about 417 MiB usable
root free space after packaging: about 89 MiB
kernel: 2.6.32-headfix-0003-device-ksafe-mfp-fb
rootfs: Debian Squeeze armel + /opt/cacko QPe chroot
SSH: Dropbear on tcp/22 and tcp/2222
password: root / zaurus
fallback shell: nc 2323, telnet 2326
diagnostics: nc 2324
network update receiver: nc 2325
```

Write to SD on macOS:

```bash
diskutil unmountDisk force /dev/disk6
gzip -cd /Users/ivangirya/Downloads/cacko-c3100/codex-builds/sd-2632-ksafe-debian-autowifi.img.gz | sudo dd of=/dev/rdisk6 bs=4m status=progress
sync
diskutil eject /dev/disk6
```

After boot, try:

```bash
ping 192.168.4.191
ssh root@192.168.4.191
ssh -p 2222 root@192.168.4.191
nc -w 20 192.168.4.191 2324
telnet 192.168.4.191 2326
```

Useful commands on Zaurus after login:

```sh
cat /etc/ksafe-release
ksafe-status
ksafe-hw-audit
ksafe-cacko-prep
ksafe-qpe-run
ksafe-usbnet-start
```

No-SD-rewrite update path once this image is booted:

```bash
mkdir -p /tmp/zupd/mnt/boot
cp /path/to/new/zImage /tmp/zupd/mnt/boot/zImage-ksafe
HOST=192.168.4.191 /Users/ivangirya/Downloads/cacko-c3100/zaurus-net-update.sh /tmp/zupd
```

Ready-made remote-access update tarball:

```text
/Users/ivangirya/Downloads/cacko-c3100/codex-builds/update-ksafe-remote-access-20260509.tgz
```

Send it to a running KSAFE image:

```bash
cat /Users/ivangirya/Downloads/cacko-c3100/codex-builds/update-ksafe-remote-access-20260509.tgz | nc -w 10 192.168.4.191 2325
```

Hybrid NAND-root test entries included by the packaging script:

```text
KSAFE Cacko NAND shell
KSAFE Cacko NAND init
```

These load the KSAFE 2.6.32 kernel from SD but mount the existing Cacko NAND
root as `root=/dev/mtdblock2 rootfstype=jffs2 ro`.
