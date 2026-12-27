/* SPDX-License-Identifier: BSD-2-Clause */
/* NSError and CFError. The library's own sentences are not Apple's, so no test states one. */
#include "../Harness/tq.h"

#include <CoreFoundation/CoreFoundation.h>
#import <Foundation/Foundation.h>
#include <errno.h>
#include <string.h>

#define NAME_OF(...) ([[(NSException *)CAUGHT(__VA_ARGS__) name] UTF8String])
#define TEXT(OBJECT) ([[(OBJECT) description] UTF8String])
#define MAKE(DOMAIN, CODE, ...) [NSError errorWithDomain:(DOMAIN) code:(CODE) userInfo:__VA_ARGS__]

TEST(error_parts, "-[NSError initWithDomain:code:userInfo:]") {
    NSError *error = MAKE(@"dom", -3, nil);
    EXPECT_CSTR([[error domain] UTF8String], "dom");
    EXPECT_INT([error code], -3);
    EXPECT_UINT([[error userInfo] count], 0);
    EXPECT_CSTR(TEXT(error), "Error Domain=dom Code=-3 \"(null)\"");
    EXPECT_CSTR([[error localizedDescription] UTF8String], "The operation couldn\xE2\x80\x99t be completed. (dom error -3.)");
    EXPECT_PTR([error localizedFailureReason], NULL);
    EXPECT_PTR([error localizedRecoverySuggestion], NULL);
    EXPECT([MAKE(@"a", 1, nil) isEqual:MAKE(@"a", 1, @{})]);
    EXPECT(![MAKE(@"a", 1, nil) isEqual:MAKE(@"a", 2, nil)]);
    EXPECT(![MAKE(@"a", 1, nil) isEqual:MAKE(@"b", 1, nil)]);
    EXPECT(![MAKE(@"a", 1, nil) isEqual:MAKE(@"a", 1, @{@"k": @1})]);
    EXPECT_UINT([MAKE(@"a", 1, nil) hash], [MAKE(@"a", 1, @{}) hash]);
    NSString *none = nil;
    EXPECT_CSTR(NAME_OF(MAKE(none, 1, nil)), "NSInvalidArgumentException");
}

TEST(error_info, "-[NSError localizedDescription]") {
    NSError *under = MAKE(@"dom", 1, nil);
    NSError *error = MAKE(@"dom", 3, @{NSLocalizedDescriptionKey: @"desc", NSUnderlyingErrorKey: under,
                                       NSLocalizedRecoverySuggestionErrorKey: @"sug", NSLocalizedRecoveryOptionsErrorKey: @[@"o"],
                                       NSHelpAnchorErrorKey: @"h", NSRecoveryAttempterErrorKey: @"rec"});
    EXPECT_CSTR([[error localizedDescription] UTF8String], "desc");
    EXPECT_CSTR([[error localizedRecoverySuggestion] UTF8String], "sug");
    EXPECT([[error localizedRecoveryOptions] isEqual:@[@"o"]]);
    EXPECT_CSTR([[error helpAnchor] UTF8String], "h");
    EXPECT_CSTR([[error recoveryAttempter] UTF8String], "rec");
    EXPECT([[error underlyingErrors] isEqual:@[under]]);
    EXPECT([[error description] hasPrefix:@"Error Domain=dom Code=3 \"desc\" UserInfo={NSUnderlyingError=0x"]);

    static const struct { const char *failure, *reason, *debug, *localized, *described; } rows[] = {
        {NULL, "why.", NULL, "The operation couldn\xE2\x80\x99t be completed. why.", "why."},
        {"It failed.", "why.", NULL, "It failed. why.", "why."},
        {"It failed.", NULL, NULL, "It failed.", "(null)"},
        {NULL, NULL, "dbg", "The operation couldn\xE2\x80\x99t be completed. (d error 1.)", "dbg"},
    };
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++) {
        tq_note("row %zu", i);
        NSMutableDictionary *info = [NSMutableDictionary dictionary];
        if (rows[i].failure)
            info[NSLocalizedFailureErrorKey] = [NSString stringWithUTF8String:rows[i].failure];
        if (rows[i].reason)
            info[NSLocalizedFailureReasonErrorKey] = [NSString stringWithUTF8String:rows[i].reason];
        if (rows[i].debug)
            info[NSDebugDescriptionErrorKey] = [NSString stringWithUTF8String:rows[i].debug];
        NSError *made = MAKE(@"d", 1, info);
        EXPECT_CSTR([[made localizedDescription] UTF8String], rows[i].localized);
        NSString *start = [NSString stringWithFormat:@"Error Domain=d Code=1 \"%s\" UserInfo={", rows[i].described];
        EXPECT([[made description] hasPrefix:start]);
    }
}

