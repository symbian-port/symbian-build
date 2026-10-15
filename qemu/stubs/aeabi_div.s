/* ARM AEABI integer division routines (__aeabi_idiv, __aeabi_uidiv,
 * __aeabi_idivmod, __aeabi_uidivmod).
 *
 * Implemented in pure ARM assembly with default symbol visibility so
 * that elf2e32 can export them. Unlike a naive C implementation (a / b),
 * this avoids GCC emitting recursive calls back into __aeabi_idiv.
 */
.syntax unified
.arch armv5t
.text
.align 2

.global __aeabi_uidiv
.type __aeabi_uidiv, %function
.global __aeabi_uidivmod
.type __aeabi_uidivmod, %function
.global __aeabi_idiv
.type __aeabi_idiv, %function
.global __aeabi_idivmod
.type __aeabi_idivmod, %function

/* Unsigned 32-bit division:
 * Input:  r0 = numerator, r1 = denominator
 * Output: r0 = quotient,  r1 = remainder
 */
__aeabi_uidiv:
__aeabi_uidivmod:
    cmp     r1, #0
    beq     .Ldiv0_u
    mov     r2, #0          /* r2 = remainder */
    mov     r3, #0          /* r3 = quotient */
    mov     ip, #32         /* 32 bits to shift */
.Lloop_u:
    movs    r0, r0, lsl #1
    adc     r2, r2, r2
    cmp     r2, r1
    subcs   r2, r2, r1
    adc     r3, r3, r3
    subs    ip, ip, #1
    bne     .Lloop_u
    mov     r0, r3
    mov     r1, r2
    bx      lr
.Ldiv0_u:
    mov     r0, #0
    mov     r1, #0
    bx      lr

/* Signed 32-bit division:
 * Input:  r0 = numerator, r1 = denominator
 * Output: r0 = quotient,  r1 = remainder
 */
__aeabi_idiv:
__aeabi_idivmod:
    cmp     r1, #0
    beq     .Ldiv0_s
    push    {r4, r5, lr}
    eor     r4, r0, r1      /* r4 bit 31 = sign of quotient */
    mov     r5, r0          /* r5 bit 31 = sign of remainder */
    cmp     r0, #0
    rsblt   r0, r0, #0      /* r0 = abs(numerator) */
    cmp     r1, #0
    rsblt   r1, r1, #0      /* r1 = abs(denominator) */
    bl      __aeabi_uidivmod
    cmp     r4, #0
    rsblt   r0, r0, #0      /* negate quotient if signs differed */
    cmp     r5, #0
    rsblt   r1, r1, #0      /* remainder has sign of numerator */
    pop     {r4, r5, pc}
.Ldiv0_s:
    mov     r0, #0
    mov     r1, #0
    bx      lr
