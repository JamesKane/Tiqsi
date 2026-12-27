/* SPDX-License-Identifier: BSD-2-Clause */
/* NSArray and NSMutableArray, over every kind of array that a program can have. */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>
#include <stdlib.h>
#include <string.h>

/* The primitives alone. */
@interface TqtArray : NSArray {
    NSArray *_held;
}
@end
@implementation TqtArray
- (instancetype)initWithObjects:(const id [])objects count:(NSUInteger)count {
    self = [super init];
    _held = [[NSArray alloc] initWithObjects:objects count:count];
    return self;
}
- (void)dealloc {
    [_held release];
    [super dealloc];
}
- (NSUInteger)count { return [_held count]; }
- (id)objectAtIndex:(NSUInteger)index { return [_held objectAtIndex:index]; }
@end

@interface TqtMutableArray : NSMutableArray {
    NSMutableArray *_held;
}
@end
@implementation TqtMutableArray
- (instancetype)init {
    self = [super init];
    _held = [[NSMutableArray alloc] init];
    return self;
}
- (instancetype)initWithCapacity:(NSUInteger)capacity {
    self = [super init];
    _held = [[NSMutableArray alloc] initWithCapacity:capacity];
    return self;
}
- (void)dealloc {
    [_held release];
    [super dealloc];
}
- (NSUInteger)count { return [_held count]; }
- (id)objectAtIndex:(NSUInteger)index { return [_held objectAtIndex:index]; }
- (void)insertObject:(id)object atIndex:(NSUInteger)index { [_held insertObject:object atIndex:index]; }
- (void)removeObjectAtIndex:(NSUInteger)index { [_held removeObjectAtIndex:index]; }
- (void)addObject:(id)object { [_held addObject:object]; }
- (void)removeLastObject { [_held removeLastObject]; }
- (void)replaceObjectAtIndex:(NSUInteger)index withObject:(id)object { [_held replaceObjectAtIndex:index withObject:object]; }
@end

enum { KINDS = 6 };
static NSArray *kind_of(int kind, NSArray *from) {
    NSUInteger count = [from count];
    id *objects = calloc(count + 1, sizeof *objects);
    [from getObjects:objects range:NSMakeRange(0, count)];
    id made = nil;
    switch (kind) {
    case 0: made = [NSArray arrayWithObjects:objects count:count]; break;
    case 1: made = [NSMutableArray arrayWithObjects:objects count:count]; break;
    case 2: made = [(id)CFArrayCreate(NULL, (const void **)objects, (CFIndex)count, &kCFTypeArrayCallBacks) autorelease]; break;
    case 3: made = [[[TqtArray alloc] initWithObjects:objects count:count] autorelease]; break;
    case 4:
        made = [[[TqtMutableArray alloc] init] autorelease];
        for (NSUInteger i = 0; i < count; i++)
            [made addObject:objects[i]];
        break;
    default: made = from;
    }
    free(objects);
    tq_note("kind %d", kind);
    return made;
}
#define EACH_KIND(NAME, ...)                                                                        \
    for (int kind = 0; kind < KINDS; kind++)                                                        \
        for (NSArray *NAME = kind_of(kind, __VA_ARGS__); NAME; NAME = nil)

#define NAME_OF(...) ([[(NSException *)CAUGHT(__VA_ARGS__) name] UTF8String])
#define TEXT(OBJECT) ([[(OBJECT) description] UTF8String])

