/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/designs/text.md. */
#include "../Fixtures/story.h"

static NSString *where(NSScanner *s, BOOL found, id value) { return [NSString stringWithFormat:@"%d %@ at %lu", found, value, (unsigned long)[s scanLocation]]; }
#define EACH(TYPE, METHOD, BOX, ...)                                                                \
    do {                                                                                            \
        const char *texts[] = {__VA_ARGS__};                                                        \
        for (size_t i = 0; i < sizeof texts / sizeof *texts; i++) {                                 \
            NSScanner *s = [NSScanner scannerWithString:[NSString stringWithUTF8String:texts[i]]];  \
            TYPE value = 77;                                                                        \
            BOOL found = [s METHOD:&value];                                                         \
            say(@"%@: %@", [NSString stringWithUTF8String:texts[i]], where(s, found, [NSNumber BOX:value]));                        \
        }                                                                                           \
    } while (0)

TEST(whole_numbers, "-[NSScanner scanInt:]") {
    EACH(int, scanInt, numberWithInt, "12", " -7x", "- 5", "+3", "+-3", "2147483648", "-99999999999", "", "x", "٣٤", "0x1f", "007");
    EACH(long long, scanLongLong, numberWithLongLong, "9223372036854775808", "-9223372036854775809", "-9223372036854775808", "1.5");
    EACH(NSInteger, scanInteger, numberWithInteger, "42 ", "\n\t8");
    EACH(unsigned long long, scanUnsignedLongLong, numberWithUnsignedLongLong, "18446744073709551615", "18446744073709551616", "-1", "+5");
    SAYS("12: 1 12 at 2\n -7x: 1 -7 at 3\n- 5: 1 -5 at 3\n+3: 1 3 at 2\n+-3: 0 77 at 0\n2147483648: 1 2147483647 at 10\n-99999999999: 1 -2147483648 at 12\n: 0 77 at 0\nx: 0 77 at 0\n٣٤: 1 34 at 2\n0x1f: 1 0 at 1\n007: 1 7 at 3\n9223372036854775808: 1 9223372036854775807 at 19\n-9223372036854775809: 1 -9223372036854775808 at 20\n-9223372036854775808: 1 -9223372036854775808 at 20\n1.5: 1 1 at 1\n42 : 1 42 at 2\n 	8: 1 8 at 3\n18446744073709551615: 1 18446744073709551615 at 20\n18446744073709551616: 1 18446744073709551615 at 20\n-1: 0 77 at 0\n+5: 1 5 at 2", told());
}
TEST(hexadecimal, "-[NSScanner scanHexInt:]") {
    EACH(unsigned, scanHexInt, numberWithUnsignedInt, "ff", "0xFF", "0Xg", "0x", "123456789", "-1", " 1f z");
    EACH(unsigned long long, scanHexLongLong, numberWithUnsignedLongLong, "ffffffffffffffffff", "0x1234567890");
    EACH(double, scanHexDouble, numberWithDouble, "0x1.8p3", "0x.8", "0x1p", "0x", "0x10", "ff");
    SAYS("ff: 1 255 at 2\n0xFF: 1 255 at 4\n0Xg: 1 0 at 1\n0x: 1 0 at 1\n123456789: 1 4294967295 at 9\n-1: 0 77 at 0\n 1f z: 1 31 at 3\nffffffffffffffffff: 1 18446744073709551615 at 18\nPTR: 1 78187493520 at 12\n0x1.8p3: 1 12 at 7\n0x.8: 0 77 at 0\n0x1p: 1 1 at 3\n0x: 0 77 at 0\n0x10: 1 16 at 4\nff: 0 77 at 0", told());
}
TEST(reals, "-[NSScanner scanDouble:]") {
    EACH(double, scanDouble, numberWithDouble, "1.5", ".5", "5.", "-2.25e2", "1e", "1e+", "1e-x", "1e400", "1e-400", ".", "-.", "- 1", "inf", "nan", "٣.٤", "1,5", "+7");
    EACH(float, scanFloat, numberWithFloat, "0.5", "1e39");
    NSScanner *s = [NSScanner scannerWithString:@"1,5 1.234,5"];
    [s setLocale:[NSLocale localeWithLocaleIdentifier:@"de_DE"]];
    for (int i = 0; i < 2; i++) {
        double value = 77;
        BOOL found = [s scanDouble:&value];
        say(@"de %@", where(s, found, [NSNumber numberWithDouble:value]));
    }
    SAYS("1.5: 1 1.5 at 3\n.5: 1 0.5 at 2\n5.: 1 5 at 2\n-2.25e2: 1 -225 at 7\n1e: 1 1 at 1\n1e+: 1 1 at 1\n1e-x: 1 1 at 1\n1e400: 1 inf at 5\n1e-400: 1 0 at 6\n.: 0 77 at 0\n-.: 0 77 at 0\n- 1: 0 77 at 0\ninf: 0 77 at 0\nnan: 0 77 at 0\n٣.٤: 1 3.4 at 3\n1,5: 1 1 at 1\n+7: 1 7 at 2\n0.5: 1 0.5 at 3\n1e39: 1 inf at 4\nde 1 1.5 at 3\nde 1 1 at 5", told());
}
TEST(strings, "-[NSScanner scanString:intoString:]") {
    NSScanner *s = [NSScanner scannerWithString:@"Name:  STRASSE und e\u0301x"];
    NSString *got = nil;
#define NEXT(...) do { got = nil; BOOL found = __VA_ARGS__; say(@"%@", where(s, found, got)); } while (0)
    NEXT([s scanString:@"name" intoString:&got]);
    NEXT([s scanString:@"x" intoString:&got]);
    NEXT([s scanString:@"" intoString:&got]);
    NEXT([s scanUpToString:@"strasse" intoString:&got]);
    NEXT([s scanUpToString:@"strasse" intoString:&got]);
    [s setCaseSensitive:YES];
    NEXT([s scanString:@"strasse" intoString:&got]);
    [s setCaseSensitive:NO];
    NEXT([s scanString:@"straße" intoString:&got]);
    NEXT([s scanUpToString:@"\u00e9" intoString:&got]);
    NEXT([s scanString:@"\u00e9" intoString:&got]);
    NEXT([s scanUpToString:@"absent" intoString:&got]);
    say(@"end %d", [s isAtEnd]);
    SAYS("1 Name at 4\n0 (null) at 4\n0 (null) at 4\n1 :   at 7\n0 (null) at 7\n0 (null) at 7\n1 STRASSE at 14\n1 und  at 19\n1 é at 21\n1 x at 22\nend 1", told());
}
TEST(sets, "-[NSScanner scanCharactersFromSet:intoString:]") {
    NSScanner *s = [NSScanner scannerWithString:@"  abc 12\U0001F600\U0001F601 z "];
    NSCharacterSet *letters = [NSCharacterSet letterCharacterSet], *digits = [NSCharacterSet decimalDigitCharacterSet];
    NSString *got = nil;
    NEXT([s scanCharactersFromSet:digits intoString:&got]);
    NEXT([s scanCharactersFromSet:letters intoString:&got]);
    NEXT([s scanUpToCharactersFromSet:letters intoString:&got]);
    [s setScanLocation:6];
    NEXT([s scanCharactersFromSet:digits intoString:NULL]);
    NEXT([s scanCharactersFromSet:[NSCharacterSet characterSetWithCharactersInString:@"\U0001F600"] intoString:&got]);
    NEXT([s scanUpToCharactersFromSet:digits intoString:&got]);
    say(@"end %d", [s isAtEnd]);
    [s setCharactersToBeSkipped:nil];
    [s setScanLocation:0];
    NEXT([s scanCharactersFromSet:letters intoString:&got]);
    NSScanner *copy = [[s copy] autorelease];
    say(@"%@ %lu %d", [copy charactersToBeSkipped], (unsigned long)[copy scanLocation], [copy caseSensitive]);
    SAYS("0 (null) at 0\n1 abc at 5\n1 12😀😁  at 13\n1 (null) at 8\n1 😀 at 10\n1 😁 z  at 15\nend 1\n0 (null) at 0\n(null) 0 0", told());
    EXPECT_CSTR([[(NSException *)CAUGHT([s setScanLocation:100]) name] UTF8String], "NSRangeException");
}
