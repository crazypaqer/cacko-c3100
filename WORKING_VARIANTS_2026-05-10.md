# Working Variants - 2026-05-10

Этот файл фиксирует только те варианты, которые реально подтверждены на железе,
и отделяет их от экспериментальных сборок.

## Known-Good

### 1. Historical SD baseline

- Image: `codex-builds/current-sd-2632-single-short.img.gz`
- Kernel payload: `zImage-2632`
- Kernel lineage: `2.6.32-headfix-0003-device`
- Source md5: `7e2704336febe9b44883436305a0113f`
- Status: подтверждено как bootable на железе ранее; это старый safe baseline
  для recovery, но он возвращает состояние rootfs до дневной Opie-работы.

### 2. Current bootable kernel baseline

- Image: `codex-builds/current-sd-2632-opie-acfix-20260510.img.gz`
- Boot entry: `Debian armel + 2.6.32-opie-acfix (#39)`
- Kernel payload: `/zImage-2632`
- Kernel source artifact: `built-modules/zImage-2.6.32-opie-acfix`
- Kernel md5: `3cfb9e5993dce8027c3b569a80c5dfb7`
- Running kernel string:
  `Linux zaurus 2.6.32 #39 PREEMPT Sun May 10 11:58:29 MSK 2026 armv5tel`
- Status: подтверждено как bootable на железе 2026-05-10.
- Caveat: это safe boot baseline, но он сам по себе не гарантирует полный
  userspace state конца дня. На нем снова проявлялся старый
  `hostap: please compile with -fno-common`, поэтому Wi-Fi baseline из него
  не делать.

### 3. Consolidated known-working SD image

- Image: `codex-builds/current-sd-2632-opie-knownworking-20260510.img.gz`
- Boot entry: `Debian armel + 2.6.32-opie-knownworking (#39)`
- Kernel payload: `/zImage-2632`
- Kernel source artifact: `built-modules/zImage-2.6.32-opie-acfix`
- Kernel md5: `3cfb9e5993dce8027c3b569a80c5dfb7`
- Image md5: `4a5ab16972c977383bf8e41a253e73e7`
- Verification:
  - inside image `hostap.ko` md5 =
    `b5eb2c90bf6d7c18948f183b123e45d2`
  - stale `modules.*.bin` cache files removed
- Status: это single-image сборка ровно из последнего реально рабочего
  live state дня; использовать ее как основную SD-кандидатуру вместо
  `current-sd-2632-opie-acfix-20260510.img.gz`.

### 4. Live assembled working state from 2026-05-10

Это не один образ, а подтвержденная последовательность, которая реально
работала на устройстве днем:

1. Boot from the old working `current-sd` / `current-sd-2632-single-short` base.
2. Replace boot kernel with `built-modules/zImage-2.6.32-opie-acfix`.
3. Apply live rootfs/kernel package:
   `codex-builds/update-opie-acfix-eem-20260510-114523.tgz`
   or clean rebuild `codex-builds/update-opie-acfix-eem-clean-20260510-120208.tgz`.
4. Apply rootfs repair overlay:
   `codex-builds/rootfs-repair-v2-20260510.tar.gz`.
5. Apply confirmed live Opie delta:
   `codex-builds/opie-delta-20260510-170324.tgz`.

- Status: подтверждено, что в таком assembled state днем работали:
  - Wi-Fi `192.168.4.191`
  - Dropbear `22` and `2222`
  - Opie/QPE
  - touchscreen calibration
  - hardware `OK`

## Not Baseline

### KSAFE images from 2026-05-10

- `sd-2632-ksafe-debian-autowifi-acfix-20260510-1906.img.gz`
- `sd-2632-ksafe-debian-minimal-20260510-2020.img.gz`

Status:

- не считать known-good baseline;
- они вводили другой boot path и не должны использоваться как отправная точка
  для Opie/UI работы, пока отдельно не будут заново подтверждены на железе.

### Consolidated daystate images

- `codex-builds/current-sd-2632-opie-daystate-20260510.img.gz`
- `codex-builds/current-sd-2632-opie-acfix-netfix-20260510.img.gz`
- `codex-builds/current-sd-2632-opie-netstable-20260511.img.gz`

Status:

- экспериментальные объединенные образы;
- `current-sd-2632-opie-netstable-20260511.img.gz` отличается узко:
  сохраняет fixed `hostap`, но вырезает поздний `autowifi` reconfigure и
  late `QPE` startup (`qpe-launch-host.sh` -> no-op);
- пока не подтверждены как stable baseline;
- не использовать как reference point без отдельного аппаратного подтверждения.
