# cacko-c3100

Linux 2.6.32 + Cacko Debian Squeeze portage on Sharp Zaurus SL-C3100 (PXA270/Borzoi).

## Status (2026-05-09)

**Working on hardware:**
- Kernel 2.6.32 boots via kexecboot (KSAFE-MFP + trust-bootloader-machine-id Makefile patch)
- Cacko Debian Squeeze rootfs on SD card (mmcblk0p2)
- WiFi auto-association (Home_guest, hostap_cs)
- dropbear SSH (RSA host keys, root password + Mac id_rsa key auth)
- AC detect + charge LED (PM-GPIO fix: GPIO115/21 in KSAFE-MFP table)
- Battery charging visible in `/proc/apm`
- `shutdown -h` clean halt
- USB Mass Storage device mode (`g_file_storage file=/dev/sda`) — Mac auto-mounts internal microdrive `sda3` (FAT32) as `/Volumes/NO NAME`
- Console keymap loadkeys borzoi.map (forward slash, question mark working)
- USB partition type byte patched 0x83 → 0x0C for Mac auto-mount

**Partial / blocked:**
- USB networking — **CDC ECM/NCM are blocked by PXA27x UDC altsetting/multi-interface limits** (`UDCCR_AIN`, mainline disables altsettings for PXA27x). CDC Subset/RNDIS/EEM are separate experiments, not proven Mac-native. Current tracked test work:
  - `RNDIS_TEST_BUILD_2026-05-09.md`
  - `build_2632_rndis_variants_in_vm.sh`
  - `package_2632_rndis_test_in_vm.sh`
  - `make_sd_update_direct_2632_nand_pack.sh`
- Direct NAND installer path exists as a guarded Cacko-style Maintenance Menu updater. It refuses oversized kernels, installs `zImage.bin`, and can also install `/lib/modules/2.6.32` plus helper init scripts into NAND rootfs. Current RNDIS pack is documented in `RNDIS_TEST_BUILD_2026-05-09.md`.
- Opie 1.2.5 GUI launcher — qpe binary renders to fb0, FirstUse wizard appears, but:
  - Touch input (ADS7846) not delivered to QPe — tslib's `input` raw module doesn't recognize event format
  - Auto-suspend timer blanks screen (Opie apm.conf keys not honored)
  - fbcon cursor blinks at top — needs `CONFIG_FRAMEBUFFER_CONSOLE=n` kernel rebuild

## Layout

| Dir | Purpose |
|---|---|
| `*.md` | Documentation, memory, audits, plans (38 files) |
| `*.sh` | Build scripts, packagers, test harnesses (65 files) |
| `patches/` | Kernel + rootfs patches |
| `kernel-configs/` | .config snapshots for various builds |
| `cacko-fixes/`, `cacko-surgery/` | Cacko ROM patches and tooling |
| `qpe-shim/` | LD_PRELOAD shim for QPe fb mode-set (legacy) |
| `references/` | External reference docs |
| `usbmode` | Switch USB port between DEVICE / HOST mode |
| `.claude/` | Per-project Claude Code memory snapshots |

## Excluded from git

Build artifacts (excluded via `.gitignore`):
- `claude-builds/`, `codex-builds/` (~17 GB SD images)
- `opie-build/`, `qemu-build/`, `qemu-logs/` (build trees)
- `built-modules/`, `firmware-hw-test/`, `sources/` (caches)
- `*.img`, `*.img.gz`, `*.tar.gz`, `*.ko`, `*.so`

## Key memories

See `MEMORY.md` (root) — comprehensive project history.

Specific stages:
- `2632-mfp-config-kexec-regression.md` — root cause of original 2.6.32 boot hang
- `2632-ksafe-mfp-cacko-boot-working.md` — first successful Cacko boot
- `2632-cacko-hw-working-state-2026-05-09.md` — full HW state
- `2632-pmgpio-ac-charge-fix.md` — AC LED + charge detect fix
- `research-gpio-apm-usb-diff.md` — Cacko 2.4 ↔ 2.6.32 ↔ 3.11 GPIO/APM/USB analysis
- `sd-flash-instructions-format.md` — SD flashing command format

## Build environment

- Mac (M2 Max, macOS 26.2): host, ssh client, image flashing via `dd of=/dev/rdisk6`
- Parallels Debian 12.6 ARM64 VM (10.211.55.4): cross-compile environment
  - Kernel: `~/linux-2.6.32/`, build via `arm-linux-gnueabi-gcc-12` with `KCFLAGS='-fgnu89-inline -fno-pic -fno-pie -fno-PIE'`
  - Squeeze-armel chroot at `/home/parallels/squeeze-armel/` for Opie 1.2.5 build via qemu-arm-static + gcc-4.4
- Zaurus SL-C3100 (PXA270 Borzoi): target hardware, accessed via WiFi (192.168.4.191) + USB (Mac sees as Mass Storage)

## Hardware notes

- PXA270 + Sharp Borzoi (SL-C3100)
- 4 GB Hitachi microdrive at `/dev/sda` (FAT32 main partition)
- 2 GB SD card slot — used for boot (`mmcblk0`)
- 480x640 LCD via PXA framebuffer (rotated 270°)
- ADS7846 touchscreen
- PXA27x USB UDC (P2 transceiver, switchable HOST/DEVICE)
- Hostap_cs WiFi (Prism2.5 PCMCIA)
- Two SCOOP companion chips for I/O expansion
