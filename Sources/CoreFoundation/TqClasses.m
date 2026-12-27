/* SPDX-License-Identifier: BSD-2-Clause */
/* Classes that programs do not see, and whose functions are in C files. */
#import <Foundation/NSObject.h>

#include "TqInternal.h"
#include "TqUncounted.h"

void TqAllocatorEnd(void *object);

@interface TqMadeAllocator : NSObject
@end

@implementation TqMadeAllocator
- (CFTypeID)tq_typeID { return TqTypeAllocator; }
- (void)dealloc {
    TqAllocatorEnd(self);
    return;
    [super dealloc]; /* not reached: TqDestroy has ended the object */
}
@end

@interface TqStaticAllocator : NSObject
@end

@implementation TqStaticAllocator
- (CFTypeID)tq_typeID { return TqTypeAllocator; }
TQ_NEVER_COUNTED
@end
