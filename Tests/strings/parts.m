/* SPDX-License-Identifier: BSD-2-Clause */
/* Strings to arrays and back. */
#include "../Harness/tq.h"
#include "forms.h"

#import <Foundation/Foundation.h>

#define NAME_OF(...) ([[(NSException *)CAUGHT(__VA_ARGS__) name] UTF8String])
#define JOINED(...) ([[(__VA_ARGS__) componentsJoinedByString:@"|"] UTF8String])

TEST(separated, "-[NSString componentsSeparatedByString:]") {
    static const struct { const char *text, *separator, *parts; } rows[] = {
        {"a,b,,c,", ",", "a|b||c|"}, {"", ",", ""}, {"abc", "", "abc"}, {"aXXXb", "XX", "a|Xb"}, {",", ",", "|"},
        {"e\xCC\x81" "e", "e", "e\xCC\x81|"}, {"one, two, three", ", ", "one|two|three"},
    };
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++) {
        tq_note("row %zu", i);
        NSString *text = [NSString stringWithUTF8String:rows[i].text], *separator = [NSString stringWithUTF8String:rows[i].separator];
        EXPECT_CSTR(JOINED([text componentsSeparatedByString:separator]), rows[i].parts);
        CFArrayRef parts = CFStringCreateArrayBySeparatingStrings(NULL, (CFStringRef)text, (CFStringRef)separator);
        /* It looks for the units themselves. */
        EXPECT_CSTR(JOINED((NSArray *)parts), i == 5 ? "|\xCC\x81|" : rows[i].parts);
        CFRelease(parts);
    }
    NSString *none = nil;
    EXPECT_CSTR(NAME_OF([@"a" componentsSeparatedByString:none]), "NSInvalidArgumentException");
}

TEST(separated_by_set, "-[NSString componentsSeparatedByCharactersInSet:]") {
    NSCharacterSet *space = [NSCharacterSet whitespaceCharacterSet];
    EXPECT_CSTR(JOINED([@"a b\tc  d" componentsSeparatedByCharactersInSet:space]), "a|b|c||d");
    EXPECT_UINT([[@"" componentsSeparatedByCharactersInSet:space] count], 1);
    NSCharacterSet *face = [NSCharacterSet characterSetWithCharactersInString:@"\U0001F600"];
    EXPECT_CSTR(JOINED([@"a\U0001F600b" componentsSeparatedByCharactersInSet:face]), "a|b");
}

TEST(path_parts, "-[NSString pathComponents]") {
    static const struct { const char *path, *parts; } rows[] = {
        {"", ""}, {"/", "/"}, {"//", "/|/"}, {"a", "a"}, {"/a", "/|a"}, {"/a/", "/|a|/"}, {"a/b", "a|b"}, {"//a//b//", "/|a|b|/"},
        {"~/x", "~|x"}, {"./a/../b", ".|a|..|b"},
    };
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++)
        EXPECT_CSTR(JOINED([[NSString stringWithUTF8String:rows[i].path] pathComponents]), rows[i].parts);
    static const struct { const char *parts, *path; } joined[] = {
        {"", ""}, {"/|a|b", "/a/b"}, {"a|b/", "a/b"}, {"a|/|b", "a/b"}, {"|a", "a"}, {"a|", "a"}, {"/a/|/b", "/a/b"}, {"/", "/"},
        {"a|..|.", "a/../."},
    };
    for (size_t i = 0; i < sizeof joined / sizeof *joined; i++) {
        NSArray *parts = [[NSString stringWithUTF8String:joined[i].parts] componentsSeparatedByString:@"|"];
        EXPECT_CSTR([[NSString pathWithComponents:parts] UTF8String], joined[i].path);
    }
    EXPECT_CSTR(JOINED([@"/a" stringsByAppendingPaths:(@[@"b", @"/c", @""])]), "/a/b|/a/c|/a");
    EXPECT_CSTR(JOINED([(@[@"a.txt", @"b.TXT", @"c", @"d.m"]) pathsMatchingExtensions:(@[@"txt", @"m"])]), "a.txt|d.m");
}

TEST(found, "CFStringCreateArrayWithFindResults") {
    static const struct { const char *text, *wanted; CFStringCompareFlags flags; const char *found; } rows[] = {
        {"abcabc", "bc", 0, "1+2 4+2 "}, {"aaaa", "aa", 0, "0+2 2+2 "}, {"aaa", "aa", kCFCompareBackwards, "1+2 "},
    };
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++) {
        CFStringRef text = (CFStringRef)[NSString stringWithUTF8String:rows[i].text];
        CFArrayRef found = CFStringCreateArrayWithFindResults(NULL, text, (CFStringRef)[NSString stringWithUTF8String:rows[i].wanted],
                                                              CFRangeMake(0, CFStringGetLength(text)), rows[i].flags);
        NSMutableString *seen = [NSMutableString string];
        for (CFIndex j = 0; j < CFArrayGetCount(found); j++) {
            const CFRange *range = CFArrayGetValueAtIndex(found, j);
            [seen appendFormat:@"%ld+%ld ", (long)range->location, (long)range->length];
        }
        EXPECT_CSTR([seen UTF8String], rows[i].found);
        CFRelease(found);
    }
    EXPECT_PTR(CFStringCreateArrayWithFindResults(NULL, CFSTR("aaaa"), CFSTR("z"), CFRangeMake(0, 4), 0), NULL);
    CFStringRef joined = CFStringCreateByCombiningStrings(NULL, (CFArrayRef)@[@"a", @"b"], CFSTR("-"));
    EXPECT(CFEqual(joined, CFSTR("a-b")));
    CFRelease(joined);
}

extern NSDictionary *_NSDictionaryOfVariableBindings(NSString *names, id first, ...);
TEST(bindings, "NSDictionaryOfVariableBindings") {
    NSDictionary *bound = _NSDictionaryOfVariableBindings(@"first, second", @1, @2, nil);
    EXPECT([bound isEqual:(@{@"first": @1, @"second": @2})]);
}
