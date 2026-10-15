#define EXPORT __attribute__((visibility("default")))

EXPORT double _ll_sto_d(long long val) { return (double)val; }
EXPORT double _ll_usto_d(unsigned long long val) { return (double)val; }
EXPORT long long _ll_sfrom_d(double val) { return (long long)val; }
EXPORT unsigned long long _ll_usfrom_d(double val) { return (unsigned long long)val; }
EXPORT float _ll_sto_f(long long val) { return (float)val; }
EXPORT float _ll_usto_f(unsigned long long val) { return (float)val; }
EXPORT long long _ll_sfrom_f(float val) { return (long long)val; }
EXPORT unsigned long long _ll_usfrom_f(float val) { return (unsigned long long)val; }
EXPORT int _E32Dll(int r) { return 1; }
