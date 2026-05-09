#!/bin/sh
# cacko-surgery/apply.sh — make Cacko 1.23 rootfs (jffs2 mtd2) bootable on Linux 2.6.32
#
# Run ON the Zaurus, AFTER booting 2.6.32 with init=/bin/sh (or any way that gives
# a writable shell on Cacko's mtd2 jffs2). Then `sh /path/apply.sh`.
#
# Why: Cacko 1.23 init.d expects devfs/devfsd (removed in 2.6.18) and Sharp-specific
# /dev nodes (sharp_pm, touchscreen, etc.) with 2.4.x major/minor. This script:
#
#   1. Backs up /etc to /etc/.pre-surgery.bak/ + manifest
#   2. Comments out 'mount -t devfs ...' (kernel CONFIG_DEVTMPFS_MOUNT=y handles it)
#   3. Comments out devfsd invocations (devtmpfs auto-populates — no replacement needed)
#   4. Installs /etc/rc.d/rc.cacko-compat-dev — creates compat /dev symlinks/stubs
#   5. Installs /etc/rc.d/rc.modules-2.6 — modprobe Sharp/Wi-Fi modules
#   6. Installs /etc/rc.d/rc.local — fixes Cacko 1.23 known bug + USB net + swap
#   7. Patches /etc/inittab to invoke the new rc.* and ensure tty1 getty
#
# Idempotent (re-run safe via marker file). Reversible (--rollback).
#
# IMPORTANT CAVEAT: this script was written WITHOUT direct access to Cacko's
# rootfs files (Sharp's initrd.bin is in proprietary container, can't extract on
# dev host). It searches and patches by pattern. First run with --dry-run; verify
# what it would change; then --apply.
#
# Compatibility: targets busybox 1.0.x ash (Cacko era) — avoids GNU-only flags
# like sed -i, find -regex, set -o pipefail.

readonly SCRIPT_VERSION="0.1"
readonly BACKUP_DIR="/etc/.pre-surgery.bak"
readonly MARKER_FILE="/etc/.cacko-surgery-applied"
readonly LOGFILE="/tmp/cacko-surgery.log"
readonly OURS_TAG="cacko-surgery-v${SCRIPT_VERSION}"

# === Logging ========================================================
log()  { echo "[surgery] $*";    echo "[surgery] $*" >> "$LOGFILE" 2>/dev/null; }
warn() { echo "[surgery WARN] $*" >&2; echo "[WARN] $*" >> "$LOGFILE" 2>/dev/null; }
die()  { echo "[surgery FATAL] $*" >&2; echo "[FATAL] $*" >> "$LOGFILE" 2>/dev/null; exit 1; }

# === Defensive helpers =============================================
# In-place file edit without GNU sed -i. Each subsequent arg is one sed expression;
# they're applied in order, atomically (write to temp, then mv).
sed_inplace() {
    f="$1"; shift
    [ -f "$f" ] || return 1
    tmp="${f}.surg.$$"
    cp "$f" "$tmp" || return 1
    for expr; do
        sed "$expr" "$tmp" > "${tmp}.b" || { rm -f "$tmp" "${tmp}.b"; return 1; }
        mv "${tmp}.b" "$tmp"
    done
    cat "$tmp" > "$f"
    rm -f "$tmp"
}

