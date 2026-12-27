/* SPDX-License-Identifier: BSD-2-Clause */
/* Strings to bytes and back (docs/lld/encodings.md). */
#import "forms.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define DECODED(text, number)                                                                    \
    ([[[NSString alloc] initWithBytes:(text) length:sizeof(text) - 1 encoding:(number)] autorelease])
#define EXPECT_DATA(data, text)                                                                    \
    do {                                                                                            \
        NSData *tq_data = (data);                                                                   \
        EXPECT_BYTES([tq_data bytes], [tq_data length], (text), sizeof(text) - 1);                \
    } while (0)

TEST(utf8_that_is_none, "-[NSString initWithBytes:length:encoding:]") {
    EXPECT_PTR(DECODED("\xC0\x80", NSUTF8StringEncoding), nil);
    EXPECT_PTR(DECODED("\xED\xA0\x80", NSUTF8StringEncoding), nil);
    EXPECT_PTR(DECODED("\xF4\x90\x80\x80", NSUTF8StringEncoding), nil);
    EXPECT_PTR(DECODED("a\xE2\x82", NSUTF8StringEncoding), nil);
    EXPECT_PTR(DECODED("\x80", NSUTF8StringEncoding), nil);
    EXPECT_TEXT(DECODED("\xF4\x8F\xBF\xBF", NSUTF8StringEncoding), @"\U0010FFFF");
    EXPECT_TEXT(DECODED("\xEF\xBB\xBFx", NSUTF8StringEncoding), @"x");
}

TEST(wide_encodings, "-[NSString initWithBytes:length:encoding:]") {
    EXPECT_TEXT(DECODED("\0a\xD8\x3D\xDE\0", NSUTF16StringEncoding), @"a\U0001F600");
    EXPECT_TEXT(DECODED("\xFF\xFE" "a\0", NSUTF16StringEncoding), @"a");
    EXPECT_TEXT(DECODED("a\0", NSUTF16LittleEndianStringEncoding), @"a");
    EXPECT_TEXT(DECODED("\0a", NSUTF16BigEndianStringEncoding), @"a");
    EXPECT_TEXT(DECODED("\0\1\xF6\0", NSUTF32BigEndianStringEncoding), @"\U0001F600");
    EXPECT_TEXT(DECODED("\0\xF6\1\0", NSUTF32LittleEndianStringEncoding), @"\U0001F600");
    EXPECT_PTR(DECODED("\0\0\xD8\0", NSUTF32BigEndianStringEncoding), nil);
    EXPECT_DATA([@"a\U0001F600" dataUsingEncoding:NSUTF16StringEncoding], "\xFF\xFE" "a\0\x3D\xD8\0\xDE");
    EXPECT_DATA([@"a" dataUsingEncoding:NSUTF16BigEndianStringEncoding], "\0a");
    EXPECT_DATA([@"a" dataUsingEncoding:NSUTF32StringEncoding], "\xFF\xFE\0\0a\0\0\0");
    EXPECT_DATA([@"" dataUsingEncoding:NSUTF16StringEncoding], "\xFF\xFE");
    EXPECT_DATA([@"a" dataUsingEncoding:NSUTF8StringEncoding], "a");
}

TEST(tables, "-[NSString dataUsingEncoding:]") {
    static const struct { NSStringEncoding encoding; int without; } encodings[] = {
        {NSISOLatin1StringEncoding, 0}, {NSMacOSRomanStringEncoding, 0}, {NSWindowsCP1252StringEncoding, 5}};
    for (int e = 0; e < 3; e++) {
        int without = 0;
        for (int byte = 0; byte < 256; byte++) {
            unsigned char one = (unsigned char)byte;
            NSString *s = [[[NSString alloc] initWithBytes:&one length:1 encoding:encodings[e].encoding] autorelease];
            if (!s) {
                without++;
                continue;
            }
            NSData *back = [s dataUsingEncoding:encodings[e].encoding];
            EXPECT_BYTES([back bytes], [back length], &one, 1);
        }
        EXPECT_INT(without, encodings[e].without);
    }
    EXPECT_TEXT(DECODED("\x8E\xDB\xF0", NSMacOSRomanStringEncoding), @"\u00e9\u20ac\uf8ff");
    EXPECT_TEXT(DECODED("\x80\x99", NSWindowsCP1252StringEncoding), @"\u20ac\u2122");
}

