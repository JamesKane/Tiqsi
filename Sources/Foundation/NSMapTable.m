/* SPDX-License-Identifier: BSD-2-Clause */
/* NSMapTable and NSHashTable, whose keys and values may be weak (docs/lld/hash-tables.md §4). */
#import <Foundation/NSArray.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSHashTable.h>
#import <Foundation/NSMapTable.h>
#import <Foundation/NSSet.h>
#import <Foundation/NSString.h>

#include "TqEnumerators.h"
#include "TqArchive.h"

/* One of each kind that the options name. */
static const TqHold *hold_of(NSPointerFunctionsOptions options) {
    static const TqHold holds[4][2] = {
        {{.memory = TqMemoryStrong, .equality = TqEqualObjects}, {.memory = TqMemoryStrong, .equality = TqEqualPointers}},
        {{.memory = TqMemoryCopied, .equality = TqEqualObjects}, {.memory = TqMemoryCopied, .equality = TqEqualPointers}},
        {{.memory = TqMemoryWeak, .equality = TqEqualObjects}, {.memory = TqMemoryWeak, .equality = TqEqualPointers}},
        {{.memory = TqMemoryNone, .equality = TqEqualObjects}, {.memory = TqMemoryNone, .equality = TqEqualPointers}},
    };
    NSPointerFunctionsOptions memory = options & 0xFF, personality = options & 0xFF00;
    int kind = options & NSPointerFunctionsCopyIn ? 1 : memory == NSPointerFunctionsWeakMemory ? 2 : 0;
    if (memory != NSPointerFunctionsStrongMemory && memory != NSPointerFunctionsWeakMemory && memory != 1)
        kind = 3;
    if (personality != 0 && personality != NSPointerFunctionsOpaquePersonality && personality != NSPointerFunctionsObjectPointerPersonality)
        TqRaise(TqInvalidArgument, "*** NSPointerFunctions: the options 0x%lx name no personality that is built", options);
    return &holds[kind][personality != 0];
}

/* A program may subclass both, so the tables hang on fields that it does not see. */
@interface NSMapTable () {
    TqTable _table;
    NSUInteger _keys, _values;
}
@end

@implementation NSMapTable

- (instancetype)init {
    return [self initWithKeyOptions:NSPointerFunctionsStrongMemory valueOptions:NSPointerFunctionsStrongMemory capacity:0];
}
- (instancetype)initWithKeyOptions:(NSPointerFunctionsOptions)keys valueOptions:(NSPointerFunctionsOptions)values
                          capacity:(NSUInteger)capacity {
    (void)capacity;
    self = [super init];
    if (self) {
        TqTableBegin(&_table, TqTableOfValues, hold_of(keys), hold_of(values), NULL, 0);
        _keys = keys, _values = values;
    }
    return self;
}
- (void)dealloc {
    if (_table.key)
        TqTableEnd(&_table);
    [super dealloc];
}
#define MAP(KEYS, VALUES)                                                                           \
    [[[NSMapTable alloc] initWithKeyOptions:(KEYS) valueOptions:(VALUES) capacity:0] autorelease]
+ (NSMapTable *)mapTableWithKeyOptions:(NSPointerFunctionsOptions)keys valueOptions:(NSPointerFunctionsOptions)values {
    return [[[self alloc] initWithKeyOptions:keys valueOptions:values capacity:0] autorelease];
}
+ (NSMapTable *)strongToStrongObjectsMapTable { return MAP(NSPointerFunctionsStrongMemory, NSPointerFunctionsStrongMemory); }
+ (NSMapTable *)weakToStrongObjectsMapTable { return MAP(NSPointerFunctionsWeakMemory, NSPointerFunctionsStrongMemory); }
+ (NSMapTable *)strongToWeakObjectsMapTable { return MAP(NSPointerFunctionsStrongMemory, NSPointerFunctionsWeakMemory); }
+ (NSMapTable *)weakToWeakObjectsMapTable { return MAP(NSPointerFunctionsWeakMemory, NSPointerFunctionsWeakMemory); }

- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    NSMapTable *copy = [[[self class] alloc] init];
    TqTableEnd(&copy->_table);
    TqTableBegin(&copy->_table, TqTableOfValues, _table.key, _table.value, NULL, 0);
    for (CFIndex i = -1; TqTableNext(&_table, &i);)
        TqTablePut(&copy->_table, TqTableKey(&_table, i), TqTableValue(&_table, i), TqPutAlways);
    return copy;
}

