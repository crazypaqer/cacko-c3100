#!/bin/bash
# XScale/PXA270 decompressor fix: патч proc_types + build + SD-образ
# Запускается НА VM: bash /media/psf/zaurus/xscale-fix-all.sh
set -euo pipefail

KERNEL=/home/parallels/linux-2.6.32
HEAD_S=$KERNEL/arch/arm/boot/compressed/head.S
SHARED=/media/psf/zaurus
ARTDIR=$SHARED/claude-builds
LOG=$ARTDIR/xscale-fix.log
PATCHFILE=$SHARED/fix-xscale-decompressor-2.6.32.patch

mkdir -p "$ARTDIR"
exec > >(tee -a "$LOG") 2>&1
echo "=============================================="
echo "XScale PXA270 decompressor fix — $(date)"
echo "=============================================="

# ===== ШАГ 1: Бэкап и диагностика =====
echo ""
echo "=== STEP 1: Диагностика head.S ==="
cp "$HEAD_S" "${HEAD_S}.orig_xscale_backup"
wc -l "$HEAD_S"
echo "--- Intel/XScale/armv4/armv5 строки ---"
grep -n -i "xscale\|0x6905\|0x6901\|__armv4_mmu\|__armv5\|proc_type\|cache_flush\|ARMv5TE" \
    "$HEAD_S" | head -30 || true

# ===== ШАГ 2: Python-патч =====
echo ""
echo "=== STEP 2: Python патч ==="

python3 << 'PYEOF'
import re, sys

HEAD_S = "/home/parallels/linux-2.6.32/arch/arm/boot/compressed/head.S"
PXA270 = 0x69054117

def matches(cpuid, mask, target):
    return ((cpuid ^ target) & mask) == 0

with open(HEAD_S) as f:
    content = f.read()

nlines = content.count('\n')
print(f"Файл: {len(content)} байт, {nlines} строк")

# Проверяем тип файла (2.6.21 vs stock 2.6.32)
has_xscale_fn   = '__xscale_cache_flush' in content
has_xscale_ref  = bool(re.search(r'0x6905[0-9a-fA-F]{4}', content))
has_armv5te_catchall = bool(re.search(r'\.word\s+0x00050000', content))
print(f"__xscale_cache_flush: {'ДА' if has_xscale_fn else 'НЕТ'}")
print(f"0x6905xxxx запись:     {'ДА' if has_xscale_ref else 'НЕТ'}")
print(f"ARMv5TE catch-all:     {'ДА' if has_armv5te_catchall else 'НЕТ'}")

# Разбираем proc_types: каждая запись = 5 слов (CPUID, mask, on, off, flush)
# Два формата: 'b symbol' или 'mov rx, ry'
WORD_PAT = r'[ \t]*\.word[ \t]+(?:0x[0-9a-fA-F]+|\d+)[ \t]*(?:@[^\n]*)?\n'
INSN_PAT = r'[ \t]*(?:b\s+\S+|mov\s+\S+,\s*\S+)[^\n]*\n'

entry_re = re.compile(
    r'(?P<all>'
    r'(?P<w1>[ \t]*\.word[ \t]+)(?P<cpuid>0x[0-9a-fA-F]{8}|[0-9]+)(?P<c1>[^\n]*\n)'
    r'(?P<w2>[ \t]*\.word[ \t]+)(?P<mask>0x[0-9a-fA-F]{8}|[0-9]+)(?P<c2>[^\n]*\n)'
    r'(?P<fn_on>[ \t]*(?:b\s+\S+|mov\s+\S+,\s*\S+)[^\n]*\n)'
    r'(?P<fn_off>[ \t]*(?:b\s+\S+|mov\s+\S+,\s*\S+)[^\n]*\n)'
    r'(?P<fn_flush>[ \t]*(?:b\s+\S+|mov\s+\S+,\s*\S+)[^\n]*\n)'
    r')',
    re.MULTILINE
)

