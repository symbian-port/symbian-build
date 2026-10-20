#define EXPORT __attribute__((visibility("default")))

extern void _ZN6RDebug6PrintfEPKcz(const char*, ...);

/* Serial tracing. Each byte is one MMIO write to QEMU's Python UART, and at
   level 2 every User::Leave prints about a dozen lines.
     0  fatal conditions only
     1  plus one line per throw
     2  plus allocation, catch matching and every unwind-table lookup; the
        Find_exidx PCs after a throw are its unwind stack (docs/qemu.md, 15) */
#ifndef DRT_TRACE
#define DRT_TRACE 2
#endif
#define DRT_LOG(level, ...) \
    do { if (DRT_TRACE >= (level)) _ZN6RDebug6PrintfEPKcz(__VA_ARGS__); } while (0)
extern void _ZN4User9InvariantEv(void);

EXPORT int _E32Dll(int r) { return 1; }
EXPORT void abort(void) {
    _ZN6RDebug6PrintfEPKcz("[DRT] abort() called!\n");
    _ZN4User9InvariantEv();
}

EXPORT void* _ZNKSt9type_info4nameEv(void) { return 0; }
EXPORT void* _ZNKSt9type_infoneERKS_(void) { return 0; }
EXPORT void* _ZNSt10bad_typeidC1ERKS_(void) { return 0; }
EXPORT void* _ZNSt10bad_typeidC1Ev(void) { return 0; }
EXPORT void* _ZNSt10bad_typeidC2ERKS_(void) { return 0; }
EXPORT void* _ZNSt10bad_typeidC2Ev(void) { return 0; }
EXPORT void* _ZNSt10bad_typeidaSERKS_(void) { return 0; }
EXPORT void* _ZNSt8bad_castC1ERKS_(void) { return 0; }
EXPORT void* _ZNSt8bad_castC1Ev(void) { return 0; }
EXPORT void* _ZNSt8bad_castC2ERKS_(void) { return 0; }
EXPORT void* _ZNSt8bad_castC2Ev(void) { return 0; }
EXPORT void* _ZNSt8bad_castaSERKS_(void) { return 0; }
EXPORT void* _ZSt21__gen_dummy_typeinfosv(void) { return 0; }
EXPORT const unsigned int _ZTIPKa[16] = {0};
EXPORT const unsigned int _ZTIPKb[16] = {0};
EXPORT const unsigned int _ZTIPKc[16] = {0};
EXPORT const unsigned int _ZTIPKd[16] = {0};
EXPORT const unsigned int _ZTIPKe[16] = {0};
EXPORT const unsigned int _ZTIPKf[16] = {0};
EXPORT const unsigned int _ZTIPKh[16] = {0};
EXPORT const unsigned int _ZTIPKi[16] = {0};
EXPORT const unsigned int _ZTIPKj[16] = {0};
EXPORT const unsigned int _ZTIPKl[16] = {0};
EXPORT const unsigned int _ZTIPKm[16] = {0};
EXPORT const unsigned int _ZTIPKs[16] = {0};
EXPORT const unsigned int _ZTIPKt[16] = {0};
EXPORT const unsigned int _ZTIPKv[16] = {0};
EXPORT const unsigned int _ZTIPKw[16] = {0};
EXPORT const unsigned int _ZTIPKx[16] = {0};
EXPORT const unsigned int _ZTIPKy[16] = {0};
EXPORT const unsigned int _ZTIPa[16] = {0};
EXPORT const unsigned int _ZTIPb[16] = {0};
EXPORT const unsigned int _ZTIPc[16] = {0};
EXPORT const unsigned int _ZTIPd[16] = {0};
EXPORT const unsigned int _ZTIPe[16] = {0};
EXPORT const unsigned int _ZTIPf[16] = {0};
EXPORT const unsigned int _ZTIPh[16] = {0};
EXPORT const unsigned int _ZTIPi[16] = {0};
EXPORT const unsigned int _ZTIPj[16] = {0};
EXPORT const unsigned int _ZTIPl[16] = {0};
EXPORT const unsigned int _ZTIPm[16] = {0};
EXPORT const unsigned int _ZTIPs[16] = {0};
EXPORT const unsigned int _ZTIPt[16] = {0};
EXPORT const unsigned int _ZTIPv[16] = {0};
EXPORT const unsigned int _ZTIPw[16] = {0};
EXPORT const unsigned int _ZTIPx[16] = {0};
EXPORT const unsigned int _ZTIPy[16] = {0};
EXPORT const unsigned int _ZTIa[16] = {0};
EXPORT const unsigned int _ZTIb[16] = {0};
EXPORT const unsigned int _ZTIc[16] = {0};
EXPORT const unsigned int _ZTId[16] = {0};
EXPORT const unsigned int _ZTIe[16] = {0};
EXPORT const unsigned int _ZTIf[16] = {0};
EXPORT const unsigned int _ZTIh[16] = {0};
EXPORT const unsigned int _ZTIi[16] = {0};
EXPORT const unsigned int _ZTIj[16] = {0};
EXPORT const unsigned int _ZTIl[16] = {0};
EXPORT const unsigned int _ZTIm[16] = {0};
EXPORT const unsigned int _ZTIs[16] = {0};
EXPORT const unsigned int _ZTIt[16] = {0};
EXPORT const unsigned int _ZTIv[16] = {0};
EXPORT const unsigned int _ZTIw[16] = {0};
EXPORT const unsigned int _ZTIx[16] = {0};
EXPORT const unsigned int _ZTIy[16] = {0};
EXPORT void* __aeabi_idiv0(void) { return 0; }
EXPORT void* __aeabi_ldiv0(void) { return 0; }
EXPORT void* __aeabi_memclr(void) { return 0; }
EXPORT void* __aeabi_memclr4(void) { return 0; }
EXPORT void* __aeabi_memclr8(void) { return 0; }
EXPORT void* __aeabi_memcpy(void) { return 0; }
EXPORT void* __aeabi_memcpy4(void) { return 0; }
EXPORT void* __aeabi_memcpy8(void) { return 0; }
EXPORT void* __aeabi_memmove(void) { return 0; }
EXPORT void* __aeabi_memmove4(void) { return 0; }
EXPORT void* __aeabi_memmove8(void) { return 0; }
EXPORT void* __aeabi_memset(void) { return 0; }
EXPORT void* __aeabi_memset4(void) { return 0; }
EXPORT void* __aeabi_memset8(void) { return 0; }
EXPORT void* __aeabi_uread4(void) { return 0; }
EXPORT void* __aeabi_uread8(void) { return 0; }
EXPORT void* __aeabi_uwrite4(void) { return 0; }
EXPORT void* __aeabi_uwrite8(void) { return 0; }
EXPORT void* __get_typeid(void) { return 0; }
EXPORT void* _ZN23TCppRTExceptionsGlobalsC1Ev(void) { return 0; }
EXPORT void* _ZN23TCppRTExceptionsGlobalsC2Ev(void) { return 0; }
EXPORT void* __ARM_get_typeid(void) { return 0; }
EXPORT void* _ZN23TCppRTExceptionsGlobals22Init2ndEmergencyBufferEv(void) { return 0; }
EXPORT void* _ZN23TCppRTExceptionsGlobals22Kill2ndEmergencyBufferEv(void) { return 0; }

