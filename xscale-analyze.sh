#!/bin/bash
# Анализ proc_types в compressed/head.S для XScale/PXA270 fix
set -euo pipefail

KERNEL=/home/parallels/linux-2.6.32
HEAD_S=$KERNEL/arch/arm/boot/compressed/head.S
OUT=/media/psf/zaurus/xscale-analysis.txt

{
echo "=== XSCALE ANALYSIS: $(date) ==="
echo ""

echo "=== 1. Все строки с xscale/armv4/cache_flush/cpuid/proc_type ==="
grep -n -i "xscale\|__armv4\|cache_flush\|proc_type\|0x6905\|0x6901\|iwmmxt\|__flush\|Intel\|PXA" "$HEAD_S" || echo "(ничего не найдено)"
echo ""

echo "=== 2. Полная таблица proc_types (200 строк от метки) ==="
PTLINE=$(grep -n "^proc_types:" "$HEAD_S" | head -1 | cut -d: -f1 || echo "")
if [ -n "$PTLINE" ]; then
    echo "Метка proc_types на строке $PTLINE"
    sed -n "${PTLINE},$((PTLINE+250))p" "$HEAD_S"
else
    echo "МЕТКА proc_types НЕ НАЙДЕНА — ищем похожее:"
    grep -n "proc_type\|cache_clean\|cache_flush" "$HEAD_S" | head -40
fi
echo ""

echo "=== 3. Функции __xscale* и __armv4* в файле ==="
grep -n "^__xscale\|^__armv4\|^__arm9\|^__arm1" "$HEAD_S" || echo "(не найдено)"
echo ""

echo "=== 4. Строки 1-80 файла (начало — архитектурные define) ==="
head -80 "$HEAD_S"
echo ""

echo "=== 5. Сравнение: если есть 2.6.39 source ==="
if [ -f /home/parallels/linux-2.6.39/arch/arm/boot/compressed/head.S ]; then
    echo "--- 2.6.39 proc_types ---"
    grep -n -A5 -B2 "xscale\|0x6905\|__armv4_mmu\|proc_type" \
        /home/parallels/linux-2.6.39/arch/arm/boot/compressed/head.S | head -100
else
    echo "linux-2.6.39 не найден"
fi
echo ""

echo "=== 6. wc -l файла ==="
wc -l "$HEAD_S"

echo ""
echo "=== АНАЛИЗ ЗАВЕРШЁН ==="
} > "$OUT" 2>&1

echo "OK: результат в /media/psf/zaurus/xscale-analysis.txt"
