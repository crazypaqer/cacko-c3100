# Opie apps / PM state - 2026-05-11

## Live device

- Device reachable over Wi-Fi as `root@192.168.4.191`, password `zaurus`.
- Running kernel during this update:
  `Linux zaurus 2.6.32 #39 PREEMPT Sun May 10 11:58:29 MSK 2026 armv5tel`.
- Opie processes stayed alive during the live update:
  `qpe`, `quicklauncher`, `qss`, `dropbear`.

## App build progress

Fresh Opie app build artifact:

```text
codex-builds/opie-more-apps-20260511-105856/
```

This build now includes the previously missing PIM apps:

```text
datebook
todolist
sysinfo
```

The missing build headers were added to `build_opie_more_apps_in_vm.sh`:

```text
libopie2/opieui/otimepickerbase.h
libopie2/opieui/otimepicker.h
libopie2/opiepim/ui/opimrecurrencebase.h
libopie2/opiepim/ui/opimrecurrencewidget.h
libopie2/opiepim/ui/oholidayplugin.h
libopie2/opiepim/ui/oholidayplugincfgwidget.h
libopie2/opiepim/ui/oholidaypluginif.h
```

## Live installed deltas

Installed over SSH, without replacing `qpe`, `libqte`, `qss`, or `quicklauncher`:

```text
codex-builds/opie-apps-delta-20260511-1100-pimfill.tgz
codex-builds/opie-settings-delta-20260511-1125-settings.tgz
```

The focused app delta adds:

```text
/opt/QtPalmtop/bin/datebook
/opt/QtPalmtop/bin/todolist
/opt/QtPalmtop/bin/sysinfo
/opt/QtPalmtop/apps/1Pim/datebook.desktop
/opt/QtPalmtop/apps/1Pim/todolist.desktop
/opt/QtPalmtop/apps/Applications/sysinfo.desktop
/opt/QtPalmtop/pics/datebook/
/opt/QtPalmtop/pics/todo/
/opt/QtPalmtop/pics/sysinfo/
```

The settings delta adds:

```text
appearance
doctab
language
launchersettings
mediummount
security
sound
qcop
```

with matching Settings `.desktop` entries and icons.

`qcop QPE/Launcher reload()` now works and triggered a launcher rescan.

## Runtime verification

Native `LD_TRACE_LOADED_OBJECTS=1` checks on the Zaurus showed no missing libraries for:

```text
datebook
todolist
sysinfo
appearance
doctab
language
launchersettings
mediummount
security
sound
qcop
```

Current launcher file count:

```text
23 .desktop entries under /opt/QtPalmtop/apps
```

## PM state

Current live PM snapshot:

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

- AC is now online through `sharpsl-pm/ac_online` and `/proc/apm`.
- The Sharp compatibility proc nodes still expose different legacy values.
- `chg_status=0` at full battery is not enough to infer AC offline; avoid userspace hacks that force permanent AC.
- `acin_voltage` sysfs node is still missing on kernel `#39`; patch `0015-sharpsl-pm-ac-sanity-via-max1111.patch` is not present in the currently booted kernel.

## PM plan

1. Keep Opie automatic suspend disabled until kernel suspend/resume is safe.
2. Build/test a kernel with `0015-sharpsl-pm-ac-sanity-via-max1111.patch` so we can log raw AC ADC voltage.
3. Compare AC/full-battery semantics against Cacko 2.4 before changing applet behavior.
4. Fix console-over-Opie properly by moving production GUI boot away from `console=tty1`, not by relying only on framebuffer clearing.
5. Revisit suspend only after SD/MMC resume and display resume are independently safe.

