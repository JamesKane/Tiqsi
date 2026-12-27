/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef COREFOUNDATION_CFSTRING_H
#define COREFOUNDATION_CFSTRING_H

#include <CoreFoundation/CFBase.h>

typedef const struct CF_BRIDGED_TYPE(NSString) __CFString *CFStringRef;

/* A constant string, laid out by the compiler in both builds (docs/lld/constants.md §1). */
#define CFSTR(text) ((CFStringRef)__builtin___CFStringMakeConstantString("" text ""))

CF_EXPORT CFTypeID CFStringGetTypeID(void);
CF_EXPORT CFIndex CFStringGetLength(CFStringRef string);
CF_EXPORT UniChar CFStringGetCharacterAtIndex(CFStringRef string, CFIndex index);

#endif
