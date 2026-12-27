/* SPDX-License-Identifier: BSD-2-Clause */
#import "forms.h"

#include <stdlib.h>

@interface TqtPlainString : NSString {
    unichar *units;
    NSUInteger count;
}
@end

@implementation TqtPlainString
- (instancetype)initWithUnits:(const unichar *)given count:(NSUInteger)number {
    self = [super init];
    if (self) {
        units = malloc((number + 1) * sizeof *units);
        for (NSUInteger i = 0; i < number; i++)
            units[i] = given[i];
        count = number;
    }
    return self;
}
- (NSUInteger)length { return count; }
- (unichar)characterAtIndex:(NSUInteger)index {
    if (index >= count)
        [NSException raise:@"TqtRange" format:@"%lu", (unsigned long)index];
    return units[index];
}
- (void)dealloc {
    free(units);
    [super dealloc];
}
@end

NSString *form_of(NSString *text, int form) {
    NSUInteger length = [text length];
    unichar *units = malloc((length + 1) * sizeof *units);
    for (NSUInteger i = 0; i < length; i++)
        units[i] = [text characterAtIndex:i];
    NSString *made;
    switch (form) {
    case 0: made = [[NSString alloc] initWithCharacters:units length:length]; break;
    case 1: made = [[NSMutableString alloc] initWithCharacters:units length:length]; break;
    case 2: return [[[NSString alloc] initWithCharactersNoCopy:units length:length freeWhenDone:YES] autorelease];
    default: made = [[TqtPlainString alloc] initWithUnits:units count:length]; break;
    }
    free(units);
    return [made autorelease];
}

bool same_units(NSString *a, NSString *b, const char *file, int line) {
    if (!a || !b)
        return tq_truth(a == b, "both strings are nil", file, line);
    NSUInteger la = [a length], lb = [b length];
    unichar *ua = malloc(la * 2 + 2), *ub = malloc(lb * 2 + 2);
    for (NSUInteger i = 0; i < la; i++)
        ua[i] = [a characterAtIndex:i];
    for (NSUInteger i = 0; i < lb; i++)
        ub[i] = [b characterAtIndex:i];
    bool same = tq_bytes(ua, la * 2, ub, lb * 2, "the units of the two strings are the same", file, line);
    free(ua);
    free(ub);
    return same;
}
