#!/bin/bash
# Run this from your Mac terminal: bash ~/Downloads/cacko-c3100/kernel_data/collect.sh
set -e
VM=parallels@10.211.55.4
OUT=~/Downloads/cacko-c3100/kernel_data

echo "[1/4] spitz_grep..."
ssh -o ConnectTimeout=15 "$VM" \
  "grep -n 'ohci\|udc\|save_param\|CF_BUS\|CF_RESET\|pxa27x_set_ohci\|sharpsl_save\|borzoi\|BORZOI' ~/linux-2.6.32/arch/arm/mach-pxa/spitz.c" \
  > "$OUT/spitz_grep.txt" 2>&1

echo "[2/4] spitz_2632.c full copy..."
ssh -o ConnectTimeout=15 "$VM" \
  "cat ~/linux-2.6.32/arch/arm/mach-pxa/spitz.c" \
  > "$OUT/spitz_2632.c" 2>&1

echo "[3/4] sharpsl_grep..."
ssh -o ConnectTimeout=15 "$VM" \
  "grep -n 'save_param\|SDRAM\|apm\|APM\|charge\|battery' ~/linux-2.6.32/arch/arm/mach-pxa/sharpsl_pm.c | head -80" \
  > "$OUT/sharpsl_grep.txt" 2>&1

echo "[4/4] spitz diff 2629→2632..."
ssh -o ConnectTimeout=15 "$VM" \
  "diff ~/linux-2.6.29/arch/arm/mach-pxa/spitz.c ~/linux-2.6.32/arch/arm/mach-pxa/spitz.c 2>/dev/null | head -300" \
  > "$OUT/spitz_diff_2629_2632.txt" 2>&1

echo "Done. Files in $OUT"
ls -lh "$OUT"
