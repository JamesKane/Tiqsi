/* SPDX-License-Identifier: BSD-2-Clause */
/* NSDictionary and NSMutableDictionary, over every kind that a program can have. */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>
#include <stdlib.h>
#include <string.h>

@interface TqtDictionary : NSDictionary {
    NSDictionary *_held;
}
@end
@implementation TqtDictionary
- (instancetype)initWithObjects:(const id [])objects forKeys:(const id<NSCopying> [])keys count:(NSUInteger)count {
    self = [super init];
    _held = [[NSDictionary alloc] initWithObjects:objects forKeys:keys count:count];
    return self;
}
- (void)dealloc {
    [_held release];
    [super dealloc];
}
- (NSUInteger)count { return [_held count]; }
- (id)objectForKey:(id)key { return [_held objectForKey:key]; }
- (NSEnumerator *)keyEnumerator { return [_held keyEnumerator]; }
@end

@interface TqtMutableDictionary : NSMutableDictionary {
    NSMutableDictionary *_held;
}
@end
@implementation TqtMutableDictionary
- (instancetype)init {
    self = [super init];
    _held = [[NSMutableDictionary alloc] init];
    return self;
}
- (instancetype)initWithCapacity:(NSUInteger)capacity {
    self = [super init];
    _held = [[NSMutableDictionary alloc] initWithCapacity:capacity];
    return self;
}
- (void)dealloc {
    [_held release];
    [super dealloc];
}
- (NSUInteger)count { return [_held count]; }
- (id)objectForKey:(id)key { return [_held objectForKey:key]; }
- (NSEnumerator *)keyEnumerator { return [_held keyEnumerator]; }
- (void)setObject:(id)object forKey:(id<NSCopying>)key { [_held setObject:object forKey:key]; }
- (void)removeObjectForKey:(id)key { [_held removeObjectForKey:key]; }
@end

enum { KINDS = 6 };
static NSDictionary *kind_of(int kind, NSDictionary *from) {
    NSArray *keys = [from allKeys];
    NSUInteger count = [keys count];
    id *all = calloc(count * 2 + 1, sizeof *all);
    for (NSUInteger i = 0; i < count; i++)
        all[i] = keys[i], all[count + i] = from[keys[i]];
    id made = nil;
    switch (kind) {
    case 0: made = [NSDictionary dictionaryWithObjects:all + count forKeys:all count:count]; break;
    case 1: made = [NSMutableDictionary dictionaryWithObjects:all + count forKeys:all count:count]; break;
    case 2:
        made = [(id)CFDictionaryCreate(NULL, (const void **)all, (const void **)all + count, (CFIndex)count,
                                       &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks) autorelease];
        break;
    case 3: made = [[[TqtDictionary alloc] initWithObjects:all + count forKeys:all count:count] autorelease]; break;
    case 4:
        made = [[[TqtMutableDictionary alloc] init] autorelease];
        [made addEntriesFromDictionary:from];
        break;
    default: made = from;
    }
    free(all);
    tq_note("kind %d", kind);
    return made;
}
#define EACH_KIND(NAME, ...)                                                                        \
    for (int kind = 0; kind < KINDS; kind++)                                                        \
        for (NSDictionary *NAME = kind_of(kind, __VA_ARGS__); NAME; NAME = nil)

#define NAME_OF(...) ([[(NSException *)CAUGHT(__VA_ARGS__) name] UTF8String])
#define TEXT(OBJECT) ([[(OBJECT) description] UTF8String])
#define SORTED(ARRAY) [(ARRAY) sortedArrayUsingSelector:@selector(compare:)]

