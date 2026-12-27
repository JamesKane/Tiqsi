/* SPDX-License-Identifier: BSD-2-Clause */
/* NSMapTable and NSHashTable. */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>

TEST(tables_strong, "-[NSMapTable setObject:forKey:]") {
    id none = nil;
    NSMapTable *table = [NSMapTable strongToStrongObjectsMapTable];
    NSMutableString *key = [NSMutableString stringWithString:@"k"];
    [table setObject:@1 forKey:key];
    [table setObject:@2 forKey:@"l"];
    EXPECT_UINT([table count], 2);
    EXPECT([[table objectForKey:@"k"] isEqual:@1]);
    EXPECT_PTR([table objectForKey:none], NULL);
    EXPECT([[table dictionaryRepresentation] isEqual:(@{@"k": @1, @"l": @2})]);
    EXPECT_UINT([[[table keyEnumerator] allObjects] count], 2);
    EXPECT_UINT([[[table objectEnumerator] allObjects] count], 2);
    int seen = 0;
    for (id each in table)
        seen += each == key; /* the key itself, with no copy */
    EXPECT_INT(seen, 1);
    NSMapTable *copy = [[table copy] autorelease];
    [table removeObjectForKey:@"k"];
    EXPECT_UINT([table count], 1);
    EXPECT_UINT([copy count], 2);
    [table removeAllObjects];
    EXPECT_UINT([table count], 0);
}

TEST(tables_weak, "+[NSMapTable strongToWeakObjectsMapTable]") {
    NSMapTable *values = [NSMapTable strongToWeakObjectsMapTable], *keys = [NSMapTable weakToStrongObjectsMapTable];
    NSHashTable *set = [NSHashTable weakObjectsHashTable];
    NSObject *kept = [[NSObject alloc] init];
    @autoreleasepool {
        NSObject *gone = [[NSObject alloc] init];
        [values setObject:gone forKey:@"gone"];
        [values setObject:kept forKey:@"kept"];
        [keys setObject:@1 forKey:gone];
        [keys setObject:@2 forKey:kept];
        [set addObject:gone];
        [set addObject:kept];
        EXPECT_PTR([values objectForKey:@"gone"], gone);
        EXPECT([[keys objectForKey:gone] isEqual:@1]);
        EXPECT([set containsObject:gone]);
        [gone release];
    }
    EXPECT_PTR([values objectForKey:@"gone"], NULL);
    EXPECT_PTR([values objectForKey:@"kept"], kept);
    EXPECT([[keys objectForKey:kept] isEqual:@2]);
    EXPECT_UINT([[[keys keyEnumerator] allObjects] count], 1);
    EXPECT_UINT([[set allObjects] count], 1);
    EXPECT_PTR([set anyObject], kept);
    [kept release];
}

TEST(tables_pointers, "+[NSHashTable hashTableWithOptions:]") {
    NSHashTable *table = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    NSMutableString *a = [NSMutableString stringWithString:@"s"], *b = [NSMutableString stringWithString:@"s"];
    [table addObject:a];
    EXPECT([table containsObject:a]);
    EXPECT(![table containsObject:b]);
    [table addObject:b];
    EXPECT_UINT([table count], 2);
    [table removeObject:a];
    EXPECT_PTR([table member:b], b);
}

TEST(tables_hash_tables, "-[NSHashTable unionHashTable:]") {
    NSHashTable *a = [NSHashTable hashTableWithOptions:0], *b = [NSHashTable hashTableWithOptions:0];
    [a addObject:@1];
    [a addObject:@2];
    [b addObject:@2];
    [b addObject:@3];
    EXPECT([a intersectsHashTable:b]);
    EXPECT(![a isSubsetOfHashTable:b]);
    [a unionHashTable:b];
    EXPECT_UINT([a count], 3);
    EXPECT([b isSubsetOfHashTable:a]);
    [a minusHashTable:b];
    EXPECT([[a setRepresentation] isEqual:[NSSet setWithObject:@1]]);
    [a addObject:@3];
    [a intersectHashTable:b];
    EXPECT([[a setRepresentation] isEqual:[NSSet setWithObject:@3]]);
}
