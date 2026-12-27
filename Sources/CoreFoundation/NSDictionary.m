/* SPDX-License-Identifier: BSD-2-Clause */
/* NSDictionary, NSMutableDictionary and CFDictionary (docs/lld/hash-tables.md §6). The methods of the abstract classes stand
   on count, objectForKey: and keyEnumerator, and on setObject:forKey: and removeObjectForKey: of a mutable one. */
#include <CoreFoundation/CFDictionary.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSSet.h>
#import <Foundation/NSString.h>

#include <objc/message.h>

#include "TqConstants.h"
#include "TqEnumerators.h"
#include "TqRuntime.h"
#include "TqText.h"
#include "TqUncounted.h"

typedef struct {
    TqInstance base;
    TqTable table;
} TqDictionaryLayout;

TQ_DECLARE_CLASS(TqDictionary);
TQ_DECLARE_CLASS(TqMutableDictionary);
TQ_DECLARE_CLASS(NSConstantDictionary);
TQ_DECLARE_CLASS(TqDictionaryPlaceholder);
TQ_DECLARE_CLASS(TqMutableDictionaryPlaceholder);
static const TqInstance dictionary_placeholder = {TQ_CLASS_ADDRESS(TqDictionaryPlaceholder), TqTypeDictionary};
static const TqInstance mutable_placeholder = {TQ_CLASS_ADDRESS(TqMutableDictionaryPlaceholder), TqTypeDictionary};

/* Referred to by compiled programs (docs/lld/constants.md §5). */
TQ_SHARED const TqConstantDictionaryLayout __NSDictionary0__struct = {TQ_CLASS_ADDRESS(NSConstantDictionary), 1, 0, NULL, NULL};
TQ_SHARED const TqConstantDictionaryLayout *const __NSDictionary0__ = &__NSDictionary0__struct;
#define EMPTY ((id)&__NSDictionary0__struct)

static TqTable *table_in(const void *dictionary) {
    return TQ_IS(dictionary, TqMutableDictionary) || TQ_IS(dictionary, TqDictionary)
        ? &((TqDictionaryLayout *)(uintptr_t)dictionary)->table : NULL;
}

static void *create(CFAllocatorRef allocator, bool is_mutable, const TqHold *key, const TqHold *value, CFIndex expected) {
    TqDictionaryLayout *dictionary = TqCreate(allocator, is_mutable ? TQ_CLASS_ADDRESS(TqMutableDictionary)
                                                                    : TQ_CLASS_ADDRESS(TqDictionary), TqTypeDictionary,
                                              sizeof *dictionary);
    if (dictionary)
        TqTableBegin(&dictionary->table, TqTableOfValues, key, value, allocator, expected);
    return dictionary;
}

/* ---- Wrong arguments */

static _Noreturn void raise_abstract(id self, SEL selector) {
    TqRaise(TqInvalidArgument, "*** -%s only defined for abstract class.  Define -[%s %s]!", sel_getName(selector),
            object_getClassName(self), sel_getName(selector));
}
static void check_key(id self, SEL selector, id key) {
    if (!key)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: key cannot be nil", object_getClassName(self), sel_getName(selector));
}
static void check_block(id self, SEL selector, id block) {
    if (!block)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: block cannot be nil", object_getClassName(self), sel_getName(selector));
}
static void check_objects(id self, SEL selector, const id *objects, const id *keys, NSUInteger count) {
    if (count > LONG_MAX / 16 || (count && (!objects || !keys)))
        TqRaise(TqInvalidArgument, "*** -[%s %s]: count (%lu) of objects array is ridiculous", object_getClassName(self),
                sel_getName(selector), count);
    for (NSUInteger i = 0; i < count; i++)
        if (!keys[i] || !objects[i])
            TqRaise(TqInvalidArgument, "*** -[%s %s]: attempt to insert nil object from %s[%lu]", object_getClassName(self),
                    sel_getName(selector), keys[i] ? "objects" : "keys", i);
}

/* The keys and values of any dictionary, in memory that lasts as long as the caller. */
#define ENTRIES(KEYS, VALUES, COUNT, DICTIONARY)                                                    \
    CFIndex COUNT = (CFIndex)[(DICTIONARY) count];                                                  \
    TQ_ROOM(KEYS, COUNT);                                                                           \
    TQ_ROOM(VALUES, COUNT);                                                                         \
    COUNT = get_entries(DICTIONARY, KEYS, VALUES, COUNT)

