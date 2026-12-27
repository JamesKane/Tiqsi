/* SPDX-License-Identifier: BSD-2-Clause */
/* NSOrderedSet and NSMutableOrderedSet (docs/lld/hash-tables.md §6). The methods of the abstract classes stand on count,
   objectAtIndex: and indexOfObject:, and on the three of a mutable one. What takes an NSIndexSet is in Foundation. */
#import <Foundation/NSArray.h>
#import <Foundation/NSOrderedSet.h>
#import <Foundation/NSSet.h>
#import <Foundation/NSString.h>

#include "TqEnumerators.h"
#include "TqRuntime.h"
#include "TqUncounted.h"

typedef struct {
    TqInstance base;
    TqList list; /* the table holds the objects */
    TqTable table;
} TqOrderedSetLayout;

TQ_DECLARE_CLASS(TqOrderedSet);
TQ_DECLARE_CLASS(TqMutableOrderedSet);
TQ_DECLARE_CLASS(TqOrderedSetPlaceholder);
TQ_DECLARE_CLASS(TqMutableOrderedSetPlaceholder);
static const TqInstance set_placeholder = {TQ_CLASS_ADDRESS(TqOrderedSetPlaceholder), TqTypeObject};
static const TqInstance mutable_placeholder = {TQ_CLASS_ADDRESS(TqMutableOrderedSetPlaceholder), TqTypeObject};

static void insert(TqOrderedSetLayout *set, CFIndex index, const void *object) {
    if (TqTablePut(&set->table, object, NULL, TqPutIfAbsent))
        return;
    TqListChange(&set->list, CFRangeMake(index, 0), 1);
    TqListValues(&set->list)[index] = object;
}

static id make(bool is_mutable, const void *const *objects, CFIndex count) {
    TqOrderedSetLayout *set = TqCreate(NULL, is_mutable ? TQ_CLASS_ADDRESS(TqMutableOrderedSet) : TQ_CLASS_ADDRESS(TqOrderedSet),
                                       TqTypeObject, sizeof *set);
    if (!set)
        return nil;
    TqTableBegin(&set->table, TqTableOfKeys, &TqHoldObjects, NULL, NULL, count);
    for (CFIndex i = 0; i < count; i++)
        insert(set, set->list.count, objects[i]);
    return (id)set;
}

/* ---- Wrong arguments */

static _Noreturn void raise_abstract(id self, SEL selector) {
    TqRaise(TqInvalidArgument, "*** -%s only defined for abstract class.  Define -[%s %s]!", sel_getName(selector),
            object_getClassName(self), sel_getName(selector));
}
static _Noreturn void raise_index(id self, SEL selector, NSUInteger index, NSUInteger count) {
    if (count == 0)
        TqRaise(TqRangeException, "*** -[%s %s]: index %lu beyond bounds for empty ordered set", object_getClassName(self),
                sel_getName(selector), index);
    TqRaise(TqRangeException, "*** -[%s %s]: index %lu beyond bounds [0 .. %lu]", object_getClassName(self), sel_getName(selector),
            index, count - 1);
}
static void check_range(id self, SEL selector, NSRange range, NSUInteger count) {
    if (range.location > count || range.length > count - range.location)
        TqRaise(TqRangeException, "*** -[%s %s]: range {%lu, %lu} extends beyond bounds for ordered set of %lu",
                object_getClassName(self), sel_getName(selector), range.location, range.length, count);
}
static void check_object(id self, SEL selector, id object) {
    if (!object)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: object cannot be nil", object_getClassName(self), sel_getName(selector));
}
static void check_block(id self, SEL selector, id block) {
    if (!block)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: block cannot be nil", object_getClassName(self), sel_getName(selector));
}
static void check_objects(id self, SEL selector, const id *objects, NSUInteger count) {
    if (count > LONG_MAX / 16 || (count && !objects))
        TqRaise(TqInvalidArgument, "*** -[%s %s]: count (%lu) of objects array is ridiculous", object_getClassName(self),
                sel_getName(selector), count);
    for (NSUInteger i = 0; i < count; i++)
        if (!objects[i])
            TqRaise(TqInvalidArgument, "*** -[%s %s]: attempt to insert nil object from objects[%lu]", object_getClassName(self),
                    sel_getName(selector), i);
}

