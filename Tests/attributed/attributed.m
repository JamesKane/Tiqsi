/* SPDX-License-Identifier: BSD-2-Clause */
/* NSAttributedString and CFAttributedString. The attributes of a test are names whose value is 1. */
#include "../Harness/tq.h"

#include <CoreFoundation/CoreFoundation.h>
#import <Foundation/Foundation.h>
#include <string.h>

#define NAME_OF(...) ([[(NSException *)CAUGHT(__VA_ARGS__) name] UTF8String])

/* "0-4 a, 4-5 a+b": each run as it is answered. */
static const char *runs_of(NSAttributedString *text) {
    NSMutableString *result = [NSMutableString string];
    NSRange run;
    for (NSUInteger i = 0; i < [text length]; i = NSMaxRange(run)) {
        NSDictionary *attributes = [text attributesAtIndex:i effectiveRange:&run];
        NSArray *names = [[attributes allKeys] sortedArrayUsingSelector:@selector(compare:)];
        [result appendFormat:@"%s%lu-%lu %@", i ? ", " : "", (unsigned long)run.location, (unsigned long)NSMaxRange(run),
                             [names componentsJoinedByString:@"+"]];
    }
    return [result UTF8String];
}

static NSMutableAttributedString *make(NSString *string, NSString *name) {
    return [[[NSMutableAttributedString alloc] initWithString:string attributes:name ? @{name: @1} : nil] autorelease];
}

/* A subclass that notes which primitives are called. */
@interface TqtText : NSMutableAttributedString {
    NSMutableAttributedString *_held;
@public
    NSMutableString *_calls;
}
@end
@implementation TqtText
- (instancetype)init {
    self = [super init];
    _held = [[NSMutableAttributedString alloc] init];
    _calls = [[NSMutableString alloc] init];
    return self;
}
- (void)dealloc {
    [_held release];
    [_calls release];
    [super dealloc];
}
- (NSString *)string { return [_held string]; }
- (NSDictionary *)attributesAtIndex:(NSUInteger)index effectiveRange:(NSRangePointer)range {
    return [_held attributesAtIndex:index effectiveRange:range];
}
- (void)replaceCharactersInRange:(NSRange)range withString:(NSString *)string {
    [_calls appendFormat:@"r%lu+%lu%@ ", (unsigned long)range.location, (unsigned long)range.length, string];
    [_held replaceCharactersInRange:range withString:string];
}
- (void)setAttributes:(NSDictionary<NSAttributedStringKey, id> *)attributes range:(NSRange)range {
    [_calls appendFormat:@"s%lu+%lu#%lu ", (unsigned long)range.location, (unsigned long)range.length, (unsigned long)[attributes count]];
    [_held setAttributes:attributes range:range];
}
@end

TEST(making, "-[NSAttributedString initWithString:attributes:]") {
    NSAttributedString *text = [[[NSAttributedString alloc] initWithString:@"ab" attributes:@{@"k": @"v"}] autorelease];
    EXPECT_CSTR([[text string] UTF8String], "ab");
    EXPECT_UINT([text length], 2);
    NSRange range;
    EXPECT([[text attributesAtIndex:1 effectiveRange:&range] isEqual:@{@"k": @"v"}]);
    EXPECT_UINT(range.location, 0);
    EXPECT_UINT(range.length, 2);
    EXPECT([[text attribute:@"k" atIndex:0 effectiveRange:NULL] isEqual:@"v"]);
    EXPECT_PTR([text attribute:@"z" atIndex:0 effectiveRange:NULL], NULL);
    EXPECT_CSTR([[text description] UTF8String], "ab{\n    k = v;\n}");
    EXPECT_UINT([text hash], [@"ab" hash]);
    EXPECT_PTR([[text copy] autorelease], text);
    EXPECT([[[text mutableCopy] autorelease] isEqual:text]);
    EXPECT([[[[NSAttributedString alloc] initWithAttributedString:text] autorelease] isEqual:text]);
    NSAttributedString *plain = [[[NSAttributedString alloc] initWithString:@"ab"] autorelease];
    EXPECT(![plain isEqual:text]);
    EXPECT([plain isEqual:[[[NSAttributedString alloc] initWithString:@"ab" attributes:@{}] autorelease]]);
    EXPECT_UINT([[plain attributesAtIndex:0 effectiveRange:NULL] count], 0);
    NSString *none = nil;
    EXPECT_CSTR(NAME_OF([[NSAttributedString alloc] initWithString:none]), "NSInvalidArgumentException");
    EXPECT_CSTR(NAME_OF([text attributedSubstringFromRange:NSMakeRange(1, 2)]), "NSRangeException");
    EXPECT_CSTR(NAME_OF([text attributesAtIndex:3 effectiveRange:NULL]), "NSRangeException");
}