static CFIndex get_entries(NSDictionary *dictionary, const void **keys, const void **values, CFIndex room) {
    CFIndex count = 0;
    TqTable *table = table_in(dictionary);
    if (table) {
        for (CFIndex i = -1; count < room && TqTableNext(table, &i); count++) {
            keys[count] = TqTableKey(table, i);
            values[count] = TqTableValue(table, i);
        }
        return count;
    }
    if (!room)
        return 0;
    NSEnumerator *enumerator = [dictionary keyEnumerator];
    for (id key; count < room && (key = [enumerator nextObject]); count++) {
        keys[count] = key;
        values[count] = [dictionary objectForKey:key];
    }
    return count;
}

/* ---- NSDictionary */

typedef struct { TqComparison compare; void *context; const void **values; } ByValue;
static CFComparisonResult compare_values(const void *a, const void *b, void *context) {
    ByValue *by = context;
    return by->compare(by->values[(uintptr_t)a], by->values[(uintptr_t)b], by->context);
}
static CFComparisonResult compare_by_selector(const void *a, const void *b, void *selector) {
    return TQ_SEND(NSComparisonResult, id)((id)a, *(SEL *)selector, (id)b);
}
static NSArray *keys_sorted(NSDictionary *self, TqComparison compare, void *context) {
    ENTRIES(keys, values, count, self);
    TQ_ROOM(places, count);
    for (CFIndex i = 0; i < count; i++)
        places[i] = (const void *)i;
    TqSort(places, count, compare_values, &(ByValue){compare, context, values});
    for (CFIndex i = 0; i < count; i++)
        places[i] = keys[(uintptr_t)places[i]];
    return [NSArray arrayWithObjects:(const id *)places count:(NSUInteger)count];
}

typedef struct { const void *text; const void *key, *value; } Described;
static CFComparisonResult compare_described(const void *a, const void *b, void *context) {
    (void)context;
    return [(NSString *)((const Described *)a)->text compare:(NSString *)((const Described *)b)->text];
}

@implementation NSDictionary

+ (instancetype)allocWithZone:(NSZone *)zone {
    return self == [NSDictionary class] ? (id)&dictionary_placeholder : [super allocWithZone:zone];
}

- (NSUInteger)count { raise_abstract(self, _cmd); }
- (id)objectForKey:(id)key {
    (void)key;
    raise_abstract(self, _cmd);
}
- (NSEnumerator *)keyEnumerator { raise_abstract(self, _cmd); }
- (instancetype)init { return [super init]; }
- (instancetype)initWithObjects:(const id [])objects forKeys:(const id<NSCopying> [])keys count:(NSUInteger)count {
    (void)objects, (void)keys, (void)count;
    raise_abstract(self, _cmd);
}

- (CFTypeID)tq_typeID { return TqTypeDictionary; }

- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self count] ? (id)CFDictionaryCreateCopy(NULL, (CFDictionaryRef)self) : EMPTY;
}
- (id)mutableCopyWithZone:(NSZone *)zone {
    (void)zone;
    return (id)CFDictionaryCreateMutableCopy(NULL, 0, (CFDictionaryRef)self);
}

- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state objects:(id __unsafe_unretained [])buffer count:(NSUInteger)room {
    /* The enumerator is in the pool, and the place in it is its own. */
    if (!state->state)
        state->extra[0] = (unsigned long)[self keyEnumerator];
    return TqEnumerateBy(state, buffer, room, (NSEnumerator *)state->extra[0]);
}
- (NSEnumerator *)objectEnumerator { return TqEnumeratorOfValues(self); }

- (id)objectForKeyedSubscript:(id)key { return [self objectForKey:key]; }

- (NSArray *)allKeys {
    ENTRIES(keys, values, count, self);
    return [NSArray arrayWithObjects:(const id *)keys count:(NSUInteger)count];
}
- (NSArray *)allValues {
    ENTRIES(keys, values, count, self);
    return [NSArray arrayWithObjects:(const id *)values count:(NSUInteger)count];
}
- (NSArray *)allKeysForObject:(id)object {
    ENTRIES(keys, values, count, self);
    CFIndex found = 0;
    for (CFIndex i = 0; i < count; i++)
        if (TqHoldEqual(&TqHoldObjects, object, values[i]))
            keys[found++] = keys[i];
    return [NSArray arrayWithObjects:(const id *)keys count:(NSUInteger)found];
}
- (void)getObjects:(id __unsafe_unretained [])objects andKeys:(id __unsafe_unretained [])keys count:(NSUInteger)room {
    ENTRIES(own_keys, values, count, self);
    size_t size = MIN((NSUInteger)count, room) * sizeof(id);
    if (objects && size)
        memcpy((void *)objects, values, size);
    if (keys && size)
        memcpy((void *)keys, own_keys, size);
}
- (void)getObjects:(id __unsafe_unretained [])objects andKeys:(id __unsafe_unretained [])keys {
    [self getObjects:objects andKeys:keys count:[self count]];
}
- (NSArray *)objectsForKeys:(NSArray *)keys notFoundMarker:(id)marker {
    if (!marker)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: marker cannot be nil", object_getClassName(self), sel_getName(_cmd));
    NSMutableArray *result = [NSMutableArray arrayWithCapacity:[keys count]];
    for (id key in keys) {
        id object = [self objectForKey:key];
        [result addObject:object ? object : marker];
    }
    return [[result copy] autorelease];
}

