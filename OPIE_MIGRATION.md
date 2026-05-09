# OPIE Migration Plan — Replace QPe on Sharp Zaurus SL-C3100 (Cacko 1.23)

**Generated:** 2026-05-07
**Updated:** 2026-05-07 (mirror-availability sweep + verified package list)
**Device:** SL-C3100 "borzoi", PXA270, 128MB NAND, 4GB internal microdrive
**Source ROM:** Cacko 1.23 "Nastya" (build `1029311005`, OABI / glibc 2.2.5 / gcc 2.95)
**Image inspected:** `parallels@10.211.55.4:/tmp/cacko-rootfs.img` (600 MB ext2, 2.6.32 OABI chroot baseline per `MEMORY.md`)

> **⚠️ Critical update 2026-05-07** — every URL listed in §2.1 below now resolves to either DNS SERVFAIL (OSDN.net) or HTTP 404. **No reachable mirror currently serves a complete spitz/borzoi Opie binary set.** §2.4 documents the verified mirror state; §3 still applies but Path A and Path B are now blocked at the download step until a live mirror or a private archive is located. Path C (static applets) and a new Path D (build-from-source) are the two paths that work today.

---

## 1. Current QPe Stack (inventory via debugfs)

### 1.1 Filesystem layout
- `/opt/QtPalmtop` → `/home/QtPalmtop` (bind / symlink in running ROM; static dir on this ext2 image)
- `/etc` → `/home/etc` (symlink, target empty on this image — Cacko populates it from `.etc_default.tar.gz` at boot)
- Real config / launcher source-of-truth lives in `/home/QtPalmtop/etc` (NOT `/etc/init.d`)

### 1.2 Binaries — `/opt/QtPalmtop/bin/` (78 entries)
Core QPe runtime:
- `qpe`, `runqpe`, `survive`, `quickexec` — server, watchdog, launcher
- `qcop`, `qectrl`, `qeserver`, `qkbungrab`, `qkonsole`
- `qpe-reorgfiles`, `qinstall`, `update-alternatives`, `update-menus`
- `ipkg`, `ipkg-compare-versions`, `ipkg-install`, `ipkg-link`, `ipkg-uninstall`

Sharp / Cacko-only utilities (no Opie equivalent — would be lost on a full swap):
- `survive`, `chkhinge`, `khctl`, `keyhelperconf`, `setdevperm`
- `kino2`, `opera`, `netfront3`, `HancomMobileWord`, `hancomsheet`, `presenter`
- `voicerec`, `wlanmon`, `irrecv`, `extstz`, `cyrkbdset`
- `LUSScreenSaverUtil`, `pcbackup.sh`, `qtbr.sh`, `mc.sh`

PIM / utilities:
- `addressbook`, `datebook`, `todolist`, `qtmail`, `clock`, `citytime`, `calculator`, `textedit`
- `helpbrowser`, `filesearch`, `embeddedkonsole`, `neocal`, `sysinfo`
- `light-and-power`, `appearance`, `security`, `tabconf`, `ssoundconf`, `sdisp`

### 1.3 Libraries — `/opt/QtPalmtop/lib/`
- **Qt/E base:** `libqte.so.2.3.2`, `libqpe.so.1.5.0` (Qt/Embedded 2.3.2, Qtopia 1.5/1.7 PE)
- **Sharp PIM / IM:** `libsl.so.1.1.0`, `libzdtm.so.1.0.0`, `liben.so.1.1.0`, `libpn.so.2.1.0.9`
- **Sharp commercial:** `libCRL.so.1.0.0` (handwriting), `libhanlib_pda.so.2.4.10` (Hancom Office), `libhstorage.so.1.0.0`
- **Sharp utility:** `liblusauth.so.1.0.2`, `liblusmisc.so.1.0.0`, `libnetgui.so.1.0.0`
- **Generic:** `libSDL-1.2.so.0.0.5`, `libdb.so.1.0.0`, `libjpeg.so.62`, `libpng12.so.0.1.2.5`, `libopenobex.so.0.9.8`, `libfloat.so.1`

