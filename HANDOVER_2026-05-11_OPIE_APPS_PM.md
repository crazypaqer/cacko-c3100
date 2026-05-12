# Handover - Opie apps / PM / input, 2026-05-11

## Context

Project: Sharp Zaurus SL-C3100/Borzoi, Cacko-like ROM on Linux 2.6.32 + Opie/QPE.

Workspace:

```text
/Users/ivangirya/Downloads/cacko-c3100
```

Live Zaurus access when Wi-Fi is up:

```text
ssh root@192.168.4.191
password: zaurus
dropbear: ports 22 and 2222
```

Mac helper:

```bash
sshpass -p zaurus ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null root@192.168.4.191 'uname -a'
```

Debian VM:

```text
ssh parallels@10.211.55.4
sudo password: 123wert
```

## Current live state

Known live kernel during this work:

```text
Linux zaurus 2.6.32 #39 PREEMPT Sun May 10 11:58:29 MSK 2026 armv5tel
```

Current Opie after recovery:

```text
qpe alive
quicklauncher alive
qss alive
dropbear alive
```

Correct restart helpers:

```sh
/usr/local/sbin/opie-restart
sync; /sbin/telinit 6
```

Do not use `/sbin/reboot` as the main reboot command: in this rootfs it has behaved like halt.

## Working baseline image

Preserve this as the current known-good base:

```text
codex-builds/current-sd-2632-opie-knownworking-netfix-autostart-20260511.img.gz
md5: f3348d08c30b837a63b8db0fba64bb1a
```

Known properties:

- Wi-Fi/Dropbear/Opie startup normalized.
- OpenSSH disabled; Dropbear is the working SSH path.
- `/root/autowifi.sh` owns Wi-Fi and Dropbear.
- `/etc/rc.local` starts Opie after Wi-Fi.
- `/etc/opie-disable-autostart` is a rescue switch.
- Hostap `-fno-common` module issue fixed in that line.

## Opie apps added this session

Built artifact:

```text
codex-builds/opie-more-apps-20260511-105856/
```

It successfully builds:

```text
addressbook
clock
datebook
embeddedkonsole
helpbrowser
opie-notes
opie-sh
osearch
qss
quicklauncher
sysinfo
textedit
todolist
```

Important build-script fix:

```text
build_opie_more_apps_in_vm.sh
```

Added missing Opie PIM/UI headers:

```text
otimepickerbase.h
otimepicker.h
opimrecurrencebase.h
opimrecurrencewidget.h
oholidayplugin.h
oholidayplugincfgwidget.h
oholidaypluginif.h
```

Focused delta installed live:

```text
codex-builds/opie-apps-delta-20260511-1100-pimfill.tgz
```

It adds only:

```text
datebook
todolist
sysinfo
matching .desktop files
matching pics/datebook, pics/todo, pics/sysinfo
```

Native dependency checks passed on Zaurus for:

```text
datebook
todolist
sysinfo
```

## Settings delta status

Initial settings delta:

```text
codex-builds/opie-settings-delta-20260511-1125-settings.tgz
```

Installed live, but exposed unstable applets.

Safer rebuilt delta after findings:

```text
codex-builds/opie-settings-delta-20260511-1155-settings-safe.tgz
```

Script:

```text
make_opie_settings_delta.sh
```

Current intent:

- Do not expose `appearance.desktop`; `appearance` appears to kill or wedge `qpe`.
- Keep `appearance` binary on disk only for separate debug.
- Add root-level icon aliases for old desktop files:
  `Appearance.png`, `Language.png`, `Sound.png`, `Security.png`, `Clock.png`, `Calibrate.png`, and `konsole/Terminal.png`.

Live manual recovery already done:

- Moved `appearance.desktop` out of `/opt/QtPalmtop/apps`.
- Removed accidental `/opt/QtPalmtop/apps/Settings.disabled` tab source.
- Restarted Opie successfully.

## New user-reported issues after app expansion

These are confirmed/likely and should be first in the next session:

1. `appearance` has no icon and cannot launch; when attempted, Opie/QPE likely dies.
2. `Konsole` has no icon and does not work.
3. Keymap is not loaded.
4. `System Info` does not show storage correctly.
5. `System Info` hangs/crashes when running benchmarks.
6. `Security` does not launch.

Treat these as app/desktop/resource/runtime issues, not kernel blockers yet.

## Current icon audit result

Before fixes, these desktop icons were missing on live Zaurus:

```text
Applications/clock.desktop -> Clock
Applications/embeddedkonsole.desktop -> konsole/Terminal
Settings/appearance.desktop -> Appearance
Settings/calibrate.desktop -> Calibrate
Settings/language.desktop -> Language
Settings/security.desktop -> Security
Settings/sound.desktop -> Sound
```