/* Hidden routines in unwind-arm.o and tinfo.o */
extern void* __hidden_Unwind_VRS_Get(void* c, int rc, int rn, int rep, void* v);
extern void* __hidden_Unwind_VRS_Set(void* c, int rc, int rn, int rep, void* v);
extern void* __hidden_Unwind_VRS_Pop(void* c, int rc, int rn, int rep);
extern void* __hidden_aeabi_unwind_cpp_pr0(int state, void* ucb, void* ctx);
extern void* __hidden_aeabi_unwind_cpp_pr1(int state, void* ucb, void* ctx);
extern void* __hidden_aeabi_unwind_cpp_pr2(int state, void* ucb, void* ctx);
extern void* __hidden_type_info_d2(void*);
extern void* __hidden_type_info_d1(void*);
extern void* __hidden_type_info_d0(void*);
extern int __hidden_type_info_eq(void*, void*);
extern int __hidden_type_info_before(void*, void*);

/* Export wrappers for hidden routines */
EXPORT void* _Unwind_VRS_Get(void* c, int rc, int rn, int rep, void* v) { return __hidden_Unwind_VRS_Get(c, rc, rn, rep, v); }
EXPORT void* _Unwind_VRS_Set(void* c, int rc, int rn, int rep, void* v) { return __hidden_Unwind_VRS_Set(c, rc, rn, rep, v); }
EXPORT void* _Unwind_VRS_Pop(void* c, int rc, int rn, int rep) { return __hidden_Unwind_VRS_Pop(c, rc, rn, rep); }
EXPORT void* __aeabi_unwind_cpp_pr0(int state, void* ucb, void* ctx) { return __hidden_aeabi_unwind_cpp_pr0(state, ucb, ctx); }
EXPORT void* __aeabi_unwind_cpp_pr1(int state, void* ucb, void* ctx) { return __hidden_aeabi_unwind_cpp_pr1(state, ucb, ctx); }
EXPORT void* __aeabi_unwind_cpp_pr2(int state, void* ucb, void* ctx) { return __hidden_aeabi_unwind_cpp_pr2(state, ucb, ctx); }
EXPORT void* _ZNSt9type_infoD2Ev(void* this) { return __hidden_type_info_d2(this); }
EXPORT void* _ZNSt9type_infoD1Ev(void* this) { return __hidden_type_info_d1(this); }
EXPORT void* _ZNSt9type_infoD0Ev(void* this) { return __hidden_type_info_d0(this); }
EXPORT int _ZNKSt9type_infoeqERKS_(void* this, void* that) { return __hidden_type_info_eq(this, that); }
EXPORT int _ZNKSt9type_info6beforeERKS_(void* this, void* that) { return __hidden_type_info_before(this, that); }

