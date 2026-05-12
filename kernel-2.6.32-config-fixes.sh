#!/bin/sh
# Apply config fixes to /home/parallels/linux-2.6.32/.config in the VM.
# Usage (in VM):
#   cd /home/parallels/linux-2.6.32
#   sh ~/this-script.sh
#   make ARCH=arm CROSS_COMPILE=... oldconfig   # accept defaults / N for new
#   make ARCH=arm ... -j2 zImage modules
#
# Idempotent: safe to re-run.

CFG=${1:-.config}
[ -f "$CFG" ] || { echo "no $CFG"; exit 1; }
BACKUP="${CFG}.pre-fixes.$(date +%s)"
cp -a "$CFG" "$BACKUP"

# Helper: set a CONFIG_X to a given value (y/m/n)
set_cfg() {
    name="$1"; val="$2"
    case "$val" in
        y|m)
            # If the line exists (=y/=m/=n/is not set), replace it
            if grep -qE "^(CONFIG_${name}=|# CONFIG_${name} is not set)" "$CFG"; then
                sed -i "s|^CONFIG_${name}=.*|CONFIG_${name}=${val}|; s|^# CONFIG_${name} is not set|CONFIG_${name}=${val}|" "$CFG"
            else
                echo "CONFIG_${name}=${val}" >> "$CFG"
            fi
            ;;
        n)
            sed -i "s|^CONFIG_${name}=.*|# CONFIG_${name} is not set|" "$CFG"
            ;;
    esac
}

# === CRITICAL fixes ===
set_cfg IWMMXT n                    # KB rule, Cacko stability
set_cfg POWER_SUPPLY y              # sharpsl_pm needs it for battery class

# === RAM optimization ===
set_cfg SLUB n
set_cfg SLOB y
set_cfg CC_OPTIMIZE_FOR_SIZE y
set_cfg PROFILING n
set_cfg OPROFILE n

# === RTC: match the working Cacko/Poky Spitz line ===
# Cacko-era Spitz kernels exposed a real rtc0 through the SA1100/PXA RTC
# driver. Our current 2.6.32 line dropped RTC_CLASS entirely, which removes
# /dev/rtc*, /proc/driver/rtc and hctosys behavior.
set_cfg RTC_CLASS y
set_cfg RTC_HCTOSYS y
set_cfg RTC_INTF_SYSFS y
set_cfg RTC_INTF_PROC y
set_cfg RTC_INTF_DEV y
set_cfg RTC_DRV_SA1100 y

# === Cacko OSS audio compat ===
set_cfg SND_PCM_OSS m
set_cfg SND_MIXER_OSS m

# === Bring-up sanity: align config with the actual 2.6.32 Spitz board file ===
# arch/arm/mach-pxa/spitz.c in our 2.6.32 tree already instantiates:
#   - "matrix-keypad" (not the legacy spitzkbd platform device)
#   - "leds-gpio"    (not the old corgi/sharpsl LED path)
# If we keep the historical 2.6.21-era symbols, the board file and config
# silently diverge and we lose devices during bring-up for the wrong reason.
set_cfg KEYBOARD_SPITZ n
set_cfg KEYBOARD_MATRIX y
set_cfg NEW_LEDS y
set_cfg LEDS_CLASS y
set_cfg LEDS_GPIO y
set_cfg LEDS_TRIGGERS y

# === Optional trims ===
set_cfg SCSI n
set_cfg DEBUG_FS n
set_cfg JFFS2_RUBIN n               # keep only ZLIB+RTIME

# === Battery-life optimizations (PDA on battery) ===
set_cfg NO_HZ y                     # tickless idle, big win on idle CPU
# HIGH_RES_TIMERS — keep off; HZ=100 is enough for Qtopia and HRT is heavy

# === RCU: TINY_RCU is for UP embedded, TREE_RCU is for SMP ===
set_cfg TREE_RCU n
set_cfg TINY_RCU y                  # ~50-80 KB smaller, designed for UP embedded

# === Wi-Fi/BT modules already present in current .config — verified ===
# CONFIG_HOSTAP_CS=m  CONFIG_HOSTAP_FIRMWARE=y  CONFIG_LIBERTAS_SDIO=m
# CONFIG_BT_HCIUART=y  CONFIG_BT_HCIBCM203X=m  CONFIG_SERIAL_8250_CS=m
# (no action needed — leave as is)

# === USB gadget already correct (USB_ETH=m + USB_ETH_RNDIS=y → dual-config) ===
# (no action needed — leave as is)

# === KALLSYMS — turn off only AFTER stable boot ===
# set_cfg KALLSYMS n

# === STORAGE: switch ide-cs → pata_pcmcia (REQUIRED для QEMU boot) ===
# ДИАГНОЗ: ide-cs не биндится к QEMU CF slot — QEMU не эмулирует CIS FUNCID=4.
# pata_pcmcia (libata) работает так же как в 3.11.3. root: /dev/hda → /dev/sda
# Подробно: DIAGNOSIS_2632_IDE.md
set_cfg IDE                 n
set_cfg BLK_DEV_IDECS       n
set_cfg IDE_GD              n
set_cfg IDE_GD_ATA          n
set_cfg IDE_PROC_FS         n
set_cfg ATA                 y
set_cfg ATA_SFF             y
set_cfg ATA_BMDMA           y
set_cfg PATA_PCMCIA         y   # CF/microdrive через PCMCIA — работает в QEMU и на железе
set_cfg PATA_PXA            y   # PXA native IDE controller
set_cfg SCSI                y   # libata требует SCSI disk layer
set_cfg SCSI_DMA            y
set_cfg SCSI_PROC_FS        y
set_cfg BLK_DEV_SD          y   # /dev/sda — disk ноды через sd_mod
set_cfg SCSI_LOWLEVEL       y   # нужен для libata path в 2.6.32 (в 3.11.3 переименован в SCSI_MOD)

echo "patches applied to $CFG"
echo "diff with previous backup:"
diff "$BACKUP" "$CFG" | head -30 || true