- (BOOL)isEqualToDictionary:(NSDictionary *)other {
    if (self == other)
        return YES;
    if (!other || [other count] != [self count])
        return NO;
    TqTable *table = table_in(self);
    const TqHold *hold = table ? table->value : &TqHoldObjects;
    ENTRIES(keys, values, count, self);
    for (CFIndex i = 0; i < count; i++) {
        const void *theirs = NULL;
        if (!CFDictionaryGetValueIfPresent((CFDictionaryRef)other, keys[i], &theirs) || !TqHoldEqual(hold, values[i], theirs))
            return NO;
    }
    return YES;
}
- (BOOL)isEqual:(id)object {
    return self == object || ([object isKindOfClass:[NSDictionary class]] && [self isEqualToDictionary:object]);
}
- (NSUInteger)hash { return [self count]; }

- (NSArray *)keysSortedByValueUsingSelector:(SEL)selector { return keys_sorted(self, compare_by_selector, &selector); }
- (NSArray *)keysSortedByValueWithOptions:(NSSortOptions)options usingComparator:(NSComparator)comparator {
    (void)options;
    check_block(self, _cmd, comparator);
    return keys_sorted(self, TqCompareByBlock, comparator);
}
- (NSArray *)keysSortedByValueUsingComparator:(NSComparator)comparator {
    return [self keysSortedByValueWithOptions:0 usingComparator:comparator];
}

- (void)enumerateKeysAndObjectsWithOptions:(NSEnumerationOptions)options usingBlock:(void (^)(id, id, BOOL *))block {
    (void)options;
    check_block(self, _cmd, block);
    ENTRIES(keys, values, count, self);
    /* The block may take away what it has not yet been given, so the pool holds it. */
    TqTable *table = table_in(self);
    bool guarded = table && TqHoldsObjects(table->key) && TqHoldsObjects(table->value) && TQ_IS(self, TqMutableDictionary);
    if (guarded) {
        [NSArray arrayWithObjects:(const id *)keys count:(NSUInteger)count];
        [NSArray arrayWithObjects:(const id *)values count:(NSUInteger)count];
    }
    BOOL stop = NO;
    for (CFIndex i = 0; i < count && !stop; i++)
        block((id)keys[i], (id)values[i], &stop);
}
- (void)enumerateKeysAndObjectsUsingBlock:(void (^)(id, id, BOOL *))block {
    check_block(self, _cmd, block);
    [self enumerateKeysAndObjectsWithOptions:0 usingBlock:block];
}
- (NSSet *)keysOfEntriesWithOptions:(NSEnumerationOptions)options passingTest:(BOOL (^)(id, id, BOOL *))test {
    check_block(self, _cmd, test);
    NSMutableSet *result = [NSMutableSet set];
    [self enumerateKeysAndObjectsWithOptions:options usingBlock:^(id key, id object, BOOL *stop) {
        if (test(key, object, stop))
            [result addObject:key];
    }];
    return [[result copy] autorelease];
}
- (NSSet *)keysOfEntriesPassingTest:(BOOL (^)(id, id, BOOL *))test { return [self keysOfEntriesWithOptions:0 passingTest:test]; }