#define MEMBERS(NAME, COUNT, SET)                                                                   \
    CFIndex COUNT = (CFIndex)[(SET) count];                                                         \
    TQ_ROOM(NAME, COUNT);                                                                           \
    if (COUNT)                                                                                      \
        [(SET) getObjects:(id *)NAME range:NSMakeRange(0, (NSUInteger)COUNT)]

@implementation NSOrderedSet

+ (instancetype)allocWithZone:(NSZone *)zone {
    return self == [NSOrderedSet class] ? (id)&set_placeholder : [super allocWithZone:zone];
}

- (NSUInteger)count { raise_abstract(self, _cmd); }
- (id)objectAtIndex:(NSUInteger)index {
    (void)index;
    raise_abstract(self, _cmd);
}
- (NSUInteger)indexOfObject:(id)object {
    (void)object;
    raise_abstract(self, _cmd);
}
- (instancetype)init { return [super init]; }
- (instancetype)initWithObjects:(const id [])objects count:(NSUInteger)count {
    (void)objects, (void)count;
    raise_abstract(self, _cmd);
}

- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    MEMBERS(members, count, self);
    return make(false, members, count);
}
- (id)mutableCopyWithZone:(NSZone *)zone {
    (void)zone;
    MEMBERS(members, count, self);
    return make(true, members, count);
}

- (void)getObjects:(id __unsafe_unretained [])objects range:(NSRange)range {
    check_range(self, _cmd, range, [self count]);
    for (NSUInteger i = 0; i < range.length; i++)
        objects[i] = [self objectAtIndex:range.location + i];
}
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state objects:(id __unsafe_unretained [])buffer count:(NSUInteger)room {
    return TqEnumerateList(state, buffer, room, self);
}
- (NSEnumerator *)objectEnumerator { return TqEnumeratorOfList(self, false); }
- (NSEnumerator *)reverseObjectEnumerator { return TqEnumeratorOfList(self, true); }

- (id)objectAtIndexedSubscript:(NSUInteger)index { return [self objectAtIndex:index]; }
- (id)firstObject { return [self count] ? [self objectAtIndex:0] : nil; }
- (id)lastObject {
    NSUInteger count = [self count];
    return count ? [self objectAtIndex:count - 1] : nil;
}
- (BOOL)containsObject:(id)object { return object && [self indexOfObject:object] != NSNotFound; }

- (BOOL)isEqualToOrderedSet:(NSOrderedSet *)other {
    if (self == other)
        return YES;
    NSUInteger count = [self count];
    if (!other || [other count] != count)
        return NO;
    for (NSUInteger i = 0; i < count; i++)
        if (!TqHoldEqual(&TqHoldObjects, [self objectAtIndex:i], [other objectAtIndex:i]))
            return NO;
    return YES;
}
- (BOOL)isEqual:(id)object {
    return self == object || ([object isKindOfClass:[NSOrderedSet class]] && [self isEqualToOrderedSet:object]);
}
- (NSUInteger)hash { return [self count]; }

static BOOL has_any(NSOrderedSet *self, id other) {
    for (id object in self)
        if ([other containsObject:object])
            return YES;
    return NO;
}
static BOOL has_all(NSOrderedSet *self, id other) {
    for (id object in self)
        if (![other containsObject:object])
            return NO;
    return YES;
}
- (BOOL)intersectsOrderedSet:(NSOrderedSet *)other { return has_any(self, other); }
- (BOOL)intersectsSet:(NSSet *)other { return has_any(self, other); }
- (BOOL)isSubsetOfOrderedSet:(NSOrderedSet *)other { return has_all(self, other); }
- (BOOL)isSubsetOfSet:(NSSet *)other { return has_all(self, other); }

- (NSArray *)array {
    MEMBERS(members, count, self);
    return [NSArray arrayWithObjects:(const id *)members count:(NSUInteger)count];
}
- (NSSet *)set {
    MEMBERS(members, count, self);
    return [NSSet setWithObjects:(const id *)members count:(NSUInteger)count];
}
- (NSOrderedSet *)reversedOrderedSet {
    MEMBERS(members, count, self);
    for (CFIndex i = 0; i < count / 2; i++) {
        const void *other = members[count - 1 - i];
        members[count - 1 - i] = members[i];
        members[i] = other;
    }
    return [make(false, members, count) autorelease];
}

