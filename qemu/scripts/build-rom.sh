#!/bin/bash
# Build the Syborg kernel/baseport pieces and assemble a headless or GUI ROM.
# Runs INSIDE the symbian-build container (see `make -C qemu rom`).
#
# Stages
#   1. entry-point libs   evar.lib / eext.lib / edev.lib  (GCCE needs them rebuilt
#                         from v_/x_/d_entry.cia so static initialisers run)
#   2. exstart.dll        kernel extension that starts the secondary process
#   3. console stack      serial econs (headless) or EWSRV/econs/EKTRAN/EDISP (GUI)
#   4. EABI stubs         drtaeabi / dfpaeabi / dfprvct-thunk  (qemu/stubs)
#   5. Syborg baseport    ekern, kasyborg, drivers, bootstrap (sbs, armv5_urel)
#   6. pre-flight         every binary referenced by the OBY must exist
#   7. rombuild           selected OBY -> mode-specific image in out/rom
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
ENTRY=$OUT/entry
ROM_MODE="${ROM_MODE:-headless}"

case "$ROM_MODE" in
    headless)
        OBY="$WS/qemu/rom/syborg.oby"
        ROM_NAME="syborg.img"
        ;;
    gui)
        OBY="$WS/qemu/rom/syborg-gui.oby"
        ROM_NAME="syborg-gui.img"
        ;;
    *)
        echo "[!] Invalid ROM_MODE '$ROM_MODE' (expected headless or gui)"
        exit 2
        ;;
esac

trap 'chmod -R a+rwX "$WS/out" "$WS/.epoc32_release" 2>/dev/null || true' EXIT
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
rm -f "$URel/exstart.dll" "$CACHE/exstart.dll"
rm -rf /epoc32/build/eka/*exstart*
(cd /sf/os/kernelhwsrv/kernel/eka && run_sbs exstart -m /sf/os/kernelhwsrv/kernel/eka/kernel/exstart.mmp -c armv5_urel)
to_cache "$URel/exstart.dll"

# efile.exe (secondary process) links against eexe.lib so static initializers run
rm -f "$URel/efile.exe" "$CACHE/efile.exe"
(cd /sf/os/kernelhwsrv/userlibandfileserver/fileserver/group && run_sbs efile -b bld.inf -m /sf/os/kernelhwsrv/userlibandfileserver/fileserver/sfile/efile.mmp -c armv5_urel)
to_cache "$URel/efile.exe"

# efat32.fsy (local file system) links against edll.lib for exception descriptor
rm -f "$URel/efat32.fsy" "$CACHE/efat32.fsy"
(cd /sf/os/kernelhwsrv/userlibandfileserver/fileserver/sfat32 && run_sbs efat32 -b bld.inf -c armv5_urel)
to_cache "$URel/efat32.fsy"

# eshell.exe links against eexe.lib for exception descriptor
rm -f "$URel/eshell.exe" "$CACHE/eshell.exe"
(cd /sf/os/kernelhwsrv/userlibandfileserver/fileserver/etshell && run_sbs eshell -b bld.inf -c armv5_urel)
to_cache "$URel/eshell.exe"

# ---------------------------------------------------------------- 3. console stack
if [ "$ROM_MODE" = gui ]; then
    echo "=== [3/7] framebuffer console (EWSRV/econs/EKTRAN/EDISP) ==="
    rm -f "$URel/ewsrv.exe" "$URel/econs.dll" "$URel/ektran.dll" "$URel/edisp.dll" \
          "$CACHE/ewsrv.exe" "$CACHE/econs.dll" "$CACHE/ektran.dll" "$CACHE/edisp.dll"
    (cd /sf/os/kernelhwsrv/kernel/eka/ewsrv && run_sbs ewsrv -b bld.inf -c armv5_urel)
    to_cache "$URel/ewsrv.exe" "$URel/econs.dll" "$URel/ektran.dll" "$URel/edisp.dll"
else
    echo "=== [3/7] serial console (econs.dll) ==="
    rm -f "$URel/econs.dll" "$CACHE/econs.dll"
    (cd "$WS/qemu/stubs/group" && run_sbs econs -b bld.inf -c armv5_urel)
    to_cache "$URel/econs.dll"
fi

# ---------------------------------------------------------------- 4. stubs
echo "=== [4/7] EABI runtime stubs ==="
bash "$WS/qemu/scripts/build-stubs.sh"

# ---------------------------------------------------------------- 5. baseport
echo "=== [5/7] Syborg baseport ==="
rm -f "$URel"/_syborg_kasyborg.dll "$URel"/_syborg_ekern.exe "$URel"/_syborg_euser.dll "$CACHE"/_syborg_euser.dll \
      "$URel"/svphostfsy.fsy "$URel"/svphostfs.exe "$CACHE"/svphostfsy.fsy "$CACHE"/svphostfs.exe
rm -rf /epoc32/build/syborg/*_syborg_euser* /epoc32/build/syborg/*svphostfs*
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

# ---------------------------------------------------------------- 6. pre-flight
echo "=== [6/7] pre-flight: ROM inputs ==="
missing=0
while IFS= read -r path; do
    if [ ! -e "$path" ]; then echo "  MISSING: $path"; missing=$((missing+1)); fi
done < <(grep -vE '^[[:space:]]*REM' "$OBY" | grep -oE '=[[:space:]]*/(epoc32|sf)/[^[:space:]"]+' | sed -E 's/^=[[:space:]]*//' | sort -u)
bootbin=$(sed -n 's/^bootbinary=//p' "$OBY" | tr -d '\r')
[ -e "$bootbin" ] || { echo "  MISSING: $bootbin"; missing=$((missing+1)); }
[ "$missing" -eq 0 ] || { echo "[!] $missing ROM input(s) missing -- see docs/qemu.md"; exit 1; }
echo "  all inputs present"

# ---------------------------------------------------------------- 7. rombuild
echo "=== [7/7] rombuild ==="
# rombuild is a 32-bit binary built with _FORTIFY_SOURCE and trips *_chk
# overflow checks on long Linux paths; chk_hook.so turns those aborts into
# diagnostics so the image still gets produced.
gcc -m32 -shared -fPIC -o "$OUT/chk_hook.so" "$WS/qemu/rom/chk_hook.c"
cp -f "$OBY" "$OUT/$(basename "$OBY")"
cd "$OUT"
rm -f "$ROM_NAME"
LD_PRELOAD="$OUT/chk_hook.so" rombuild "$(basename "$OBY")" > "rombuild-${ROM_MODE}.stdout.log" 2>&1 || {
    tail -30 "rombuild-${ROM_MODE}.stdout.log"; echo "[!] rombuild failed"; exit 1; }
[ -s "$ROM_NAME" ] || { tail -30 "rombuild-${ROM_MODE}.stdout.log"; echo "[!] $ROM_NAME not produced"; exit 1; }
tail -5 "rombuild-${ROM_MODE}.stdout.log"
ls -l "$ROM_NAME"
sha256sum "$ROM_NAME"
echo "[SUCCESS] ROM image: out/rom/$ROM_NAME"