/* In a file of strings the keys and the texts are always in quotation marks. */
static NSString *describe(NSDictionary *self, id locale, NSUInteger depth, bool strings_file) {
    ENTRIES(keys, values, count, self);
    TqTable *table = table_in(self);
    bool object_keys = !table || TqHoldsObjects(table->key), object_values = !table || TqHoldsObjects(table->value);
    Described *entries = calloc((size_t)count + 1, sizeof *entries);
    TQ_ROOM(sorted, count);
    if (!entries)
        TqFail("no memory for %ld entries", count);
    __attribute__((cleanup(TqRoomEnd))) void *guard = entries;
    (void)guard;
    for (CFIndex i = 0; i < count; i++) {
        entries[i] = (Described){object_keys ? [(id)keys[i] description] : [NSString stringWithFormat:@"%p", keys[i]], keys[i], values[i]};
        sorted[i] = &entries[i];
    }
    TqSort(sorted, count, compare_described, NULL);
    NSMutableString *text = [NSMutableString string];
    if (!strings_file) {
        TqAppendDepth(text, depth);
        [text appendString:@"{\n"];
    }
    for (CFIndex i = 0; i < count; i++) {
        const Described *entry = sorted[i];
        if (!strings_file)
            TqAppendDepth(text, depth + 1);
        [text appendString:strings_file ? TqDescribeQuoted((NSString *)entry->text)
                           : object_keys ? TqDescribeElement((id)entry->key, locale, depth + 1) : (NSString *)entry->text];
        [text appendString:@" = "];
        if (strings_file)
            [text appendString:[(id)entry->value isKindOfClass:[NSString class]] ? TqDescribeQuoted((NSString *)entry->value)
                                                                                : TqDescribeElement((id)entry->value, locale, 0)];
        else
            [text appendString:object_values ? TqDescribeElement((id)entry->value, locale, depth + 1)
                                             : [NSString stringWithFormat:@"%p", entry->value]];
        [text appendString:@";\n"];
    }
    if (!strings_file) {
        TqAppendDepth(text, depth);
        [text appendString:@"}"];
    }
    return text;
}
- (NSString *)descriptionWithLocale:(id)locale indent:(NSUInteger)depth { return describe(self, locale, depth, false); }
- (NSString *)descriptionWithLocale:(id)locale { return [self descriptionWithLocale:locale indent:0]; }
- (NSString *)description { return [self descriptionWithLocale:nil]; }
- (NSString *)descriptionInStringsFileFormat { return describe(self, nil, 0, true); }

/* ---- Making */

/* Pairs of a value and a key, up to nil. */
#define COLLECT(OBJECTS, KEYS, COUNT, FIRST)                                                        \
    CFIndex COUNT = 0;                                                                              \
    va_list arguments;                                                                              \
    va_start(arguments, FIRST);                                                                     \
    for (id each = FIRST; each; each = va_arg(arguments, id), COUNT++)                              \
        if (!va_arg(arguments, id))                                                                 \
            TqRaise(TqInvalidArgument, "%c[%s %s]: second object of each pair must be non-nil.  "   \
                    "Or, did you forget to nil-terminate your parameter list?", class_isMetaClass(object_getClass(self)) ? '+' : '-', \
                    class_isMetaClass(object_getClass(self)) ? class_getName((Class)self) : object_getClassName(self), sel_getName(_cmd)); \
    va_end(arguments);                                                                              \
    TQ_ROOM(OBJECTS, COUNT);                                                                        \
    TQ_ROOM(KEYS, COUNT);                                                                           \
    va_start(arguments, FIRST);                                                                     \
    for (CFIndex i = 0; i < COUNT; i++) {                                                           \
        OBJECTS[i] = i ? va_arg(arguments, id) : FIRST;                                             \
        KEYS[i] = va_arg(arguments, id);                                                            \
    }                                                                                               \
    va_end(arguments)

- (instancetype)initWithObjectsAndKeys:(id)first, ... {
    COLLECT(objects, keys, count, first);
    return [self initWithObjects:(const id *)objects forKeys:(const id *)keys count:(NSUInteger)count];
}
- (instancetype)initWithDictionary:(NSDictionary *)other {
    ENTRIES(keys, values, count, other);
    return [self initWithObjects:(const id *)values forKeys:(const id *)keys count:(NSUInteger)count];
}
- (instancetype)initWithDictionary:(NSDictionary *)other copyItems:(BOOL)copy {
    ENTRIES(keys, values, count, other);
    for (CFIndex i = 0; copy && i < count; i++)
        values[i] = [[(id)values[i] copyWithZone:nil] autorelease];
    return [self initWithObjects:(const id *)values forKeys:(const id *)keys count:(NSUInteger)count];
}
- (instancetype)initWithObjects:(NSArray *)objects forKeys:(NSArray *)keys {
    NSUInteger count = [objects count];
    if ([keys count] != count)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: count of objects (%lu) differs from count of keys (%lu)", object_getClassName(self),
                sel_getName(_cmd), count, [keys count]);
    TQ_ROOM(all_objects, (CFIndex)count);
    TQ_ROOM(all_keys, (CFIndex)count);
    [objects getObjects:(id *)all_objects range:NSMakeRange(0, count)];
    [keys getObjects:(id *)all_keys range:NSMakeRange(0, count)];
    return [self initWithObjects:(const id *)all_objects forKeys:(const id *)all_keys count:count];
}
+ (instancetype)dictionary { return [[[self alloc] init] autorelease]; }
+ (instancetype)dictionaryWithObject:(id)object forKey:(id<NSCopying>)key {
    return [[[self alloc] initWithObjects:&object forKeys:&key count:1] autorelease];
}
+ (instancetype)dictionaryWithObjects:(const id [])objects forKeys:(const id<NSCopying> [])keys count:(NSUInteger)count {
    return [[[self alloc] initWithObjects:objects forKeys:keys count:count] autorelease];
}
+ (instancetype)dictionaryWithObjectsAndKeys:(id)first, ... {
    COLLECT(objects, keys, count, first);
    return [[[self alloc] initWithObjects:(const id *)objects forKeys:(const id *)keys count:(NSUInteger)count] autorelease];
}
+ (instancetype)dictionaryWithDictionary:(NSDictionary *)other { return [[[self alloc] initWithDictionary:other] autorelease]; }
+ (instancetype)dictionaryWithObjects:(NSArray *)objects forKeys:(NSArray *)keys {
    return [[[self alloc] initWithObjects:objects forKeys:keys] autorelease];
}