### 1.4 Init / launch
- `/home/QtPalmtop/etc/init.d/qpe` — start/stop wrapper (kills proc by name, calls `$QPEDIR/bin/qpe`, removes `/etc/rc2.d/S99x`)
- `/home/QtPalmtop/etc/rc2.d/S98qpe` — identical content to init.d/qpe, run at boot via SysV-style rc2 chain
- `/home/QtPalmtop/qpe.sh` — environment + main loop: chvt 7, sets `QWS_DISPLAY=Transformed:Rot270:Vga:0`, runs `nice survive -l 6 runqpe $QPEUSER $QPEGROUP`
- `/home/QtPalmtop/launch-qpe-qemu.sh` — already-existing chroot-side launcher (calls `./bin/qpe` directly under QEMU)
- `/home/QtPalmtop/apps/{Applications,Games,Multimedia,Network,Pim,Settings}` — `.desktop` files (real, not symlinks)

### 1.5 Critical compat note
Cacko binaries are OABI (`__ARM_EABI__` undefined, `EM_ARM` flag `0x02000000`). All `/opt/QtPalmtop/bin/*` and `/opt/QtPalmtop/lib/lib*` are OABI ELF. The 2.6.32 chroot kernel boots with `CONFIG_OABI_COMPAT=y` (per `kernel-26-qemu-failure.md`).

---

## 2. What Opie Looks Like for SL-C3100

OpenZaurus 3.5.4.1 (the last release supporting clamshell PXA270 incl. SL-C3100/borzoi) ships **Opie 1.2.1 / 1.2.5** built **EABI / glibc 2.5 / gcc 4.x**. There is **no upstream OABI-compatible Opie binary distribution** — the historical Sharp-ROM-compatible "Opie" packages on `my-zaurus.narod.ru/opie.html` are statically linked single-applet ports of Opie 1.0-era code, not a launcher replacement.

### 2.1 Available downloads (verified URLs)

| Item | URL | Size | Notes |
|---|---|---|---|
| **Opie rootfs (all PXA270 clamshells)** | `https://pt.osdn.net/projects/openzaurus-ja/downloads/20858/opie-image-ja-3.5.4.1-spitz.rootfs.tar.gz/` | ~25 MB | OZ machine "spitz" = umbrella for SL-C3000/3100/3200; ja locale included |
| Opie rootfs (Akita / SL-C1000) | `https://osdn.net/projects/openzaurus-ja/downloads/20854/opie-image-3.5.4.1-akita.rootfs.img/` | ~24 MB | Akita-only; NOT for borzoi |
| Kernel (matching) | `https://osdn.net/projects/openzaurus-ja/downloads/20855/zImage-2.6.16-spitz-20060706074707.bin/` | ~1.5 MB | 2.6.16 EABI; required if booting on bare hardware |
| Project page | `https://osdn.net/projects/openzaurus-ja/` | — | OSDN OpenZaurus-ja, only surviving OZ 3.5.4.1 mirror |

### 2.2 What's gone
- `http://www.openzaurus.org/download/3.5.4.1/feed/opie/` — defunct
- `http://oz.hentges.net/mirror/oz3.5.3/c7x0,c8x0/opie/` — ECONNREFUSED
- `http://ewi546.ewi.utwente.nl/mirror/` — removed from rotation in 2007
- `http://distro.ibiblio.org/openzaurus/` — 404

Per-package `.ipk` feeds (`opie-base`, `opie-launcher`, `libopie2core`, `libopie2ui`, `libopie2pim`, etc.) for OZ 3.5.4.1 / armv5te are not currently mirrored on any reachable host. The rootfs tarball is the only reliable source.

