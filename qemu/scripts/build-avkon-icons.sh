#!/bin/bash
# Generate the Avkon MIF/MBM icon files that the status pane loads at startup.
set -euo pipefail
umask 000

WS="${WORKSPACE_DIR:-/workspace}"
MBG_DIR="$WS/repos/oss.API_REF.Public_API/epoc32/include"
BUILD="$WS/out/build/system/avkon-icons"

mkdir -p "$BUILD"
# avkon.mbg names avkon2.mif, matching the KAvkonBitmapFile constant.
python3 "$WS/qemu/tools/generate-placeholder-icons.py" "$MBG_DIR/avkon.mbg" "$BUILD/avkon2"
python3 "$WS/qemu/tools/generate-placeholder-icons.py" "$MBG_DIR/callstatus.mbg" "$BUILD/callstatus"
python3 "$WS/qemu/tools/generate-app-icons.py" --dest "$BUILD"

for root in /epoc32/data/z /epoc32/data/Z \
            "$WS/.epoc32_data/z" "$WS/.epoc32_data/Z"; do
    mkdir -p "$root/resource/apps"
    install -m 644 "$BUILD"/*.mif "$BUILD"/*.mbm "$root/resource/apps/"
done