@end

/* ---- NSMutableDictionary */

@implementation NSMutableDictionary

+ (instancetype)allocWithZone:(NSZone *)zone {
    return self == [NSMutableDictionary class] ? (id)&mutable_placeholder : [super allocWithZone:zone];
}

- (void)setObject:(id)object forKey:(id<NSCopying>)key {
    (void)object, (void)key;
    raise_abstract(self, _cmd);
}
- (void)removeObjectForKey:(id)key {
    (void)key;
    raise_abstract(self, _cmd);
}

- (instancetype)init { return [super init]; }
- (instancetype)initWithCapacity:(NSUInteger)capacity {
    (void)capacity;
    return [self init];
}
- (instancetype)initWithObjects:(const id [])objects forKeys:(const id<NSCopying> [])keys count:(NSUInteger)count {
    check_objects(self, _cmd, objects, (const id *)keys, count);
    self = [self init];
    for (NSUInteger i = 0; i < count; i++)
        [self setObject:objects[i] forKey:keys[i]];
    return self;
}
+ (instancetype)dictionaryWithCapacity:(NSUInteger)capacity { return [[[self alloc] initWithCapacity:capacity] autorelease]; }

- (void)addEntriesFromDictionary:(NSDictionary *)other {
    ENTRIES(keys, values, count, other);
    for (CFIndex i = 0; i < count; i++)
        [self setObject:(id)values[i] forKey:(id)keys[i]];
}
- (void)removeAllObjects { [self removeObjectsForKeys:[self allKeys]]; }
- (void)removeObjectsForKeys:(NSArray *)keys {
    for (NSUInteger i = 0; i < [keys count]; i++)
        [self removeObjectForKey:[keys objectAtIndex:i]];
}
- (void)setDictionary:(NSDictionary *)other {
    if (other == self)
        return;
    [self removeAllObjects];
    [self addEntriesFromDictionary:other];
}
- (void)setObject:(id)object forKeyedSubscript:(id<NSCopying>)key {
    check_key(self, _cmd, key);
    if (object)
        [self setObject:object forKey:key];
    else
        [self removeObjectForKey:key];
}

@end

/* ---- The classes that programs do not see */

/* Of equal keys the first wins in an immutable one, and the last in a mutable one, as on a Mac. */
static id make(bool is_mutable, const id *objects, const id *keys, NSUInteger count) {
    TqDictionaryLayout *made = create(NULL, is_mutable, &TqHoldCopied, &TqHoldObjects, (CFIndex)count);
    for (NSUInteger i = 0; made && i < count; i++)
        TqTablePut(&made->table, keys[i], objects[i], is_mutable ? TqPutAlways : TqPutIfAbsent);
    return (id)made;
}

@interface TqDictionaryPlaceholder : NSDictionary
@end
@implementation TqDictionaryPlaceholder
- (instancetype)init { return EMPTY; }
- (instancetype)initWithObjects:(const id [])objects forKeys:(const id<NSCopying> [])keys count:(NSUInteger)count {
    check_objects(self, _cmd, objects, (const id *)keys, count);
    return count ? make(false, objects, (const id *)keys, count) : EMPTY;
}
TQ_NEVER_COUNTED
@end

@interface TqMutableDictionaryPlaceholder : NSMutableDictionary
@end
@implementation TqMutableDictionaryPlaceholder
- (instancetype)init { return make(true, NULL, NULL, 0); }
- (instancetype)initWithObjects:(const id [])objects forKeys:(const id<NSCopying> [])keys count:(NSUInteger)count {
    check_objects(self, _cmd, objects, (const id *)keys, count);
    return make(true, objects, (const id *)keys, count);
}
TQ_NEVER_COUNTED
@end