TEST(attributes, "-[NSMutableAttributedString addAttribute:value:range:]") {
    NSMutableAttributedString *text = make(@"hello world", @"a");
    [text addAttribute:@"b" value:@1 range:NSMakeRange(2, 3)];
    EXPECT_CSTR(runs_of(text), "0-2 a, 2-5 a+b, 5-11 a");
    [text addAttribute:@"b" value:@1 range:NSMakeRange(5, 2)];
    EXPECT_CSTR(runs_of(text), "0-2 a, 2-5 a+b, 5-7 a+b, 7-11 a");
    [text removeAttribute:@"b" range:NSMakeRange(0, 11)];
    EXPECT_CSTR(runs_of(text), "0-2 a, 2-5 a, 5-7 a, 7-11 a");
    [text addAttributes:@{@"a": @1} range:NSMakeRange(0, 11)];
    EXPECT_CSTR(runs_of(text), "0-2 a, 2-5 a, 5-7 a, 7-11 a");
    [text setAttributes:@{@"z": @1} range:NSMakeRange(1, 9)];
    EXPECT_CSTR(runs_of(text), "0-1 a, 1-10 z, 10-11 a");
    NSDictionary *none = nil;
    [text setAttributes:none range:NSMakeRange(0, 11)];
    EXPECT_CSTR(runs_of(text), "0-11 ");
    text = make(@"abcdef", @"p");
    [text addAttribute:@"p" value:@1.0 range:NSMakeRange(1, 2)];
    EXPECT_CSTR(runs_of(text), "0-6 p");
    [text removeAttribute:@"zz" range:NSMakeRange(1, 2)];
    EXPECT_CSTR(runs_of(text), "0-1 p, 1-3 p, 3-6 p");
    id nothing = nil;
    EXPECT_CSTR(NAME_OF([text addAttribute:@"a" value:nothing range:NSMakeRange(0, 1)]), "NSInvalidArgumentException");
    EXPECT_CSTR(NAME_OF([text addAttribute:@"a" value:@1 range:NSMakeRange(5, 3)]), "NSRangeException");
    EXPECT_CSTR(NAME_OF([text attributesAtIndex:6 effectiveRange:NULL]), "NSRangeException");
    EXPECT_PTR(CAUGHT([text addAttribute:@"a" value:@1 range:NSMakeRange(6, 0)]), NULL);
}