print("\n--- Все proc_types записи ---")
all_entries = []
for m in entry_re.finditer(content):
    try:
        cpuid_s = m.group('cpuid')
        mask_s  = m.group('mask')
        cpuid = int(cpuid_s, 0)
        mask  = int(mask_s,  0)
    except ValueError:
        continue
    flush_fn = m.group('fn_flush').strip()
    impl = (cpuid >> 24) & 0xff
    arch = (cpuid >> 16) & 0xf
    pxa_match = matches(cpuid, mask, PXA270)
    print(f"  CPUID={cpuid_s} mask={mask_s} flush='{flush_fn}' "
          f"impl=0x{impl:02x} arch={arch} PXA270={'✓' if pxa_match else '✗'}")
    all_entries.append((m, cpuid, mask, flush_fn))

# ===================================================================
# СЛУЧАЙ A: stock 2.6.32 — есть запись 0x6905xxxx но маска мала
# ===================================================================
fixed = False
for m, cpuid, mask, flush_fn in all_entries:
    impl = (cpuid >> 24) & 0xff
    arch = (cpuid >> 16) & 0xf
    # XScale = Intel (0x69) + ARMv5 (arch=5) — исключаем SA1100/SA1110 (arch=1)
    if impl != 0x69 or arch != 5:
        continue
    print(f"\n[СЛУЧАЙ A] Найдена Intel ARMv5 запись: CPUID={hex(cpuid)} mask={hex(mask)}")
    if matches(cpuid, mask, PXA270) and '__xscale_cache_flush' in flush_fn:
        print("  -> Уже правильная, ничего не меняем")
        fixed = True
        break
    # Нужно починить: маска и/или функция
    new_mask = 0xffff0000
    tabs = m.group('w1')
    new_block = (
        m.group('w1') + m.group('cpuid') + m.group('c1') +
        m.group('w2') + f"0x{new_mask:08x}" +
        (m.group('c2') if m.group('c2').strip() else '\n') +
        m.group('fn_on') +
        m.group('fn_off') +
        f"{tabs}b\t__xscale_cache_flush\n"
    )
    content = content[:m.start()] + new_block + content[m.end():]
    print(f"  -> Исправлено: маска {hex(mask)} → 0x{new_mask:08x}, flush → __xscale_cache_flush")
    fixed = True
    break

# ===================================================================
# СЛУЧАЙ B: 2.6.21 — нет XScale записи вообще
# ===================================================================
if not fixed:
    print("\n[СЛУЧАЙ B] XScale записи нет — добавляем новую")

    new_entry_lines = """\
\t.word\t0x69050000\t\t\t@ XScale (Intel PXA21x/25x/26x/27x, all 0x6905xxxx)
\t.word\t0xffff0000
\tb\t__armv4_mmu_cache_on
\tb\t__armv4_mmu_cache_off
\tb\t__xscale_cache_flush

"""
    # Вставляем ПЕРЕД ARMv5TE generic catch-all (0x00050000)
    # Это критично — иначе PXA270 всё равно попадёт в ARMv5TE
    armv5_re = re.compile(
        r'([ \t]*\.word[ \t]+0x?0*50000[ \t]*(?:@[^\n]*)?\n)',
        re.MULTILINE
    )
    am = armv5_re.search(content)
    if am:
        content = content[:am.start()] + new_entry_lines + content[am.start():]
        print(f"  Вставлено ПЕРЕД ARMv5TE catch-all (строка ~{content[:am.start()].count(chr(10))+1})")
        fixed = True
    else:
        # Fallback: вставить после SA1110 (последней специфичной записи)
        sa1110_re = re.compile(
            r'([ \t]*\.word[ \t]+0x6901b1[0-9a-fA-F]{2}[ \t]*(?:@[^\n]*)?\n'
            r'(?:[ \t]*\.word[^\n]*\n)'
            r'(?:[^\n]*\n){3})',
            re.MULTILINE
        )
        sm = sa1110_re.search(content)
        if sm:
            content = content[:sm.end()] + '\n' + new_entry_lines + content[sm.end():]
            print("  Вставлено после SA1110 записи")
            fixed = True
        else:
            # Last resort: перед unrecognised
            unrec_re = re.compile(
                r'([ \t]*\.word[ \t]+0(?:x0{1,8})?[ \t]*@[ \t]*unrecognised)',
                re.MULTILINE
            )
            um = unrec_re.search(content)
            if um:
                content = content[:um.start()] + new_entry_lines + content[um.start():]
                print("  Вставлено перед unrecognised записью (ВНИМАНИЕ: после catch-all!)")
                fixed = True
            else:
                print("  ERROR: не найдено место вставки!")
                sys.exit(1)