- (void)enumerateObjectsWithOptions:(NSEnumerationOptions)options usingBlock:(void (^)(id, NSUInteger, BOOL *))block {
    check_block(self, _cmd, block);
    BOOL stop = NO;
    if (options & NSEnumerationReverse) {
        for (NSUInteger i = [self count]; i-- > 0 && !stop;)
            if (i < [self count])
                block([self objectAtIndex:i], i, &stop);
    } else {
        for (NSUInteger i = 0; !stop && i < [self count]; i++)
            block([self objectAtIndex:i], i, &stop);
    }
}
- (void)enumerateObjectsUsingBlock:(void (^)(id, NSUInteger, BOOL *))block {
    check_block(self, _cmd, block);
    [self enumerateObjectsWithOptions:0 usingBlock:block];
}
- (NSUInteger)indexOfObjectWithOptions:(NSEnumerationOptions)options passingTest:(BOOL (^)(id, NSUInteger, BOOL *))test {
    check_block(self, _cmd, test);
    __block NSUInteger found = NSNotFound;
    [self enumerateObjectsWithOptions:options usingBlock:^(id object, NSUInteger index, BOOL *stop) {
        if (test(object, index, stop)) {
            found = index;
            *stop = YES;
        }
    }];
    return found;
}
- (NSUInteger)indexOfObjectPassingTest:(BOOL (^)(id, NSUInteger, BOOL *))test {
    return [self indexOfObjectWithOptions:0 passingTest:test];
}
- (NSUInteger)indexOfObject:(id)object inSortedRange:(NSRange)range options:(NSBinarySearchingOptions)options
            usingComparator:(NSComparator)comparator {
    return [[self array] indexOfObject:object inSortedRange:range options:options usingComparator:comparator];
}
- (NSArray *)sortedArrayWithOptions:(NSSortOptions)options usingComparator:(NSComparator)comparator {
    return [[self array] sortedArrayWithOptions:options usingComparator:comparator];
}
- (NSArray *)sortedArrayUsingComparator:(NSComparator)comparator {
    return [[self array] sortedArrayUsingComparator:comparator];
}

- (NSString *)descriptionWithLocale:(id)locale indent:(NSUInteger)depth {
    NSMutableString *text = [NSMutableString string];
    TqAppendDepth(text, depth);
    [text appendString:@"{(\n"];
    NSUInteger count = [self count];
    for (NSUInteger i = 0; i < count; i++) {
        TqAppendDepth(text, depth + 1);
        [text appendString:TqDescribeElement([self objectAtIndex:i], locale, depth + 1)];
        [text appendString:i + 1 < count ? @",\n" : @"\n"];
    }
    TqAppendDepth(text, depth);
    [text appendString:@")}"];
    return text;
}
- (NSString *)descriptionWithLocale:(id)locale { return [self descriptionWithLocale:locale indent:0]; }
- (NSString *)description { return [self descriptionWithLocale:nil]; }

/* ---- Making */

#define COLLECT(NAME, COUNT, FIRST)                                                                 \
    CFIndex COUNT = 0;                                                                              \
    va_list arguments;                                                                              \
    va_start(arguments, FIRST);                                                                     \
    for (id each = FIRST; each; each = va_arg(arguments, id))                                       \
        COUNT++;                                                                                    \
    va_end(arguments);                                                                              \
    TQ_ROOM(NAME, COUNT);                                                                           \
    va_start(arguments, FIRST);                                                                     \
    for (CFIndex i = 0; i < COUNT; i++)                                                             \
        NAME[i] = i ? va_arg(arguments, id) : FIRST;                                                \
    va_end(arguments)

static id init_with(NSOrderedSet *self, SEL selector, id list, NSRange range, BOOL copy) {
    check_range(list, selector, range, [list count]);
    TQ_ROOM(objects, (CFIndex)range.length);
    [(NSArray *)list getObjects:(id *)objects range:range];
    for (NSUInteger i = 0; copy && i < range.length; i++)
        objects[i] = [[(id)objects[i] copyWithZone:nil] autorelease];
    return [self initWithObjects:(const id *)objects count:range.length];
}
#define ALL(LIST) NSMakeRange(0, [(LIST) count])