# === Phase 0: sanity ===============================================
phase_0_check() {
    log "=== Phase 0: sanity ==="
    [ "$(id -u 2>/dev/null || echo 0)" = "0" ] || die "must run as root"

    KVER=$(uname -r 2>/dev/null || echo "?")
    case "$KVER" in
        2.6.*)  log "kernel $KVER OK" ;;
        2.4.*)  die "kernel is 2.4 ($KVER); surgery would break Cacko native boot. Boot 2.6.32 first." ;;
        3.*|4.*|5.*) warn "kernel $KVER is newer than 2.6 — surgery still applies, but check rc.modules-2.6 module names" ;;
        *)      warn "unexpected kernel '$KVER' — proceeding" ;;
    esac

    [ -f /etc/inittab ] || die "/etc/inittab missing — not a Cacko rootfs?"
    [ -d /etc/init.d ] || warn "/etc/init.d missing"
    [ -d /etc/rc.d ]   || warn "/etc/rc.d missing"

    # rootfs writability (mtd2 mounted ro by default in our boot.cfg)
    if ! ( : > /etc/.surgery-write-test ) 2>/dev/null; then
        log "rootfs is read-only — attempting remount,rw..."
        mount -o remount,rw / 2>/dev/null || die "can't remount / rw — check kernel CONFIG_JFFS2_FS_WRITEBUFFER=y"
        ( : > /etc/.surgery-write-test ) 2>/dev/null || die "still cannot write to /etc"
    fi
    rm -f /etc/.surgery-write-test

    # Cacko detection (best-effort)
    if [ -f /etc/Cacko-version ] || grep -qi cacko /etc/issue 2>/dev/null \
       || [ -d /home/QtPalmtop ] || [ -d /opt/QtPalmtop ]; then
        log "Cacko markers found"
    else
        warn "no obvious Cacko markers — proceeding anyway"
    fi

    # Idempotency: refuse re-apply unless marker removed
    if [ -f "$MARKER_FILE" ]; then
        warn "surgery already applied:"
        cat "$MARKER_FILE" 2>/dev/null
        warn "to re-apply: rm $MARKER_FILE first"
        exit 0
    fi

    log "phase 0 passed"
}

# === Phase 1: backup ===============================================
phase_1_backup() {
    log "=== Phase 1: backup /etc ==="
    mkdir -p "$BACKUP_DIR"
    : > "$BACKUP_DIR/MANIFEST"

    if cp -a /etc/inittab "$BACKUP_DIR/" 2>/dev/null; then
        echo "/etc/inittab" >> "$BACKUP_DIR/MANIFEST"
    fi

    for d in init.d rc.d hotplug usbmgr sysconfig; do
        if [ -d "/etc/$d" ]; then
            cp -a "/etc/$d" "$BACKUP_DIR/" 2>/dev/null && echo "/etc/$d" >> "$BACKUP_DIR/MANIFEST"
        fi
    done

    # Forensics: full /etc tree listing
    ( cd / && find etc -type f 2>/dev/null ) > "$BACKUP_DIR/etc.listing.txt" 2>/dev/null

    log "phase 1 done: backup size $(du -sh "$BACKUP_DIR" 2>/dev/null | cut -f1 || echo unknown)"
}

# === Phase 2: comment out devfs/devfsd in init scripts =============
phase_2_devfs() {
    log "=== Phase 2: patch devfs/devfsd in init scripts ==="
    found=0; patched=0; skipped=0

    # Use find for portable file enumeration (busybox find is fine).
    # Limit depth to avoid scanning entire rootfs.
    SEARCH_ROOTS="/etc/init.d /etc/rc.d /etc/hotplug /etc/usbmgr /sbin /usr/sbin"
    for root in $SEARCH_ROOTS; do
        [ -d "$root" ] || continue
        # find all regular files; check shebang; grep for devfs|devfsd
        FILES=$(find "$root" -maxdepth 4 -type f 2>/dev/null)
        for f in $FILES; do
            [ -f "$f" ] || continue
            # Must look like a script
            head -n 1 "$f" 2>/dev/null | grep -q '^#!' || continue
            # Must mention devfs or devfsd
            grep -E 'devfs|devfsd' "$f" >/dev/null 2>&1 || continue

            found=$((found + 1))

            # Skip if already patched
            if grep "$OURS_TAG" "$f" >/dev/null 2>&1; then
                skipped=$((skipped + 1))
                log "  skip (already): $f"
                continue
            fi

            log "  patch: $f"

            # One sed program with branching:
            #   1) skip lines whose first non-ws char is '#' (already commented)
            #   2) skip lines that look like echo/printf statements (avoid
            #      false-positive commenting of strings like echo "devfsd not found")
            #   3) if remaining line matches 'mount -t devfs' → prefix-comment
            #   4) if remaining line matches 'devfsd' → prefix-comment
            sed_inplace "$f" '
/^[[:space:]]*#/b
/^[[:space:]]*echo[[:space:]]/b
/^[[:space:]]*printf[[:space:]]/b
/mount[[:space:]]\{1,\}-t[[:space:]]\{1,\}devfs/{
  s|^|## '"$OURS_TAG"': |
  b
}
/devfsd/{
  s|^|## '"$OURS_TAG"': |
}
'

            patched=$((patched + 1))
        done
    done

    log "phase 2 done: found=$found patched=$patched skipped=$skipped"
}