TEST(error_system, "NSPOSIXErrorDomain") {
    NSError *error = MAKE(NSPOSIXErrorDomain, ENOENT, nil);
    EXPECT_CSTR([[error localizedFailureReason] UTF8String], strerror(ENOENT));
    EXPECT([[error description] isEqual:([NSString stringWithFormat:@"Error Domain=NSPOSIXErrorDomain Code=2 \"%s\"", strerror(ENOENT)])]);
    EXPECT([[error localizedDescription] hasSuffix:[NSString stringWithUTF8String:strerror(ENOENT)]]);
    EXPECT_CSTR([[MAKE(NSOSStatusErrorDomain, -50, nil) localizedDescription] UTF8String],
                "The operation couldn\xE2\x80\x99t be completed. (OSStatus error -50.)");
    error = MAKE(NSCocoaErrorDomain, NSFileReadNoSuchFileError, @{NSFilePathErrorKey: @"/a/b.txt"});
    EXPECT([[error localizedDescription] rangeOfString:@"b.txt"].length > 0);
    EXPECT([error localizedFailureReason] != nil);
    EXPECT_CSTR([[MAKE(NSCocoaErrorDomain, 7, nil) localizedDescription] UTF8String],
                "The operation couldn\xE2\x80\x99t be completed. (Cocoa error 7.)");
}

TEST(error_provider, "+[NSError setUserInfoValueProviderForDomain:provider:]") {
    [NSError setUserInfoValueProviderForDomain:@"prov" provider:^id(NSError *error, NSErrorUserInfoKey key) {
        return [key isEqual:NSLocalizedDescriptionKey] ? [NSString stringWithFormat:@"provided %ld", (long)[error code]] : nil;
    }];
    NSError *error = MAKE(@"prov", 7, nil);
    EXPECT_CSTR([[error localizedDescription] UTF8String], "provided 7");
    EXPECT_PTR([error localizedFailureReason], NULL);
    EXPECT_CSTR(TEXT(error), "Error Domain=prov Code=7 \"provided 7\"");
    EXPECT([NSError userInfoValueProviderForDomain:@"prov"] != nil);
    EXPECT([NSError userInfoValueProviderForDomain:@"other"] == nil);
}

TEST(error_cf, "CFErrorCreate") {
    CFErrorRef error = CFErrorCreate(NULL, kCFErrorDomainPOSIX, EPERM, NULL);
    EXPECT_UINT(CFGetTypeID(error), CFErrorGetTypeID());
    EXPECT([(NSError *)error isKindOfClass:[NSError class]]);
    EXPECT_INT(CFErrorGetCode(error), EPERM);
    EXPECT(CFEqual(CFErrorGetDomain(error), CFSTR("NSPOSIXErrorDomain")));
    CFStringRef reason = CFErrorCopyFailureReason(error);
    EXPECT_CSTR([(NSString *)reason UTF8String], strerror(EPERM));
    CFRelease(reason);
    CFDictionaryRef info = CFErrorCopyUserInfo(error);
    EXPECT_INT(CFDictionaryGetCount(info), 0);
    CFRelease(info);
    CFRelease(error);
    const void *keys[] = {kCFErrorDescriptionKey}, *values[] = {CFSTR("de")};
    error = CFErrorCreateWithUserInfoKeysAndValues(NULL, CFSTR("z"), 4, keys, values, 1);
    CFStringRef text = CFErrorCopyDescription(error);
    EXPECT_CSTR([(NSString *)text UTF8String], "The operation couldn\xE2\x80\x99t be completed. (z error 4 - de)");
    CFRelease(text);
    CFRelease(error);
}

@interface TqtAsserting : NSObject
- (void)check:(int)value;
@end
@implementation TqtAsserting
- (void)check:(int)value { NSAssert(value > 0, @"value is %d", value); }
@end
TEST(assertion, "-[NSAssertionHandler handleFailureInMethod:object:file:lineNumber:description:]") {
    TqtAsserting *object = [[[TqtAsserting alloc] init] autorelease];
    EXPECT_PTR(CAUGHT([object check:1]), NULL);
    NSException *thrown = CAUGHT([object check:-1]);
    EXPECT_CSTR([[thrown name] UTF8String], "NSInternalInconsistencyException");
    EXPECT_CSTR([[thrown reason] UTF8String], "value is -1");
    int zero = 0;
    thrown = CAUGHT(NSCParameterAssert(zero));
    EXPECT_CSTR([[thrown reason] UTF8String], "Invalid parameter not satisfying: zero");
}
