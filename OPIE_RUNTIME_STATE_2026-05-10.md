# Opie Runtime State - 2026-05-10 / 2026-05-11 Baseline

## Live Device

- Device: Sharp Zaurus SL-C3100 / Borzoi.
- Kernel: `Linux zaurus 2.6.32 #39 PREEMPT Sun May 10 11:58:29 MSK 2026 armv5tel`.
- Rootfs: SD `mmcblk0p2`, ext2.
- Network: Wi-Fi `wlan0` is up on `192.168.4.191`.
- Remote access: Dropbear works on TCP `22` and `2222`, password `zaurus`.
- OpenSSH SysV service is disabled because it fails with `ssh: Permission
  denied`; Dropbear is the supported access path.

## Current Working Baseline - 2026-05-11

- Promoted baseline image:
  `codex-builds/current-sd-2632-opie-knownworking-netfix-autostart-20260511.img.gz`.
- Image md5: `f3348d08c30b837a63b8db0fba64bb1a`.
- Based on the knownworking #39 kernel/userspace line, with network and Opie
  startup scripts cleaned up.
- Confirmed on real hardware:
  - Wi-Fi `wlan0` associates and DHCP/static fallback leaves `192.168.4.191`.
  - Dropbear accepts `root` / `zaurus` on port `2222`; netstat shows the same
    Dropbear process listening on `22` and `2222`.
  - `qpe` starts and stays alive as `/opt/QtPalmtop/bin/qpe -nodaemon`.
  - Launcher builds tabs/applets after startup.
  - Network remains alive while Opie is running.

### 2026-05-11 Fixes In Baseline

- Root cause of accidental black screen: stale plain-file copies of old
  `rc.local` existed at `/etc/init.d/rc.local` and
  `/etc/rc[2-5].d/S03rc.local` / `S99rc.local`; those old copies still
  launched `qpe-launch-host`, cleared fb0, and bypassed the rescue gating.
- Startup ownership is now explicit:
  - `/root/autowifi.sh` owns Wi-Fi, `wpa_supplicant`, `dhclient`, and Dropbear.
  - `/etc/rc.local` starts Opie after `/var/run/autowifi.done`.
  - `/etc/opie-disable-autostart` is the rescue switch; there is no permanent
    no-Opie baseline now.
- Dropbear binaries are present in the rootfs:
  `/usr/sbin/dropbear`, `/usr/bin/dropbearkey`, `/usr/bin/dbclient`,
  `/usr/bin/dropbearconvert`.
- Old OpenSSH is disabled with `/etc/ssh/sshd_not_to_be_run` and no runlevel
  `S*ssh` symlinks.
- `/etc/network/interfaces` no longer has `allow-hotplug wlan0`; `wlan0` is
  manual so ifupdown does not race `autowifi`.
- Touchscreen startup config fixed:
  - `/etc/ts.conf` is now only `module_raw ads7846`.
  - `/etc/pointercal` is present:
    `-67 -8967 34273256 12191 55 -2364452 65536`.
  - `/usr/lib/libts-0.0.so.0` symlinks to `libts-0.0.so.0.1.1`.
- The previous qpe error
  `libts-0.0.so.0: cannot open shared object file` is fixed.
- The previous touchscreen error
  `Couldnt load module pthres / Cannot configure touchscreen` is fixed by the
  minimal tslib config.

### Baseline Caveats / Next Verification

- User reported Opie starts but touch still needs physical verification. If
  touches are still offset/nonresponsive, next work is coordinate transform /
  `ads7846.so` / calibration, not network.
- Need audit later experimental artifacts and port useful fixes not included in
  this baseline.
- Candidate items to audit:
  - latest keyboard hard-key mappings;
  - additional Opie application bundles and `.desktop` entries;
  - PM/AC and brightness behaviour;
  - framebuffer console cleanup and production boot cmdline;
  - faster no-SD-rewrite test workflow;
  - NAND installer/direct boot work.

## Known-Good Boot Baseline

- Confirmed bootable SD image on real hardware: `codex-builds/current-sd-2632-opie-acfix-20260510.img.gz`.
- Boot entry: `Debian armel + 2.6.32-opie-acfix (#39)`.
- Kernel payload inside the image: `/zImage-2632`.
- Source artifact used for that payload: `built-modules/zImage-2.6.32-opie-acfix`.
- Kernel md5: `3cfb9e5993dce8027c3b569a80c5dfb7`.
- This is the recovery/starting point for further work; do not replace it with `KSAFE` images unless a new path is explicitly verified on the device.
- Important: this boot baseline alone was later shown to still carry the old broken Wi-Fi module layer (`hostap: please compile with -fno-common`), so it is not the correct full-day userspace baseline.