#include <stddef.h>

/* euser exports for heap and thread-local storage */
extern void* _ZN4User5AllocEi(int);
extern void _ZN4User4FreeEPv(void*);
extern void* _ZN7UserSvr6DllTlsEi(int);
extern int _ZN7UserSvr9DllSetTlsEiPv(int, void*);

#define TLS_KEY 0x1000008d

void* malloc(size_t sz) {
    return _ZN4User5AllocEi((int)sz);
}

void free(void* p) {
    if (p) _ZN4User4FreeEPv(p);
}

void* _Znaj(size_t sz) {
    return _ZN4User5AllocEi((int)sz);
}

void _ZdlPv(void* p) {
    if (p) _ZN4User4FreeEPv(p);
}

void _ZdaPv(void* p) {
    if (p) _ZN4User4FreeEPv(p);
}

void* memset(void* s, int c, size_t n) {
    unsigned char* p = (unsigned char*)s;
    while (n--) *p++ = (unsigned char)c;
    return s;
}

void* memcpy(void* d, const void* s, size_t n) {
    unsigned char* dp = (unsigned char*)d;
    const unsigned char* sp = (const unsigned char*)s;
    while (n--) *dp++ = *sp++;
    return d;
}

int strcmp(const char* s1, const char* s2) {
    while (*s1 && (*s1 == *s2)) { s1++; s2++; }
    return *(const unsigned char*)s1 - *(const unsigned char*)s2;
}

int __cxa_atexit(void (*f)(void*), void* p, void* d) { return 0; }

