/* SPDX-License-Identifier: BSD-2-Clause */
/* NSArray, NSMutableArray and CFArray (docs/lld/hash-tables.md §6). The methods of the abstract classes stand on count and
   objectAtIndex:, and on the five of a mutable one. */
#include <CoreFoundation/CFArray.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSString.h>

#include <objc/message.h>

#include "TqConstants.h"
#include "TqEnumerators.h"
#include "TqRuntime.h"
#include "TqText.h"
#include "TqUncounted.h"

typedef struct {
    TqInstance base;
    const TqHold *hold;
    CFIndex count;
    const void *values[];
} TqArrayLayout;

typedef struct {
    TqInstance base;
    const TqHold *hold;
    TqList list;
    unsigned long changes;
} TqMutableArrayLayout;

TQ_DECLARE_CLASS(TqArray);
TQ_DECLARE_CLASS(TqMutableArray);
TQ_DECLARE_CLASS(NSConstantArray);
TQ_DECLARE_CLASS(TqArrayPlaceholder);
TQ_DECLARE_CLASS(TqMutableArrayPlaceholder);
static const TqInstance array_placeholder = {TQ_CLASS_ADDRESS(TqArrayPlaceholder), TqTypeArray};
static const TqInstance mutable_placeholder = {TQ_CLASS_ADDRESS(TqMutableArrayPlaceholder), TqTypeArray};

/* Referred to by compiled programs (docs/lld/constants.md §5). */
TQ_SHARED const TqConstantArrayLayout __NSArray0__struct = {TQ_CLASS_ADDRESS(NSConstantArray), 0, NULL};
TQ_SHARED const TqConstantArrayLayout *const __NSArray0__ = &__NSArray0__struct;
#define EMPTY ((id)&__NSArray0__struct)

#define LAYOUT(TYPE, OBJECT) ((TYPE *)(void *)(uintptr_t)(OBJECT))

/* ---- What our own arrays hold */

static const TqHold *hold_of(const void *array) {
    if (TQ_IS(array, TqArray))
        return LAYOUT(TqArrayLayout, array)->hold;
    if (TQ_IS(array, TqMutableArray))
        return LAYOUT(TqMutableArrayLayout, array)->hold;
    return &TqHoldObjects;
}

/* The elements themselves, or NULL for a program's class. An empty array of ours may have NULL too. */
static const void *const *values_in(const void *array, CFIndex *count) {
    if (TQ_IS(array, TqArray)) {
        *count = LAYOUT(TqArrayLayout, array)->count;
        return LAYOUT(TqArrayLayout, array)->values;
    }
    if (TQ_IS(array, TqMutableArray)) {
        *count = LAYOUT(TqMutableArrayLayout, array)->list.count;
        return TqListValues(&LAYOUT(TqMutableArrayLayout, array)->list);
    }
    if (TQ_IS(array, NSConstantArray)) {
        *count = (CFIndex)LAYOUT(TqConstantArrayLayout, array)->count;
        return (const void *const *)LAYOUT(TqConstantArrayLayout, array)->objects;
    }
    return NULL;
}

static CFArrayRef create(CFAllocatorRef allocator, const TqHold *hold, const void *const *values, CFIndex count) {
    TqArrayLayout *array = TqCreate(allocator, TQ_CLASS_ADDRESS(TqArray), TqTypeArray, sizeof *array + (size_t)count * sizeof *values);
    if (!array)
        return NULL;
    array->hold = hold;
    for (CFIndex i = 0; i < count; i++) {
        array->values[i] = TqHoldTake(hold, allocator, values[i]);
        array->count = i + 1;
    }
    return (CFArrayRef)array;
}

static CFMutableArrayRef create_mutable(CFAllocatorRef allocator, const TqHold *hold) {
    TqMutableArrayLayout *array = TqCreate(allocator, TQ_CLASS_ADDRESS(TqMutableArray), TqTypeArray, sizeof *array);
    if (array)
        array->hold = hold;
    return (CFMutableArrayRef)array;
}

/* The one change of an array of ours. What goes is let go when the array is whole. */
static void change(void *object, CFRange range, const void *const *values, CFIndex count) {
    TqMutableArrayLayout *array = object;
    CFAllocatorRef allocator = TqAllocatorOf(object);
    TQ_ROOM(old, range.length);
    TQ_ROOM(new, count);
    if (range.length)
        memcpy(old, TqListValues(&array->list) + range.location, (size_t)range.length * sizeof *old);
    for (CFIndex i = 0; i < count; i++)
        new[i] = TqHoldTake(array->hold, allocator, values[i]);
    TqListChange(&array->list, range, count);
    if (count)
        memcpy(TqListValues(&array->list) + range.location, new, (size_t)count * sizeof *new);
    array->changes++;
    for (CFIndex i = 0; i < range.length; i++)
        TqHoldLetGo(array->hold, allocator, old[i]);
}

id TqArrayMake(const void *const *objects, CFIndex count) {
    return count ? [(id)create(NULL, &TqHoldObjects, objects, count) autorelease] : EMPTY;
}

/* ---- Wrong arguments */

