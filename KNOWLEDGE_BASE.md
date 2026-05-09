# Sharp Zaurus SL-C3100 — Knowledge Base

Краткая выжимка ключевых технических фактов и community-наблюдений, накопленных при подготовке к hybrid (Cacko + 2.6.32) / Debian armel установке.

---

## Hardware (SL-C3100 «borzoi»)

| Параметр | Значение | Заметки |
|---|---|---|
| SoC | Marvell PXA270 | XScale ARMv5TE, no VFP |
| RAM | 64 MB | строгий лимит, влияет на выбор distro |
| NAND | 128 MB | 4 партиции (см. ниже) |
| Microdrive | 4 GB IDE | внутренний HDD-слот, `/dev/hda` |
| Wi-Fi | внешний CF | WL-1100CF (Prism2), libertas SD, etc. |
| BT | внешний CF | DLink BT CF (BCM2035 + UART) |
| Расширения | CF + SD slots | оба слота функциональные |
| Bootloader | Sharp ROM | в `mtd1` "smf" |

**NAND layout (подтверждено через DBK header analysis):**

| mtd | hex | MB | Имя | Содержимое |
|---|---|---:|---|---|
| mtd0 | 0x006b0000 | 6.69 | Filesystem | вспомогательный FS |
| **mtd1** | 0x00700000 | **7.00** | smf | kernel + gzipped initrd, Sharp container |
| mtd2 | 0x02000000 | 32.00 | root | **JFFS2 read-write** (не cramfs!) |
| mtd3 | 0x05900000 | 88.00 | home | NAND-home (отдельно от microdrive) |

DBK content: Sharp `[I]JFFS2TOP:` proprietary container; FOSS-extractor отсутствует.

---

## Критические kernel config для C3100

| Опция | Значение | Зачем |
|---|---|---|
| `CONFIG_MACH_BORZOI` | y | сама плата SL-C3100 |
| `CONFIG_MACH_SPITZ` | y | sister model SL-C3000, общий код |
| `CONFIG_PXA_SHARPSL` | y | umbrella для всей C-серии |
| `CONFIG_AEABI` | y | EABI ABI (для Debian armel) |
| `CONFIG_OABI_COMPAT` | y | OABI userspace через compat (для Cacko) |
| `CONFIG_DEVTMPFS_MOUNT` | y | автомонтирование `/dev` ДО запуска init (компенсирует отсутствие devfs из 2.4.20) |
| `CONFIG_BLK_DEV_INITRD` | y | initramfs.cpio.gz через kexecboot `INITRD=` |
| `CONFIG_RD_GZIP` | y | gzip-сжатый initramfs |
| `CONFIG_MTD_BLOCK` | y | `/dev/mtdblock0..3` для mount Cacko jffs2 |
| `CONFIG_BLK_DEV_IDECS` | y | microdrive через legacy IDE-CS |
| `CONFIG_TOUCHSCREEN_ADS7846` | y | тач (НЕ corgi_ts/ucb1400) |
| `CONFIG_FB_PXA` | y | LCD framebuffer 640×480 |
| `CONFIG_SND_PXA2XX_SOC_SPITZ` | y | звук через ASoC + wm8750 |
| `CONFIG_USB_GADGET_PXA27X` | y | UDC C3100 (НЕ PXA25X, не R8A66597) |
| `CONFIG_USB_ETH` | m | g_ether → CDC-ECM + RNDIS dual mode |
| `CONFIG_HOSTAP_CS` | m | WL-1100CF Prism2 |
| `CONFIG_HOSTAP_FIRMWARE` | y | inline firmware loader |
| `CONFIG_LIBERTAS` + `_SDIO` | m | Marvell 88W8385 SD WiFi |
| `CONFIG_BT_HCIUART` + `_HCIBCM203X` | m + m | DLink BT CF (BCM2035) |
| `CONFIG_SERIAL_8250_CS` | m | CF GPS, CF barcode (serial-PCMCIA) |
| `CONFIG_SHARPSL_PM` | y | Sharp PM, втягивает APM_EMULATION |
| **`CONFIG_IWMMXT`** | **n** | ⚠️ Выключить. PXA270 поддерживает iWMMXT по docs Marvell, но community сообщает о нестабильности с Cacko-userspace на конкретных C3100 ревизиях. Минимальная потеря perf при отключении |

Полный набор build-фиксов для kernel 2.6.32 + GCC 12 (без них build не пройдёт):

