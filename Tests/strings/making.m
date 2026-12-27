/* SPDX-License-Identifier: BSD-2-Clause */
/* Making strings and taking parts of them (docs/lld/string-storage.md §1, §2, §5). */
#import "forms.h"

#include <stdlib.h>

TEST(empty, "-[NSString init]") {
    EXPECT_UINT([[[[NSString alloc] init] autorelease] length], 0);
    EXPECT_UINT([[NSString string] length], 0);
    EXPECT_UINT([[NSMutableString string] length], 0);
    const unichar *none = NULL;
    EXPECT_UINT([[NSString stringWithCharacters:none length:0] length], 0);
}

TEST(from_utf8, "-[NSString initWithUTF8String:]") {
    EXPECT_TEXT([NSString stringWithUTF8String:"abc"], @"abc");
    EXPECT_TEXT([NSString stringWithUTF8String:"h\xC3\xA9 \xF0\x9F\x98\x80"], @"h\u00e9 \U0001F600");
    EXPECT_PTR([NSString stringWithUTF8String:"\xC3("], nil);
    const char *none = NULL;
    EXPECT(CAUGHT([NSString stringWithUTF8String:none]) != nil);
}

TEST(from_a_string, "-[NSString initWithString:]") {
    EACH_FORM(s, @"h\u00e9llo") {
        EXPECT_TEXT([NSString stringWithString:s], @"h\u00e9llo");
        EXPECT_TEXT([NSMutableString stringWithString:s], @"h\u00e9llo");
    }
    NSString *none = nil;
    EXPECT(CAUGHT([NSString stringWithString:none]) != nil);
}

TEST(not_abstract, "-[NSString length]") {
    EXPECT(CAUGHT((void)[[[NSMutableString alloc] init] characterAtIndex:0]) != nil);
}

TEST(copies, "-[NSString copyWithZone:]") {
    NSMutableString *mutable = [NSMutableString stringWithString:@"abc"];
    NSString *copy = [[mutable copy] autorelease];
    [mutable appendString:@"d"];
    EXPECT_TEXT(copy, @"abc");
    EXPECT_TEXT(mutable, @"abcd");
    EXPECT(![copy isKindOfClass:[NSMutableString class]] || CAUGHT([(NSMutableString *)copy appendString:@"x"]) != nil);
    EACH_FORM(s, @"\u00e9t\u00e9") {
        NSMutableString *other = [[s mutableCopy] autorelease];
        [other appendString:@"!"];
        EXPECT_TEXT(other, @"\u00e9t\u00e9!");
        EXPECT_TEXT(s, @"\u00e9t\u00e9");
        EXPECT_TEXT([[s copy] autorelease], @"\u00e9t\u00e9");
    }
}

TEST(characters, "-[NSString getCharacters:range:]") {
    EACH_FORM(s, @"a\u00e9\U0001F600z") {
        unichar units[5] = {0};
        [s getCharacters:units range:NSMakeRange(1, 3)];
        EXPECT_UINT(units[0], 0xE9);
        EXPECT_UINT(units[1], 0xD83D);
        EXPECT_UINT(units[2], 0xDE00);
        EXPECT_UINT(units[3], 0);
        EXPECT(CAUGHT([s getCharacters:units range:NSMakeRange(4, 2)]) != nil);
        EXPECT(CAUGHT((void)[s characterAtIndex:5]) != nil);
    }
}

TEST(parts, "-[NSString substringWithRange:]") {
    EACH_FORM(s, @"abc\u00e9f") {
        EXPECT_TEXT([s substringWithRange:NSMakeRange(1, 3)], @"bc\u00e9");
        EXPECT_TEXT([s substringFromIndex:2], @"c\u00e9f");
        EXPECT_TEXT([s substringFromIndex:5], @"");
        EXPECT_TEXT([s substringToIndex:2], @"ab");
        EXPECT_TEXT([s substringToIndex:0], @"");
        EXPECT(CAUGHT([s substringWithRange:NSMakeRange(5, 2)]) != nil);
        EXPECT(CAUGHT([s substringWithRange:NSMakeRange(6, 0)]) != nil);
        EXPECT(CAUGHT([s substringFromIndex:6]) != nil);
        EXPECT(CAUGHT([s substringToIndex:6]) != nil);
    }
}

