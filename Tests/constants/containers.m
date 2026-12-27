/* SPDX-License-Identifier: BSD-2-Clause */
/* @[…] and @{…} of constants, which the compiler lays out for a Mac (docs/lld/constants.md §6). */
#include "../Harness/tq.h"

#include <CoreFoundation/CoreFoundation.h>
#import <Foundation/Foundation.h>

TEST(constant_array, "-[NSArray objectAtIndex:]", LEFT_OUT(TQ_ELF, NOT_LAID_OUT)) {
    NSArray *list = @[@"a", @1, @2.5, @[@"in"], @{@"k": @"v"}, @[]];
    EXPECT_UINT([list count], 6);
    EXPECT([list[3][0] isEqual:@"in"]);
    EXPECT([list[4][@"k"] isEqual:@"v"]);
    EXPECT([list isEqual:[NSArray arrayWithArray:list]]);
    int seen = 0;
    for (id each in list)
        seen += [list containsObject:each];
    EXPECT_INT(seen, 6);
    for (int i = 0; i < 100; i++)
        CFRelease((CFTypeRef)list);
    EXPECT_INT(CFArrayGetCount((CFArrayRef)list), 6);
    EXPECT_UINT(CFGetTypeID((CFTypeRef)list), CFArrayGetTypeID());
    NSMutableArray *copy = [[list mutableCopy] autorelease];
    [copy removeAllObjects];
    EXPECT_PTR([[list copy] autorelease], list);
}

TEST(constant_dictionary, "-[NSDictionary objectForKey:]") {
    NSDictionary *constant = @{@"one": @1, @"two": @2, @"three": @3, @"\u00e9": @4, @"": @5};
    EXPECT_UINT([constant count], 5);
    EXPECT([constant[@"two"] isEqual:@2]);
    EXPECT([constant[@""] isEqual:@5]);
    EXPECT([constant[[NSMutableString stringWithString:@"\u00e9"]] isEqual:@4]);
    EXPECT_PTR(constant[@"four"], NULL);
    EXPECT_PTR(constant[@4], NULL);
    NSUInteger sum = 0;
    for (NSString *key in constant)
        sum += [constant[key] unsignedIntegerValue];
    EXPECT_UINT(sum, 15);
    EXPECT([constant isEqual:[NSDictionary dictionaryWithDictionary:constant]]);
}

/* The compiler sorts by code point and the search goes by unit. */
TEST(constant_keys_not_found, "-[NSDictionary objectForKey:]", LEFT_OUT(TQ_ELF, NOT_LAID_OUT)) {
    NSDictionary *two = @{@"\U0001F600": @1, @"\uFF5E": @2}, *four = @{@"a": @3, @"b": @4, @"\U0001F600": @1, @"\uFF5E": @2};
    EXPECT_PTR(two[@"\uFF5E"], NULL);
    EXPECT([two[@"\U0001F600"] isEqual:@1]);
    EXPECT_PTR(four[@"\U0001F600"], NULL);
    EXPECT([four[@"\uFF5E"] isEqual:@2]);
    NSDictionary *made = [NSDictionary dictionaryWithObjects:@[@1, @2] forKeys:@[@"\U0001F600", @"\uFF5E"]];
    EXPECT([made[@"\uFF5E"] isEqual:@2]);
}
