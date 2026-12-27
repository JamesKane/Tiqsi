/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSOBJCRUNTIME_H
#define FOUNDATION_NSOBJCRUNTIME_H

#include <limits.h>
#include <objc/objc.h>
#include <objc/runtime.h>

#ifdef __APPLE__
#include <objc/NSObjCRuntime.h>
#else
typedef long NSInteger;
typedef unsigned long NSUInteger;
#define NSIntegerMax LONG_MAX
#define NSIntegerMin LONG_MIN
#define NSUIntegerMax ULONG_MAX
#endif

#ifdef __cplusplus
#define FOUNDATION_EXPORT extern "C" __attribute__((visibility("default")))
#else
#define FOUNDATION_EXPORT extern __attribute__((visibility("default")))
#endif

typedef enum __attribute__((enum_extensibility(open))) NSComparisonResult : NSInteger {
    NSOrderedAscending = -1,
    NSOrderedSame,
    NSOrderedDescending
} NSComparisonResult;

/* Before an @interface: the class can be used and subclassed outside its library. */
#define TQ_PUBLIC_CLASS __attribute__((visibility("default")))

#endif
