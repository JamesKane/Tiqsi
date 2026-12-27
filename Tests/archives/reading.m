/* SPDX-License-Identifier: BSD-2-Clause */
/* Archives that Apple's library wrote, and that ours wrote, read by the library under test (docs/lld/keyed-archives.md §7). */
#include <stdio.h>

#include "../Harness/tq.h"

#include "../Fixtures/archives/things.h"

static void read_all(const char *file, bool secure) {
    size_t length = 0;
    const void *bytes = tq_fixture(file, &length);
    REQUIRE(bytes != NULL);
    NSError *error = nil;
    NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingFromData:[NSData dataWithBytes:bytes length:length] error:&error] autorelease];
    REQUIRE(unarchiver != nil);
    [unarchiver setRequiresSecureCoding:secure];
    NSDictionary *all = things();
    for (NSString *name in [[all allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
        id made = [all objectForKey:name], read;
        if (!secure)
            read = [unarchiver decodeObjectForKey:name];
        else if (![[made class] conformsToProtocol:@protocol(NSSecureCoding)])
            continue; /* notifications and cookies */
        else {
            NSSet *classes = [NSSet setWithObjects:[made classForCoder], [NSURLQueryItem class], [NSString class], [NSNumber class], [NSArray class], [NSPredicate class], [NSTextCheckingResult class], nil];
            read = [unarchiver decodeObjectOfClasses:classes forKey:name];
        }
        NSString *expected = tell(made);
        bool same = expected ? [expected isEqual:tell(read)] : [read isEqual:made];
        if (!tq_truth(same, [name UTF8String], file, 0))
            fprintf(stderr, "%s: %s: %s, not %s: %s\n", file, [name UTF8String], [[(expected ? tell(read) : read) description] UTF8String],
                    [[(expected ? expected : made) description] UTF8String], [[[unarchiver error] description] UTF8String]);
    }
    EXPECT([unarchiver error] == nil);
    [unarchiver finishDecoding];
}

TEST(apples, "NSKeyedUnarchiver on an archive of Apple's") { read_all("archives/apple.plist", false); }
TEST(ours, "NSKeyedUnarchiver on an archive of ours") { read_all("archives/ours.plist", false); }
TEST(apples_securely, "requiresSecureCoding on an archive of Apple's") { read_all("archives/apple-secure.plist", true); }
TEST(ours_securely, "requiresSecureCoding on an archive of ours") { read_all("archives/ours-secure.plist", true); }
