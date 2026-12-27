/* SPDX-License-Identifier: BSD-2-Clause */
#import <Foundation/NSNull.h>

#include "TqInternal.h"
#include "TqUncounted.h"

/* Its one instance is kCFNull. */
@implementation NSNull

+ (NSNull *)null { return (NSNull *)kCFNull; }

+ (instancetype)allocWithZone:(NSZone *)zone {
    (void)zone;
    return (id)kCFNull;
}

- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return self;
}

- (CFTypeID)tq_typeID { return TqTypeNull; }

TQ_NEVER_COUNTED

@end