/* Zero-BSS C++ Exception Allocation & Globals */
EXPORT void* __cxa_allocate_exception(size_t thrown_size) {
    size_t total = thrown_size + 128;
    void* p = _ZN4User5AllocEi((int)total);
    if (!p) return 0;
    memset(p, 0, 128);
    DRT_LOG(2, "[DRT] alloc_exception size=%u (ret=0x%08x)\n", (unsigned)thrown_size, (unsigned)__builtin_return_address(0));
    return (char*)p + 128;
}

EXPORT void __cxa_free_exception(void* thrown_exception) {
    if (thrown_exception) {
        _ZN4User4FreeEPv((char*)thrown_exception - 128);
    }
}

EXPORT void* __cxa_allocate_dependent_exception(void) {
    void* p = _ZN4User5AllocEi(128);
    if (p) memset(p, 0, 128);
    return p;
}

EXPORT void __cxa_free_dependent_exception(void* p) {
    if (p) _ZN4User4FreeEPv(p);
}

struct __cxa_eh_globals {
    void *caughtExceptions;
    unsigned int uncaughtExceptions;
};

EXPORT struct __cxa_eh_globals* __cxa_get_globals(void) {
    struct __cxa_eh_globals* g = (struct __cxa_eh_globals*)_ZN7UserSvr6DllTlsEi(TLS_KEY);
    if (!g) {
        g = (struct __cxa_eh_globals*)_ZN4User5AllocEi(sizeof(struct __cxa_eh_globals));
        if (g) {
            g->caughtExceptions = 0;
            g->uncaughtExceptions = 0;
            _ZN7UserSvr9DllSetTlsEiPv(TLS_KEY, g);
        }
    }
    return g;
}

EXPORT struct __cxa_eh_globals* __cxa_get_globals_fast(void) {
    return (struct __cxa_eh_globals*)_ZN7UserSvr6DllTlsEi(TLS_KEY);
}

EXPORT void _ZSt9terminatev(void) {
    _ZN6RDebug6PrintfEPKcz("[DRT] std::terminate() called!\n");
    _ZN4User9InvariantEv();
}

EXPORT void _ZSt10unexpectedv(void) {
    _ZN6RDebug6PrintfEPKcz("[DRT] std::unexpected() called!\n");
    _ZN4User9InvariantEv();
}

EXPORT void _ZN10__cxxabiv111__terminateEPFvvE(void (*h)(void)) {
    if (h) h();
    _ZSt9terminatev();
}

EXPORT void _ZN10__cxxabiv112__unexpectedEPFvvE(void (*h)(void)) {
    if (h) h();
    _ZSt10unexpectedv();
}

void __init_terminate_handler(void) {}
void __init_unexpected_handler(void) {}
void* const _ZN10__cxxabiv119__terminate_handlerE = 0;
void* const _ZN10__cxxabiv120__unexpected_handlerE = 0;

EXPORT void __cxa_call_unexpected(void* p) {
    _ZN6RDebug6PrintfEPKcz("[DRT] __cxa_call_unexpected called! obj=0x%08x\n", (unsigned int)p);
    _ZN4User9InvariantEv();
}

EXPORT void __cxa_call_terminate(void* p) {
    _ZN6RDebug6PrintfEPKcz("[DRT] __cxa_call_terminate called! obj=0x%08x\n", (unsigned int)p);
    _ZN4User9InvariantEv();
}

EXPORT void (*_ZSt13set_terminatePFvvE(void (*f)(void)))(void) { return 0; }
EXPORT void (*_ZSt14set_unexpectedPFvvE(void (*f)(void)))(void) { return 0; }

extern int __hidden_cxa_type_match(void* ucbp, void* catch_type, int is_ref, void** matched);

EXPORT int __cxa_type_match(void* ucbp, void* catch_type, int is_ref, void** matched) {
    int res = __hidden_cxa_type_match(ucbp, catch_type, is_ref, matched);
    DRT_LOG(2, "[DRT] type_match catch=0x%08x -> res=%d\n", (unsigned int)catch_type, res);
    return res;
}

