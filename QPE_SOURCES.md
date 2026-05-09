# QPe / QtPalmtop Sources — Sharp Zaurus SL-C3100 (Cacko 1.23)

**Generated:** 2026-05-05  
**Device:** Sharp Zaurus SL-C3100 ("Borzoi"), PXA270, 128MB NAND, 4GB microdrive HDD  
**ROM:** Cacko 1.23 "Nastya" (built 2005-10-31, `1029311005`)

---

## 1. Architecture Overview — Why `/opt/QtPalmtop` Is Not in the NAND Backup

The Cacko QPe environment on the SL-C3100 is split across **two storage layers**:

### Layer 1 — NAND Flash (squashfs, read-only)
Mounted at: `/usr/QtPalmtop.rom/`

Contains the actual executable binaries and shared libraries:
- `bin/qpe` — main Qtopia/QPe server process
- `bin/quickexec` — application launcher
- `bin/survive` — watchdog/restart daemon
- `lib/libqpe.so.1.5.0` — Qt Palmtop Environment library
- `lib/libqte.so.2.3.2` — Qt/Embedded library
- `plugins/` — all plugin `.so` files (applets, codecs, decorations, input methods)
- `bin/kino2`, `bin/opera`, `bin/netfront3`, `bin/qkonsole`, etc.
- Font files (`.qpf`), themes, and ROM-embedded resources

This squashfs v2.1 image (27MB, 3885 inodes) is embedded inside `initrd.bin` at byte offset **3,869,236** and is flashed to NAND during ROM install. The NAND backup `SYSTC310-CACKO-FRESH.DBK` also contains this squashfs at offset **11,558,804**.

### Layer 2 — Internal Microdrive HDD (`/home/QtPalmtop/`)
Symlinked as: `/opt/QtPalmtop → /home/QtPalmtop`

Contains:
- `bin/` — mostly **symlinks** to `/usr/QtPalmtop.rom/bin/` (+ a few real binaries below)
- `lib/` — mostly **symlinks** to `/usr/QtPalmtop.rom/lib/` (+ some real `.qpf` fonts)
- `plugins/` — **symlinks** to `/usr/QtPalmtop.rom/plugins/`
- `apps/` — **real** `.desktop` launcher files for all applications
- `etc/` — **real** config: `keycode.tbl`, `qimpen/*.qpt` (handwriting), `mplayer/codecs.conf`
- `qpe.sh` — **real** startup script (sets `QWS_DISPLAY`, `QTDIR`, `QPEDIR`, `LD_LIBRARY_PATH`)

Real binaries that live on the HDD (not NAND): `neocal`, `netsetup`, `wlanmon`, `voicerec`, `presenter`, `photostorage`, `movieplayer`, `musicplayer`, `sysinfo`, `keyhelperconf`, `khctl`, `chkhinge`, `qkbungrab`, `qectrl`, `qeserver`, `rebootconfirm`, `preloadchange`, `sdisp`, `zaureceive`, `zmigration`, `setdevperm`

### Key Startup Script (from `.home_default.tar.gz`)
```bash
#!/bin/sh
export QWS_DISPLAY="Transformed:Rot270:Vga:0"
export QTDIR=/home/QtPalmtop
export QPEDIR=/home/QtPalmtop
export LD_LIBRARY_PATH=$QTDIR/lib
export HOME=/home/zaurus
cd /home/QtPalmtop
exec survive -l 6 ./qpe.sh
```

---

## 2. What We Already Have Locally

All files are in `~/Downloads/cacko-c3100/`.

### 2a. `SYSTC310-CACKO-FRESH.DBK` (132MB) ✅
Complete NAND backup of a running Cacko 1.23 device (`[I]JFFS2TOP:` header format).  
Contains the squashfs at offset **11,558,804 (0xB06B94)**.  
This IS the complete NAND with everything needed — squashfs Layer 1, rootfs, home defaults.

