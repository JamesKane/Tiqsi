/* SPDX-License-Identifier: BSD-2-Clause */
#import <Foundation/NSString.h>

#include "TqInternal.h"
#include "TqRuntime.h"

@implementation NSString

/* The two primitive methods are a subclass's to give. */
- (NSUInteger)length {
    TqFail("-[%s length] is not implemented by the subclass", object_getClassName(self));
}

- (unichar)characterAtIndex:(NSUInteger)index {
    (void)index;
    TqFail("-[%s characterAtIndex:] is not implemented by the subclass", object_getClassName(self));
}

/* A string that does not change is its own copy. */
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}

- (CFTypeID)tq_typeID {
    return TqTypeString;
}

@end