static _Noreturn void raise_index(id self, SEL selector, NSUInteger index, NSUInteger count) {
    if (count == 0)
        TqRaise(TqRangeException, "*** -[%s %s]: index %lu beyond bounds for empty array", object_getClassName(self),
                sel_getName(selector), index);
    TqRaise(TqRangeException, "*** -[%s %s]: index %lu beyond bounds [0 .. %lu]", object_getClassName(self), sel_getName(selector),
            index, count - 1);
}
static void check_range(id self, SEL selector, NSRange range, NSUInteger count) {
    if (range.location > count || range.length > count - range.location)
        TqRaise(TqRangeException, "*** -[%s %s]: range {%lu, %lu} extends beyond bounds for array of %lu", object_getClassName(self),
                sel_getName(selector), range.location, range.length, count);
}
static void check_object(id self, SEL selector, id object) {
    if (!object)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: object cannot be nil", object_getClassName(self), sel_getName(selector));
}
static _Noreturn void raise_abstract(id self, SEL selector) {
    TqRaise(TqInvalidArgument, "*** -%s only defined for abstract class.  Define -[%s %s]!", sel_getName(selector),
            object_getClassName(self), sel_getName(selector));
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

/* The elements of any array, in memory that lasts as long as the caller. The objects are the array's. */
#define VALUES(NAME, COUNT, ARRAY)                                                                  \
    CFIndex COUNT = (CFIndex)[(ARRAY) count];                                                       \
    TQ_ROOM(NAME, COUNT);                                                                           \
    if (COUNT)                                                                                      \
        [(ARRAY) getObjects:(id *)NAME range:NSMakeRange(0, (NSUInteger)COUNT)]

typedef struct { SEL selector; } BySelector;
static CFComparisonResult compare_by_selector(const void *a, const void *b, void *context) {
    return TQ_SEND(NSComparisonResult, id)((id)a, ((BySelector *)context)->selector, (id)b);
}
typedef struct { NSInteger (*function)(id, id, void *); void *context; } ByFunction;
static CFComparisonResult compare_by_function(const void *a, const void *b, void *context) {
    ByFunction *by = context;
    return by->function((id)a, (id)b, by->context);
}

static NSArray *sorted(NSArray *self, TqComparison compare, void *context) {
    VALUES(values, count, self);
    TqSort(values, count, compare, context);
    return TqArrayMake(values, count);
}

/* ---- NSArray */

@implementation NSArray

+ (instancetype)allocWithZone:(NSZone *)zone {
    return self == [NSArray class] ? (id)&array_placeholder : [super allocWithZone:zone];
}

- (NSUInteger)count { raise_abstract(self, _cmd); }
- (id)objectAtIndex:(NSUInteger)index {
    (void)index;
    raise_abstract(self, _cmd);
}
- (instancetype)init { return [super init]; }
- (instancetype)initWithObjects:(const id [])objects count:(NSUInteger)count {
    (void)objects, (void)count;
    raise_abstract(self, _cmd);
}

- (CFTypeID)tq_typeID { return TqTypeArray; }

- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    VALUES(values, count, self);
    return count ? (id)create(NULL, TqHoldKeep(hold_of(self)), values, count) : EMPTY;
}
- (id)mutableCopyWithZone:(NSZone *)zone {
    (void)zone;
    return (id)CFArrayCreateMutableCopy(NULL, 0, (CFArrayRef)self);
}

- (void)getObjects:(id __unsafe_unretained [])objects range:(NSRange)range {
    check_range(self, _cmd, range, [self count]);
    for (NSUInteger i = 0; i < range.length; i++)
        objects[i] = [self objectAtIndex:range.location + i];
}
- (void)getObjects:(id __unsafe_unretained [])objects { [self getObjects:objects range:NSMakeRange(0, [self count])]; }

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

- (NSArray *)arrayByAddingObject:(id)object {
    check_object(self, _cmd, object);
    CFIndex count = (CFIndex)[self count];
    TQ_ROOM(values, count + 1);
    [self getObjects:(id *)values range:NSMakeRange(0, (NSUInteger)count)];
    values[count] = object;
    return TqArrayMake(values, count + 1);
}
- (NSArray *)arrayByAddingObjectsFromArray:(NSArray *)other {
    NSUInteger count = [self count], more = [other count];
    TQ_ROOM(values, (CFIndex)(count + more));
    [self getObjects:(id *)values range:NSMakeRange(0, count)];
    [other getObjects:(id *)values + count range:NSMakeRange(0, more)];
    return TqArrayMake(values, (CFIndex)(count + more));
}
- (NSArray *)subarrayWithRange:(NSRange)range {
    check_range(self, _cmd, range, [self count]);
    TQ_ROOM(values, (CFIndex)range.length);
    [self getObjects:(id *)values range:range];
    return TqArrayMake(values, (CFIndex)range.length);
}

