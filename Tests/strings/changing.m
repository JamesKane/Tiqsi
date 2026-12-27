/* SPDX-License-Identifier: BSD-2-Clause */
/* NSMutableString (docs/lld/string-storage.md §3). */
#import "forms.h"

/* A program's own mutable string has three primitive methods. */
@interface TqtMutableString : NSMutableString {
    NSMutableString *held;
}
@end
@implementation TqtMutableString
- (instancetype)init {
    self = [super init];
    if (self)
        held = [[NSMutableString alloc] init];
    return self;
}
- (NSUInteger)length { return [held length]; }
- (unichar)characterAtIndex:(NSUInteger)index { return [held characterAtIndex:index]; }
- (void)replaceCharactersInRange:(NSRange)range withString:(NSString *)string { [held replaceCharactersInRange:range withString:string]; }
- (void)dealloc {
    [held release];
    [super dealloc];
}
@end

#define EACH_MUTABLE(s)                                                                             \
    for (int form = 0; form < 2; form++)                                                            \
        for (NSMutableString *s = [[[form ? [TqtMutableString class] : [NSMutableString class] alloc] init] autorelease], *once = s; \
             once; once = nil)

TEST(changes, "-[NSMutableString replaceCharactersInRange:withString:]") {
    EACH_MUTABLE(s) {
        [s appendString:@"hello"];
        [s insertString:@"\u2014" atIndex:0];
        EXPECT_TEXT(s, @"\u2014hello");
        [s deleteCharactersInRange:NSMakeRange(1, 2)];
        EXPECT_TEXT(s, @"\u2014llo");
        [s replaceCharactersInRange:NSMakeRange(0, 1) withString:@"xyz"];
        EXPECT_TEXT(s, @"xyzllo");
        [s appendString:s];
        EXPECT_TEXT(s, @"xyzlloxyzllo");
        [s setString:@"\u00e9"];
        EXPECT_TEXT(s, @"\u00e9");
        [s appendFormat:@"-%d", 7];
        EXPECT_TEXT(s, @"\u00e9-7");
        [s setString:@""];
        EXPECT_UINT([s length], 0);
    }
}

TEST(no_such_place, "-[NSMutableString insertString:atIndex:]") {
    NSMutableString *s = [NSMutableString stringWithString:@"abc"];
    NSString *none = nil;
    EXPECT(CAUGHT([s insertString:@"x" atIndex:4]) != nil);
    EXPECT(CAUGHT([s deleteCharactersInRange:NSMakeRange(2, 2)]) != nil);
    EXPECT(CAUGHT([s replaceCharactersInRange:NSMakeRange(4, 0) withString:@"x"]) != nil);
    EXPECT(CAUGHT([s appendString:none]) != nil);
    EXPECT(CAUGHT([s setString:none]) != nil);
    EXPECT_TEXT(s, @"abc");
}

TEST(replaced_in_place, "-[NSMutableString replaceOccurrencesOfString:withString:options:range:]") {
    EACH_MUTABLE(s) {
        [s setString:@"abcabcabc"];
        EXPECT_UINT([s replaceOccurrencesOfString:@"bc" withString:@"-" options:0 range:NSMakeRange(0, 6)], 2);
        EXPECT_TEXT(s, @"a-a-abc");
        EXPECT_UINT([s replaceOccurrencesOfString:@"A" withString:@"" options:0 range:NSMakeRange(0, 7)], 0);
        EXPECT_UINT([s replaceOccurrencesOfString:@"A" withString:@"\u00e9\u00e9" options:NSCaseInsensitiveSearch
                                            range:NSMakeRange(0, 7)], 3);
        EXPECT_TEXT(s, @"\u00e9\u00e9-\u00e9\u00e9-\u00e9\u00e9bc");
    }
}

TEST(grown, "-[NSMutableString appendString:]") {
    NSMutableString *s = [NSMutableString stringWithCapacity:10];
    for (int i = 0; i < 1000; i++)
        [s appendString:i == 500 ? @"\u20ac" : @"ab"];
    EXPECT_UINT([s length], 1999);
    EXPECT_UINT([s characterAtIndex:999], 'b');
    EXPECT_UINT([s characterAtIndex:1000], 0x20AC);
    EXPECT_UINT([s characterAtIndex:1998], 'b');
}