```bash
# Verify squashfs presence:
dd if=SYSTC310-CACKO-FRESH.DBK bs=1 skip=11558804 count=4 | xxd
# Expected: 68 73 71 73  ("hsqs" = squashfs LE magic)

# Extract squashfs blob from DBK (29MB):
dd if=SYSTC310-CACKO-FRESH.DBK bs=1 skip=11558804 of=QtPalmtop-rom.sqfs
```

### 2b. `SL-C3100-Qtopia-1.23-1029311005.zip` (33MB) ✅
Cacko 1.23 ROM installer. Contains:
- `initrd.bin` — SHARP! format NAND image with squashfs at offset **3,869,236**
- `tools.tar` — build tools: `zImage.bin`, `eraseall`, `fsro_resize`, `dialog`
- `updater.sh` — flashing script

```bash
# Extract squashfs from initrd.bin:
unzip SL-C3100-Qtopia-1.23-1029311005.zip initrd.bin
dd if=initrd.bin bs=1 skip=3869236 of=QtPalmtop-rom.sqfs
file QtPalmtop-rom.sqfs
# Output: Squashfs filesystem, little endian, version 2.1, 27165756 bytes,
#         3885 inodes, blocksize: 65536 bytes, created: Mon Oct 31 07:40:13 2005
```

### 2c. `cacko-oabi-rootfs/root/.home_default.tar.gz` (364KB → 3.5MB extracted) ✅
**This is the complete Layer 2 factory default**, baked into NAND and extracted to `/home/` on first boot. Contains 4,336 files including all symlinks, `.desktop` files, handwriting templates, and config.

```bash
# List contents:
tar tzf cacko-oabi-rootfs/root/.home_default.tar.gz | head -50

# Extract to restore /home/QtPalmtop symlink layer:
cd /path/to/target
tar xzf /path/to/.home_default.tar.gz

# This recreates:
#   home/QtPalmtop/qpe.sh
#   home/QtPalmtop/bin/ (symlinks → /usr/QtPalmtop.rom/bin/)
#   home/QtPalmtop/lib/ (symlinks → /usr/QtPalmtop.rom/lib/)
#   home/QtPalmtop/plugins/ (symlinks → /usr/QtPalmtop.rom/plugins/)
#   home/QtPalmtop/apps/ (real .desktop files)
#   home/QtPalmtop/etc/ (keycode.tbl, qimpen/*, mplayer/codecs.conf)
```

**To fully restore `/opt/QtPalmtop` on a wiped microdrive:**
1. Extract `.home_default.tar.gz` → provides the complete symlink + config layer
2. The NAND squashfs (Layer 1) is already in flash — it mounts at `/usr/QtPalmtop.rom/` on boot
3. Create the symlink: `ln -s /home/QtPalmtop /opt/QtPalmtop`

---

## 3. Squashfs Extraction — Getting the Actual Binaries

The squashfs v2.1 contains the actual QPe binaries. Modern `unsquashfs` (v4.5) **cannot extract v2.1** due to a fragment table format change (8-byte entries in v2 vs 16-byte in v4+).

### Option A: Compile squashfs-tools 2.x from source (recommended)
```bash
# On a Debian/Ubuntu host:
wget https://kernel.org/pub/linux/kernel/people/gregkh/uml/squashfs/squashfs2.2r2.tar.gz
tar xzf squashfs2.2r2.tar.gz
cd squashfs2.2r2/squashfs-tools
make
./unsquashfs QtPalmtop-rom.sqfs
# Result: squashfs-root/ = /usr/QtPalmtop.rom/ tree
```

### Option B: Use squashfuse with v2 support
```bash
# Some distributions have squashfuse with legacy support:
apt-get install squashfuse
squashfuse QtPalmtop-rom.sqfs /mnt/sqfs
# (squashfuse handles v2.1 in some builds)
```

### Option C: Mount inside a Zaurus or QEMU ARM environment
The squashfs mounts natively on the device itself or in a Zaurus-era ARM QEMU VM with an older kernel (2.6.14-2.6.16) that includes squashfs 2.x support.