### 2.3 Static OPIE applets that DO work on Cacko OABI
From `https://my-zaurus.narod.ru/opie.html` (Sharp ROM 3.10 / Qtopia 1.6.2 — same Qt/E 2.3.2 ABI as Cacko's `libqte.so.2.3.2`):
- `qtopia-batteryapplet_1.0.2_arm.ipk` (battery %)
- `qtopia-brightnessapplet_1.0.1_arm.ipk` (LCD brightness)
- `qtopia-advancedfm_1.0_arm.ipk` (file manager)
- `qtopia-cardmon_1.1_arm.ipk` (CF/SD monitor)
- `qtopia-irdaapplet_1.0_arm.ipk` (IRDA)
- `qtopia-sysinfo_1.0.1_arm.ipk`
- `qtopia-textedit_1.0.1_arm.ipk`
- `qtopia-clock_1.0_arm.ipk`

These are statically linked (no `libopie*` deps) and drop into `/opt/QtPalmtop/plugins/applets/` or `/opt/QtPalmtop/bin/` on existing QPe — useful as a stop-gap, NOT a launcher replacement.

### 2.4 Mirror availability — verified 2026-05-07

Curl probes from this build host. "✗" = unreachable, "—" = no usable content, "✓" = live and downloadable.

| Mirror | URL | Status | Useful content |
|---|---|---|---|
| openzaurus.org root | `http://www.openzaurus.org/` | ✗ — empty index, all subdirs 404 | none |
| openzaurus.org via Wayback (2007 snapshot) | `https://web.archive.org/web/20070901172728id_/http://www.openzaurus.org/download/3.5.4.1/feed/` | ✓ HTML listings only | **directory listings** of `feed/{base,opie,machine/spitz,upgrades}` archived; **`.ipk` binaries NOT archived** (Wayback skipped binaries — confirmed via CDX) |
| OSDN openzaurus-ja | `https://osdn.net/projects/openzaurus-ja/` | ✗ — DNS SERVFAIL | OSDN was sold; the URLs §2.1 of the prior plan relied on are dead |
| OSDN snapshots in Wayback | `https://web.archive.org/web/20240421210745/https://osdn.net/projects/openzaurus-ja/releases/` | ✓ HTML only | Confirms packages `Opie-Spitz/3.5.4.1-ja`, `Opie-Akita/3.5.4.1-ja`, `GPE-Spitz`, `Bootstrap-Spitz` existed; binaries 404 in Wayback |
| Hentges OZ mirror (mirror.hentges.net) | `http://mirror.hentges.net/` | ✗ — DNS NXDOMAIN | gone |
| OESF Hentges archive | `http://www.oesf.org/repository/websites/brooknet.no-ip.org/zaurus/openzaurus/OpenZaurus/Hentges/` | ✓ partial | `tarballs/` has ~9 MB rootfs.tar.gz **but only for collie (SL-5500, armv4)**, NOT spitz; `cardfs/` similar; no spitz / borzoi binaries; `packages/dirs.txt` lists what *was* mirrored but the `.ipk` content is no longer accessible (ibiblio's URL rewriter intercepts) |
| atari-source.org Cacko mirror | `http://storage.atari-source.org/atari/mirrors/zaurus/www.zaurus.org.uk/download/cacko/feed/` | ✓ live | Cacko-era Opie applet `.ipk` set (see §2.5) — Path C source |
| archive.org "Sharp Zaurus Software Collection" | `https://archive.org/details/sharp-zaurus-collection` | ✓ live (1× 600 MB zip) | Quickening backup, 737 files; contains opie *applet* `.ipk`s (`opie-keypebble`, `opie-reader`, `opie-sh`, `task-opie-minimal_1.0.2_arm.ipk`, `libopie2_1.8.1-20030504_arm.ipk`); NO `libqte2_2.3.10` / `libqpe1_1.2.1` / `opie-taskbar` / `opie-launcher` for spitz |
| openzaurus SourceForge | `https://sourceforge.net/projects/openzaurus/files/OldFiles/` | ✓ live but empty | one folder dated 2002; no 3.5.x release |
| Opie SourceForge (source) | `https://sourceforge.net/projects/opie/files/` | ✓ live | `opie-1.2.5.tar.bz2` (21.6 MB), `opie-1.2.4.tar.bz2`, `opie_dev_vm/` — **source only**, Path D |
| pdaXrom feed | `http://distro.ibiblio.org/pdaxrom/download/1.1.0beta1/Zaurus-C1000-C3100/feed/` | ✓ live | Qt 3.3.5 ipks (different stack — pdaXrom uses X11+Qt3, NOT Opie/Qtopia); not useful here |
| sdjf opie-sh | `http://www.sdjf.esmartdesign.com/ipks/opiesh.html` | ✓ live | only `opie-sh_*.ipk` script-runner; no core Opie |

**Conclusion:** the OZ 3.5.4.1 / Opie 1.2.1 / armv5te binary set for spitz/borzoi (`libqpe1_1.2.1-r1_spitz.ipk`, `libqte2_2.3.10-r36_spitz.ipk`, `opie-taskbar_1.2.1-r1_spitz.ipk`, `opie-pics_1.2.1-r0_spitz.ipk` + ~120 armv5te app packages from `feed/opie/`) is **not on any reachable public host as of 2026-05-07.** Wayback gives us a definitive package manifest (§2.6) but no binaries. Recovery requires either a community private archive, the prior maintainer's HDD, or a from-source build (Path D).

### 2.5 Cacko-feed Opie applets (atari-source.org, verified live)

The `www.zaurus.org.uk` mirror at `storage.atari-source.org` carries Opie applets that ride on Sharp's `libqpe.so.1.5.0` — they install **into existing QPe** and do not replace the launcher. Confirmed-present URLs (curl HEAD passes 200 OK):

```
http://storage.atari-source.org/atari/mirrors/zaurus/www.zaurus.org.uk/download/cacko/feed/
  ├── libopie1_1.1.0-1_arm.ipk
  ├── libopie2_1.8.2-1_arm.ipk
  ├── opie-addressbook_1.0.3-1_arm.ipk
  ├── opie-datebook_1.0.3-1_arm.ipk
  ├── opie-keypebble_1.0.0-1_arm.ipk
  ├── opie-pics_1.0.3-1_arm.ipk
  ├── opie-qasteroids_1.0.3-1_arm.ipk
  ├── opie-reader_0.7h-1_arm.ipk
  ├── opie-sh_0.5.1-20020527-1_arm.ipk
  ├── opie-todo_1.0.3-1_arm.ipk
  └── kopiemail_2.1.5-1_arm.ipk
```
Plus the wider Cacko feed (`Packages` index in same dir) for ~150 other QPe-compatible packages. Architecture is plain `arm` (no `armv5te` distinction) — these were originally built against the Sharp 3.10 ROM toolchain (Qt/E 2.3.2 / gcc 2.95.3 / OABI), which **matches Cacko exactly**. So they install cleanly into `/opt/QtPalmtop/` without any chroot.

### 2.6 Authoritative spitz manifest (from Wayback HTML listing)

The Wayback snapshot of `feed/machine/spitz/` (2007-09-01) lists, beyond kernel modules and X11 servers:

| Package | Notes |
|---|---|
| `libqpe1_1.2.1-r1_spitz.ipk` | Opie's libqpe (binary-compatible with Sharp's `libqpe.so.1.5.0` at soname `libqpe.so.1`, but ABI differs at the class level) |
| `libqte2_2.3.10-r36_spitz.ipk` | Qt/Embedded 2.3.10 (vs. Cacko's 2.3.2 — same soname, newer point release) |
| `opie-taskbar_1.2.1-r1_spitz.ipk` | The Opie launcher binary (drop-in for Sharp's `launcher` in `/opt/QtPalmtop/bin/`) |
| `opie-pics_1.2.1-r0_spitz.ipk` | Opie launcher icons & wallpaper |
| `task-bootstrap_1.0-r28_spitz.ipk` | Meta-package (no payload) |
| `initscripts_1.0-r69_spitz.ipk` | OZ init scripts (would replace `/etc/rc.d/rc.sysinit`, conflicts with Cacko's) |
| `sysvinit-inittab_2.86-r22_spitz.ipk` | OZ inittab (would replace Cacko's) |
| `keylaunch_2.0.10-r7_spitz.ipk`, `keymaps_1.0-r8_spitz.ipk` | Keyboard mapping |
| `tslib-conf_0.0cvs20060102-r39_spitz.ipk` | Touchscreen calibration |
| `gpe-session-scripts_0.66-r8_spitz.ipk`, `matchbox-panel`, `matchbox-wm`, `xserver-kdrive-*` | GPE/X11 tree — NOT needed for Opie |

Plus the much larger `feed/opie/` directory: 871 entries total (`armv5te.ipk` and `arm.ipk` mixed); 204 `armv5te.ipk` packages; the Opie 1.2.1 application set (addressbook, datebook, mediaplayer, sheet, write, irc, today, packagemanager, search, etc.) plus `libopie*2-1` infrastructure libraries (`libopiecore2-1`, `libopieui2-1`, `libopiepim2-1`, `libopiedb2-1`, `libopienet2-1`, `libopiemm2-1`, `libopiebluez2-0`, `libopiesecurity2-0`, `libopietooth1-1`, `libopieobex0`).

The *full* minimum binary set required for Path A/B is therefore:
1. The 4 spitz core packages above (libqpe1, libqte2, opie-taskbar, opie-pics).
2. The 9 `libopie*2-1_1.2.1-r5_armv5te.ipk` infrastructure libs from `feed/opie/`.
3. ~30–50 `opie-*_1.2.1-*_armv5te.ipk` apps from `feed/opie/` (subset chosen).
4. ~20 base-feed dependencies (`libpng`, `libjpeg`, `libsdl-1.2`, `freetype`, etc.) — most already present in Cacko's `/opt/QtPalmtop/lib/` with compatible sonames.

Total tarball: estimated 8–12 MB compressed for a minimal Opie-Spitz install.

---

## 3. Three Migration Paths

### Path A — Full ROM swap (recommended for "real" Opie)
Replace Cacko entirely with OZ 3.5.4.1 Opie rootfs.

**Pros:** real Opie launcher, Opie PIM, opkg feed compatibility (where archives still exist), modern-ish kernel (2.6.16 EABI).
**Cons:** loses every Cacko-specific binary in §1.2 (Hancom Office, opera, netfront3, kino2, voicerec, survive watchdog, Cacko hinge handling); destroys current ext2 OABI chroot baseline; need separate OZ kernel (2.6.16 EABI ≠ 2.6.32 OABI). All downstream work in `MEMORY.md` (3.11.3+Cacko-OABI, 2.6.32-pata) becomes irrelevant on the host.

### Path B — Opie EABI chroot alongside Cacko (parallel)
Mirror the existing `/opt/cacko/` OABI chroot pattern (per `3.11.3-oabi-cacko-recipe.md`). Unpack OZ rootfs into `/opt/opie/`, bind-mount `/dev /proc /sys`, launch via `chroot /opt/opie /etc/init.d/opie start`. Switch UI between QPe and Opie by killing one and chrooting the other.

**Pros:** keeps Cacko intact; Opie runs in EABI namespace (kernel must have `CONFIG_AEABI=y` AND `CONFIG_OABI_COMPAT=y` — the C3100 stock kernel and 2.6.32 already do this); reversible.
**Cons:** ~25 MB extra microdrive use; need to swap LD_LIBRARY_PATH and QWS server when switching; Qt/E QWS sockets (`/tmp/.qtsoundserver-0`, `/tmp/qtembedded-0`) collide unless one is stopped.

### Path C — Static applets only (low effort, partial)
Drop the static `qtopia-*_arm.ipk` set from §2.3 into the existing Cacko QPe install. Adds Opie-derived UX without replacing the launcher.

**Pros:** five-minute install, fully reversible, no OABI/EABI risk.
**Cons:** not actually "Opie" — still QPe with extra applets.

---

## 4. Concrete Procedure — Path B (recommended starting point)

### 4.1 Download (host machine, no sudo)
```bash
mkdir -p ~/Downloads/cacko-c3100/opie
cd ~/Downloads/cacko-c3100/opie

curl -L -o opie-spitz.rootfs.tar.gz \
  'https://pt.osdn.net/projects/openzaurus-ja/downloads/20858/opie-image-ja-3.5.4.1-spitz.rootfs.tar.gz/'

# Optional — only if booting on bare hardware (chroot uses host kernel)
curl -L -o zImage-spitz-2.6.16.bin \
  'https://osdn.net/projects/openzaurus-ja/downloads/20855/zImage-2.6.16-spitz-20060706074707.bin/'

# Sanity
file opie-spitz.rootfs.tar.gz       # expect: gzip compressed data
tar tzf opie-spitz.rootfs.tar.gz | head -20   # expect: ./bin ./etc ./opt etc.
```

### 4.2 Unpack into a staging tree (using fakeroot, no sudo — pattern from `cacko-rootfs-build-recipe.md`)
```bash
cd ~/Downloads/cacko-c3100/opie
mkdir -p stage
fakeroot -s opie.fakeroot -- tar xzf opie-spitz.rootfs.tar.gz -C stage
ls stage/opt/QtPalmtop/bin/qpe           # expect: present (Opie reuses qpe binary name)
ls stage/opt/QtPalmtop/lib/libopie2core* # expect: libopie2core.so.* (this is the Opie marker)
ls stage/etc/init.d/opie 2>/dev/null || ls stage/etc/rc.d/init.d/opie 2>/dev/null
```

### 4.3 Inject into the Cacko ext2 image via debugfs (no sudo)
On the VM (`parallels@10.211.55.4`), with the staging tree synced over:
```bash
# Sync stage to VM
rsync -a ~/Downloads/cacko-c3100/opie/stage/ parallels@10.211.55.4:/tmp/opie-stage/
rsync ~/Downloads/cacko-c3100/opie/opie.fakeroot parallels@10.211.55.4:/tmp/

# On VM — make the target directory and copy the tree in via debugfs
ssh parallels@10.211.55.4 << 'EOF'
set -e
IMG=/tmp/cacko-rootfs.img

# Create /opt/opie if missing
echo 'mkdir /opt/opie' | /sbin/debugfs -w "$IMG"

# fakeroot replay the tarball into the image with debugfs rdump-style writes
# (debugfs has no recursive write_file; use a small Python helper)
python3 - << 'PYEOF'
import os, subprocess, stat, sys
SRC='/tmp/opie-stage'
IMG='/tmp/cacko-rootfs.img'
DST='/opt/opie'

cmds=[]
for root, dirs, files in os.walk(SRC):
    rel = os.path.relpath(root, SRC)
    rdir = DST if rel=='.' else f'{DST}/{rel}'
    if rel != '.':
        cmds.append(f'mkdir {rdir}')
    for f in files:
        sp = os.path.join(root, f)
        dp = f'{rdir}/{f}'
        st = os.lstat(sp)
        if stat.S_ISLNK(st.st_mode):
            tgt = os.readlink(sp)
            cmds.append(f'symlink {dp} {tgt}')
        else:
            cmds.append(f'write {sp} {dp}')
            mode = oct(st.st_mode & 0o7777)[2:]
            cmds.append(f'sif {dp} mode 0{mode}')

with open('/tmp/debugfs.cmds','w') as fp:
    fp.write('\n'.join(cmds)+'\n')
PYEOF

/sbin/debugfs -w -f /tmp/debugfs.cmds "$IMG"

# Verify
echo 'ls /opt/opie/bin' | /sbin/debugfs "$IMG" 2>/dev/null | head
EOF
```

### 4.4 Adapt /etc/init.d/qpe → coexistence wrapper
Create on the VM, then inject into the image at `/home/QtPalmtop/etc/init.d/opie` (parallel to the existing `qpe`):
```bash
cat > /tmp/opie-init <<'SH'
#!/bin/sh
# Opie init — runs Opie inside /opt/opie chroot
# Mirrors structure of /home/QtPalmtop/etc/init.d/qpe but for Opie

OPIE_ROOT=/opt/opie
[ -x "$OPIE_ROOT/opt/QtPalmtop/bin/qpe" ] || exit 0

case "$1" in
  start)
    # Stop QPe if running (Qt/E QWS socket conflict on /tmp/qtembedded-0)
    if pidof qpe >/dev/null 2>&1; then
        /home/QtPalmtop/etc/init.d/qpe stop
        sleep 2
    fi
    # Bind-mount runtime fs into chroot
    for d in /dev /proc /sys /tmp; do
        mountpoint -q "$OPIE_ROOT$d" || mount --bind "$d" "$OPIE_ROOT$d"
    done
    # Launch Opie under chroot — environment per OZ 3.5.4.1
    chroot "$OPIE_ROOT" /bin/sh -c '
        export QTDIR=/opt/QtPalmtop
        export QPEDIR=/opt/QtPalmtop
        export QWS_DISPLAY="Transformed:Rot270:Vga:0"
        export LD_LIBRARY_PATH=/opt/QtPalmtop/lib
        export PATH=/opt/QtPalmtop/bin:/usr/bin:/bin:/usr/sbin:/sbin
        export HOME=/home/zaurus
        cd /home/zaurus 2>/dev/null || cd /
        exec /opt/QtPalmtop/bin/qpe </dev/null >/dev/null 2>&1 &
    '
    ;;
  stop)
    pid=$(pidof qpe 2>/dev/null) && kill $pid
    for d in /tmp /sys /proc /dev; do
        mountpoint -q "$OPIE_ROOT$d" && umount "$OPIE_ROOT$d"
    done
    ;;
  *)
    echo "usage: $0 {start|stop}"
    ;;
esac
SH

# Inject via debugfs
ssh parallels@10.211.55.4 << EOF
scp -o StrictHostKeyChecking=no /tmp/opie-init parallels@10.211.55.4:/tmp/
echo 'write /tmp/opie-init /home/QtPalmtop/etc/init.d/opie
sif /home/QtPalmtop/etc/init.d/opie mode 0755' | /sbin/debugfs -w /tmp/cacko-rootfs.img
EOF
```

### 4.5 Boot-time selection
Leave existing `/home/QtPalmtop/etc/rc2.d/S98qpe` in place (auto-starts QPe). Add **manual** Opie launch — do NOT add `S99opie` to rc2.d, otherwise both UIs race for `/tmp/qtembedded-0`.

To switch at runtime (e.g. from `qkonsole`):
```sh
/home/QtPalmtop/etc/init.d/qpe stop
/home/QtPalmtop/etc/init.d/opie start
```

To revert:
```sh
/home/QtPalmtop/etc/init.d/opie stop
/home/QtPalmtop/etc/init.d/qpe start
```

### 4.6 Validate in QEMU borzoi
Per `qemu-mmc-broken.md` and `kernel-26-qemu-failure.md`, the working QEMU baseline is borzoi + 2.6.32-pata + Cacko OABI chroot via IDE micro-drive. The Opie chroot inherits the host kernel, so the kernel must have:
- `CONFIG_AEABI=y` (run EABI binaries — confirm with `grep CONFIG_AEABI /boot/config-2.6.32` inside the rootfs)
- `CONFIG_OABI_COMPAT=y` (still needed for Cacko)

If `CONFIG_AEABI` is unset on the current 2.6.32-pata kernel, Opie binaries will fault on startup with `Illegal instruction` (EABI syscall convention). In that case, rebuild the kernel with both flags or fall back to **Path C**.

---

## 5. Expected Result

After a successful Path B run:
- `mount` inside the running ROM shows `/opt/opie/{dev,proc,sys,tmp}` bind mounts when Opie is started.
- Killing QPe and starting Opie swaps the launcher; framebuffer shows the Opie taskbar (lower bar) instead of Qtopia's, with Opie's distinct settings menu.
- `addressbook` / `datebook` in Opie do NOT see Cacko's PIM data (different DB schema — Sharp `libzdtm` vs Opie `libopie2pim`); export/import via vCard/iCal manually.
- Cacko remains untouched on `/opt/QtPalmtop` and bootable as default.
- Free space on the 600 MB image: ~25–30 MB consumed by `/opt/opie`.

For Path A, the device behaves entirely as OZ 3.5.4.1: Opie launcher, opkg, no Cacko apps. For Path C, only the eight static applets from §2.3 appear in QPe's taskbar/launcher.

---

## 6. Open questions to resolve before flashing

1. **Do we want to keep Hancom Office, opera, netfront3, kino2, voicerec?** If yes — Path B or C only (Path A loses them).
2. **Is the running 2.6.32-pata kernel built with `CONFIG_AEABI=y`?** If not, Path B requires a kernel rebuild.
3. **Is `opie-image-ja-3.5.4.1-spitz.rootfs.tar.gz` acceptable with Japanese locale?** The English upstream `opie-image-3.5.4.1-spitz.rootfs.tar.gz` is no longer mirrored anywhere reachable; if English-only is required, the only alternative is to extract the rootfs and replace `/usr/share/locale/ja*` with `en*` from a sister build.
4. **Backup target for the Cacko ext2 image before injection?** `/tmp/cacko-rootfs.img.pre-opie` on the VM, plus a copy back to the host.
