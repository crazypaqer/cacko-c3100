# OPIE / Power / USB state - 2026-05-10

## Live baseline before update

- Device reachable over Wi-Fi as `root@192.168.4.191`, password `zaurus`.
- Running kernel before reboot: `Linux zaurus 2.6.32 #37 PREEMPT Sat May 9 17:19:13 MSK 2026`.
- `/proc/apm` incorrectly reports AC offline even when charger is connected:
  `1.13 1.2 0x02 0x00 0x00 0x01 100% -1 ?`.
- Live kernel has no `sharp_char_shim` devices/proc nodes.
- Opie is running, touch and icons work, but console/network messages can still paint over the framebuffer on older rootfs startup scripts.

## Kernel fixes built

Source tree used: `/home/parallels/linux-2.6.32` on the Debian VM.

Artifacts:

- `built-modules/zImage-2.6.32-opie-acfix`
- `built-modules/modules-2.6.32-opie-acfix.tar.gz`
- `built-modules/config-2.6.32-opie-acfix`
- Build log: `build-logs/build-2.6.32-opie-acfix-20260510-115728.log`

Applied kernel patches:

- `patches/kernel-2.6.32/0012-sharpsl-apm-live-ac-status.patch`
- `patches/kernel-2.6.32/0013-spitz-fix-ac-in-polarity.patch`
- `patches/kernel-2.6.32/0014-build-sharp-char-shim.patch`

Expected after reboot into the new kernel:

- `/proc/apm` should report AC online while charger is connected.
- `/sys/devices/platform/sharpsl-pm/ac_online` should exist and show `1` on AC.
- `/dev/sharp_*`, `/proc/apm_bp`, `/proc/apm_bios`, and `/proc/driver/battery/chg_status` should exist from `sharp_char_shim`.

## Live update installed

Installed on Zaurus over Wi-Fi:

- Rootfs update from `codex-builds/update-opie-acfix-eem-20260510-114523.tgz`
- New boot kernel copied to `/mnt/boot/zImage-2632` and `/mnt/boot/boot/zImage-2632`
- Current boot menu still points to `/zImage-2632`

Clean rebuilt package for future use:

- `codex-builds/update-opie-acfix-eem-clean-20260510-120208.tgz`

Cleanup:

- Removed macOS AppleDouble `._*` files created by the first tar extraction.
- Fixed ownership on kernel, modules, and helper scripts to `root:root`.
- Set Zaurus system time from Mac time during the session.

## USB EEM test prep

macOS has a native `AppleUSBEEM.kext` matching USB CDC EEM:

- Interface class `0x02`
- Subclass `0x0c`
- Protocol `0x07`

The current 2.6.32 config has:

- `CONFIG_USB_ETH=m`
- `CONFIG_USB_ETH_EEM=y`
- `CONFIG_USB_ETH_RNDIS` disabled
- `CONFIG_USB_FILE_STORAGE=m`
- `CONFIG_USB_G_SERIAL=m`

Helper scripts installed:

- `/usr/local/sbin/usb-eem`
- `/usr/local/sbin/usb-gadget-off`

Important: test EEM only after ejecting/unmounting the Zaurus USB storage from macOS, because `usb-eem` unloads `g_file_storage` and loads `g_ether use_eem=1`.

Suggested test flow after reboot:

```sh
/usr/local/sbin/usb-gadget-off
/usr/local/sbin/usb-eem
```

Then on macOS check whether a new EEM USB network interface appears and assign:

- Mac: `192.168.7.1/24`
- Zaurus: `192.168.7.2/24`

## Known remaining issues

- Need reboot to actually test the new kernel fixes.
- Screen/system blank may be suspend or PM hang, not just backlight: Wi-Fi disappears at the same time.
- Logs before reboot did not show a final panic/oops; root cause still open.
- `g_file_storage` is still loaded by the current boot path and exposes `/dev/sda` over USB.
- The live `/root/autowifi.sh` has been replaced with a quiet version for next boot; current boot already ran the older noisy version.
