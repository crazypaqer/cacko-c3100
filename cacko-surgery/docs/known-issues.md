# cacko-surgery — known issues and what they mean

After surgery, expected behavior changes from native Cacko 2.4.20:

## Definitely broken (no good fix)

| Component | Why | Workaround |
|---|---|---|
| **Sharp PM ioctl** (suspend/resume via `/dev/sharp_pm`) | proprietary driver, no mainline equivalent | use `apm -s` (mainline `apm_emulation`); bind to Fn-key in Cacko if needed |
| **Buzzer / status LED** (`/dev/sharp_buz`, `/dev/sharp_led`) | proprietary | dead until someone writes a kernel module |
| **CF/SD-eject buttons** (Sharp-specific char devs) | proprietary input layer | may need to expose via `/dev/input/event*` and rebind in Qtopia config |
| **Hardware key remapping**  via Sharp scancode tables | uses `/dev/sharp_kbdctl` | rewrite Cacko's keymap loader to use `/dev/input/event*` ioctls — non-trivial |

## Probably broken (workaround exists)

| Component | Why | Workaround |
|---|---|---|
| **Battery indicator** | reads `/proc/sharp_battery_status` (proprietary procfs) | shim provided in `rc.cacko-compat-dev` — userspace poller writes `/tmp/sharp_battery_status`; symlink from `/proc` works only if `/proc` is RW (it's not on standard mounts). Better: patch Cacko taskbar binary or add wrapper script reading `/sys/class/power_supply/sharpsl-battery/capacity` |
| **Sound** | Cacko expects OSS `/dev/dsp`; mainline has ALSA | enable `CONFIG_SND_PCM_OSS=y CONFIG_SND_MIXER_OSS=y` in kernel, plus our compat symlinks. Volume controls in Qtopia may need rerouting |
| **CF/SD card hotplug** | Cacko's `/etc/hotplug/` and `cardmgr` config target 2.4 PCMCIA stack | mainline 2.6.32 uses `pcmciautils`; some scripts will misfire but cards will come up |
| **USB host (CF USB-host card)** | Cacko's `/etc/usbmgr/` is 2.4-only | replace with `/etc/udev/`-style or hand-roll hotplug rules. `g_ether` for **gadget** USB (most common case) works fine |

## Likely fine (mainline equivalents exist)

| Component | How it works on 2.6.32 |
|---|---|
| **Backlight** | `/sys/class/backlight/corgi-bl/brightness` (mainline `corgi_bl` driver) |
| **LCD** | `/dev/fb0` via `pxafb` driver — same path as Cacko expected |
| **Touchscreen** | `/dev/input/event0` from `ads7846`; Cacko apps via our `/dev/touchscreen` symlink can read raw events. Calibration may need re-running. |
| **Keyboard (matrix)** | `/dev/input/event1` from `spitzkbd` or `pxa27x_keypad`; Qtopia keymap should auto-detect |
| **Suspend/resume** | `/sys/power/state` write `mem` (mainline) instead of Sharp ioctl |
| **AC charging detection** | `/sys/class/power_supply/sharpsl-ac/online` |
| **Wi-Fi** (CF Prism2 via hostap) | `hostap_cs` module — same as Cacko 2.4 hostap |

## Configuration drift to expect

After Cacko surgery + 2.6.32 boot, Qtopia behavior will be mostly intact:
- Today screen: works (no kernel deps)
- Calendar, Address Book, etc.: work (pure Qtopia/QPE)
- Mail, web browser (Opera 7): network deps via stock socket API — work if WiFi is up
- Settings → Battery: will show wrong/stale value until battery shim is wired
- Settings → Power management: suspend-on-lid-close may hang because Sharp PM ioctl is null
- Settings → Display: backlight slider may not work without remapping to sysfs path
- Settings → Sound: will need OSS modules + symlinks as above
- Camera (no, C3100 has no camera, ignore)
- IR (sharp-specific): broken unless we wire `irda` modules + uart routing

## Diagnostics if Cacko init dies post-surgery

After surgery, reboot. If you see only kernel boot messages then black screen / no Qtopia:

1. Switch to tty1 (Fn+1 or via kbd shortcut): you should get `getty` login.
2. Login as root. `cat /tmp/cacko-surgery.log` shows what surgery did.
3. `cat /tmp/rc.compat.log /tmp/rc.modules.log` shows hook execution.
4. `ps` shows running processes. If `/sbin/init` (Cacko busybox-init) is alive
   but no Qtopia: `cat /etc/inittab` and look at what runlevel-respawn entries
   target. Common culprit: a respawning process that crashes immediately
   (init backs off + tries again — eats CPU but stays "alive").
5. `dmesg | tail -50` for kernel side. Watch for unhandled syscall numbers
   (means OABI compat hit a gap).
6. `strace -f -p $(pidof qpe)` if strace is available — usually NOT in Cacko;
   `ltrace` neither. Rebuild from optware-ng if needed.

## Strongly recommended next-step diagnostics

Add to `boot.cfg`:

```
LABEL=2.6.32 + verbose console + earlyprintk
KERNEL=/boot/zImage-2.6.32-hybrid
APPEND=root=/dev/mtdblock2 rootfstype=jffs2 rw console=tty1 fbcon=rotate:1 \
       earlyprintk loglevel=8 ignore_loglevel
```

This dumps every printk to the framebuffer console — useful for spotting
panic / oops moments that bare-bones console misses.