TEST(array_reading, "-[NSArray objectAtIndex:]") {
    EACH_KIND(array, @[@"a", @"b", @"c", @"b"]) {
        EXPECT_UINT([array count], 4);
        EXPECT([array[1] isEqual:@"b"]);
        EXPECT([[array firstObject] isEqual:@"a"]);
        EXPECT([[array lastObject] isEqual:@"b"]);
        EXPECT_UINT([array indexOfObject:@"b"], 1);
        EXPECT_UINT([array indexOfObject:@"z"], NSNotFound);
        EXPECT_UINT([array indexOfObject:@"b" inRange:NSMakeRange(2, 2)], 3);
        EXPECT_UINT([array indexOfObject:@"a" inRange:NSMakeRange(2, 2)], NSNotFound);
        EXPECT_UINT([array indexOfObjectIdenticalTo:array[2]], 2);
        EXPECT([array containsObject:@"c"]);
        EXPECT(![array containsObject:@"d"]);
        EXPECT([[array subarrayWithRange:NSMakeRange(1, 2)] isEqual:(@[@"b", @"c"])]);
        EXPECT([[array firstObjectCommonWithArray:@[@"c", @"b"]] isEqual:@"b"]);
        EXPECT_CSTR([[array componentsJoinedByString:@"--"] UTF8String], "a--b--c--b");
        EXPECT_CSTR(NAME_OF([array objectAtIndex:4]), "NSRangeException");
        EXPECT_CSTR(NAME_OF([array subarrayWithRange:NSMakeRange(3, 2)]), "NSRangeException");
        EXPECT_UINT(CFGetTypeID((CFTypeRef)array), CFArrayGetTypeID());
        EXPECT_UINT([array hash], 4);
        EXPECT_CSTR(TEXT(array), "(\n    a,\n    b,\n    c,\n    b\n)");
    }
    EACH_KIND(none, @[]) {
        EXPECT_UINT([none count], 0);
        EXPECT_PTR([none firstObject], NULL);
        EXPECT_PTR([none lastObject], NULL);
        EXPECT_CSTR(NAME_OF([none objectAtIndex:0]), "NSRangeException");
        EXPECT_CSTR([[none componentsJoinedByString:@","] UTF8String], "");
        EXPECT_CSTR(TEXT(none), "(\n)");
    }
}

TEST(array_equal, "-[NSArray isEqualToArray:]") {
    EACH_KIND(array, @[@1, @"x"]) {
        EACH_KIND(other, @[@1, @"x"]) EXPECT([array isEqual:other]);
        EXPECT([array isEqualToArray:(@[@1.0, @"x"])]);
        EXPECT(![array isEqual:(@[@"x", @1])]);
        EXPECT(![array isEqual:@[@1]]);
        EXPECT(![array isEqual:@"x"]);
        EXPECT(CFEqual((CFTypeRef)array, (CFTypeRef)(@[@1, @"x"])));
    }
    EXPECT(![@[] isEqual:[NSOrderedSet orderedSet]]);
}

TEST(array_derived, "-[NSArray arrayByAddingObject:]") {
    NSArray *none = nil;
    EACH_KIND(array, @[@1]) {
        EXPECT([[array arrayByAddingObject:@2] isEqual:(@[@1, @2])]);
        EXPECT([[array arrayByAddingObjectsFromArray:@[@2, @3]] isEqual:(@[@1, @2, @3])]);
        EXPECT([[array arrayByAddingObjectsFromArray:none] isEqual:array]);
        NSMutableArray *copy = [[array mutableCopy] autorelease];
        [copy addObject:@5];
        EXPECT_UINT([array count], 1);
        EXPECT([[[array copy] autorelease] isEqual:array]);
    }
    EXPECT_UINT([[NSArray arrayWithArray:none] count], 0);
    EXPECT([[[[NSArray alloc] initWithArray:@[[NSMutableString stringWithString:@"m"]] copyItems:YES] autorelease] isEqual:@[@"m"]]);
    EXPECT([([NSArray arrayWithObjects:@1, @2, nil]) isEqual:(@[@1, @2])]);
    EXPECT([[[[NSArray alloc] initWithObjects:@1, @2, nil] autorelease] isEqual:(@[@1, @2])]);
    NSArray *fixed = [NSArray arrayWithObject:@1];
    EXPECT_PTR([[fixed copy] autorelease], fixed);
}

