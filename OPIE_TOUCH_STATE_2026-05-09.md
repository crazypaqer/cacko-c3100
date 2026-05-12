# Opie Touch State - 2026-05-09

## Confirmed

- Zaurus is running `Linux zaurus 2.6.32 #37 PREEMPT Sat May 9 17:19:13 MSK 2026 armv5tel`.
- Input layout on this build:
  - `/dev/input/event0` = `matrix-keypad`
  - `/dev/input/event1` = `ADS7846 Touchscreen`
- Qt/Embedded 2.3.10 was rebuilt with `QT_QWS_TSLIB`.
- The rebuilt `libqte.so.2.3.10` links against the old target runtime, not Debian 12:
  - `GLIBC_2.4`
  - `CXXABI_1.3`
  - `GLIBCXX_3.4`
  - `NEEDED libts-0.0.so.0`
- `QWS_MOUSE_PROTO=TPanel` is the correct Qt/Embedded 2.3 protocol name. `Tslib:/dev/input/event1` is not recognized by this Qt tree.

## Touch Fix

The stock tslib 1.0 `input.so` rejects the 2.6.32 ADS7846 event node:

```text
selected device is not a touchscreen I understand
```

Root cause: old `plugins/input-raw.c` has fragile `EVIOCGBIT()` validation and does not work reliably with the 2.6.32 event format.

Implemented a custom raw module:

```text
tools/tslib-ads7846/ads7846-raw.c
codex-builds/tslib-ads7846/ads7846.so
opie-stage/usr/lib/ts0/ads7846.so
```

Runtime config:

```text
/etc/ts.conf:
module_raw ads7846
module pthres pmin=1
module variance delta=30
module dejitter delta=100
module linear
```

Live smoke test passed:

```text
TSLIB_TSDEVICE=/dev/input/event1 \
TSLIB_PLUGINDIR=/usr/lib/ts0 \
TSLIB_CONFFILE=/etc/ts.conf \
TSLIB_CALIBFILE=/etc/pointercal \
timeout 10 ts_print_raw
```

It produced real raw samples with pressure and pen-up events, e.g.:

```text
11308.171184:   1645   2890    425
11308.260042:   1591   2897      0
```

## Opie Runtime State

Clean launch now keeps one `qpe` process alive:

```text
/opt/QtPalmtop/bin/qpe -nodaemon -terminal 2
```

Remaining warnings:

```text
opiebluetoothd process did not start
quicklauncher stopped
Sound server process did not start
```

The current staged `/opt/QtPalmtop/bin` contains only `qpe`; `quicklauncher`, `qss`, and `opiebluetoothd` are not installed yet. These are now the next Opie userspace packaging gaps, not the touchscreen blocker.

## Launcher Fix - 2026-05-10

Root cause of the "Documents only" launcher was missing `OPIEDIR`.
`QPEApplication::qpeDir()` falls back to `../` when `OPIEDIR` is absent, so
`qpe` scanned `../apps` from `/home/zaurus` and found zero applications.

Fixed in:

```text
opie-stage/opt/QtPalmtop/qpe.sh
```

by exporting:

```text
OPIEDIR=/opt/QtPalmtop
QPEDIR=/opt/QtPalmtop
QTDIR=/opt/QtPalmtop
```

Live verification after the fix:

```text
inserting Documents at -1
inserting 1Pim at 0
inserting Applications at 1
inserting Examples at 2
inserting Games at 3
inserting Opie-SH at 4
inserting Python at 5
inserting Settings at 6
inserting Unsupported at 7
```

## Application Packaging Gap - 2026-05-10

After the launcher started seeing `/opt/QtPalmtop/apps`, it exposed another
packaging bug: there were 127 `.desktop` launchers, but only two matching
executables were actually installed:

```text
/opt/QtPalmtop/bin/calculator
/opt/QtPalmtop/bin/calibrate
```

Trying to launch missing apps produced:

```text
Could not locate application <name>
```

On the live Zaurus this was temporarily fixed reversibly by moving missing
`.desktop` files under:

```text
/opt/QtPalmtop/apps/.disabled-missing/
```

