#!/bin/bash
# Build the hand-written EABI runtime stub DLLs (drtaeabi, dfpaeabi, dfprvct-thunk).
#
# Why: the RVCT/ARM runtime DLLs that the stock ROM expects are not available
# with the open GCCE toolchain, so stand-ins are compiled from qemu/stubs/*.c,
# augmented with GCC's libsupc++ / libgcc_eh for standard C++ exception handling.
# To satisfy Symbian's ROM requirement of zero writable static data (no WSD/BSS),
# exception allocations use User::Alloc and thread globals use UserSvr::DllTls().
#
# Runs INSIDE the symbian-build container (see qemu/Makefile). Outputs go to
# /epoc32/release/armv5/{urel,lib} and are mirrored into the workspace cache
# so the next container start restores them.
set -euo pipefail

WS="${WORKSPACE_DIR:-/workspace}"
SRC="$WS/qemu/stubs"
OUT="$WS/out/stubs"
G=/opt/symbian/toolchains/gcce/bin/arm-none-symbianelf
URel=/epoc32/release/armv5/urel
LIB=/epoc32/release/armv5/lib
DEFS=/sf/os/kernelhwsrv/kernel/eka/compsupp/eabi

mkdir -p "$OUT" "$URel" "$LIB" "$WS/.epoc32_release/armv5/urel" "$WS/.epoc32_release/armv5/lib"

build_stub() {
    local name="$1"; shift
    local extra_ld="$*"
    echo "[stub] $name"
    if [ -f "$SRC/$name.s" ]; then
        "$G-gcc" -march=armv5t -marm -c "$SRC/$name.s" -o "$OUT/$name.o"
    else
        "$G-gcc" -march=armv5t -marm -mapcs -mthumb-interwork -O2 -fno-builtin \
            -fno-stack-protector -fPIC -DDRT_TRACE="${DRT_TRACE:-2}" \
            -c "$SRC/$name.c" -o "$OUT/$name.o"
    fi
    # -nostdlib: the stubs must not pull in libgcc implicitly (see drtaeabi.c
    # for why a self-recursive __aeabi_idiv is dangerous); $extra_ld opts in.
    "$G-gcc" -shared -nostdlib -Wl,--no-undefined -Wl,-e,_E32Dll \
        -o "$OUT/$name.elf" "$OUT/$name.o" $extra_ld
    # Export ordinals MUST match the frozen .def shipped in compsupp/eabi, since
    # every importer links against a .dso generated from that same file.
    perl /epoc32/tools/prepdef.pl "$DEFS/${name}u.def" "$OUT/$name.prep.def"
    elf2e32 --elfinput="$OUT/$name.elf" --output="$OUT/$name.dll" \
        --dso="$OUT/$name.dso" --definput="$OUT/$name.prep.def" \
        --defoutput="$OUT/$name.out.def" \
        --targettype=DLL --uid1=0x10000079 --uid2=0x1000008d \
        --vid=0x70000001 --capability=all \
        --linkas="$name.dll" --fpu=softvfp --version=0.0 \
        --libpath="$LIB" --unfrozen \
        >"$OUT/$name.elf2e32.log" 2>&1 || { cat "$OUT/$name.elf2e32.log"; return 1; }
    install -m 755 "$OUT/$name.dll" "$URel/$name.dll"
    install -m 755 "$OUT/$name.dso" "$LIB/$name.dso"
    install -m 755 "$OUT/$name.dll" "$WS/.epoc32_release/armv5/urel/$name.dll"
    install -m 755 "$OUT/$name.dso" "$WS/.epoc32_release/armv5/lib/$name.dso"
}

