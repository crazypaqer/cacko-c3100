# GUI Audit — Sharp Zaurus SL-C3100 / Cacko
> Платформа: PXA270 @ 416 MHz · 64 MB RAM · ARMv5TE · Cacko 1.23 / Qt/Embedded 2.3.x  
> Дата: 2026-05-05

---

## Часть 1 — Что входит в GUI стек Cacko

### Компонентная карта

```
┌─────────────────────────────────────────────────────────────────┐
│  Cacko 1.23 GUI Stack                                           │
│                                                                 │
│  ┌─────────────────────────────────────────────────────────┐   │
│  │  QPE (Qtopia PDA Edition) — shell + launcher + taskbar  │   │
│  │  libqpe.so · libqtopia.so · Qt/Embedded 2.3.x (libqte)  │   │
│  └────────────────────────┬────────────────────────────────┘   │
│                           │ QWS (Qt Window System, не X11)      │
│  ┌────────────────────────▼────────────────────────────────┐   │
│  │  matchbox-window-manager  (LGPL, ~44–88 KB)             │   │
│  └────────────────────────┬────────────────────────────────┘   │
│                           │ /dev/fb0  (CONFIG_FB_PXA)           │
│  ┌────────────────────────▼────────────────────────────────┐   │
│  │  pxafb framebuffer · LCD 640×480 · tslib (тачскрин)    │   │
│  └─────────────────────────────────────────────────────────┘   │
│                                                                 │
│  Приложения (Sharp OE — закрытые бинари):                       │
│  · qpe-addressbook  · qpe-datebook  · qpe-notes  · qpe-todo    │
│  · qpe-mediaplayer  · qpe-camera   · qpe-opie-console          │
│                                                                 │
│  Открытые приложения (доступны как IPK + исходники):            │
│  · FBReader · ScummVM · GPE apps · opie-console · abiword       │
└─────────────────────────────────────────────────────────────────┘
```

### Что у нас в ~/Downloads/cacko-c3100/

| Файл | Содержимое | Отношение к GUI |
|------|-----------|-----------------|
| `SL-C3100-Qtopia-1.23-1029311005.zip` | ROM image (initrd.bin 32 MB) | Скомпилированный Qtopia 1.23, **не исходники** |
| `sources/cacko-1.23-kernel-2.4.20.tar.gz` | Исходники ядра Cacko | Без userspace GUI |
| `sources/cross-2.95.3.tar.bz2` | Кросс-компилятор GCC 2.95.3 | Нужен для Cacko IPK |
| `sources/arm-cacko-linux-gnu-toolchain.tar.bz2` | Полный toolchain | Сборка GUI компонентов |
| `cacko-extracted/initrd.bin` | Распакованный ROM | JFFS2 с Qtopia runtime |

**Вывод:** в наличии только ROM-бинари. Исходники GUI нужно искать отдельно.

---

## Часть 2 — Где взять исходники

### 2.1 Qt/Embedded 2.3.x + QPE (Qtopia 1.x)

| Источник | URL | Статус |
|----------|-----|--------|
| SourceForge QPE project | https://sourceforge.net/projects/qpe/files/QPE/qtopia/ | ⚠️ Архивный, медленный |
| SourceForge qtopia-gpl | https://sourceforge.net/projects/qtopia-gpl/ | ✅ Содержит GPL-версию |
| GitHub openmoko/qtopia | https://github.com/openmoko/qtopia | ✅ Зеркало Qtopia + Qt/E части |
| Internet Archive Zaurus | https://archive.org/details/sharp-zaurus-collection | ✅ IPK + часть исходников |
| Internet Archive SL-5500 | https://archive.org/details/ZaurusSL5500Software | ✅ Ранние SDK тарболлы |

**Что искать:**
- `qtopia-free-1.7.0-source.tar.gz` — GPL-версия Qtopia 1.7 (ближайшая к Cacko 1.23)
- `qt-embedded-2.3.10.tar.gz` — Qt/E 2.3.x (QWS framebuffer, рендер без X11)
- `qpe-source-*.tar.gz` — QPE shell (launcher, taskbar, QPEApplication)

**Важно:** Cacko 1.23 использует модифицированный Sharp-fork Qt/Embedded. Upstream qtopia-free 1.7 будет компилироваться, но некоторые Sharp-специфичные API (SharpSysInfo, APM readouts) отсутствуют — нужны заглушки.

### 2.2 OPIE (Open Palmtop Integrated Environment)

