#!/bin/bash
# Сборщик данных ядра Sharp Zaurus SL-C3100
# Запуск: bash collect_kernel_data.sh
# Результаты сохраняются в ./kernel_data/

set -e
SSH="ssh -o StrictHostKeyChecking=no -o ConnectTimeout=15 parallels@10.211.55.4"
OUT="$(dirname "$0")/kernel_data"
mkdir -p "$OUT"

echo "=== [1/7] spitz.c полный файл ===" | tee "$OUT/00_progress.log"
$SSH "cat ~/linux-2.6.32/arch/arm/mach-pxa/spitz.c" > "$OUT/01_spitz_c.txt" 2>&1
echo "  -> 01_spitz_c.txt ($(wc -l < "$OUT/01_spitz_c.txt") строк)" | tee -a "$OUT/00_progress.log"

echo "=== [2/7] sharpsl_pm.c — suspend/gpio/battery/apm ===" | tee -a "$OUT/00_progress.log"
$SSH "grep -n 'sharpsl_save_param\|suspend\|resume\|gpio\|battery\|apm' ~/linux-2.6.32/arch/arm/mach-pxa/sharpsl_pm.c | head -80" > "$OUT/02_sharpsl_pm_grep.txt" 2>&1
$SSH "head -120 ~/linux-2.6.32/arch/arm/mach-pxa/sharpsl_char.c" > "$OUT/02_sharpsl_char_head.txt" 2>&1
echo "  -> 02_sharpsl_pm_grep.txt, 02_sharpsl_char_head.txt" | tee -a "$OUT/00_progress.log"

echo "=== [3/7] .config ===" | tee -a "$OUT/00_progress.log"
$SSH "grep -E 'CONFIG_(APM|PM|SUSPEND|SHARP|SCOOP|UDC|OHCI|USB|PCMCIA|MFD)' ~/linux-2.6.32/.config | grep -v '^#'" > "$OUT/03_config.txt" 2>&1
echo "  -> 03_config.txt ($(wc -l < "$OUT/03_config.txt") строк)" | tee -a "$OUT/00_progress.log"

echo "=== [4/7] Vanilla 2.6.29 spitz.c — скачиваем и diff ===" | tee -a "$OUT/00_progress.log"
$SSH "
  if [ ! -f /tmp/spitz-2629.c ]; then
    wget -q -O /tmp/spitz-2629.c 'https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/arch/arm/mach-pxa/spitz.c?h=v2.6.29.6' || curl -sL -o /tmp/spitz-2629.c 'https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git/plain/arch/arm/mach-pxa/spitz.c?h=v2.6.29.6'
  fi
  wc -l /tmp/spitz-2629.c
  diff /tmp/spitz-2629.c ~/linux-2.6.32/arch/arm/mach-pxa/spitz.c || true
" > "$OUT/04_diff_2629_vs_our.txt" 2>&1
echo "  -> 04_diff_2629_vs_our.txt" | tee -a "$OUT/00_progress.log"

echo "=== [5/7] USB init ===" | tee -a "$OUT/00_progress.log"
$SSH "grep -n 'udc\|ohci\|usb' ~/linux-2.6.32/arch/arm/mach-pxa/spitz.c -i" > "$OUT/05_usb_in_spitz.txt" 2>&1
$SSH "cat ~/linux-2.6.32/arch/arm/mach-pxa/spitz_udc.c 2>/dev/null || grep -rn 'spitz.*udc\|udc.*spitz' ~/linux-2.6.32/arch/arm/ | head -20" >> "$OUT/05_usb_in_spitz.txt" 2>&1
$SSH "grep -rn 'pxa27x_udc_init\|pxa27x_set_vbus\|gpio_vbus\|SPITZ_GPIO.*USB\|USB.*SPITZ_GPIO' ~/linux-2.6.32/arch/arm/mach-pxa/ | head -30" >> "$OUT/05_usb_in_spitz.txt" 2>&1
echo "  -> 05_usb_in_spitz.txt" | tee -a "$OUT/00_progress.log"

echo "=== [6/7] APM / PM details ===" | tee -a "$OUT/00_progress.log"
$SSH "grep -n 'sharpsl_save_param\|RESETPWR\|PSPR\|RCSR\|GPLR\|GPDR\|suspend_ops\|pm_ops' ~/linux-2.6.32/arch/arm/mach-pxa/sharpsl_pm.c | head -60" > "$OUT/06_apm_details.txt" 2>&1
$SSH "grep -n 'sharpsl_save_param' ~/linux-2.6.32/arch/arm/mach-pxa/spitz.c ~/linux-2.6.32/arch/arm/mach-pxa/sharpsl_pm.c" >> "$OUT/06_apm_details.txt" 2>&1
$SSH "grep -rn 'SHARP_BL\|spitz_bat\|battery_class\|sharpsl_battery' ~/linux-2.6.32/arch/arm/mach-pxa/ | head -20" >> "$OUT/06_apm_details.txt" 2>&1
echo "  -> 06_apm_details.txt" | tee -a "$OUT/00_progress.log"

echo "=== [7/7] GPIO полный список из spitz_init и spitz_gpio ===" | tee -a "$OUT/00_progress.log"
$SSH "grep -n 'gpio_request\|gpio_direction\|gpio_set_value\|SPITZ_GPIO\|pxa_gpio_mode\|mfp_config\|spitz_mfp' ~/linux-2.6.32/arch/arm/mach-pxa/spitz.c | head -80" > "$OUT/07_gpio_list.txt" 2>&1
$SSH "grep -rn 'SPITZ_GPIO' ~/linux-2.6.32/include/asm-arm/arch-pxa/spitz.h ~/linux-2.6.32/arch/arm/mach-pxa/spitz.h 2>/dev/null | head -60" >> "$OUT/07_gpio_list.txt" 2>&1
$SSH "find ~/linux-2.6.32/include -name 'spitz.h' 2>/dev/null | xargs grep -n 'SPITZ_GPIO' 2>/dev/null | head -60" >> "$OUT/07_gpio_list.txt" 2>&1
echo "  -> 07_gpio_list.txt" | tee -a "$OUT/00_progress.log"

echo ""
echo "=== ГОТОВО ===" | tee -a "$OUT/00_progress.log"
echo "Все файлы в: $OUT" | tee -a "$OUT/00_progress.log"
ls -la "$OUT/"
