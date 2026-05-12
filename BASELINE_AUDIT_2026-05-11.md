# Baseline Audit - 2026-05-11

This file records the promoted working baseline and the first audit of useful
later work that is not guaranteed to be inside that baseline yet.

## Promoted Baseline

Use this image as the base for future firmware work:

```text
codex-builds/current-sd-2632-opie-knownworking-netfix-autostart-20260511.img.gz
md5: f3348d08c30b837a63b8db0fba64bb1a
```

The matching raw image currently has a misleading historical name:

```text
codex-builds/current-sd-2632-opie-knownworking-netfix-noopie-20260511.img
```

Despite the `noopie` name and stale build-flavor marker, inspection confirms the
rootfs has the appliance `rc.local` that starts Wi-Fi first and then Opie unless
`/etc/opie-disable-autostart` exists.

## Baseline Image Inspection

Inspected through the Debian VM by mounting partition 2 read-only.

Confirmed files:

```text
/usr/sbin/dropbear
/root/autowifi.sh
/etc/rc.local
/etc/ts.conf
/etc/pointercal
/usr/lib/libts-0.0.so.0 -> libts-0.0.so.0.1.1
```

Touch config in the image:

```text
/etc/ts.conf:
module_raw ads7846

/etc/pointercal:
-67 -8967 34273256 12191 55 -2364452 65536
```

The stale SysV `rc.local` duplicates are normalized. These files have the same
md5 and start with the current appliance boot path:

```text
/etc/init.d/rc.local
/etc/rc2.d/S03rc.local
/etc/rc2.d/S99rc.local
md5: 67fc7f414e372f977b7eb08fd4fb4fde
```

Important md5 values inside the baseline:

```text
/opt/QtPalmtop/bin/qpe                    d062e06905c0a362a1210c91d3e52a7a
/opt/QtPalmtop/lib/libqte.so.2.3.10       263c16989b36af89375dad67ccdfc374
/opt/QtPalmtop/lib/libqpe.so.1.5.0        57499e45b8bc85c54176672469deba64
/lib/modules/2.6.32/.../hostap_cs.ko      9ddf42adf34404df1dfda6061a9447db
```

Baseline launcher entries currently present: 13 `.desktop` files.

```text
1Pim/addressbook.desktop
1Pim/opie-notes.desktop
1Pim/osearch.desktop
Applications/calculator.desktop
Applications/clock.desktop
Applications/embeddedkonsole.desktop
Applications/helpbrowser.desktop
Applications/textedit.desktop
Opie-SH/opie-sh.desktop
Settings/buttonsettings.desktop
Settings/calibrate.desktop
Settings/light-and-power.desktop
Settings/systemtime.desktop
```

## Known Working Behavior To Preserve

- Kernel line: `Linux zaurus 2.6.32 #39 PREEMPT Sun May 10 11:58:29 MSK 2026 armv5tel`.
- Wi-Fi comes up on `wlan0` against open `Home_guest`.
- Remote access is Dropbear, `root` / `zaurus`, ports `22` and `2222`.
- OpenSSH SysV startup is disabled; do not re-enable it until its `Permission denied`
  failure is understood.
- `autowifi.sh` is the single owner of `wlan0`, `wpa_supplicant`, `dhclient`, and
  Dropbear.
- Opie is started from `/etc/rc.local` after `/var/run/autowifi.done`.
- `hostap: please compile with -fno-common` is fixed in the baseline module set.

## Differences From Current Staging

Current `opie-stage` is ahead of the baseline and must not be blindly packed over
the image.

Current staging md5 values:

```text
opie-stage/opt/QtPalmtop/bin/qpe              d062e06905c0a362a1210c91d3e52a7a
opie-stage/opt/QtPalmtop/lib/libqte.so.2.3.10 253a5a494cdcadee83e00aef84a05103
opie-stage/opt/QtPalmtop/lib/libqpe.so.1.5.0  e4ff024d75d4cb5c9cd7ed2b955d7949
```

So `qpe` matches, but `libqte` and `libqpe` differ. These may contain useful
later input/power fixes, but they need a controlled delta and hardware test.

Current staging has 29 `.desktop` entries. The following entries are in staging
but not in the promoted baseline:

```text
Applications/sysinfo.desktop
Opie-SH/diskfree.desktop
Opie-SH/filesystem_mounter.desktop
Opie-SH/hostlist.desktop
Opie-SH/killproc.desktop
Opie-SH/launcher_refresh.desktop
Opie-SH/logviewer.desktop
Opie-SH/service_manager.desktop
Settings/appearance.desktop
Settings/doctab.desktop
Settings/language.desktop
Settings/launchersettings.desktop
Settings/mediummount.desktop
Settings/security.desktop
Settings/sound.desktop
Settings/sysinfo.desktop
```