TEST(changing, "-[NSMutableAttributedString replaceCharactersInRange:withString:]") {
    static const struct { NSUInteger location, length; const char *with, *text, *runs; } rows[] = {
        {2, 0, "XX", "heXXllo world", "0-4 a, 4-7 a+b, 7-13 a"},
        {5, 0, "YY", "helloYY world", "0-2 a, 2-7 a+b, 7-13 a"},
        {0, 0, "ZZ", "ZZhello world", "0-4 a, 4-7 a+b, 7-13 a"},
        {11, 0, "!", "hello world!", "0-2 a, 2-5 a+b, 5-12 a"},
        {1, 2, "qqq", "hqqqlo world", "0-4 a, 4-6 a+b, 6-12 a"},
        {2, 3, "q", "heq world", "0-2 a, 2-3 a+b, 3-9 a"},
        {1, 6, "", "horld", "0-5 a"},
        {2, 3, "", "he world", "0-8 a"},
        {0, 3, "", "lo world", "0-2 a+b, 2-8 a"},
        {4, 7, "", "hell", "0-2 a, 2-4 a+b"},
        {0, 11, "new", "new", "0-3 a"},
        {0, 11, "", "", ""},
    };
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++) {
        tq_note("row %zu", i);
        NSMutableAttributedString *text = make(@"hello world", @"a");
        [text addAttribute:@"b" value:@1 range:NSMakeRange(2, 3)];
        [text replaceCharactersInRange:NSMakeRange(rows[i].location, rows[i].length)
                            withString:[NSString stringWithUTF8String:rows[i].with]];
        EXPECT_CSTR([[text string] UTF8String], rows[i].text);
        EXPECT_CSTR(runs_of(text), rows[i].runs);
    }
    NSMutableAttributedString *text = make(@"", @"a");
    [text replaceCharactersInRange:NSMakeRange(0, 0) withString:@"new"];
    EXPECT_CSTR(runs_of(text), "0-3 ");
    NSString *none = nil;
    EXPECT_CSTR(NAME_OF([text replaceCharactersInRange:NSMakeRange(0, 1) withString:none]), "NSInvalidArgumentException");
    EXPECT_CSTR(NAME_OF([text deleteCharactersInRange:NSMakeRange(2, 2)]), "NSRangeException");
}

TEST(joining, "-[NSMutableAttributedString appendAttributedString:]") {
    NSMutableAttributedString *text = make(@"abc", @"p");
    [text appendAttributedString:make(@"de", @"p")];
    EXPECT_CSTR(runs_of(text), "0-3 p, 3-5 p");
    [text insertAttributedString:make(@"Y", @"q") atIndex:1];
    EXPECT_CSTR(runs_of(text), "0-1 p, 1-2 q, 2-4 p, 4-6 p");
    [text replaceCharactersInRange:NSMakeRange(1, 1) withAttributedString:make(@"", @"q")];
    EXPECT_CSTR(runs_of(text), "0-3 p, 3-5 p");
    EXPECT_CSTR([[[text attributedSubstringFromRange:NSMakeRange(2, 2)] string] UTF8String], "cd");
    [text setAttributedString:make(@"zz", @"r")];
    EXPECT_CSTR(runs_of(text), "0-2 r");
}

TEST(live, "-[NSMutableAttributedString mutableString]") {
    NSMutableAttributedString *text = make(@"abcd", nil);
    [text addAttribute:@"p" value:@1 range:NSMakeRange(1, 1)];
    NSMutableString *string = [text mutableString];
    [string appendString:@"ZZ"];
    [string replaceOccurrencesOfString:@"b" withString:@"--" options:0 range:NSMakeRange(0, [string length])];
    EXPECT_CSTR([[text string] UTF8String], "a--cdZZ");
    EXPECT_CSTR([string UTF8String], "a--cdZZ");
    EXPECT_CSTR(runs_of(text), "0-1 , 1-3 p, 3-7 ");
}