- (NSUInteger)indexOfObject:(id)object inRange:(NSRange)range {
    check_range(self, _cmd, range, [self count]);
    const TqHold *hold = hold_of(self);
    for (NSUInteger i = range.location; i < NSMaxRange(range); i++)
        if (TqHoldEqual(hold, object, [self objectAtIndex:i]))
            return i;
    return NSNotFound;
}
- (NSUInteger)indexOfObject:(id)object { return [self indexOfObject:object inRange:NSMakeRange(0, [self count])]; }
- (NSUInteger)indexOfObjectIdenticalTo:(id)object inRange:(NSRange)range {
    check_range(self, _cmd, range, [self count]);
    for (NSUInteger i = range.location; i < NSMaxRange(range); i++)
        if ([self objectAtIndex:i] == object)
            return i;
    return NSNotFound;
}
- (NSUInteger)indexOfObjectIdenticalTo:(id)object {
    return [self indexOfObjectIdenticalTo:object inRange:NSMakeRange(0, [self count])];
}
- (BOOL)containsObject:(id)object { return [self indexOfObject:object] != NSNotFound; }
- (id)firstObjectCommonWithArray:(NSArray *)other {
    for (id object in self)
        if ([other containsObject:object])
            return object;
    return nil;
}

- (BOOL)isEqualToArray:(NSArray *)other {
    if (self == other)
        return YES;
    NSUInteger count = [self count];
    if (!other || [other count] != count)
        return NO;
    const TqHold *hold = hold_of(self);
    for (NSUInteger i = 0; i < count; i++)
        if (!TqHoldEqual(hold, [self objectAtIndex:i], [other objectAtIndex:i]))
            return NO;
    return YES;
}
- (BOOL)isEqual:(id)object { return self == object || ([object isKindOfClass:[NSArray class]] && [self isEqualToArray:object]); }
- (NSUInteger)hash { return [self count]; }

- (NSString *)componentsJoinedByString:(NSString *)separator {
    NSMutableString *result = [NSMutableString string];
    NSUInteger count = [self count];
    for (NSUInteger i = 0; i < count; i++) {
        if (i && separator)
            [result appendString:separator];
        NSString *text = [[self objectAtIndex:i] description];
        if (text)
            [result appendString:text];
    }
    return [[result copy] autorelease];
}

- (NSArray *)sortedArrayUsingFunction:(NSInteger (*)(id, id, void *))function context:(void *)context {
    return sorted(self, compare_by_function, &(ByFunction){function, context});
}
- (NSArray *)sortedArrayUsingSelector:(SEL)selector {
    if (!selector)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: selector cannot be NULL", object_getClassName(self), sel_getName(_cmd));
    return sorted(self, compare_by_selector, &(BySelector){selector});
}
- (NSArray *)sortedArrayWithOptions:(NSSortOptions)options usingComparator:(NSComparator)comparator {
    (void)options;
    check_block(self, _cmd, comparator);
    return sorted(self, TqCompareByBlock, comparator);
}
- (NSArray *)sortedArrayUsingComparator:(NSComparator)comparator {
    return [self sortedArrayWithOptions:0 usingComparator:comparator];
}

- (NSUInteger)indexOfObject:(id)object inSortedRange:(NSRange)range options:(NSBinarySearchingOptions)options
            usingComparator:(NSComparator)comparator {
    check_block(self, _cmd, comparator);
    check_object(self, _cmd, object);
    check_range(self, _cmd, range, [self count]);
    if ((options & NSBinarySearchingFirstEqual) && (options & NSBinarySearchingLastEqual))
        TqRaise(TqInvalidArgument, "*** -[%s %s]: both NSBinarySearching...Equal options cannot be specified",
                object_getClassName(self), sel_getName(_cmd));
    bool last = options & NSBinarySearchingLastEqual, any = !last && !(options & NSBinarySearchingFirstEqual);
    NSUInteger low = range.location, high = NSMaxRange(range), found = NSNotFound;
    while (low < high) {
        NSUInteger middle = low + (high - low) / 2;
        NSComparisonResult order = comparator([self objectAtIndex:middle], object);
        if (order == NSOrderedSame) {
            found = middle;
            if (any)
                return middle;
        }
        if (order < 0 || (order == NSOrderedSame && last))
            low = middle + 1;
        else
            high = middle;
    }
    /* After the last equal one, or before the first. */
    return options & NSBinarySearchingInsertionIndex ? low : found;
}

