# cacko-fixes — патчи для Cacko 1.23 init system на SL-C3100

## Проблема

Cacko 1.23 имеет известный bug: **`/etc/rc.d/rc.local` существует, но НЕ ВЫЗЫВАЕТСЯ системой**. Это означает что любые kernel-module modprobe / swap setup / network setup, помещённые в rc.local, никогда не отрабатывают.

Аналогичная проблема в base Debian armel squeeze bootstrap — `/etc/rc.local` создаётся, но **runlevel-симлинки `S99rc.local` в `rc{2..5}.d/` отсутствуют**, поэтому sysvinit его не запускает. (Для Debian уже исправлено в нашем `debian-armel-squeeze-borzoi-configured.tar.gz`.)

## Файлы

| Файл | Назначение |
|---|---|
| `rc.local.fix` | Готовый `/etc/rc.d/rc.local` с auto-detect kernel ABI (2.4 vs 2.6+), modprobe для нашего hybrid-модулей, swap setup, ifup usb0 |
| `apply-on-cacko.sh` | Helper-скрипт, выполнить НА Zaurus. Кладёт rc.local.fix, пытается **двумя путями** заставить Cacko его вызывать (через `::once:` в /etc/inittab + appendto rc.boot/rc.M/rc.sysinit), бэкапит модифицируемое |

## Использование

После того как Z подключён (USB-network через VM или Wi-Fi) и доступен через `ssh zaurus`:

```sh
# 1. Скопировать оба файла на устройство:
scp ~/Downloads/cacko-c3100/cacko-fixes/rc.local.fix \
    ~/Downloads/cacko-c3100/cacko-fixes/apply-on-cacko.sh \
    zaurus:/tmp/

# 2. Запустить помощник:
ssh zaurus 'sh /tmp/apply-on-cacko.sh'

# 3. Посмотреть что сделалось:
ssh zaurus 'cat /tmp/apply-on-cacko.log'
```

После этого rc.local будет вызываться при следующей загрузке (или сразу после `kill -HUP 1`).

## Что делает rc.local.fix

```sh
case `uname -r` in
    2.6.*) modprobe hostap_cs libertas_sdio btuart_cs bcm203x serial_cs g_ether ;;
    2.4.*) (Cacko hotplug сам справляется с PCMCIA — пропускаем) ;;
esac

# Swap (общий для обоих ядер):
[ ! -f /swapfile ] && {
    dd if=/dev/zero of=/swapfile bs=1M count=32
    mkswap /swapfile
    chmod 600 /swapfile
}
swapon /swapfile && swapon -a

# USB-network gadget (только hybrid):
[ kver >= 2.6 ] && ifup usb0
```

## Откат

Бэкап'ы оригинальных файлов лежат в `/etc/.pre-rclocal-fix.bak/`. Восстановление:

```sh
ssh zaurus 'cp /etc/.pre-rclocal-fix.bak/inittab.original /etc/inittab; \
            cp /etc/.pre-rclocal-fix.bak/rc.local.original /etc/rc.d/rc.local 2>/dev/null; \
            kill -HUP 1'
```

## Заметка про Debian armel путь

Если выбираешь **Debian armel rootfs** (entry 2 boot.cfg), эти фиксы НЕ нужны — наш `debian-armel-squeeze-borzoi-configured.tar.gz` уже содержит:

- Правильный `/etc/rc.local` с теми же содержимым (modprobe + swap + ifup)
- Симлинки `S99rc.local` в `rc{2..5}.d/`
- `/swapfile none swap sw 0 0` в `/etc/fstab`
- pcmciautils + wifi-hook для suspend/resume

Cacko-fixes нужны только для пути «Cacko rootfs + 2.6.32 hybrid» (entry 1 boot.cfg).
