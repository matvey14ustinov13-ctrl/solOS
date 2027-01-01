#!/usr/bin/env bash
# ===================================================================
#  build.sh - build solOS bootable image (Linux / macOS)
#  Run:  bash build.sh [--clean]
# ===================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

CLEAN=0
if [ "${1:-}" = "--clean" ]; then
    CLEAN=1
fi

OS_VERSION="$(tr -d '\r\n' < VERSION)"
KERNEL_DIR="$SCRIPT_DIR/kernel"
OUT_DIR="$SCRIPT_DIR/build"

if [ "$CLEAN" -eq 1 ]; then
    echo "==> Cleaning build artifacts"
    rm -rf "$OUT_DIR" "$KERNEL_DIR/build" "$KERNEL_DIR/os.img"
fi

if [ -e .git ]; then
    echo "==> Updating git submodules"
    git submodule update --init --recursive
fi

if [ ! -f "$KERNEL_DIR/build.sh" ]; then
    echo "Error: kernel submodule not found. Run: git submodule update --init --recursive" >&2
    exit 1
fi
if [ ! -f "$KERNEL_DIR/shlang/src/lib.rs" ]; then
    echo "Error: nested shlang submodule not found. Run: git submodule update --init --recursive" >&2
    exit 1
fi

echo "==> Building solOS $OS_VERSION"
bash "$KERNEL_DIR/build.sh"

if [ ! -f "$KERNEL_DIR/os.img" ]; then
    echo "Error: kernel/os.img was not produced" >&2
    exit 1
fi
if [ ! -f "$KERNEL_DIR/build/kernel.bin" ]; then
    echo "Error: kernel/build/kernel.bin was not produced" >&2
    exit 1
fi

mkdir -p "$OUT_DIR"
cp "$KERNEL_DIR/os.img" "$OUT_DIR/solOS.img"

short_commit() {
    git -C "$1" rev-parse --short HEAD 2>/dev/null || echo "unknown"
}

KERNEL_COMMIT="$(short_commit "$KERNEL_DIR")"
SHLANG_COMMIT="$(short_commit "$SCRIPT_DIR/shlang")"
IMAGE_SIZE="$(wc -c < "$OUT_DIR/solOS.img" | tr -d ' ')"
KERNEL_SIZE="$(wc -c < "$KERNEL_DIR/build/kernel.bin" | tr -d ' ')"

UEFI_LINE=""
if [ -f "$KERNEL_DIR/build/BOOTX64.EFI" ] && \
   command -v sgdisk >/dev/null 2>&1 && \
   command -v mkfs.fat >/dev/null 2>&1 && \
   command -v mcopy >/dev/null 2>&1; then
    bash "$SCRIPT_DIR/tools/make_uefi_img.sh"
    if [ -f "$OUT_DIR/solOS-uefi.img" ]; then
        UEFI_SIZE="$(wc -c < "$OUT_DIR/solOS-uefi.img" | tr -d ' ')"
        UEFI_LINE="uefi image    : $UEFI_SIZE bytes
uefi path     : build/solOS-uefi.img"
    fi
else
    echo "Warning: UEFI image skipped (need BOOTX64.EFI, sgdisk, mkfs.fat, mcopy)" >&2
fi

ISO_LINE=""
if command -v xorriso >/dev/null 2>&1 || [ -x /usr/sbin/xorriso ]; then
    bash "$SCRIPT_DIR/tools/make_iso.sh"
    if [ -f "$OUT_DIR/solOS.iso" ]; then
        ISO_SIZE="$(wc -c < "$OUT_DIR/solOS.iso" | tr -d ' ')"
        ISO_LINE="iso           : $ISO_SIZE bytes
iso path      : build/solOS.iso"
    fi
else
    echo "Warning: xorriso not found - ISO build skipped (install xorriso)" >&2
fi

cat > "$OUT_DIR/build-info.txt" <<EOF
solOS $OS_VERSION
kernel commit : $KERNEL_COMMIT
shlang commit : $SHLANG_COMMIT
kernel binary : $KERNEL_SIZE bytes
image         : $IMAGE_SIZE bytes
image path    : build/solOS.img
$UEFI_LINE
$ISO_LINE
EOF

echo "==> Done: build/solOS.img ($IMAGE_SIZE bytes)"
if [ -f "$OUT_DIR/solOS-uefi.img" ]; then
    echo "==> Done: build/solOS-uefi.img ($UEFI_SIZE bytes)"
fi
if [ -f "$OUT_DIR/solOS.iso" ]; then
    echo "==> Done: build/solOS.iso ($ISO_SIZE bytes)"
fi
echo "    solOS $OS_VERSION, kernel $KERNEL_COMMIT, shlang $SHLANG_COMMIT"
echo ""
echo "Run BIOS: bash run.sh"
echo "Run UEFI: bash run.sh --uefi"