## Known-Working Consolidated SD

- Consolidated SD image rebuilt from the last confirmed working live sequence:
  `codex-builds/current-sd-2632-opie-knownworking-20260510.img.gz`.
- Boot entry: `Debian armel + 2.6.32-opie-knownworking (#39)`.
- Kernel payload inside the image: `/zImage-2632`.
- Kernel md5: `3cfb9e5993dce8027c3b569a80c5dfb7`.
- Image md5: `4a5ab16972c977383bf8e41a253e73e7`.
- Verified after build by mounting the image and checking:
  - `hostap.ko` md5 = `b5eb2c90bf6d7c18948f183b123e45d2`
  - no stale `lib/modules/2.6.32/modules.*.bin` caches remain
- This is the SD image that should be written next when we want the last known working Wi-Fi/Opie day-state, not just a bootable kernel baseline.

## Fixed In This Iteration

- Touchscreen recalibration now succeeds again, and the stylus works after calibration.
- Hardware `OK` key now triggers in live testing after the updated `libqte` keyboard mapping.
- Added a working host-side framebuffer screenshot path:
  `capture_zaurus_fb.sh` captures `/dev/fb0` over SSH and converts it into PNG in the workspace.
- Rebuilt `libqte.so.2.3.10` successfully with the tslib mouse backend and the new Zaurus evdev keyboard patch.
- Updated staged `opie-stage/opt/QtPalmtop/lib/libqte.so.2.3.10` from `codex-builds/qte-tslib/libqte.so.2.3.10.tslib`.
- Built and installed a fresh live update: `codex-builds/opie-delta-20260510-170324.tgz`.
- Verified on-device that `/opt/QtPalmtop/lib/libqte.so.2.3.10` matches the rebuilt artifact by md5:
  `263c16989b36af89375dad67ccdfc374`.
- Confirmed post-install that `qpe` comes back up and stays alive (`pid 1910`), and `/var/log/opie-qpe.log` reaches the launcher/main-loop stage.
- Replaced broken module metadata and rebuilt modules without `SHN_COMMON`; `hostap_cs` now loads without `please compile with -fno-common`.
- Wi-Fi comes up with `wpa_supplicant -Dwext` against open `Home_guest` and DHCP binds to `192.168.4.191`.
- Removed AppleDouble `._*` files from live `/opt/QtPalmtop` and `/home/zaurus`; they must not be staged into future images.
- Fixed `make_opie_delta.sh` with `COPYFILE_DISABLE=1` so macOS no longer injects AppleDouble/xattr files into update tarballs.
- Switched `make_opie_delta.sh` to GNU tar when available, fixed archive ownership to `0/0`, and normalized mtimes to `2020-01-01` so old GNU tar on Zaurus extracts quietly.
- Fixed `/qpe-launch-host.sh` to kill stale `qpe` processes by `pidof qpe` + `kill`/`kill -9`, because `pkill`/`killall` were not reliable on this rootfs.
- Removed stale `/tmp/qtembedded-0` sockets before each Opie start.
- Delayed Opie startup from `rc.local` by 12 seconds so late SysV boot messages are less likely to paint over Qt/Embedded on `fb0`.
- Disabled console blanking/powersave in `/qpe-launch-host.sh` before starting Opie.
- Set live clock to `2026-05-10 14:01 MSK`.
- Built and staged additional working Opie binaries:
  - `quicklauncher`
  - `qss`
  - `helpbrowser`
  - `opie-notes`
  - `osearch`
- Intentionally did not stage `.desktop` entries for failed builds (`embeddedkonsole`, `textedit`, `clock`, `sysinfo`, `addressbook`, `datebook`, `todolist`) to avoid broken launcher icons.
- Added helper scripts:
  - `/usr/local/sbin/opie-restart`
  - `/usr/local/sbin/zaurus-status`
- Patched and rebuilt `libqpe.so.1.5.0`:
  - `PowerStatusManager` now prefers `/sys/devices/platform/sharpsl-pm/ac_online` and `battery_percentage`.
  - The legacy `libsysfs` power-supply reader is disabled for this build because the armel chroot lacks `sysfs/libsysfs.h` and the target kernel does not expose `/sys/class/power_supply`.

## Current Opie State

- One clean `qpe` process remains alive after the latest delta:
  - `/opt/QtPalmtop/bin/qpe -nodaemon`
- `qpe` owns TCP `4242/4243` and enters its main loop.
- Log shows launcher tabs and applets initialize:
  - Documents
  - 1Pim
  - Applications
  - Settings
  - battery / clipboard / clock / volume applets
- Live launcher entries now present:
  - Applications: Calculator, Help Browser
  - 1Pim: Notes, Search
  - Settings: Button, Date/Time, Light & Power, Recalibrate
