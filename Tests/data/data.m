/* SPDX-License-Identifier: BSD-2-Clause */
/* NSData, NSMutableData and CFData. */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>
#include <stdlib.h>
#include <string.h>

/* A program's own class, with the two primitive methods. */
@interface TqtData : NSData
@end
@implementation TqtData
- (NSUInteger)length { return 5; }
- (const void *)bytes { return "hello"; }
@end

enum { FORMS = 4 };
static NSData *form_of(int form) {
    switch (form) {
    case 0: return [NSData dataWithBytes:"hello" length:5];
    case 1: return [NSMutableData dataWithBytes:"hello" length:5];
    case 2: return [NSData dataWithBytesNoCopy:(void *)(uintptr_t)"hello" length:5 freeWhenDone:NO];
    default: return [[[TqtData alloc] init] autorelease];
    }
}
#define EACH_FORM(d) for (int form = 0; form < FORMS; form++) for (NSData *d = form_of(form), *once = d; once; once = nil)
#define EXPECT_DATA(data, text)                                                                     \
    do {                                                                                            \
        NSData *tq_data = (data);                                                                   \
        EXPECT_BYTES([tq_data bytes], [tq_data length], (text), sizeof(text) - 1);                  \
    } while (0)
#define EXPECT_RANGE(a, l, n)                                                                       \
    do {                                                                                            \
        NSRange tq_range = (a);                                                                     \
        EXPECT_UINT(tq_range.location, (NSUInteger)(l));                                            \
        EXPECT_UINT(tq_range.length, (NSUInteger)(n));                                              \
    } while (0)

TEST(read, "-[NSData getBytes:range:]") {
    EACH_FORM(d) {
        EXPECT_DATA(d, "hello");
        char bytes[8] = {0};
        [d getBytes:bytes range:NSMakeRange(1, 3)];
        EXPECT_CSTR(bytes, "ell");
        [d getBytes:bytes length:100];
        EXPECT_CSTR(bytes, "hello");
        EXPECT_DATA([d subdataWithRange:NSMakeRange(3, 2)], "lo");
        EXPECT_UINT([[d subdataWithRange:NSMakeRange(5, 0)] length], 0);
        NSException *thrown = CAUGHT([d subdataWithRange:NSMakeRange(3, 3)]);
        EXPECT([[thrown name] isEqualToString:NSRangeException]);
        EXPECT([[thrown reason] hasSuffix:@"range {3, 3} exceeds data length 5"]);
        EXPECT(CAUGHT([d getBytes:bytes range:NSMakeRange(5, 1)]) != nil);
    }
}

TEST(equal, "-[NSData isEqualToData:]") {
    EACH_FORM(d) {
        for (int other = 0; other < FORMS; other++) {
            EXPECT([d isEqualToData:form_of(other)]);
            EXPECT_UINT([d hash], [form_of(other) hash]);
            EXPECT(CFEqual((CFDataRef)d, (CFDataRef)form_of(other)));
        }
        EXPECT(![d isEqual:[NSData dataWithBytes:"hellO" length:5]]);
        EXPECT(![d isEqual:@"hello"]);
        EXPECT(![d isEqualToData:[NSData data]]);
    }
}

TEST(copied, "-[NSData mutableCopyWithZone:]") {
    EACH_FORM(d) {
        NSMutableData *other = [[d mutableCopy] autorelease];
        [other appendBytes:"!" length:1];
        EXPECT_DATA(other, "hello!");
        NSData *copy = [[other copy] autorelease];
        [other setLength:1];
        EXPECT_DATA(copy, "hello!");
        EXPECT_DATA([[d copy] autorelease], "hello");
    }
}

TEST(found, "-[NSData rangeOfData:options:range:]") {
    NSData *d = [NSData dataWithBytes:"abcabc" length:6], *bc = [NSData dataWithBytes:"bc" length:2];
    EXPECT_RANGE([d rangeOfData:bc options:0 range:NSMakeRange(0, 6)], 1, 2);
    EXPECT_RANGE([d rangeOfData:bc options:NSDataSearchBackwards range:NSMakeRange(0, 6)], 4, 2);
    EXPECT_RANGE([d rangeOfData:bc options:NSDataSearchAnchored range:NSMakeRange(0, 6)], NSNotFound, 0);
    EXPECT_RANGE([d rangeOfData:bc options:NSDataSearchAnchored range:NSMakeRange(1, 5)], 1, 2);
    EXPECT_RANGE([d rangeOfData:bc options:NSDataSearchAnchored | NSDataSearchBackwards range:NSMakeRange(0, 6)], 4, 2);
    EXPECT_RANGE([d rangeOfData:bc options:0 range:NSMakeRange(2, 3)], NSNotFound, 0);
    EXPECT_RANGE([d rangeOfData:[NSData data] options:0 range:NSMakeRange(0, 6)], NSNotFound, 0);
    EXPECT(CAUGHT([d rangeOfData:bc options:0 range:NSMakeRange(0, 7)]) != nil);
}

