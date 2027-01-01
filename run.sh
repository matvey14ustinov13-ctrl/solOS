#!/usr/bin/env bash
# ===================================================================
#  run.sh - run solOS in QEMU (Linux / macOS / WSL)
#  Usage: bash run.sh [--iso] [--uefi] [extra qemu args...]
#  Env:   SOLOS_IMAGE=path/to/image
#         OVMF_CODE=/path/to/OVMF_CODE.fd
#         OVMF_VARS=/path/to/OVMF_VARS.fd
# ===================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ISO_MODE=0
UEFI_MODE=0

while [ $# -gt 0 ]; do
    case "$1" in
        --iso)  ISO_MODE=1; shift ;;
        --uefi) UEFI_MODE=1; shift ;;
        *) break ;;
    esac
done

if [ -n "${SOLOS_IMAGE:-}" ]; then
    IMG="$SOLOS_IMAGE"
elif [ "$ISO_MODE" -eq 1 ]; then
    IMG="$SCRIPT_DIR/build/solOS.iso"
elif [ "$UEFI_MODE" -eq 1 ]; then
    IMG="$SCRIPT_DIR/build/solOS-uefi.img"
else
    IMG="$SCRIPT_DIR/build/solOS.img"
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

QEMU_ARGS=()

if [ "$UEFI_MODE" -eq 1 ]; then
    OVMF_CODE="${OVMF_CODE:-}"
    if [ -z "$OVMF_CODE" ]; then
        for candidate in \
            /usr/share/OVMF/OVMF_CODE.fd \
            /usr/share/edk2/x64/OVMF_CODE.fd \
            /usr/share/edk2-ovmf/x64/OVMF_CODE.fd \
            /mnt/c/Program\ Files/qemu/share/edk2-x86_64-code.fd; do
            if [ -f "$candidate" ]; then OVMF_CODE="$candidate"; break; fi
        done
    fi
    if [ -z "$OVMF_CODE" ] || [ ! -f "$OVMF_CODE" ]; then
        echo "Error: OVMF_CODE.fd not found. Set OVMF_CODE=/path/to/OVMF_CODE.fd" >&2
        exit 1
    fi
    QEMU_ARGS+=(-drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE")

    if [ -n "${OVMF_VARS:-}" ] && [ -f "$OVMF_VARS" ]; then
        VARS_COPY="$(mktemp --suffix=.fd)"
        cp "$OVMF_VARS" "$VARS_COPY"
        QEMU_ARGS+=(-drive "if=pflash,format=raw,file=$VARS_COPY")
    fi
fi

if [ "$ISO_MODE" -eq 1 ]; then
    echo "==> Starting solOS ISO in QEMU: $IMG"
    QEMU_ARGS+=(-cdrom "$IMG" -boot d)
else
    if [ "$UEFI_MODE" -eq 1 ]; then
        echo "==> Starting solOS UEFI image in QEMU: $IMG"
    else
        echo "==> Starting solOS raw image in QEMU: $IMG"
    fi
    QEMU_ARGS+=(-drive "format=raw,file=$IMG")
fi

exec "$QEMU" "${QEMU_ARGS[@]}" "$@"
