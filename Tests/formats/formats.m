/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/format-strings.md */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>
#include <float.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

#pragma clang diagnostic ignored "-Wformat"
#pragma clang diagnostic ignored "-Wformat-extra-args"
#pragma clang diagnostic ignored "-Wformat-invalid-specifier"
#pragma clang diagnostic ignored "-Wformat-security"

static bool written(const char *expected, int line, NSString *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    NSString *made = [[[NSString alloc] initWithFormat:format arguments:arguments] autorelease];
    va_end(arguments);
    return tq_cstring([made UTF8String], expected, [format UTF8String], __FILE__, line);
}
#define EXPECT_FORMAT(expected, ...) written((expected), __LINE__, __VA_ARGS__)

TEST(whole_numbers, "+[NSString stringWithFormat:]") {
    EXPECT_FORMAT("5 -5 +5  5", @"%d %i %+d % d", 5, -5, 5, 5);
    EXPECT_FORMAT("   42|42   |00042", @"%5d|%-5d|%05d", 42, 42, 42);
    EXPECT_FORMAT("ff FF 0xff 077 77", @"%x %X %#x %#o %o", 255, 255, 255, 63, 63);
    EXPECT_FORMAT("-1 255 -1 65535", @"%hhd %hhu %hd %hu", 255, 255, 65535, 65535);
    EXPECT_FORMAT("-9223372036854775808 18446744073709551615", @"%lld %llu", INT64_MIN, UINT64_MAX);
    EXPECT_FORMAT("1 2 3 4", @"%ld %zd %td %jd", 1L, (size_t)2, (ptrdiff_t)3, (intmax_t)4);
    EXPECT_FORMAT("5000000000 705032704", @"%qd %D", 5000000000LL, 5000000000L);
    EXPECT_FORMAT("  007|  -07", @"%5.3d|%5.2d", 7, -7);
    EXPECT_FORMAT("|0", @"%.0d|%d", 0, 0);
    EXPECT_FORMAT("   7|7   |07", @"%*d|%-*d|%.*d", 4, 7, 4, 7, 2, 7);
    EXPECT_FORMAT("7   |7", @"%*d|%.*d", -4, 7, -1, 7);
}

TEST(real_numbers, "+[NSString stringWithFormat:]") {
    static const double values[] = {0, -0.0, 1, 0.1, 0.5, 1.5, 2.5, 0.125, 1e-5, 123456789, 1e15, 1e16, 1e100, DBL_MAX, DBL_MIN,
                                    5e-324, 3.14159265358979, INFINITY, -INFINITY, NAN};
    static NSString *const formats[] = {@"%f", @"%.0f", @"%.1f", @"%e", @"%.3E", @"%g", @"%.17g", @"%#g", @"%a", @"%+.2f", @"%12.3f",
                                        @"%-12.3f|", @"%012.3f", @"% g"};
    for (size_t f = 0; f < sizeof formats / sizeof *formats; f++)
        for (size_t v = 0; v < sizeof values / sizeof *values; v++) {
            char expected[512], format[32];
            snprintf(format, sizeof format, "%s", [formats[f] UTF8String]);
            snprintf(expected, sizeof expected, format, values[v]);
            NSString *made = [NSString stringWithFormat:formats[f], values[v]];
            tq_note("%s of %g", format, values[v]);
            EXPECT_CSTR([made UTF8String], expected);
        }
    EXPECT_FORMAT("1.50 2.5", @"%.2Lf %g", 1.5L, 2.5);
    EXPECT_UINT(([[NSString stringWithFormat:@"%.600f", 1.0] length]), 602);
}

TEST(texts, "+[NSString stringWithFormat:]") {
    EXPECT_FORMAT("abc   abc|abc  |ab", @"%s %5s|%-5s|%.2s", "abc", "abc", "abc", "abc");
    EXPECT_FORMAT("(null) (null)", @"%s %@", NULL, nil);
    /* The bytes are in the system's encoding. */
    EXPECT_FORMAT("\xE2\x88\x9A\xC2\xA9", @"%s", "\xC3\xA9");
    const unichar units[] = {'x', 0x20AC, 0};
    EXPECT_FORMAT("x\xE2\x82\xAC ab", @"%S %ls", units, "ab");
    EXPECT_FORMAT("A \xC3\xA9", @"%c %c", 'A', 0xE9);
    EXPECT_FORMAT("\xE2\x82\xAC", @"%C", 0x20AC);
    EXPECT_FORMAT("||  |A", @"%c|%-3c|%3c|%lc", 0, 0, 0, 'A');
    EXPECT_FORMAT("0x10 0x0", @"%p %p", (void *)16, NULL);
    EXPECT_FORMAT("100%", @"%d%%", 100);
    EXPECT_FORMAT("\xE2\x82\xAC" "5", @"\u20ac%d", 5);
}