TEST(changed, "-[NSMutableData replaceBytesInRange:withBytes:length:]") {
    NSMutableData *d = [NSMutableData data];
    [d appendBytes:"hello" length:5];
    [d appendData:[NSData dataWithBytes:" you" length:4]];
    EXPECT_DATA(d, "hello you");
    [d replaceBytesInRange:NSMakeRange(0, 5) withBytes:"HI" length:2];
    EXPECT_DATA(d, "HI you");
    [d replaceBytesInRange:NSMakeRange(2, 1) withBytes:"___" length:3];
    EXPECT_DATA(d, "HI___you");
    [d replaceBytesInRange:NSMakeRange(2, 3) withBytes:NULL length:0];
    EXPECT_DATA(d, "HIyou");
    [d replaceBytesInRange:NSMakeRange(4, 3) withBytes:"XYZ"];
    EXPECT_DATA(d, "HIyoXYZ");
    [d resetBytesInRange:NSMakeRange(6, 2)];
    EXPECT_DATA(d, "HIyoXY\0\0");
    [d setLength:2];
    [d increaseLengthBy:2];
    EXPECT_DATA(d, "HI\0\0");
    ((char *)[d mutableBytes])[2] = '!';
    EXPECT_DATA(d, "HI!\0");
    [d setData:[NSData dataWithBytes:"q" length:1]];
    EXPECT_DATA(d, "q");
    NSException *thrown = CAUGHT([d replaceBytesInRange:NSMakeRange(2, 0) withBytes:"x" length:1]);
    EXPECT([[thrown name] isEqualToString:NSRangeException]);
    EXPECT(CAUGHT([d increaseLengthBy:NSUIntegerMax]) != nil);
    EXPECT_UINT([[NSMutableData dataWithLength:3] length], 3);
    EXPECT_UINT([[NSMutableData dataWithCapacity:3] length], 0);
}

static int freed;
TEST(own_bytes, "-[NSData initWithBytesNoCopy:length:deallocator:]") {
    static char bytes[40] = "text";
    freed = 0;
    NSData *d = [[NSData alloc] initWithBytesNoCopy:bytes length:40 deallocator:^(void *given, NSUInteger length) {
        freed += given == bytes && length == 40;
    }];
    EXPECT_PTR([d bytes], bytes);
    EXPECT_INT(freed, 0);
    [d release];
    EXPECT_INT(freed, 1);
    d = [[NSData alloc] initWithBytesNoCopy:malloc(4) length:4];
    EXPECT_UINT([d length], 4);
    [d release];
}

TEST(ranges_of_bytes, "-[NSData enumerateByteRangesUsingBlock:]") {
    EACH_FORM(d) {
        __block NSUInteger seen = 0;
        [d enumerateByteRangesUsingBlock:^(const void *bytes, NSRange range, BOOL *stop) {
            (void)stop;
            seen += range.length;
            EXPECT(memcmp(bytes, &"hello"[range.location], range.length) == 0);
        }];
        EXPECT_UINT(seen, 5);
    }
}

TEST(described, "-[NSData description]") {
    unsigned char bytes[40];
    for (int i = 0; i < 40; i++)
        bytes[i] = (unsigned char)i;
#define TEXT(n) [[[NSData dataWithBytes:bytes length:(n)] description] UTF8String]
    EXPECT_CSTR(TEXT(0), "{length = 0, bytes = 0x}");
    EXPECT_CSTR(TEXT(5), "{length = 5, bytes = 0x0001020304}");
    EXPECT_CSTR(TEXT(24), "{length = 24, bytes = 0x000102030405060708090a0b0c0d0e0f1011121314151617}");
    EXPECT_CSTR(TEXT(40), "{length = 40, bytes = 0x00010203 04050607 08090a0b 0c0d0e0f ... 20212223 24252627 }");
    EXPECT_CSTR([[[NSData dataWithBytes:bytes length:5] debugDescription] UTF8String], "<00010203 04>");
}