- (instancetype)initWithObject:(id)object { return [self initWithObjects:&object count:1]; }
- (instancetype)initWithObjects:(id)first, ... {
    COLLECT(objects, count, first);
    return [self initWithObjects:(const id *)objects count:(NSUInteger)count];
}
- (instancetype)initWithOrderedSet:(NSOrderedSet *)set range:(NSRange)range copyItems:(BOOL)copy {
    return init_with(self, _cmd, set, range, copy);
}
- (instancetype)initWithOrderedSet:(NSOrderedSet *)set copyItems:(BOOL)copy { return init_with(self, _cmd, set, ALL(set), copy); }
- (instancetype)initWithOrderedSet:(NSOrderedSet *)set { return init_with(self, _cmd, set, ALL(set), NO); }
- (instancetype)initWithArray:(NSArray *)array range:(NSRange)range copyItems:(BOOL)copy {
    return init_with(self, _cmd, array, range, copy);
}
- (instancetype)initWithArray:(NSArray *)array copyItems:(BOOL)copy { return init_with(self, _cmd, array, ALL(array), copy); }
- (instancetype)initWithArray:(NSArray *)array { return init_with(self, _cmd, array, ALL(array), NO); }
- (instancetype)initWithSet:(NSSet *)set copyItems:(BOOL)copy { return [self initWithArray:[set allObjects] copyItems:copy]; }
- (instancetype)initWithSet:(NSSet *)set { return [self initWithSet:set copyItems:NO]; }

+ (instancetype)orderedSet { return [[[self alloc] init] autorelease]; }
+ (instancetype)orderedSetWithObject:(id)object { return [[[self alloc] initWithObject:object] autorelease]; }
+ (instancetype)orderedSetWithObjects:(const id [])objects count:(NSUInteger)count {
    return [[[self alloc] initWithObjects:objects count:count] autorelease];
}
+ (instancetype)orderedSetWithObjects:(id)first, ... {
    COLLECT(objects, count, first);
    return [[[self alloc] initWithObjects:(const id *)objects count:(NSUInteger)count] autorelease];
}
+ (instancetype)orderedSetWithOrderedSet:(NSOrderedSet *)set { return [[[self alloc] initWithOrderedSet:set] autorelease]; }
+ (instancetype)orderedSetWithOrderedSet:(NSOrderedSet *)set range:(NSRange)range copyItems:(BOOL)copy {
    return [[[self alloc] initWithOrderedSet:set range:range copyItems:copy] autorelease];
}
+ (instancetype)orderedSetWithArray:(NSArray *)array { return [[[self alloc] initWithArray:array] autorelease]; }
+ (instancetype)orderedSetWithArray:(NSArray *)array range:(NSRange)range copyItems:(BOOL)copy {
    return [[[self alloc] initWithArray:array range:range copyItems:copy] autorelease];
}
+ (instancetype)orderedSetWithSet:(NSSet *)set { return [[[self alloc] initWithSet:set] autorelease]; }
+ (instancetype)orderedSetWithSet:(NSSet *)set copyItems:(BOOL)copy {
    return [[[self alloc] initWithSet:set copyItems:copy] autorelease];
}

@end

@implementation NSMutableOrderedSet

+ (instancetype)allocWithZone:(NSZone *)zone {
    return self == [NSMutableOrderedSet class] ? (id)&mutable_placeholder : [super allocWithZone:zone];
}

- (void)insertObject:(id)object atIndex:(NSUInteger)index {
    (void)object, (void)index;
    raise_abstract(self, _cmd);
}
- (void)removeObjectAtIndex:(NSUInteger)index {
    (void)index;
    raise_abstract(self, _cmd);
}
- (void)replaceObjectAtIndex:(NSUInteger)index withObject:(id)object {
    (void)object, (void)index;
    raise_abstract(self, _cmd);
}

- (instancetype)init { return [super init]; }
- (instancetype)initWithCapacity:(NSUInteger)capacity {
    (void)capacity;
    return [self init];
}
- (instancetype)initWithObjects:(const id [])objects count:(NSUInteger)count {
    check_objects(self, _cmd, objects, count);
    self = [self init];
    [self addObjects:objects count:count];
    return self;
}
+ (instancetype)orderedSetWithCapacity:(NSUInteger)capacity { return [[[self alloc] initWithCapacity:capacity] autorelease]; }

