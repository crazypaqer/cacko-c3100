# Opie / Qt input progress - 2026-05-10

Время фиксации: 2026-05-10 16:56 MSK.

## Цель ближайшего этапа

Перевести экспериментальную 2.6.32 + Opie систему из состояния "загружается, но неудобно тестировать" в состояние, где можно реально проверять приложения:

- тачскрин стабильно калибруется и кликает по кнопкам;
- клавиатура Zaurus работает не только стрелками, но и OK/Enter/буквы/цифры;
- консольный вывод больше не проступает поверх Opie;
- базовые applets/launcher/apps остаются живыми после перезапуска;
- PM/AC/brightness чинить позже в kernel/power layer, без временного userspace-хака.

## Состояние живого устройства

Последний проверенный boot:

- kernel: `Linux zaurus 2.6.32 #39 PREEMPT Sun May 10 11:58:29 MSK 2026 armv5tel`
- Wi-Fi: `wlan0 = 192.168.4.191`
- SSH: dropbear доступен на `22` и `2222`, пароль `zaurus`
- Opie/QPE процессы живые: `qpe`, `quicklauncher`, `qss`
- Qt sockets: `/tmp/qtembedded-0/QtEmbedded-0`
- QPE TCP: `4242/4243`

Подтвержденный boot baseline для возврата:

- image: `codex-builds/current-sd-2632-opie-acfix-20260510.img.gz`
- entry: `Debian armel + 2.6.32-opie-acfix (#39)`
- `/zImage-2632` md5: `3cfb9e5993dce8027c3b569a80c5dfb7`
- это текущая отправная точка для всех следующих итераций по input/Qt/Opie

SSH с Mac:

```bash
sshpass -p zaurus ssh \
  -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
  -o ConnectTimeout=8 \
  -o KexAlgorithms=+diffie-hellman-group1-sha1 \
  -o HostKeyAlgorithms=+ssh-rsa \
  -o PubkeyAcceptedAlgorithms=+ssh-rsa \
  root@192.168.4.191
```

## Что подтверждено по input

`/proc/bus/input/devices` на Zaurus:

- `/dev/input/event0` = `matrix-keypad`
- `/dev/input/event1` = `ADS7846 Touchscreen`

Текущая среда QPE:

```text
QWS_DISPLAY=Transformed:Rot270:Vga:0
QWS_KEYBOARD=USB:/dev/input/event0
QWS_MOUSE_PROTO=TPanel
QWS_SIZE=480x640
TSLIB_TSDEVICE=/dev/input/event1
TSLIB_CALIBFILE=/etc/pointercal
TSLIB_CONFFILE=/etc/ts.conf
TSLIB_PLUGINDIR=/usr/lib/ts0
TSLIB_FBDEVICE=/dev/fb0
```

`TPanel` оставляем: в Qt/Embedded 2.3 это имя tslib-backed mouse backend. `Tslib:/dev/input/event1` ранее не распознавался.

`ts_print`/`ts_print_raw` с правильными env-переменными открывают event1 без ошибки. Значит tslib-путь живой; текущая проблема тача скорее всего в калибровке/координатах/перезапуске Opie, а не в отсутствии устройства.

Дополнительно подтверждено live после новых `libqte`-патчей:

- калибровка проходит;
- стилус после калибровки нажимает по кнопкам;
- аппаратный `OK` срабатывает.

Текущий `/etc/pointercal` на устройстве:

```text
-67 -8967 34273256 12191 55 -2364452 65536
```

## Найденная причина проблемы клавиатуры

В `qte-opie/src/kernel/qkeyboard_qws.cpp` `QWSUsbKeyboardHandler` обрабатывал только стрелки:

- `103` -> Up
- `106` -> Right
- `108` -> Down
- `105` -> Left

Все остальные evdev-коды передавались в `doKey()`, но в этом handler'е `doKey()` фактически пустой. Поэтому пользовательский симптом полностью совпадает:

- стрелками можно менять фокус;
- OK/Enter не запускает приложение;
- текстовая клавиатура не работает как полноценная клавиатура.

## Локальные изменения, внесенные сейчас

### Qt/E keyboard backend

Файл:

```text
opie-build/qte-opie/src/kernel/qkeyboard_qws.cpp
```

Добавлен `qws_usb_map_linux_key()` для evdev-кодов:

- Shift/Ctrl/Alt tracking;
- стрелки;
- Escape/Backspace/Tab;
- `KEY_ENTER` / `KEY_KPENTER` -> `Qt::Key_Return`;
- `KEY_OK` / `KEY_SELECT` -> `Qt::Key_Space`;
- `KEY_HOME` -> `Qt::Key_F12`;
- `KEY_MENU` -> `Qt::Key_F11`;
- `KEY_POWER` -> `Qt::Key_F34`;
- `KEY_SCREENLOCK` -> `Qt::Key_F35`;
- `KEY_BACK` -> Escape;
- базовые буквы, цифры и пунктуация.

