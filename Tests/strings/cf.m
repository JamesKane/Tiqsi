/* SPDX-License-Identifier: BSD-2-Clause */
/* The functions of CFString, on our strings and on a program's own class. */
#import "forms.h"

#include <stdlib.h>
#include <string.h>

/* Releases what a function made. */
#define MADE(...) ([(NSString *)(__VA_ARGS__) autorelease])
#define CF(s) ((CFStringRef)(s))

#define EXPECT_CFRANGE(a, l, n)                                                                     \
    do {                                                                                            \
        CFRange tq_range = (a);                                                                     \
        EXPECT_INT(tq_range.location, (l));                                                         \
        EXPECT_INT(tq_range.length, (n));                                                           \
    } while (0)

TEST(cf_made, "CFStringCreateWithBytes") {
    const UInt8 utf8[] = {'h', 0xC3, 0xA9};
    EXPECT_TEXT(MADE(CFStringCreateWithBytes(NULL, utf8, 3, kCFStringEncodingUTF8, false)), @"h\u00e9");
    EXPECT(!CFStringCreateWithBytes(NULL, utf8, 2, kCFStringEncodingUTF8, false));
    EXPECT_TEXT(MADE(CFStringCreateWithCString(NULL, "abc", kCFStringEncodingASCII)), @"abc");
    const UniChar units[] = {'a', 0x20AC};
    EXPECT_TEXT(MADE(CFStringCreateWithCharacters(NULL, units, 2)), @"a\u20ac");
    EXPECT_TEXT(MADE(CFStringCreateWithCharactersNoCopy(NULL, units, 2, kCFAllocatorNull)), @"a\u20ac");
    EXPECT_TEXT(MADE(CFStringCreateWithCStringNoCopy(NULL, strdup("some text that is long"), kCFStringEncodingUTF8, kCFAllocatorMalloc)),
                @"some text that is long");
    EXPECT_TEXT(MADE(CFStringCreateWithBytesNoCopy(NULL, utf8, 3, kCFStringEncodingISOLatin1, false, kCFAllocatorNull)), @"h\u00c3\u00a9");
    EXPECT_TEXT(MADE(CFStringCreateWithFormat(NULL, NULL, CFSTR("%d %@"), 5, CFSTR("x"))), @"5 x");
    EXPECT_TEXT(MADE(CFStringCreateWithFileSystemRepresentation(NULL, "/a/b")), @"/a/b");
}

TEST(cf_parts, "CFStringCreateWithSubstring") {
    EACH_FORM(s, @"abc\u00e9f") {
        EXPECT_INT(CFGetTypeID(CF(s)), CFStringGetTypeID());
        EXPECT_INT(CFStringGetLength(CF(s)), 5);
        EXPECT_UINT(CFStringGetCharacterAtIndex(CF(s), 3), 0xE9);
        EXPECT_TEXT(MADE(CFStringCreateWithSubstring(NULL, CF(s), CFRangeMake(1, 3))), @"bc\u00e9");
        EXPECT_TEXT(MADE(CFStringCreateCopy(NULL, CF(s))), @"abc\u00e9f");
        EXPECT_TEXT(MADE(CFStringCreateMutableCopy(NULL, 0, CF(s))), @"abc\u00e9f");
        UniChar units[3];
        CFStringGetCharacters(CF(s), CFRangeMake(2, 3), units);
        EXPECT_UINT(units[1], 0xE9);
        EXPECT_UINT(units[2], 'f');
    }
}