- (void)addObject:(id)object {
    check_object(self, _cmd, object);
    if (![self containsObject:object])
        [self insertObject:object atIndex:[self count]];
}
- (void)addObjects:(const id [])objects count:(NSUInteger)count {
    for (NSUInteger i = 0; i < count; i++)
        [self addObject:objects[i]];
}
- (void)addObjectsFromArray:(NSArray *)array {
    MEMBERS(objects, count, array);
    [self addObjects:(const id *)objects count:(NSUInteger)count];
}
- (void)exchangeObjectAtIndex:(NSUInteger)a withObjectAtIndex:(NSUInteger)b {
    NSUInteger count = [self count];
    if (a >= count || b >= count)
        raise_index(self, _cmd, a >= count ? a : b, count);
    if (a == b)
        return;
    NSUInteger low = MIN(a, b), high = MAX(a, b);
    id first = [[self objectAtIndex:low] retain], second = [[self objectAtIndex:high] retain];
    [self removeObjectAtIndex:high];
    [self removeObjectAtIndex:low];
    [self insertObject:second atIndex:low];
    [self insertObject:first atIndex:high];
    [first release];
    [second release];
}
- (void)setObject:(id)object atIndex:(NSUInteger)index {
    if (index == [self count])
        [self addObject:object];
    else
        [self replaceObjectAtIndex:index withObject:object];
}
- (void)setObject:(id)object atIndexedSubscript:(NSUInteger)index { [self setObject:object atIndex:index]; }

- (void)removeObjectsInRange:(NSRange)range {
    check_range(self, _cmd, range, [self count]);
    for (NSUInteger i = NSMaxRange(range); i-- > range.location;)
        [self removeObjectAtIndex:i];
}
- (void)removeAllObjects { [self removeObjectsInRange:ALL(self)]; }
- (void)removeObject:(id)object {
    NSUInteger index = object ? [self indexOfObject:object] : NSNotFound;
    if (index != NSNotFound)
        [self removeObjectAtIndex:index];
}
- (void)removeObjectsInArray:(NSArray *)array {
    MEMBERS(objects, count, array);
    for (CFIndex i = 0; i < count; i++)
        [self removeObject:(id)objects[i]];
}
- (void)replaceObjectsInRange:(NSRange)range withObjects:(const id [])objects count:(NSUInteger)count {
    check_objects(self, _cmd, objects, count);
    [self removeObjectsInRange:range];
    for (NSUInteger i = 0, place = range.location; i < count; i++)
        if (![self containsObject:objects[i]])
            [self insertObject:objects[i] atIndex:place++];
}

static void keep(NSMutableOrderedSet *self, id other, BOOL kept) {
    for (NSUInteger i = [self count]; i-- > 0;)
        if ([other containsObject:[self objectAtIndex:i]] != kept)
            [self removeObjectAtIndex:i];
}
- (void)intersectOrderedSet:(NSOrderedSet *)other { keep(self, other, YES); }
- (void)intersectSet:(NSSet *)other { keep(self, other, YES); }
- (void)minusOrderedSet:(NSOrderedSet *)other { keep(self, other, NO); }
- (void)minusSet:(NSSet *)other { keep(self, other, NO); }
- (void)unionOrderedSet:(NSOrderedSet *)other { [self addObjectsFromArray:[other array]]; }
- (void)unionSet:(NSSet *)other { [self addObjectsFromArray:[other allObjects]]; }

- (void)sortRange:(NSRange)range options:(NSSortOptions)options usingComparator:(NSComparator)comparator {
    (void)options;
    check_block(self, _cmd, comparator);
    check_range(self, _cmd, range, [self count]);
    TQ_ROOM(objects, (CFIndex)range.length);
    [self getObjects:(id *)objects range:range];
    TqSort(objects, (CFIndex)range.length, TqCompareByBlock, comparator);
    NSArray *sorted = [NSArray arrayWithObjects:(const id *)objects count:range.length];
    [self removeObjectsInRange:range];
    for (NSUInteger i = 0; i < range.length; i++)
        [self insertObject:[sorted objectAtIndex:i] atIndex:range.location + i];
}
- (void)sortWithOptions:(NSSortOptions)options usingComparator:(NSComparator)comparator {
    [self sortRange:ALL(self) options:options usingComparator:comparator];
}
- (void)sortUsingComparator:(NSComparator)comparator { [self sortWithOptions:0 usingComparator:comparator]; }

@end

/* ---- The classes that programs do not see */

@interface TqOrderedSetPlaceholder : NSOrderedSet
@end
@implementation TqOrderedSetPlaceholder
- (instancetype)init { return make(false, NULL, 0); }
- (instancetype)initWithObjects:(const id [])objects count:(NSUInteger)count {
    check_objects(self, _cmd, objects, count);
    return make(false, (const void *const *)objects, (CFIndex)count);
}
TQ_NEVER_COUNTED
@end