TEST(longest, "-[NSAttributedString attribute:atIndex:longestEffectiveRange:inRange:]") {
    NSMutableAttributedString *text = make(@"abcdef", nil);
    [text addAttribute:@"p" value:@1 range:NSMakeRange(0, 2)];
    [text addAttribute:@"p" value:@1 range:NSMakeRange(2, 2)];
    [text addAttribute:@"q" value:@1 range:NSMakeRange(1, 1)];
    NSRange range;
    EXPECT([[text attribute:@"p" atIndex:2 longestEffectiveRange:&range inRange:NSMakeRange(0, 6)] isEqual:@1]);
    EXPECT_UINT(range.location, 0);
    EXPECT_UINT(range.length, 4);
    [text attribute:@"p" atIndex:2 longestEffectiveRange:&range inRange:NSMakeRange(1, 2)];
    EXPECT_UINT(range.location, 1);
    EXPECT_UINT(range.length, 2);
    EXPECT_PTR([text attribute:@"p" atIndex:5 longestEffectiveRange:&range inRange:NSMakeRange(0, 6)], NULL);
    EXPECT_UINT(range.location, 4);
    [text attributesAtIndex:1 longestEffectiveRange:&range inRange:NSMakeRange(0, 6)];
    EXPECT_UINT(range.location, 1);
    EXPECT_UINT(range.length, 1);

    static const struct { NSAttributedStringEnumerationOptions options; const char *seen; } rows[] = {
        {0, "1:0+4 0:4+2 "}, {NSAttributedStringEnumerationReverse, "0:4+2 1:0+4 "},
        {NSAttributedStringEnumerationLongestEffectiveRangeNotRequired, "1:0+1 1:1+1 1:2+2 0:4+2 "},
    };
    for (size_t i = 0; i < 3; i++) {
        tq_note("row %zu", i);
        NSMutableString *seen = [NSMutableString string];
        [text enumerateAttribute:@"p" inRange:NSMakeRange(0, 6) options:rows[i].options usingBlock:^(id value, NSRange run, BOOL *stop) {
            (void)stop;
            [seen appendFormat:@"%d:%lu+%lu ", value != nil, (unsigned long)run.location, (unsigned long)run.length];
        }];
        EXPECT_CSTR([seen UTF8String], rows[i].seen);
    }
    NSMutableString *seen = [NSMutableString string];
    [text enumerateAttributesInRange:NSMakeRange(1, 5) options:0 usingBlock:^(NSDictionary *attributes, NSRange run, BOOL *stop) {
        [seen appendFormat:@"%lu:%lu+%lu ", (unsigned long)[attributes count], (unsigned long)run.location, (unsigned long)run.length];
        *stop = run.location == 2;
    }];
    EXPECT_CSTR([seen UTF8String], "2:1+1 1:2+2 ");
}

TEST(primitives, "-[NSMutableAttributedString setAttributes:range:]") {
    TqtText *text = [[[TqtText alloc] init] autorelease];
#define CALLS(EXPECTED, ...)                                                                        \
    do {                                                                                            \
        [text->_calls setString:@""];                                                               \
        __VA_ARGS__;                                                                                \
        EXPECT_CSTR([text->_calls UTF8String], EXPECTED);                                           \
    } while (0)
    CALLS("r0+0abcd s0+4#1 ", [text appendAttributedString:make(@"abcd", @"p")]);
    CALLS("s1+2#2 ", [text addAttribute:@"q" value:@1 range:NSMakeRange(1, 2)]);
    CALLS("s0+1#1 s1+2#1 s3+1#1 ", [text removeAttribute:@"q" range:NSMakeRange(0, 4)]);
    CALLS("r0+4zz s0+2#1 ", [text setAttributedString:make(@"zz", @"r")]);
    CALLS("r0+1 ", [text deleteCharactersInRange:NSMakeRange(0, 1)]);
    CALLS("r1+0k ", [[text mutableString] appendString:@"k"]);
    EXPECT_CSTR(runs_of(text), "0-2 r");
    EXPECT([[[text copy] autorelease] isEqual:text]);
    EXPECT_UINT([text length], 2);
}