1. `for v in 5..15; cp compiler-gcc4.h compiler-gcc${v}.h` — заглушки
2. `KCFLAGS="-fcommon"` — gcc-10+ default `-fno-common` ломает tentative-defs
3. `KCFLAGS="-fgnu89-inline"` — gcc-5+ C99-inline дублирует функции
4. `__asmeq` → `""` в `arch/arm/include/asm/system.h` — ложно срабатывает на gcc-12 reg allocator
5. `kernel/timeconst.pl`: `defined(@val)` → `@val` (Perl 5.22+)

---

## WiFi suspend workaround

WL-1100CF Prism2 (PCMCIA Wi-Fi) **не выживает аппаратный suspend** на C3100 — после wake карта в неопределённом состоянии. Решение — APM event hook, eject/insert карты вокруг suspend:

`/etc/apm/event.d/wifi-hook`:
```sh
#!/bin/sh
case "$1" in
    suspend|hibernate) cardctl eject 0 ;;
    resume|thaw)       cardctl insert 0; sleep 2
                       killall -HUP wpa_supplicant 2>/dev/null ;;
esac
```

Файл уже включён в `~/Downloads/cacko-c3100/debian-armel-squeeze-borzoi-configured.tar.gz` (sha256 `1a4de561...` после применения rc.local + swap фиксов). Для Cacko hybrid path — см. `cacko-fixes/`, скрипт-helper делает всё автоматически.

Зависимость: `pcmciautils` package (даёт `pccardctl` — новое имя; legacy `cardctl` для Cacko 2.4.20). Hook пробует оба.

---

## rc.local + swap фиксы (применены)

**Базовая Debian squeeze bootstrap имеет bug:** `/etc/rc.local` создаётся в установке, но runlevel-симлинки `S99rc.local` в `rc{2..5}.d/` отсутствуют → rc.local никогда не запускается. Аналогичный bug в Cacko 1.23.

**Что в нашем `debian-armel-squeeze-borzoi-configured.tar.gz` исправлено:**
- `/etc/rc.local` — содержит modprobe hostap_cs + swap setup + ifup usb0
- Симлинки `/etc/rc{2,3,4,5}.d/S99rc.local` → `../init.d/rc.local`
- `/etc/fstab` — добавлен entry `/swapfile none swap sw 0 0`

**Swapfile создаётся при первом boot** (в rc.local: dd if=/dev/zero of=/swapfile bs=1M count=32 + mkswap + chmod 600 + swapon). 32 MB — оптимум для 64 MB RAM Zaurus.

**Для Cacko hybrid path** (boot entry 1) — отдельный helper в `~/Downloads/cacko-c3100/cacko-fixes/`:
- `rc.local.fix` — сам скрипт (auto-detects 2.4 vs 2.6 kernel, грузит соответствующее)
- `apply-on-cacko.sh` — на Z; кладёт rc.local + правит /etc/inittab `::once:`
- Бэкапы в `/etc/.pre-rclocal-fix.bak/`

---

## Bootloader

- **ROM 1.02** — заводская версия, **сохранять**
- **ROM 1.10** — Sharp поздний апдейт; **НЕ обновлять**: community-замеры показывают замедление NAND flash на ~257% на C3100 vs 1.02. Источник: OESF forums, замеры на C3100

Service mode (диагностика, обоих ROM):
- **OK + Power** (внешний OK на крышке) → японское серое Maintenance Menu, 4 пункта
- **D + M + Power** → English SERVICE / NAND DIAG menu, 3 страницы (NAND backup/restore через DBK)

Обязательная процедура: AC отключён → battery out ≥5 сек → battery in → AC in WHILE holding key combo → Power.

---

## Пакетные репозитории — что живо в 2026

| Repo | URL | Статус | Польза |
|---|---|---|---|
| **Debian armel — wheezy** | `archive.debian.org/debian wheezy main` | HTTP 200 | широкий выбор пакетов, signing keys expired (`--force-yes`) |
| Debian armel — squeeze | `archive.debian.org/debian squeeze main` | HTTP 200 | используется для нашего bootstrap |
| Debian armel — bookworm/trixie | `ftp.debian.org/debian dists/bookworm/binary-armel` | HTTP 200 | современные пакеты, требует ARMv7 для некоторых |
| **optware-ng** | `github.com/Entware/Entware` | живой | embedded-friendly ipkg-фид, актуальный |
| Cacko feeds | mol.ru, cacko.biz, narod.ru | **dead DNS / 404** | не использовать |
| OpenZaurus feed | feed.openzaurus.org | dead DNS | only Wayback snapshots |
| Ångström feeds | feeds.angstrom-distribution.org | dead DNS | архивные ipks через web.archive.org |
| Killefiz Software Index | killefiz.de/zaurus | dead DNS | каталог ссылок, не feed |
| OESF Cacko-Crow archive | oesf.org/repository/websites/cacko-crow | HTTP 403 (но файлы доступны) | static .ipk hoard |
| ALARM v5 official | os.archlinuxarm.org/armv5 | 404 (dropped 2022-02) | snapshot 2022.01 жив через OESF mirror |