# ===================================================================
# Добавляем __xscale_cache_flush если отсутствует (случай 2.6.21)
# ===================================================================
if not re.search(r'^__xscale_cache_flush:', content, re.MULTILINE):
    print("\n[ADD FUNC] __xscale_cache_flush определения нет — добавляем...")
    xscale_impl = """\

\t/*
\t * XScale (PXA270) D+I cache flush for the decompressor.
\t * mrc p15,0,r15,c7,c10,3 = "test and clean" D-cache:
\t * cleans one dirty line, sets Z=1 when cache is fully clean.
\t * Loop until Z=1, then invalidate I-cache and drain write buffer.
\t */
\t.align\t5
__xscale_cache_flush:
\t\tmov\tr1, #0
\t\tmcr\tp15, 0, r1, c7, c5, 0\t\t@ invalidate I cache
1:\t\tmrc\tp15, 0, r15, c7, c10, 3\t@ test,clean D cache
\t\tbne\t1b
\t\tmcr\tp15, 0, r1, c7, c10, 4\t\t@ drain write buffer
\t\tmov\tpc, lr

"""
    # Вставляем перед __armv4_mmu_cache_flush
    anchor = re.search(r'(^__armv4_mmu_cache_flush:)', content, re.MULTILINE)
    if anchor:
        content = content[:anchor.start()] + xscale_impl + content[anchor.start():]
        print("  Вставлено перед __armv4_mmu_cache_flush")
    else:
        # Перед __armv6_mmu_cache_flush
        anchor = re.search(r'(^__armv6_mmu_cache_flush:)', content, re.MULTILINE)
        if anchor:
            content = content[:anchor.start()] + xscale_impl + content[anchor.start():]
            print("  Вставлено перед __armv6_mmu_cache_flush")
        else:
            content += xscale_impl
            print("  Добавлено в конец файла")
else:
    print("\n__xscale_cache_flush уже есть — функцию не добавляем")

# ===================================================================
# Финальная проверка
# ===================================================================
print("\n=== ФИНАЛЬНАЯ ПРОВЕРКА ===")
first_xscale_match_pos = None
first_armv5te_pos = None

for m in entry_re.finditer(content):
    try:
        cpuid = int(m.group('cpuid'), 0)
        mask  = int(m.group('mask'),  0)
    except ValueError:
        continue
    flush_fn = m.group('fn_flush').strip()
    if matches(cpuid, mask, PXA270):
        pos = content[:m.start()].count('\n') + 1
        print(f"  PXA270 совпадёт с: CPUID={hex(cpuid)} mask={hex(mask)} "
              f"flush='{flush_fn}' (строка ~{pos})")
        if first_xscale_match_pos is None:
            first_xscale_match_pos = pos
        if '__xscale_cache_flush' in flush_fn:
            print("  ✓ ПРАВИЛЬНЫЙ маршрут: __xscale_cache_flush!")
        else:
            print("  ✗ НЕПРАВИЛЬНЫЙ маршрут!")

if first_xscale_match_pos is None:
    print("  ✗ ОШИБКА: PXA270 не совпадает ни с одной записью!")
    sys.exit(1)

with open(HEAD_S, 'w') as f:
    f.write(content)
print(f"\nФайл записан. {nlines} → {content.count(chr(10))} строк")
PYEOF

echo ""
echo "--- Изменения в head.S ---"
grep -n "0x6905\|0x69050\|xscale\|xscale_cache" "$HEAD_S" | head -20 || true

# ===== ШАГ 3: Патч =====
echo ""
echo "=== STEP 3: Генерация патча ==="
cd "$KERNEL"
if git diff --stat arch/arm/boot/compressed/head.S 2>/dev/null | grep -q head.S; then
    git diff arch/arm/boot/compressed/head.S > "$PATCHFILE"
else
    diff -u "${HEAD_S}.orig_xscale_backup" "$HEAD_S" > "$PATCHFILE" || true
fi
echo "Патч ($(wc -l < $PATCHFILE) строк):"
cat "$PATCHFILE"

# ===== ШАГ 4: Сборка ядра =====
echo ""
echo "=== STEP 4: Сборка ядра ($(date)) ==="
cd "$KERNEL"
make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- zImage -j4 2>&1 | \
    grep -E "^arch|error:|Error|warning: unused|LD |Kernel:|zImage|Image " || true