TEST(dictionary_reading, "-[NSDictionary objectForKey:]") {
    id none = nil;
    EACH_KIND(dictionary, @{@"a": @1, @"b": @2, @"c": @1}) {
        EXPECT_UINT([dictionary count], 3);
        EXPECT([dictionary[@"b"] isEqual:@2]);
        EXPECT([[dictionary objectForKey:[NSMutableString stringWithString:@"a"]] isEqual:@1]);
        EXPECT_PTR([dictionary objectForKey:@"d"], NULL);
        EXPECT_PTR([dictionary objectForKey:none], NULL);
        EXPECT_PTR([dictionary objectForKey:@1], NULL);
        EXPECT([SORTED([dictionary allKeys]) isEqual:(@[@"a", @"b", @"c"])]);
        EXPECT([SORTED([dictionary allValues]) isEqual:(@[@1, @1, @2])]);
        EXPECT([SORTED([dictionary allKeysForObject:@1]) isEqual:(@[@"a", @"c"])]);
        EXPECT([([dictionary objectsForKeys:@[@"b", @"z"] notFoundMarker:@0]) isEqual:(@[@2, @0])]);
        EXPECT([[[dictionary keyEnumerator] allObjects] isEqual:[dictionary allKeys]]);
        EXPECT([[[dictionary objectEnumerator] allObjects] isEqual:[dictionary allValues]]);
        id keys[3], objects[3];
        [dictionary getObjects:objects andKeys:keys count:3];
        for (int i = 0; i < 3; i++)
            EXPECT_PTR(objects[i], dictionary[keys[i]]);
        EXPECT_UINT(CFGetTypeID((CFTypeRef)dictionary), CFDictionaryGetTypeID());
        EXPECT_UINT([dictionary hash], 3);
        EXPECT_CSTR(TEXT(dictionary), "{\n    a = 1;\n    b = 2;\n    c = 1;\n}");
        EXPECT_CSTR(NAME_OF([dictionary objectsForKeys:@[@1] notFoundMarker:none]), "NSInvalidArgumentException");
    }
    EACH_KIND(empty, @{}) {
        EXPECT_UINT([empty count], 0);
        EXPECT_PTR([empty objectForKey:@"a"], NULL);
        EXPECT_UINT([[empty allKeys] count], 0);
        EXPECT_CSTR(TEXT(empty), "{\n}");
    }
}

TEST(dictionary_equal, "-[NSDictionary isEqualToDictionary:]") {
    EACH_KIND(dictionary, @{@"a": @1, @2: @"x"}) {
        EACH_KIND(other, @{@2: @"x", @"a": @1}) EXPECT([dictionary isEqual:other]);
        EXPECT(![dictionary isEqual:(@{@"a": @1, @2: @"y"})]);
        EXPECT(![dictionary isEqual:(@{@"a": @1, @3: @"x"})]);
        EXPECT(![dictionary isEqual:@{@"a": @1}]);
        EXPECT([[[dictionary copy] autorelease] isEqual:dictionary]);
        EXPECT([[[dictionary mutableCopy] autorelease] isEqual:dictionary]);
    }
}

TEST(dictionary_making, "-[NSDictionary initWithObjects:forKeys:count:]") {
    id none = nil, holes[] = {@1, nil}, full[] = {@1, @2}, same[] = {@"a", @"a"};
    EXPECT([([NSDictionary dictionaryWithObjectsAndKeys:@1, @"a", @2, @"b", nil]) isEqual:(@{@"a": @1, @"b": @2})]);
    EXPECT([([NSMutableDictionary dictionaryWithObjectsAndKeys:@1, @"a", @2, @"a", nil]) isEqual:(@{@"a": @2})]);
    EXPECT([[NSDictionary dictionaryWithObjects:full forKeys:same count:2] isEqual:@{@"a": @1}]);
    EXPECT([[NSDictionary dictionaryWithObjects:@[@1] forKeys:@[@"k"]] isEqual:@{@"k": @1}]);
    EXPECT([[NSDictionary dictionaryWithObject:@1 forKey:@"k"] isEqual:@{@"k": @1}]);
    EXPECT_UINT([[NSDictionary dictionaryWithDictionary:none] count], 0);
    EXPECT_CSTR(NAME_OF([NSDictionary dictionaryWithObjects:@[@1] forKeys:@[]]), "NSInvalidArgumentException");
    EXPECT_CSTR(NAME_OF([NSDictionary dictionaryWithObjects:holes forKeys:full count:2]), "NSInvalidArgumentException");
    EXPECT_CSTR(NAME_OF([NSDictionary dictionaryWithObjects:full forKeys:holes count:2]), "NSInvalidArgumentException");
    EXPECT_CSTR(NAME_OF([NSDictionary dictionaryWithObject:none forKey:@1]), "NSInvalidArgumentException");
    EXPECT_CSTR(NAME_OF([NSDictionary dictionaryWithObjectsAndKeys:@1, nil]), "NSInvalidArgumentException");
    NSMutableString *text = [NSMutableString stringWithString:@"m"];
    NSDictionary *copied = [[[NSDictionary alloc] initWithDictionary:@{@"k": text} copyItems:YES] autorelease];
    [text appendString:@"n"];
    EXPECT([copied isEqual:@{@"k": @"m"}]);
}