TEST(marks_composed, "-[NSString dataUsingEncoding:]") {
    EACH_FORM(s, @"e\u0301") {
        EXPECT_DATA([s dataUsingEncoding:NSISOLatin1StringEncoding], "\xE9");
        EXPECT_DATA([s dataUsingEncoding:NSMacOSRomanStringEncoding], "\x8E");
    }
}

TEST(what_cannot_be, "-[NSString canBeConvertedToEncoding:]") {
    unichar half = 0xD800;
    NSString *broken = [NSString stringWithCharacters:&half length:1];
    EXPECT([broken canBeConvertedToEncoding:NSUTF8StringEncoding]); /* which is not true */
    EXPECT(![broken canBeConvertedToEncoding:NSUTF32StringEncoding]);
    EXPECT([broken canBeConvertedToEncoding:NSUTF16StringEncoding]);
    EXPECT_PTR([broken dataUsingEncoding:NSUTF8StringEncoding], nil);
    EXPECT_PTR([broken UTF8String], NULL);
    EACH_FORM(s, @"\u20ac5") {
        EXPECT(![s canBeConvertedToEncoding:NSASCIIStringEncoding]);
        EXPECT(![s canBeConvertedToEncoding:NSISOLatin1StringEncoding]);
        EXPECT([s canBeConvertedToEncoding:NSMacOSRomanStringEncoding]);
        EXPECT_UINT([s lengthOfBytesUsingEncoding:NSUTF8StringEncoding], 4);
        EXPECT_UINT([s lengthOfBytesUsingEncoding:NSASCIIStringEncoding], 0);
        EXPECT_UINT([s maximumLengthOfBytesUsingEncoding:NSUTF8StringEncoding], 6);
        EXPECT_CSTR([s UTF8String], "\xE2\x82\xAC" "5");
        EXPECT_PTR([s cStringUsingEncoding:NSASCIIStringEncoding], NULL);
    }
}

TEST(lost, "-[NSString dataUsingEncoding:allowLossyConversion:]") {
    EACH_FORM(s, @"\u00e9\u00bd\u20ac\U0001F600x") {
        EXPECT_DATA([s dataUsingEncoding:NSASCIIStringEncoding allowLossyConversion:YES], "e1/2??x");
        EXPECT_DATA([s dataUsingEncoding:NSISOLatin1StringEncoding allowLossyConversion:YES], "\xE9\xBD???x");
        EXPECT_PTR([s dataUsingEncoding:NSASCIIStringEncoding], nil);
    }
}

TEST(ascii_replacements, "-[NSString dataUsingEncoding:allowLossyConversion:]") {
    size_t length;
    const char *at = tq_fixture("strings/ascii-replacements.tsv", &length);
    REQUIRE(at);
    const char *end = at + length;
    int count = 0;
    for (at = strchr(at, '\n') + 1; at < end; at = memchr(at, '\n', (size_t)(end - at)) + 1) {
        char *field;
        unichar unit = (unichar)strtoul(at, &field, 16);
        unsigned char expected[16];
        size_t bytes = 0;
        for (field++; field < end && *field != '\n' && bytes < sizeof expected; field += 2) {
            while (*field == ' ')
                field++;
            char two[3] = {field[0], field[1], 0};
            expected[bytes++] = (unsigned char)strtoul(two, NULL, 16);
        }
        @autoreleasepool {
            NSData *data = [[NSString stringWithCharacters:&unit length:1] dataUsingEncoding:NSASCIIStringEncoding
                                                                         allowLossyConversion:YES];
            EXPECT_BYTES([data bytes], [data length], expected, bytes);
        }
        count++;
    }
    EXPECT_INT(count, 600);
}

