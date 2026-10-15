#!/bin/bash
# Build the Symbian QEMU 0.9.1 ("syborg" SVP) emulator and its runtime pieces.
#
# Runs INSIDE the symbian-build container (Ubuntu 18.04, gcc 7, python2.7-dev),
# which is the only environment this 2009-era QEMU is known to build in.
# Everything is built out-of-tree into out/host/ so the source submodule stays
# clean:
#
#   out/host/prefix/        libpng 1.2 (static) + libnvmemmory.so
#   out/host/libpng-build/  libpng object files
#   out/host/qemu-build/    QEMU objects and arm-softmmu/qemu-system-arm
#
# Requires the patches from qemu/patches to be applied first (make patches).
set -euo pipefail
umask 000
trap 'chmod -R a+rwX "${WS:-/workspace}/out" 2>/dev/null || true' EXIT

WS="${WORKSPACE_DIR:-/workspace}"
SRC="$WS/repos/oss.FCL.sf.adapt.Qemu/symbian-qemu-0.9.1-12"
OUT="$WS/out/host"
PREFIX="$OUT/prefix"
JOBS="${JOBS:-$(nproc)}"

[ -d "$SRC/qemu-symbian-svp" ] || { echo "[!] $SRC missing: run 'git submodule update --init repos/oss.FCL.sf.adapt.Qemu'"; exit 1; }
mkdir -p "$OUT/libpng-build" "$OUT/qemu-build" "$PREFIX/lib" "$PREFIX/bin"

# ---------------------------------------------------------------------------
# 1. libpng 1.2.32 (QEMU's GUI code needs the old libpng12 API; the distro only
#    ships libpng16). Static so the emulator has no runtime dependency on it.
# ---------------------------------------------------------------------------
if [ ! -f "$PREFIX/lib/libpng12.a" ]; then
    echo "[qemu] building libpng 1.2.32"
    (cd "$OUT/libpng-build" &&
     "$SRC/libpng-1.2.32/configure" --prefix="$PREFIX" --disable-shared >configure.log 2>&1 &&
     make -j"$JOBS" >make.log 2>&1 && make install >install.log 2>&1)
else
    echo "[qemu] libpng already built"
fi

# ---------------------------------------------------------------------------
# 2. libnvmemmory.so - the NV-memory model library loaded via ctypes by the
#    syborg_nvmemorydevice python plugin. (The shipped Makefile expects an
#    in-tree QEMU configure, so the single source file is compiled directly.)
# ---------------------------------------------------------------------------
echo "[qemu] building libnvmemmory.so"
g++ -DHAVE_STDINT_H -DNVMEMORY_EXPORTS -O2 -fPIC \
    -I"$SRC/model-libraries/commoninc" \
    -shared -Wl,-soname,libnvmemmory.so \
    -o "$PREFIX/lib/libnvmemmory.so" "$SRC/model-libraries/nvmemmory/nvmemmory.cpp"

# ---------------------------------------------------------------------------
# 3. QEMU itself (arm-softmmu only, headless: no SDL).
# ---------------------------------------------------------------------------
cd "$OUT/qemu-build"
if [ ! -f config-host.mak ]; then
    echo "[qemu] configuring"
    "$SRC/qemu-symbian-svp/configure" \
        --target-list=arm-softmmu --disable-sdl --disable-gfx-check \
        --png-config="$PREFIX/bin/libpng-config" \
        --extra-cflags="-I$PREFIX/include" \
        --extra-ldflags="-L$PREFIX/lib" >configure.log 2>&1 \
        || { tail -30 configure.log; exit 1; }
fi

# Build only the emulator ("recurse-all"). The stock `all` target also runs the
# model-libraries Makefile, which needs an in-tree configure; libnvmemmory was
# already built in step 2.
echo "[qemu] compiling (-j$JOBS)"
if ! make -j"$JOBS" recurse-all >make.log 2>&1; then
    echo "[qemu] parallel build failed, retrying serially for a readable error"
    make recurse-all >make.log 2>&1 || { tail -40 make.log; exit 1; }
fi

BIN="$OUT/qemu-build/arm-softmmu/qemu-system-arm"
[ -x "$BIN" ] || { echo "[!] $BIN not produced"; exit 1; }
echo "[qemu] OK: $BIN"
file "$BIN" | cut -c1-120
