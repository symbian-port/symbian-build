#define EXPORT __attribute__((visibility("default")))

EXPORT int __aeabi_dcmpeq(double a, double b) { return a == b; }
EXPORT int __aeabi_dcmplt(double a, double b) { return a < b; }
EXPORT int __aeabi_dcmple(double a, double b) { return a <= b; }
EXPORT int __aeabi_dcmpge(double a, double b) { return a >= b; }
EXPORT int __aeabi_dcmpgt(double a, double b) { return a > b; }
EXPORT int __aeabi_dcmpun(double a, double b) { return (a != a) || (b != b); }

EXPORT int __aeabi_fcmpeq(float a, float b) { return a == b; }
EXPORT int __aeabi_fcmplt(float a, float b) { return a < b; }
EXPORT int __aeabi_fcmple(float a, float b) { return a <= b; }
EXPORT int __aeabi_fcmpge(float a, float b) { return a >= b; }
EXPORT int __aeabi_fcmpgt(float a, float b) { return a > b; }
EXPORT int __aeabi_fcmpun(float a, float b) { return (a != a) || (b != b); }

EXPORT int __aeabi_cdcmpeq(double a, double b) { return a == b; }
EXPORT int __aeabi_cdcmple(double a, double b) { return a <= b; }
EXPORT int __aeabi_cdrcmple(double a, double b) { return b <= a; }

EXPORT int __aeabi_cfcmpeq(float a, float b) { return a == b; }
EXPORT int __aeabi_cfcmple(float a, float b) { return a <= b; }
EXPORT int __aeabi_cfrcmple(float a, float b) { return b <= a; }

EXPORT double __aeabi_dadd(double a, double b) { return a + b; }
EXPORT double __aeabi_dsub(double a, double b) { return a - b; }
EXPORT double __aeabi_drsub(double a, double b) { return b - a; }
EXPORT double __aeabi_dmul(double a, double b) { return a * b; }
EXPORT double __aeabi_ddiv(double a, double b) { return a / b; }
EXPORT double __aeabi_dneg(double a) { return -a; }

EXPORT float __aeabi_fadd(float a, float b) { return a + b; }
EXPORT float __aeabi_fsub(float a, float b) { return a - b; }
EXPORT float __aeabi_frsub(float a, float b) { return b - a; }
EXPORT float __aeabi_fmul(float a, float b) { return a * b; }
EXPORT float __aeabi_fdiv(float a, float b) { return a / b; }
EXPORT float __aeabi_fneg(float a) { return -a; }

EXPORT float __aeabi_d2f(double a) { return (float)a; }
EXPORT double __aeabi_f2d(float a) { return (double)a; }

EXPORT int __aeabi_d2iz(double a) { return (int)a; }
EXPORT int __aeabi_f2iz(float a) { return (int)a; }
EXPORT unsigned int __aeabi_d2uiz(double a) { return (unsigned int)a; }
EXPORT unsigned int __aeabi_f2uiz(float a) { return (unsigned int)a; }
EXPORT long long __aeabi_d2lz(double a) { return (long long)a; }
EXPORT long long __aeabi_f2lz(float a) { return (long long)a; }
EXPORT unsigned long long __aeabi_d2ulz(double a) { return (unsigned long long)a; }
EXPORT unsigned long long __aeabi_f2ulz(float a) { return (unsigned long long)a; }

EXPORT double __aeabi_i2d(int a) { return (double)a; }
EXPORT float __aeabi_i2f(int a) { return (float)a; }
EXPORT double __aeabi_ui2d(unsigned int a) { return (double)a; }
EXPORT float __aeabi_ui2f(unsigned int a) { return (float)a; }
EXPORT double __aeabi_l2d(long long a) { return (double)a; }
EXPORT float __aeabi_l2f(long long a) { return (float)a; }
EXPORT double __aeabi_ul2d(unsigned long long a) { return (double)a; }
EXPORT float __aeabi_ul2f(unsigned long long a) { return (float)a; }

EXPORT int _E32Dll(int r) { return 1; }