| Источник | URL | Статус |
|----------|-----|--------|
| GitHub opieproject/opie | https://github.com/opieproject/opie | ✅ Полные исходники GPL |
| SourceForge OPIE | https://sourceforge.net/projects/opie/ | ✅ Releases архив |
| OpenHub статистика | https://openhub.net/p/opieproject | ℹ️ Статистика активности |

**Что такое OPIE:** форк Qtopia 1.x, начатый в 2002. Заменяет закрытые Sharp-apps открытыми аналогами. API совместим с Qtopia 1.x на уровне исходников (те же классы `QPEApplication`, `Config`, `TimeString`).

### 2.3 matchbox-window-manager (LGPL)

| Источник | URL |
|----------|-----|
| GitHub NetPLC | https://github.com/NetPLC/matchbox-window-manager |
| GitHub spinal84 (v2) | https://github.com/spinal84/matchbox-window-manager-2 |
| Debian sid | https://packages.debian.org/sid/matchbox-window-manager |

Matchbox — WM по умолчанию в Cacko (single-window, fullscreen). Лицензия LGPL, код ~26K строк C.

### 2.4 Системные компоненты (открытые)

| Компонент | Источник | Назначение |
|-----------|----------|------------|
| tslib | https://github.com/libts/tslib | Калибровка и фильтрация тача |
| directfb | https://sourceforge.net/projects/directfb/ | Альтернативный framebuffer (не используется в Cacko, но доступен) |
| pxafb | Ядро Linux (drivers/video/pxafb.c) | LCD 640×480 PXA framebuffer |
| fbset | Стандарт | Управление framebuffer параметрами |

### 2.5 Сводная таблица источников

| Компонент | Открытость | Исходники | Актуальность |
|-----------|-----------|-----------|--------------|
| Qt/Embedded 2.3.x | GPL | SourceForge QPE / archive.org | Заморожен 2002 |
| Qtopia-free 1.7 | GPL | SF qtopia-gpl, openmoko/qtopia | Заморожен 2005 |
| Sharp Qtopia fork | **Проприетарный** | ❌ Недоступны | — |
| Sharp OE apps | **Проприетарный** | ❌ Недоступны | — |
| OPIE | GPL | github.com/opieproject/opie | Заморожен ~2012 |
| matchbox-wm | LGPL | GitHub | Активен (Debian) |
| tslib | LGPL | GitHub | Активен |
| Cacko kernel 2.4.20 | GPL | sources/ (в наличии) | Заморожен 2005 |

---

## Часть 3 — Оценка OPIE как замены Cacko GUI

### 3.1 Статус проекта

**Заключение: OPIE практически мёртв как активный проект.**

- Последние значимые коммиты: ~2010–2012 гг.
- На GitHub опиестор (opieproject) репозиторий существует, но pull requests не принимаются годами.
- OpenZaurus (дистрибутив, использовавший OPIE) прекратил существование ~2007, уступив место Ångström.
- OpenHub фиксирует практически нулевую активность после 2012.

### 3.2 Совместимость с Cacko-приложениями

| Аспект | Ситуация |
|--------|----------|
| ABI (OABI ARMv5TE) | ✅ Совместим — оба используют OABI |
| API исходников | ✅ Qtopia 1.x API — OPIE намеренно его воспроизвёл |
| Бинарная совместимость | ⚠️ Частичная. OPIE добавляет `libopie.so`, `libopie2*.so` — Cacko-бинари без них работают, но OPIE-приложения требуют эти библиотеки |
| Sharp-специфичные вызовы | ⚠️ SharpSysInfo, battery readout — OPIE имеет аналоги, но не идентичные |
| Cacko IPK формат | ✅ IPK совместим (opkg/ipkg одинаковы) |
| Kernel interface | ✅ На 2.4.20 (Cacko) OPIE работал. На 2.6.32 — нужна адаптация tslib, pm hooks |

**Практический вывод:** OPIE не стоит рассматривать как полную замену Cacko GUI для SL-C3100. Правильная стратегия — использовать **отдельные OPIE-приложения** (opie-console, opie-reader, opie-mediaplayer) поверх Cacko QPE, устанавливая их как обычные IPK.

---

## Часть 4 — Аудит оптимизации под 64 MB RAM / PXA270 416 MHz

### 4.1 Текущий расклад памяти (baseline Cacko 1.23 при старте)