### Option D: Python manual extractor (squashfs v2.1)
A custom Python script can parse v2.1 squashfs using raw zlib decompression on data blocks, bypassing the fragment table. This requires implementing the v2 inode format directly. (To be developed if options A–C are unavailable.)

---

## 4. Online Sources — Cacko Package Feed Mirrors

The Cacko feed contains **add-on IPK packages**, not the core QPe runtime (which is ROM-only). These are for restoring additional applications on top of a working Cacko system.

> **Note:** As of 2026, the sandbox network allowlist blocks direct `web_fetch` to these hosts. Packages must be downloaded from the user's own browser.

### Feed Mirror URLs

| Mirror | Feed Base URL | Status |
|--------|--------------|--------|
| zaurus.org.uk (original) | `http://www.zaurus.org.uk/download/cacko/feed/` | Possibly offline |
| Atari-source.org mirror | `https://storage.atari-source.org/atari/mirrors/zaurus/www.zaurus.org.uk/download/cacko/feed/` | Live (2026) |
| Katastrophos.net mirror | `https://www.katastrophos.net/zaurus/mirrors/cacko/feed/` | **Live (confirmed 2026)** |
| NGSoft-fr.com mirror | `http://www.ngsoft-fr.com/zaurus/Cacko/feed/` | Unknown |
| Original Cacko feed | `http://cacko.biz/cacko/feed/` | Offline |

### Known QPe-Related Package Filenames (Cacko feed)
```
qpe-terminal_1.5.0-2_arm.ipk
qpe-terminal-ja_1.5.0-3_arm.ipk
qpe-embeddedkonsole_1.5.0-8bp_arm.ipk
qpe-libqtopia_1.6.0-13_arm.ipk
```

### Confirmed Download URL Pattern (katastrophos.net)
```
https://www.katastrophos.net/zaurus/mirrors/cacko/feed/FreeMonoFont-large_20031008-1_all.ipk
https://www.katastrophos.net/zaurus/mirrors/cacko/feed/[package_name]_[version]_[arch].ipk
```

### Download the Packages Index
```bash
# Get full package listing:
wget https://www.katastrophos.net/zaurus/mirrors/cacko/feed/Packages
# OR:
wget https://storage.atari-source.org/atari/mirrors/zaurus/www.zaurus.org.uk/download/cacko/feed/Packages
```

### Install via ipkg (on device)
```bash
# Add feed to /etc/ipkg.conf on the Zaurus:
echo "src cacko-mirror https://www.katastrophos.net/zaurus/mirrors/cacko/feed" >> /etc/ipkg.conf

# Update package lists:
ipkg update

# Install packages (examples):
ipkg install qpe-terminal
ipkg install qpe-embeddedkonsole
```

---

## 5. Full ROM Downloads (Cacko 1.23 for SL-C3100)

### Cacko 1.23 Full ROM (already in this folder)
- `SL-C3100-Qtopia-1.23-1029311005.zip` — Full version (already have)
- `SL-C3100-Qtopia-1.23-lite-1539311005.zip` — Lite version (smaller NAND image)

### Mirror Download URLs
```
https://storage.atari-source.org/atari/mirrors/zaurus/www.zaurus.org.uk/download/cacko/SL-C3100-Qtopia-1.23-1029311005.zip
https://storage.atari-source.org/atari/mirrors/zaurus/www.zaurus.org.uk/download/cacko/SL-C3100-Qtopia-1.23-lite-1539311005.zip
```

### Sharp Original Installation Media (archive.org)
- URL: `https://archive.org/details/zaurus-sl-c3100-installation-media`
- Contains: `ZAURUS_DATA1.iso` (448MB), `ZAURUS_DATA2.iso` (650MB), `ZAURUS_INST.iso` (464MB)
- These are the original Sharp installation CDs that shipped with the device
- The DATA ISOs likely contain the original Sharp Japanese ROM's `/opt/QtPalmtop` tree
- Total size: ~1.5GB
- **Note:** This is the Sharp ROM, not Cacko — file layout and paths may differ from Cacko

