/* ARM AEABI 64-bit integer helpers (__aeabi_lmul, __aeabi_ldivmod, ...).
 *
 * GCCE resolves these against drtaeabi.dso, so euser, WServ, FNTSTORE, Qt
 * and others import them from drtaeabi.dll. The implementations are GCC's
 * libgcc routines, extracted with their symbols prefixed by __real_ (they
 * have hidden visibility); these default-visibility thunks export them under
 * the frozen EABI names.
 */
.syntax unified
.text
.arm

.macro THUNK name
    .global \name
    .type \name, %function
\name:
    b __real_\name
.endm

    THUNK __aeabi_lasr
    THUNK __aeabi_lcmp
    THUNK __aeabi_ldivmod
    THUNK __aeabi_llsl
    THUNK __aeabi_llsr
    THUNK __aeabi_lmul
    THUNK __aeabi_ulcmp
    THUNK __aeabi_uldivmod
