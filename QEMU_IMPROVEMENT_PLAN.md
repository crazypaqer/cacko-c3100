# QEMU Zaurus SL-C3100 Hardware Improvement Plan

**Goal:** improve QEMU borzoi emulation so stock Cacko + close-to-stock kernel runs without machine-specific kernel hacks.

**Build env:** Debian 12 ARM64 VM (parallels@10.211.55.4). Source: `apt-get source qemu` → `/tmp/qemu-7.2+dfsg/` (matches installed `qemu-system-arm 7.2+dfsg-7+deb12u18`).

---

## Audit results (what borzoi actually has in QEMU 7.2)

Inspected `/tmp/qemu-7.2+dfsg/hw/arm/spitz.c` and friends. Surprising finding: **most of the "phase 1" hardware is already implemented.**

| Component                 | Plan said                  | Reality                                                                                              |
| ------------------------- | -------------------------- | ---------------------------------------------------------------------------------------------------- |
| Battery ADC               | "Add MAX1137 on I²C 0x20"  | **MAX1111 already on SPI** (real C3100 wiring). `spitz.c:730`. BATT_VOLT=0xd0 (~4.0V), ACIN=0x80     |
| WM8750 audio              | implicit                   | already on I²C `spitz.c:785`                                                                         |
| pxa2xx MMC/SD             | "needs wiring to -drive"   | **already wired** via `pxa2xx_mmci_handlers` `spitz.c:952`, takes standard `-sd …`                   |
| SL NAND (boot flash)      | "phase 4 — TC6393XB NAND"  | **already there** as `TYPE_SL_NAND` (Samsung NAND) `spitz.c:83`. Borzoi uses 1024M flash             |
| CF microdrive             | "phase 5 — TC6393XB CF"    | **already there** as PXA PCMCIA + dscm1xxxx in slot 0, takes `-hda` (`IF_IDE`)                       |
| TC6393XB                  | "missing — phases 4 & 5"   | exists in tree (`hw/display/tc6393xb.c`) but **borzoi hardware doesn't have one** — only akita/tosa  |
| Scoop GPIO chips          | not mentioned              | already wired: scoop0 @0x10800000, scoop1 @0x08800040                                                |
| ADS7846 touchscreen       | not mentioned              | already wired on SPI                                                                                 |
| Sharp keyboard matrix     | not mentioned              | already wired                                                                                        |

**True remaining QEMU gaps for borzoi (small):**
- No backlight model (`corgi-bl`) — kernel writes to scoop GPIO, ignored. Cosmetic.
- No vibrator/buzzer — `sharp_buz` ioctl path. Cosmetic.
- No suspend/resume hooks — APM "suspend" via PXA OS regs.
- LED control — ignored by scoop. Cosmetic.

**The actual Cacko launch blockers (per `qpe-qemu-launch-blocked.md`) are kernel-side, not QEMU-side:**
1. Cacko qpe calls Sharp-only ioctl `_IO('A', 0xcb)` on `/dev/apm_bios` → 2.6.32 mainline `apm-emulation.c` returns EINVAL. **Kernel patch needed, not a QEMU change.**
2. Qt/E 2.3.2 uses Sharp 2.4 fbdev ioctls (rotation, blank) that mainline pxafb doesn't expose. **Kernel patch needed.**

So the original 5-phase plan as written would not unblock qpe. Re-scoping below.

---

## Revised phases

### Phase 1 (revised): Battery / APM tuning + diagnostic baseline

**Why revised:** MAX1111 already exists. The question is whether values reach Cacko's battery driver, and whether bumping them improves anything observable.

Sub-tasks:
1. **Bump `SPITZ_BATTERY_VOLT` 0xd0 → 0xf0** (~4.7V, "fully charged + ACIN") so any Cacko-side guard that demands very-high battery before launching qpe passes.
2. **Verify the kernel reads MAX1111 at all** — boot 2.6.32-pata, check `/proc/apm` and `cat /sys/class/power_supply/sharpsl-bat/voltage_now`. If those show 0xd0/0xf0 → wiring works.
3. Build patched qemu-system-arm at `/tmp/qemu-patched/`, smoke-test borzoi machine boots same as stock.

**Success criterion:** patched QEMU boots Cacko to login, `/proc/apm` reports >95%.

Patch path: `~/Downloads/cacko-c3100/patches/qemu/0001-borzoi-battery-fully-charged.patch`

---

### Phase 2 (revised): SD card command-line wiring

`pxa2xx_mmci_handlers` is already called, but borzoi's `qemu-system-arm -sd …` path needs verification — does the SDBus pick up `-drive if=sd,file=…` in the existing init? Mostly a docs / smoke test. Also check that WP/CD GPIOs get the right level on insert.

**Success criterion:** Cacko mounts an `mmcblk0p1` SD image we attach via `-drive if=sd,…`.

---

### Phase 3 (real gap): Sharp APM ioctl shim — *kernel-side, not QEMU*

Re-scoped because no QEMU change can fix it. Add to `arch/arm/mach-pxa/apm-emulation-sharp.c` (or apm_emulation patch) the Sharp ioctls qpe needs:
- `APM_IOC_BATTERY_BACKUP` (`_IO('A', 0xcb)`) → return 100% backup
- Charging state ioctls

**Path:** `~/Downloads/cacko-c3100/patches/kernel-2.6.32/sharp-apm-shim.patch`

---

### Phase 4 (real gap): Sharp framebuffer ioctl shim — *kernel-side*

In `drivers/video/pxafb.c` add Sharp ioctls so Qt/E 2.3.2 doesn't bail:
- Rotation (Sharp `FBIO_…`)
- Blank/unblank with Sharp parameters

**Path:** `~/Downloads/cacko-c3100/patches/kernel-2.6.32/sharp-pxafb-shim.patch`

---

### Phase 5 (optional QEMU polish): Scoop LED + backlight wiring

Cosmetic — make `cat /sys/class/leds/spitz:amber:charge/brightness` actually drive a flag in QEMU monitor. Useful for screen recording demos, not required for boot.

---

## Build & test

```bash
cd /tmp/qemu-7.2+dfsg
./configure --target-list=arm-softmmu --enable-debug --disable-docs \
            --prefix=/tmp/qemu-patched
make -j$(nproc)
# binary: /tmp/qemu-7.2+dfsg/build/qemu-system-arm
```

## Status

- [x] Source extracted, build env audited
- [x] Plan rewritten against reality
- [ ] Phase 1: battery bump patch + build + smoke
- [ ] Phase 2: SD `-drive` path verification
- [ ] Phase 3: kernel APM ioctl shim (real blocker for qpe)
- [ ] Phase 4: kernel pxafb ioctl shim (real blocker for qpe)