Some aliases were copied live, but the safe delta should be re-applied or folded into the next image.

## Touch / input state

Known good pieces:

```text
/dev/input/event0 = matrix-keypad
/dev/input/event1 = ADS7846 Touchscreen
/dev/ts -> /dev/input/event1
/etc/ts.conf = module_raw ads7846
QWS_MOUSE_PROTO=TPanel
QWS_KEYBOARD=USB:/dev/input/event0
```

Custom tslib raw module:

```text
tools/tslib-ads7846/ads7846-raw.c
codex-builds/tslib-ads7846/ads7846.so
```

Touch calibration has worked before. If touch breaks again, check:

```sh
ls -l /dev/ts /dev/input/event1
cat /etc/ts.conf
cat /etc/pointercal
```

Keyboard issue still open:

- Qt/E old USB keyboard handler may not map Zaurus special keys.
- User specifically wants Menu, Calendar, Address, Mail, Fn copy/paste/cut and OK/launch behavior.
- See:

```text
OPIE_INPUT_QT_PROGRESS_2026-05-10.md
```

## PM state

Current live PM snapshot from kernel #39:

```text
/sys/devices/platform/sharpsl-pm/ac_online = 1
/sys/devices/platform/sharpsl-pm/battery_percentage = 100
/sys/devices/platform/sharpsl-pm/battery_voltage = 246
/proc/apm = 1.13 1.2 0x02 0x01 0x03 0x08 100% -1 ?
/proc/apm_bp = 1.16 1.2 0x03 0x01 0x00 0x00 100% -1 ?
/proc/apm_bios = 1.16 1.2 0x03 0x01 0x00 0x00 100% -1 ?
/proc/driver/battery/chg_status = 0
```

Interpretation:

- AC is online through `sharpsl-pm/ac_online` and `/proc/apm`.
- Sharp compatibility proc nodes still disagree.
- `chg_status=0` at full battery should not be treated as AC disconnected.
- Do not force “always AC” in userspace; fix kernel/APM semantics.
- `acin_voltage` sysfs is missing on kernel #39, so patch `0015-sharpsl-pm-ac-sanity-via-max1111.patch` is probably not in the booted kernel.

PM/suspend:

- Keep Opie automatic suspend disabled.
- Earlier 3.11 branch had SD/MMC I/O errors after wake.
- Current 2.6.32 suspend/display resume is still unsafe.
- User observed blank screen/system hang; not just backlight.

Relevant files:

```text
OPIE_POWER_USB_STATE_2026-05-10.md
OPIE_RUNTIME_STATE_2026-05-10.md
OPIE_TOUCH_STATE_2026-05-09.md
patches/kernel-2.6.32/0012-sharpsl-apm-live-ac-status.patch
patches/kernel-2.6.32/0013-spitz-fix-ac-in-polarity.patch
patches/kernel-2.6.32/0015-sharpsl-pm-ac-sanity-via-max1111.patch
```

## USB state

USB network is not solved.

Important conclusion:

- Live `rmmod/insmod g_ether` is not a valid test on this PXA27x UDC.
- Test USB gadget modes only from clean boot with the desired module options.
- EEM enumerates on Mac/VM, but IP path failed in Zaurus→host TX direction.
- Non-EEM did not produce a useful Mac network interface.

See:

```text
OPIE_POWER_USB_STATE_2026-05-10.md
MEMORY.md
```

## Immediate next-session plan

1. Do not add more apps blindly. First stabilize the current menu.
2. Verify Opie is alive:

   ```bash
   sshpass -p zaurus ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null root@192.168.4.191 \
     'ps | grep -E "qpe|quicklauncher|qss|dropbear" | grep -v grep; tail -80 /var/log/opie-qpe.log'
   ```

3. Keep `appearance.desktop` disabled until debugged.
4. Fix icon aliases in the next SD/rootfs image using `make_opie_settings_delta.sh`.
5. Debug failing applets one by one from SSH, with Opie running:

   ```sh
   export QTDIR=/opt/QtPalmtop
   export QPEDIR=/opt/QtPalmtop
   export PATH=/opt/QtPalmtop/bin:$PATH
   export LD_LIBRARY_PATH=/opt/QtPalmtop/lib:$LD_LIBRARY_PATH
   LD_TRACE_LOADED_OBJECTS=1 /opt/QtPalmtop/bin/security
   ```

6. For crashy GUI apps, run under a wrapper that logs stdout/stderr and checks whether `qpe` exits.
7. Fix keymap before broad software testing; otherwise many apps are impossible to operate.
8. Fold only proven deltas into the SD image. Do not wholesale copy `opie-stage`, because it contains changed `libqte/libqpe` and experimental files.

