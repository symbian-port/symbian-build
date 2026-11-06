#!/bin/bash
# Produce the Linux-rombuild input for the full-system image from the historical
# StemKit closure plus the small, reviewed QEMU overlay.
set -euo pipefail

WS="${WORKSPACE_DIR:-/workspace}"
BASE="$WS/repos/oss.FCL.sf.incubator.stemkit/syborg_stem/syborg_stem_rom.oby"
XML="$WS/repos/oss.FCL.sf.incubator.stemkit/syborg_stem/featuredatabase.xml"
FEATURES="$WS/repos/oss.FCL.sf.incubator.stemkit/syborg_stem/syborg_stem_features.iby"
OVERLAY="$WS/qemu/rom/syborg-system.oby"
OUTPUT="${1:-$WS/out/rom/syborg-system-generated.oby}"
DAT="$WS/out/rom/features.dat"
VERSION_FILE="$WS/out/rom/syborg-system-version.txt"

[ -f "$BASE" ] || { echo "[!] StemKit ROM definition missing: $BASE"; exit 1; }
[ -f "$XML" ] || { echo "[!] StemKit feature database missing: $XML"; exit 1; }
[ -f "$FEATURES" ] || { echo "[!] StemKit feature definition missing: $FEATURES"; exit 1; }
[ -f "$OVERLAY" ] || { echo "[!] System ROM overlay missing: $OVERLAY"; exit 1; }

mkdir -p "$(dirname "$OUTPUT")"
python3 "$WS/qemu/tools/generate-features-dat.py" "$XML" "$FEATURES" "$DAT"
# The availability filter can only retain files that already exist. Replace
# this placeholder with the deterministic content fingerprint after the final
# flattened OBY has been produced.
python3 "$WS/qemu/tools/generate-system-version.py" --placeholder "$VERSION_FILE"

UNFILTERED="${OUTPUT%.oby}.unfiltered.oby"
trap 'rm -f "$UNFILTERED"' EXIT

# Normalize the old Windows paths, discard lines marked unavailable by the
# original StemKit generator, and replace all MatrixMenu files. The overlay is
# inserted at the second/final checksum inside ROM_IMAGE[0].  The generated
# definition is deliberately release-only and has one unambiguous 128 MiB ROM
# reservation.
awk -v overlay="$OVERLAY" '
    BEGIN { checksum = 0; in_build_type = 0 }
    {
        sub(/\r$/, "")
        gsub(/\\/, "/")
        gsub(/"private\/2000d75b\//, "\"private/2000D75B/")
        if ($0 ~ /^[ \t]*REM MISSING/) next
        lower = tolower($0)
        if (lower ~ /matrixmenu/) next
        if (lower ~ /esoundsc\.ldd/) next
        if (lower ~ /etelpckt\.dll/) next
        if (lower ~ /esock_smswap\.cmi/) next
        if ($0 ~ /^ROMBUILD_OPTION/) next
        if ($0 ~ /^#ifdef[ \t]+_DEBUG/) {
            in_build_type = 1
            print "define DEBUG_DIR urel"
            print "romname=syborg-system.img"
            next
        }
        if (in_build_type) {
            if ($0 ~ /^#endif/) in_build_type = 0
            next
        }
        if ($0 ~ /^romsize=0x5000000/) next
        if ($0 ~ /^time=##TODAY##/) {
            print "time=15/10/2010 12:00:00"
            next
        }
        if ($0 ~ /^[ \t]*patchdata[ \t]+.*@/) {
            print "REM " $0
            next
        }
        gsub(/\/ARMV5\//, "/armv5/")
        gsub(/=\/Epoc32\//, "=/epoc32/")
        if ($0 ~ /^romchecksum=/) {
            ++checksum
            if (checksum == 1) {
                print
                print "nowrapper"
                next
            }
            if (checksum == 2) {
                while ((getline line < overlay) > 0) {
                    sub(/\r$/, "", line)
                    print line
                }
                close(overlay)
            }
        }
        print
    }
' "$BASE" >"$UNFILTERED"

python3 "$WS/qemu/tools/filter-system-oby.py" "$UNFILTERED" "$OUTPUT"

install -m 644 "$FEATURES" "$(dirname "$OUTPUT")/syborg_stem_features.iby"

grep -q '^romname=syborg-system.img' "$OUTPUT" || { echo "[!] system ROM name was not selected"; exit 1; }
if [ "$(grep -c '^romsize=0x8000000' "$OUTPUT")" -ne 1 ] || grep -q '^romsize=0x5000000' "$OUTPUT"; then
    echo "[!] generated system ROM does not have one 128 MiB reservation"
    exit 1
fi
for required in sysstatemgr.exe ewsrv.exe fbserv.exe apsexe.exe akncapserver.exe \
                syborgshell.exe QtCore.dll QtGui.dll QtNetwork.dll QtSvg.dll \
                deform.exe weatherinfo.exe pathstroke.exe gradients.exe \
                raycasting.exe animatedtiles.exe padnavigator.exe blurpicker.exe \
                tetrix.exe HelloWorldBasic.exe nac.exe systeminfo.exe \
                c32exe.exe esocksvr.dll enet.ldd; do
    grep -qi "sys/bin/$required" "$OUTPUT" || {
        echo "[!] required system ROM destination missing: sys/bin/$required"; exit 1; }
done
grep -qi "private/10202be9/cccccc00.cre" "$OUTPUT" || {
    echo "[!] required system ROM destination missing: private/10202be9/cccccc00.cre"; exit 1; }
grep -qi "system/data/wsini.ini" "$OUTPUT" || {
    echo "[!] required system ROM destination missing: System/Data/Wsini.ini"; exit 1; }
grep -qi "private/10205054/features.dat" "$OUTPUT" || {
    echo "[!] required system ROM destination missing: private/10205054/features.dat"; exit 1; }
grep -qi "resource/versions/sw.txt" "$OUTPUT" || {
    echo "[!] required system ROM destination missing: resource/versions/sw.txt"; exit 1; }
# Qt loads no image-format plug-in without its stub, and the demos' JPEG
# backgrounds then draw as blank space instead of failing.
grep -qi "resource/qt/plugins/imageformats/qjpeg.qtplugin" "$OUTPUT" || {
    echo "[!] required system ROM destination missing: resource/qt/plugins/imageformats/qjpeg.qtplugin"; exit 1; }
# Without the version marker Qt still runs, only on its slower pre-Symbian^3
# window surfaces.
grep -qi "system/install/Series60v5.2.sis" "$OUTPUT" || {
    echo "[!] required system ROM destination missing: system/install/Series60v5.2.sis"; exit 1; }
if grep -vi '^[[:space:]]*REM' "$OUTPUT" | grep -qi 'matrixmenu'; then
    echo "[!] MatrixMenu references remain in generated system OBY"
    exit 1
fi

python3 "$WS/qemu/tools/generate-system-version.py" "$OUTPUT" "$VERSION_FILE"

echo "[+] generated ${OUTPUT#$WS/} from StemKit closure"