TEST(objects, "+[NSString stringWithFormat:]") {
    EXPECT_FORMAT("abc 5 <null>", @"%@ %@ %@", @"abc", @5, [NSNull null]);
    EXPECT_FORMAT("abc abc", @"%10@ %.1@", @"abc", @"abc");
}

TEST(positions, "+[NSString stringWithFormat:]") {
    EXPECT_FORMAT("b a", @"%2$@ %1$@", @"a", @"b");
    EXPECT_FORMAT("a a b", @"%@ %1$@ %@", @"a", @"b");
    EXPECT_FORMAT("2.5 x 7", @"%3$g %2$s %1$d", 7, "x", 2.5);
    EXPECT_FORMAT("   7", @"%1$*2$d", 7, 4);
    EXPECT_FORMAT("1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20",
                  @"%d %g %d %g %d %g %d %g %d %g %d %g %d %g %d %g %d %g %d %g", 1, 2.0, 3, 4.0, 5, 6.0, 7, 8.0, 9, 10.0, 11, 12.0,
                  13, 14.0, 15, 16.0, 17, 18.0, 19, 20.0);
    EXPECT_FORMAT("20 19 18 17 16 15 14 13 12 11 10 9 8 7 6 5 4 3 2 1",
                  @"%20$g %19$d %18$g %17$d %16$g %15$d %14$g %13$d %12$g %11$d %10$g %9$d %8$g %7$d %6$g %5$d %4$g %3$d %2$g %1$d",
                  1, 2.0, 3, 4.0, 5, 6.0, 7, 8.0, 9, 10.0, 11, 12.0, 13, 14.0, 15, 16.0, 17, 18.0, 19, 20.0);
}

TEST(not_conversions, "+[NSString stringWithFormat:]") {
    EXPECT_FORMAT("y5", @"%y%d", 5);
    EXPECT_FORMAT("a", @"a%");
    EXPECT_FORMAT("", @"");
    int untouched = 77;
    EXPECT_FORMAT("ab6", @"a%nb%d", &untouched, 6);
    EXPECT_INT(untouched, 77);
    NSString *none = nil;
    EXPECT(CAUGHT([NSString stringWithFormat:none]) != nil);
}

@interface TqtRaises : NSObject
@end
@implementation TqtRaises
- (NSString *)description { [NSException raise:@"TqtDescription" format:@"%d of %@", 5, @"x"]; return nil; }
@end

@interface TqtLocalised : NSObject
@end
@implementation TqtLocalised
- (NSString *)description { return @"plain"; }
- (NSString *)descriptionWithLocale:(id)locale { return locale ? @"localised" : @"none"; }
@end

TEST(raising, "+[NSException raise:format:]") {
    NSException *thrown = CAUGHT([NSString stringWithFormat:@"%@", [[TqtRaises new] autorelease]]);
    EXPECT_CSTR([[thrown name] UTF8String], "TqtDescription");
    EXPECT_CSTR([[thrown reason] UTF8String], "5 of x");
    id object = [[TqtLocalised new] autorelease];
    EXPECT_FORMAT("none", @"%@", object);
    NSString *made = [(NSString *)CFStringCreateWithFormat(NULL, NULL, CFSTR("%@"), object) autorelease];
    EXPECT_CSTR([made UTF8String], "plain");
}