- (NSUInteger)count { return (NSUInteger)_table.count; }
- (id)objectForKey:(id)key {
    CFIndex place = key ? TqTableFind(&_table, key) : -1;
    return place < 0 ? nil : (id)TqTableValue(&_table, place);
}
- (void)setObject:(id)object forKey:(id)key {
    if (!key)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: key cannot be nil", object_getClassName(self), sel_getName(_cmd));
    if (object)
        TqTablePut(&_table, key, object, TqPutAlways);
    else
        TqTableRemove(&_table, key);
}
- (void)removeObjectForKey:(id)key {
    if (key)
        TqTableRemove(&_table, key);
}
- (void)removeAllObjects { TqTableRemoveAll(&_table); }

- (NSEnumerator *)keyEnumerator { return TqEnumeratorOfTable(self, &_table, false); }
- (NSEnumerator *)objectEnumerator { return TqEnumeratorOfTable(self, &_table, true); }
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state objects:(id __unsafe_unretained [])buffer count:(NSUInteger)room {
    return TqEnumerateTable(state, buffer, room, &_table);
}
- (NSDictionary *)dictionaryRepresentation {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    for (CFIndex i = -1; TqTableNext(&_table, &i);)
        [result setObject:(id)TqTableValue(&_table, i) forKey:(id)TqTableKey(&_table, i)];
    return result;
}

- (BOOL)isEqual:(id)object {
    if (self == object)
        return YES;
    if (![object isKindOfClass:[NSMapTable class]] || [object count] != [self count])
        return NO;
    for (id key in self)
        if (!TqHoldEqual(&TqHoldObjects, [self objectForKey:key], [object objectForKey:key]))
            return NO;
    return YES;
}
- (NSUInteger)hash { return [self count]; }
- (NSString *)description {
    NSMutableString *text = [NSMutableString stringWithString:@"NSMapTable {\n"];
    for (CFIndex i = -1; TqTableNext(&_table, &i);)
        [text appendFormat:@"[%ld] %@ -> %@\n", i, TqTableKey(&_table, i), TqTableValue(&_table, i)];
    [text appendString:@"}\n"];
    return text;
}

@end

@interface NSHashTable () {
    TqTable _table;
    NSUInteger _options;
}
@end

@implementation NSHashTable

- (instancetype)init { return [self initWithOptions:NSPointerFunctionsStrongMemory capacity:0]; }
- (instancetype)initWithOptions:(NSPointerFunctionsOptions)options capacity:(NSUInteger)capacity {
    (void)capacity;
    self = [super init];
    if (self) {
        TqTableBegin(&_table, TqTableOfKeys, hold_of(options), NULL, NULL, 0);
        _options = options;
    }
    return self;
}
- (void)dealloc {
    if (_table.key)
        TqTableEnd(&_table);
    [super dealloc];
}
+ (NSHashTable *)hashTableWithOptions:(NSPointerFunctionsOptions)options {
    return [[[self alloc] initWithOptions:options capacity:0] autorelease];
}
+ (NSHashTable *)weakObjectsHashTable { return [self hashTableWithOptions:NSPointerFunctionsWeakMemory]; }

- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    NSHashTable *copy = [[[self class] alloc] init];
    TqTableEnd(&copy->_table);
    TqTableBegin(&copy->_table, TqTableOfKeys, _table.key, NULL, NULL, 0);
    for (CFIndex i = -1; TqTableNext(&_table, &i);)
        TqTablePut(&copy->_table, TqTableKey(&_table, i), NULL, TqPutIfAbsent);
    return copy;
}

- (NSUInteger)count { return (NSUInteger)_table.count; }
- (id)member:(id)object {
    CFIndex place = object ? TqTableFind(&_table, object) : -1;
    return place < 0 ? nil : (id)TqTableKey(&_table, place);
}
- (BOOL)containsObject:(id)object { return [self member:object] != nil; }
- (void)addObject:(id)object {
    if (object)
        TqTablePut(&_table, object, NULL, TqPutIfAbsent);
}
- (void)removeObject:(id)object {
    if (object)
        TqTableRemove(&_table, object);
}
- (void)removeAllObjects { TqTableRemoveAll(&_table); }
- (NSEnumerator *)objectEnumerator { return TqEnumeratorOfTable(self, &_table, false); }
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state objects:(id __unsafe_unretained [])buffer count:(NSUInteger)room {
    return TqEnumerateTable(state, buffer, room, &_table);
}
- (NSArray *)allObjects { return [[self objectEnumerator] allObjects]; }
- (id)anyObject { return [[self objectEnumerator] nextObject]; }
- (NSSet *)setRepresentation { return [NSSet setWithArray:[self allObjects]]; }

