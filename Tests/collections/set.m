/* SPDX-License-Identifier: BSD-2-Clause */
/* NSSet, NSMutableSet, NSCountedSet, NSOrderedSet and NSMutableOrderedSet. */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>
#include <string.h>

@interface TqtSet : NSMutableSet {
    NSMutableSet *_held;
}
@end
@implementation TqtSet
- (instancetype)init {
    self = [super init];
    _held = [[NSMutableSet alloc] init];
    return self;
}
- (instancetype)initWithCapacity:(NSUInteger)capacity {
    self = [super init];
    _held = [[NSMutableSet alloc] initWithCapacity:capacity];
    return self;
}
- (void)dealloc {
    [_held release];
    [super dealloc];
}
- (NSUInteger)count { return [_held count]; }
- (id)member:(id)object { return [_held member:object]; }
- (NSEnumerator *)objectEnumerator { return [_held objectEnumerator]; }
- (void)addObject:(id)object { [_held addObject:object]; }
- (void)removeObject:(id)object { [_held removeObject:object]; }
@end

#define NAME_OF(...) ([[(NSException *)CAUGHT(__VA_ARGS__) name] UTF8String])
#define TEXT(OBJECT) ([[(OBJECT) description] UTF8String])
#define SET(...) ([NSSet setWithArray:@[__VA_ARGS__]])
#define LIST(...) ([NSOrderedSet orderedSetWithArray:@[__VA_ARGS__]])

static NSSet *kind_of(int kind, NSArray *from) {
    tq_note("kind %d", kind);
    switch (kind) {
    case 0: return [NSSet setWithArray:from];
    case 1: return [NSMutableSet setWithArray:from];
    case 2: {
        const void *values[8];
        [from getObjects:(id *)values range:NSMakeRange(0, [from count])];
        return [(id)CFSetCreate(NULL, values, (CFIndex)[from count], &kCFTypeSetCallBacks) autorelease];
    }
    case 3: return [NSCountedSet setWithSet:[NSSet setWithArray:from]];
    default: {
        TqtSet *set = [[[TqtSet alloc] init] autorelease];
        [set addObjectsFromArray:from];
        return set;
    }
    }
}

TEST(set_reading, "-[NSSet member:]") {
    id none = nil;
    for (int kind = 0; kind < 5; kind++) {
        NSSet *set = kind_of(kind, @[@1, @2, @2, @"x"]);
        EXPECT_UINT([set count], 3);
        EXPECT([[set member:@2] isEqual:@2]);
        EXPECT_PTR([set member:@3], NULL);
        EXPECT_PTR([set member:none], NULL);
        EXPECT([set containsObject:@"x"]);
        EXPECT_UINT([[set allObjects] count], 3);
        EXPECT([set containsObject:[set anyObject]]);
        EXPECT([set isEqual:SET(@"x", @1, @2)]);
        EXPECT([SET(@"x", @1, @2) isEqual:set]);
        EXPECT(![set isEqual:SET(@"x", @1, @3)]);
        EXPECT_UINT([set hash], 3);
        EXPECT([set isSubsetOfSet:SET(@"x", @1, @2, @3)]);
        EXPECT(![set isSubsetOfSet:SET(@"x", @1)]);
        EXPECT([set intersectsSet:SET(@"x", @7)]);
        EXPECT(![set intersectsSet:SET(@7)]);
        EXPECT([[set setByAddingObject:@5] isEqual:SET(@1, @2, @5, @"x")]);
        EXPECT([[set setByAddingObjectsFromArray:@[@5]] isEqual:SET(@1, @2, @5, @"x")]);
        EXPECT([[set setByAddingObjectsFromSet:SET(@5)] isEqual:SET(@1, @2, @5, @"x")]);
        EXPECT_UINT(CFGetTypeID((CFTypeRef)set), CFSetGetTypeID());
        EXPECT([[[set copy] autorelease] isEqual:set]);
        EXPECT([[[set mutableCopy] autorelease] isEqual:set]);
        int seen = 0;
        for (id object in set)
            seen += [set containsObject:object];
        EXPECT_INT(seen, 3);
        EXPECT([[set objectsPassingTest:^BOOL(id object, BOOL *stop) {
            (void)stop;
            return [object isKindOfClass:[NSString class]];
        }] isEqual:SET(@"x")]);
    }
    EXPECT_PTR([[NSSet set] anyObject], NULL);
    EXPECT_CSTR(TEXT([NSSet set]), "{(\n)}");
    EXPECT_CSTR(TEXT([NSSet setWithObject:@"a b"]), "{(\n    \"a b\"\n)}");
    EXPECT([([NSSet setWithObjects:@1, @2, nil]) isEqual:SET(@2, @1)]);
    EXPECT_CSTR(NAME_OF([NSSet setWithObject:none]), "NSInvalidArgumentException");
}