Почему OK временно мапится в Space:

- `LauncherIconView` уже принимает `Key_F33` или `Key_Space` как activation;
- `StartPopupMenu` тоже принимает `Key_F33` или `Key_Space`;
- это безопаснее для первого usability-теста, чем гадать, какой hard-key код реально приходит от matrix-keypad.

Отдельно нужно будет уточнить реальные key codes для Zaurus hard keys и довести их до Opie bindings:

- Calendar -> `F9`
- Address/Contacts -> `F10`
- Menu -> `F11`
- Home -> `F12`
- Mail -> `F13`
- Record -> `F24`
- Power -> `F34`
- Backlight -> `F35`

### Qt/E rebuild script

Файл:

```text
build_qte_tslib_in_vm.sh
```

Изменено:

- теперь пересобирается не только `qwsmouse_qws.o`, но и `qkeyboard_qws.o`;
- добавлен `QEMU_LD_PREFIX=/media/psf/zaurus/opie-stage`, чтобы ARM `moc` мог запускаться через `qemu-arm-static` и находил `/lib/ld-linux.so.3`.

Текущий статус сборки:

- первая попытка упала на `qemu-arm-static: Could not open '/lib/ld-linux.so.3'`;
- это исправлено через `QEMU_LD_PREFIX`;
- вторая попытка упала потому что `opie-build/qte-opie/lib/libqte.so.2.3.10` отсутствовал после предыдущей неудачной сборки;
- библиотека восстановлена из `codex-builds/qte-tslib/libqte.so.2.3.10.tslib`, symlink'и `libqte.so*` восстановлены;
- следующий шаг: повторить `./build_qte_tslib_in_vm.sh`.

### fbcon / console overlay

Файлы:

```text
opie-stage/opt/QtPalmtop/qpe.sh
tools/rootfs-overlays/opie-experimental/qpe-launch-host.sh
```

Добавлено перед запуском QPE:

```sh
echo 0 >/sys/class/vtconsole/vtcon1/bind 2>/dev/null || true
clear >/dev/tty1 2>/dev/null || true
printf '\033[?25l' >/dev/tty1 2>/dev/null || true
setterm -cursor off >/dev/tty1 2>/dev/null || true
dd if=/dev/zero of=/dev/fb0 bs=4096 count=320 >/dev/null 2>&1 || true
```

Зачем:

- пользователь увидел, что Opie перерисовывает только изменившиеся dirty-области;
- консольный текст остается в framebuffer и потом виден под часами/батарейкой;
- нужно отвязать fbcon и принудительно очистить fb перед стартом GUI.

Также `qpe-launch-host.sh` теперь отправляет stdout/stderr QPE в `/var/log/opie-qpe.log`, чтобы Qt/Opie warnings не рисовались на tty1.

Новый важный факт по live-диагностике:

- screenshot из `/dev/fb0` чистый, даже когда пользователь глазами видит белые линии;
- `fb1/fb2` (`overlay1/overlay2`) на устройстве пустые: `0,0`, `bpp=0`;
- значит артефакт не подтверждается как содержимое основного framebuffer-а.

При этом выяснено, что kernel boot path до сих пор удерживает framebuffer console:

- `/proc/cmdline` содержал `console=tty1 fbcon=rotate:1`;
- `/sys/class/vtconsole/vtcon1` = `(M) frame buffer device`;
- попытка `echo 0 >/sys/class/vtconsole/vtcon1/bind` не дает ошибки, но `bind` остается `1`.

Вывод:

- текущая проблема "линий поверх GUI, но не в screenshot" почти наверняка сидит в `fbcon`/scanout handoff, а не в Qt/Opie painting path;
- userspace suppression (`printk`, `clear`, `dd if=/dev/zero of=/dev/fb0`) полезен, но не является полноценным fix.

### Boot cfg fix для production boot

Исправлен production boot path:

- в `sd-update-ksafe-nand/boot.cfg` и `sd-update-ksafe-nand/boot/boot.cfg`
- а также в генераторах `package_2632_ksafe_debian_autowifi_in_vm.sh` и `make_sd_update_ksafe_nand_pack.sh`

Логика такая:

- normal init / autowifi entries переведены на `serial-only` без `console=tty1` и без `fbcon=rotate:1`;
- shell/recovery entries с `tty1` оставлены отдельно.

Тот же новый `boot.cfg` уже записан на живой SD boot-раздел (`/dev/mmcblk0p1`, ext2) с backup:

```text
/mnt/boot/boot.cfg.bak-codex-20260510-183657
/mnt/boot/boot/boot.cfg.bak-codex-20260510-183657
```

Следующий reboot должен уже грузить production entry без framebuffer console на LCD.

### Launcher background / screenshot diagnostics

Добавлены helper'ы:

```text
tools/rootfs-overlays/opie-experimental/usr/local/sbin/launcher-bg-diagnostic
capture_zaurus_fb.sh
```

Что умеют:

- `launcher-bg-diagnostic` пытается применить диагностический launcher background и перезапустить Opie;
- `capture_zaurus_fb.sh` по SSH читает `/dev/fb0`, конвертирует RGB565 -> PPM -> PNG и складывает screenshot в workspace.

Проверено:

- framebuffer capture рабочий, пример артефактов:
  - `artifacts/zaurus-fb-20260510-172013/screen.png`
  - `artifacts/zaurus-fb-absbg-test/screen.png`
  - `artifacts/zaurus-fb-solidbg-test/screen.png`
- и `image`, и `solid color` launcher background пока визуально не меняют белый launcher viewport;
- в live логе при resource-style фоне есть симптом:

```text
Doing slow search for /opt/QtPalmtop/bin/qpe backgrounds/jpmay04-background
```

Текущая гипотеза:

- launcher background path/config принимается, но реальный viewport/tab view остается белым;
- это отдельный launcher rendering issue, а не проблема screenshot pipeline;
- для поиска белых линий можно уже пользоваться прямыми `fb0` capture'ами.

### Cacko 1.23 baseline и visual preset

Подтверждено локально, что правильная stock-база для сравнения — именно:

```text
c8x0-rootfs.public.1.23
```

Из нее уже вытащены и staged в текущий `opie-stage` безопасные визуальные ресурсы:

- color schemes из `home/QtPalmtop/etc/colors`;
- `zthemes/*.theme` и `zstyles/*.style` как reference в `opt/QtPalmtop/etc/cacko123/`;
- stock wallpapers `default.png`, `water.png`, `cacko.png`;
- launcher chrome `sidebar.png`, `start_button.png`;
- stock root icons для системных приложений.

Практический вывод:

- раннее ощущение пользователя, что `Appearance` почти "не влияет на систему", было реальным симптомом;
- в stage почти не было stock-like `colors/zthemes/zstyles`, поэтому менять было почти нечего;
- сейчас эти ресурсы уже staged, а также подготовлен безопасный preset без зависимости от старых Sharp style plugins.

Добавлено:

```text
stage_cacko123_classic_pack.sh
apply_cacko123_classic_preset.sh
CACKO_123_COMPARE_2026-05-10.md
```

Что уже включено в staged preset:

- launcher tabs переведены на `wallpaper/cacko`;
- `Columns = 0` оставлен как правильный auto-layout для нормального горизонтального spacing;
- icon scale уменьшен до более "классической" плотности;
- system desktop entries (`Appearance`, `AddressBook`, `Calculator`, `HelpBrowser`, `TextEditor`, `Light`, `Security`, `DateTime`) переведены на stock Cacko root icons.

### Touch reset / diagnostics

Добавлены файлы:

```text
tools/rootfs-overlays/opie-experimental/usr/local/sbin/touch-reset
tools/rootfs-overlays/opie-experimental/usr/local/sbin/input-watch
```

`touch-reset`:

- переносит старый `/etc/pointercal` в backup;
- выставляет `FirstUse = 1` в `/home/zaurus/Settings/qpe.conf`;
- делает `/dev/ts -> /dev/input/event1`;
- перезапускает Opie.

`input-watch`:

- простой `hexdump` watcher для `/dev/input/event0`;
- нужен, чтобы поймать реальные evdev-коды OK/Menu/Calendar/Address/Mail/Fn-комбинаций.

## Что НЕ надо сейчас делать

Не надо включать userspace-хак вида `OPIE_ASSUME_AC_ON=1`.

Причина:

- пользователь подтвердил, что мигание батарейки/яркости не главный блокер;
- есть гипотеза, что при 100% батарее Sharp PM может отключать зарядку и поэтому старый userspace видит `AC disconnected`;
- правильное место фикса — kernel/sharpsl-pm/APM compatibility, а не маскировка в Opie.

## Текущие известные проблемы

### 1. Touchscreen иногда "слетает"

Симптом:

- калибровка уже один раз проходила;
- позже стилус перестал нажимать кнопки;
- стрелками фокус двигается.

Вероятные причины:

- плохой/устаревший `/etc/pointercal`;
- Opie стартует без first-use calibration после смены rotation/display mode;
- возможный конфликт координат `Rot270:Vga:0` + raw ADS7846 transform.

Следующий тест:

```bash
/usr/local/sbin/touch-reset
```

После этого пройти калибровку заново.

### 2. Keyboard hard keys еще не полностью размечены

Базовый patch сделан, но нужно поймать реальные коды:

```bash
/usr/local/sbin/input-watch /dev/input/event0
```

Нажать по одному:

- OK
- Menu
- Calendar
- Address
- Mail
- Cancel/Back
- Fn+C/Fn+V/Fn+X/Fn+Z если есть

После этого обновить `qws_usb_map_linux_key()` точными Zaurus mapping'ами.

### 3. Console поверх GUI

Patch добавлен, но еще не проверен на устройстве после нового delta. Если после рестарта всё равно будет просвечивание:

- проверить наличие `/sys/class/vtconsole/vtcon1/bind`;
- если bind не помогает, добавить kernel cmdline `console=null`/снять `console=tty1` для production boot;
- оставить аварийный доступ через Wi-Fi/dropbear и/или serial/IrDA позже.

Фактически на live сейчас:

- `/sys/class/vtconsole/vtcon1/bind` остается `1` даже после попытки `echo 0 > .../bind`;
- это делает fbcon по-прежнему подозреваемым в display artifacts.

### 4. libqte rebuild blocker снят

На `2026-05-10 17:03 MSK` rebuild прошел успешно:

```bash
./build_qte_tslib_in_vm.sh
```

Что подтверждено:

- собран `codex-builds/qte-tslib/libqte.so.2.3.10.tslib`;
- `readelf` в build-скрипте подтвердил `DT_NEEDED` на `libts`;
- staged `opie-stage/opt/QtPalmtop/lib/libqte.so.2.3.10` обновлен этим артефактом;
- собрана новая delta: `codex-builds/opie-delta-20260510-170324.tgz`;
- delta установлена на живой Zaurus;
- на устройстве `/opt/QtPalmtop/lib/libqte.so.2.3.10` имеет тот же md5:

```text
263c16989b36af89375dad67ccdfc374
```

- после установки `qpe` поднялся и остался жив (`pid 1910`);
- `/var/log/opie-qpe.log` показывает нормальный вход в main loop и запуск launcher/applets без немедленного краша.

Что еще не подтверждено физически на экране:

- исчез ли fbcon/console мусор под GUI;
- запускает ли OK выбранное приложение;
- открывается ли Menu;
- принимает ли `textedit` буквы/цифры;
- помогает ли `touch-reset` вернуть корректную калибровку.

## План следующих доработок

### A. Завершить keyboard patch

1. Проверить на живом экране OK/Enter/буквы/цифры после уже установленного нового `libqte`.
2. Снять реальные evdev-коды hard keys через `input-watch`.
3. Добавить финальный Zaurus hard-key mapping:
   - Calendar/Address/Mail/Menu/Home;
   - power/backlight;
   - copy/paste/cut/select через Fn, если kernel их отдает отдельными codes.

### B. Довести touchscreen

1. Установить `touch-reset`.
2. Сбросить pointercal и пройти calibration заново.
3. Проверить `calibrate`, launcher clicks, buttons, dropdowns.
4. Если clicks все еще смещены:
   - снять raw coords через `ts_print_raw`;
   - сравнить с cooked coords через `ts_print`;
   - проверить формулу `ads7846.so` + `linear` module;
   - при необходимости поменять порядок/параметры `ts.conf`.

### C. Убрать tty/fbcon из production GUI

1. Проверить `vtcon1/bind=0` на live.
2. Если не хватает — production boot должен уходить с `console=tty1` на serial/null, а GUI получать чистый `/dev/fb0`.
3. Сохранить recovery entry с `console=tty1 init=/bin/sh`.

### D. PM/AC/brightness

Не трогать до стабилизации input.

Потом:

1. Логировать `/proc/apm`, `sharpsl-pm/ac_online`, `battery_percentage`, `chg_status` при AC plugged/full battery.
2. Сравнить с Cacko 2.4 semantics.
3. Исправлять в `sharpsl-pm`/APM compatibility layer, чтобы Opie видел стабильный AC state.

### E. Packaging / installer

После input:

1. Обновить SD update с текущим Opie runtime и `libqte`.
2. Проверить NAND installer отдельно от kexecboot.
3. Для installed mode оставить:
   - primary boot без kexecboot;
   - recovery boot/SD update с console;
   - Wi-Fi/dropbear first-access.

## Быстрый следующий чеклист

```bash
ssh root@192.168.4.191 /usr/local/sbin/touch-reset
```

Потом руками на Zaurus:

- пройти calibration;
- открыть `Text Editor`;
- проверить OK, Menu, буквы/цифры;
- проверить, исчезла ли консоль из-под GUI.
