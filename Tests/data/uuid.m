/* SPDX-License-Identifier: BSD-2-Clause */
/* NSUUID and CFUUID, which are two types. */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>
#include <string.h>

static const unsigned char bytes[16] = {0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC, 0xDE, 0xF0, 1, 2, 3, 4, 5, 6, 7, 8};
#define TEXT "12345678-9ABC-DEF0-0102-030405060708"

TEST(text, "-[NSUUID initWithUUIDString:]") {
    NSUUID *uuid = [[[NSUUID alloc] initWithUUIDString:@"12345678-9abc-DEF0-0102-030405060708"] autorelease];
    unsigned char back[16];
    [uuid getUUIDBytes:back];
    EXPECT_BYTES(back, 16, bytes, 16);
    EXPECT_CSTR([[uuid UUIDString] UTF8String], TEXT);
    EXPECT_CSTR([[uuid description] UTF8String], TEXT);
    NSUUID *same = [[[NSUUID alloc] initWithUUIDBytes:bytes] autorelease];
    EXPECT([uuid isEqual:same]);
    EXPECT_UINT([uuid hash], [same hash]);
    EXPECT([[[uuid copy] autorelease] isEqual:uuid]);
    static const char *const bad[] = {"", "x", "{" TEXT "}", "123456789ABCDEF00102030405060708", "12345678-9ABC-DEF0-0102-03040506070G"};
    for (size_t i = 0; i < sizeof bad / sizeof *bad; i++)
        EXPECT_PTR([[NSUUID alloc] initWithUUIDString:[NSString stringWithUTF8String:bad[i]]], nil);
}

TEST(random_ones, "+[NSUUID UUID]") {
    NSUUID *a = [NSUUID UUID], *b = [[[NSUUID alloc] init] autorelease];
    EXPECT(![a isEqual:b]);
    unsigned char made[16];
    [a getUUIDBytes:made];
    EXPECT_UINT(made[6] >> 4, 4);
    EXPECT_UINT(made[8] >> 6, 2);
}

TEST(core, "CFUUIDCreateFromString") {
    CFUUIDRef uuid = CFUUIDCreateFromString(NULL, CFSTR(TEXT));
    EXPECT_UINT(CFGetTypeID(uuid), CFUUIDGetTypeID());
    CFUUIDBytes back = CFUUIDGetUUIDBytes(uuid);
    EXPECT_BYTES(&back, 16, bytes, 16);
    NSString *text = [(NSString *)CFUUIDCreateString(NULL, uuid) autorelease];
    EXPECT_CSTR([text UTF8String], TEXT);
    CFUUIDRef same = CFUUIDCreateFromUUIDBytes(NULL, back);
    EXPECT_PTR(same, uuid);
    EXPECT_PTR(CFUUIDGetConstantUUIDWithBytes(NULL, 0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC, 0xDE, 0xF0, 1, 2, 3, 4, 5, 6, 7, 8), uuid);
    CFRelease(same);
    same = CFUUIDCreateFromString(NULL, CFSTR("{" TEXT "}"));
    EXPECT(CFEqual(same, uuid));
    CFRelease(same);
    CFRelease(uuid);
    CFUUIDRef a = CFUUIDCreate(NULL), b = CFUUIDCreate(NULL);
    EXPECT(!CFEqual(a, b));
    CFRelease(a);
    CFRelease(b);
}