# Prepare custom EH archive for drtaeabi (extract libsupc++ and libgcc_eh,
# renaming hidden internal routines so drtaeabi can export them with DEFAULT visibility).
mkdir -p "$OUT/eh_tmp"
(
    cd "$OUT/eh_tmp"
    "$G-ar" x /opt/symbian/toolchains/gcce/arm-none-symbianelf/lib/libsupc++.a
    "$G-ar" x /opt/symbian/toolchains/gcce/lib/gcc/arm-none-symbianelf/4.6.3/libgcc_eh.a
    # Exclude objects with writable static data (emergency buffers and globals)
    # and operator new/delete (provided by scppnwdl.dll).
    # Drtaeabi provides heap-allocated (User::Alloc) and TLS-based (UserSvr::DllTls)
    # implementations so drtaeabi.dll contains zero BSS and zero data.
    rm -f eh_alloc.o eh_globals.o eh_term_handler.o eh_unex_handler.o new_handler.o \
          new_op.o new_opnt.o new_opv.o new_opvnt.o del_op.o del_opnt.o del_opv.o del_opvnt.o \
          eh_terminate.o eh_call.o
    "$G-objcopy" \
        --redefine-sym _ZNSt9type_infoD2Ev=__hidden_type_info_d2 \
        --redefine-sym _ZNSt9type_infoD1Ev=__hidden_type_info_d1 \
        --redefine-sym _ZNSt9type_infoD0Ev=__hidden_type_info_d0 \
        --redefine-sym _ZNKSt9type_infoeqERKS_=__hidden_type_info_eq \
        tinfo.o
    "$G-objcopy" \
        --redefine-sym _ZNKSt9type_info6beforeERKS_=__hidden_type_info_before \
        tinfo2.o
    "$G-objcopy" \
        --redefine-sym __cxa_type_match=__hidden_cxa_type_match \
        eh_arm.o
    "$G-objcopy" \
        --redefine-sym __cxa_throw=__hidden_cxa_throw \
        eh_throw.o
    "$G-objcopy" \
        --redefine-sym _Unwind_VRS_Get=__hidden_Unwind_VRS_Get \
        --redefine-sym _Unwind_VRS_Set=__hidden_Unwind_VRS_Set \
        --redefine-sym _Unwind_VRS_Pop=__hidden_Unwind_VRS_Pop \
        --redefine-sym __aeabi_unwind_cpp_pr0=__hidden_aeabi_unwind_cpp_pr0 \
        --redefine-sym __aeabi_unwind_cpp_pr1=__hidden_aeabi_unwind_cpp_pr1 \
        --redefine-sym __aeabi_unwind_cpp_pr2=__hidden_aeabi_unwind_cpp_pr2 \
        unwind-arm.o
    rm -f "$OUT/libeh_clean.a"
    "$G-ar" cr "$OUT/libeh_clean.a" *.o
)
rm -rf "$OUT/eh_tmp"

# Prepare the 64-bit integer helpers, and the 32-bit division that
# aeabi_div.s thunks to, for drtaeabi from libgcc.a, prefixed like the soft-fp
# archive below. The prefix also renames their internal references
# (__gnu_ldivmod_helper, __udivdi3, __aeabi_uidiv, ...), so the closure must be
# complete and cannot bind to drtaeabi's own exports.
mkdir -p "$OUT/long_tmp"
(
    cd "$OUT/long_tmp"
    LIBGCC="$("$G-gcc" -print-libgcc-file-name)"
    OBJS="_aeabi_ldivmod.o _aeabi_uldivmod.o _aeabi_lcmp.o _aeabi_ulcmp.o _muldi3.o _ashldi3.o _lshrdi3.o _ashrdi3.o bpabi.o _divdi3.o _udivdi3.o _divsi3.o _udivsi3.o _dvmd_tls.o"
    for o in $OBJS; do
        "$G-ar" x "$LIBGCC" "$o"
        "$G-objcopy" --prefix-symbols=__real_ "$o" "p_$o"
    done
    rm -f "$OUT/libdrt_long.a"
    "$G-ar" cr "$OUT/libdrt_long.a" p_*.o
)
rm -rf "$OUT/long_tmp"

"$G-gcc" -march=armv5t -c "$SRC/aeabi_div.s" -o "$OUT/aeabi_div.o"
"$G-gcc" -march=armv5t -marm -c "$SRC/aeabi_long.s" -o "$OUT/aeabi_long.o"
"$G-g++" -march=armv5t -marm -mapcs -mthumb-interwork -O2 -fno-stack-protector -fno-pic \
    -c "$SRC/xleave.cpp" -o "$OUT/xleave.o"
build_stub drtaeabi "$OUT/aeabi_div.o $OUT/aeabi_long.o $OUT/xleave.o $OUT/libdrt_long.a -Wl,--whole-archive $OUT/libeh_clean.a -Wl,--no-whole-archive /epoc32/release/armv5/lib/euser.dso"

# Prepare custom soft-fp archive for dfpaeabi from libgcc.a
mkdir -p "$OUT/dfp_tmp"
(
    cd "$OUT/dfp_tmp"
    LIBGCC="$("$G-gcc" -print-libgcc-file-name)"
    OBJS="_arm_addsubdf3.o _arm_addsubsf3.o _arm_cmpdf2.o _arm_cmpsf2.o _arm_fixdfsi.o _arm_fixsfsi.o _arm_fixunsdfsi.o _arm_fixunssfsi.o _arm_muldivdf3.o _arm_muldivsf3.o _arm_negdf2.o _arm_negsf2.o _arm_truncdfsf2.o _arm_unorddf2.o _arm_unordsf2.o _fixdfdi.o _fixsfdi.o _fixunsdfdi.o _fixunssfdi.o"
    for o in $OBJS; do
        "$G-ar" x "$LIBGCC" "$o"
        "$G-objcopy" --prefix-symbols=__real_ "$o" "p_$o"
    done
    rm -f "$OUT/libdfp_clean.a"
    "$G-ar" cr "$OUT/libdfp_clean.a" p_*.o
)
rm -rf "$OUT/dfp_tmp"

build_stub dfpaeabi "$OUT/libdfp_clean.a"
build_stub dfprvct-thunk "$("$G-gcc" -print-libgcc-file-name)"
echo "[stub] done"