```
Процесс           RSS-оценка   Назначение
─────────────────────────────────────────
kernel + initrd   ~6–8 MB      ядро 2.4.20 + modules
qpe (QPE shell)   ~7–9 MB      launcher, taskbar, qcop daemon
libqte.so (shared)~4–6 MB     Qt/Embedded рендер, фонты
libqpe.so (shared)~1–2 MB     QPE framework
matchbox-wm       ~0.3–0.5 MB  WM (уже оптимизирован)
input methods     ~1–2 MB      Каждый загруженный плагин ввода
image codecs      ~0.5–1 MB    Каждый плагин (BMP, PNG, JPEG…)
────────────────────────────────────────
Итого до запуска  ~20–28 MB
Остаток для apps  ~36–44 MB
```

При запуске одного Qt-приложения (например, FBReader) — ещё +4–7 MB RSS.  
При 64 MB без swap — критически мало при одновременном запуске двух приложений.

---

### TOP-5 ОПТИМИЗАЦИЙ

---

#### ✅ OPT-1: Swap на SD/Microdrive (уже применено в нашей Debian-конфигурации)

**Категория:** Системная  
**Трудозатраты:** 0 (уже есть в rc.local)  
**Выигрыш:** Виртуальный RAM +32 MB при наличии swap на `/dev/hda` (microdrive)

```sh
# В /etc/rc.local (уже включено в debian-armel-squeeze-borzoi-configured.tar.gz):
dd if=/dev/zero of=/swapfile bs=1M count=32
mkswap /swapfile && chmod 600 /swapfile && swapon /swapfile
```

Microdrive (IDE, ~8 MB/s seq) даёт приемлемый swap. SD — медленнее, но тоже вариант.  
**Эффект:** Устраняет OOM для большинства сценариев. Зависит от latency microdrive.

---

#### ✅ OPT-2: Отключение неиспользуемых плагинов Qtopia (image codecs + input methods)

**Категория:** Qtopia конфигурация  
**Трудозатраты:** 1–2 часа  
**Ожидаемый выигрыш RAM:** −2–4 MB RSS  
**Ожидаемый выигрыш времени запуска:** −0.5–1 с

Qt/Embedded загружает плагины из `/opt/QtPalmtop/plugins/` при старте QPE.  
Каждый лишний плагин — `.so` в памяти. Стратегия: переместить ненужные из загружаемых.

```sh
# Смотрим что грузится:
ls /opt/QtPalmtop/plugins/imageformats/
# Типичное содержимое: qgif.so qbmp.so qpnm.so qjpeg.so qpng.so

# Для Cacko нужны только JPEG (фото) и PNG (иконки):
mkdir -p /opt/QtPalmtop/plugins/imageformats/disabled
mv /opt/QtPalmtop/plugins/imageformats/qgif.so  disabled/
mv /opt/QtPalmtop/plugins/imageformats/qbmp.so  disabled/
mv /opt/QtPalmtop/plugins/imageformats/qpnm.so  disabled/

# Плагины ввода (input methods) — оставить только нужные:
ls /opt/QtPalmtop/plugins/inputmethods/
# Если нет японского ввода — убрать все кроме основного keyboard:
mv /opt/QtPalmtop/plugins/inputmethods/qimejp.so  disabled/ 2>/dev/null
mv /opt/QtPalmtop/plugins/inputmethods/qkanjidraw.so disabled/ 2>/dev/null
```

**Дополнительно:** в `$HOME/.nominate` (Cacko autostart) убрать сервисы, которые не используются:
```
/etc/rc.d/init.d/qpe → убрать autostart для: qpe-calculator, qpe-clock если не нужны
```

---

#### ✅ OPT-3: matchbox-wm — пересборка с минимальными опциями

**Категория:** Window Manager  
**Трудозатраты:** 2–4 часа (кросс-компиляция)  
**Ожидаемый выигрыш RAM:** −0.3–0.5 MB RSS (matchbox с 88KB → 44KB binary)  
**Ожидаемый выигрыш:** меньше dirty pages при работе, быстрее старт

Matchbox поставляется в Cacko собранным с themeing и расширенными функциями. Минимальная сборка:

```sh
# На хосте с arm-cacko-linux-gnu toolchain:
./configure \
  --host=arm-cacko-linux-gnu \
  --enable-standalone \
  --disable-keyboard \
  --disable-ping-protocol \
  --disable-xrm \
  --disable-pango \
  --without-expat \
  CFLAGS="-Os -march=armv5te -mtune=xscale"
make -j4
arm-cacko-linux-gnu-strip matchbox-window-manager
```

