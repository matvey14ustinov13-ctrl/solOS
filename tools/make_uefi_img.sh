#!/usr/bin/env bash
# ===================================================================
#  make_uefi_img.sh — GPT-образ solOS с EFI System Partition (FAT32).
#
#  Содержимое ESP:
#    \EFI\BOOT\BOOTX64.EFI      — UEFI-загрузчик solOS
#    \EFI\SOLOS\KERNEL.BIN      — ядро
#
#  Образ работает в QEMU/OVMF и на реальных UEFI-ПК (USB/диск).
#  Требуются: mkfs.fat (dosfstools), mtools, sgdisk (gdisk), python3.
# ===================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

KERNEL_BIN="${KERNEL_BIN:-$ROOT/kernel/build/kernel.bin}"
EFI_LOADER="${EFI_LOADER:-$ROOT/kernel/build/BOOTX64.EFI}"
OUT="${OUT:-$ROOT/build/solOS-uefi.img}"
ESP_IMG="$ROOT/build/esp.img"

ESP_MB="${ESP_MB:-120}"
DISK_MB="${DISK_MB:-128}"

for t in mkfs.fat mcopy mmd sgdisk; do
    if ! command -v "$t" >/dev/null 2>&1; then
        echo "Error: required tool not found: $t" >&2
        exit 1
    fi
done

if [ ! -f "$KERNEL_BIN" ]; then
    echo "Error: kernel not found: $KERNEL_BIN (build kernel first)" >&2
    exit 1
fi
if [ ! -f "$EFI_LOADER" ]; then
    echo "Error: UEFI loader not found: $EFI_LOADER (build kernel first)" >&2
    exit 1
fi

mkdir -p "$ROOT/build"
rm -f "$ESP_IMG" "$OUT"

echo "==> Creating FAT32 ESP image (${ESP_MB} MiB)"
truncate -s "${ESP_MB}M" "$ESP_IMG"
mkfs.fat -F 32 -n SOLOS "$ESP_IMG" >/dev/null

mmd -i "$ESP_IMG" ::/EFI
mmd -i "$ESP_IMG" ::/EFI/BOOT
mmd -i "$ESP_IMG" ::/EFI/SOLOS
mcopy -i "$ESP_IMG" "$EFI_LOADER"  ::/EFI/BOOT/BOOTX64.EFI
mcopy -i "$ESP_IMG" "$KERNEL_BIN" ::/EFI/SOLOS/KERNEL.BIN

echo "==> Creating GPT disk image (${DISK_MB} MiB)"
truncate -s "${DISK_MB}M" "$OUT"
sgdisk -o -n 1:2048:0 -t 1:ef00 -c 1:EFI "$OUT" >/dev/null

# ESP начинается с LBA 2048 = смещение 1 MiB.
dd if="$ESP_IMG" of="$OUT" bs=1M seek=1 conv=notrunc status=none
rm -f "$ESP_IMG"

SIZE="$(wc -c < "$OUT" | tr -d ' ')"
echo "==> UEFI image built: build/solOS-uefi.img ($SIZE bytes)"