# === Phase 3: patch /etc/inittab ===================================
phase_3_inittab() {
    log "=== Phase 3: /etc/inittab ==="
    [ -f /etc/inittab ] || { warn "no /etc/inittab"; return; }

    cp -a /etc/inittab "$BACKUP_DIR/inittab.surgery-orig" 2>/dev/null

    # Comment any non-commented line referencing devfsd
    sed_inplace /etc/inittab '
/^[[:space:]]*#/b
/devfsd/{
  s|^|## '"$OURS_TAG"': |
}
'

    # Ensure tty1 getty exists (fallback console)
    if ! grep -E '^[^#]*:[0-9]+:respawn:.*getty.*tty1' /etc/inittab >/dev/null 2>&1; then
        log "  adding tty1 getty"
        printf '\n## %s: tty1 getty fallback\n1:23:respawn:/sbin/getty -L 115200 tty1 vt100\n' \
            "$OURS_TAG" >> /etc/inittab
    fi

    log "phase 3 done"
}

# === Phase 4: install /dev compat creator ==========================
phase_4_compat_dev() {
    log "=== Phase 4: install rc.cacko-compat-dev ==="
    mkdir -p /etc/rc.d

    cat > /etc/rc.d/rc.cacko-compat-dev <<'COMPATEOF'
#!/bin/sh
# /etc/rc.d/rc.cacko-compat-dev — installed by cacko-surgery
# Bridges Cacko 1.23 /dev expectations to mainline 2.6.32 layout.
# Idempotent: every op wrapped with || true.

# Ensure devtmpfs is mounted (kernel CONFIG_DEVTMPFS_MOUNT=y should have done it
# already; this is a fallback in case it didn't).
if ! grep -q "^devtmpfs /dev " /proc/mounts 2>/dev/null; then
    mount -t devtmpfs devtmpfs /dev 2>/dev/null \
        || mount -t tmpfs    tmpfs    /dev 2>/dev/null \
        || true
fi

# === Touchscreen: Cacko expects /dev/touchscreen, /dev/ts ===
# Mainline ads7846 → /dev/input/event0 (assumes ads7846 is the only/first input dev)
if [ -e /dev/input/event0 ]; then
    [ -e /dev/touchscreen ] || ln -sf input/event0 /dev/touchscreen 2>/dev/null
    [ -e /dev/ts ]          || ln -sf input/event0 /dev/ts          2>/dev/null
fi

# === Sharp-proprietary /dev/sharp_* — stub as /dev/null clones ===
# Cacko apps that open() these get a working fd; ioctl() returns -EINVAL.
# Better than -ENOENT (apps usually have || error path on ioctl, not on open).
for n in sharp_pm sharp_buz sharp_led sharp_kbdctl sharp_tssync; do
    [ -e "/dev/$n" ] || mknod "/dev/$n" c 1 3 2>/dev/null   # c 1 3 = /dev/null
done

# === OSS sound aliases ===
# Requires kernel CONFIG_SND_PCM_OSS=y CONFIG_SND_MIXER_OSS=y. If those are =m,
# /etc/rc.d/rc.modules-2.6 modprobes them.
if [ -d /dev/snd ]; then
    [ -e /dev/dsp ]   || ln -sf snd/pcmC0D0p  /dev/dsp   2>/dev/null
    [ -e /dev/mixer ] || ln -sf snd/controlC0 /dev/mixer 2>/dev/null
fi

# === Battery shim ===
# Cacko reads /proc/sharp_battery_status. Mainline: /sys/class/power_supply/sharpsl-battery/.
# Spawn a tiny poller that writes /tmp/sharp_battery_status, symlink from /proc.
if [ ! -f /tmp/sharp_battery_status ] \
   && [ -e /sys/class/power_supply/sharpsl-battery/capacity ]; then
    (
        while :; do
            cap=$(cat /sys/class/power_supply/sharpsl-battery/capacity 2>/dev/null)
            [ -n "$cap" ] && echo "0 $cap 100 0" > /tmp/sharp_battery_status 2>/dev/null
            sleep 10
        done
    ) </dev/null >/dev/null 2>&1 &
fi

echo "[rc.cacko-compat-dev] done $(date 2>/dev/null)" >> /tmp/rc.compat.log 2>/dev/null
exit 0
COMPATEOF
    chmod +x /etc/rc.d/rc.cacko-compat-dev

    log "phase 4 done"
}

