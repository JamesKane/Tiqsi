/* SPDX-License-Identifier: BSD-2-Clause */
/* The methods of the string classes of ours (docs/lld/string-storage.md §1). NSString's others read through
   TqReader, which knows these classes. */
#import "TqConcreteString.h"

#include "TqRuntime.h"
#include "TqText.h"
#include "TqUncounted.h"

void TqOuterStringEnd(void *object);
void TqMutableStringEnd(void *object);

#define TQ_STRING_PRIMITIVES                                                                        \
    -(NSUInteger)length {                                                                           \
        TqCharacters characters;                                                                    \
        TqStringGetCharacters(self, &characters);                                                   \
        return (NSUInteger)characters.length;                                                       \
    }                                                                                               \
    -(unichar)characterAtIndex : (NSUInteger)index {                                                \
        TqCharacters characters;                                                                    \
        TqStringGetCharacters(self, &characters);                                                   \
        if (index >= (NSUInteger)characters.length)                                                 \
            TqRaiseRange(self, "characterAtIndex:");                                                \
        return TqCharacterAt(&characters, (CFIndex)index);                                          \
    }

@implementation TqConcreteString
TQ_STRING_PRIMITIVES
@end

#define TQ_ENDS_WITH(FUNCTION)                                                                      \
    -(void)dealloc {                                                                                \
        FUNCTION(self);                                                                             \
        return;                                                                                     \
        [super dealloc]; /* not reached: the function has ended the object */                       \
    }

@interface TqString : TqConcreteString
@end
@implementation TqString
TQ_ENDS_WITH(TqDestroy)
@end

@interface TqOuterString : TqConcreteString
@end
@implementation TqOuterString
TQ_ENDS_WITH(TqOuterStringEnd)
@end

@interface TqMutableString : NSMutableString
@end
@implementation TqMutableString
TQ_STRING_PRIMITIVES
TQ_ENDS_WITH(TqMutableStringEnd)

- (void)replaceCharactersInRange:(NSRange)range withString:(NSString *)string {
    TQ_CHECK_NIL(string);
    TQ_CHECK_RANGE(range, [self length]);
    TqMutableStringReplace((CFMutableStringRef)self, CFRangeMake((CFIndex)range.location, (CFIndex)range.length),
                           (CFStringRef)string);
}
@end

/* An init method gives another object in the place of its receiver, which is static and has nothing to set up. */
#pragma clang diagnostic ignored "-Wobjc-designated-initializers"

/* The one instance that alloc gives of each abstract class. */
@interface TqStringPlaceholder : NSString
@end
@implementation TqStringPlaceholder
- (instancetype)init { return (id)CFSTR(""); }
TQ_NEVER_COUNTED
@end

@interface TqMutableStringPlaceholder : NSMutableString
@end
@implementation TqMutableStringPlaceholder
- (instancetype)init { return (id)TqMutableStringCreate(NULL, 0); }
TQ_NEVER_COUNTED
@end