/* Never a part of a character, whatever the room is; and what is left is said. */
TEST(room, "-[NSString getBytes:maxLength:usedLength:encoding:options:range:remainingRange:]") {
    static const NSUInteger ends[] = {10, 1, 1, 3, 3, 3, 6, 6, 6, 6, 10}, units[] = {5, 1, 1, 2, 2, 2, 3, 3, 3, 3, 5};
    EACH_FORM(s, @"a\u00e9\u20ac\U0001F600") {
        for (NSUInteger size = form == PLAIN; size <= 10; size++) {
            unsigned char bytes[12];
            memset(bytes, 0xEE, sizeof bytes);
            NSUInteger used = 99;
            NSRange left = {99, 99};
            BOOL some = [s getBytes:bytes maxLength:size usedLength:&used encoding:NSUTF8StringEncoding options:0
                              range:NSMakeRange(0, 5) remainingRange:&left];
            EXPECT_INT(some, units[size] > 0);
            EXPECT_UINT(used, ends[size]);
            EXPECT_RANGE(left, units[size], 5 - units[size]);
            if (size) /* and with no room it says what there would be */
                EXPECT_BYTES(bytes, used, "a\xC3\xA9\xE2\x82\xAC\xF0\x9F\x98\x80", ends[size]);
            EXPECT_UINT(bytes[size], 0xEE);
        }
    }
}

TEST(c_string, "-[NSString getCString:maxLength:encoding:]") {
    EACH_FORM(s, @"h\u00e9") {
        char bytes[8];
        EXPECT([s getCString:bytes maxLength:4 encoding:NSUTF8StringEncoding]);
        EXPECT_CSTR(bytes, "h\xC3\xA9");
        EXPECT(![s getCString:bytes maxLength:3 encoding:NSUTF8StringEncoding]);
        EXPECT(![s getCString:bytes maxLength:8 encoding:NSASCIIStringEncoding]);
        EXPECT_CSTR([s cStringUsingEncoding:NSISOLatin1StringEncoding], "h\xE9");
    }
}

/* Longer than any buffer that a reader may have, with pairs across every edge. */
TEST(long_text, "-[NSString UTF8String]") {
    unichar units[401];
    units[0] = 'x';
    for (int i = 1; i < 401; i += 2) {
        units[i] = 0xD83D;
        units[i + 1] = 0xDE00;
    }
    NSString *text = [NSString stringWithCharacters:units length:401];
    EACH_FORM(s, text) {
        const char *bytes = [s UTF8String];
        REQUIRE(bytes);
        EXPECT_UINT(strlen(bytes), 801);
        EXPECT_TEXT([NSString stringWithUTF8String:bytes], text);
    }
}

TEST(numbers_of_encodings, "CFStringConvertNSStringEncodingToEncoding") {
    static const struct { NSStringEncoding ns; CFStringEncoding cf; } rows[] = {
        {NSASCIIStringEncoding, kCFStringEncodingASCII}, {NSUTF8StringEncoding, kCFStringEncodingUTF8},
        {NSISOLatin1StringEncoding, kCFStringEncodingISOLatin1}, {NSMacOSRomanStringEncoding, kCFStringEncodingMacRoman},
        {NSUTF16StringEncoding, kCFStringEncodingUTF16}, {NSUTF16BigEndianStringEncoding, kCFStringEncodingUTF16BE},
        {NSUTF32LittleEndianStringEncoding, kCFStringEncodingUTF32LE},
        {NSWindowsCP1252StringEncoding, kCFStringEncodingWindowsLatin1},
    };
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++) {
        EXPECT_UINT(CFStringConvertNSStringEncodingToEncoding(rows[i].ns), rows[i].cf);
        EXPECT_UINT(CFStringConvertEncodingToNSStringEncoding(rows[i].cf), rows[i].ns);
        EXPECT(CFStringIsEncodingAvailable(rows[i].cf));
    }
    EXPECT_UINT(CFStringConvertNSStringEncodingToEncoding(99), kCFStringEncodingInvalidId);
    EXPECT_UINT(CFStringGetSystemEncoding(), kCFStringEncodingMacRoman);
    EXPECT_UINT([NSString defaultCStringEncoding], NSMacOSRomanStringEncoding);
    EXPECT_UINT([@"a" smallestEncoding], NSASCIIStringEncoding);
    EXPECT_UINT([@"\u00e9" smallestEncoding], NSMacOSRomanStringEncoding);
    EXPECT_UINT([@"\u0416" smallestEncoding], NSUnicodeStringEncoding);
}