`--enable-standalone` убирает зависимость от Xft/libmb, оставляет чистый Xlib core.  
`-Os` оптимизирует размер бинаря вместо скорости (для 44KB кода — правильный выбор).  
`-march=armv5te` разрешает thumb interwork (PXA270 поддерживает Thumb, снижает I-cache pressure).

---

#### ✅ OPT-4: Shared libraries — strip + prelink для ускорения запуска

**Категория:** Runtime linker оптимизация  
**Трудозатраты:** 1–2 часа  
**Ожидаемый выигрыш:** время запуска Qt-приложения −0.3–0.8 с, меньше dirty COW страниц

**Шаг 4a — Strip всех библиотек:**
```sh
# На живом Cacko (или при подготовке образа):
arm-cacko-linux-gnu-strip --strip-unneeded \
  /opt/QtPalmtop/lib/libqte-mt.so.2 \
  /opt/QtPalmtop/lib/libqpe.so.1 \
  /opt/QtPalmtop/lib/libqtopia.so.1

# Проверка: до/после
ls -lh /opt/QtPalmtop/lib/libqte-mt.so.2
# Ожидаемое уменьшение: 30–50% от исходного размера (debug symbols)
```

**Шаг 4b — prelink для Qt библиотек:**

`prelink` предварительно разрешает символы и фиксирует адреса загрузки, сокращая работу ld.so при каждом запуске приложения. Для Qt/Embedded, который грузит libqte (>4MB), это даёт −200–500 ms на старт.

```sh
# Установить prelink (Cacko feed или Debian armel):
ipkg install prelink  # или apt-get install prelink

# Запустить один раз после установки приложений:
prelink -a -R /opt/QtPalmtop/lib/
# -R: случайные базовые адреса для ASLR (необязательно на embedded)
# -a: все библиотеки в путях
```

**Шаг 4c — LD_PRELOAD стратегия (альтернатива malloc):**
```sh
# Замена glibc malloc на dlmalloc / nedmalloc снижает фрагментацию:
# Для 64MB RAM fragmentation — реальная проблема при долгой работе
export LD_PRELOAD=/usr/lib/libdlmalloc.so
```

---

#### ✅ OPT-5: QPE lazy service loading — defer autostart тяжёлых аппдемонов

**Категория:** Qtopia архитектура запуска  
**Трудозатраты:** 2–4 часа  
**Ожидаемый выигрыш RAM:** −3–6 MB при старте (зависит от конфига)  
**Ожидаемый выигрыш времени запуска:** −2–5 с

QPE (Qtopia shell) при старте автоматически запускает сервисы через `qcop` bus и `$QPEDIR/etc/autostart`. Большинство не нужны немедленно.

**Файл конфигурации:** `/opt/QtPalmtop/etc/Trolltech.conf` (секция `[Task]`) и скрипты в `/opt/QtPalmtop/etc/autostart/`.

```sh
# Посмотреть что грузится при старте:
ls -la /opt/QtPalmtop/etc/autostart/
# или
cat /opt/QtPalmtop/etc/Trolltech.conf | grep -A5 '\[Task\]'
```

**Стратегия deferred loading:**

```ini
# В /opt/QtPalmtop/etc/Trolltech.conf
[Task]
# Убрать из autostart (закомментировать или удалить строки):
# qpe-network    — грузить только при нужде
# qpe-bluetooth  — если BT CF не установлен
# qpe-camera     — если не нужна камера при старте
# qpe-alarm      — допустимо отложить на 30 сек после старта

# Оставить обязательные:
qpe-taskbar      # без него UI не работает
qpe-launcher     # главное меню
```

**Дополнительно — uClinux-стиль "demand loading":** создать wrapper-скрипт, который запускает тяжёлые сервисы (mediaplayer, bluetooth) только при первом обращении к соответствующей иконке:

```sh
# /opt/QtPalmtop/bin/qpe-bluetooth-lazy:
#!/bin/sh
qcop QPE/System 'showApplication(QString)' "qpe-bluetooth" &
exec /opt/QtPalmtop/bin/qpe-bluetooth "$@"
```

---

### 4.2 Дополнительные меры (реализуемые, но меньший приоритет)

#### Font subsetting
Cacko грузит все шрифты из `/opt/QtPalmtop/lib/fonts/` при запуске Qt/E. Оставить только нужные:

```sh
# Cacko использует Helvetica (он же Nimbus Sans) и unifont
# Удалить лишние .qpf файлы:
ls /opt/QtPalmtop/lib/fonts/*.qpf | wc -l  # сколько их
# Оставить: helvetica_*.qpf, fixed_*.qpf, unifont.qpf
# Убрать: courrier_*.qpf, times_*.qpf (если не нужны)
# Выигрыш: −0.5–1 MB RSS
```