# === Phase 5: 2.6.32 modules loader ================================
phase_5_modules() {
    log "=== Phase 5: install rc.modules-2.6 ==="

    cat > /etc/rc.d/rc.modules-2.6 <<'MODSEOF'
#!/bin/sh
# /etc/rc.d/rc.modules-2.6 — installed by cacko-surgery
# Loads 2.6.32 kernel modules. Skipped on 2.4.

KVER=$(uname -r 2>/dev/null)
case "$KVER" in 2.6.*) ;; *) exit 0 ;; esac

MODDIR="/lib/modules/$KVER"
[ -d "$MODDIR" ] || { echo "no $MODDIR" > /tmp/rc.modules.log; exit 0; }

# Ensure depmod has run
[ -f "$MODDIR/modules.dep" ] || depmod -a 2>/dev/null

# Sharp/Spitz hardware modules (mostly built-in; modprobe is no-op if already in)
for mod in sharpsl_pm corgi_lcd corgi_bl ads7846 spitzkbd pxa27x_keypad wm8750; do
    modprobe "$mod" 2>/dev/null
done

# OSS emulation (only if =m in .config; if =y already in kernel)
modprobe snd_pcm_oss   2>/dev/null
modprobe snd_mixer_oss 2>/dev/null

# USB-net (gadget mode). Cacko-fixes/rc.local also handles this with delay;
# loading here too is idempotent.
modprobe g_ether 2>/dev/null

echo "[rc.modules-2.6] done $(date 2>/dev/null)" > /tmp/rc.modules.log
exit 0
MODSEOF
    chmod +x /etc/rc.d/rc.modules-2.6

    log "phase 5 done"
}

# === Phase 6: rc.local =============================================
phase_6_rc_local() {
    log "=== Phase 6: rc.local ==="

    if [ -f /etc/rc.d/rc.local ] && grep -q "$OURS_TAG" /etc/rc.d/rc.local 2>/dev/null; then
        log "  rc.local already has our marker — skipped"
        return
    fi
    [ -f /etc/rc.d/rc.local ] && cp -a /etc/rc.d/rc.local "$BACKUP_DIR/rc.local.surgery-orig" 2>/dev/null

    cat > /etc/rc.d/rc.local <<'RCLEOF'
#!/bin/sh
# /etc/rc.d/rc.local — installed by cacko-surgery (cacko-surgery-v0.1)
# Cacko 1.23 has a known bug: rc.local exists but isn't called natively.
# Hooked from inittab via ::once: by phase 7.

KVER=$(uname -r 2>/dev/null)
case "$KVER" in
    2.6.*)
        # Hot-loadable Wi-Fi/BT modules (deferred — wait briefly for cardmgr/pccardd)
        for m in hostap_cs libertas_sdio serial_cs btuart_cs bcm203x; do
            modprobe "$m" 2>/dev/null
        done

        # USB gadget networking (CDC-ECM/RNDIS dual)
        modprobe g_ether 2>/dev/null
        sleep 1
        ifconfig usb0 192.168.129.201 netmask 255.255.255.0 up 2>/dev/null
        ;;
esac

# Swap setup (32MB on rootfs).
# NOTE: mtd2 jffs2 is a poor swap host — wear+slow. Better: edit /etc/fstab to put
# swap on SD/microdrive ext partition. This is just a fallback.
if [ ! -f /swapfile ] && [ -w / ]; then
    dd if=/dev/zero of=/swapfile bs=1M count=32 2>/dev/null
    mkswap /swapfile 2>/dev/null
    chmod 600 /swapfile
fi
swapon /swapfile 2>/dev/null
swapon -a 2>/dev/null   # also any /etc/fstab swap entries

exit 0
RCLEOF
    chmod +x /etc/rc.d/rc.local
    log "  rc.local installed"
    log "phase 6 done"
}