TEST(cf_bytes, "CFStringGetBytes") {
    EACH_FORM(s, @"a\u20acb") {
        UInt8 bytes[16];
        CFIndex used = 0;
        EXPECT_INT(CFStringGetBytes(CF(s), CFRangeMake(0, 3), kCFStringEncodingUTF8, 0, false, bytes, 16, &used), 3);
        EXPECT_BYTES(bytes, used, "a\xE2\x82\xAC" "b", 5);
        EXPECT_INT(CFStringGetBytes(CF(s), CFRangeMake(0, 3), kCFStringEncodingASCII, 0, false, bytes, 16, &used), 1);
        EXPECT_INT(used, 1);
        EXPECT_INT(CFStringGetBytes(CF(s), CFRangeMake(0, 3), kCFStringEncodingASCII, '*', false, bytes, 16, &used), 3);
        EXPECT_BYTES(bytes, used, "a*b", 3);
        EXPECT_INT(CFStringGetBytes(CF(s), CFRangeMake(0, 3), kCFStringEncodingUTF16, 0, true, NULL, 0, &used), 3);
        EXPECT_INT(used, 8);
        EXPECT_INT(CFStringGetBytes(CF(s), CFRangeMake(0, 3), kCFStringEncodingUTF8, 0, false, bytes, 3, &used), 1);
        CFDataRef data = CFStringCreateExternalRepresentation(NULL, CF(s), kCFStringEncodingUTF16, 0);
        EXPECT_INT(CFDataGetLength(data), 8);
        EXPECT_TEXT(MADE(CFStringCreateFromExternalRepresentation(NULL, data, kCFStringEncodingUTF16)), s);
        CFRelease(data);
        EXPECT(!CFStringCreateExternalRepresentation(NULL, CF(s), kCFStringEncodingASCII, 0));
        char text[8];
        EXPECT(CFStringGetCString(CF(s), text, 6, kCFStringEncodingUTF8));
        EXPECT_CSTR(text, "a\xE2\x82\xAC" "b");
        EXPECT(!CFStringGetCString(CF(s), text, 5, kCFStringEncodingUTF8));
        EXPECT_PTR(CFStringGetCStringPtr(CF(s), kCFStringEncodingUTF8), NULL);
    }
    EXPECT_CSTR(CFStringGetCStringPtr(CFSTR("a constant string"), kCFStringEncodingUTF8), "a constant string");
    EXPECT_INT(CFStringGetMaximumSizeForEncoding(10, kCFStringEncodingUTF8), 30);
    EXPECT_INT(CFStringGetMaximumSizeForEncoding(10, kCFStringEncodingUTF16), 20);
    EXPECT_INT(CFStringGetMaximumSizeForEncoding(10, kCFStringEncodingASCII), 10);
}

TEST(cf_path, "CFStringGetFileSystemRepresentation") {
    EACH_FORM(s, @"/tmp/abc") {
        char bytes[64];
        EXPECT(CFStringGetMaximumSizeOfFileSystemRepresentation(CF(s)) > 8);
        EXPECT(CFStringGetFileSystemRepresentation(CF(s), bytes, sizeof bytes));
        EXPECT_CSTR(bytes, "/tmp/abc");
        EXPECT(!CFStringGetFileSystemRepresentation(CF(s), bytes, 8));
    }
}

TEST(cf_compared, "CFStringCompareWithOptions") {
    EACH_FORM(s, @"file10") {
        EXPECT_INT(CFStringCompare(CF(s), CFSTR("file9"), 0), kCFCompareLessThan);
        EXPECT_INT(CFStringCompare(CF(s), CFSTR("file9"), kCFCompareNumerically), kCFCompareGreaterThan);
        EXPECT_INT(CFStringCompare(CF(s), CFSTR("FILE10"), kCFCompareCaseInsensitive), kCFCompareEqualTo);
        EXPECT_INT(CFStringCompareWithOptions(CF(s), CFSTR("10"), CFRangeMake(4, 2), 0), kCFCompareEqualTo);
        EXPECT(CFStringHasPrefix(CF(s), CFSTR("file")));
        EXPECT(CFStringHasSuffix(CF(s), CFSTR("10")));
        EXPECT(!CFStringHasSuffix(CF(s), CFSTR("")));
        EXPECT(CFEqual(CF(s), CFSTR("file10")));
        EXPECT_UINT(CFHash(CF(s)), CFHash(CFSTR("file10")));
    }
    EXPECT(CFStringCompare(CFSTR("\u00e9"), CFSTR("e\u0301"), 0) != kCFCompareEqualTo);
    EXPECT_INT(CFStringCompare(CFSTR("\u00e9"), CFSTR("e\u0301"), kCFCompareNonliteral), kCFCompareEqualTo);
}