- Expected warnings still present:
  - `opiebluetoothd process did not start`
  - `could not load IR plugin`
- `quicklauncher` now starts and registers as `QPE/QuickLauncher-*`.
- `qss` is installed; the latest log no longer shows `Sound server process did not start`.

## Current Hardware Snapshot

- Keyboard input: `/dev/input/event0`.
- Touchscreen: `/dev/input/event1`.
- Framebuffer: `/dev/fb0`.
- ALSA: `Spitz (WM8750)` card is registered.
- Battery reports 100%.
- AC detection is unstable at the kernel/APM-shim level, but Opie now has a direct `sharpsl-pm` reader:
  - `/sys/devices/platform/sharpsl-pm/ac_online = 1`
  - `/proc/apm` has been seen as both `0x03/0x08` and `0x00/0x01`; treat charger reporting as not fixed yet.

## Artifacts

- Live framebuffer screenshot examples:
  - `artifacts/zaurus-fb-20260510-172013/screen.png`
  - `artifacts/zaurus-fb-absbg-test/screen.png`
  - `artifacts/zaurus-fb-solidbg-test/screen.png`
- Cacko 1.23 compare report:
  `CACKO_123_COMPARE_2026-05-10.md`.
- Cacko 1.23 visual resource staging helper:
  `stage_cacko123_classic_pack.sh`.
- Safe stock-like visual preset helper:
  `apply_cacko123_classic_preset.sh`.
- Rebuilt Qt/E artifact with tslib + keyboard patch:
  `codex-builds/qte-tslib/libqte.so.2.3.10.tslib`.
- Latest clean compact live update:
  `codex-builds/opie-delta-20260510-170324.tgz`.
- Clean compact live update: `codex-builds/opie-delta-20260510-154411.tgz`.
- Rootfs repair overlay: `codex-builds/rootfs-repair-v2-20260510.tar.gz`.
- Additional app build output: `codex-builds/opie-more-apps-20260510-143644/`.
- Additional app build log: `codex-builds/opie-more-apps-build-20260510-143644.log`.

## Still Needs Work

- New focused handoff for the current input/Qt work is saved in
  `OPIE_INPUT_QT_PROGRESS_2026-05-10.md`.
  It records the Qt/E keyboard diagnosis, fbcon-over-Opie issue, touch reset
  helper, completed `libqte` rebuild/install, and the next physical-device test plan.
- Launcher background diagnostics were attempted with both image and solid-color
  settings, but the launcher viewport still renders white in framebuffer captures.
- Live display diagnosis now strongly suggests the visible white-line artifact is
  not inside `/dev/fb0`:
  - direct framebuffer screenshots stay clean
  - `overlay1` / `overlay2` are inactive (`0x0`, `bpp=0`)
  - `vtcon1` remains bound as `(M) frame buffer device`
  - live `/proc/cmdline` previously still contained `console=tty1 fbcon=rotate:1`
- Updated the active SD boot config on live `/dev/mmcblk0p1` (ext2) so the
  production Debian/Opie entries no longer pass `console=tty1` or
  `fbcon=rotate:1`; only shell/recovery entries retain framebuffer console.
- A Cacko 1.23-like visual preset is now staged locally:
  - imported stock wallpapers/color schemes/icons from `c8x0-rootfs.public.1.23`
  - active stage config points launcher tabs at `/opt/QtPalmtop/pics/wallpaper/cacko.png`
  - active stage icon mapping uses stock root icons for several system apps
  - old Sharp `ZStyle` / `ZDecoration` are still not enabled, by design, to avoid ABI/plugin mismatch
- `vtcon1` still appears bound on live hardware, so framebuffer console
  interference remains a plausible source of white-line display artifacts.
- Confirm on the physical screen that the new launcher tabs/icons are visible after reboot, not only after live `opie-restart`.
- Persist the OpenSSH-disable change in every image builder path, not only the live rootfs and repair overlay.
- Finish AC/charger detection so it is stable from boot, not only after settling.
- Suspend/resume is still unsafe and should remain disabled in Opie until kernel PM is fixed.
- USB gadget network is not active in this build; only host-side `ohci_hcd` is loaded.
- Opie packaging is still minimal. Next useful targets are Settings/System Info, terminal, text editor, calendar/contacts/todo, and a real network settings UI.
- Fix failed app builds:
  - `embeddedkonsole`: missing `opie2/ocolorpopupmenu.h`
  - `textedit`: unresolved `OFileDialog` symbols
  - `clock`, `sysinfo`, `addressbook`, `datebook`, `todo`: still need individual log triage
- Prepare a faster test workflow that avoids rewriting a full SD image for every rootfs tweak.
