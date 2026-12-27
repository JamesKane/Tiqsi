/* SPDX-License-Identifier: BSD-2-Clause */
/* The classes behind the compiler's constant strings (docs/lld/constants.md). None declares a field:
   the methods read the compiler's layout. */
#import <Foundation/NSString.h>

#include "TqConstants.h"
#include "TqInternal.h"
#include "TqRuntime.h"

/* What the constant classes share: they are never counted, and their storage is read by
   TqStringGetCharacters. */
@interface TqConstantString : NSString
@end

@implementation TqConstantString

+ (instancetype)alloc {
    TqFail("+[%s alloc]: the class has only the compiler's instances", class_getName(self));
}

- (instancetype)retain { return self; }
- (oneway void)release { }
- (instancetype)autorelease { return self; }
- (NSUInteger)retainCount { return NSUIntegerMax; }

/* The Apple-ABI runtime asks these of a class that counts for itself. */
- (BOOL)allowsWeakReference { return YES; }
- (BOOL)retainWeakReference { return YES; }

- (NSUInteger)length {
    TqCharacters characters;
    TqStringGetCharacters(self, &characters);
    return (NSUInteger)characters.length;
}

- (unichar)characterAtIndex:(NSUInteger)index {
    TqCharacters characters;
    TqStringGetCharacters(self, &characters);
    if (index >= (NSUInteger)characters.length)
        TqFail("-[%s characterAtIndex:]: index %lu of a string of length %ld",
               object_getClassName(self), index, characters.length);
    return TqCharacterAt(&characters, (CFIndex)index);
}

@end

/* The build aliases ___CFConstantStringClassReference to this class (docs/lld/constants.md §3). */
TQ_PUBLIC_CLASS
@interface TqCFConstantString : TqConstantString
@end

@implementation TqCFConstantString
@end

#if TQ_HAS_PACKED_STRINGS

/* The compiler names this class. */
TQ_PUBLIC_CLASS
@interface NSConstantString : TqConstantString
@end

@implementation NSConstantString
@end

@interface TqPackedString : TqConstantString
@end

@implementation TqPackedString

/* The only +load in the two libraries: before it has run, a short constant string has no class
   (docs/lld/constants.md §4). */
+ (void)load {
    if (!objc_registerSmallObjectClass_np(self, TQ_PACKED_STRING_TAG))
        TqFail("another library has taken the class of short constant strings");
    TqSetRuntimeHooks();
}

@end

#endif

bool TqStringGetCharacters(CFTypeRef string, TqCharacters *characters) {
    Class class = object_getClass((id)string);
    characters->bytes = NULL;
    characters->units = NULL;

    if (class == [TqCFConstantString class]) {
        const TqCFConstantStringLayout *layout = string;
        characters->length = layout->length;
        if (layout->flags & TqCFConstantStringIsUnits)
            characters->units = layout->characters;
        else
            characters->bytes = layout->characters;
        return true;
    }
#if TQ_HAS_PACKED_STRINGS
    if (class == [TqPackedString class]) {
        uintptr_t packed = (uintptr_t)string;
        characters->length = (packed >> 3) & 0x1F;
        for (CFIndex i = 0; i < characters->length; i++)
            characters->unpacked[i] = (packed >> (57 - 7 * i)) & 0x7F;
        characters->bytes = characters->unpacked;
        return true;
    }
    if (class == [NSConstantString class]) {
        const TqRuntimeConstantStringLayout *layout = string;
        characters->length = layout->length;
        switch (layout->flags & TqRuntimeConstantStringForm) {
        case TqRuntimeConstantStringASCII: characters->bytes = layout->characters; break;
        case TqRuntimeConstantStringUnits: characters->units = layout->characters; break;
        default: TqFail("a constant string of an unknown form, flags %#x", layout->flags);
        }
        return true;
    }
#endif
    return false;
}