extern void __hidden_cxa_throw(void* obj, void* tinfo, void (*dest)(void*));

EXPORT void __cxa_throw(void* obj, void* tinfo, void (*dest)(void*)) {
    int reason = *(int*)((char*)obj + 4);
    DRT_LOG(1, "[DRT] throw obj=0x%08x reason=%d (ret=0x%08x)\n",
        (unsigned int)obj, reason,
        (unsigned int)__builtin_return_address(0));
    __hidden_cxa_throw(obj, tinfo, dest);
}

EXPORT void (*_ZSt15set_new_handlerPFvvE(void (*func)(void)))(void) { return 0; }

struct TExceptionDescriptor {
    unsigned int iExIdxBase;
    unsigned int iExIdxLimit;
    unsigned int iROSegmentBase;
    unsigned int iROSegmentLimit;
};

struct TRomExceptionSearchTable {
    int iNumEntries;
    unsigned int iEntries[1];
};

extern void* _ZN7UserSvr16RomHeaderAddressEv(void);
extern unsigned int _ZN7UserSvr19ExceptionDescriptorEm(unsigned int);

__asm__(
    ".section .rodata\n"
    ".align 2\n"
    ".global Symbian$$CPP$$Exception$$Descriptor\n"
    ".type Symbian$$CPP$$Exception$$Descriptor, %object\n"
    "Symbian$$CPP$$Exception$$Descriptor:\n"
    ".word __exidx_start\n"
    ".word __exidx_end\n"
    ".word _E32Dll + 1\n"
    ".word __exidx_end\n"
    ".word 0\n"
    ".text\n"
);

EXPORT void* __gnu_Unwind_Find_exidx(void* pc_val, int* pcount) {
    unsigned int pc = (unsigned int)pc_val;
    struct TExceptionDescriptor* ed = 0;

    char* rom_hdr = (char*)_ZN7UserSvr16RomHeaderAddressEv();
    if (rom_hdr) {
        struct TRomExceptionSearchTable* est = *(struct TRomExceptionSearchTable**)(rom_hdr + 0xbc);
        if (est && est->iNumEntries > 0) {
            unsigned int first = est->iEntries[0];
            unsigned int fencepost = est->iEntries[est->iNumEntries];
            if (pc >= first && pc < fencepost) {
                int l = 0;
                int r = est->iNumEntries;
                while (r > l) {
                    int m = (l + r) >> 1;
                    if (est->iEntries[m] > pc)
                        r = m;
                    else
                        l = m + 1;
                }
                unsigned int val = est->iEntries[l - 1];
                if (pc >= val && pc < est->iEntries[l]) {
                    ed = *(struct TExceptionDescriptor**)(val - 4);
                    if (ed) {
                        unsigned int ro_base = ed->iROSegmentBase & ~1;
                        unsigned int ro_limit = ed->iROSegmentLimit;
                        if (pc < ro_base || pc >= ro_limit) {
                            ed = 0;
                        }
                    }
                }
            }
        }
    }

    if (!ed) {
        unsigned int desc = _ZN7UserSvr19ExceptionDescriptorEm(pc);
        if (desc) {
            ed = (struct TExceptionDescriptor*)(desc & ~1);
        }
    }

    if (ed && ed->iExIdxBase && ed->iExIdxLimit > ed->iExIdxBase) {
        *pcount = (int)((ed->iExIdxLimit - ed->iExIdxBase) / 8);
        DRT_LOG(2, "[DRT] Find_exidx pc=0x%08x -> base=0x%08x cnt=%d\n", pc, ed->iExIdxBase, *pcount);
        return (void*)ed->iExIdxBase;
    }

    _ZN6RDebug6PrintfEPKcz("[DRT] Find_exidx pc=0x%08x -> NOT FOUND\n", pc);
    return 0;
}
