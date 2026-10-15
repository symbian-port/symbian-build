#!/bin/bash
set -euo pipefail

# ==============================================================================
# download_toolchain.sh - Download and cache GCCE cross-compiler toolchain
#
# Target toolchain:
#   Sourcery CodeBench Lite 2012.03-42 for ARM SymbianOS (GCC 4.6.3 / binutils)
# ==============================================================================

TARGET_ARG="${1:-}"
WORKSPACE_DIR=""

if [ -n "$TARGET_ARG" ] && [[ "$TARGET_ARG" == *.tar.bz2 ]]; then
    DEST_FILE="$TARGET_ARG"
else
    if [ -n "$TARGET_ARG" ] && [ -d "$TARGET_ARG" ]; then
        WORKSPACE_DIR="$TARGET_ARG"
    elif [ -d "/workspace/docker" ]; then
        WORKSPACE_DIR="/workspace"
    else
        # Determine repo root from script directory
        SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
        WORKSPACE_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
    fi
    DEST_FILE="${WORKSPACE_DIR}/docker/gcce-toolchain.tar.bz2"
fi

DEST_DIR="$(dirname "$DEST_FILE")"
mkdir -p "$DEST_DIR"

EXPECTED_SHA256="${GCCE_SHA256:-b341215df8732fc0d39054b6946efb30ba1eea806adfe8fe299290d6d7c0ac74}"
DEFAULT_URL="https://katastrophos.net/symbian/mirrors/delight/Compilers/GCCE%204.6.3/arm-2012.03-42-arm-none-symbianelf-i686-pc-linux-gnu.tar.bz2"
DOWNLOAD_URL="${GCCE_URL:-$DEFAULT_URL}"

verify_checksum() {
    local target="$1"
    if [ ! -f "$target" ]; then
        return 1
    fi
    local actual_sha256
    actual_sha256=$(sha256sum "$target" | awk '{print $1}')
    if [ "$actual_sha256" = "$EXPECTED_SHA256" ]; then
        return 0
    else
        echo "[WARN] Checksum mismatch for $target: got $actual_sha256, expected $EXPECTED_SHA256" >&2
        return 1
    fi
}

# Check if target already exists and is valid
if verify_checksum "$DEST_FILE"; then
    echo "[INFO] GCCE toolchain archive already cached and valid at: $DEST_FILE"
    exit 0
fi

echo "=================================================="
echo " GCCE Toolchain Downloader"
echo " Target Archive : $DEST_FILE"
echo " Source URL     : $DOWNLOAD_URL"
echo " Expected SHA256: $EXPECTED_SHA256"
echo "=================================================="

TMP_FILE="${DEST_FILE}.tmp.$$"
trap 'rm -f "$TMP_FILE"' EXIT INT TERM

echo "[*] Downloading toolchain archive..."
if command -v curl >/dev/null 2>&1; then
    curl -fL --retry 3 --connect-timeout 15 --progress-bar "$DOWNLOAD_URL" -o "$TMP_FILE"
elif command -v wget >/dev/null 2>&1; then
    wget -q --show-progress --tries=3 --timeout=15 -O "$TMP_FILE" "$DOWNLOAD_URL"
elif command -v python3 >/dev/null 2>&1; then
    python3 -c "import urllib.request; urllib.request.urlretrieve('$DOWNLOAD_URL', '$TMP_FILE')"
else
    echo "[ERROR] Neither curl, wget, nor python3 available for download." >&2
    exit 1
fi

echo "[*] Verifying downloaded archive integrity (SHA-256)..."
if ! verify_checksum "$TMP_FILE"; then
    echo "[ERROR] Downloaded archive failed integrity verification!" >&2
    exit 1
fi

mv "$TMP_FILE" "$DEST_FILE"
echo "[SUCCESS] GCCE toolchain downloaded and cached successfully at: $DEST_FILE"
