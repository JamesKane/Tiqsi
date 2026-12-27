/* SPDX-License-Identifier: BSD-2-Clause */
/* The classes behind the compiler's constant strings (docs/lld/constants.md). None declares a field:
   TqStringForms.c reads the compiler's layout. */
#import "TqConcreteString.h"

#include "TqInternal.h"
#include "TqRuntime.h"
#include "TqUncounted.h"

/* What the constant classes share: they are never counted. */
@interface TqConstantString : TqConcreteString
@end

@implementation TqConstantString

+ (instancetype)alloc {
    TqFail("+[%s alloc]: the class has only the compiler's instances", class_getName(self));
}

TQ_NEVER_COUNTED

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
