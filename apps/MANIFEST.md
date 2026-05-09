# Sharp Zaurus SL-C3100 — Software Manifest
> Устройство: PXA270 @ 416 MHz · 64 MB RAM · 320×240 VGA portrait · Linux 2.6.32  
> Среда: Cacko 1.23 (ipkg · OABI ARMv5TE) + Debian armel squeeze/wheezy  
> Приоритет загрузки: ScummVM > FBReader > MPlayer/mpg123 > Nethack/GnuChess > остальное

---

## Ключевые репозитории

| Репозиторий | URL | Примечание |
|---|---|---|
| Cacko feed | `https://www.zaurus.org.uk/download/cacko/feed/` | Официальный, 2008 г., самый совместимый с C3100 |
| gnurou.org feed | `https://www.gnurou.org/software/zaurus/feed/` | 2004 г., SDL-игры, Doom, ScummVM |
| ngsoft Cacko mirror | `http://www.ngsoft-fr.com/zaurus/Cacko/feed/` | Зеркало Cacko feed |
| pdaXrom C3100 feed | `http://distro.ibiblio.org/pdaxrom/download/1.1.0beta1/Zaurus-C1000-C3100/feed/` | pdaXrom-пакеты, X11 |
| pdaXrom C3100 r198 | `https://distro.ibiblio.org/pdaxrom/download/r198/c1000-c3x00/feed/` | Более новая версия pdaXrom |
| pdaXrom contrib | `https://distro.ibiblio.org/pdaxrom/download/contrib/voider_feed/` | Contrib-пакеты |
| Internet Archive Zaurus | `https://archive.org/details/sharp-zaurus-collection` | Архив Quickening (многие IPK) |
| Internet Archive Cacko | `https://archive.org/details/sharp-zaurus-sl-c-860-cacko-1.23` | Cacko 1.23 ROM + feed |
| Debian armel archive | `http://archive.debian.org/debian/pool/main/` | DEB для armel (squeeze/wheezy) |

---

## 1. E-Book читалки

### FBReader ✅ ПРИОРИТЕТ 1
- **Файл**: `FBReader_0.7_arm.ipk`  
- **Размер**: ~332 KB  
- **Совместимость**: Cacko 1.23 (OABI ARMv5TE), Qtopia  
- **Источник**: `https://www.zaurus.org.uk/download/cacko/feed/FBReader_0.7_arm.ipk`  
- **Зеркало**: `http://www.ngsoft-fr.com/zaurus/Cacko/feed/FBReader_0.7_arm.ipk`  
- **Описание**: Читалка fb2/txt/epub/html/pdb. Лучший выбор для Zaurus — нативный Qtopia UI.  
- **Установка**: `ipkg install FBReader_0.7_arm.ipk`  
- **Примечание**: Привязка .pdb/.fb2 к FBReader делается через меню Cacko "File Associations".

### Plucker — только ссылки (PalmOS-first, Zaurus-сборки редки)
- **Совместимость**: исходно PalmOS; для Zaurus нужен сборка Qt/Palmtop  
- **Источник (архив)**: `https://archive.org/details/sharp-zaurus-collection` — искать plucker*.ipk  
- **Wayback Machine**: `https://web.archive.org/web/*/http://www.plkr.org/download/`  
- **Описание**: Офлайн веб-архиватор и читалка (PDB-формат). Устарел, FBReader лучше.  
- **Если нужна сборка**: `apt-get install plucker` в Debian armel; или собрать из исходников.

### Okular — НЕТ для Cacko
- Требует KDE4/Qt4 — слишком тяжёл для 64 MB RAM. Не существует .ipk для OABI Zaurus.
- **Альтернатива**: qpdf2 (PDF-reader) — `https://sourceforge.net/projects/qpdf2/files/`

### QReader / Weasel Reader
- **Weasel Reader** (текст/PDB): искать на `https://archive.org/details/sharp-zaurus-collection`
- **QReader**: `http://inter.zon.free.fr/zaurus_index.html` — список IPK

---

## 2. Игры

### ScummVM ✅ ПРИОРИТЕТ 1
- **Файл**: `scummvm_0.5.1-2_arm.ipk`  
- **Совместимость**: OABI ARMv5TE (Qt/Palmtop / Cacko)  
- **Источник**: `https://www.gnurou.org/software/zaurus/feed/scummvm_0.5.1-2_arm.ipk`  
- **Зависимости**: `libSDL_1.2.x_arm.ipk` — из того же feed  
  - `https://www.gnurou.org/software/zaurus/feed/libSDL_1.2.5-1_arm.ipk`  
