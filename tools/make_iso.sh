#!/usr/bin/env bash
# ===================================================================
#  make_iso.sh - build bootable El Torito ISO for solOS
#
#  The resulting image is also bootable from USB in Legacy BIOS mode:
#  the MBR boot sector is the same as for the raw image, and a copy of
#  the kernel is appended after the ISO filesystem.
#
#  Requires: xorriso, python3; kernel/os.img already built.
# ===================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$ROOT"

XORRISO="$(command -v xorriso || true)"
if [ -z "$XORRISO" ] && [ -x /usr/sbin/xorriso ]; then
    XORRISO=/usr/sbin/xorriso
fi
if [ -z "$XORRISO" ]; then
    echo "Error: xorriso not found (install package: xorriso)" >&2
    exit 1
fi

KERNEL_IMG="${KERNEL_IMG:-$ROOT/kernel/os.img}"
if [ ! -f "$KERNEL_IMG" ]; then
    echo "Error: kernel image not found: $KERNEL_IMG (run build.sh first)" >&2
    exit 1
fi

STAGE="$ROOT/build/iso-root"
ISO="$ROOT/build/solOS.iso"
ISO_LOG="$ROOT/build/iso.log"

rm -rf "$STAGE"
mkdir -p "$STAGE" "$ROOT/build"

# El Torito floppy emulation requires a 1.44 MB boot image.
cp "$KERNEL_IMG" "$STAGE/boot.img"
if command -v truncate >/dev/null 2>&1; then
    truncate -s $((1440 * 1024)) "$STAGE/boot.img"
else
    dd if=/dev/zero bs=1 count=0 seek=$((1440 * 1024)) of="$STAGE/boot.img" 2>/dev/null
fi

cp "$ROOT/VERSION" "$STAGE/VERSION"
cp "$ROOT/README.md" "$STAGE/README.md"
cp "$ROOT/LICENSE" "$STAGE/LICENSE"

if ! "$XORRISO" -as mkisofs \
    -o "$ISO" \
    -V "SOLOS" \
    -b boot.img \
    "$STAGE" >"$ISO_LOG" 2>&1; then
    echo "Error: xorriso failed:" >&2
    cat "$ISO_LOG" >&2
    exit 1
fi

if ! command -v python3 >/dev/null 2>&1; then
    echo "Error: python3 not found (needed for hybrid USB boot patch)" >&2
    exit 1
fi

python3 - "$KERNEL_IMG" "$ISO" <<'PY'
import struct
import sys

kernel_img, iso_path = sys.argv[1], sys.argv[2]

with open(kernel_img, "rb") as f:
    img = f.read()
boot = bytearray(img[0:512])
# kernel payload from LBA 2, 256 sectors (128 KiB)
payload = img[1024:1024 + 256 * 512]
if len(payload) < 256 * 512:
    payload += b"\x00" * (256 * 512 - len(payload))

with open(iso_path, "rb") as f:
    iso = bytearray(f.read())

if len(iso) % 2048:
    iso += b"\x00" * (2048 - len(iso) % 2048)
kernel_lba = len(iso) // 512
if kernel_lba > 0xFFFF:
    raise SystemExit("ISO too large for 16-bit CHS loader")

# Patch `mov word [cur_lba], KERNEL_LBA_START` immediate (C7 06 xx xx 02 00).
pattern = b"\xc7\x06"
patched = False
for i in range(len(boot) - 6):
    if boot[i:i+2] == pattern and boot[i+4:i+6] == b"\x02\x00":
        struct.pack_into("<H", boot, i + 4, kernel_lba)
        patched = True
        break
if not patched:
    raise SystemExit("Could not locate KERNEL_LBA_START in boot sector")

# Partition 1: active Linux partition covering LBA 1..end of image.
iso_sectors = (len(iso) + len(payload)) // 512
struct.pack_into("<I", boot, 446 + 8, 1)
struct.pack_into("<I", boot, 446 + 12, iso_sectors - 1)

# Keep kernel payload 256-sector aligned so the loader can read it fully.
iso[0:512] = boot
iso += payload
with open(iso_path, "wb") as f:
    f.write(iso)
print(f"hybrid patch: kernel LBA {kernel_lba}, image {len(iso)} bytes")
PY

rm -rf "$STAGE" "$ISO_LOG"
ISO_SIZE="$(wc -c < "$ISO" | tr -d ' ')"
echo "==> ISO built: build/solOS.iso ($ISO_SIZE bytes)"
