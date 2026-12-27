/* SPDX-License-Identifier: BSD-2-Clause */
/* The answers of what exists by name (docs/lld/by-name.md §2). */
#include "TqByName.h"

#include <dispatch/dispatch.h>
#include <stdio.h>

void TqMissing(const char *what, bool *said) {
    if (!__atomic_exchange_n(said, true, __ATOMIC_RELAXED))
        fprintf(stderr, "Tiqsi: %s is not built\n", what);
}

NSError *TqNotBuilt(void) { return [NSError errorWithDomain:NSCocoaErrorDomain code:NSFeatureUnsupportedError userInfo:nil]; }

void TqAnswerLater(id handler, int arguments) {
    if (!handler)
        return;
    id kept = [handler copy];
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSError *error = TqNotBuilt();
            switch (arguments) {
            case -1: ((void (^)(id))kept)([NSArray array]); break;
            case 0: ((void (^)(void))kept)(); break;
            case 1: ((void (^)(id))kept)(error); break;
            case 2: ((void (^)(id, id))kept)(nil, error); break;
            default: ((void (^)(id, id, id))kept)(nil, nil, error); break;
            }
        }
        [kept release];
    });
}

BOOL TqQueryIsEmpty(id query) {
    [query retain];
    CFRunLoopPerformBlock(CFRunLoopGetCurrent(), kCFRunLoopCommonModes, ^{
        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        [center postNotificationName:@"NSMetadataQueryDidStartGatheringNotification" object:query];
        [center postNotificationName:@"NSMetadataQueryDidFinishGatheringNotification" object:query];
        [query release];
    });
    CFRunLoopWakeUp(CFRunLoopGetCurrent());
    return YES;
}
