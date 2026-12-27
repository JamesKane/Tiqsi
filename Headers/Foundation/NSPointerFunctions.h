/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSPOINTERFUNCTIONS_H
#define FOUNDATION_NSPOINTERFUNCTIONS_H

#import <Foundation/NSObject.h>

typedef NSUInteger NSPointerFunctionsOptions;
enum {
    NSPointerFunctionsStrongMemory = 0,
    NSPointerFunctionsOpaqueMemory = 2,
    NSPointerFunctionsWeakMemory = 5,
    NSPointerFunctionsObjectPersonality = 0,
    NSPointerFunctionsOpaquePersonality = 1 << 8,
    NSPointerFunctionsObjectPointerPersonality = 2 << 8,
    NSPointerFunctionsCopyIn = 1 << 16
};

#endif
