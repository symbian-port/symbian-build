#!/bin/bash
# Build the Syborg kernel/baseport pieces and assemble a headless, console-GUI,
# or reduced classic full-system ROM.
# Runs INSIDE the symbian-build container (see `make -C qemu rom`).
#
# Stages
#   1. entry-point libs   evar.lib / eext.lib / edev.lib  (GCCE needs them rebuilt
#                         from v_/x_/d_entry.cia so static initialisers run)
#   2. exstart.dll        kernel extension that starts the secondary process
#   3. console stack      serial econs (headless) or EWSRV/econs/EKTRAN/EDISP (GUI)
#   4. EABI stubs         drtaeabi / dfpaeabi / dfprvct-thunk  (qemu/stubs)
#   5. Syborg baseport    ekern, kasyborg, drivers, bootstrap (sbs, armv5_urel)
#   6. system stack       only in ROM_MODE=system (SSM/Avkon/Qt/demos)
#   7. pre-flight         inputs, destinations and E32 imports
#   8. rombuild           selected OBY -> mode-specific image in out/rom
#
# Prerequisite: the userland/tool binaries in .epoc32_release / .epoc32_tools
# (euser, efsrv, f32, elf2e32, rombuild, ...) -- produced once with
# `symbian-build tools|kernel|userlib` and cached in the workspace.
set -euo pipefail
umask 000

WS="${WORKSPACE_DIR:-/workspace}"
OUT="$WS/out/rom"
CACHE="$WS/.epoc32_release/armv5/urel"
G=/opt/symbian/toolchains/gcce/bin/arm-none-symbianelf
URel=/epoc32/release/armv5/urel
KLib=/epoc32/release/armv5/lib
ENTRY=$OUT/entry
ROM_MODE="${1:-${ROM_MODE:-headless}}"

case "$ROM_MODE" in
    headless)
        OBY="$WS/qemu/rom/syborg.oby"
        ROM_NAME="syborg.img"
        ;;
    gui)
        OBY="$WS/qemu/rom/syborg-gui.oby"
        ROM_NAME="syborg-gui.img"
        ;;
    system)
        OBY="$OUT/syborg-system-generated.oby"
        ROM_NAME="syborg-system.img"
        ;;
    *)
        echo "[!] Invalid ROM_MODE '$ROM_MODE' (expected headless, gui, or system)"
        exit 2
        ;;
esac

trap 'chmod -R a+rwX "$WS/out" "$WS/.epoc32_release" "$WS/.epoc32_data" 2>/dev/null || true' EXIT
mkdir -p "$OUT" "$ENTRY" "$CACHE"

# Keep artefacts in the persistent workspace cache so a fresh container starts
# with them (the entrypoint restores .epoc32_release -> /epoc32/release).
publish() { for f in "$@"; do install -m 755 "$f" "$URel/"; install -m 755 "$f" "$CACHE/"; done; }  # new file -> both
to_cache() { for f in "$@"; do install -m 755 "$f" "$CACHE/"; done; }                              # sbs already wrote it to /epoc32

LOGS="$OUT/logs"; mkdir -p "$LOGS"
# sbs is extremely chatty (thousands of GCC warnings); keep the full log on disk
# and only show the summary.
run_sbs() { # <logname> <args...>
    local log="$LOGS/$1.log"; shift
    local rc=0; sbs "$@" >"$log" 2>&1 || rc=$?
    (grep -E '^sbs : (warnings|errors)' "$log" || echo -n "sbs : clean ") | tr '\n' ' '
    echo "(log: ${log#$WS/})"
    return $rc
}