/* Against one name for each character. */
TEST(random, "-[NSMutableAttributedString replaceCharactersInRange:withString:]") {
    enum { ROOM = 200 };
    char plain[ROOM + 1] = "";
    size_t count = 0;
    unsigned random = 11;
    NSMutableAttributedString *text = [[[NSMutableAttributedString alloc] init] autorelease];
    NSString *names[] = {@"x", @"y", @"z"};
#define PICK(N) (random = random * 1103515245u + 12345u, (random >> 16) % (N))
    for (int step = 0; step < 1000; step++) {
        size_t at = PICK(count + 1), length = PICK(MIN(count - at, 12) + 1);
        if (PICK(2)) {
            unsigned name = PICK(3);
            [text setAttributes:@{@"n": names[name]} range:NSMakeRange(at, length)];
            memset(plain + at, "xyz"[name], length);
        } else {
            size_t added = count < ROOM - 10 ? PICK(8) : 0;
            char fill = !count ? '-' : length ? plain[at] : at ? plain[at - 1] : plain[0];
            [text replaceCharactersInRange:NSMakeRange(at, length) withString:[@"abcdefgh" substringToIndex:added]];
            memmove(plain + at + added, plain + at + length, count - at - length);
            memset(plain + at, fill, added);
            count += added - length;
        }
        if (!EXPECT_UINT([text length], count))
            return;
        NSRange run;
        for (size_t i = 0; i < count; i = NSMaxRange(run)) {
            NSString *name = [text attribute:@"n" atIndex:i effectiveRange:&run];
            for (size_t j = run.location; j < NSMaxRange(run); j++)
                if (!EXPECT(plain[j] == (name ? [name characterAtIndex:0] : '-')))
                    return;
        }
    }
}

TEST(cf, "CFAttributedStringCreate") {
    CFDictionaryRef attributes = (CFDictionaryRef)@{@"a": @1};
    CFAttributedStringRef text = CFAttributedStringCreate(NULL, CFSTR("hello"), attributes);
    EXPECT_UINT(CFGetTypeID(text), CFAttributedStringGetTypeID());
    EXPECT_INT(CFAttributedStringGetLength(text), 5);
    EXPECT(CFEqual(CFAttributedStringGetString(text), CFSTR("hello")));
    CFMutableAttributedStringRef changed = CFAttributedStringCreateMutableCopy(NULL, 0, text);
    CFAttributedStringSetAttribute(changed, CFRangeMake(1, 2), CFSTR("b"), @2);
    CFRange range;
    EXPECT(CFEqual(CFAttributedStringGetAttribute(changed, 1, CFSTR("b"), &range), @2));
    EXPECT_INT(range.location, 1);
    EXPECT_INT(range.length, 2);
    EXPECT(CFEqual(CFAttributedStringGetAttributeAndLongestEffectiveRange(changed, 2, CFSTR("a"), CFRangeMake(0, 5), &range), @1));
    EXPECT_INT(range.length, 5);
    CFAttributedStringSetAttributes(changed, CFRangeMake(0, 5), (CFDictionaryRef)@{@"c": @3}, false);
    EXPECT_INT(CFDictionaryGetCount(CFAttributedStringGetAttributes(changed, 1, NULL)), 3);
    CFAttributedStringSetAttributes(changed, CFRangeMake(0, 5), (CFDictionaryRef)@{@"c": @3}, true);
    EXPECT_INT(CFDictionaryGetCount(CFAttributedStringGetAttributes(changed, 1, NULL)), 1);
    CFAttributedStringRemoveAttribute(changed, CFRangeMake(0, 5), CFSTR("c"));
    CFAttributedStringReplaceString(changed, CFRangeMake(0, 1), CFSTR("J"));
    CFAttributedStringReplaceAttributedString(changed, CFRangeMake(5, 0), text);
    EXPECT(CFEqual(CFAttributedStringGetString(changed), CFSTR("Jellohello")));
    CFAttributedStringRef part = CFAttributedStringCreateWithSubstring(NULL, changed, CFRangeMake(5, 5));
    EXPECT(CFEqual(part, text));
    CFRelease(part);
    CFRelease(changed);
    CFRelease(text);
}