TEST(cf_found, "CFStringFindWithOptions") {
    EACH_FORM(s, @"abcabc") {
        CFRange found = {7, 7};
        EXPECT(CFStringFindWithOptions(CF(s), CFSTR("bc"), CFRangeMake(2, 4), 0, &found));
        EXPECT_CFRANGE(found, 4, 2);
        EXPECT(CFStringFindWithOptions(CF(s), CFSTR("BC"), CFRangeMake(0, 6), kCFCompareCaseInsensitive | kCFCompareBackwards, NULL));
        EXPECT(!CFStringFindWithOptions(CF(s), CFSTR("x"), CFRangeMake(0, 6), 0, &found));
        EXPECT_CFRANGE(CFStringFind(CF(s), CFSTR("c"), 0), 2, 1);
        EXPECT_CFRANGE(CFStringFind(CF(s), CFSTR("x"), 0), kCFNotFound, 0);
        EXPECT(CFStringFindCharacterFromSet(CF(s), CFCharacterSetGetPredefined(kCFCharacterSetLetter), CFRangeMake(0, 6),
                                            kCFCompareBackwards, &found));
        EXPECT_CFRANGE(found, 5, 1);
    }
}

TEST(cf_clusters, "CFStringGetRangeOfComposedCharactersAtIndex") {
    EACH_FORM(s, @"ae\u0301z") {
        EXPECT_CFRANGE(CFStringGetRangeOfComposedCharactersAtIndex(CF(s), 2), 1, 2);
        EXPECT_CFRANGE(CFStringGetRangeOfComposedCharactersAtIndex(CF(s), 3), 3, 1);
    }
}

TEST(cf_changed, "CFStringReplace") {
    CFMutableStringRef s = CFStringCreateMutable(NULL, 0);
    CFStringAppend(s, CFSTR("abc"));
    CFStringAppendCharacters(s, (const UniChar[]){0x20AC}, 1);
    CFStringAppendCString(s, "x", kCFStringEncodingASCII);
    CFStringAppendFormat(s, NULL, CFSTR("%02d"), 5);
    EXPECT_TEXT((NSString *)s, @"abc\u20acx05");
    CFStringInsert(s, 1, CFSTR("-"));
    CFStringDelete(s, CFRangeMake(4, 1));
    CFStringReplace(s, CFRangeMake(0, 1), CFSTR("AA"));
    EXPECT_TEXT((NSString *)s, @"AA-bcx05");
    CFStringReplaceAll(s, CFSTR("abcabc"));
    EXPECT_INT(CFStringFindAndReplace(s, CFSTR("bc"), CFSTR("y"), CFRangeMake(0, 6), 0), 2);
    EXPECT_TEXT((NSString *)s, @"ayay");
    CFStringPad(s, CFSTR("xyz"), 7, 1);
    EXPECT_TEXT((NSString *)s, @"ayayyzx");
    CFStringPad(s, NULL, 2, 0);
    EXPECT_TEXT((NSString *)s, @"ay");
    CFStringReplaceAll(s, CFSTR("ababxab"));
    CFStringTrim(s, CFSTR("ab"));
    EXPECT_TEXT((NSString *)s, @"x");
    CFStringReplaceAll(s, CFSTR(" \n a b \t"));
    CFStringTrimWhitespace(s);
    EXPECT_TEXT((NSString *)s, @"a b");
    CFStringUppercase(s, NULL);
    EXPECT_TEXT((NSString *)s, @"A B");
    CFStringLowercase(s, NULL);
    EXPECT_TEXT((NSString *)s, @"a b");
    CFStringCapitalize(s, NULL);
    EXPECT_TEXT((NSString *)s, @"A B");
    CFStringReplaceAll(s, CFSTR("\u00e9"));
    CFStringNormalize(s, kCFStringNormalizationFormD);
    EXPECT_TEXT((NSString *)s, @"e\u0301");
    CFStringFold(s, kCFCompareDiacriticInsensitive, NULL);
    EXPECT_TEXT((NSString *)s, @"e");
    CFRelease(s);
}

TEST(cf_lines, "CFStringGetLineBounds") {
    CFIndex start, end, contents;
    CFStringGetLineBounds(CFSTR("a\r\nb\n"), CFRangeMake(3, 0), &start, &end, &contents);
    EXPECT_INT(start, 3);
    EXPECT_INT(end, 5);
    EXPECT_INT(contents, 4);
    EXPECT_INT(CFStringGetIntValue(CFSTR(" 42x")), 42);
    EXPECT_REAL(CFStringGetDoubleValue(CFSTR("1.5e2")), 150, 0);
}
