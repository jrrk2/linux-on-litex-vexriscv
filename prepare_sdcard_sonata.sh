#!/bin/bash
#
# Prepare an SD card for booting LiteX Linux on the Sonata board.
#
# Usage: sudo ./prepare_sdcard_sonata.sh /dev/sdX
#
# This creates a FAT32 partition and copies boot files with addresses
# configured for the 8MB HyperRAM (0x40000000 - 0x407FFFFF).
#

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
IMAGES_DIR="$SCRIPT_DIR/images"

if [ -z "$1" ]; then
    echo "Usage: sudo $0 /dev/sdX"
    echo ""
    echo "WARNING: This will ERASE ALL DATA on the specified device!"
    echo ""
    echo "Available block devices:"
    lsblk -d -o NAME,SIZE,MODEL | grep -v "loop"
    exit 1
fi

DEVICE="$1"

if [ ! -b "$DEVICE" ]; then
    echo "Error: $DEVICE is not a block device"
    exit 1
fi

if [ "$(id -u)" -ne 0 ]; then
    echo "Error: This script must be run as root (sudo)"
    exit 1
fi

# Safety check
echo "WARNING: This will ERASE ALL DATA on $DEVICE"
echo ""
lsblk "$DEVICE"
echo ""
read -p "Are you sure? Type 'yes' to continue: " CONFIRM
if [ "$CONFIRM" != "yes" ]; then
    echo "Aborted."
    exit 1
fi

# Unmount any existing partitions
umount "${DEVICE}"* 2>/dev/null || true

echo "==> Partitioning $DEVICE..."
parted "$DEVICE" --script mklabel msdos
parted "$DEVICE" --script mkpart primary fat32 1MiB 20MiB
parted "$DEVICE" --script set 1 boot on

# Determine partition name (sdb1 vs mmcblk0p1)
if [[ "$DEVICE" == *"mmcblk"* ]] || [[ "$DEVICE" == *"nvme"* ]]; then
    PART1="${DEVICE}p1"
else
    PART1="${DEVICE}1"
fi

echo "==> Formatting ${PART1} as FAT32..."
mkfs.vfat -F 32 "$PART1"

echo "==> Mounting..."
MOUNT_DIR=$(mktemp -d)
mount "$PART1" "$MOUNT_DIR"

echo "==> Copying boot files..."

# boot.json - Sonata-specific addresses for 8MB HyperRAM
cp "$IMAGES_DIR/boot_sonata.json" "$MOUNT_DIR/boot.json"
echo "  boot.json (Sonata addresses for 8MB HyperRAM)"

# Linux kernel
cp "$IMAGES_DIR/Image" "$MOUNT_DIR/Image"
echo "  Image ($(du -h "$IMAGES_DIR/Image" | cut -f1) kernel)"

# Device tree
cp "$IMAGES_DIR/rv32.dtb" "$MOUNT_DIR/rv32.dtb"
echo "  rv32.dtb (device tree)"

# Root filesystem (compressed to fit in 8MB RAM, named rootfs.cpio for boot.json)
cp "$IMAGES_DIR/rootfs.cpio.gz" "$MOUNT_DIR/rootfs.cpio"
echo "  rootfs.cpio ($(du -h "$IMAGES_DIR/rootfs.cpio.gz" | cut -f1) compressed initramfs)"

# OpenSBI firmware
cp "$IMAGES_DIR/opensbi.bin" "$MOUNT_DIR/opensbi.bin"
echo "  opensbi.bin ($(du -h "$IMAGES_DIR/opensbi.bin" | cut -f1) OpenSBI)"

echo ""
echo "==> SD card contents:"
ls -lh "$MOUNT_DIR/"

echo ""
echo "==> Memory layout (8MB HyperRAM):"
echo "  0x40000000  Image        (Linux kernel)"
echo "  0x40400000  rootfs.cpio.gz (compressed initramfs)"
echo "  0x40770000  rv32.dtb     (device tree)"
echo "  0x40780000  opensbi.bin  (OpenSBI firmware, boot entry)"
echo "  0x40800000  --- end of 8MB ---"

echo ""
echo "==> Syncing and unmounting..."
sync
umount "$MOUNT_DIR"
rmdir "$MOUNT_DIR"

echo ""
echo "Done! SD card is ready."
echo ""
echo "Next steps:"
echo "  1. Insert SD card into Sonata board"
echo "  2. Load bitstream: openFPGALoader -c ft232 build/sonata/gateware/sonata.bit"
echo "  3. Connect serial: litex_term /dev/ttyUSB0"
echo "  4. LiteX BIOS will auto-detect SD card and boot from boot.json"
