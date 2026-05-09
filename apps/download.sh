#!/usr/bin/env bash
# =============================================================================
# Sharp Zaurus SL-C3100 — Скрипт загрузки приложений
# Среда: Cacko 1.23 (OABI ARMv5TE) + Debian armel
# Запускай на своём компьютере (Linux/macOS/WSL), НЕ на Zaurus
# =============================================================================

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EBOOKS="$SCRIPT_DIR/ebooks"
GAMES="$SCRIPT_DIR/games"
MEDIA="$SCRIPT_DIR/multimedia"
UTILS="$SCRIPT_DIR/utils"

mkdir -p "$EBOOKS" "$GAMES" "$MEDIA" "$UTILS"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'

try_download() {
    local dest="$1"; local filename="$2"; shift 2; local urls=("$@")
    if [ -f "$dest/$filename" ]; then
        echo -e "${GREEN}[SKIP]${NC} $filename (уже есть)"
        return 0
    fi
    for url in "${urls[@]}"; do
        echo -e "${YELLOW}[GET]${NC}  $filename <- $url"
        if wget -q --timeout=30 --tries=2 -O "$dest/$filename.tmp" "$url" 2>/dev/null; then
            mv "$dest/$filename.tmp" "$dest/$filename"
            local size=$(du -sh "$dest/$filename" | cut -f1)
            echo -e "${GREEN}[OK]${NC}   $filename ($size)"
            return 0
        fi
        rm -f "$dest/$filename.tmp"
    done
    echo -e "${RED}[FAIL]${NC} $filename — все источники недоступны, смотри MANIFEST.md"
    return 1
}

# =============================================================================
echo ""
echo "============================================================"
echo " ПРИОРИТЕТ 1: E-Book читалки"
echo "============================================================"

# FBReader 0.7 — Cacko feed (Qtopia, OABI ARMv5TE)
try_download "$EBOOKS" "FBReader_0.7_arm.ipk" \
    "https://www.zaurus.org.uk/download/cacko/feed/FBReader_0.7_arm.ipk" \
    "http://www.ngsoft-fr.com/zaurus/Cacko/feed/FBReader_0.7_arm.ipk"

# =============================================================================
echo ""
echo "============================================================"
echo " ПРИОРИТЕТ 1: ScummVM"
echo "============================================================"

# libSDL — зависимость для ScummVM и PrBoom
try_download "$GAMES" "libSDL_1.2.5-1_arm.ipk" \
    "https://www.gnurou.org/software/zaurus/feed/libSDL_1.2.5-1_arm.ipk"

# ScummVM 0.5.1 — OABI Zaurus (gnurou feed, 2004)
try_download "$GAMES" "scummvm_0.5.1-2_arm.ipk" \
    "https://www.gnurou.org/software/zaurus/feed/scummvm_0.5.1-2_arm.ipk" \
    "https://www.gnurou.org/software/zaurus/feed/scummvm_0.5.1_arm.ipk" \
    "https://www.gnurou.org/software/zaurus/feed/scummvm_0.5.0_arm.ipk"

# ScummVM 0.3.0b резервный вариант
try_download "$GAMES" "scummvm_0.3.0b-3_arm.ipk" \
    "https://www.gnurou.org/software/zaurus/feed/scummvm_0.3.0b-3_arm.ipk"

# =============================================================================
echo ""
echo "============================================================"
echo " ПРИОРИТЕТ 2: Doom / PrBoom"
echo "============================================================"

# PrBoom 2.2.3 — Doom engine
try_download "$GAMES" "prboom_2.2.3-2_arm.ipk" \
    "https://www.gnurou.org/software/zaurus/feed/prboom_2.2.3-2_arm.ipk"

# Doom 1 Shareware WAD (свободно распространяется)
try_download "$GAMES" "doomdemo_1.8-1_arm.ipk" \
    "https://www.gnurou.org/software/zaurus/feed/doomdemo_1.8-1_arm.ipk"

# =============================================================================
echo ""
echo "============================================================"
echo " ПРИОРИТЕТ 2: MPlayer (Cacko/bvdd-iwmmxt для C3100)"
echo "============================================================"

# MPlayer с iwMMXt-оптимизацией для C1000/C3x00 (Cacko feed)
# ВАЖНО: точное имя файла — проверь на https://www.zaurus.org.uk/download/cacko/feed/
try_download "$MEDIA" "mplayer-bvdd-iwmmxt_1.1.5-1_arm.ipk" \
    "https://www.zaurus.org.uk/download/cacko/feed/mplayer-bvdd-iwmmxt_1.1.5-1_arm.ipk" \
    "http://www.ngsoft-fr.com/zaurus/Cacko/feed/mplayer-bvdd-iwmmxt_1.1.5-1_arm.ipk"