# Ensure canonical EKA2 kernel headers take precedence over Public_API
if [ -d "/sf/os/kernelhwsrv/kernel/eka/include" ]; then
    cp -rf /sf/os/kernelhwsrv/kernel/eka/include/* /epoc32/include/ 2>/dev/null || true
    mkdir -p /epoc32/include/platform
    find /sf/os/kernelhwsrv/kernel/eka/include -maxdepth 1 -name "*_private.h" -exec cp -f {} /epoc32/include/platform/ \; 2>/dev/null || true
fi

# ---------------------------------------------------------------- 1. entry libs
echo "=== [1/7] entry-point libraries (evar, eext, edev, eexe, edll) ==="
CF_KERN="-c -fno-exceptions -march=armv5t -marm -mapcs -mthumb-interwork -O2
    -include /epoc32/include/gcce/gcce.h -D__KERNEL_MODE__ -D__GCC32__ -D__GCCE__
    -D__MARM__ -D__EABI__ -D__MARM_ARMV5__
    -I/epoc32/include -I/epoc32/include/platform -I/sf/os/kernelhwsrv/kernel/eka/include"
KDIR=/sf/os/kernelhwsrv/kernel/eka/kernel/arm
for pair in v:evar x:eext d:edev; do
    p=${pair%%:*}; lib=${pair##*:}
    "$G-g++" $CF_KERN -x c++ -D__CIA__ "$KDIR/${p}_entry.cia" -o "$ENTRY/${p}_entry_.o"
    "$G-g++" $CF_KERN -I/sf/os/kernelhwsrv/kernel/eka/include/nkern "$KDIR/${p}_entry.cpp" -o "$ENTRY/${p}_entry.o"
    rm -f "$ENTRY/$lib.lib"
    "$G-ar" cr "$ENTRY/$lib.lib" "$ENTRY/${p}_entry_.o" "$ENTRY/${p}_entry.o"
    publish "$ENTRY/$lib.lib"
    mkdir -p "$KLib" "$WS/.epoc32_release/armv5/lib"
    install -m 755 "$ENTRY/$lib.lib" "$KLib/$lib.lib"
    install -m 755 "$ENTRY/$lib.lib" "$WS/.epoc32_release/armv5/lib/$lib.lib"
done

# Userland entry-point libs: eexe.lib and edll.lib (provides __call_init_array for C++ static init)
CF_USR="-c -fno-exceptions -march=armv5t -marm -mapcs -mthumb-interwork -O2
    -include /epoc32/include/gcce/gcce.h -D__GCC32__ -D__GCCE__
    -D__MARM__ -D__EABI__ -D__MARM_ARMV5__
    -I/epoc32/include -I/epoc32/include/platform -I/sf/os/kernelhwsrv/kernel/eka/include"
UCDIR=/sf/os/kernelhwsrv/kernel/eka/euser/epoc/arm
for pair in exe:eexe dll:edll; do
    p=${pair%%:*}; lib=${pair##*:}
    "$G-g++" $CF_USR -x c++ -D__CIA__ "$UCDIR/uc_${p}.cia" -o "$ENTRY/uc_${p}_.o"
    "$G-g++" $CF_USR "$UCDIR/uc_${p}.cpp" -o "$ENTRY/uc_${p}.o"
    rm -f "$ENTRY/$lib.lib"
    "$G-ar" cr "$ENTRY/$lib.lib" "$ENTRY/uc_${p}_.o" "$ENTRY/uc_${p}.o"
    publish "$ENTRY/$lib.lib"
done

# ---------------------------------------------------------------- 2. exstart & secondary process
echo "=== [2/7] exstart.dll & efile.exe ==="
if [ "${FORCE_REBUILD:-0}" = 1 ] || [ ! -f "$URel/exstart.dll" ]; then
    (cd /sf/os/kernelhwsrv/kernel/eka && run_sbs exstart -b bld.inf -p exstart.mmp -c armv5_urel)
    to_cache "$URel/exstart.dll"
fi

# efile.exe (secondary process) links against eexe.lib so static initializers run
if [ "${FORCE_REBUILD:-0}" = 1 ] || [ ! -f "$URel/efile.exe" ]; then
    (cd /sf/os/kernelhwsrv/userlibandfileserver/fileserver/group && run_sbs efile -b bld.inf -p efile.mmp -c armv5_urel)
    to_cache "$URel/efile.exe"
fi

# efat32.fsy (local file system) links against edll.lib for exception descriptor
if [ "${FORCE_REBUILD:-0}" = 1 ] || [ ! -f "$URel/efat32.fsy" ]; then
    (cd /sf/os/kernelhwsrv/userlibandfileserver/fileserver/sfat32 && run_sbs efat32 -b bld.inf -c armv5_urel)
    to_cache "$URel/efat32.fsy"
fi

# eshell.exe links against eexe.lib for exception descriptor
if [ "${FORCE_REBUILD:-0}" = 1 ] || [ ! -f "$URel/eshell.exe" ]; then
    (cd /sf/os/kernelhwsrv/userlibandfileserver/fileserver/etshell && run_sbs eshell -b bld.inf -c armv5_urel)
    to_cache "$URel/eshell.exe"
fi

# ---------------------------------------------------------------- 3. console stack
if [ "$ROM_MODE" = gui ]; then
    echo "=== [3/7] framebuffer console (EWSRV/econs/EKTRAN/EDISP) ==="
    if [ "${FORCE_REBUILD:-0}" = 1 ] || [ ! -f "$URel/ewsrv.exe" ]; then
        (cd /sf/os/kernelhwsrv/kernel/eka/ewsrv && run_sbs ewsrv -b bld.inf -c armv5_urel)
        to_cache "$URel/ewsrv.exe" "$URel/econs.dll" "$URel/ektran.dll" "$URel/edisp.dll"
    fi
elif [ "$ROM_MODE" = headless ]; then
    echo "=== [3/7] serial console (econs.dll) ==="
    if [ "${FORCE_REBUILD:-0}" = 1 ] || [ ! -f "$URel/econs.dll" ]; then
        (cd "$WS/qemu/stubs/group" && run_sbs econs -b bld.inf -c armv5_urel)
        to_cache "$URel/econs.dll"
    fi
else
    echo "=== [3/8] keyboard translation (ektran.dll) ==="
    if [ "${FORCE_REBUILD:-0}" = 1 ] || [ ! -f "$URel/ektran.dll" ]; then
        (cd /sf/os/kernelhwsrv/kernel/eka/ewsrv && run_sbs ektran -b bld.inf -p ektran.mmp -c armv5_urel)
        to_cache "$URel/ektran.dll"
        if [ -f /epoc32/release/armv5/lib/ektran.dso ]; then
            mkdir -p "$WS/.epoc32_release/armv5/lib"
            install -m 755 /epoc32/release/armv5/lib/ektran.dso "$WS/.epoc32_release/armv5/lib/ektran.dso"
        fi
    fi
fi

# ---------------------------------------------------------------- 4. stubs
echo "=== [4/7] EABI runtime stubs ==="
# drtaeabi.c trace level (see its DRT_TRACE comment). The headless smoke test
# requires the level-2 unwind trace. The system ROM leaves constantly, and
# every serial byte costs an emulated MMIO write, so it logs one line per
# throw; rebuild with DRT_TRACE=2 to get unwind stacks for a crash.
if [ "$ROM_MODE" = system ]; then
    DRT_TRACE="${DRT_TRACE:-1}"
fi
DRT_TRACE="${DRT_TRACE:-2}" bash "$WS/qemu/scripts/build-stubs.sh"

# ---------------------------------------------------------------- 5. baseport
echo "=== [5/7] Syborg baseport ==="
if [ "${FORCE_REBUILD:-0}" = 1 ]; then
    rm -f "$URel"/_syborg_kasyborg.dll "$URel"/_syborg_ekern.exe "$URel"/_syborg_euser.dll "$CACHE"/_syborg_euser.dll \
          "$URel"/svphostfsy.fsy "$URel"/svphostfs.exe "$CACHE"/svphostfsy.fsy "$CACHE"/svphostfs.exe
    rm -rf /epoc32/build/syborg/*_syborg_euser* /epoc32/build/syborg/*svphostfs*
fi
# sbs exits non-zero when some optional components (webcam, snap app, ...) fail;
# what matters is that everything the OBY needs exists (checked in stage 6).
(cd /sf/adaptation/Qemu/baseport/syborg && run_sbs baseport -c armv5_urel) || \
    echo "[!] sbs reported errors; relying on the pre-flight check below"
for f in "$URel"/_syborg_* "$URel"/pipelib.ldd "$URel"/kdebug.dll \
         "$URel"/svphostfsy.fsy "$URel"/svphostfs.exe; do
    if [ -f "$f" ]; then to_cache "$f"; fi
done
# bootloader lives outside urel/
if [ -f /epoc32/release/armv5/_syborg_bootloader_bootrom.bin ]; then
    mkdir -p "$WS/.epoc32_release/armv5"
    install -m 755 /epoc32/release/armv5/_syborg_bootloader_bootrom.* "$WS/.epoc32_release/armv5/"
fi

# ---------------------------------------------------------------- 6. system services and applications
if [ "$ROM_MODE" = system ]; then
    echo "=== [6/8] reduced SSM/Avkon/Qt system stack ==="
    bash "$WS/qemu/scripts/build-system-components.sh"
    bash "$WS/qemu/scripts/prepare-system-oby.sh" "$OBY"
fi

# ---------------------------------------------------------------- 7. pre-flight
echo "=== [7/8] pre-flight: ROM inputs, destinations and imports ==="
if [ "$ROM_MODE" = system ]; then
    python3 "$WS/qemu/tools/rom-preflight.py" --resolve-case "$OBY"
else
    missing=0
    while IFS= read -r path; do
        if [ ! -e "$path" ]; then echo "  MISSING: $path"; missing=$((missing+1)); fi
    done < <(grep -vE '^[[:space:]]*REM' "$OBY" | grep -oE '=[[:space:]]*/(epoc32|sf)/[^[:space:]"]+' | sed -E 's/^=[[:space:]]*//' | sort -u)
    bootbin=$(sed -n 's/^bootbinary=[[:space:]]*//p' "$OBY" | tr -d '\r' | sed 's#\\#/#g')
    [ -e "$bootbin" ] || { echo "  MISSING: $bootbin"; missing=$((missing+1)); }
    [ "$missing" -eq 0 ] || { echo "[!] $missing ROM input(s) missing -- see docs/qemu.md"; exit 1; }
    echo "  all inputs present"
fi

# ---------------------------------------------------------------- 8. rombuild
echo "=== [8/8] rombuild ==="
# rombuild is a 32-bit binary built with _FORTIFY_SOURCE and trips *_chk
# overflow checks on long Linux paths; chk_hook.so turns those aborts into
# diagnostics so the image still gets produced.
gcc -m32 -shared -fPIC -o "$OUT/chk_hook.so" "$WS/qemu/rom/chk_hook.c"
if [ "$OBY" != "$OUT/$(basename "$OBY")" ]; then
    cp -f "$OBY" "$OUT/$(basename "$OBY")"
fi
cd "$OUT"
rm -f "$ROM_NAME"
LD_PRELOAD="$OUT/chk_hook.so" rombuild "$(basename "$OBY")" > "rombuild-${ROM_MODE}.stdout.log" 2>&1 || {
    tail -30 "rombuild-${ROM_MODE}.stdout.log"; echo "[!] rombuild failed"; exit 1; }
[ -s "$ROM_NAME" ] || { tail -30 "rombuild-${ROM_MODE}.stdout.log"; echo "[!] $ROM_NAME not produced"; exit 1; }
tail -5 "rombuild-${ROM_MODE}.stdout.log"
# ROMBUILD.LOG maps ROM addresses to modules (pcprof.py, crash symbolization);
# keep one per mode so the next build of another mode does not replace it.
cp -f ROMBUILD.LOG "ROMBUILD-${ROM_MODE}.LOG"
ls -l "$ROM_NAME"
sha256sum "$ROM_NAME"
echo "[SUCCESS] ROM image: out/rom/$ROM_NAME"
