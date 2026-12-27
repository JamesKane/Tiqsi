/* SPDX-License-Identifier: BSD-2-Clause */
/* What all formatters have (docs/lld/formatters.md). */
#import <Foundation/Foundation.h>

#include <objc/runtime.h>

#include "TqInternal.h"

@implementation NSFormatter

- (id)copyWithZone:(NSZone *)zone { return [[[self class] allocWithZone:zone] init]; }
- (void)encodeWithCoder:(NSCoder *)coder { (void)coder; }
- (instancetype)initWithCoder:(NSCoder *)coder {
    (void)coder;
    return [super init];
}

static _Noreturn void abstract(id self, SEL selector) {
    TqRaise(TqInvalidArgument, "*** -%s is for the subclasses of NSFormatter, and %s has none of its own", sel_getName(selector),
            object_getClassName(self));
}
- (NSString *)stringForObjectValue:(id)object {
    (void)object;
    abstract(self, _cmd);
}
- (BOOL)getObjectValue:(id *)object forString:(NSString *)string errorDescription:(NSString **)error {
    (void)object, (void)string, (void)error;
    abstract(self, _cmd);
}
- (NSString *)editingStringForObjectValue:(id)object { return [self stringForObjectValue:object]; }
- (NSAttributedString *)attributedStringForObjectValue:(id)object withDefaultAttributes:(NSDictionary *)attributes {
    (void)object, (void)attributes;
    return nil;
}
- (BOOL)isPartialStringValid:(NSString *)partial newEditingString:(NSString **)replacement errorDescription:(NSString **)error {
    (void)partial;
    if (replacement)
        *replacement = nil;
    if (error)
        *error = nil;
    return YES;
}
- (BOOL)isPartialStringValid:(NSString **)partial proposedSelectedRange:(NSRangePointer)proposed originalString:(NSString *)original
       originalSelectedRange:(NSRange)selected errorDescription:(NSString **)error {
    (void)original, (void)selected;
    NSString *replacement = nil;
    BOOL valid = [self isPartialStringValid:*partial newEditingString:&replacement errorDescription:error];
    if (!valid && replacement) {
        *partial = replacement;
        if (proposed)
            *proposed = NSMakeRange([replacement length], 0);
    }
    return valid;
}

@end
