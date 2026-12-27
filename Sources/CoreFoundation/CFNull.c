/* SPDX-License-Identifier: BSD-2-Clause */
#include "TqInternal.h"
#include "TqRuntime.h"

TQ_DECLARE_CLASS(NSNull);

static const TqInstance null = {TQ_CLASS_ADDRESS(NSNull), TqTypeNull};
const CFNullRef kCFNull = (CFNullRef)&null;

CFTypeID CFNullGetTypeID(void) {
    return TqTypeNull;
}