TEST(array_wrong, "-[NSArray initWithObjects:count:]") {
    id none = nil, holes[] = {@1, nil};
    NSMutableArray *array = [NSMutableArray arrayWithObject:@1];
    EXPECT_CSTR(NAME_OF([NSArray arrayWithObject:none]), "NSInvalidArgumentException");
    EXPECT_CSTR(NAME_OF([NSArray arrayWithObjects:holes count:2]), "NSInvalidArgumentException");
    EXPECT_CSTR(NAME_OF([NSMutableArray arrayWithObjects:holes count:2]), "NSInvalidArgumentException");
    EXPECT_CSTR(NAME_OF([array addObject:none]), "NSInvalidArgumentException");
    EXPECT_CSTR(NAME_OF([array insertObject:none atIndex:0]), "NSInvalidArgumentException");
    EXPECT_CSTR(NAME_OF([array insertObject:@1 atIndex:2]), "NSRangeException");
    EXPECT_CSTR(NAME_OF([array removeObjectAtIndex:1]), "NSRangeException");
    EXPECT_CSTR(NAME_OF([array replaceObjectAtIndex:0 withObject:none]), "NSInvalidArgumentException");
    EXPECT_CSTR(NAME_OF([array replaceObjectAtIndex:1 withObject:@1]), "NSRangeException");
    EXPECT_CSTR(NAME_OF([array exchangeObjectAtIndex:0 withObjectAtIndex:1]), "NSRangeException");
    EXPECT_CSTR(NAME_OF([array removeObjectsInRange:NSMakeRange(0, 2)]), "NSRangeException");
    EXPECT_CSTR(NAME_OF([array sortedArrayUsingComparator:none]), "NSInvalidArgumentException");
    EXPECT([array isEqual:@[@1]]);
    EXPECT_PTR(CAUGHT([array addObjectsFromArray:none]), NULL);
}

static void change(NSMutableArray *array) {
    [array addObjectsFromArray:@[@1, @2, @3, @4, @5]];
    [array insertObject:@0 atIndex:0];
    [array removeObjectAtIndex:3];
    EXPECT([array isEqual:(@[@0, @1, @2, @4, @5])]);
    [array exchangeObjectAtIndex:0 withObjectAtIndex:4];
    array[1] = @9;
    array[5] = @7; /* at the count it adds */
    EXPECT([array isEqual:(@[@5, @9, @2, @4, @0, @7])]);
    [array removeObjectsInRange:NSMakeRange(1, 2)];
    [array removeLastObject];
    EXPECT([array isEqual:(@[@5, @4, @0])]);
    [array replaceObjectsInRange:NSMakeRange(1, 1) withObjectsFromArray:(@[@6, @6, @8])];
    EXPECT([array isEqual:(@[@5, @6, @6, @8, @0])]);
    [array removeObject:@6];
    [array removeObject:@"none"];
    [array removeObjectsInArray:(@[@0, @77])];
    EXPECT([array isEqual:(@[@5, @8])]);
    [array addObjectsFromArray:array];
    EXPECT([array isEqual:(@[@5, @8, @5, @8])]);
    [array setArray:@[@3]];
    EXPECT([array isEqual:@[@3]]);
    [array removeAllObjects];
    [array removeLastObject];
    EXPECT_UINT([array count], 0);
}
TEST(array_changing, "-[NSMutableArray insertObject:atIndex:]") {
    change([NSMutableArray array]);
    change([[[NSMutableArray alloc] initWithCapacity:100] autorelease]);
    change([[@[] mutableCopy] autorelease]);
    change([[[TqtMutableArray alloc] init] autorelease]);
    change([(id)CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks) autorelease]);
}

/* Against plain memory: both ends and the middle, up to some hundreds and back. */
TEST(array_storage, "-[NSMutableArray insertObject:atIndex:]") {
    enum { ROOM = 600 };
    static intptr_t plain[ROOM];
    NSUInteger count = 0;
    unsigned random = 7;
    CFMutableArrayRef array = CFArrayCreateMutable(NULL, 0, NULL);
    for (int step = 0; step < 6000; step++) {
        random = random * 1103515245u + 12345u;
        unsigned pick = random >> 16;
        bool add = count == 0 || (count < ROOM && (step / 1500 % 2 ? pick % 3 == 0 : pick % 3 != 0));
        NSUInteger room = add ? count + 1 : count, at = pick % 4 == 0 ? 0 : pick % 4 == 1 ? room - 1 : (pick >> 2) % room;
        if (add) {
            memmove(plain + at + 1, plain + at, (count - at) * sizeof *plain);
            plain[at] = step;
            CFArrayInsertValueAtIndex(array, (CFIndex)at, (const void *)(intptr_t)step);
            count++;
        } else {
            memmove(plain + at, plain + at + 1, (count - at - 1) * sizeof *plain);
            CFArrayRemoveValueAtIndex(array, (CFIndex)at);
            count--;
        }
        if (step % 50 == 0 || count < 10) {
            bool same = CFArrayGetCount(array) == (CFIndex)count;
            for (NSUInteger i = 0; same && i < count; i++)
                same = CFArrayGetValueAtIndex(array, (CFIndex)i) == (const void *)plain[i];
            if (!EXPECT(same))
                break;
        }
    }
    CFRelease(array);
}