static void change(NSMutableDictionary *dictionary) {
    id none = nil;
    NSMutableString *key = [NSMutableString stringWithString:@"key"];
    dictionary[key] = @1;
    [key appendString:@"x"]; /* the dictionary has a copy */
    EXPECT([dictionary[@"key"] isEqual:@1]);
    [dictionary setObject:@2 forKey:@"key"];
    [dictionary addEntriesFromDictionary:(@{@"a": @"A", @"b": @"B"})];
    EXPECT([dictionary isEqual:(@{@"key": @2, @"a": @"A", @"b": @"B"})]);
    [dictionary removeObjectForKey:@"key"];
    [dictionary removeObjectForKey:@"none"];
    dictionary[@"a"] = none;
    EXPECT([dictionary isEqual:@{@"b": @"B"}]);
    [dictionary removeObjectsForKeys:(@[@"b", @"c"])];
    EXPECT_UINT([dictionary count], 0);
    [dictionary setDictionary:@{@1: @2}];
    EXPECT([dictionary isEqual:@{@1: @2}]);
    [dictionary addEntriesFromDictionary:none];
    [dictionary removeAllObjects];
    EXPECT_UINT([dictionary count], 0);
}
TEST(dictionary_changing, "-[NSMutableDictionary setObject:forKey:]") {
    change([NSMutableDictionary dictionary]);
    change([NSMutableDictionary dictionaryWithCapacity:20]);
    change([[@{} mutableCopy] autorelease]);
    change([[[TqtMutableDictionary alloc] init] autorelease]);
    change([(id)CFDictionaryCreateMutable(NULL, 0, &kCFCopyStringDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks) autorelease]);
}

TEST(dictionary_wrong, "-[NSMutableDictionary setObject:forKey:]") {
    id none = nil, plain = [[[NSObject alloc] init] autorelease];
    NSMutableDictionary *dictionary = [NSMutableDictionary dictionary];
    EXPECT_CSTR(NAME_OF([dictionary setObject:none forKey:@"a"]), "NSInvalidArgumentException");
    EXPECT_CSTR(NAME_OF([dictionary setObject:@1 forKey:none]), "NSInvalidArgumentException");
    EXPECT_CSTR(NAME_OF(dictionary[none] = @1), "NSInvalidArgumentException");
    EXPECT_CSTR(NAME_OF([dictionary removeObjectForKey:none]), "NSInvalidArgumentException");
    EXPECT_CSTR(NAME_OF([dictionary setObject:@1 forKey:plain]), "NSInvalidArgumentException");
    EXPECT_UINT([dictionary count], 0);
}

/* Keys whose hashes the test chooses. */
@interface TqtKey : NSObject <NSCopying> {
@public
    NSUInteger _hash;
    int _number;
}
@end
@implementation TqtKey
+ (TqtKey *)number:(int)number hash:(NSUInteger)hash {
    TqtKey *key = [[[self alloc] init] autorelease];
    key->_number = number;
    key->_hash = hash;
    return key;
}
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}
- (NSUInteger)hash { return _hash; }
- (BOOL)isEqual:(id)other { return [other isKindOfClass:[TqtKey class]] && ((TqtKey *)other)->_number == _number; }
@end