- **Описание**: Играет в Day of the Tentacle, Monkey Island, Sam'n Max, Indiana Jones и др.  
- **Конфигурация**: создать `~/.scummvmrc` и добавить пути к игровым данным  
- **Важно**: это версия 0.5.1 (2004 г.) — поддерживает ранние игры SCUMM/AGI/SCI  
- **Более новая версия**: ScummVM 0.11.1 для Opie (другой ARM target) — проверить совместимость  
- **Игровые данные**: требуют отдельных файлов (коммерческие ROM или freely redistributable)

### PrBoom / Doom ✅ ПРИОРИТЕТ 2
- **Файл 1**: `prboom_2.2.3-2_arm.ipk`  
  Источник: `https://www.gnurou.org/software/zaurus/feed/prboom_2.2.3-2_arm.ipk`  
- **Файл 2**: `doomdemo_1.8-1_arm.ipk` (Doom 1 Shareware WAD — свободно)  
  Источник: `https://www.gnurou.org/software/zaurus/feed/doomdemo_1.8-1_arm.ipk`  
- **Совместимость**: OABI ARMv5TE  
- **Зависимости**: libSDL  
- **Описание**: PrBoom — порт Doom/Doom2/Ultimate Doom. doomdemo содержит shareware WAD.  
- **Установка**: `ipkg install doomdemo_1.8-1_arm.ipk prboom_2.2.3-2_arm.ipk`

### Quake (HandheldQuake / TyrQuake) — только ссылки
- **Проект**: `https://handheldquake.sourceforge.net/` — Qt/Palmtop порт  
- **SourceForge**: `https://sourceforge.net/projects/handheldquake/`  
- **Описание**: Порт Quake для Qt/Palmtop (работает на Zaurus), требует файлы игры (pak0.pak).  
- **Внимание**: Quake требует PAK-файлы от оригинальной игры (не свободные). Shareware Quake → `quake106.zip` с id Software.  
- **TyrQuake**: нет готового Zaurus IPK — нужна кросс-компиляция для ARMv5TE.  
- **Сборка TyrQuake**:
  ```bash
  # Кросс-компиляция для ARMv5TE (на десктопе с arm-linux-gnueabi-gcc):
  git clone https://github.com/libretro/tyrquake
  make CC=arm-linux-gnueabi-gcc ARCH=arm
  ```

### Nethack ✅ ПРИОРИТЕТ 2
- **Источник**: pdaXrom C3100 feed — `http://distro.ibiblio.org/pdaxrom/download/1.1.0beta1/Zaurus-C1000-C3100/feed/`  
  Искать: `nethack_*_armv5tel.ipk`  
- **Debian armel**: `http://archive.debian.org/debian/pool/main/n/nethack/nethack-console_3.4.3-10_armel.deb`  
- **Описание**: Классический roguelike, текстовый режим, отлично работает в 64 MB.  
- **Установка (Debian)**: `dpkg -i nethack-console_*.deb` (в Debian chroot)  
- **Wayback Machine**: `https://web.archive.org/web/*/http://www.oesf.org/software/*nethack*`

### GnuChess / XBoard ✅ ПРИОРИТЕТ 2
- **GnuChess pdaXrom**: `http://distro.ibiblio.org/pdaxrom/download/1.1.0beta1/Zaurus-C1000-C3100/feed/` — искать `gnuchess_*_armv5tel.ipk`  
- **Debian armel**: `http://archive.debian.org/debian/pool/main/g/gnuchess/gnuchess_6.2.5-1_armel.deb`  
- **XBoard**: `http://archive.debian.org/debian/pool/main/x/xboard/`  
- **Описание**: GnuChess — сильный движок, XBoard — графический фронтенд. В 64 MB работает.

### Frozen Bubble — только ссылки
- **Проект**: `https://www.frozen-bubble.org/`  
- **IPK**: нет известного готового Cacko/Zaurus IPK — нужна сборка из исходников  
- **Зависимости**: SDL, Perl (тяжело для Cacko)  
- **Альтернатива**: искать на `https://archive.org/details/sharp-zaurus-collection`  
- **Сборка**:
  ```bash
  apt-get install frozen-bubble  # В Debian armel chroot
  ```

### Angband / Moria — только ссылки
- **Angband Debian**: `http://archive.debian.org/debian/pool/main/a/angband/angband_3.1.2v2-2_armel.deb`  
- **Moria**: `http://archive.debian.org/debian/pool/main/u/umoria/`  
- **Описание**: Angband — roguelike, текстовый + необязательный тайловый режим. Требует ~2 MB RAM.  
- **Важно**: pdaXrom feed также может содержать angband*.ipk  