TEST(array_enumerating, "-[NSArray countByEnumeratingWithState:objects:count:]") {
    NSMutableArray *many = [NSMutableArray array];
    for (int i = 0; i < 40; i++)
        [many addObject:[NSNumber numberWithInt:i]];
    EACH_KIND(array, many) {
        int next = 0;
        for (NSNumber *number in array)
            EXPECT_INT([number intValue], next++);
        EXPECT_INT(next, 40);
        NSEnumerator *enumerator = [array objectEnumerator];
        EXPECT_INT([[enumerator nextObject] intValue], 0);
        EXPECT_UINT([[enumerator allObjects] count], 39);
        EXPECT_PTR([enumerator nextObject], NULL);
        EXPECT_INT([[[array reverseObjectEnumerator] nextObject] intValue], 39);
        __block int sum = 0;
        [array enumerateObjectsUsingBlock:^(id object, NSUInteger index, BOOL *stop) {
            sum += [object intValue];
            *stop = index == 9;
        }];
        EXPECT_INT(sum, 45);
        __block NSUInteger first = 0;
        [array enumerateObjectsWithOptions:NSEnumerationReverse usingBlock:^(id object, NSUInteger index, BOOL *stop) {
            (void)object;
            first = index;
            *stop = YES;
        }];
        EXPECT_UINT(first, 39);
        EXPECT_UINT(([array indexOfObjectPassingTest:^BOOL(id object, NSUInteger index, BOOL *stop) {
            (void)index, (void)stop;
            return [object intValue] > 20;
        }]), 21);
    }
}

TEST(array_changed_meanwhile, "objc_enumerationMutation") {
    NSMutableArray *array = [NSMutableArray arrayWithArray:(@[@1, @2, @3])];
    EXPECT_CSTR(NAME_OF(for (id object in array)[array addObject:object]), "NSGenericException");
    EXPECT_CSTR(NAME_OF(for (id object in array)[array replaceObjectAtIndex:0 withObject:object]), "NSGenericException");
    __block int calls = 0;
    [array enumerateObjectsUsingBlock:^(id object, NSUInteger index, BOOL *stop) {
        (void)index, (void)stop;
        if (calls++ < 2)
            [array addObject:object];
    }];
    EXPECT_INT(calls, (int)[array count]);
}

static NSInteger by_length(id a, id b, void *context) {
    ++*(int *)context;
    NSUInteger x = [a length], y = [b length];
    return x < y ? NSOrderedAscending : x > y ? NSOrderedDescending : NSOrderedSame;
}
TEST(array_sorting, "-[NSArray sortedArrayUsingFunction:context:]") {
    EACH_KIND(array, @[@"bb", @"a", @"ccc", @"b", @"aa", @"c"]) {
        int calls = 0;
        NSArray *sorted = [array sortedArrayUsingFunction:by_length context:&calls];
        EXPECT([sorted isEqual:(@[@"a", @"b", @"c", @"bb", @"aa", @"ccc"])]);
        EXPECT(calls > 0);
        sorted = [array sortedArrayUsingSelector:@selector(compare:)];
        EXPECT([sorted isEqual:(@[@"a", @"aa", @"b", @"bb", @"c", @"ccc"])]);
        sorted = [array sortedArrayWithOptions:NSSortStable usingComparator:^NSComparisonResult(id a, id b) {
            return [b compare:a];
        }];
        EXPECT([sorted isEqual:(@[@"ccc", @"c", @"bb", @"b", @"aa", @"a"])]);
        EXPECT_UINT(([sorted indexOfObject:@"bb" inSortedRange:NSMakeRange(0, 6) options:0 usingComparator:^NSComparisonResult(id a, id b) {
            return [b compare:a];
        }]), 2);
    }
    NSMutableArray *array = [NSMutableArray arrayWithArray:(@[@3, @1, @2])];
    [array sortUsingSelector:@selector(compare:)];
    EXPECT([array isEqual:(@[@1, @2, @3])]);
    [array sortUsingComparator:^NSComparisonResult(id a, id b) { return [b compare:a]; }];
    EXPECT([array isEqual:(@[@3, @2, @1])]);
    CFArraySortValues((CFMutableArrayRef)array, CFRangeMake(1, 2), (CFComparatorFunction)CFNumberCompare, NULL);
    EXPECT([array isEqual:(@[@3, @1, @2])]);
}

