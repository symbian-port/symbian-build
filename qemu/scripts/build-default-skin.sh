#!/bin/bash
# Build the scalable Series60 default skin with a native host compiler.
set -euo pipefail
umask 000

WS="${WORKSPACE_DIR:-/workspace}"
SKINS="$WS/repos/oss.FCL.sf.mw.uiresources/skins/AknSkins"
SOURCE="$WS/repos/oss.FCL.sf.mw.uiresources/skins/AknSkinContent/srcdata/scalableseries60skin"
DESCRIPTION="$WS/qemu/rom/syborg-default-skin.txt"
BUILD="$WS/out/build/system/default-skin"
TOOL="$WS/out/build/system/tools/AknSkinDescCompiler_NR"
SKIN_UID=101f84b9

mkdir -p "$(dirname "$TOOL")" "$BUILD"

g++ -std=gnu++03 \
    -D__SERIES60_50__ -DRD_ENHANCED_SKINNING -DRD_SCALABLE_UI \
    -I"$SKINS/sdcinc" -I"$SKINS/inc" -I/epoc32/include/mw \
    -I/epoc32/include/platform/mw -I"$WS/.epoc32_include/mw" \
    "$SKINS"/sdcsrc/*.cpp -o "$TOOL"

(
    cd "$SOURCE"
    "$TOOL" -m"$BUILD/" -t"$BUILD/" \
        "$DESCRIPTION" series60skin
)

test -s "$BUILD/series60skin.skn"
test -s "$SOURCE/$SKIN_UID.sel"

for root in /epoc32/data/z /epoc32/data/Z \
            "$WS/.epoc32_data/z" "$WS/.epoc32_data/Z"; do
    mkdir -p "$root/private/10207114/import/$SKIN_UID" \
             "$root/resource/skins/$SKIN_UID"
    install -m 644 "$BUILD/series60skin.skn" \
        "$root/private/10207114/import/$SKIN_UID/series60skin.skn"
    install -m 644 "$SOURCE/$SKIN_UID.sel" \
        "$root/resource/skins/$SKIN_UID/$SKIN_UID.sel"
done

echo "[+] built Series60 default skin descriptor ($(wc -c < "$BUILD/series60skin.skn") bytes)"