### Дополнительные игры (из inter.zon.free.fr)
- ScummVM 0.4.1 с патчем: `http://inter.zon.free.fr/zaurus_index.html`  
- Tower Toppler для Zaurus: тот же сайт  
- Список игр из Zaurus Software Index OESF: `https://www.oesf.org/repository/websites/brooknet.no-ip.org/zaurus/`

---

## 3. Мультимедиа

### MPlayer (Cacko/bvdd-iwmmxt) ✅ ПРИОРИТЕТ 1
- **Файл**: `mplayer-bvdd-iwmmxt_*_arm.ipk`  
- **Источник**: `https://www.zaurus.org.uk/download/cacko/feed/`  
  Прямая ссылка (найти точное имя): `https://www.zaurus.org.uk/download/cacko/feed/`  
- **Зеркало ngsoft**: `http://www.ngsoft-fr.com/zaurus/Cacko/feed/`  
- **Описание**: Специально оптимизированный MPlayer для C1000/C3x00 с иWMMXt-ускорением и BVDD (Sharp Binary Video Display Driver). **Это лучшая версия для SL-C3100.**  
- **Зависимости**: libmad, libjpeg, libpng (из того же Cacko feed)  
- **Фронтенд**: Kino2 (Qtopia GUI для mplayer) — `https://my-zaurus.narod.ru/kino.html`  
  Также Quasar Media Player: `https://katastrophos.net/andre/blog/software/quasar-media-player/`

### mpg123 — только ссылки
- **pdaXrom feed**: `http://distro.ibiblio.org/pdaxrom/download/1.1.0beta1/Zaurus-C1000-C3100/feed/mpg123_*_armv5tel.ipk`  
- **Debian armel**: `http://archive.debian.org/debian/pool/main/m/mpg123/mpg123_1.12.1-3.1_armel.deb`  
- **Описание**: CLI MP3-плеер, очень лёгкий (~500 KB), работает без GUI  
- **Установка**: `ipkg install mpg123_*.ipk` или `dpkg -i mpg123_*.deb`

### madplay — только ссылки
- **pdaXrom**: `http://distro.ibiblio.org/pdaxrom/download/1.1.0beta1/Zaurus-C1000-C3100/feed/madplay_*_armv5tel.ipk`  
- **Debian**: `http://archive.debian.org/debian/pool/main/m/mad/madplay_0.15.2b-8_armel.deb`  
- **Описание**: MAD-based MP3 decoder, высокое качество декодирования, CLI  
- **Зависимость**: libmad0 (`http://archive.debian.org/debian/pool/main/m/mad/libmad0_0.15.1b-8_armel.deb`)

### ogg123 / vorbis-tools — только ссылки
- **Debian armel**: `http://archive.debian.org/debian/pool/main/v/vorbis-tools/vorbis-tools_1.4.0-1_armel.deb`  
- **Зависимости**: libvorbis, libogg  
- **Описание**: CLI Ogg Vorbis плеер + утилиты (oggenc, ogginfo, vorbiscomment)

### mikmod — только ссылки
- **Debian armel**: `http://archive.debian.org/debian/pool/main/m/mikmod/mikmod_3.2.3-1_armel.deb`  
- **Описание**: Треккерная музыка (MOD/XM/S3M/IT), очень лёгкий, работает в CLI  
- **Зависимость**: libmikmod  

### ffmpeg (статический бинарник) — только ссылки
- **Внимание**: Статический ffmpeg для ARMv5TE > 30 MB — не скачивать, только ссылка  
- **Источник**: `https://johnvansickle.com/ffmpeg/` — статические сборки (искать armhf/armel)  
- **Примечание**: Для SL-C3100 нужна версия без NEON (PXA270 не имеет NEON).  
  Флаги сборки: `--arch=arm --cpu=armv5te --disable-armv6 --disable-neon`  
- **Сборка из исходников**:
  ```bash
  # Кросс-компиляция на десктопе:
  ./configure --enable-cross-compile --cross-prefix=arm-linux-gnueabi- \
    --arch=arm --cpu=armv5te --disable-armv6 --disable-neon \
    --disable-vfp --enable-static --disable-shared
  make -j4
  ```

---

## 4. Утилиты

### Links2 (текстовый + графический браузер) — только ссылки
- **Debian armel**: `http://archive.debian.org/debian/pool/main/l/links2/links2_2.3-1_armel.deb`  
- **Cacko/Zaurus IPK**: искать на `https://www.zaurus.org.uk/download/cacko/feed/`  
- **Описание**: Лёгкий браузер с рендерингом графики (framebuffer mode). Отлично работает на 64 MB.  
- **Запуск в Cacko**: `links2 -g` (графический режим через framebuffer)  
- **Альтернатива**: Dillo — `http://archive.debian.org/debian/pool/main/d/dillo/dillo_2.1-1_armel.deb`

