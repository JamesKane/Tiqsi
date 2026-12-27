/* SPDX-License-Identifier: BSD-2-Clause */
/* Archives with a value changed or a byte: read, refused, or an exception, and nothing worse (docs/lld/keyed-archives.md §7). */
#include "../Harness/tq.h"

#include <stdlib.h>

#include "../Fixtures/archives/things.h"

#ifndef ROUNDS
#define ROUNDS 12
#endif
static uint32_t seed;
static uint32_t any(uint32_t below) {
    seed = seed * 1664525u + 1013904223u;
    return (uint32_t)((uint64_t)(seed >> 4) * below >> 28);
}

static void read_whole(NSData *data, NSArray *names, bool secure) {
    @autoreleasepool {
        @try {
            NSKeyedUnarchiver *unarchiver = [[[NSKeyedUnarchiver alloc] initForReadingFromData:data error:NULL] autorelease];
            [unarchiver setRequiresSecureCoding:secure];
            if (!secure)
                [unarchiver setDecodingFailurePolicy:NSDecodingFailurePolicyRaiseException];
            for (NSString *name in names)
                @try {
                    id read = secure ? [unarchiver decodeObjectOfClasses:[NSSet setWithObjects:[NSObject class], nil] forKey:name] : [unarchiver decodeObjectForKey:name];
                    /* Without security a predicate may be within itself, as an array may, and has no end. */
                    if (secure) {
                        tell(read);
                        [read description];
                        [read hash];
                    }
                } @catch (NSException *exception) {
                }
        } @catch (NSException *exception) {
        }
    }
}

static void damage(const char *file, bool secure) {
    size_t length = 0;
    const void *bytes = tq_fixture(file, &length);
    REQUIRE(bytes != NULL);
    NSData *data = [NSData dataWithBytes:bytes length:length];
    NSDictionary *list = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL];
    NSArray *objects = [list objectForKey:@"$objects"], *names = [[[list objectForKey:@"$top"] allKeys] sortedArrayUsingSelector:@selector(compare:)];
    REQUIRE([objects count] > 100);
    for (int round = 0; round < ROUNDS; round++)
        @autoreleasepool {
            seed = (uint32_t)round * 7919 + secure;
            /* Values of one object in the place of another's, several at once. */
            NSMutableArray *changed = [NSMutableArray arrayWithArray:objects];
            for (int i = 0; i < 20; i++) {
                uint32_t place = any((uint32_t)[objects count]);
                id object = [changed objectAtIndex:place], other = [objects objectAtIndex:any((uint32_t)[objects count])];
                if ([object isKindOfClass:[NSDictionary class]] && [object count]) {
                    NSMutableDictionary *copy = [NSMutableDictionary dictionaryWithDictionary:object];
                    NSArray *keys = [[object allKeys] sortedArrayUsingSelector:@selector(compare:)];
                    NSString *key = [keys objectAtIndex:any((uint32_t)[keys count])];
                    id value = other;
                    if ([other isKindOfClass:[NSDictionary class]] && [other count])
                        value = [other objectForKey:[[[other allKeys] sortedArrayUsingSelector:@selector(compare:)] objectAtIndex:any((uint32_t)[other count])]];
                    else if (any(2))
                        value = [NSNumber numberWithLongLong:any(3) ? (long long)any(300) - 20 : (long long)any(1000) << 53];
                    [copy setObject:value forKey:key];
                    [changed replaceObjectAtIndex:place withObject:copy];
                } else
                    [changed replaceObjectAtIndex:place withObject:other];
            }
            NSMutableDictionary *whole = [NSMutableDictionary dictionaryWithDictionary:list];
            [whole setObject:changed forKey:@"$objects"];
            read_whole([NSPropertyListSerialization dataWithPropertyList:whole format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL], names, secure);
            /* Bytes. */
            NSMutableData *bent = [NSMutableData dataWithData:data];
            for (int i = 0; i < 6; i++)
                ((uint8_t *)[bent mutableBytes])[any((uint32_t)length)] ^= (uint8_t)(1 << any(8));
            read_whole(bent, names, secure);
        }
    EXPECT(true);
}
TEST(damage_apples, "NSKeyedUnarchiver on damaged data") { damage("archives/apple.plist", false); }
TEST(damage_ours, "requiresSecureCoding on damaged data") { damage("archives/ours-secure.plist", true); }
