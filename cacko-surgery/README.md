# cacko-surgery — Cacko 1.23 rootfs ⇒ Linux 2.6.32 compat patch

Adapts Cacko 1.23 jffs2 rootfs (mtd2) so it boots correctly on a Linux 2.6.32
kernel by neutralizing devfs/devfsd dependencies and bridging the /dev layout
gap to mainline.

## When to use

Run this **after** the first successful 2.6.32 boot reaches a writable shell
on the Cacko rootfs. Recommended approach: add a smoketest entry to
`boot.cfg`:

```
LABEL=2.6.32-hybrid smoketest (init=/bin/sh)
KERNEL=/boot/zImage-2.6.32-hybrid
APPEND=root=/dev/mtdblock2 rootfstype=jffs2 rw console=tty1 fbcon=rotate:1 init=/bin/sh
```

(Note `rw` instead of `ro` — easier than remount-rw later. Or keep `ro` and
let the script remount.)

When the shell prompts: `sh /path/to/apply.sh --dry-run` first, then
`--apply`.

## What it does (8 phases)

| # | Phase | What changes |
|---|---|---|
| 0 | sanity | refuses to run on 2.4 kernel; verifies / writable; ensures Cacko markers |
| 1 | backup | full /etc copy → `/etc/.pre-surgery.bak/` with MANIFEST |
| 2 | devfs/devfsd | comments out `mount -t devfs ...` and `*devfsd*` lines in `/etc/{init.d,rc.d,hotplug,usbmgr}/**`, `/sbin/*`, `/usr/sbin/*` (skips lines already commented + skips echo/printf to avoid false-positives on string content) |
| 3 | inittab | comments devfsd entries; ensures tty1 getty (fallback console) |
| 4 | rc.cacko-compat-dev | installs hook that creates `/dev/touchscreen`, `/dev/ts`, `/dev/sharp_*` stubs, OSS aliases, battery shim |
| 5 | rc.modules-2.6 | installs hook that modprobes Sharp / sound modules |
| 6 | rc.local | installs the rc.local that fixes Cacko 1.23's known bug; loads Wi-Fi/BT/USB-net modules; sets up swap |
| 7 | inittab hooks | wires the new rc.* into inittab via `::sysinit:` and `::once:` |
| 8 | finalize | writes marker file with rollback instructions |

## Operating modes

```sh
sh apply.sh --dry-run     # sanity-check, describe what would change, no edits
sh apply.sh --apply       # default; do the surgery
sh apply.sh --rollback    # restore from /etc/.pre-surgery.bak/
sh apply.sh --help        # short help
```

Re-running `--apply` after success is a no-op (marker file blocks).
To force re-apply: `rm /etc/.cacko-surgery-applied && sh apply.sh --apply`.

## /dev compat layout (phase 4 detail)

| Cacko expects | Mainline 2.6.32 source | Compat action |
|---|---|---|
| `/dev/touchscreen` | ads7846 → `/dev/input/event0` | symlink |
| `/dev/ts` | same | symlink |
| `/dev/fb0` | mainline same | nothing (devtmpfs creates) |
| `/dev/apm_bios` | `CONFIG_APM_EMULATION=y` (char major 10, minor 134) | nothing (devtmpfs creates) |
| `/dev/sharp_pm` | no mainline equivalent | mknod c 1 3 (`/dev/null` clone — open() succeeds, ioctl returns EINVAL) |
| `/dev/sharp_buz`, `sharp_led`, etc. | no equivalent | same null-clone stub |
| `/dev/dsp`, `/dev/mixer` (OSS) | ALSA `/dev/snd/*` + OSS-emul modules | symlinks (after `snd_pcm_oss`/`snd_mixer_oss` loaded) |
| `/proc/sharp_battery_status` | `/sys/class/power_supply/sharpsl-battery/capacity` | userspace poller writes `/tmp/sharp_battery_status` |

## Limitations / known issues

1. **Patch script written without direct access to Cacko's actual init scripts**
   (Sharp's `initrd.bin` is a proprietary container that public tools cannot
   extract on a dev host). Patches are pattern-based discovery. Always run
   `--dry-run` first; review patched files via `diff /etc/.pre-surgery.bak/...`
   before trusting.