The visible launcher now contains only working entries until the remaining
Opie binaries are built and deployed.

## Console Overlay Fix - 2026-05-10

The text console was drawing over QPE because the kernel command line uses
`console=tty1`, `/proc/sys/kernel/printk` was `7 4 1 7`, and `/etc/inittab`
respawned a getty on `tty1`.

Live mitigation:

```text
echo "1 4 1 7" > /proc/sys/kernel/printk
dmesg -n 1
disable tty1 getty in /etc/inittab
telinit q
```

Staged mitigation:

```text
opie-stage/etc/inittab
opie-stage/opt/QtPalmtop/qpe.sh
```

`qpe.sh` also hides the fbcon cursor on `/dev/tty1` with `setterm -cursor off`.
This is needed even after disabling tty1 getty because the active framebuffer
console cursor can keep blinking over Qt/Embedded.

Future kernel/boot config should remove high debug logging and avoid
`console=tty1` for GUI boot entries.

## Opie Scale Fix - 2026-05-10

The launcher was too small on the VGA panel. Runtime and staged settings now
raise the base Qt font and icon sizes:

```text
opie-stage/home/zaurus/Settings/qpe.conf
FontSize = 18
SmallIconSize = 24
BigIconSize = 48
useBigPixmaps = 1
```

Launcher tabs are also forced to two columns with a larger icon-label font:

```text
opie-stage/home/zaurus/Settings/Launcher.conf
Columns = 2
Font = helvetica,18,50,0
```

## Opie Initial Content - 2026-05-10

Taskbar applets were built in the Debian ARM chroot and deployed to both the
live Zaurus and `opie-stage`:

```text
libbatteryapplet.so
libclipboardapplet.so
libclockapplet.so
libvolumeapplet.so
libaboutapplet.so
libhomeapplet.so
librestartapplet2.so
librotateapplet.so
```

The default taskbar currently enables the useful status applets:

```text
opie-stage/home/zaurus/Settings/Taskbar.conf
```

The first additional working settings apps were also built and staged:

```text
/opt/QtPalmtop/bin/light-and-power
/opt/QtPalmtop/bin/buttonsettings
/opt/QtPalmtop/bin/systemtime
```

Visible launcher entries now include:

```text
Applications/Calculator
Settings/Recalibrate
Settings/Light & Power
Settings/Button
Settings/Date/Time
```

Several larger Opie applications still fail to build because our current
minimal Opie header install lacks parts of `opie2/` such as `ofileselector.h`,
`ofiledialog.h`, `ocolorbutton.h`, `opimmainwindow.h`, and `todayplugininterface.h`.
This is a build-system completeness issue, not a runtime/touch issue.

## Suspend Mitigation

Opie reads `Dim`, `LightOff`, and `Suspend` from `apm.conf`, not the older `Interval*` keys that were present before.

Staged and deployed:

```text
opie-stage/home/zaurus/Settings/apm.conf
```

with:

```text
[Battery]
Dim = 0
LightOff = 0
Suspend = 0

[AC]
Dim = 0
LightOff = 0
Suspend = 0
```

This disables Opie's automatic suspend while kernel PM is still unsafe.

## Build Helpers Added

```text
build_qte_tslib_in_vm.sh
build_ads7846_tslib_module_in_vm.sh
tools/tslib-compat/tslib.h
tools/tslib-ads7846/ads7846-raw.c
```

`build_qte_tslib_in_vm.sh` deliberately links Qt against libraries from `opie-stage`/Zaurus so the result stays compatible with Debian 6 armel.

## Next Work

1. Fix the Opie build header/install path so apps using missing `opie2/*` UI headers compile.
2. Build/deploy terminal, text editor, system info, and PIM apps.
3. Keep `.desktop` files disabled until the matching executable is present.
4. Package/install `quicklauncher`, `qss`, and optionally `opiebluetoothd` into `opie-stage`.
5. Rebuild kernel or boot config with fbcon away from GUI VT.
6. Replace the temporary suspend mitigation with a safe Zaurus-specific PM path after resume/storage bugs are solved.