# === Phase 7: hook rc.* into /etc/inittab =========================
phase_7_inittab_hooks() {
    log "=== Phase 7: hook rc.* into inittab ==="
    [ -f /etc/inittab ] || { warn "no inittab"; return; }

    need_hooks=0
    grep -q "rc.cacko-compat-dev" /etc/inittab 2>/dev/null || need_hooks=1
    grep -q "rc.modules-2.6"      /etc/inittab 2>/dev/null || need_hooks=1
    grep -q "rc.d/rc.local"       /etc/inittab 2>/dev/null || need_hooks=1

    if [ "$need_hooks" = "1" ]; then
        cat >> /etc/inittab <<INITEOF

## $OURS_TAG: 2.6.32 compat hooks
::sysinit:/etc/rc.d/rc.cacko-compat-dev
::sysinit:/etc/rc.d/rc.modules-2.6
::once:/etc/rc.d/rc.local
INITEOF
        log "  inittab hooks added"
    else
        log "  inittab already has all hooks"
    fi
    log "phase 7 done"
}

# === Phase 8: finalize ============================================
phase_8_finalize() {
    log "=== Phase 8: finalize ==="

    cat > "$MARKER_FILE" <<EOF
cacko-surgery v$SCRIPT_VERSION applied
date: $(date 2>/dev/null || echo unknown)
kernel: $(uname -r 2>/dev/null || echo unknown)
backup: $BACKUP_DIR

Files installed:
  /etc/rc.d/rc.cacko-compat-dev
  /etc/rc.d/rc.modules-2.6
  /etc/rc.d/rc.local

Files patched:
  /etc/inittab (devfsd commented; hooks added; tty1 getty)
  /etc/init.d/* and /etc/rc.d/* (devfs/devfsd commented)

Rollback: sh /path/apply.sh --rollback
EOF

    log ""
    log "=== Surgery complete ==="
    log "Marker: $MARKER_FILE"
    log "Backup: $BACKUP_DIR"
    log "Log:    $LOGFILE"
    log "Reboot OR 'kill -HUP 1' to apply inittab changes."
}

# === Rollback =====================================================
do_rollback() {
    log "=== ROLLBACK ==="
    [ -d "$BACKUP_DIR" ] || die "no backup at $BACKUP_DIR"

    # Try remount-rw if needed
    ( : > /etc/.rb-test ) 2>/dev/null || mount -o remount,rw / 2>/dev/null
    rm -f /etc/.rb-test

    [ -f "$BACKUP_DIR/inittab" ] && cp -a "$BACKUP_DIR/inittab" /etc/inittab && log "  restored /etc/inittab"

    for d in init.d rc.d hotplug usbmgr sysconfig; do
        if [ -d "$BACKUP_DIR/$d" ]; then
            rm -rf "/etc/$d" 2>/dev/null
            cp -a "$BACKUP_DIR/$d" "/etc/$d"
            log "  restored /etc/$d"
        fi
    done

    rm -f /etc/rc.d/rc.cacko-compat-dev \
          /etc/rc.d/rc.modules-2.6 \
          "$MARKER_FILE"

    log "rollback complete; reboot or kill -HUP 1"
}

# === Main =========================================================
main() {
    : > "$LOGFILE" 2>/dev/null

    case "${1:-}" in
        --dry-run)
            log "DRY-RUN mode (no changes made)"
            phase_0_check
            log "Would scan: /etc/init.d /etc/rc.d /etc/hotplug /etc/usbmgr /sbin /usr/sbin"
            log "Would patch: any script matching grep -E 'devfs|devfsd'"
            log "Would install: /etc/rc.d/{rc.cacko-compat-dev,rc.modules-2.6,rc.local}"
            log "Would patch /etc/inittab (devfsd entries commented; hooks added; tty1 getty)"
            ;;
        --rollback)
            do_rollback
            ;;
        ""|--apply)
            phase_0_check
            phase_1_backup
            phase_2_devfs
            phase_3_inittab
            phase_4_compat_dev
            phase_5_modules
            phase_6_rc_local
            phase_7_inittab_hooks
            phase_8_finalize
            ;;
        --help|-h)
            cat <<EOF
Usage: $0 [--apply | --dry-run | --rollback]

  --apply      apply surgery (default)
  --dry-run    sanity-check + describe; no changes
  --rollback   restore from $BACKUP_DIR

Run as root, ON the Zaurus, AFTER booting 2.6.32.
EOF
            ;;
        *)
            die "unknown arg: $1 (try --help)"
            ;;
    esac
}

main "$@"