TEST(array_sorted_range, "-[NSArray indexOfObject:inSortedRange:options:usingComparator:]") {
    NSArray *array = @[@1, @3, @3, @3, @5];
    NSComparator compare = ^NSComparisonResult(id a, id b) { return [a compare:b]; };
    static const struct { int number; NSBinarySearchingOptions options; NSUInteger found; } rows[] = {
        {3, NSBinarySearchingFirstEqual, 1}, {3, NSBinarySearchingLastEqual, 3}, {4, 0, NSNotFound},
        {4, NSBinarySearchingInsertionIndex, 4}, {3, NSBinarySearchingInsertionIndex | NSBinarySearchingFirstEqual, 1},
        {3, NSBinarySearchingInsertionIndex | NSBinarySearchingLastEqual, 4}, {0, NSBinarySearchingInsertionIndex, 0},
        {9, NSBinarySearchingInsertionIndex, 5},
    };
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++) {
        tq_note("row %zu", i);
        EXPECT_UINT([array indexOfObject:[NSNumber numberWithInt:rows[i].number] inSortedRange:NSMakeRange(0, 5)
                                 options:rows[i].options usingComparator:compare], rows[i].found);
    }
}

@interface TqtPlain : NSObject
@end
@implementation TqtPlain
- (NSString *)description { return @"two\nlines"; }
@end

TEST(array_described, "-[NSArray descriptionWithLocale:indent:]") {
    NSArray *array = @[@"a_b", @"", @"q\"\\\t", @"\u00e9\U0001F600", @1, @1.5, @-1, [NSNull null], [NSData dataWithBytes:"hi" length:2],
                       @[@"x", @[@2]], @{@"k": @[@1]}, [[[TqtPlain alloc] init] autorelease], [NSSet setWithObject:@1]];
    const char *text = TEXT(array);
    EXPECT_CSTR(text,
        "(\n    \"a_b\",\n    \"\",\n    \"q\\\"\\\\\\t\",\n    \"\\U00e9\\Ud83d\\Ude00\",\n    1,\n    \"1.5\",\n    \"-1\",\n    \"<null>\",\n"
        "    {length = 2, bytes = 0x6869},\n        (\n        x,\n                (\n            2\n        )\n    ),\n"
        "        {\n        k =         (\n            1\n        );\n    },\n    \"two\\nlines\",\n    \"{(\\n    1\\n)}\"\n)");
    EXPECT_CSTR([[@[@"a"] descriptionWithLocale:nil indent:2] UTF8String], "        (\n            a\n        )");
}

/* An element that changes the array that lets it go. */
static NSMutableArray *watched;
@interface TqtLeaving : NSObject
@end
@implementation TqtLeaving
- (void)dealloc {
    EXPECT(![watched containsObject:@"z"]);
    [watched addObject:@"gone"];
    [super dealloc];
}
@end
TEST(array_letting_go, "-[NSMutableArray removeObjectAtIndex:]") {
    watched = [[NSMutableArray alloc] init];
    @autoreleasepool {
        TqtLeaving *leaving = [[TqtLeaving alloc] init];
        [watched addObject:leaving];
        [leaving release];
        [watched removeObjectAtIndex:0];
    }
    EXPECT([watched isEqual:@[@"gone"]]);
    [watched release];
    watched = nil;
}

TEST(array_selectors, "-[NSArray makeObjectsPerformSelector:withObject:]") {
    NSArray *array = @[[NSMutableString stringWithString:@"a"], [NSMutableString stringWithString:@"b"]];
    [array makeObjectsPerformSelector:@selector(appendString:) withObject:@"!"];
    EXPECT([array isEqual:(@[@"a!", @"b!"])]);
}