- (void)makeObjectsPerformSelector:(SEL)selector {
    if (!selector)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: selector cannot be NULL", object_getClassName(self), sel_getName(_cmd));
    for (NSUInteger i = 0; i < [self count]; i++)
        TQ_SEND(void)([self objectAtIndex:i], selector);
}
- (void)makeObjectsPerformSelector:(SEL)selector withObject:(id)argument {
    if (!selector)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: selector cannot be NULL", object_getClassName(self), sel_getName(_cmd));
    for (NSUInteger i = 0; i < [self count]; i++)
        TQ_SEND(void, id)([self objectAtIndex:i], selector, argument);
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

- (NSString *)descriptionWithLocale:(id)locale indent:(NSUInteger)depth {
    NSMutableString *text = [NSMutableString string];
    TqAppendDepth(text, depth);
    [text appendString:@"(\n"];
    NSUInteger count = [self count];
    bool objects = TqHoldsObjects(hold_of(self));
    for (NSUInteger i = 0; i < count; i++) {
        TqAppendDepth(text, depth + 1);
        id object = [self objectAtIndex:i];
        [text appendString:objects ? TqDescribeElement(object, locale, depth + 1) : [NSString stringWithFormat:@"%p", (void *)object]];
        [text appendString:i + 1 < count ? @",\n" : @"\n"];
    }
    TqAppendDepth(text, depth);
    [text appendString:@")"];
    return text;
}
- (NSString *)descriptionWithLocale:(id)locale { return [self descriptionWithLocale:locale indent:0]; }
- (NSString *)description { return [self descriptionWithLocale:nil]; }
- (NSString *)debugDescription {
    if (!TqHoldsObjects(hold_of(self)))
        return [self description];
    NSMutableString *text = [NSMutableString stringWithFormat:@"<%s %p>(\n", object_getClassName(self), (void *)self];
    NSUInteger count = [self count];
    for (NSUInteger i = 0; i < count; i++)
        [text appendFormat:i + 1 < count ? @"%@,\n" : @"%@\n", [[self objectAtIndex:i] debugDescription]];
    [text appendString:@")\n"];
    return text;
}

/* ---- Making */

/* The arguments up to nil. */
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

- (instancetype)initWithObjects:(id)first, ... {
    COLLECT(objects, count, first);
    return [self initWithObjects:(const id *)objects count:(NSUInteger)count];
}
- (instancetype)initWithArray:(NSArray *)array {
    VALUES(objects, count, array);
    return [self initWithObjects:(const id *)objects count:(NSUInteger)count];
}
- (instancetype)initWithArray:(NSArray *)array copyItems:(BOOL)copy {
    if (!copy)
        return [self initWithArray:array];
    VALUES(objects, count, array);
    for (CFIndex i = 0; i < count; i++)
        objects[i] = [[(id)objects[i] copyWithZone:nil] autorelease];
    return [self initWithObjects:(const id *)objects count:(NSUInteger)count];
}
+ (instancetype)array { return [[[self alloc] init] autorelease]; }
+ (instancetype)arrayWithObject:(id)object { return [[[self alloc] initWithObjects:&object count:1] autorelease]; }
+ (instancetype)arrayWithObjects:(const id [])objects count:(NSUInteger)count {
    return [[[self alloc] initWithObjects:objects count:count] autorelease];
}
+ (instancetype)arrayWithObjects:(id)first, ... {
    COLLECT(objects, count, first);
    return [[[self alloc] initWithObjects:(const id *)objects count:(NSUInteger)count] autorelease];
}
+ (instancetype)arrayWithArray:(NSArray *)array { return [[[self alloc] initWithArray:array] autorelease]; }

@end

/* ---- NSMutableArray */

@implementation NSMutableArray

+ (instancetype)allocWithZone:(NSZone *)zone {
    return self == [NSMutableArray class] ? (id)&mutable_placeholder : [super allocWithZone:zone];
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
- (void)addObject:(id)object { [self insertObject:object atIndex:[self count]]; }
- (void)removeLastObject {
    NSUInteger count = [self count];
    if (count)
        [self removeObjectAtIndex:count - 1];
}

- (instancetype)init { return [super init]; }
- (instancetype)initWithCapacity:(NSUInteger)capacity {
    (void)capacity;
    return [self init];
}
- (instancetype)initWithObjects:(const id [])objects count:(NSUInteger)count {
    check_objects(self, _cmd, objects, count);
    self = [self init];
    for (NSUInteger i = 0; i < count; i++)
        [self addObject:objects[i]];
    return self;
}
+ (instancetype)arrayWithCapacity:(NSUInteger)capacity { return [[[self alloc] initWithCapacity:capacity] autorelease]; }

- (void)addObjectsFromArray:(NSArray *)other {
    VALUES(objects, count, other);
    for (CFIndex i = 0; i < count; i++)
        [self addObject:(id)objects[i]];
}
- (void)exchangeObjectAtIndex:(NSUInteger)a withObjectAtIndex:(NSUInteger)b {
    NSUInteger count = [self count];
    if (a >= count || b >= count)
        raise_index(self, _cmd, a >= count ? a : b, count);
    if (a == b)
        return;
    id first = [[self objectAtIndex:a] retain];
    [self replaceObjectAtIndex:a withObject:[self objectAtIndex:b]];
    [self replaceObjectAtIndex:b withObject:first];
    [first release];
}
- (void)removeObjectsInRange:(NSRange)range {
    check_range(self, _cmd, range, [self count]);
    for (NSUInteger i = NSMaxRange(range); i-- > range.location;)
        [self removeObjectAtIndex:i];
}
- (void)removeAllObjects { [self removeObjectsInRange:NSMakeRange(0, [self count])]; }

static void remove_equal(NSMutableArray *self, id object, NSRange range, bool identical) {
    check_range(self, @selector(removeObject:inRange:), range, [self count]);
    const TqHold *hold = hold_of(self);
    [object retain]; /* the array may have the last one */
    for (NSUInteger i = NSMaxRange(range); i-- > range.location;) {
        id held = [self objectAtIndex:i];
        if (identical ? held == object : TqHoldEqual(hold, object, held))
            [self removeObjectAtIndex:i];
    }
    [object release];
}
- (void)removeObject:(id)object inRange:(NSRange)range { remove_equal(self, object, range, false); }
- (void)removeObject:(id)object { [self removeObject:object inRange:NSMakeRange(0, [self count])]; }
- (void)removeObjectIdenticalTo:(id)object inRange:(NSRange)range { remove_equal(self, object, range, true); }
- (void)removeObjectIdenticalTo:(id)object { [self removeObjectIdenticalTo:object inRange:NSMakeRange(0, [self count])]; }
- (void)removeObjectsInArray:(NSArray *)other {
    if (other == self) {
        [self removeAllObjects];
        return;
    }
    for (NSUInteger i = [self count]; i-- > 0;)
        if ([other containsObject:[self objectAtIndex:i]])
            [self removeObjectAtIndex:i];
}

- (void)replaceObjectsInRange:(NSRange)range withObjectsFromArray:(NSArray *)other range:(NSRange)part {
    check_range(self, _cmd, range, [self count]);
    check_range(other, _cmd, part, [other count]);
    TQ_ROOM(objects, (CFIndex)part.length);
    [other getObjects:(id *)objects range:part];
    NSUInteger both = MIN(range.length, part.length);
    for (NSUInteger i = 0; i < both; i++)
        [self replaceObjectAtIndex:range.location + i withObject:(id)objects[i]];
    for (NSUInteger i = both; i < part.length; i++)
        [self insertObject:(id)objects[i] atIndex:range.location + i];
    if (range.length > both)
        [self removeObjectsInRange:NSMakeRange(range.location + both, range.length - both)];
}
- (void)replaceObjectsInRange:(NSRange)range withObjectsFromArray:(NSArray *)other {
    [self replaceObjectsInRange:range withObjectsFromArray:other range:NSMakeRange(0, [other count])];
}
- (void)setArray:(NSArray *)other {
    if (other != self)
        [self replaceObjectsInRange:NSMakeRange(0, [self count]) withObjectsFromArray:other];
}
- (void)setObject:(id)object atIndexedSubscript:(NSUInteger)index {
    if (index == [self count])
        [self addObject:object];
    else
        [self replaceObjectAtIndex:index withObject:object];
}

- (void)sortUsingFunction:(NSInteger (*)(id, id, void *))function context:(void *)context {
    [self setArray:[self sortedArrayUsingFunction:function context:context]];
}
- (void)sortUsingSelector:(SEL)selector { [self setArray:[self sortedArrayUsingSelector:selector]]; }
- (void)sortWithOptions:(NSSortOptions)options usingComparator:(NSComparator)comparator {
    [self setArray:[self sortedArrayWithOptions:options usingComparator:comparator]];
}
- (void)sortUsingComparator:(NSComparator)comparator { [self sortWithOptions:0 usingComparator:comparator]; }

@end

/* ---- The classes that programs do not see */

@interface TqArrayPlaceholder : NSArray
@end
@implementation TqArrayPlaceholder
- (instancetype)init { return EMPTY; }
- (instancetype)initWithObjects:(const id [])objects count:(NSUInteger)count {
    check_objects(self, _cmd, objects, count);
    return count ? (id)create(NULL, &TqHoldObjects, (const void *const *)objects, (CFIndex)count) : EMPTY;
}
/* An array of ours is not copied. */
- (instancetype)initWithArray:(NSArray *)array { return array ? [array copyWithZone:nil] : EMPTY; }
TQ_NEVER_COUNTED
@end

@interface TqMutableArrayPlaceholder : NSMutableArray
@end
@implementation TqMutableArrayPlaceholder
- (instancetype)init { return (id)create_mutable(NULL, &TqHoldObjects); }
- (instancetype)initWithObjects:(const id [])objects count:(NSUInteger)count {
    check_objects(self, _cmd, objects, count);
    CFMutableArrayRef array = create_mutable(NULL, &TqHoldObjects);
    if (count)
        change(array, CFRangeMake(0, 0), (const void *const *)objects, (CFIndex)count);
    return (id)array;
}
TQ_NEVER_COUNTED
@end

/* The same of each class whose elements lie together. */
#define FAST_ARRAY(CHANGES)                                                                         \
    - (NSUInteger)count {                                                                           \
        CFIndex count;                                                                              \
        (void)values_of(self, &count);                                                              \
        return (NSUInteger)count;                                                                   \
    }                                                                                               \
    - (id)objectAtIndex:(NSUInteger)index {                                                         \
        CFIndex count;                                                                              \
        const void *const *values = values_of(self, &count);                                        \
        if (index >= (NSUInteger)count)                                                             \
            raise_index(self, _cmd, index, (NSUInteger)count);                                      \
        return (id)values[index];                                                                   \
    }                                                                                               \
    - (id)objectAtIndexedSubscript:(NSUInteger)index {                                              \
        CFIndex count;                                                                              \
        const void *const *values = values_of(self, &count);                                        \
        if (index >= (NSUInteger)count)                                                             \
            raise_index(self, _cmd, index, (NSUInteger)count);                                      \
        return (id)values[index];                                                                   \
    }                                                                                               \
    - (void)getObjects:(id __unsafe_unretained [])objects range:(NSRange)range {                    \
        CFIndex count;                                                                              \
        const void *const *values = values_of(self, &count);                                        \
        check_range(self, _cmd, range, (NSUInteger)count);                                          \
        if (range.length)                                                                           \
            memcpy((void *)objects, values + range.location, range.length * sizeof *objects);       \
    }                                                                                               \
    - (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state                       \
                                      objects:(id __unsafe_unretained [])buffer                     \
                                        count:(NSUInteger)room {                                    \
        (void)buffer, (void)room;                                                                   \
        CFIndex count;                                                                              \
        const void *const *values = values_of(self, &count);                                        \
        return TqEnumerateValues(state, values, count, CHANGES);                                    \
    }

@interface TqArray : NSArray
@end
@implementation TqArray
#define values_of(ARRAY, COUNT) (*(COUNT) = LAYOUT(TqArrayLayout, ARRAY)->count, LAYOUT(TqArrayLayout, ARRAY)->values)
FAST_ARRAY(NULL)
#undef values_of
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}
- (void)dealloc {
    TqArrayLayout *array = LAYOUT(TqArrayLayout, self);
    CFAllocatorRef allocator = TqAllocatorOf(self);
    for (CFIndex i = 0; i < array->count; i++)
        TqHoldLetGo(array->hold, allocator, array->values[i]);
    TqHoldEnd(array->hold);
    TqDestroy(self);
    return;
    [super dealloc]; /* not reached: TqDestroy has ended the object */
}
@end

@interface TqMutableArray : NSMutableArray
@end
@implementation TqMutableArray
#define values_of(ARRAY, COUNT)                                                                     \
    (*(COUNT) = LAYOUT(TqMutableArrayLayout, ARRAY)->list.count, TqListValues(&LAYOUT(TqMutableArrayLayout, ARRAY)->list))
FAST_ARRAY(&LAYOUT(TqMutableArrayLayout, self)->changes)
#undef values_of
#define COUNT (LAYOUT(TqMutableArrayLayout, self)->list.count)
#define RANGE(R) CFRangeMake((CFIndex)(R).location, (CFIndex)(R).length)
- (void)addObject:(id)object {
    check_object(self, _cmd, object);
    change(self, CFRangeMake(COUNT, 0), (const void *const *)&object, 1);
}
- (void)insertObject:(id)object atIndex:(NSUInteger)index {
    check_object(self, _cmd, object);
    if (index > (NSUInteger)COUNT)
        raise_index(self, _cmd, index, (NSUInteger)COUNT);
    change(self, CFRangeMake((CFIndex)index, 0), (const void *const *)&object, 1);
}
- (void)replaceObjectAtIndex:(NSUInteger)index withObject:(id)object {
    check_object(self, _cmd, object);
    if (index >= (NSUInteger)COUNT)
        raise_index(self, _cmd, index, (NSUInteger)COUNT);
    change(self, CFRangeMake((CFIndex)index, 1), (const void *const *)&object, 1);
}
- (void)removeObjectAtIndex:(NSUInteger)index {
    if (index >= (NSUInteger)COUNT)
        raise_index(self, _cmd, index, (NSUInteger)COUNT);
    change(self, CFRangeMake((CFIndex)index, 1), NULL, 0);
}
- (void)removeObjectsInRange:(NSRange)range {
    check_range(self, _cmd, range, (NSUInteger)COUNT);
    change(self, RANGE(range), NULL, 0);
}
- (void)addObjectsFromArray:(NSArray *)other {
    [self replaceObjectsInRange:NSMakeRange((NSUInteger)COUNT, 0) withObjectsFromArray:other];
}
- (void)replaceObjectsInRange:(NSRange)range withObjectsFromArray:(NSArray *)other range:(NSRange)part {
    check_range(self, _cmd, range, (NSUInteger)COUNT);
    check_range(other, _cmd, part, [other count]);
    TQ_ROOM(objects, (CFIndex)part.length);
    [other getObjects:(id *)objects range:part];
    change(self, RANGE(range), objects, (CFIndex)part.length);
}
- (void)dealloc {
    TqMutableArrayLayout *array = LAYOUT(TqMutableArrayLayout, self);
    CFAllocatorRef allocator = TqAllocatorOf(self);
    const void **values = TqListValues(&array->list);
    for (CFIndex i = 0; i < array->list.count; i++)
        TqHoldLetGo(array->hold, allocator, values[i]);
    TqListEnd(&array->list);
    TqHoldEnd(array->hold);
    TqDestroy(self);
    return;
    [super dealloc]; /* not reached: TqDestroy has ended the object */
}
@end

/* @[…] of constants on Mach-O, and our one empty array. */
TQ_PUBLIC_CLASS
@interface NSConstantArray : NSArray
@end
@implementation NSConstantArray
+ (instancetype)allocWithZone:(NSZone *)zone {
    (void)zone;
    TqFail("+[%s alloc]: the class has only the compiler's instances", class_getName(self));
}
#define values_of(ARRAY, COUNT)                                                                     \
    (*(COUNT) = (CFIndex)LAYOUT(TqConstantArrayLayout, ARRAY)->count,                               \
     (const void *const *)LAYOUT(TqConstantArrayLayout, ARRAY)->objects)
FAST_ARRAY(NULL)
#undef values_of
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return self;
}
TQ_NEVER_COUNTED
@end

/* ---- CFArray */

const void *TqRetainCallBack(CFAllocatorRef allocator, const void *value) {
    (void)allocator;
    return CFRetain(value);
}
void TqReleaseCallBack(CFAllocatorRef allocator, const void *value) {
    (void)allocator;
    CFRelease(value);
}
const CFArrayCallBacks kCFTypeArrayCallBacks = {0, TqRetainCallBack, TqReleaseCallBack, CFCopyDescription, CFEqual};

#define ARRAY(A) ((NSArray *)(A))
#define MUTABLE(A) ((NSMutableArray *)(A))
#define NSRANGE(R) NSMakeRange((NSUInteger)(R).location, (NSUInteger)(R).length)

static const TqHold *hold_from(const CFArrayCallBacks *callbacks) {
    if (!callbacks)
        return &TqHoldNothing;
    bool ours = callbacks->equal == CFEqual && callbacks->retain == TqRetainCallBack;
    return TqHoldMake(&(TqHold){.retain = callbacks->retain, .release = callbacks->release, .describe = callbacks->copyDescription,
                                .equal = callbacks->equal, .hash = ours ? CFHash : NULL});
}

CFTypeID CFArrayGetTypeID(void) { return TqTypeArray; }

CFArrayRef CFArrayCreate(CFAllocatorRef allocator, const void **values, CFIndex count, const CFArrayCallBacks *callbacks) {
    return create(allocator, hold_from(callbacks), values, count);
}
CFMutableArrayRef CFArrayCreateMutable(CFAllocatorRef allocator, CFIndex capacity, const CFArrayCallBacks *callbacks) {
    (void)capacity;
    return create_mutable(allocator, hold_from(callbacks));
}

#define ELEMENTS(NAME, COUNT, A)                                                                    \
    CFIndex COUNT;                                                                                  \
    const void *const *NAME = values_in(A, &COUNT);                                                 \
    if (!NAME)                                                                                      \
        COUNT = (CFIndex)[ARRAY(A) count];                                                          \
    TQ_ROOM(NAME##_copy, NAME ? 0 : COUNT);                                                         \
    if (!NAME) {                                                                                    \
        [ARRAY(A) getObjects:(id *)NAME##_copy range:NSMakeRange(0, (NSUInteger)COUNT)];            \
        NAME = NAME##_copy;                                                                         \
    }

CFArrayRef CFArrayCreateCopy(CFAllocatorRef allocator, CFArrayRef array) {
    if (TqAllocatorIsStatic(allocator) && (TQ_IS(array, TqArray) || TQ_IS(array, NSConstantArray)))
        return CFRetain(array);
    ELEMENTS(values, count, array)
    return create(allocator, TqHoldKeep(hold_of(array)), values, count);
}
CFMutableArrayRef CFArrayCreateMutableCopy(CFAllocatorRef allocator, CFIndex capacity, CFArrayRef array) {
    (void)capacity;
    ELEMENTS(values, count, array)
    CFMutableArrayRef copy = create_mutable(allocator, TqHoldKeep(hold_of(array)));
    if (copy && count)
        change(copy, CFRangeMake(0, 0), values, count);
    return copy;
}

CFIndex CFArrayGetCount(CFArrayRef array) {
    CFIndex count;
    return values_in(array, &count) ? count : (CFIndex)[ARRAY(array) count];
}
const void *CFArrayGetValueAtIndex(CFArrayRef array, CFIndex index) { return [ARRAY(array) objectAtIndex:(NSUInteger)index]; }
void CFArrayGetValues(CFArrayRef array, CFRange range, const void **values) {
    [ARRAY(array) getObjects:(id *)values range:NSRANGE(range)];
}
void CFArrayApplyFunction(CFArrayRef array, CFRange range, CFArrayApplierFunction function, void *context) {
    for (CFIndex i = 0; i < range.length; i++)
        function(CFArrayGetValueAtIndex(array, range.location + i), context);
}

CFIndex CFArrayGetFirstIndexOfValue(CFArrayRef array, CFRange range, const void *value) {
    NSUInteger index = [ARRAY(array) indexOfObject:(id)value inRange:NSRANGE(range)];
    return index == NSNotFound ? kCFNotFound : (CFIndex)index;
}
CFIndex CFArrayGetLastIndexOfValue(CFArrayRef array, CFRange range, const void *value) {
    const TqHold *hold = hold_of(array);
    for (CFIndex i = range.location + range.length; i-- > range.location;)
        if (TqHoldEqual(hold, value, CFArrayGetValueAtIndex(array, i)))
            return i;
    return kCFNotFound;
}
CFIndex CFArrayGetCountOfValue(CFArrayRef array, CFRange range, const void *value) {
    const TqHold *hold = hold_of(array);
    CFIndex count = 0;
    for (CFIndex i = 0; i < range.length; i++)
        count += TqHoldEqual(hold, value, CFArrayGetValueAtIndex(array, range.location + i));
    return count;
}
Boolean CFArrayContainsValue(CFArrayRef array, CFRange range, const void *value) {
    return CFArrayGetFirstIndexOfValue(array, range, value) != kCFNotFound;
}

/* The first place where the value could go. */
CFIndex CFArrayBSearchValues(CFArrayRef array, CFRange range, const void *value, CFComparatorFunction compare, void *context) {
    CFIndex low = range.location, high = range.location + range.length;
    while (low < high) {
        CFIndex middle = low + (high - low) / 2;
        if (compare(CFArrayGetValueAtIndex(array, middle), value, context) < 0)
            low = middle + 1;
        else
            high = middle;
    }
    return low;
}

static bool is_ours(CFMutableArrayRef array) { return TQ_IS(array, TqMutableArray); }

/* A range that is wrong raises, by the method. */
static bool fits(CFMutableArrayRef array, CFRange range) {
    CFIndex count = LAYOUT(TqMutableArrayLayout, array)->list.count;
    return range.location >= 0 && range.length >= 0 && range.location <= count && range.length <= count - range.location;
}

void CFArrayReplaceValues(CFMutableArrayRef array, CFRange range, const void **values, CFIndex count) {
    if (is_ours(array) && fits(array, range))
        change(array, range, values, count);
    else
        [MUTABLE(array) replaceObjectsInRange:NSRANGE(range)
                         withObjectsFromArray:[NSArray arrayWithObjects:(const id *)values count:(NSUInteger)count]];
}
void CFArrayAppendValue(CFMutableArrayRef array, const void *value) {
    if (is_ours(array))
        change(array, CFRangeMake(LAYOUT(TqMutableArrayLayout, array)->list.count, 0), &value, 1);
    else
        [MUTABLE(array) addObject:(id)value];
}
void CFArrayInsertValueAtIndex(CFMutableArrayRef array, CFIndex index, const void *value) {
    if (is_ours(array) && fits(array, CFRangeMake(index, 0)))
        change(array, CFRangeMake(index, 0), &value, 1);
    else
        [MUTABLE(array) insertObject:(id)value atIndex:(NSUInteger)index];
}
void CFArraySetValueAtIndex(CFMutableArrayRef array, CFIndex index, const void *value) {
    if (is_ours(array) && fits(array, CFRangeMake(index, 0)))
        change(array, CFRangeMake(index, index < LAYOUT(TqMutableArrayLayout, array)->list.count), &value, 1);
    else
        [MUTABLE(array) setObject:(id)value atIndexedSubscript:(NSUInteger)index];
}
void CFArrayRemoveValueAtIndex(CFMutableArrayRef array, CFIndex index) {
    [MUTABLE(array) removeObjectAtIndex:(NSUInteger)index];
}
void CFArrayRemoveAllValues(CFMutableArrayRef array) { [MUTABLE(array) removeAllObjects]; }
void CFArrayExchangeValuesAtIndices(CFMutableArrayRef array, CFIndex a, CFIndex b) {
    if (!is_ours(array)) {
        [MUTABLE(array) exchangeObjectAtIndex:(NSUInteger)a withObjectAtIndex:(NSUInteger)b];
        return;
    }
    const void *first = CFArrayGetValueAtIndex(array, a), *second = CFArrayGetValueAtIndex(array, b);
    const void **values = TqListValues(&LAYOUT(TqMutableArrayLayout, array)->list);
    values[a] = second;
    values[b] = first;
    LAYOUT(TqMutableArrayLayout, array)->changes++;
}
void CFArrayAppendArray(CFMutableArrayRef array, CFArrayRef other, CFRange range) {
    TQ_ROOM(values, range.length);
    CFArrayGetValues(other, range, values);
    CFArrayReplaceValues(array, CFRangeMake(CFArrayGetCount(array), 0), values, range.length);
}
void CFArraySortValues(CFMutableArrayRef array, CFRange range, CFComparatorFunction compare, void *context) {
    TQ_ROOM(values, range.length);
    CFArrayGetValues(array, range, values);
    TqSort(values, range.length, compare, context);
    if (is_ours(array)) {
        if (range.length)
            memcpy(TqListValues(&LAYOUT(TqMutableArrayLayout, array)->list) + range.location, values,
                   (size_t)range.length * sizeof *values);
        LAYOUT(TqMutableArrayLayout, array)->changes++;
    } else {
        CFArrayReplaceValues(array, range, values, range.length);
    }
}

/* What CFCopyDescription says of an array whose elements are no objects, or NULL. */
CFStringRef TqArrayCopyDescription(CFTypeRef array, const char *head) {
    const TqHold *hold = hold_of(array);
    if (TqHoldsObjects(hold))
        return NULL;
    CFIndex count;
    const void *const *values = values_in(array, &count);
    CFMutableStringRef text = CFStringCreateMutable(NULL, 0);
    CFStringAppendFormat(text, NULL, CFSTR("%s{type = %s, count = %ld, values = ("), head,
                         TQ_IS(array, TqArray) ? "immutable" : "mutable-small", count);
    for (CFIndex i = 0; i < count; i++) {
        CFStringRef one = hold->describe ? hold->describe(values[i]) : NULL;
        if (one)
            CFStringAppendFormat(text, NULL, CFSTR("\n\t%ld : %@"), i, one);
        else
            CFStringAppendFormat(text, NULL, CFSTR("\n\t%ld : <%p>"), i, values[i]);
        if (one)
            CFRelease(one);
    }
    CFStringAppend(text, count ? CFSTR("\n)}") : CFSTR(")}"));
    return text;
}
