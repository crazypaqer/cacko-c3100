# ROADMAP_2632_EXECUTION — M0 → M5
_Последнее обновление: 2026-05-06_

Короткий исполнительный план для основной стратегии:
**делаем "новый Cacko" вокруг patched `2.6.32`, а `3.11.3` держим как R&D-ветку.**

---

## M0. Зафиксировать Baseline

**Цель:** перестать плодить варианты и взять один основной `2.6.32` комплект.

- [x] Собран production kernel: `built-modules/zImage-2.6.32-headfix-0003-device`
- [x] Собран matching modules archive: `built-modules/modules-2.6.32-headfix-0003-device.tar.gz`
- [x] Собран boot bundle: `built-modules/kexecboot-2.6.32-headfix-0003-device-bootbundle.tar.gz`
- [ ] Зафиксировать этот комплект как единственный baseline для железных тестов
- [ ] Не добавлять новые `2.6.32-*` ветки, пока baseline не пройдет M1

**Definition of done**

- один `zImage`
- один архив модулей
- один понятный entry в `kexecboot`

**Основные артефакты**

- `built-modules/zImage-2.6.32-headfix-0003-device`
- `built-modules/modules-2.6.32-headfix-0003-device.tar.gz`
- `built-modules/config-2.6.32-headfix-0003-device`

---

## M1. Довести Boot До Стабильного Shell/Login

**Цель:** получить повторяемую загрузку на реальном `SL-C3100`.

- [ ] Boot `Debian armel + 2.6.32-headfix-0003-device`
- [ ] Boot `2.6.32-headfix-0003-device smoketest`
- [ ] Boot `2.6.32-headfix-0003-device + Cacko mtd2 + cacko-surgery`
- [ ] Проверить, что kernel + modules совпадают
- [ ] Зафиксировать, где именно падает каждый из трех режимов, если есть fail

**Definition of done**

- хотя бы один режим дает стабильный shell/login
- boot повторяется несколько раз подряд без "случайного успеха"

**Минимальный тест после успешной загрузки**

```sh
uname -a
cat /proc/cmdline
cat /proc/mtd
mount
dmesg | tail -100
```

---

## M2. Поднять Критичное Железо

**Цель:** сделать устройство жизнеспособным без serial/recovery-костылей.

### M2.1 Input + Display

- [ ] framebuffer
- [ ] touchscreen
- [ ] keyboard
- [ ] console rotation / orientation

### M2.2 Storage

- [ ] NAND / `mtd0..mtd3`
- [ ] microdrive / IDE
- [ ] SD
- [ ] CF slot detection

### M2.3 Network

- [ ] Wi-Fi (`hostap_cs`)
- [ ] USB gadget (`g_ether`)
- [ ] SSH доступ хотя бы по одному каналу

### M2.4 Остальное

- [ ] sound
- [ ] backlight
- [ ] LEDs
- [ ] battery / charger status
- [ ] power button

**Definition of done**

- устройство можно загрузить, подключить к сети и использовать как PDA, а не только как shell-стенд

**Приоритет внутри M2**

1. `Wi-Fi`
2. `USB`
3. `battery/backlight`
4. `sound`
5. `suspend/resume`

---

## M3. Собрать Cacko-Compatible Rootfs

**Цель:** перестать надеяться на прямую совместимость старого rootfs и сделать управляемую систему.

- [ ] выбрать основной rootfs: Debian armel как база
- [ ] разложить `2.6.32` modules в `/lib/modules/2.6.32`
- [ ] сделать автозагрузку критичных модулей
- [ ] описать first-boot sequence
- [ ] определить, что переносим из Cacko userspace напрямую, а что заменяем

**Definition of done**

- есть rootfs, который стабильно грузится именно с `2.6.32`
- сеть и базовые device services поднимаются без ручного набора длинных команд

**Обязательные helpers**

- [ ] `modules-load`
- [ ] `wifiup`
- [ ] `usbnet`
- [ ] `nethelp`

---

## M4. Вернуть GUI В Стиле Cacko

**Цель:** система должна ощущаться как `Cacko`, а не как "просто Linux".

- [ ] проверить, живет ли родной `QPE` на `2.6.32`
- [ ] если живет — адаптировать rootfs и запуск
- [ ] если не живет — определить минимальный replacement strategy
- [ ] сохранить визуальную и поведенческую совместимость:
- [ ] launcher
- [ ] settings
- [ ] file manager
- [ ] media / PIM / network flows

**Definition of done**

- GUI визуально и логически узнается как `Cacko`
- основные сценарии доступны без shell

**Важно**

- `3.11.3 + old QPE` уже показал риск `Qt2/fb ioctl ABI mismatch`
- для основной цели проверять `QPE` сначала именно на `2.6.32`

---

## M5. Упаковать В Воспроизводимую ROM

**Цель:** получить не лабораторию, а установочный комплект.

- [ ] один рекомендуемый SD image
- [ ] один recovery path
- [ ] понятный `boot.cfg`
- [ ] documented install flow
- [ ] documented rollback flow
- [ ] список known issues
- [ ] список "что проверять после записи"

**Definition of done**

- можно взять чистую SD и повторить установку без устных пояснений

---

## Ближайший Sprint

Это то, что делать **прямо сейчас**, без расползания по фронтам:

- [ ] Прогнать `Debian armel + 2.6.32-headfix-0003-device`
- [ ] Добиться shell/login на `2.6.32`
- [ ] Поднять `Wi-Fi`
- [ ] Поднять `USB`
- [ ] После этого снова вернуться к `QPE`

**Не делать пока**

- [ ] новые ветки `3.11.3` ради GUI
- [ ] большой rebuild `Qt/Embedded`
- [ ] косметические GUI-правки до стабильного device baseline

---

## Главная Идея

Сначала:
**рабочее устройство на `2.6.32`**

Потом:
**Cacko-like GUI и polishing**

Не наоборот.