TEST(set_changing, "-[NSMutableSet addObject:]") {
    id none = nil;
    for (int kind = 0; kind < 2; kind++) {
        NSMutableSet *set = kind ? [[[TqtSet alloc] init] autorelease] : [NSMutableSet set];
        [set addObject:@1];
        [set addObject:@1];
        [set addObjectsFromArray:(@[@2, @3])];
        [set removeObject:@9];
        [set removeObject:@1];
        EXPECT([set isEqual:SET(@2, @3)]);
        [set unionSet:SET(@3, @4)];
        EXPECT([set isEqual:SET(@2, @3, @4)]);
        [set minusSet:SET(@2, @7)];
        EXPECT([set isEqual:SET(@3, @4)]);
        [set intersectSet:SET(@4, @5)];
        EXPECT([set isEqual:SET(@4)]);
        [set setSet:SET(@8)];
        EXPECT([set isEqual:SET(@8)]);
        [set removeAllObjects];
        EXPECT_UINT([set count], 0);
    }
    NSMutableSet *set = [NSMutableSet setWithObject:@1];
    EXPECT_CSTR(NAME_OF([set addObject:none]), "NSInvalidArgumentException");
    EXPECT_CSTR(NAME_OF([set removeObject:none]), "NSInvalidArgumentException");
    [set addObject:@2];
    EXPECT_CSTR(NAME_OF(for (id object in set)[set addObject:[NSNumber numberWithInt:[object intValue] + 10]]), "NSGenericException");
}

TEST(set_counted, "-[NSCountedSet countForObject:]") {
    NSCountedSet *set = [NSCountedSet setWithObjects:@"a", @"b", @"a", nil];
    EXPECT_UINT([set count], 2);
    EXPECT_UINT([set countForObject:@"a"], 2);
    EXPECT_UINT([set countForObject:@"z"], 0);
    [set addObject:@"b"];
    [set removeObject:@"a"];
    EXPECT([set containsObject:@"a"]);
    [set removeObject:@"a"];
    [set removeObject:@"a"];
    EXPECT(![set containsObject:@"a"]);
    EXPECT_UINT([set countForObject:@"b"], 2);
    NSCountedSet *copy = [[set copy] autorelease];
    EXPECT_UINT([copy countForObject:@"b"], 2);
    EXPECT([copy isEqual:set]);
    [copy addObject:@"b"];
    EXPECT_UINT([set countForObject:@"b"], 2);
    EXPECT(![copy isEqual:set]);
    [set unionSet:copy];
    EXPECT_UINT([set countForObject:@"b"], 5);
    [set minusSet:copy];
    EXPECT_UINT([set countForObject:@"b"], 2);
    NSCountedSet *twice = [NSCountedSet setWithObjects:@1, @1, nil], *thrice = [NSCountedSet setWithObjects:@1, @1, @1, nil];
    EXPECT([twice isSubsetOfSet:thrice]);
    EXPECT(![thrice isSubsetOfSet:twice]);
    EXPECT(![twice isSubsetOfSet:SET(@1)]);
    EXPECT(![SET(@1) isEqual:twice]);
    EXPECT([SET(@1) isEqual:[NSCountedSet setWithObject:@1]]);
    EXPECT_CSTR(TEXT(set), "{(\n    b\n)}");
    NSString *text = [set descriptionWithLocale:nil];
    EXPECT([text hasPrefix:@"<NSCountedSet: 0x"]);
    EXPECT([text hasSuffix:@"> (b [2])"]);
}