#define TABLE (&((TqDictionaryLayout *)(void *)self)->table)
#define FAST_DICTIONARY                                                                             \
    - (NSUInteger)count { return (NSUInteger)TABLE->count; }                                        \
    - (id)objectForKey:(id)key {                                                                    \
        if (!key && TABLE->key->equality == TqEqualObjects)                                         \
            return nil;                                                                             \
        CFIndex place = TqTableFind(TABLE, key);                                                    \
        return place < 0 ? nil : (id)TqTableValue(TABLE, place);                                    \
    }                                                                                               \
    - (NSEnumerator *)keyEnumerator { return TqEnumeratorOfTable(self, TABLE, false); }             \
    - (NSEnumerator *)objectEnumerator { return TqEnumeratorOfTable(self, TABLE, true); }           \
    - (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state                       \
                                      objects:(id __unsafe_unretained [])buffer                     \
                                        count:(NSUInteger)room {                                    \
        return TqEnumerateTable(state, buffer, room, TABLE);                                        \
    }                                                                                               \
    - (void)dealloc {                                                                               \
        TqTableEnd(TABLE);                                                                          \
        TqDestroy(self);                                                                            \
        return;                                                                                     \
        [super dealloc]; /* not reached: TqDestroy has ended the object */                          \
    }

@interface TqDictionary : NSDictionary
@end
@implementation TqDictionary
FAST_DICTIONARY
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}
@end

@interface TqMutableDictionary : NSMutableDictionary
@end
@implementation TqMutableDictionary
FAST_DICTIONARY
- (void)setObject:(id)object forKey:(id<NSCopying>)key {
    check_key(self, _cmd, key);
    if (!object)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: object cannot be nil (key: %s)", object_getClassName(self), sel_getName(_cmd),
                [[(id)key description] UTF8String]);
    TqTablePut(TABLE, key, object, TqPutAlways);
}
- (void)removeObjectForKey:(id)key {
    check_key(self, _cmd, key);
    TqTableRemove(TABLE, key);
}
- (void)removeAllObjects { TqTableRemoveAll(TABLE); }
@end

/* @{…} of constants on Mach-O, and our one empty dictionary (docs/lld/constants.md §6.1). */
TQ_PUBLIC_CLASS
@interface NSConstantDictionary : NSDictionary
@end

#define CONSTANT(D) ((const TqConstantDictionaryLayout *)(const void *)(D))

/* The compiler sorted the keys by code point, and the search goes by unit, as on a Mac. */
static CFIndex find_constant(const TqConstantDictionaryLayout *dictionary, id key) {
    const id *keys = dictionary->keys;
    if (!(dictionary->options & TqConstantDictionaryIsSorted)) {
        for (CFIndex i = 0; i < (CFIndex)dictionary->count; i++)
            if ([key isEqual:keys[i]])
                return i;
        return -1;
    }
    if (![key isKindOfClass:[NSString class]])
        return -1;
    CFIndex low = 0, high = (CFIndex)dictionary->count;
    while (low < high) {
        CFIndex middle = low + (high - low) / 2;
        CFComparisonResult order = CFStringCompare((CFStringRef)key, (CFStringRef)keys[middle], 0);
        if (order == kCFCompareEqualTo)
            return middle;
        if (order < 0)
            high = middle;
        else
            low = middle + 1;
    }
    return -1;
}

@interface TqConstantKeyEnumerator : NSEnumerator {
    const TqConstantDictionaryLayout *_dictionary;
    uint64_t _next;
}
@end
@implementation TqConstantKeyEnumerator
- (id)initWithDictionary:(NSDictionary *)dictionary {
    self = [super init];
    _dictionary = CONSTANT(dictionary);
    return self;
}
- (id)nextObject { return _next < _dictionary->count ? ((const id *)_dictionary->keys)[_next++] : nil; }
@end

@implementation NSConstantDictionary
+ (instancetype)allocWithZone:(NSZone *)zone {
    (void)zone;
    TqFail("+[%s alloc]: the class has only the compiler's instances", class_getName(self));
}
- (NSUInteger)count { return CONSTANT(self)->count; }
- (id)objectForKey:(id)key {
    CFIndex place = key ? find_constant(CONSTANT(self), key) : -1;
    return place < 0 ? nil : ((const id *)CONSTANT(self)->objects)[place];
}
- (NSEnumerator *)keyEnumerator { return [[[TqConstantKeyEnumerator alloc] initWithDictionary:self] autorelease]; }
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state objects:(id __unsafe_unretained [])buffer count:(NSUInteger)room {
    (void)buffer, (void)room;
    return TqEnumerateValues(state, CONSTANT(self)->keys, (CFIndex)CONSTANT(self)->count, NULL);
}
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return self;
}
TQ_NEVER_COUNTED
@end

/* ---- CFDictionary */

const void *TqRetainCallBack(CFAllocatorRef allocator, const void *value);
void TqReleaseCallBack(CFAllocatorRef allocator, const void *value);
const void *TqCopyStringCallBack(CFAllocatorRef allocator, const void *value) { return CFStringCreateCopy(allocator, value); }

