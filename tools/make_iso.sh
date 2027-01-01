#!/usr/bin/env bash
# ===================================================================
#  make_iso.sh - build bootable El Torito ISO for solOS
#  Requires: xorriso; kernel/os.img already built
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

rm -rf "$STAGE" "$ISO_LOG"
ISO_SIZE="$(wc -c < "$ISO" | tr -d ' ')"
echo "==> ISO built: build/solOS.iso ($ISO_SIZE bytes)"