#### Framebuffer colour depth
Cacko работает в 16bpp (RGB565). Это оптимум для PXA270 + 640×480:
- 32bpp удвоило бы bandwidth framebuffer (нет смысла)
- 8bpp сломает Qt/E рендеринг цветных иконок
- **Оставить как есть: 16bpp — уже оптимально**

#### Kernel — убрать lишние модули из initrd
Initrd загружает ряд модулей, которые оседают в памяти. На 2.4.20 освободить модули, некоторые могут быть ненужны в конкретной конфигурации:

```sh
# Посмотреть что загружено и займает RAM:
cat /proc/modules  # на живом Cacko
# Типичные кандидаты на удаление (если CF/BT не используются):
# hostap_crypt_ccmp, hostap_crypt_tkip — только если нет WPA
# hid, usbkbd, usbmouse — не нужны если нет USB клавиатуры/мыши
```

---

## Часть 5 — Итог: приоритизированный план

| Приоритет | Оптимизация | RAM | Скорость | Трудозатраты |
|-----------|-------------|-----|----------|--------------|
| **P0** | OPT-1: Swap на microdrive | +32 MB virtual | — | Готово |
| **P1** | OPT-2: Отключить лишние Qt плагины | −2–4 MB | −0.5–1 с | 1–2 ч |
| **P2** | OPT-4: Strip + prelink shared libs | −0.5 MB dirty | −0.3–0.8 с | 1–2 ч |
| **P3** | OPT-5: QPE deferred autostart | −3–6 MB | −2–5 с | 2–4 ч |
| **P4** | OPT-3: Пересборка matchbox-wm | −0.3–0.5 MB | −0.2 с | 2–4 ч |
| **P5** | Font subsetting | −0.5–1 MB | −0.2 с | 1 ч |

**Суммарный реалистичный выигрыш (P1–P5 вместе):**
- RSS при старте: −6–12 MB
- Время старта QPE: −3–7 секунд
- С swap (P0): практически устраняет OOM при нормальном использовании

---

## Часть 6 — Рекомендация: стоит ли переходить на OPIE?

**Короткий ответ: нет.** OPIE заморожен с ~2012, нет активной поддержки.

**Что использовать вместо этого:**

1. **Cacko QPE как база** — стабильный, проверенный на C3100, все драйверы Sharp работают
2. **OPIE-приложения поверх Cacko** — opie-reader, opie-console, opie-mediaplayer ставятся как обычные IPK и работают рядом с Cacko QPE
3. **pdaXrom** — альтернатива с X11 (xfbdev), но требует больше RAM (не рекомендуется для 64 MB)
4. **Debian armel + matchbox** — наш путь (уже реализован в debian-armel-squeeze-borzoi-configured.tar.gz): полноценный Linux без Qtopia, matchbox как WM, приложения X11/GTK2

---

## Ссылки

- [OPIE на GitHub](https://github.com/opieproject/opie)
- [OPIE на SourceForge](https://sourceforge.net/projects/opie/)
- [OpenHub OPIE статистика](https://openhub.net/p/opieproject)
- [openmoko/qtopia — зеркало Qtopia](https://github.com/openmoko/qtopia)
- [SourceForge QPE files](https://sourceforge.net/projects/qpe/files/QPE/qtopia/)
- [SourceForge qtopia-gpl](https://sourceforge.net/projects/qtopia-gpl/)
- [matchbox-wm GitHub (NetPLC)](https://github.com/NetPLC/matchbox-window-manager)
- [matchbox-wm-2 GitHub](https://github.com/spinal84/matchbox-window-manager-2)
- [Debian matchbox package](https://packages.debian.org/sid/matchbox-window-manager)
- [Matchbox — описание оптимизаций для embedded](https://linuxdevices.org/matchbox-a-small-footprint-window-manager-for-embedded-devices/)
- [Internet Archive Zaurus collection](https://archive.org/details/sharp-zaurus-collection)
- [Cacko ROM FAQ](https://my-zaurus.narod.ru/cacko-faq.html)
- [ROMs сравнение (mukoan/zaurus-info)](https://github.com/mukoan/zaurus-info/wiki/ROMs)
- [ROM сравнение Seiichiro](https://www.seiichiro0185.org/zaurus:roms)
- [Linux Journal: Getting Started with Qtopia](https://www.linuxjournal.com/article/8691)
