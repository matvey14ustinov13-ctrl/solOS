#!/usr/bin/env bash
# ===================================================================
#  run.sh - run solOS in QEMU (Linux / macOS)
#  Usage: bash run.sh [--iso] [extra qemu args...]
#  Env:   SOLOS_IMAGE=path/to/image
# ===================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ISO_MODE=0
if [ "${1:-}" = "--iso" ]; then
    ISO_MODE=1
    shift
fi

if [ "$ISO_MODE" -eq 1 ]; then
    IMG="${SOLOS_IMAGE:-$SCRIPT_DIR/build/solOS.iso}"
else
    IMG="${SOLOS_IMAGE:-$SCRIPT_DIR/build/solOS.img}"
fi

if [ ! -f "$IMG" ]; then
    echo "Error: OS image not found: $IMG" >&2
    echo "Build first: bash build.sh" >&2
    exit 1
fi

if command -v qemu-system-x86_64 >/dev/null 2>&1; then
    QEMU="qemu-system-x86_64"
elif [ -x "/c/Program Files/qemu/qemu-system-x86_64.exe" ]; then
    QEMU="/c/Program Files/qemu/qemu-system-x86_64.exe"
elif [ -x "/mnt/c/Program Files/qemu/qemu-system-x86_64.exe" ]; then
    QEMU="/mnt/c/Program Files/qemu/qemu-system-x86_64.exe"
else
    echo "Error: qemu-system-x86_64 not found (install QEMU or add it to PATH)" >&2
    exit 1
fi

if [ "$ISO_MODE" -eq 1 ]; then
    echo "==> Starting solOS ISO in QEMU: $IMG"
    exec "$QEMU" -cdrom "$IMG" -boot d "$@"
else
    echo "==> Starting solOS raw image in QEMU: $IMG"
    exec "$QEMU" -drive "format=raw,file=$IMG" "$@"
fi
