/* ARM AEABI integer division routines (__aeabi_idiv, __aeabi_uidiv,
 * __aeabi_idivmod, __aeabi_uidivmod).
 *
 * Thunks to GCC's libgcc routines, extracted into libdrt_long.a with their
 * symbols prefixed by __real_ (see aeabi_long.s). Those normalise with CLZ
 * and jump into an unrolled loop, so a division costs a few instructions per
 * quotient bit; the previous fixed 32-step loop showed up as up to 15% of
 * the guest's busy time in Qt. As before, a divide by zero returns 0 for both
 * quotient and remainder (libgcc's would return 0xffffffff).
 *
 * Pure assembly with default symbol visibility so that elf2e32 can export
 * them. Unlike a naive C implementation (a / b), this avoids GCC emitting
 * recursive calls back into __aeabi_idiv.
 */
.syntax unified
.arch armv5t
.text
.arm

.macro DIV name
    .global \name
    .type \name, %function
\name:
    cmp     r1, #0
    beq     .Ldiv0
    b       __real_\name
.endm

    DIV __aeabi_idiv
    DIV __aeabi_idivmod
    DIV __aeabi_uidiv
    DIV __aeabi_uidivmod

.Ldiv0:
    mov     r0, #0
    mov     r1, #0
    bx      lr