# Пробуем альтернативные имена
try_download "$MEDIA" "mplayer-bvdd_1.1.5-1_arm.ipk" \
    "https://www.zaurus.org.uk/download/cacko/feed/mplayer-bvdd_1.1.5-1_arm.ipk" \
    "http://www.ngsoft-fr.com/zaurus/Cacko/feed/mplayer-bvdd_1.1.5-1_arm.ipk"

# libmad (зависимость mplayer/madplay)
try_download "$MEDIA" "libmad_0.15.1b-1_arm.ipk" \
    "https://www.gnurou.org/software/zaurus/feed/libmad_0.15.1b-1_arm.ipk" \
    "https://www.zaurus.org.uk/download/cacko/feed/libmad_0.15.1b-1_arm.ipk"

# =============================================================================
echo ""
echo "============================================================"
echo " ПРИОРИТЕТ 2: Nethack, GnuChess"
echo "============================================================"

# Nethack — pdaXrom C3100 feed
try_download "$GAMES" "nethack-console_3.4.3_armv5tel.ipk" \
    "http://distro.ibiblio.org/pdaxrom/download/1.1.0beta1/Zaurus-C1000-C3100/feed/nethack_3.4.3-1_armv5tel.ipk" \
    "https://distro.ibiblio.org/pdaxrom/download/r198/c1000-c3x00/feed/nethack_3.4.3-1_armv5tel.ipk"

# GnuChess — pdaXrom feed
try_download "$GAMES" "gnuchess_armv5tel.ipk" \
    "http://distro.ibiblio.org/pdaxrom/download/1.1.0beta1/Zaurus-C1000-C3100/feed/gnuchess_5.06-1_armv5tel.ipk" \
    "https://distro.ibiblio.org/pdaxrom/download/r198/c1000-c3x00/feed/gnuchess_5.06-1_armv5tel.ipk"

# =============================================================================
echo ""
echo "============================================================"
echo " ПРИОРИТЕТ 3: Python 2.4 IPK"
echo "============================================================"

try_download "$UTILS" "python-exe_2.4.0-1_arm.ipk" \
    "https://sourceforge.net/projects/pyqplayer/files/Zaurus%20Python%20IPK/2.4.0-1/python-exe_2.4.0-1_arm.ipk/download" \
    "http://prdownloads.sourceforge.net/pyqplayer/python-exe_2.4.0-1_arm.ipk"

# =============================================================================
echo ""
echo "============================================================"
echo " ПРИОРИТЕТ 3: Прочие пакеты из pdaXrom feed"
echo "============================================================"

# mpg123
try_download "$MEDIA" "mpg123_armv5tel.ipk" \
    "http://distro.ibiblio.org/pdaxrom/download/1.1.0beta1/Zaurus-C1000-C3100/feed/mpg123_0.59r-2_armv5tel.ipk" \
    "https://distro.ibiblio.org/pdaxrom/download/r198/c1000-c3x00/feed/mpg123_0.59r-2_armv5tel.ipk"

# madplay
try_download "$MEDIA" "madplay_armv5tel.ipk" \
    "http://distro.ibiblio.org/pdaxrom/download/1.1.0beta1/Zaurus-C1000-C3100/feed/madplay_0.15.2b-3_armv5tel.ipk"

# vim
try_download "$UTILS" "vim_arm.ipk" \
    "https://www.zaurus.org.uk/download/cacko/feed/vim_6.3-1_arm.ipk" \
    "http://distro.ibiblio.org/pdaxrom/download/1.1.0beta1/Zaurus-C1000-C3100/feed/vim_6.3-1_armv5tel.ipk"

# =============================================================================
echo ""
echo "============================================================"
echo " Итоги"
echo "============================================================"
echo ""
echo "Файлы в ebooks/:"
ls -lh "$EBOOKS" 2>/dev/null | grep -v '^total' || echo "  (пусто)"
echo ""
echo "Файлы в games/:"
ls -lh "$GAMES" 2>/dev/null | grep -v '^total' || echo "  (пусто)"
echo ""
echo "Файлы в multimedia/:"
ls -lh "$MEDIA" 2>/dev/null | grep -v '^total' || echo "  (пусто)"
echo ""
echo "Файлы в utils/:"
ls -lh "$UTILS" 2>/dev/null | grep -v '^total' || echo "  (пусто)"
echo ""
echo "Общий размер: $(du -sh "$SCRIPT_DIR" | cut -f1)"
echo ""
echo "Для пакетов которые не скачались — смотри MANIFEST.md"
echo "Ручная проверка Cacko feed: https://www.zaurus.org.uk/download/cacko/feed/"
echo "Ручная проверка gnurou feed: https://www.gnurou.org/software/zaurus/feed/"
