#!/bin/sh
# =============================================================================
# 0007-config-ide-to-pata-pcmcia.sh
# Переключает 2.6.32 с устаревшего IDE-CS на libata + pata_pcmcia
#
# ДИАГНОЗ:
#   ide-cs (старый PCMCIA IDE) не биндится к QEMU-эмулированному CF диску.
#   Причина: QEMU не эмулирует CIS CISTPL_FUNCID=4 (Fixed Disk), на который
#   рассчитан ide-cs. В итоге pcmcia matching не срабатывает → /dev/hda не
#   появляется → VFS panic при root=/dev/hda.
#
#   pata_pcmcia (libata) в 3.11.3 РАБОТАЕТ с тем же QEMU borzoi.
#   На реальном C3100 microdrive (Hitachi 4GB CF-ATA) тоже работает через
#   pata_pcmcia → /dev/sda (вместо /dev/hda как в stock 2.4.20).
#
# РЕЗУЛЬТАТ после применения:
#   - root device: /dev/sda (вместо /dev/hda)
#   - QEMU: root=/dev/sda rootfstype=ext2 rw rootwait
#   - real HW: root=/dev/sda (microdrive) или /dev/sda2 (SD)
#
# ЗАПУСК в VM:
#   cd /home/parallels/linux-2.6.32
#   sh /media/psf/zaurus/patches/kernel-2.6.32/0007-config-ide-to-pata-pcmcia.sh
#   make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- oldconfig
#   make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- KCFLAGS="-fcommon -fgnu89-inline" -j4 zImage modules
# =============================================================================
set -e

CFG="${1:-.config}"
[ -f "$CFG" ] || { echo "ERROR: $CFG not found"; exit 1; }
BACKUP="${CFG}.pre-pata-$(date +%s)"
cp -a "$CFG" "$BACKUP"
echo "Backup: $BACKUP"

fix() {
    name="$1"; val="$2"
    case "$val" in
        y|m)
            if grep -qE "^(CONFIG_${name}=|# CONFIG_${name} is not set)" "$CFG"; then
                sed -i "s|^CONFIG_${name}=.*|CONFIG_${name}=${val}|; \
                        s|^# CONFIG_${name} is not set|CONFIG_${name}=${val}|" "$CFG"
            else
                echo "CONFIG_${name}=${val}" >> "$CFG"
            fi
            ;;
        n)
            if grep -qE "^CONFIG_${name}=" "$CFG"; then
                sed -i "s|^CONFIG_${name}=.*|# CONFIG_${name} is not set|" "$CFG"
            fi
            # already "# not set" → no action needed
            ;;
    esac
}

echo "--- Disabling old IDE subsystem ---"
fix IDE                 n   # убираем legacy IDE core
fix BLK_DEV_IDECS       n   # убираем ide-cs (PCMCIA IDE)
fix IDE_GD              n
fix IDE_GD_ATA          n
fix IDE_PROC_FS         n
fix BLK_DEV_IDE_SATA    n

echo "--- Enabling libata + pata_pcmcia ---"
fix ATA                 y   # libata core (зависимость pata_pcmcia + BLK_DEV_SD)
fix ATA_SFF             y   # legacy SFF support (нужен pata_pcmcia)
fix ATA_BMDMA           y   # Bus Master DMA (SFF зависимость)
fix PATA_PCMCIA         y   # pata_pcmcia driver — работает с QEMU borzoi CF slot
fix PATA_PXA            y   # PXA native IDE (дополнительно, как в 3.11.3)

echo "--- Enabling SCSI disk layer (libata requires it) ---"
fix SCSI                y   # libata использует SCSI disk layer
fix SCSI_DMA            y
fix SCSI_PROC_FS        y
fix BLK_DEV_SD          y   # /dev/sda — disk ноды через sd_mod

echo "--- Disabling IDE-specific SCSI lowlevel (конфликт с libata) ---"
fix SCSI_LOWLEVEL        y   # нужен для libata + sd_mod цепочки в 2.6.32
fix SCSI_LOWLEVEL_PCMCIA  n   # старые PCMCIA SCSI — не нужны

echo ""
echo "Done. Now run:"
echo "  make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- oldconfig"
echo "  make ARCH=arm CROSS_COMPILE=arm-linux-gnueabi- KCFLAGS=\"-fcommon -fgnu89-inline\" -j4 zImage modules"
echo ""
echo "Root device changes: /dev/hda → /dev/sda"
echo "QEMU: root=/dev/sda rootfstype=ext2 rw rootwait"
echo "kexecboot: root=/dev/sda2 (SD), root=/dev/sda (microdrive raw)"