TEST(descriptions, "-[NSObject description]") {
    NSObject *object = [[NSObject new] autorelease];
    char expected[64];
    snprintf(expected, sizeof expected, "<NSObject: %p>", (void *)object);
    EXPECT_CSTR([[object description] UTF8String], expected);
    EXPECT_CSTR([[object debugDescription] UTF8String], expected);
    EXPECT_CSTR([[NSObject description] UTF8String], "NSObject");
    EXPECT_CSTR([[[NSNull null] description] UTF8String], "<null>");
    EXPECT_PTR([@"abc" description], @"abc");
    static const struct { double value; const char *text; } reals[] = {
        {1.1, "1.1"}, {1, "1"}, {1e20, "1e+20"}, {1.0 / 3, "0.3333333333333333"}, {-0.0, "-0"}, {0.1 + 0.2, "0.3"}, {NAN, "nan"},
        {-INFINITY, "-inf"}, {123456789.123456789, "123456789.1234568"}};
    for (size_t i = 0; i < sizeof reals / sizeof *reals; i++)
        EXPECT_CSTR([[[NSNumber numberWithDouble:reals[i].value] description] UTF8String], reals[i].text);
    EXPECT_CSTR([[[NSNumber numberWithFloat:1.0f / 3] stringValue] UTF8String], "0.3333333");
    EXPECT_CSTR([[[NSNumber numberWithFloat:16777217.0f] stringValue] UTF8String], "1.677722e+07");
    EXPECT_CSTR([[@YES stringValue] UTF8String], "1");
    EXPECT_CSTR([[@-5 descriptionWithLocale:nil] UTF8String], "-5");
    EXPECT_CSTR([[@ULLONG_MAX description] UTF8String], "18446744073709551615");
    EXPECT_CSTR([[[NSValue valueWithRange:NSMakeRange(1, 2)] description] UTF8String], "NSRange: {1, 2}");
    EXPECT_CSTR([[[NSValue valueWithRect:NSMakeRect(1, 2, 3, 4.5)] description] UTF8String], "NSRect: {{1, 2}, {3, 4.5}}");
    int five = 5;
    EXPECT_CSTR([[[NSValue valueWithBytes:&five objCType:"i"] description] UTF8String], "{length = 4, bytes = 0x05000000}");
    EXPECT_CSTR([[[NSException exceptionWithName:@"N" reason:@"R" userInfo:nil] description] UTF8String], "R");
    EXPECT_CSTR([[[NSException exceptionWithName:@"N" reason:nil userInfo:nil] description] UTF8String], "N");
}

static const char *after(CFTypeRef object, const char *mark) {
    const char *text = [[(NSString *)CFCopyDescription(object) autorelease] UTF8String];
    const char *found = text ? strstr(text, mark) : NULL;
    return found ? found : text;
}

TEST(core_descriptions, "CFCopyDescription") {
    EXPECT_CSTR(after(CFSTR("a"), "{"), "{contents = \"a\"}");
    EXPECT_CSTR(after(kCFBooleanTrue, "{"), "{value = true}");
    EXPECT_CSTR(after((CFTypeRef)[NSNumber numberWithInt:-5], "{"), "{value = -5, type = kCFNumberSInt32Type}");
    EXPECT_CSTR(after((CFTypeRef)[NSNumber numberWithDouble:1.5], "{"), "{value = +1.50000000000000000000, type = kCFNumberFloat64Type}");
    EXPECT(strstr(after(kCFNull, "x"), "[0x") != NULL);
    EXPECT_CSTR([[(NSString *)CFCopyTypeIDDescription(CFStringGetTypeID()) autorelease] UTF8String], "CFString");
    EXPECT_CSTR([[(NSString *)CFCopyTypeIDDescription(CFDataGetTypeID()) autorelease] UTF8String], "CFData");
    EXPECT_CSTR([[(NSString *)CFCopyTypeIDDescription(CFNullGetTypeID()) autorelease] UTF8String], "CFNull");
}

CHILD(log_to) {
    if (argc < 1 || !freopen(argv[0], "w", stderr))
        return 2;
    NSLog(@"%@ \u00e9 %d", @"one", 2);
    NSLog(@"two\n");
    NSLog(@"");
    NSLog(@"three");
    return 0;
}

TEST(logged, "NSLog") {
    char path[1024];
    snprintf(path, sizeof path, "%s/log", tq_scratch());
    tq_process process = tq_child("log_to", path, NULL);
    EXPECT_INT(tq_finish(&process), 0);
    FILE *file = fopen(path, "r");
    REQUIRE(file);
    static const char *const expected[] = {"one \xC3\xA9 2\n", "two\n", "three\n"};
    char line[512];
    int count = 0;
    while (fgets(line, sizeof line, file)) {
        /* 2026-01-31 12:00:00.000 name[pid:thread] text */
        const char *text = strstr(line, "] ");
        REQUIRE(count < 3 && text);
        EXPECT_CSTR(text + 2, expected[count++]);
        EXPECT(line[4] == '-' && line[10] == ' ' && line[13] == ':' && line[19] == '.' && line[23] == ' ');
        EXPECT(strstr(line, " formats[") != NULL);
    }
    EXPECT_INT(count, 3);
    fclose(file);
}