These are good candidates for the next app-fill delta, but each launcher entry
should only be enabled if its binary and shared libraries are present and it
does not crash QPE.

## Candidate Useful Fixes Not Yet Proven In Baseline

### 1. Newer `libqte` / keyboard work

Source notes: `OPIE_INPUT_QT_PROGRESS_2026-05-10.md`.

Likely useful:

- better evdev key mapping;
- `OK` key activation;
- more Zaurus hard keys;
- tslib-backed pointer path.

Risk:

- baseline already has a known working `libqte` md5 `263c...`;
- staging has a different `libqte` md5 `253a...`;
- touch/key regressions have been observed in this area.

Next action:

- build a small `libqte/libqpe only` delta;
- before making it baseline, test touch calibration, OK key, text input, app launch.

### 2. Additional Opie apps and settings panels

Source scripts:

```text
build_opie_more_apps_in_vm.sh
build_opie_settings_bundle_in_vm.sh
build_opie_system_tools_in_vm.sh
stage_opie_system_utilities.sh
```

Likely useful:

- Appearance, Launcher Settings, Sound, Security, Language, DocTab, MediumMount;
- system helper scripts under Opie-SH.

Risk:

- some old app builds were intentionally not staged earlier because they crashed
  or had missing dependencies;
- application set changes can make launcher look better while hiding broken
  executables.

Next action:

- make a launcher/app delta separate from `libqte`;
- test opening every visible icon once.

### 3. PM / AC / brightness work

Source notes:

```text
OPIE_POWER_USB_STATE_2026-05-10.md
patches/kernel-2.6.32/0012-sharpsl-apm-live-ac-status.patch
patches/kernel-2.6.32/0013-spitz-fix-ac-in-polarity.patch
patches/kernel-2.6.32/0015-sharpsl-pm-ac-sanity-via-max1111.patch
```

Current user-visible symptoms:

- battery icon can flip color while AC is connected;
- brightness changes periodically;
- screen/system blanking or suspend is still not reliable.

Decision:

- do not add a fake userspace "always AC" hack;
- keep this as kernel/PM work.

Next action:

- compare current baseline kernel modules/config with the latest PM patch state;
- build/test only after input and remote access are stable.

### 4. Framebuffer console cleanup

Source notes: `OPIE_INPUT_QT_PROGRESS_2026-05-10.md`.

Likely useful:

- keep console text from painting over Opie;
- stop cursor/log remnants under QPE.

Risk:

- hiding console too early makes recovery harder when network is down.

Next action:

- keep `qpe-launch-host.sh` framebuffer cleanup in Opie path;
- do not switch production boot to serial-only until Wi-Fi/Dropbear is confirmed
  on that exact image.

### 5. Faster testing without rewriting full SD

Current pain:

- full 2.3 GB images are slow to write.

Existing useful direction:

- small Opie deltas via `make_opie_delta.sh`;
- live SSH updates when Wi-Fi works;
- SD update packs for kernel/rootfs deltas.

Next action:

- standardize two workflows:
  - live delta over Dropbear for Opie/userspace;
  - small boot-partition update for kernel-only testing.

### 6. NAND installer / direct boot

Source notes:

```text
NAND_BOOT_INSTALLER_STATUS.md
DIRECT_NAND_BOOT_PLAN.md
```

Current decision:

- kexecboot is still development boot manager;
- final product should boot directly like Cacko, but direct NAND is not ready.

Useful but not baseline:

- Cacko-style updater pack exists;
- direct slim/modular kernels fit the Sharp kernel window;
- direct boot and installer still need recovery-safe hardware testing.

Next action:

- keep installer work separate from Opie baseline;
- do not mix KSAFE/NAND images into the working Opie SD baseline.

## Safe Import Order

1. Preserve and duplicate the promoted baseline image before each change.
2. Create a `baseline-plus-input` delta with only `libqte/libqpe` and touch/key
   config. Test touch, OK, arrows, text, app launch.
3. Create a `baseline-plus-apps` delta with additional `.desktop` entries and
   binaries. Test every icon.
4. Create a `baseline-plus-fbclean` delta if console still paints over Opie.
5. Only then touch PM/AC/suspend kernel work.
6. Keep NAND installer/direct boot as a separate track.

## Immediate Guardrails

- Do not rebuild future images from the current `opie-stage` wholesale.
- Do not re-enable OpenSSH SysV service.
- Do not use KSAFE/NAND images as Opie UI baseline.
- Do not overwrite the promoted image name unless the replacement was tested on
  real hardware.
