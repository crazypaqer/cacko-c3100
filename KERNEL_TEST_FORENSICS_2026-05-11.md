# Kernel Test Forensics - 2026-05-11

## Summary

Bad test images `#43 vthandoff` and `cmdlineclean` were not built from a frozen
copy of the known-good `#39` source tree. They were assembled from:

- base SD image:
  `codex-builds/current-sd-2632-opie-live-stage-20260511-133116.img`
- rebuilt kernel from mutable VM tree:
  `/home/parallels/linux-2.6.32`
- rebuilt module set from the same mutable VM tree

So the SD base was good, but the replacement kernel and modules were not a
clean derivative of the proven `#39` line.

## What Was Used

### vthandoff image

- build script:
  [build_2632_opie_acfix_vthandoff_in_vm.sh](/Users/ivangirya/Downloads/cacko-c3100/build_2632_opie_acfix_vthandoff_in_vm.sh)
- image packer:
  [make_sd_133116_vthandoff_test_in_vm.sh](/Users/ivangirya/Downloads/cacko-c3100/make_sd_133116_vthandoff_test_in_vm.sh)
- kernel source tree:
  `/home/parallels/linux-2.6.32`
- base config:
  `built-modules/config-2.6.32-opie-acfix`
- replaced artifacts inside image:
  - `built-modules/zImage-2.6.32-opie-acfix-vthandoff`
  - `built-modules/modules-2.6.32-opie-acfix-vthandoff.tar.gz`

### cmdlineclean image

- build script:
  [build_2632_opie_acfix_cmdlineclean_in_vm.sh](/Users/ivangirya/Downloads/cacko-c3100/build_2632_opie_acfix_cmdlineclean_in_vm.sh)
- image packer:
  [make_sd_133116_cmdlineclean_test_in_vm.sh](/Users/ivangirya/Downloads/cacko-c3100/make_sd_133116_cmdlineclean_test_in_vm.sh)
- kernel source tree:
  `/home/parallels/linux-2.6.32`
- base config:
  `built-modules/config-2.6.32-opie-acfix`
- replaced artifacts inside image:
  - `built-modules/zImage-2.6.32-opie-acfix-cmdlineclean`
  - `built-modules/modules-2.6.32-opie-acfix-cmdlineclean.tar.gz`

## Why This Was Wrong

The working kernel `#39` was built at:

- `BUILD_START=2026-05-10T11:57:28+03:00`
- log:
  `build-logs/build-2.6.32-opie-acfix-20260510-115728.log`

But the mutable VM tree later drifted. Key source files in
`/home/parallels/linux-2.6.32` were modified after that build:

- `arch/arm/mach-pxa/sharpsl_pm.c`:
  `2026-05-10 19:16`
- `arch/arm/mach-pxa/spitz.c`:
  `2026-05-10 23:15`

So later test kernels were not "same #39 source + tiny config tweak". They were
"later source tree + tiny config tweak".

## Wrong Source Changes That Leaked In

### 1. Late `sharpsl_pm.c` AC/PM userspace patch leaked in

Current mutable tree contains code that the real running `#39` did not yet
have:

- `acin_voltage`
- `ac_online`
- `battery_percentage`
- `sharpsl_pm_read_acin_voltage()`
- `sharpsl_pm_is_ac_online()`

This matches the later PM work, not the proven baseline.

That directly contradicts the runtime audit from:

- [OPIE_APPS_PM_STATE_2026-05-11.md](/Users/ivangirya/Downloads/cacko-c3100/OPIE_APPS_PM_STATE_2026-05-11.md)
- [BASELINE_AUDIT_2026-05-11.md](/Users/ivangirya/Downloads/cacko-c3100/BASELINE_AUDIT_2026-05-11.md)

where the live `#39` system was noted as still missing `acin_voltage`.

### 2. `spitz_pm.c` AC polarity fix was already part of `#39`

`/home/parallels/linux-2.6.32/arch/arm/mach-pxa/spitz_pm.c` does differ from
the cleaner `linux-2.6.32-codex` tree, but its mtime is
`2026-05-10 11:50`, which is before the known-good `#39` build started at
`11:57:28`.

This matches the documented `#39` patchset:

- `0013-spitz-fix-ac-in-polarity.patch`

So `spitz_pm.c` should be treated as baseline `#39`, not as a later contaminant.

### 3. Late `spitz.c` board-init / kexec-safe / PCMCIA changes leaked in

The mutable tree `spitz.c` is no longer the same as the cleaner codex tree. It
contains later board-code deltas, including:

- `#include <linux/io.h>`
- `#include <mach/udc.h>`
- renamed and reshaped pin tables
- comments about `KSAFE-MFP for kexecboot handoff`
- explicit `pxa_gpio_mode()` reprogramming in the PCMCIA path

This is exactly the kind of late platform drift that should not have silently
entered a "single variable" console-handoff test.

## Wrong Build Practice

The real bug was procedural:

- test scripts reused `built-modules/config-2.6.32-opie-acfix`
- but rebuilt kernel and modules from a mutable source tree
- and then replaced the whole `/lib/modules/2.6.32` in the SD image

So the following artifacts were wrong in both bad test images:

- `zImage-2.6.32-opie-acfix-vthandoff`
- `modules-2.6.32-opie-acfix-vthandoff.tar.gz`
- `zImage-2.6.32-opie-acfix-cmdlineclean`
- `modules-2.6.32-opie-acfix-cmdlineclean.tar.gz`

The base image `133116` itself was not the bad artifact.

## What Did Not Look Wrong

The image assembly logic itself was mostly fine:

- it used the right known-good SD base
- it wrote matching kernel + module tarball pairs
- `boot.cfg` entries were sensible for the intended tests

So the corruption happened before packing: at kernel/module build provenance.

## Safer Next Rule

Any future kernel test must use one of these:

1. a frozen copy of the exact `#39` source tree
2. or a fresh clean tree plus an explicit reproducible patch list

It must not rebuild from `/home/parallels/linux-2.6.32` unless that tree is
first reset and snapshotted.
