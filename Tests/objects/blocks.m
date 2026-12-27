/* SPDX-License-Identifier: BSD-2-Clause */
/* Blocks as objects. */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>

typedef int (^TqtBlock)(void);

TEST(block_copy, "-[NSObject copy]") {
    __block int calls = 0;
    int seven = 7;
    id held = nil;
    @autoreleasepool {
        TqtBlock block = ^{ return calls++, seven; };
        held = [block copy];
        id again = [held copy];
        EXPECT_PTR(again, held);
        [again release];
        [[held retain] release];
        [[held retain] autorelease];
    }
    EXPECT_INT(((TqtBlock)held)(), 7);
    EXPECT_INT(calls, 1);
    EXPECT([held isKindOfClass:[NSObject class]]);
    EXPECT([held isEqual:held]);
    NSArray *array = [NSArray arrayWithObject:held];
    [held release];
    EXPECT_INT(((TqtBlock)array[0])(), 7);
    TqtBlock global = ^{ return 3; };
    id copy = [global copy];
    EXPECT_INT(((TqtBlock)copy)(), 3);
    [copy release];
}
