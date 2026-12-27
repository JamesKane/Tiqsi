/* SPDX-License-Identifier: BSD-2-Clause */
#import "TqConcreteString.h"

#include "TqInternal.h"
#include "TqRuntime.h"

@implementation TqConcreteString

- (NSUInteger)length {
    TqCharacters characters;
    TqStringGetCharacters(self, &characters);
    return (NSUInteger)characters.length;
}

- (unichar)characterAtIndex:(NSUInteger)index {
    TqCharacters characters;
    TqStringGetCharacters(self, &characters);
    if (index >= (NSUInteger)characters.length)
        TqRaise(TqInvalidArgument, "-[%s characterAtIndex:]: Range or index out of bounds", object_getClassName(self));
    return TqCharacterAt(&characters, (CFIndex)index);
}

@end

/* The strings that are made while running (docs/lld/exceptions.md §3). */
@interface TqMadeString : TqConcreteString
@end

@implementation TqMadeString
- (void)dealloc {
    TqDestroy(self);
    return;
    [super dealloc]; /* not reached: TqDestroy has ended the object */
}
@end