const CFDictionaryKeyCallBacks kCFTypeDictionaryKeyCallBacks = {0, TqRetainCallBack, TqReleaseCallBack, CFCopyDescription, CFEqual, CFHash};
const CFDictionaryKeyCallBacks kCFCopyStringDictionaryKeyCallBacks = {0, TqCopyStringCallBack, TqReleaseCallBack, CFCopyDescription, CFEqual, CFHash};
const CFDictionaryValueCallBacks kCFTypeDictionaryValueCallBacks = {0, TqRetainCallBack, TqReleaseCallBack, CFCopyDescription, CFEqual};

static const TqHold *hold_from_keys(const CFDictionaryKeyCallBacks *callbacks) {
    return !callbacks ? &TqHoldNothing
        : TqHoldMake(&(TqHold){.retain = callbacks->retain, .release = callbacks->release, .describe = callbacks->copyDescription,
                               .equal = callbacks->equal, .hash = callbacks->hash});
}
static const TqHold *hold_from_values(const CFDictionaryValueCallBacks *callbacks) {
    if (!callbacks)
        return &TqHoldNothing;
    bool ours = callbacks->equal == CFEqual && callbacks->retain == TqRetainCallBack;
    return TqHoldMake(&(TqHold){.retain = callbacks->retain, .release = callbacks->release, .describe = callbacks->copyDescription,
                                .equal = callbacks->equal, .hash = ours ? CFHash : NULL});
}

#define DICTIONARY(D) ((NSDictionary *)(D))
#define MUTABLE(D) ((NSMutableDictionary *)(D))

CFTypeID CFDictionaryGetTypeID(void) { return TqTypeDictionary; }

CFDictionaryRef CFDictionaryCreate(CFAllocatorRef allocator, const void **keys, const void **values, CFIndex count,
                                   const CFDictionaryKeyCallBacks *key_callbacks, const CFDictionaryValueCallBacks *value_callbacks) {
    TqDictionaryLayout *made = create(allocator, false, hold_from_keys(key_callbacks), hold_from_values(value_callbacks), count);
    for (CFIndex i = 0; made && i < count; i++)
        TqTablePut(&made->table, keys[i], values[i], TqPutIfAbsent);
    return (CFDictionaryRef)made;
}
CFMutableDictionaryRef CFDictionaryCreateMutable(CFAllocatorRef allocator, CFIndex capacity, const CFDictionaryKeyCallBacks *key_callbacks,
                                                 const CFDictionaryValueCallBacks *value_callbacks) {
    (void)capacity;
    return create(allocator, true, hold_from_keys(key_callbacks), hold_from_values(value_callbacks), 0);
}

static void *create_copy(CFAllocatorRef allocator, bool is_mutable, CFDictionaryRef dictionary) {
    ENTRIES(keys, values, count, DICTIONARY(dictionary));
    TqTable *table = table_in(dictionary);
    TqDictionaryLayout *made = create(allocator, is_mutable, table ? TqHoldKeep(table->key) : &TqHoldCopied,
                                      table ? TqHoldKeep(table->value) : &TqHoldObjects, count);
    for (CFIndex i = 0; made && i < count; i++)
        TqTablePut(&made->table, keys[i], values[i], TqPutIfAbsent);
    return made;
}
CFDictionaryRef CFDictionaryCreateCopy(CFAllocatorRef allocator, CFDictionaryRef dictionary) {
    if (TqAllocatorIsStatic(allocator) && (TQ_IS(dictionary, TqDictionary) || TQ_IS(dictionary, NSConstantDictionary)))
        return CFRetain(dictionary);
    return create_copy(allocator, false, dictionary);
}
CFMutableDictionaryRef CFDictionaryCreateMutableCopy(CFAllocatorRef allocator, CFIndex capacity, CFDictionaryRef dictionary) {
    (void)capacity;
    return create_copy(allocator, true, dictionary);
}

CFIndex CFDictionaryGetCount(CFDictionaryRef dictionary) { return (CFIndex)[DICTIONARY(dictionary) count]; }