TEST(base64_written, "-[NSData base64EncodedStringWithOptions:]") {
    static const struct { const char *plain, *text; } rows[] = {
        {"", ""}, {"f", "Zg=="}, {"fo", "Zm8="}, {"foo", "Zm9v"}, {"foob", "Zm9vYg=="}, {"\xFB\xFF\xBF", "+/+/"}};
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++) {
        NSData *d = [NSData dataWithBytes:rows[i].plain length:strlen(rows[i].plain)];
        EXPECT_CSTR([[d base64EncodedStringWithOptions:0] UTF8String], rows[i].text);
        NSData *back = [[[NSData alloc] initWithBase64EncodedString:[NSString stringWithUTF8String:rows[i].text] options:0] autorelease];
        EXPECT([back isEqualToData:d]);
    }
    NSData *d = [NSMutableData dataWithLength:57];
    NSString *line = [@"" stringByPaddingToLength:64 withString:@"A" startingAtIndex:0];
    NSString *expected = [line stringByAppendingString:@"\r\nAAAAAAAAAAAA"];
    EXPECT([[d base64EncodedStringWithOptions:NSDataBase64Encoding64CharacterLineLength] isEqualToString:expected]);
    expected = [line stringByAppendingString:@"\nAAAAAAAAAAAA"];
    EXPECT([[d base64EncodedStringWithOptions:NSDataBase64Encoding64CharacterLineLength | NSDataBase64EncodingEndLineWithLineFeed]
        isEqualToString:expected]);
    EXPECT_UINT([[d base64EncodedStringWithOptions:NSDataBase64Encoding76CharacterLineLength] length], 76);
}

TEST(base64_read, "-[NSData initWithBase64EncodedString:options:]") {
    static const char *const bad[] = {"Zm9", "Z", "Zm 9v", "Zg=a", "Zg==Zg==", "Zm9v\n", "Zm9v*"};
    for (size_t i = 0; i < sizeof bad / sizeof *bad; i++) {
        tq_note("%s", bad[i]);
        EXPECT_PTR([[NSData alloc] initWithBase64EncodedString:[NSString stringWithUTF8String:bad[i]] options:0], nil);
    }
    NSData *d = [[[NSData alloc] initWithBase64EncodedString:@"Zm\n9 v*" options:NSDataBase64DecodingIgnoreUnknownCharacters] autorelease];
    EXPECT_DATA(d, "foo");
    d = [[[NSData alloc] initWithBase64EncodedString:@"Zg===" options:0] autorelease];
    EXPECT_DATA(d, "f");
    NSString *none = nil;
    EXPECT(CAUGHT([[NSData alloc] initWithBase64EncodedString:none options:0]) != nil);
}

TEST(core, "CFDataCreateMutable") {
    EACH_FORM(d) {
        CFDataRef data = (CFDataRef)d;
        EXPECT_UINT(CFGetTypeID(data), CFDataGetTypeID());
        EXPECT_INT(CFDataGetLength(data), 5);
        EXPECT_BYTES(CFDataGetBytePtr(data), 5, "hello", 5);
        UInt8 bytes[2];
        CFDataGetBytes(data, CFRangeMake(1, 2), bytes);
        EXPECT_BYTES(bytes, 2, "el", 2);
    }
    CFDataRef made = CFDataCreate(NULL, (const UInt8 *)"abc", 3);
    CFMutableDataRef data = CFDataCreateMutableCopy(NULL, 0, made);
    CFDataAppendBytes(data, (const UInt8 *)"def", 3);
    CFDataReplaceBytes(data, CFRangeMake(0, 1), (const UInt8 *)"AA", 2);
    CFDataDeleteBytes(data, CFRangeMake(2, 1));
    EXPECT_BYTES(CFDataGetBytePtr(data), CFDataGetLength(data), "AAcdef", 6);
    CFDataSetLength(data, 7);
    CFDataIncreaseLength(data, 1);
    EXPECT_BYTES(CFDataGetMutableBytePtr(data), CFDataGetLength(data), "AAcdef\0\0", 8);
    CFRange found = CFDataFind(data, made, CFRangeMake(0, 8), 0);
    EXPECT_INT(found.location, kCFNotFound);
    CFRelease(made);
    CFRelease(data);
    data = CFDataCreateMutable(NULL, 0);
    EXPECT_INT(CFDataGetLength(data), 0);
    CFRelease(data);
    static const UInt8 outside[] = "outside";
    made = CFDataCreateWithBytesNoCopy(NULL, outside, 7, kCFAllocatorNull);
    EXPECT_PTR(CFDataGetBytePtr(made), outside);
    CFDataRef copy = CFDataCreateCopy(NULL, made);
    EXPECT(CFEqual(copy, made));
    CFRelease(copy);
    CFRelease(made);
}