2. **Cacko Qtopia binaries that ioctl() `/dev/sharp_pm`** etc. will get
   `-EINVAL` since stubs are `/dev/null` clones. This breaks the battery
   percentage indicator, suspend trigger via PM ioctl, etc. Work-arounds:
   - Battery: shim writes `/tmp/sharp_battery_status` (Cacko taskbar may read
     `/proc/sharp_battery_status` — symlink possible only if `/proc` is RW).
   - Suspend: trigger via `apm -s` → `/dev/apm_bios` (mainline standard) instead
     of Sharp PM ioctl. Add manual binding to a Fn-key.
   - LED/buzzer: dead. Acceptable trade-off.

3. **Sharp-specific kernel modules** (sharp_pm.ko, etc.) referenced by old
   Cacko hotplug rules are NOT in our 2.6.32 — they were proprietary. Mainline
   provides `sharpsl_pm` (built-in by default). Hotplug failures for these are
   non-fatal.

4. **OABI ↔ AEABI**: Cacko binaries are OABI; our 2.6.32 has
   `CONFIG_OABI_COMPAT=y`. Most syscalls work transparently. Edge cases (rare
   syscalls, structures with packing differences) may misbehave.

5. **`/etc/fstab`-based mounts** are not modified. If fstab references
   `devfs` or `usbdevfs` mounts, manually edit after surgery.

## Recovery if the device won't boot after surgery

Two paths:

**Path A: boot 2.4.20 native (Cacko)** via kexecboot menu →
`LABEL=Cacko 2.4.20 patched`. Cacko comes up. Then `cd /` and `sh
/etc/.pre-surgery.bak/restore.sh` (if shipped) OR manually:
```sh
cp /etc/.pre-surgery.bak/inittab /etc/inittab
for d in init.d rc.d hotplug usbmgr; do
    rm -rf /etc/$d
    cp -a /etc/.pre-surgery.bak/$d /etc/
done
rm -f /etc/rc.d/rc.cacko-compat-dev /etc/rc.d/rc.modules-2.6 \
      /etc/.cacko-surgery-applied
```

**Path B: boot 2.6.32 with `init=/bin/sh`** (the same smoketest entry
above). Run `sh /path/apply.sh --rollback`.

## Pre-flight checklist before running

- [ ] kernel is 2.6.32 (verify via `uname -r`)
- [ ] zImage is `2.6.32-hybrid` build with `OABI_COMPAT=y`, `DEVTMPFS_MOUNT=y`,
      `IWMMXT=n` (the rebuild — see project FLASH_GUIDE)
- [ ] `/proc/mounts` shows `/` mounted RW (or remount on the spot)
- [ ] `/lib/modules/2.6.32/` is populated (from
      `modules-2.6.32-borzoi-slim.tar.gz` in the project)
- [ ] backup `/etc/.pre-surgery.bak/` doesn't already exist (or you accept
      it'll be overwritten — it tracks last-applied state, not chronological)
- [ ] `dmesg` is clean of NAND errors (jffs2 corruption would compromise the
      backup we're about to write)

## Verifying success

After surgery, after `kill -HUP 1` (or reboot):

```sh
# Hook scripts ran:
ls -la /tmp/rc.compat.log /tmp/rc.modules.log /tmp/cacko-surgery.log

# Compat /dev nodes present:
ls -la /dev/touchscreen /dev/ts /dev/sharp_pm /dev/sharp_led

# Modules loaded:
lsmod | head

# Cacko init didn't bail:
cat /tmp/sharp_battery_status     # if shim works
ps                                # is /sbin/init still there? Qtopia processes?

# Console reachable on tty1:
chvt 1                            # if not already there
```

If Qtopia comes up: success. If only console + ps shows just busybox-init and
getty: kernel and Cacko init survive, but Qtopia stack is broken — usually by
something specific to a missing /dev node or proprietary kernel hook. Expand
phase_4_compat_dev as needed.

## Files

```
cacko-surgery/
├── apply.sh                 # main script; ship this to Z
├── README.md                # this file
└── docs/
    └── known-issues.md      # detailed list of expected breakages
```