@interface TqMutableOrderedSetPlaceholder : NSMutableOrderedSet
@end
@implementation TqMutableOrderedSetPlaceholder
- (instancetype)init { return make(true, NULL, 0); }
- (instancetype)initWithObjects:(const id [])objects count:(NSUInteger)count {
    check_objects(self, _cmd, objects, count);
    return make(true, (const void *const *)objects, (CFIndex)count);
}
TQ_NEVER_COUNTED
@end

#define LAYOUT ((TqOrderedSetLayout *)(void *)self)
#define FAST_ORDERED_SET                                                                            \
    - (NSUInteger)count { return (NSUInteger)LAYOUT->list.count; }                                  \
    - (id)objectAtIndex:(NSUInteger)index {                                                         \
        if (index >= (NSUInteger)LAYOUT->list.count)                                                \
            raise_index(self, _cmd, index, (NSUInteger)LAYOUT->list.count);                         \
        return (id)TqListValues(&LAYOUT->list)[index];                                              \
    }                                                                                               \
    - (BOOL)containsObject:(id)object { return object && TqTableFind(&LAYOUT->table, object) >= 0; } \
    /* The table says whether it is there, and has the object that is in the list. */               \
    - (NSUInteger)indexOfObject:(id)object {                                                        \
        CFIndex place = object ? TqTableFind(&LAYOUT->table, object) : -1;                          \
        if (place < 0)                                                                              \
            return NSNotFound;                                                                      \
        const void *held = TqTableKey(&LAYOUT->table, place);                                       \
        NSUInteger index = 0;                                                                       \
        while (TqListValues(&LAYOUT->list)[index] != held)                                          \
            index++;                                                                                \
        return index;                                                                               \
    }                                                                                               \
    - (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state                       \
                                      objects:(id __unsafe_unretained [])buffer                     \
                                        count:(NSUInteger)room {                                    \
        (void)buffer, (void)room;                                                                   \
        return TqEnumerateValues(state, TqListValues(&LAYOUT->list), LAYOUT->list.count, &LAYOUT->table.changes); \
    }                                                                                               \
    - (void)dealloc {                                                                               \
        TqListEnd(&LAYOUT->list);                                                                   \
        TqTableEnd(&LAYOUT->table);                                                                 \
        TqDestroy(self);                                                                            \
        return;                                                                                     \
        [super dealloc]; /* not reached: TqDestroy has ended the object */                          \
    }

@interface TqOrderedSet : NSOrderedSet
@end
@implementation TqOrderedSet
FAST_ORDERED_SET
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}
@end

@interface TqMutableOrderedSet : NSMutableOrderedSet
@end
@implementation TqMutableOrderedSet
FAST_ORDERED_SET
- (void)insertObject:(id)object atIndex:(NSUInteger)index {
    check_object(self, _cmd, object);
    if (index > (NSUInteger)LAYOUT->list.count)
        raise_index(self, _cmd, index, (NSUInteger)LAYOUT->list.count);
    insert(LAYOUT, (CFIndex)index, object);
}
- (void)removeObjectAtIndex:(NSUInteger)index {
    if (index >= (NSUInteger)LAYOUT->list.count)
        raise_index(self, _cmd, index, (NSUInteger)LAYOUT->list.count);
    const void *object = TqListValues(&LAYOUT->list)[index];
    TqListChange(&LAYOUT->list, CFRangeMake((CFIndex)index, 1), 0);
    TqTableRemove(&LAYOUT->table, object);
}
/* Nothing happens if the object is at another place. */
- (void)replaceObjectAtIndex:(NSUInteger)index withObject:(id)object {
    check_object(self, _cmd, object);
    if (index >= (NSUInteger)LAYOUT->list.count)
        raise_index(self, _cmd, index, (NSUInteger)LAYOUT->list.count);
    const void *old = TqListValues(&LAYOUT->list)[index];
    CFIndex place = TqTableFind(&LAYOUT->table, object);
    if (place >= 0 && TqTableKey(&LAYOUT->table, place) != old)
        return;
    if (place >= 0) {
        TqTablePut(&LAYOUT->table, object, NULL, TqPutAlways);
        TqListValues(&LAYOUT->list)[index] = object;
        return;
    }
    TqTablePut(&LAYOUT->table, object, NULL, TqPutIfAbsent);
    TqListValues(&LAYOUT->list)[index] = object;
    TqTableRemove(&LAYOUT->table, old);
}
@end