TEST(dictionary_hashes, "-[NSObject hash]") {
    for (int way = 0; way < 4; way++)
        @autoreleasepool {
            enum { COUNT = 200 };
            NSMutableDictionary *dictionary = [NSMutableDictionary dictionary];
            bool held[COUNT] = {false};
            NSUInteger count = 0;
            unsigned random = 3;
            for (int step = 0; step < 1500; step++) {
                random = random * 1103515245u + 12345u;
                int number = (int)((random >> 16) % COUNT);
                NSUInteger hash = way == 0 ? 0 : way == 1 ? 42 : way == 2 ? (NSUInteger)number << 32 : (NSUInteger)number;
                TqtKey *key = [TqtKey number:number hash:hash];
                if (random >> 31) {
                    dictionary[key] = [NSNumber numberWithInt:number];
                    count += !held[number];
                } else {
                    [dictionary removeObjectForKey:key];
                    count -= held[number];
                }
                held[number] = random >> 31;
                if (step % 100)
                    continue;
                tq_note("way %d, step %d", way, step);
                EXPECT_UINT([dictionary count], count);
                for (int i = 0; i < COUNT; i++) {
                    NSUInteger other = way == 0 ? 0 : way == 1 ? 42 : way == 2 ? (NSUInteger)i << 32 : (NSUInteger)i;
                    NSNumber *found = dictionary[[TqtKey number:i hash:other]];
                    if (!EXPECT(held[i] ? found && [found intValue] == i : !found))
                        return;
                }
                NSUInteger seen = 0;
                for (TqtKey *each in dictionary)
                    seen += held[each->_number];
                EXPECT_UINT(seen, count);
            }
        }
}

TEST(dictionary_enumerating, "-[NSDictionary enumerateKeysAndObjectsUsingBlock:]") {
    NSMutableDictionary *many = [NSMutableDictionary dictionary];
    for (int i = 0; i < 40; i++)
        many[[NSNumber numberWithInt:i]] = [NSNumber numberWithInt:i * 2];
    EACH_KIND(dictionary, many) {
        int sum = 0;
        for (NSNumber *key in dictionary)
            sum += [key intValue];
        EXPECT_INT(sum, 780);
        __block int more = 0;
        [dictionary enumerateKeysAndObjectsUsingBlock:^(id key, id object, BOOL *stop) {
            (void)stop;
            more += [object intValue] - [key intValue];
        }];
        EXPECT_INT(more, 780);
        NSSet *keys = [dictionary keysOfEntriesPassingTest:^BOOL(id key, id object, BOOL *stop) {
            (void)key, (void)stop;
            return [object intValue] < 4;
        }];
        EXPECT([keys isEqual:([NSSet setWithObjects:@0, @1, nil])]);
    }
    EXPECT_CSTR(NAME_OF(for (id key in many) many[@"new"] = key), "NSGenericException");
    EXPECT_CSTR(NAME_OF(for (id key in many) many[key] = @7), "NSGenericException");
    [many enumerateKeysAndObjectsUsingBlock:^(id key, id object, BOOL *stop) {
        (void)object, (void)stop;
        [many removeObjectForKey:key];
    }];
    EXPECT_UINT([many count], 0);
}

TEST(dictionary_by_value, "-[NSDictionary keysSortedByValueUsingSelector:]") {
    EACH_KIND(dictionary, @{@"x": @3, @"y": @1, @"z": @2}) {
        EXPECT([[dictionary keysSortedByValueUsingSelector:@selector(compare:)] isEqual:(@[@"y", @"z", @"x"])]);
        EXPECT([[dictionary keysSortedByValueUsingComparator:^NSComparisonResult(id a, id b) { return [b compare:a]; }]
            isEqual:(@[@"x", @"z", @"y"])]);
    }
}

TEST(dictionary_described, "-[NSDictionary descriptionWithLocale:indent:]") {
    EXPECT_CSTR(TEXT((@{@"b": @1, @"a": @{@"z": @"q r"}, @"c d": @[@1]})),
                "{\n    a =     {\n        z = \"q r\";\n    };\n    b = 1;\n    \"c d\" =     (\n        1\n    );\n}");
    EXPECT_CSTR(TEXT((@{@2: @1, @10: @1, @1: @3})), "{\n    1 = 3;\n    10 = 1;\n    2 = 1;\n}");
    EXPECT_CSTR([[@{@"a": @"b"} descriptionWithLocale:nil indent:1] UTF8String], "    {\n        a = b;\n    }");
    EXPECT_CSTR([[(@{@"a": @{@"b": @"c d"}, @"x": @"y"}) descriptionInStringsFileFormat] UTF8String],
                "\"a\" = {\n    b = \"c d\";\n};\n\"x\" = \"y\";\n");
}
