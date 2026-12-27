/* SPDX-License-Identifier: BSD-2-Clause */
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>

#include "TqInternal.h"
#include "TqRuntime.h"
#include "TqVersion.h"

/* Foundation refers to this symbol, whose name has the version in it. So it does not load with a
   CoreFoundation of another version (docs/designs/libraries.md §2). */
__attribute__((visibility("default"))) const char TQ_VERSION_SYMBOL = 0;

/* As macOS 15 answers (docs/lld/by-name.md §5). */
const double kCFCoreFoundationVersionNumber = 3423;

/* The runtime keeps the one count (docs/designs/libraries.md §3). */
CFTypeRef CFRetain(CFTypeRef cf) {
    if (!cf)
        TqFail("CFRetain() of NULL");
    return objc_retain((id)cf);
}

void CFRelease(CFTypeRef cf) {
    if (!cf)
        TqFail("CFRelease() of NULL");
    objc_release((id)cf);
}

CFTypeID CFGetTypeID(CFTypeRef cf) {
    if (!cf)
        TqFail("CFGetTypeID() of NULL");
    return TqSendTypeID(cf);
}

CFTypeRef CFAutorelease(CFTypeRef cf) {
    if (!cf)
        TqFail("CFAutorelease() of NULL");
    return objc_autorelease((id)cf);
}

CFTypeRef CFMakeCollectable(CFTypeRef cf) {
    return cf;
}

Boolean CFEqual(CFTypeRef a, CFTypeRef b) {
    if (!a || !b)
        TqFail("CFEqual() of NULL");
    return a == b || TqSendIsEqual(a, b);
}

CFHashCode CFHash(CFTypeRef cf) {
    if (!cf)
        TqFail("CFHash() of NULL");
    return TqSendHash(cf);
}

CFIndex CFGetRetainCount(CFTypeRef cf) {
    if (!cf)
        TqFail("CFGetRetainCount() of NULL");
    return (CFIndex)TqSendRetainCount(cf);
}

/* An object of a class that is not ours was made with none. */
CFAllocatorRef CFGetAllocator(CFTypeRef cf) {
    return TqAllocatorOf(cf);
}

_Noreturn void TqFail(const char *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    fputs("Tiqsi: ", stderr);
    vfprintf(stderr, format, arguments);
    fputc('\n', stderr);
    va_end(arguments);
    abort();
}