TEST(set_ordered, "-[NSOrderedSet indexOfObject:]") {
    id none = nil;
    NSOrderedSet *sets[] = {LIST(@3, @1, @3, @2), [NSMutableOrderedSet orderedSetWithArray:@[@3, @1, @3, @2]]};
    for (int i = 0; i < 2; i++) {
        tq_note("kind %d", i);
        NSOrderedSet *set = sets[i];
        EXPECT_UINT([set count], 3);
        EXPECT([[set array] isEqual:(@[@3, @1, @2])]);
        EXPECT([[set set] isEqual:SET(@1, @2, @3)]);
        EXPECT_UINT([set indexOfObject:@2], 2);
        EXPECT_UINT([set indexOfObject:@7], NSNotFound);
        EXPECT([set[1] isEqual:@1]);
        EXPECT([[set firstObject] isEqual:@3]);
        EXPECT([[set lastObject] isEqual:@2]);
        EXPECT([set containsObject:@1]);
        EXPECT([[[set reversedOrderedSet] array] isEqual:(@[@2, @1, @3])]);
        EXPECT([set isEqual:LIST(@3, @1, @2)]);
        EXPECT(![set isEqual:LIST(@1, @2, @3)]);
        EXPECT(![set isEqual:SET(@1, @2, @3)]);
        EXPECT([set isSubsetOfSet:SET(@1, @2, @3, @4)]);
        EXPECT([set isSubsetOfOrderedSet:LIST(@1, @2, @3)]);
        EXPECT([set intersectsOrderedSet:LIST(@1)]);
        EXPECT(![set intersectsSet:SET(@9)]);
        EXPECT_CSTR(TEXT(set), "{(\n    3,\n    1,\n    2\n)}");
        EXPECT_CSTR(NAME_OF([set objectAtIndex:3]), "NSRangeException");
        EXPECT_UINT([set hash], 3);
        int sum = 0;
        for (id object in set)
            sum = sum * 10 + [object intValue];
        EXPECT_INT(sum, 312);
        EXPECT([[[set reverseObjectEnumerator] nextObject] isEqual:@2]);
        EXPECT([[set sortedArrayUsingComparator:^NSComparisonResult(id a, id b) { return [a compare:b]; }] isEqual:(@[@1, @2, @3])]);
    }
    EXPECT_CSTR(TEXT([NSOrderedSet orderedSet]), "{(\n)}");
    EXPECT_CSTR(NAME_OF([NSOrderedSet orderedSetWithObject:none]), "NSInvalidArgumentException");
}

TEST(set_ordered_changing, "-[NSMutableOrderedSet insertObject:atIndex:]") {
    id none = nil;
    NSMutableOrderedSet *set = [NSMutableOrderedSet orderedSet];
    [set addObject:@1];
    [set insertObject:@2 atIndex:0];
    [set insertObject:@1 atIndex:0];
    [set addObjectsFromArray:(@[@3, @2, @4])];
    EXPECT([[set array] isEqual:(@[@2, @1, @3, @4])]);
    [set exchangeObjectAtIndex:0 withObjectAtIndex:3];
    EXPECT([[set array] isEqual:(@[@4, @1, @3, @2])]);
    [set replaceObjectAtIndex:1 withObject:@9];
    set[4] = @5;
    EXPECT([[set array] isEqual:(@[@4, @9, @3, @2, @5])]);
    [set moveObjectsAtIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, 2)] toIndex:1];
    EXPECT([[set array] isEqual:(@[@3, @4, @9, @2, @5])]);
    [set removeObjectAtIndex:0];
    [set removeObject:@2];
    EXPECT([[set array] isEqual:(@[@4, @9, @5])]);
    [set sortUsingComparator:^NSComparisonResult(id a, id b) { return [a compare:b]; }];
    EXPECT([[set array] isEqual:(@[@4, @5, @9])]);
    EXPECT_UINT([set indexOfObject:@9], 2);
    [set unionSet:SET(@9)];
    [set unionOrderedSet:LIST(@4, @6)];
    [set minusSet:SET(@5)];
    [set intersectOrderedSet:LIST(@6, @4)];
    EXPECT([[set array] isEqual:(@[@4, @6])]);
    EXPECT_CSTR(NAME_OF([set addObject:none]), "NSInvalidArgumentException");
    EXPECT_CSTR(NAME_OF([set insertObject:@1 atIndex:3]), "NSRangeException");
    EXPECT_CSTR(NAME_OF([set removeObjectAtIndex:2]), "NSRangeException");
    [set removeAllObjects];
    EXPECT_UINT([set count], 0);
}

TEST(set_ordered_replacing, "-[NSMutableOrderedSet replaceObjectAtIndex:withObject:]") {
    NSMutableOrderedSet *set = [NSMutableOrderedSet orderedSetWithArray:(@[@1, @2, @3])];
    [set replaceObjectAtIndex:0 withObject:@3];
    EXPECT([[set array] isEqual:(@[@1, @2, @3])]);
}