Boolean CFDictionaryGetValueIfPresent(CFDictionaryRef dictionary, const void *key, const void **value) {
    const void *found;
    TqTable *table = table_in(dictionary);
    if (table) {
        CFIndex place = !key && table->key->equality == TqEqualObjects ? -1 : TqTableFind(table, key);
        if (place < 0)
            return false;
        found = TqTableValue(table, place);
    } else {
        found = [DICTIONARY(dictionary) objectForKey:(id)key];
        if (!found)
            return false;
    }
    if (value)
        *value = found;
    return true;
}
const void *CFDictionaryGetValue(CFDictionaryRef dictionary, const void *key) {
    const void *value = NULL;
    CFDictionaryGetValueIfPresent(dictionary, key, &value);
    return value;
}
Boolean CFDictionaryContainsKey(CFDictionaryRef dictionary, const void *key) {
    return CFDictionaryGetValueIfPresent(dictionary, key, NULL);
}
CFIndex CFDictionaryGetCountOfKey(CFDictionaryRef dictionary, const void *key) { return CFDictionaryContainsKey(dictionary, key); }
CFIndex CFDictionaryGetCountOfValue(CFDictionaryRef dictionary, const void *value) {
    TqTable *table = table_in(dictionary);
    const TqHold *hold = table ? table->value : &TqHoldObjects;
    ENTRIES(keys, values, count, DICTIONARY(dictionary));
    CFIndex found = 0;
    for (CFIndex i = 0; i < count; i++)
        found += TqHoldEqual(hold, value, values[i]);
    return found;
}
Boolean CFDictionaryContainsValue(CFDictionaryRef dictionary, const void *value) {
    return CFDictionaryGetCountOfValue(dictionary, value) > 0;
}
void CFDictionaryGetKeysAndValues(CFDictionaryRef dictionary, const void **keys, const void **values) {
    ENTRIES(own_keys, own_values, count, DICTIONARY(dictionary));
    if (keys && count)
        memcpy(keys, own_keys, (size_t)count * sizeof *keys);
    if (values && count)
        memcpy(values, own_values, (size_t)count * sizeof *values);
}
void CFDictionaryApplyFunction(CFDictionaryRef dictionary, CFDictionaryApplierFunction function, void *context) {
    ENTRIES(keys, values, count, DICTIONARY(dictionary));
    for (CFIndex i = 0; i < count; i++)
        function(keys[i], values[i], context);
}

/* An immutable one is left as it is. */
static TqTable *mutable_table(CFMutableDictionaryRef dictionary) {
    return TQ_IS(dictionary, TqMutableDictionary) ? table_in(dictionary) : NULL;
}
void CFDictionaryAddValue(CFMutableDictionaryRef dictionary, const void *key, const void *value) {
    TqTable *table = mutable_table(dictionary);
    if (table)
        TqTablePut(table, key, value, TqPutIfAbsent);
    else if (![MUTABLE(dictionary) objectForKey:(id)key])
        [MUTABLE(dictionary) setObject:(id)value forKey:(id)key];
}
void CFDictionarySetValue(CFMutableDictionaryRef dictionary, const void *key, const void *value) {
    TqTable *table = mutable_table(dictionary);
    if (table)
        TqTablePut(table, key, value, TqPutAlways);
    else
        [MUTABLE(dictionary) setObject:(id)value forKey:(id)key];
}
void CFDictionaryReplaceValue(CFMutableDictionaryRef dictionary, const void *key, const void *value) {
    TqTable *table = mutable_table(dictionary);
    if (table)
        TqTablePut(table, key, value, TqPutIfPresent);
    else if ([MUTABLE(dictionary) objectForKey:(id)key])
        [MUTABLE(dictionary) setObject:(id)value forKey:(id)key];
}
void CFDictionaryRemoveValue(CFMutableDictionaryRef dictionary, const void *key) {
    TqTable *table = mutable_table(dictionary);
    if (table)
        TqTableRemove(table, key);
    else
        [MUTABLE(dictionary) removeObjectForKey:(id)key];
}
void CFDictionaryRemoveAllValues(CFMutableDictionaryRef dictionary) { [MUTABLE(dictionary) removeAllObjects]; }

/* What CFCopyDescription says if keys or values are no objects, or NULL. */
CFStringRef TqDictionaryCopyDescription(CFTypeRef dictionary, const char *head) {
    TqTable *table = table_in(dictionary);
    if (!table || (TqHoldsObjects(table->key) && TqHoldsObjects(table->value)))
        return NULL;
    CFMutableStringRef text = CFStringCreateMutable(NULL, 0);
    CFStringAppendFormat(text, NULL, CFSTR("%s{type = %s dict, count = %ld,\nentries =>\n"), head,
                         TQ_IS(dictionary, TqDictionary) ? "immutable" : "mutable", table->count);
    for (CFIndex i = -1; TqTableNext(table, &i);) {
        const void *parts[] = {TqTableKey(table, i), TqTableValue(table, i)};
        const TqHold *holds[] = {table->key, table->value};
        CFStringAppendFormat(text, NULL, CFSTR("\t%ld : "), i);
        for (int j = 0; j < 2; j++) {
            CFStringRef one = holds[j]->describe ? holds[j]->describe(parts[j])
                                                 : CFStringCreateWithFormat(NULL, NULL, CFSTR("<%p>"), parts[j]);
            if (one) {
                CFStringAppend(text, one);
                CFRelease(one);
            }
            CFStringAppend(text, j ? CFSTR("\n") : CFSTR(" = "));
        }
    }
    CFStringAppend(text, CFSTR("}\n"));
    return text;
}