---

## 6. No `opt.tar.gz` Exists for Cacko

After extensive research, there is **no `opt.tar.gz` or `QtPalmtop.tar.gz` file** distributed separately for Cacko 1.23. This is by design:

- The Cacko ROM is a **flash-only distribution**: the NAND image contains the squashfs with all binaries
- The `/opt/QtPalmtop` tree on the microdrive is entirely **symlinks back to NAND** — there is nothing to tar up separately
- The factory default for the microdrive layer is embedded in NAND as `.home_default.tar.gz` (which we already have)
- When a user flashes Cacko and boots for the first time, the device formats the microdrive partitions and extracts `.home_default.tar.gz` to `/home/` automatically

**Conclusion:** To restore a Cacko 1.23 system with a wiped/replaced microdrive, you need:
1. `.home_default.tar.gz` (Layer 2 defaults) — **available locally** in `cacko-oabi-rootfs/root/`
2. The NAND squashfs (Layer 1 binaries) — **available locally** in `initrd.bin` or `SYSTC310-CACKO-FRESH.DBK`
3. A working Cacko NAND flash — provided by flashing `SL-C3100-Qtopia-1.23-1029311005.zip`

---

## 7. Summary Table

| Component | Location | Status |
|-----------|----------|--------|
| NAND backup (complete) | `SYSTC310-CACKO-FRESH.DBK` | ✅ Local |
| ROM installer ZIP | `SL-C3100-Qtopia-1.23-1029311005.zip` | ✅ Local |
| Squashfs v2.1 blob | Offset 3,869,236 in `initrd.bin` | ✅ Extractable via `dd` |
| Home layer defaults | `cacko-oabi-rootfs/root/.home_default.tar.gz` | ✅ Local (4,336 files) |
| NAND rootfs | `cacko-oabi-rootfs/` | ✅ Local |
| Feed packages | katastrophos.net mirror | 🌐 Online (needs browser download) |
| Sharp original media | archive.org `zaurus-sl-c3100-installation-media` | 🌐 Online (1.5GB ISOs) |
| `opt.tar.gz` | N/A | ❌ Does not exist (by design) |
| unsquashfs v2.1 | Needs old squashfs-tools 2.x | ⚠️ Compile from source |

---

## 8. Quick Reference — Restore Commands

### Restore microdrive QtPalmtop layer from local files
```bash
# On the Zaurus (or in a chroot), with NAND already flashed:
cd /
tar xzf /path/to/.home_default.tar.gz
ln -sf /home/QtPalmtop /opt/QtPalmtop
ln -sf /home/QtPalmtop /opt/Qtopia

# Verify:
ls -la /opt/QtPalmtop/bin/qpe
# Should show: /opt/QtPalmtop/bin/qpe -> /usr/QtPalmtop.rom/bin/qpe

# Start QPe:
/opt/QtPalmtop/bin/qpe.sh &
```

### Add Cacko feed and install packages
```bash
# Configure ipkg feed:
cat >> /etc/ipkg.conf << 'EOF'
src cacko https://www.katastrophos.net/zaurus/mirrors/cacko/feed
EOF

ipkg update
ipkg list | grep qpe    # see available QPe packages
ipkg install qpe-terminal
ipkg install qpe-embeddedkonsole
```

### Extract squashfs binaries (after compiling squashfs-tools 2.x)
```bash
# Extract squashfs from ROM installer:
unzip SL-C3100-Qtopia-1.23-1029311005.zip initrd.bin
dd if=initrd.bin bs=1 skip=3869236 of=QtPalmtop-rom.sqfs

# Extract with squashfs-tools 2.x (compile first):
./unsquashfs-v2 QtPalmtop-rom.sqfs
# Result: squashfs-root/ ≡ /usr/QtPalmtop.rom/
# Contains: qpe, quickexec, survive, libqpe.so.1.5.0, libqte.so.2.3.2, all plugins
```
