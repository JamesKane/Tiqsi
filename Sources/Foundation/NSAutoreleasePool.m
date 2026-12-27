/* SPDX-License-Identifier: BSD-2-Clause */
/* A face of the runtime's pools (docs/lld/nsobject.md §4). */
#import <Foundation/NSAutoreleasePool.h>

#include "../CoreFoundation/TqInternal.h"
#include "../CoreFoundation/TqRuntime.h"

@implementation NSAutoreleasePool {
    void *token;
}

#ifndef __APPLE__
/* libobjc2 looks for this method. Without it, it would send this class a message for each object. */
- (void)_ARCCompatibleAutoreleasePool { }
#endif

- (instancetype)init {
    self = [super init];
    if (self)
        token = objc_autoreleasePoolPush();
    return self;
}

+ (void)addObject:(id)anObject { objc_autorelease(anObject); }
- (void)addObject:(id)anObject { objc_autorelease(anObject); }

- (void)drain { [self dealloc]; }
- (oneway void)release { [self dealloc]; }

- (void)dealloc {
    objc_autoreleasePoolPop(token);
    [super dealloc];
}

- (instancetype)retain {
    TqRaise(TqInvalidArgument, "*** -[NSAutoreleasePool retain]: Cannot retain an autorelease pool");
}

- (instancetype)autorelease {
    TqRaise(TqInvalidArgument, "*** -[NSAutoreleasePool autorelease]: Cannot autorelease an autorelease pool");
}

- (NSUInteger)retainCount { return 1; }

@end