### Midnight Commander (mc) — только ссылки
- **Debian armel**: `http://archive.debian.org/debian/pool/main/m/mc/mc_4.7.5.5-3_armel.deb`  
- **pdaXrom feed**: искать `mc_*_armv5tel.ipk` в ibiblio pdaXrom C3100 feed  
- **Описание**: Двухпанельный файловый менеджер, SSH, FTP, просмотр архивов  
- **Запуск**: в терминале Cacko или через SSH

### vim — только ссылки
- **Cacko feed**: `https://www.zaurus.org.uk/download/cacko/feed/` — искать `vim_*_arm.ipk`  
- **pdaXrom**: `http://ftp.vim.org/ibiblio/distributions/pdaxrom/download/1.1.0beta1/Zaurus-C1000-C3100/feed/` — искать vim*.ipk  
- **Debian armel**: `http://archive.debian.org/debian/pool/main/v/vim/vim_7.3.547-7_armel.deb`  
- **Описание**: Полноценный vim, работает в терминале Cacko  
- **Минималистичная альтернатива**: `nvi` или `elvis` — меньше зависимостей

### Python 2.4 для Zaurus ✅
- **Файл**: `python-exe_2.4.0-1_arm.ipk`  
- **Источник**: `https://sourceforge.net/projects/pyqplayer/files/Zaurus%20Python%20IPK/2.4.0-1/python-exe_2.4.0-1_arm.ipk/download`  
- **Зеркало**: `http://prdownloads.sourceforge.net/pyqplayer/python-exe_2.4.0-1_arm.ipk?download=`  
- **Описание**: Python 2.4 IPK для Zaurus (OABI ARM). Часть PyqPlayer-проекта.  
- **Примечание**: Требует совместимого Python image — подробнее на `https://pyqplayer.sourceforge.net/cgi-bin/bin/view/Main/PythonZaurusImage`  
- **Python 2.2**: `python_2.2.3-1.0_arm.ipk` — упоминается как более лёгкий вариант  
- **Python 2.7 Debian**: `http://archive.debian.org/debian/pool/main/p/python2.7/python2.7_2.7.3-6_armel.deb`  
  (для Debian armel chroot; squeeze имеет Python 2.6)

---

## Скрипт автозагрузки

Запусти `download.sh` на своём компьютере для скачивания приоритетных пакетов:

```bash
bash ~/Downloads/cacko-c3100/apps/download.sh
```

---

## Debian armel — как использовать

Для Debian armel (squeeze/wheezy) создай chroot или используй debootstrap:

```bash
# На Zaurus с установленным Debian:
echo "deb http://archive.debian.org/debian squeeze main contrib non-free" > /etc/apt/sources.list
apt-get update
apt-get install nethack-console vim mc links2 mpg123 madplay vorbis-tools mikmod gnuchess
```

---

## Источники и ссылки

- Cacko feed index: https://www.zaurus.org.uk/download/cacko/feed/
- gnurou Zaurus ports: https://gnurou.org/code/sharpzaurus/
- gnurou feed: https://www.gnurou.org/software/zaurus/feed/
- NGSoft Cacko mirror: http://www.ngsoft-fr.com/zaurus/Cacko/
- pdaXrom C3100 feed: http://distro.ibiblio.org/pdaxrom/download/1.1.0beta1/Zaurus-C1000-C3100/feed/
- pdaXrom r198: https://distro.ibiblio.org/pdaxrom/download/r198/c1000-c3x00/feed/
- Internet Archive Zaurus collection: https://archive.org/details/sharp-zaurus-collection
- Internet Archive Cacko 1.23: https://archive.org/details/sharp-zaurus-sl-c-860-cacko-1.23
- PyqPlayer Python IPK: https://sourceforge.net/projects/pyqplayer/
- Handheld Quake: https://handheldquake.sourceforge.net/
- Zaurus Software (inter.zon.free.fr): http://inter.zon.free.fr/zaurus_index.html
- OESF Zaurus software: https://www.oesf.org/repository/websites/brooknet.no-ip.org/zaurus/
- Hermocom Zaurus Productivity Setup: https://www.hermocom.com/archive/35-zps
- Kino2 (MPlayer frontend): https://my-zaurus.narod.ru/kino.html
- Quasar Media Player: https://katastrophos.net/andre/blog/software/quasar-media-player/
- awaretek.com Python for Zaurus: http://www.awaretek.com/pythonforzaurus.html
- Debian armel archive: http://archive.debian.org/debian/pool/main/
- SL-C3100 user page (mirror): http://storage.atari-source.org/atari/mirrors/zaurus/www.users.on.net/~hluc/myZaurus/
