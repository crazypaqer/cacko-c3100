# Build Guide

Two GUI variants are supported:

- **Path A — Cacko 2.4 QPe (OABI binary in chroot):** original Sharp/Cacko launcher with all apps, runs inside a chroot due to OABI ABI requirement
- **Path B — Opie 1.2.5 (EABI native, no chroot):** fully rebuilt against modern toolchain, runs directly on Squeeze armel rootfs. Currently incomplete on hardware (touch via tslib doesn't recognize ADS7846 event format, suspend timer blanks screen, fbcon cursor leaks)

## Sources (in `sources/`)

| Tarball | Size | What |
|---|---:|---|
| `linux-2.6.32-cacko-c3100.tar.xz` | 27 MB | Linux 2.6.32 kernel tree, our patches applied (KSAFE-MFP, GPIO115/21 PM-fix, udc_command system_state gate, machine-id trust, etc.) |
| `qt-embedded-2.3.10-free.tar.gz` | 18 MB | Trolltech Qt/Embedded 2.3.10 free upstream tarball |
| `opie-1.2.5-cacko-c3100.tar.xz` | 45 MB | Opie 1.2.5 source tree (config + scripts kept; build artifacts stripped) |
| `cacko-1.23-kernel-2.4.20.tar.gz` | 40 MB | Cacko 1.23 ROM source — for Path A |
| `arm-cacko-linux-gnu-toolchain.tar.bz2` | 24 MB | Sharp/Cacko OABI cross toolchain (gcc 2.95.3 era) — only Path A |
| `cross-2.95.3.tar.bz2` | 36 MB | Same toolchain alt source |
| `linux-2.6.21.tar.bz2` | 44 MB | Reference upstream — Sharp Borzoi compatibility baseline |
| `wpa_supplicant-0.5.6.tar.gz` | 0.7 MB | Old WPA supplicant for hostap_cs |

## Build environment

### Host (Mac, M-series ok)

- macOS, ssh client, `dd` for SD flashing
- Parallels Desktop with Debian 12.6 ARM64 VM (cross-compile environment)

### Cross-compile VM (Debian 12.6 ARM64)

User: `parallels`, password: `123wert`. SSH: `ssh parallels@10.211.55.4`.

Required packages:
```bash
sudo apt-get install -y gcc-arm-linux-gnueabi qemu-user-static binfmt-support
```

Shared mount: Mac `~/Downloads/cacko-c3100/` ↔ VM `/media/psf/zaurus/` via Parallels Shared Folders.

### Squeeze armel chroot (for Path B Opie build)

The Opie 1.2.5 sources need gcc-4.4 (Squeeze era). Set up via:

```bash
# Get configured chroot tarball from sources/
sudo mkdir -p /home/parallels/squeeze-armel
sudo tar xzf /media/psf/zaurus/debian-armel-squeeze-borzoi-configured.tar.gz \
     -C /home/parallels/squeeze-armel
sudo cp /usr/bin/qemu-arm-static /home/parallels/squeeze-armel/usr/bin/

# Bind mounts for build
for d in proc sys dev dev/pts; do
    sudo mount --bind /$d /home/parallels/squeeze-armel/$d
done

# Bind sources into chroot
sudo mkdir -p /home/parallels/squeeze-armel/opt/opie-build
sudo mount --bind /media/psf/zaurus/opie-build /home/parallels/squeeze-armel/opt/opie-build

# Install gcc-4.4 in chroot (sources point to archive.debian.org)
sudo chroot /home/parallels/squeeze-armel /bin/bash -c \
    "apt-get install -y --force-yes build-essential gcc g++ make"
```

## Path A — Cacko OABI QPe (chroot)

1. Extract Cacko ROM:
   ```bash
   tar xzf sources/cacko-1.23-kernel-2.4.20.tar.gz -C /tmp/cacko-rom
   ```

2. Set up OABI chroot on Zaurus rootfs at `/opt/cacko/cacko-qpe-chroot/`:
   - Copy Cacko ROM `/usr/QtPalmtop.rom/` to `/opt/cacko/cacko-qpe-chroot/usr/QtPalmtop.rom/`
   - Copy Cacko `/home/QtPalmtop/qpe.sh` to `/opt/cacko/cacko-qpe-chroot/home/QtPalmtop/qpe.sh`
   - Apply icon fixes from `cacko-fixes/` (lcfont substitution, pics144 from cramfs)

3. Bind mount runtime fs into chroot before launch:
   ```bash
   for d in /dev /proc /sys /tmp; do
       mount --bind $d /opt/cacko/cacko-qpe-chroot$d
   done
   chroot /opt/cacko/cacko-qpe-chroot /bin/sh /home/QtPalmtop/qpe.sh
   ```

   Requires `chvt`, `qectrl`, `chkhinge` etc. as stubs in the chroot if missing
   (otherwise qpe.sh fails on missing binaries).

## Path B — Opie 1.2.5 native EABI (no chroot)

1. Extract Opie source in chroot:
   ```bash
   sudo chroot /home/parallels/squeeze-armel /bin/bash
   cd /opt/opie-build
   tar xzf /opt/opie-build/qt-embedded-2.3.10-free.tar.gz
   ```

2. Build Qt/Embedded 2.3.10:
   ```bash
   cd qt-embedded-2.3.10-free
   ./configure -release -shared -qconfig small -qt-zlib -qt-libpng \
                -no-xft -no-imgio-mng -system-jpeg -no-feature-fileio \
                -platform qws/linux-generic-g++ -depths 16
   make
   # Result: lib/libqte.so.2.3.10
   ```

3. Build Opie 1.2.5:
   ```bash
   export OPIEDIR=/opt/opie-build/opie
   export QTDIR=/opt/opie-build/qte-opie
   export QPEDIR=$OPIEDIR
   export QMAKESPEC=$OPIEDIR/mkspecs/qws/linux-generic-g++
   export PATH=$OPIEDIR/qmake:$QTDIR/bin:$PATH
   cd $OPIEDIR
   # .config already there with CONFIG_LAUNCHER=y
   make qmake     # generate Makefiles for all subprojects
   make           # build everything
   make install   # install to apps/, pics/, bin/, lib/
   ```

   **Known build issues:**
   - gcc-4.4 vs Opie 1.2.5: many `warning-as-error` in deprecated APIs.
     Workaround: edit subproject `.pro` files removing `-Werror` from QMAKE_CFLAGS_WARN_ON
   - Opie's `make` not parallel-safe — use `-j1`
   - Some plugins need extra deps (pcsc-lite, libdbus-qt2)

4. Stage for deployment:
   ```bash
   cp -a $OPIEDIR/{bin,lib,apps,pics,plugins,etc,sounds,help,i18n,share,sharp,qpe.sh} \
         /opt/opie-stage/opt/QtPalmtop/
   tar czf opie-stage.tar.gz -C /opt/opie-stage .
   ```

5. Deploy on Zaurus:
   ```bash
   scp opie-stage.tar.gz root@192.168.4.191:/tmp/
   ssh root@192.168.4.191 "cd / && tar xzf /tmp/opie-stage.tar.gz"
   ssh root@192.168.4.191 "/opt/QtPalmtop/qpe.sh"
   ```

## Linux kernel build

1. Extract:
   ```bash
   ssh parallels@10.211.55.4
   cd ~
   tar xJf /media/psf/zaurus/sources/linux-2.6.32-cacko-c3100.tar.xz
   cd linux-2.6.32
   ```

2. Build:
   ```bash
   make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- \
        KCFLAGS='-fgnu89-inline -fno-pic -fno-pie -fno-PIE' \
        -j4 zImage modules
   ```

3. Install modules (for SD image):
   ```bash
   rm -rf /tmp/modules-stage && mkdir -p /tmp/modules-stage
   make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- \
        INSTALL_MOD_PATH=/tmp/modules-stage modules_install
   cd /tmp/modules-stage
   tar czf /tmp/modules-2632-cacko.tar.gz lib
   ```

4. Final zImage at `arch/arm/boot/zImage`.

## SD image creation

`make-sd-full.sh` (was at `/tmp/make-sd-full.sh` on VM) builds a complete bootable SD image:

- Base: `current-sd-2632-single-short.img.gz` (kexecboot 0.6 ext2 SD)
- Adds: zImage + modules tarball + Cacko Debian Squeeze rootfs + dropbear armel + autowifi.sh + Cacko chroot tarball
- Output: `~313 MB` SD image

Flash to SD card:

```bash
diskutil unmountDisk force /dev/disk6
gzip -cd /Users/ivangirya/Downloads/cacko-c3100/claude-builds/sd-2632-cacko-pmgpio.img.gz \
   | sudo dd of=/dev/rdisk6 bs=4m status=progress
sync
diskutil eject /dev/disk6
```

## Boot / runtime

After flash + boot:

- WiFi auto-associates with `Home_guest` SSID
- Zaurus IP: `192.168.4.191`
- SSH access:
  ```bash
  ssh -o "KexAlgorithms +diffie-hellman-group1-sha1,diffie-hellman-group14-sha1" \
      -o "HostKeyAlgorithms +ssh-rsa" \
      -o "PubkeyAcceptedAlgorithms +ssh-rsa" \
      -i ~/.ssh/id_rsa_zaurus root@192.168.4.191
  ```
- USB Mass Storage device mode active by default (`/etc/rc.local`):
  Mac sees Zaurus as `/Volumes/NO NAME` (FAT32 from `/dev/sda3`)
- Switch USB modes via `usbmode {device|host|status}`

## Known limitations

- USB Networking via PXA27x (CDC ECM/NCM/Subset/SAFE) is **architecturally
  blocked** — silicon supports only one active interface at a time (UDCCR_AIN).
  Mainline driver correctly disables altsettings on PXA27x.

- Opie 1.2.5 GUI on hardware: renders to fb0, but
  - Touch (`/dev/input/event1` ADS7846) not delivered to Qt/E (tslib `input` raw
    module fails to recognize event format)
  - Auto-suspend blanks screen (Opie's apm.conf keys not honored — likely needs
    code patch)
  - fbcon cursor still blinks at upper-left (kernel-level — fix requires
    `CONFIG_FRAMEBUFFER_CONSOLE=n` rebuild)
