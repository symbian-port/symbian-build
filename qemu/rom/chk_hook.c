#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <stdarg.h>
#include <execinfo.h>
#include <dlfcn.h>

void print_bt(const char *msg) {
    void *array[30];
    size_t size = backtrace(array, 30);
    fprintf(stderr, "\n=== %s ===\n", msg);
    backtrace_symbols_fd(array, size, STDERR_FILENO);
    fprintf(stderr, "=== End Backtrace ===\n");
}

char *__strcpy_chk(char *dest, const char *src, size_t destlen) {
    size_t slen = strlen(src);
    if (slen >= destlen) {
        char buf[256];
        snprintf(buf, sizeof(buf), "OVERFLOW in __strcpy_chk: destlen=%zu, srclen=%zu, src='%s'", destlen, slen, src);
        print_bt(buf);
    }
    return strcpy(dest, src);
}

char *__strcat_chk(char *dest, const char *src, size_t destlen) {
    size_t dlen = strlen(dest);
    size_t slen = strlen(src);
    if (dlen + slen >= destlen) {
        char buf[256];
        snprintf(buf, sizeof(buf), "OVERFLOW in __strcat_chk: destlen=%zu, cur=%zu, add=%zu, src='%s'", destlen, dlen, slen, src);
        print_bt(buf);
    }
    return strcat(dest, src);
}

char *__strncat_chk(char *dest, const char *src, size_t n, size_t destlen) {
    size_t dlen = strlen(dest);
    size_t slen = strlen(src);
    if (slen > n) slen = n;
    if (dlen + slen >= destlen) {
        char buf[256];
        snprintf(buf, sizeof(buf), "OVERFLOW in __strncat_chk: destlen=%zu, cur=%zu, add=%zu", destlen, dlen, slen);
        print_bt(buf);
    }
    return strncat(dest, src, n);
}

int __sprintf_chk(char *s, int flag, size_t slen, const char *format, ...) {
    va_list ap;
    va_start(ap, format);
    char tmp[4096];
    int len = vsnprintf(tmp, sizeof(tmp), format, ap);
    va_end(ap);
    if (len >= 0 && (size_t)len >= slen) {
        char buf[256];
        snprintf(buf, sizeof(buf), "OVERFLOW in __sprintf_chk: slen=%zu, reslen=%d, str='%.100s'", slen, len, tmp);
        print_bt(buf);
    }
    memcpy(s, tmp, len + 1);
    return len;
}

int __snprintf_chk(char *s, size_t maxlen, int flag, size_t slen, const char *format, ...) {
    if (maxlen > slen) {
        char buf[256];
        snprintf(buf, sizeof(buf), "OVERFLOW in __snprintf_chk: maxlen=%zu, slen=%zu", maxlen, slen);
        print_bt(buf);
    }
    va_list ap;
    va_start(ap, format);
    int ret = vsnprintf(s, maxlen, format, ap);
    va_end(ap);
    return ret;
}

int __vsprintf_chk(char *s, int flag, size_t slen, const char *format, va_list ap) {
    char tmp[4096];
    int len = vsnprintf(tmp, sizeof(tmp), format, ap);
    if (len >= 0 && (size_t)len >= slen) {
        char buf[256];
        snprintf(buf, sizeof(buf), "OVERFLOW in __vsprintf_chk: slen=%zu, reslen=%d, str='%.100s'", slen, len, tmp);
        print_bt(buf);
    }
    memcpy(s, tmp, len + 1);
    return len;
}

void *__memmove_chk(void *dest, const void *src, size_t len, size_t destlen) {
    if (len > destlen) {
        char buf[256];
        snprintf(buf, sizeof(buf), "OVERFLOW in __memmove_chk: len=%zu, destlen=%zu", len, destlen);
        print_bt(buf);
    }
    return memmove(dest, src, len);
}

void *__memcpy_chk(void *dest, const void *src, size_t len, size_t destlen) {
    if (len > destlen) {
        char buf[256];
        snprintf(buf, sizeof(buf), "OVERFLOW in __memcpy_chk: len=%zu, destlen=%zu", len, destlen);
        print_bt(buf);
    }
    return memcpy(dest, src, len);
}

void __stack_chk_fail(void) {
    print_bt("STACK SMASHING in __stack_chk_fail");
    abort();
}

