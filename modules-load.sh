#!/bin/sh
# Load modules for Linux 2.6.32 kernel on SL-C3100 (borzoi).
# Run after boot once kernel + /lib/modules/2.6.32/ are in place.

set -e

# --- Wireless ---
# WL-1100CF Prism2 PCMCIA Wi-Fi
modprobe hostap          || true
modprobe hostap_cs       || true

# Palm WiFi SD (Marvell 88W8385 over SDIO)
# Requires firmware /lib/firmware/libertas/sd8385_helper.bin + sd8385.bin
modprobe libertas        || true
modprobe libertas_sdio   || true

# --- Bluetooth ---
# Core (CONFIG_BT=y → встроено в kernel, modprobe вернёт "module not found",
# это нормально, модуля нет потому что core внутри vmlinux):
modprobe bluetooth 2>/dev/null || true   # ожидаемо "not found", core уже built-in
# Эти — реальные .ko:
modprobe l2cap           || true
modprobe rfcomm          || true
# DLink BT CF (BCM2035): UART-over-PCMCIA + BCM firmware loader
modprobe btuart_cs       || true
modprobe bcm203x         || true

# --- Serial-over-PCMCIA (CF GPS, CF barcode reader) ---
# Creates /dev/ttyS{1,2,...} when card is inserted.
modprobe serial_cs       || true

# --- USB networking gadget (Zaurus → host) ---
# Sets up /dev/usb0; modprobe also creates RNDIS + CDC-ECM dual config.
# macOS detects CDC-ECM natively, no kext needed.
modprobe g_ether         || true

# --- USB-HID (USB barcode readers etc.) ---
modprobe usbhid          || true

echo "modules loaded. lsmod | head -30:"
lsmod | head -30