TEST(range_exception, "-[NSString substringFromIndex:]") {
    NSException *thrown = CAUGHT([form_of(@"abc", 0) substringFromIndex:7]);
    EXPECT([[thrown name] isEqualToString:NSRangeException]);
    EXPECT([[thrown reason] hasSuffix:@"substringFromIndex:]: Index 7 out of bounds; string length 3"]);
}

TEST(joined, "-[NSString stringByAppendingString:]") {
    EACH_FORM(s, @"ab") {
        EXPECT_TEXT([s stringByAppendingString:@"c"], @"abc");
        EXPECT_TEXT([s stringByAppendingString:@"\u20ac"], @"ab\u20ac");
        EXPECT_TEXT([s stringByAppendingString:s], @"abab");
        EXPECT_TEXT(([s stringByAppendingFormat:@"%d", 5]), @"ab5");
        NSString *none = nil;
        EXPECT(CAUGHT([s stringByAppendingString:none]) != nil);
    }
}

static int freed;
static NSUInteger freed_length;

TEST(own_characters, "-[NSString initWithBytesNoCopy:length:encoding:deallocator:]") {
    static char ascii[] = "hello, hello, hello", accents[] = "h\xC3\xA9";
    void (^end)(void *, NSUInteger) = ^(void *bytes, NSUInteger length) {
        (void)bytes;
        freed++;
        freed_length = length;
    };
    freed = 0;
    NSString *s = [[NSString alloc] initWithBytesNoCopy:ascii length:19 encoding:NSUTF8StringEncoding deallocator:end];
    EXPECT_INT(freed, 0);
    EXPECT_TEXT(s, @"hello, hello, hello");
    [s release];
    EXPECT_INT(freed, 1);
    EXPECT_UINT(freed_length, 19);
    s = [[NSString alloc] initWithBytesNoCopy:accents length:3 encoding:NSUTF8StringEncoding deallocator:end];
    EXPECT_TEXT(s, @"h\u00e9");
    EXPECT_INT(freed, 2);
    [s release];
    EXPECT_INT(freed, 2);
    /* What is not a string stays the caller's. */
    s = [[NSString alloc] initWithBytesNoCopy:accents length:2 encoding:NSUTF8StringEncoding deallocator:end];
    EXPECT_PTR(s, nil);
    EXPECT_INT(freed, 2);
}

TEST(padded, "-[NSString stringByPaddingToLength:withString:startingAtIndex:]") {
    EACH_FORM(s, @"abc") {
        EXPECT_TEXT([s stringByPaddingToLength:7 withString:@"xy" startingAtIndex:1], @"abcyxyx");
        EXPECT_TEXT([s stringByPaddingToLength:2 withString:@"xy" startingAtIndex:0], @"ab");
        EXPECT(CAUGHT([s stringByPaddingToLength:7 withString:@"" startingAtIndex:0]) != nil);
    }
}

TEST(trimmed, "-[NSString stringByTrimmingCharactersInSet:]") {
    NSCharacterSet *space = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    EACH_FORM(s, @" \t a b\u00a0\n") EXPECT_TEXT([s stringByTrimmingCharactersInSet:space], @"a b");
    EACH_FORM(s, @"  ") EXPECT_TEXT([s stringByTrimmingCharactersInSet:space], @"");
    NSCharacterSet *face = [NSCharacterSet characterSetWithCharactersInString:@"\U0001F600"];
    EACH_FORM(s, @"\U0001F600x\U0001F600") EXPECT_TEXT([s stringByTrimmingCharactersInSet:face], s);
}
