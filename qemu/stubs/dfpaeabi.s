.syntax unified
.text
.arm

.global _E32Dll
.type _E32Dll, %function
_E32Dll:
    mov r0, #1
    bx lr

.macro THUNK name
    .global \name
    .type \name, %function
\name:
    b __real_\name
.endm

    THUNK __aeabi_cdcmpeq
    THUNK __aeabi_cdcmple
    THUNK __aeabi_cdrcmple
    THUNK __aeabi_cfcmpeq
    THUNK __aeabi_cfcmple
    THUNK __aeabi_cfrcmple
    THUNK __aeabi_d2f
    THUNK __aeabi_d2iz
    THUNK __aeabi_d2lz
    THUNK __aeabi_d2uiz
    THUNK __aeabi_d2ulz
    THUNK __aeabi_dadd
    THUNK __aeabi_dcmpeq
    THUNK __aeabi_dcmpge
    THUNK __aeabi_dcmpgt
    THUNK __aeabi_dcmple
    THUNK __aeabi_dcmplt
    THUNK __aeabi_dcmpun
    THUNK __aeabi_ddiv
    THUNK __aeabi_dmul
    THUNK __aeabi_dneg
    THUNK __aeabi_drsub
    THUNK __aeabi_dsub
    THUNK __aeabi_f2d
    THUNK __aeabi_f2iz
    THUNK __aeabi_f2lz
    THUNK __aeabi_f2uiz
    THUNK __aeabi_f2ulz
    THUNK __aeabi_fadd
    THUNK __aeabi_fcmpeq
    THUNK __aeabi_fcmpge
    THUNK __aeabi_fcmpgt
    THUNK __aeabi_fcmple
    THUNK __aeabi_fcmplt
    THUNK __aeabi_fcmpun
    THUNK __aeabi_fdiv
    THUNK __aeabi_fmul
    THUNK __aeabi_fneg
    THUNK __aeabi_frsub
    THUNK __aeabi_fsub
    THUNK __aeabi_i2d
    THUNK __aeabi_i2f
    THUNK __aeabi_l2d
    THUNK __aeabi_l2f
    THUNK __aeabi_ui2d
    THUNK __aeabi_ui2f
    THUNK __aeabi_ul2d
    THUNK __aeabi_ul2f
