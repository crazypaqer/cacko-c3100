# Opie USB / PM progress - 2026-05-11

## Live baseline

- Device is reachable over Wi-Fi as `root@192.168.4.191`, password `zaurus`.
- Running kernel:
  `Linux zaurus 2.6.32 #39 PREEMPT Sun May 10 11:58:29 MSK 2026 armv5tel`.
- `qpe`, `quicklauncher`, `wpa_supplicant` and `dropbear` are alive after the latest live delta.
- `embeddedkonsole`, `Shutdown`, `Reboot`, and the new `networksettings2` / `USB Mode` assets are installed in the live rootfs.

## PM observations

Live PM state:

```text
/sys/devices/platform/sharpsl-pm/ac_online = 1
/sys/devices/platform/sharpsl-pm/battery_percentage = 100
/sys/power/state = mem
/sys/class/leds = spitz:amber:charge, spitz:green:hddactivity
```

Interpretation:

- The kernel PM path exposes suspend-to-RAM via `mem`.
- Charging / HDD LEDs are present via sysfs and can be driven from userspace or kernel triggers.
- `light-and-power` already exists as a native Opie settings app and remains the main PM UI.
- `libsuspendapplet.so` is now staged and installed so suspend is available as a menu applet path, but suspend/resume itself still needs cautious live validation.

## USB device-side findings

Confirmed on the live 2.6.32 system:

- `g_ether`, `g_serial`, and `g_file_storage` all load successfully.
- USB gadget mode can be changed online without reboot while keeping Wi-Fi SSH alive.
- Confirmed hot-switches:
  - `g_ether -> off`
  - `off -> ecm`
  - earlier in this session: `g_ether -> g_serial -> g_ether`
  - earlier in this session: `g_ether -> g_file_storage -> g_ether`

Implemented control path:

- New runtime helper: `/usr/local/sbin/usb-gadget-apply`
- New persistent config: `/etc/default/zaurus-usb-gadget`
- New Opie UI entry: `Settings -> USB Mode`
- Boot-time USB gadget no longer depends on `g_ether` being hardcoded in `/etc/modules`

Configured boot default now:

```text
USB_GADGET_BOOT_MODE=off
```

This is deliberate:

- it removes the hidden early gadget side effect during boot;
- it gives `Opie` one explicit place to control USB mode;
- it should reduce the “Mac saw something earlier, now it does not” confusion caused by a mode being preloaded before the host session is ready.

## macOS host-side findings

Current host-side observation from this Mac:

- after switching the Zaurus live gadget to `ecm`, macOS still did not expose a working active link;
- `networksetup -listallhardwareports` shows extra Ethernet adapters (`en7`, `en10`, `en11`), but they remain `inactive`;
- `IOUSB` inspection showed the Mac host controllers but no cleanly enumerated attached Zaurus USB device tree at the time of testing.

Current interpretation:

- the Zaurus gadget side is working and is not the blocker for mode switching;
- the unstable part is host attachment / re-enumeration / physical session on macOS;
- likely causes now are cable, port role, or host attach timing rather than “the kernel cannot switch gadget modes”.

## Low-level serial / UDC findings

Additional live tests with `g_serial` narrowed the problem further:

- `g_serial` loads successfully and creates `/dev/ttyGS0`.
- The device-side controller is present as `pxa27x-udc`.
- Even after unloading `ohci_hcd` and reloading `g_serial`, `/proc/interrupts` still shows:

```text
11:          0          SC  pxa27x_udc
```

- `dmesg` shows `g_serial gadget: g_serial ready`, but no new host-driven reset / enumeration events arrive afterwards.

Interpretation:

- this is not just a `g_serial` userspace or module-selection problem;
- the gadget stack is alive, but the device controller is not seeing any low-level attach/enumeration activity from the host;
- unloading `ohci_hcd` alone is not enough to recover device mode once the board starts from the current kexec path.

Most likely explanation now:

- we are hitting the old Spitz/PXA27x issue again: the board boots in a host-like or otherwise incomplete USB transceiver state after kexec;
- `gpio_pullup` registration is already fixed, but the full cold-boot-style UDC bring-up sequence still is not reproduced reliably from the current live path;
- live `rmmod` / `insmod` switching should not be treated as proof that USB device mode is really reattached electrically.

## Opie integration state

Installed in the live tree:

```text
/opt/QtPalmtop/bin/networksettings2
/opt/QtPalmtop/bin/zaurus-usb-mode.sh
/opt/QtPalmtop/apps/Settings/networksettings2.desktop
/opt/QtPalmtop/apps/Settings/usb-mode.desktop
/opt/QtPalmtop/apps/Opie-SH/opie-sh-wavelanchooser.desktop
/opt/QtPalmtop/plugins/applets/libsuspendapplet.so*
```

Known remaining polish gaps from `opie-qpe.log`:

- missing `BigBusy`
- missing `UnknownDocument`
- missing top-level `opie-sh` icon alias
- missing bluetooth daemon / plugin path

## Next steps

1. Reboot once into the new rootfs overlay so the new USB boot default fully replaces the old `g_ether` autoload path.
2. Re-test `USB Mode` from Opie and confirm the user-facing menu flow.
3. Test gadget enumeration only from a clean boot with the desired USB mode preconfigured and the host cable attached in advance.
4. If that still fails intermittently, the next fix should be kernel-side: an explicit UDC reset / pullup / transceiver re-init hook for the kexec path.
5. Validate suspend/resume only after deciding the safe wake path and expected console/Opie handoff behavior.
6. Continue Cacko 1.23 visual parity by cleaning the remaining resource alias warnings and launcher polish.