- (BOOL)isSubsetOfHashTable:(NSHashTable *)other {
    for (id object in self)
        if (![other containsObject:object])
            return NO;
    return YES;
}
- (BOOL)intersectsHashTable:(NSHashTable *)other {
    for (id object in self)
        if ([other containsObject:object])
            return YES;
    return NO;
}
- (BOOL)isEqualToHashTable:(NSHashTable *)other { return [other count] == [self count] && [self isSubsetOfHashTable:other]; }
- (BOOL)isEqual:(id)object { return self == object || ([object isKindOfClass:[NSHashTable class]] && [self isEqualToHashTable:object]); }
- (NSUInteger)hash { return [self count]; }
- (void)unionHashTable:(NSHashTable *)other {
    for (id object in [other allObjects])
        [self addObject:object];
}
- (void)minusHashTable:(NSHashTable *)other {
    for (id object in [other allObjects])
        [self removeObject:object];
}
- (void)intersectHashTable:(NSHashTable *)other {
    for (id object in [self allObjects])
        if (![other containsObject:object])
            [self removeObject:object];
}
- (NSString *)description {
    NSMutableString *text = [NSMutableString stringWithString:@"NSHashTable {\n"];
    for (CFIndex i = -1; TqTableNext(&_table, &i);)
        [text appendFormat:@"[%ld] %@\n", i, TqTableKey(&_table, i)];
    [text appendString:@"}\n"];
    return text;
}

@end

/* ---- In archives: the options, the objects, and nil (docs/lld/keyed-archives.md §6) */

static bool may_be_options(NSUInteger options) {
    NSUInteger kind = options & 0xff, personality = options & 0xff00;
    return !(options & ~(NSUInteger)0x1ffff) && (kind == NSPointerFunctionsStrongMemory || kind == NSPointerFunctionsWeakMemory) &&
           (personality == NSPointerFunctionsObjectPersonality || personality == NSPointerFunctionsObjectPointerPersonality);
}

@implementation NSHashTable (NSCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    [coder encodeValueOfObjCType:@encode(NSUInteger) at:&_options];
    for (id each in [self allObjects])
        [coder encodeObject:each];
    [coder encodeObject:nil];
    [coder encodeInteger:(NSInteger)[self count] forKey:@"NS.count"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSUInteger options = 0;
    [coder decodeValueOfObjCType:@encode(NSUInteger) at:&options size:sizeof options];
    if (!may_be_options(options))
        TqDamaged(coder, @"the options of a hash table are not known"), options = 0;
    self = [self initWithOptions:options capacity:0];
    for (id each; !([coder error]) && (each = [coder decodeObject]);)
        [self addObject:each];
    return self;
}
@end
@implementation NSMapTable (NSCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    [coder encodeValueOfObjCType:@encode(NSUInteger) at:&_keys];
    [coder encodeValueOfObjCType:@encode(NSUInteger) at:&_values];
    NSUInteger count = 0;
    for (id key in [[self keyEnumerator] allObjects]) {
        id value = [self objectForKey:key];
        if (!value)
            continue;
        [coder encodeObject:key];
        [coder encodeObject:value];
        count++;
    }
    [coder encodeObject:nil];
    [coder encodeInteger:(NSInteger)count forKey:@"NS.count"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSUInteger keys = 0, values = 0;
    [coder decodeValueOfObjCType:@encode(NSUInteger) at:&keys size:sizeof keys];
    [coder decodeValueOfObjCType:@encode(NSUInteger) at:&values size:sizeof values];
    if (!may_be_options(keys) || !may_be_options(values))
        TqDamaged(coder, @"the options of a map table are not known"), keys = values = 0;
    self = [self initWithKeyOptions:keys valueOptions:values capacity:0];
    for (id key; !([coder error]) && (key = [coder decodeObject]);) {
        id value = [coder decodeObject];
        if (!value)
            break;
        [self setObject:value forKey:key];
    }
    return self;
}
@end