Рекомендуемый workflow:
1. Базовый rootfs — Debian armel **wheezy** (новее squeeze, ещё совместим с PXA270)
2. Дополнительные пакеты — optware-ng (для специфичных embedded-build)
3. Cacko apps — OESF архив, mount как `file:///mnt/cacko-archive`

---

## Cacko 1.23 — состояние userspace в 2026

- **Opera 7.x** браузер — TLS 1.0 only, на современный SSL **не зайдёт никуда** (даже HTTP-only сайтам — большинство редиректит на HTTPS). Для веба — отдельный современный браузер из репов armel
- **OpenSSH 4.x dropbear** — устаревшие алгоритмы (нужно `KexAlgorithms +diffie-hellman-group1-sha1`, `Ciphers +aes128-cbc`, `MACs +hmac-sha1` в `~/.ssh/config` Mac-стороны для подключения)
- **glibc 2.3.x** — модерн `apt`/`openssl` 3.x не запустится. Crypto stack нужно через optware или upgrade.
- **devfs / devfsd** — отсутствует в 2.6.18+. Hybrid path требует `DEVTMPFS_MOUNT=y` или initramfs wrapper
- **OABI userspace** — все Cacko binaries OABI; работают на нашем EABI kernel через `OABI_COMPAT=y`
- **wpa_supplicant 0.4.x** — поддерживает только `wext`/`hostap` driver, WPA-TKIP. **WPA2-AES не поддерживает** (Prism2 не умеет AES). Для WPA2-сетей нужен upgrade wpa_supplicant из Debian (≥0.6.10)
- **SSH работает** при правильной legacy-crypto настройке Mac-side ssh config (см. наш `~/.ssh/config` Host zaurus block)

---

## Способ flash kernel — вердикт

**kexecboot** через Maintenance Menu, OK+Power → 4 → SD/CF. greguu's release `linux-3.10.y-c3x00-f2fs-kexec-r0` — community-проверено на C3100. Дальнейшие kernel-swap'ы — drop `zImage` на FAT раздел SD/CF, NAND больше **не пишется**.

Не работает / тупиковые пути:
- Cacko `updater.sh` с подменённым `zImage.bin` на ту же SD — игнорирует наш kernel, ставит сток
- `dd` в `/dev/mtdblock1` руками — Sharp NAND layout не реверс-инженерится
- kexec из running 2.4.20 Cacko — kexec_load syscall появился в 2.6.13+

---

## Что делать первой загрузкой 2.6.32 — порядок проверок

1. Maintenance Menu доступен (`OK + Power` отрабатывает)
2. kexecboot прошился (после установки menu появляется на каждом boot)
3. Smoketest entry boot.cfg → kernel + `/bin/sh` → ARM кода (boot, console, LCD)
4. Hybrid Cacko (no initramfs) → если init выживает на DEVTMPFS_MOUNT — login console
5. Hybrid + initramfs wrapper → если pure 4 не выжил — controlled environment перед switch_root
6. Debian armel SD/microdrive → переход к чистому современному userspace
7. Wi-Fi: `modprobe hostap_cs` → `wpa_supplicant -B -Dwext -i wlan0 -c <conf>` → `dhclient wlan0`
8. Suspend: `apm -s` → проверить wifi-hook eject/insert корректно срабатывает
9. SSH: `ssh root@192.168.129.201` через USB-net (Mac, без VM, через CDC-ECM)

---

## Источники / community ссылки

- [greguu repos для C3100](https://github.com/greguu) — kexecboot, ALARM rootfs, kernel forks
- [danboid/ZALARM-install](https://github.com/danboid/ZALARM-install) — гид установки ALARM
- [trisoft.de SL-C3100 howto](http://trisoft.de/en_c3100howto.htm) — service menu
- [my-zaurus.narod.ru/cacko.html](https://my-zaurus.narod.ru/cacko.html) — Cacko docs (живо)
- [OESF forums](https://www.oesf.org/forum/) — community архив, форумы (живо)
- [Manualzz SL-C3000/C3100 manual](https://manualzz.com/doc/6859529/my-zaurus-sl-c3000-and-sl-c3100) — official Sharp docs
- [optware-ng / Entware](https://github.com/Entware/Entware) — actively maintained ipkg-style repo
- [Debian armel binary indexes](http://ftp.debian.org/debian/dists/) — debian архив