ZIMAGE=$KERNEL/arch/arm/boot/zImage
if [ ! -f "$ZIMAGE" ]; then
    echo "ERROR: zImage не создан. Полный вывод:"
    make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- zImage -j1 2>&1 | tail -30
    exit 1
fi
echo "✓ zImage: $(ls -lh $ZIMAGE | awk '{print $5, $6, $7, $8}')"
cp -f "$ZIMAGE" "$SHARED/zImage-2.6.32-xscale-fix"

# ===== ШАГ 5: SD-образ =====
echo ""
echo "=== STEP 5: SD-образ ($(date)) ==="
BASE_GZ="$ARTDIR/sd-2632-leds12.img.gz"
OUTIMG=/tmp/sd-xscale-fix.img
OUTGZ="$ARTDIR/sd-2632-xscale-fix.img.gz"
BOOT_MNT=/mnt/zaurus-boot
ROOT_MNT=/mnt/zaurus-root
LOOP=

cleanup_sd() {
    set +e; sync
    mountpoint -q "$BOOT_MNT" 2>/dev/null && umount "$BOOT_MNT"
    mountpoint -q "$ROOT_MNT" 2>/dev/null && umount "$ROOT_MNT"
    [ -n "${LOOP:-}" ] && /usr/sbin/losetup -d "$LOOP" 2>/dev/null
}
trap cleanup_sd EXIT

mkdir -p "$BOOT_MNT" "$ROOT_MNT"
rm -f "$OUTIMG" "$OUTGZ"

echo "Распаковка $BASE_GZ..."
gzip -cd "$BASE_GZ" > "$OUTIMG"
LOOP=$(/usr/sbin/losetup -f --show -P "$OUTIMG")
echo "Loop device: $LOOP"
mount "${LOOP}p1" "$BOOT_MNT"
mount "${LOOP}p2" "$ROOT_MNT"

# Заменяем ядро
cp -f "$ZIMAGE" "$BOOT_MNT/zImage"
cp -f "$ZIMAGE" "$BOOT_MNT/zImage-2632-xscale-fix"
[ -d "$BOOT_MNT/boot" ] && {
    cp -f "$ZIMAGE" "$BOOT_MNT/boot/zImage"
    cp -f "$ZIMAGE" "$BOOT_MNT/boot/zImage-2632-xscale-fix"
}

# Обновляем boot.cfg
for CFG in "$BOOT_MNT/boot/boot.cfg" "$BOOT_MNT/boot.cfg"; do
    [ -f "$CFG" ] || continue
    cp -f "$CFG" "${CFG}.bak"
    python3 - "$CFG" << 'PYCFG'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
old = p.read_text()
new = (
    "LABEL=2.6.32 XScale decompressor fix (PXA270 proc_types)\n"
    "KERNEL=/zImage-2632-xscale-fix\n"
    "APPEND=root=/dev/mmcblk0p2 rootfstype=ext2 rw rootwait console=tty1 fbcon=rotate:1\n"
    "\n"
)
p.write_text(new + old)
print(f"  boot.cfg: {p}")
PYCFG
    break
done

sync
umount "$BOOT_MNT" 2>/dev/null || true
umount "$ROOT_MNT" 2>/dev/null || true
/usr/sbin/losetup -d "$LOOP"; LOOP=
trap - EXIT

gzip -c "$OUTIMG" > "$OUTGZ"
rm -f "$OUTIMG"
ls -lh "$OUTGZ"
echo "✓ SD: $OUTGZ"

# ===== ШАГ 6: Сохранить патч =====
echo ""
echo "=== STEP 6: Сохранение ==="
cp -f "$PATCHFILE" "$SHARED/patches/fix-xscale-decompressor-2.6.32.patch"
echo "✓ Патч: $SHARED/patches/fix-xscale-decompressor-2.6.32.patch"

echo ""
echo "=============================================="
echo "ВСЁ ГОТОВО: $(date)"
echo "  zImage: $SHARED/zImage-2.6.32-xscale-fix"
echo "  SD:     $OUTGZ"
echo "  Патч:   $PATCHFILE"
echo "  Лог:    $LOG"
echo "=============================================="
