/* SPDX-License-Identifier: BSD-2-Clause */
/* NSSet, NSMutableSet, NSCountedSet, CFSet and CFBag (docs/lld/hash-tables.md §6). The methods of the abstract classes stand
   on count, member: and objectEnumerator, and on addObject: and removeObject: of a mutable one. */
#include <CoreFoundation/CFBag.h>
#include <CoreFoundation/CFSet.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSSet.h>
#import <Foundation/NSString.h>

#include <objc/message.h>

#include "TqEnumerators.h"
#include "TqRuntime.h"
#include "TqText.h"
#include "TqUncounted.h"

typedef struct {
    TqInstance base;
    TqTable table;
} TqSetLayout;

TQ_DECLARE_CLASS(TqSet);
TQ_DECLARE_CLASS(TqMutableSet);
TQ_DECLARE_CLASS(TqBag);
TQ_DECLARE_CLASS(TqEmptySet);
TQ_DECLARE_CLASS(TqSetPlaceholder);
TQ_DECLARE_CLASS(TqMutableSetPlaceholder);
static const TqInstance set_placeholder = {TQ_CLASS_ADDRESS(TqSetPlaceholder), TqTypeSet};
static const TqInstance mutable_placeholder = {TQ_CLASS_ADDRESS(TqMutableSetPlaceholder), TqTypeSet};
static const TqInstance empty_set = {TQ_CLASS_ADDRESS(TqEmptySet), TqTypeSet};
#define EMPTY ((id)&empty_set)

static TqTable *table_in(const void *set) {
    return TQ_IS(set, TqMutableSet) || TQ_IS(set, TqSet) || TQ_IS(set, TqBag) ? &((TqSetLayout *)(uintptr_t)set)->table : NULL;
}

static void *create(CFAllocatorRef allocator, void *class, const TqHold *hold, CFIndex expected) {
    bool bag = class == TQ_CLASS_ADDRESS(TqBag);
    TqSetLayout *set = TqCreate(allocator, class, bag ? TqTypeBag : TqTypeSet, sizeof *set);
    if (set)
        TqTableBegin(&set->table, bag ? TqTableOfCounts : TqTableOfKeys, hold, NULL, allocator, expected);
    return set;
}

/* ---- Wrong arguments */

static _Noreturn void raise_abstract(id self, SEL selector) {
    TqRaise(TqInvalidArgument, "*** -%s only defined for abstract class.  Define -[%s %s]!", sel_getName(selector),
            object_getClassName(self), sel_getName(selector));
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

/* The members of any set, in memory that lasts as long as the caller. Of a counted one each once. */
#define MEMBERS(NAME, COUNT, SET)                                                                   \
    CFIndex COUNT = (CFIndex)[(SET) count];                                                         \
    TQ_ROOM(NAME, COUNT);                                                                           \
    COUNT = get_members(SET, NAME, COUNT)

static CFIndex get_members(NSSet *set, const void **members, CFIndex room) {
    CFIndex count = 0;
    TqTable *table = table_in(set);
    if (table) {
        for (CFIndex i = -1; count < room && TqTableNext(table, &i);)
            members[count++] = TqTableKey(table, i);
    } else if (room) {
        NSEnumerator *enumerator = [set objectEnumerator];
        for (id object; count < room && (object = [enumerator nextObject]);)
            members[count++] = object;
    }
    return count;
}
#define ELEMENTS(NAME, COUNT, ARRAY)                                                                \
    CFIndex COUNT = (CFIndex)[(ARRAY) count];                                                       \
    TQ_ROOM(NAME, COUNT);                                                                           \
    if (COUNT)                                                                                      \
        [(ARRAY) getObjects:(id *)NAME range:NSMakeRange(0, (NSUInteger)COUNT)]

static id make(bool is_mutable, const void *const *objects, CFIndex count) {
    if (!is_mutable && !count)
        return EMPTY;
    TqSetLayout *made = create(NULL, is_mutable ? TQ_CLASS_ADDRESS(TqMutableSet) : TQ_CLASS_ADDRESS(TqSet), &TqHoldObjects, count);
    for (CFIndex i = 0; made && i < count; i++)
        TqTablePut(&made->table, objects[i], NULL, TqPutIfAbsent);
    return (id)made;
}

/* How often a set, counted or not, has the object. */
static NSUInteger times_in(NSSet *set, id object) {
    return [set isKindOfClass:[NSCountedSet class]] ? [(NSCountedSet *)set countForObject:object] : [set containsObject:object];
}

/* ---- NSSet */

@implementation NSSet

+ (instancetype)allocWithZone:(NSZone *)zone {
    return self == [NSSet class] ? (id)&set_placeholder : [super allocWithZone:zone];
}

- (NSUInteger)count { raise_abstract(self, _cmd); }
- (id)member:(id)object {
    (void)object;
    raise_abstract(self, _cmd);
}
- (NSEnumerator *)objectEnumerator { raise_abstract(self, _cmd); }
- (instancetype)init { return [super init]; }
- (instancetype)initWithObjects:(const id [])objects count:(NSUInteger)count {
    (void)objects, (void)count;
    raise_abstract(self, _cmd);
}

- (CFTypeID)tq_typeID { return TqTypeSet; }

- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self count] ? (id)CFSetCreateCopy(NULL, (CFSetRef)self) : EMPTY;
}
- (id)mutableCopyWithZone:(NSZone *)zone {
    (void)zone;
    return (id)CFSetCreateMutableCopy(NULL, 0, (CFSetRef)self);
}

- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state objects:(id __unsafe_unretained [])buffer count:(NSUInteger)room {
    if (!state->state)
        state->extra[0] = (unsigned long)[self objectEnumerator];
    return TqEnumerateBy(state, buffer, room, (NSEnumerator *)state->extra[0]);
}

- (NSArray *)allObjects {
    MEMBERS(members, count, self);
    return [NSArray arrayWithObjects:(const id *)members count:(NSUInteger)count];
}
- (id)anyObject { return [[self objectEnumerator] nextObject]; }
- (BOOL)containsObject:(id)object { return [self member:object] != nil; }

- (BOOL)isSubsetOfSet:(NSSet *)other {
    MEMBERS(members, count, self);
    if ([self isKindOfClass:[NSCountedSet class]] || [other isKindOfClass:[NSCountedSet class]]) {
        for (CFIndex i = 0; i < count; i++)
            if (times_in(self, (id)members[i]) > times_in(other, (id)members[i]))
                return NO;
        return YES;
    }
    for (CFIndex i = 0; i < count; i++)
        if (![other containsObject:(id)members[i]])
            return NO;
    return YES;
}
- (BOOL)intersectsSet:(NSSet *)other {
    MEMBERS(members, count, self);
    for (CFIndex i = 0; i < count; i++)
        if ([other containsObject:(id)members[i]])
            return YES;
    return NO;
}
- (BOOL)isEqualToSet:(NSSet *)other { 
    return self == other || (other && [other count] == [self count] && [self isSubsetOfSet:other] && [other isSubsetOfSet:self]);
}
- (BOOL)isEqual:(id)object { return self == object || ([object isKindOfClass:[NSSet class]] && [self isEqualToSet:object]); }
- (NSUInteger)hash { return [self count]; }

- (void)makeObjectsPerformSelector:(SEL)selector {
    if (!selector)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: selector cannot be NULL", object_getClassName(self), sel_getName(_cmd));
    for (id object in [self allObjects])
        TQ_SEND(void)(object, selector);
}
- (void)makeObjectsPerformSelector:(SEL)selector withObject:(id)argument {
    if (!selector)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: selector cannot be NULL", object_getClassName(self), sel_getName(_cmd));
    for (id object in [self allObjects])
        TQ_SEND(void, id)(object, selector, argument);
}

- (NSSet *)setByAddingObject:(id)object {
    NSMutableSet *result = [NSMutableSet setWithSet:self];
    [result addObject:object];
    return [[result copy] autorelease];
}
- (NSSet *)setByAddingObjectsFromSet:(NSSet *)other {
    NSMutableSet *result = [NSMutableSet setWithSet:self];
    [result unionSet:other];
    return [[result copy] autorelease];
}
- (NSSet *)setByAddingObjectsFromArray:(NSArray *)other {
    NSMutableSet *result = [NSMutableSet setWithSet:self];
    [result addObjectsFromArray:other];
    return [[result copy] autorelease];
}

- (void)enumerateObjectsWithOptions:(NSEnumerationOptions)options usingBlock:(void (^)(id, BOOL *))block {
    (void)options;
    check_block(self, _cmd, block);
    BOOL stop = NO;
    for (id object in [self allObjects]) {
        block(object, &stop);
        if (stop)
            break;
    }
}
- (void)enumerateObjectsUsingBlock:(void (^)(id, BOOL *))block {
    check_block(self, _cmd, block);
    [self enumerateObjectsWithOptions:0 usingBlock:block];
}
- (NSSet *)objectsWithOptions:(NSEnumerationOptions)options passingTest:(BOOL (^)(id, BOOL *))test {
    check_block(self, _cmd, test);
    NSMutableSet *result = [NSMutableSet set];
    [self enumerateObjectsWithOptions:options usingBlock:^(id object, BOOL *stop) {
        if (test(object, stop))
            [result addObject:object];
    }];
    return [[result copy] autorelease];
}
- (NSSet *)objectsPassingTest:(BOOL (^)(id, BOOL *))test { return [self objectsWithOptions:0 passingTest:test]; }

- (NSString *)descriptionWithLocale:(id)locale {
    TqTable *table = table_in(self);
    bool objects = !table || TqHoldsObjects(table->key);
    MEMBERS(members, count, self);
    NSMutableString *text = [NSMutableString stringWithString:@"{(\n"];
    for (CFIndex i = 0; i < count; i++) {
        TqAppendDepth(text, 1);
        [text appendString:objects ? TqDescribeElement((id)members[i], locale, 1) : [NSString stringWithFormat:@"%p", members[i]]];
        [text appendString:i + 1 < count ? @",\n" : @"\n"];
    }
    [text appendString:@")}"];
    return text;
}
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

- (instancetype)initWithObjects:(id)first, ... {
    COLLECT(objects, count, first);
    return [self initWithObjects:(const id *)objects count:(NSUInteger)count];
}
- (instancetype)initWithSet:(NSSet *)set {
    MEMBERS(members, count, set);
    return [self initWithObjects:(const id *)members count:(NSUInteger)count];
}
- (instancetype)initWithSet:(NSSet *)set copyItems:(BOOL)copy {
    MEMBERS(members, count, set);
    for (CFIndex i = 0; copy && i < count; i++)
        members[i] = [[(id)members[i] copyWithZone:nil] autorelease];
    return [self initWithObjects:(const id *)members count:(NSUInteger)count];
}
- (instancetype)initWithArray:(NSArray *)array {
    ELEMENTS(objects, count, array);
    return [self initWithObjects:(const id *)objects count:(NSUInteger)count];
}
+ (instancetype)set { return [[[self alloc] init] autorelease]; }
+ (instancetype)setWithObject:(id)object { return [[[self alloc] initWithObjects:&object count:1] autorelease]; }
+ (instancetype)setWithObjects:(const id [])objects count:(NSUInteger)count {
    return [[[self alloc] initWithObjects:objects count:count] autorelease];
}
+ (instancetype)setWithObjects:(id)first, ... {
    COLLECT(objects, count, first);
    return [[[self alloc] initWithObjects:(const id *)objects count:(NSUInteger)count] autorelease];
}
+ (instancetype)setWithSet:(NSSet *)set { return [[[self alloc] initWithSet:set] autorelease]; }
+ (instancetype)setWithArray:(NSArray *)array { return [[[self alloc] initWithArray:array] autorelease]; }

@end

/* ---- NSMutableSet */

@implementation NSMutableSet

+ (instancetype)allocWithZone:(NSZone *)zone {
    return self == [NSMutableSet class] ? (id)&mutable_placeholder : [super allocWithZone:zone];
}

- (void)addObject:(id)object {
    (void)object;
    raise_abstract(self, _cmd);
}
- (void)removeObject:(id)object {
    (void)object;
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
    for (NSUInteger i = 0; i < count; i++)
        [self addObject:objects[i]];
    return self;
}
+ (instancetype)setWithCapacity:(NSUInteger)capacity { return [[[self alloc] initWithCapacity:capacity] autorelease]; }

- (void)addObjectsFromArray:(NSArray *)array {
    ELEMENTS(objects, count, array);
    for (CFIndex i = 0; i < count; i++)
        [self addObject:(id)objects[i]];
}
- (void)removeAllObjects {
    for (id object in [self allObjects])
        [self removeObject:object];
}
- (void)unionSet:(NSSet *)other {
    if (other == self)
        return;
    MEMBERS(members, count, other);
    for (CFIndex i = 0; i < count; i++)
        [self addObject:(id)members[i]];
}
- (void)minusSet:(NSSet *)other {
    if (other == self) {
        [self removeAllObjects];
        return;
    }
    MEMBERS(members, count, other);
    for (CFIndex i = 0; i < count; i++)
        [self removeObject:(id)members[i]];
}
- (void)intersectSet:(NSSet *)other {
    if (other == self)
        return;
    for (id object in [self allObjects])
        if (![other containsObject:object])
            [self removeObject:object];
}
- (void)setSet:(NSSet *)other {
    if (other == self)
        return;
    [self removeAllObjects];
    [self unionSet:other];
}

@end

/* ---- NSCountedSet, which holds a table of its own */

#define COUNTED ((TqTable *)_table)

@implementation NSCountedSet

- (instancetype)init { return [self initWithCapacity:0]; }
- (instancetype)initWithCapacity:(NSUInteger)capacity {
    (void)capacity;
    self = [super init];
    if (self) {
        _table = malloc(sizeof(TqTable));
        if (!_table)
            TqFail("no memory for a counted set");
        TqTableBegin(_table, TqTableOfCounts, &TqHoldObjects, NULL, NULL, 0);
    }
    return self;
}
- (instancetype)initWithArray:(NSArray *)array {
    ELEMENTS(objects, count, array);
    return [super initWithObjects:(const id *)objects count:(NSUInteger)count];
}
- (instancetype)initWithSet:(NSSet *)set {
    self = [self initWithCapacity:0];
    [self unionSet:set];
    return self;
}
- (void)dealloc {
    TqTableEnd(_table);
    free(_table);
    [super dealloc];
}

- (id)copyWithZone:(NSZone *)zone { return [self mutableCopyWithZone:zone]; }
- (id)mutableCopyWithZone:(NSZone *)zone {
    NSCountedSet *copy = [[NSCountedSet allocWithZone:zone] initWithCapacity:0];
    for (CFIndex i = -1; TqTableNext(COUNTED, &i);)
        [copy tq_addObject:(id)TqTableKey(COUNTED, i) times:(NSUInteger)TqTableCount(COUNTED, i)];
    return copy;
}

- (NSUInteger)count { return (NSUInteger)COUNTED->count; }
- (id)member:(id)object {
    CFIndex place = object ? TqTableFind(COUNTED, object) : -1;
    return place < 0 ? nil : (id)TqTableKey(COUNTED, place);
}
- (NSUInteger)countForObject:(id)object {
    CFIndex place = object ? TqTableFind(COUNTED, object) : -1;
    return place < 0 ? 0 : (NSUInteger)TqTableCount(COUNTED, place);
}
- (NSEnumerator *)objectEnumerator { return TqEnumeratorOfTable(self, COUNTED, false); }
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state objects:(id __unsafe_unretained [])buffer count:(NSUInteger)room {
    return TqEnumerateTable(state, buffer, room, COUNTED);
}
- (void)addObject:(id)object {
    check_object(self, _cmd, object);
    TqTableCountUp(COUNTED, object);
}
- (void)tq_addObject:(id)object times:(NSUInteger)times {
    [self addObject:object];
    TqTableCountMore(COUNTED, object, (CFIndex)times - 1);
}
- (void)removeObject:(id)object {
    check_object(self, _cmd, object);
    TqTableCountDown(COUNTED, object);
}
- (void)removeAllObjects { TqTableRemoveAll(COUNTED); }
- (void)intersectSet:(NSSet *)other {
    for (id object in [self allObjects])
        for (NSUInteger more = [self countForObject:object], kept = times_in(other, object); more > kept; more--)
            [self removeObject:object];
}
- (void)unionSet:(NSSet *)other {
    for (id object in [other allObjects])
        for (NSUInteger times = times_in(other, object); times > 0; times--)
            [self addObject:object];
}
- (void)minusSet:(NSSet *)other {
    for (id object in [other allObjects])
        for (NSUInteger times = times_in(other, object); times > 0; times--)
            [self removeObject:object];
}
/* The counts are in this one alone. */
- (NSString *)description { return [super descriptionWithLocale:nil]; }
- (NSString *)descriptionWithLocale:(id)locale {
    (void)locale;
    NSMutableString *text = [NSMutableString stringWithFormat:@"<%s: %p> (", object_getClassName(self), (void *)self];
    const char *between = "";
    for (id object in self) {
        [text appendFormat:@"%s%@ [%lu]", between, object, [self countForObject:object]];
        between = ", ";
    }
    [text appendString:@")"];
    return text;
}

@end

/* ---- The classes that programs do not see */

@interface TqSetPlaceholder : NSSet
@end
@implementation TqSetPlaceholder
- (instancetype)init { return EMPTY; }
- (instancetype)initWithObjects:(const id [])objects count:(NSUInteger)count {
    check_objects(self, _cmd, objects, count);
    return make(false, (const void *const *)objects, (CFIndex)count);
}
TQ_NEVER_COUNTED
@end

@interface TqMutableSetPlaceholder : NSMutableSet
@end
@implementation TqMutableSetPlaceholder
- (instancetype)init { return make(true, NULL, 0); }
- (instancetype)initWithObjects:(const id [])objects count:(NSUInteger)count {
    check_objects(self, _cmd, objects, count);
    return make(true, (const void *const *)objects, (CFIndex)count);
}
TQ_NEVER_COUNTED
@end

@interface TqEmptySet : NSSet
@end
@implementation TqEmptySet
- (NSUInteger)count { return 0; }
- (id)member:(id)object {
    (void)object;
    return nil;
}
- (NSEnumerator *)objectEnumerator { return [[NSArray array] objectEnumerator]; }
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state objects:(id __unsafe_unretained [])buffer count:(NSUInteger)room {
    (void)state, (void)buffer, (void)room;
    return 0;
}
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return self;
}
TQ_NEVER_COUNTED
@end

#define TABLE (&((TqSetLayout *)(void *)self)->table)
#define FAST_SET                                                                                    \
    - (NSUInteger)count { return (NSUInteger)TABLE->count; }                                        \
    - (id)member:(id)object {                                                                       \
        if (!object && TABLE->key->equality == TqEqualObjects)                                      \
            return nil;                                                                             \
        CFIndex place = TqTableFind(TABLE, object);                                                 \
        return place < 0 ? nil : (id)TqTableKey(TABLE, place);                                      \
    }                                                                                               \
    - (NSEnumerator *)objectEnumerator { return TqEnumeratorOfTable(self, TABLE, false); }          \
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

@interface TqSet : NSSet
@end
@implementation TqSet
FAST_SET
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}
@end

@interface TqMutableSet : NSMutableSet
@end
@implementation TqMutableSet
FAST_SET
- (void)addObject:(id)object {
    check_object(self, _cmd, object);
    TqTablePut(TABLE, object, NULL, TqPutIfAbsent);
}
- (void)removeObject:(id)object {
    check_object(self, _cmd, object);
    TqTableRemove(TABLE, object);
}
- (void)removeAllObjects { TqTableRemoveAll(TABLE); }
@end

/* No class of Foundation's stands for a bag. */
@interface TqBag : NSObject
@end
@implementation TqBag
- (CFTypeID)tq_typeID { return TqTypeBag; }
- (BOOL)isEqual:(id)object {
    if (self == object)
        return YES;
    TqTable *other = object && TQ_IS(object, TqBag) ? table_in(object) : NULL;
    if (!other || other->count != TABLE->count)
        return NO;
    for (CFIndex i = -1; TqTableNext(TABLE, &i);) {
        CFIndex place = TqTableFind(other, TqTableKey(TABLE, i));
        if (place < 0 || TqTableCount(other, place) != TqTableCount(TABLE, i))
            return NO;
    }
    return YES;
}
- (NSUInteger)hash { return (NSUInteger)TABLE->count; }
- (void)dealloc {
    TqTableEnd(TABLE);
    TqDestroy(self);
    return;
    [super dealloc]; /* not reached: TqDestroy has ended the object */
}
@end

/* ---- CFSet */

const void *TqRetainCallBack(CFAllocatorRef allocator, const void *value);
void TqReleaseCallBack(CFAllocatorRef allocator, const void *value);
const void *TqCopyStringCallBack(CFAllocatorRef allocator, const void *value);

const CFSetCallBacks kCFTypeSetCallBacks = {0, TqRetainCallBack, TqReleaseCallBack, CFCopyDescription, CFEqual, CFHash};
const CFSetCallBacks kCFCopyStringSetCallBacks = {0, TqCopyStringCallBack, TqReleaseCallBack, CFCopyDescription, CFEqual, CFHash};
const CFBagCallBacks kCFTypeBagCallBacks = {0, TqRetainCallBack, TqReleaseCallBack, CFCopyDescription, CFEqual, CFHash};
const CFBagCallBacks kCFCopyStringBagCallBacks = {0, TqCopyStringCallBack, TqReleaseCallBack, CFCopyDescription, CFEqual, CFHash};

#define HOLD(CALLBACKS)                                                                             \
    (!(CALLBACKS) ? &TqHoldNothing                                                                  \
        : TqHoldMake(&(TqHold){.retain = (CALLBACKS)->retain, .release = (CALLBACKS)->release,      \
                               .describe = (CALLBACKS)->copyDescription, .equal = (CALLBACKS)->equal, .hash = (CALLBACKS)->hash}))

#define SET(S) ((NSSet *)(S))
#define MUTABLE(S) ((NSMutableSet *)(S))

CFTypeID CFSetGetTypeID(void) { return TqTypeSet; }

CFSetRef CFSetCreate(CFAllocatorRef allocator, const void **values, CFIndex count, const CFSetCallBacks *callbacks) {
    TqSetLayout *made = create(allocator, TQ_CLASS_ADDRESS(TqSet), HOLD(callbacks), count);
    for (CFIndex i = 0; made && i < count; i++)
        TqTablePut(&made->table, values[i], NULL, TqPutIfAbsent);
    return (CFSetRef)made;
}
CFMutableSetRef CFSetCreateMutable(CFAllocatorRef allocator, CFIndex capacity, const CFSetCallBacks *callbacks) {
    (void)capacity;
    return create(allocator, TQ_CLASS_ADDRESS(TqMutableSet), HOLD(callbacks), 0);
}
static void *create_copy(CFAllocatorRef allocator, void *class, CFSetRef set) {
    TqTable *table = table_in(set);
    MEMBERS(members, count, SET(set));
    TqSetLayout *made = create(allocator, class, table ? TqHoldKeep(table->key) : &TqHoldObjects, count);
    for (CFIndex i = 0; made && i < count; i++)
        TqTablePut(&made->table, members[i], NULL, TqPutIfAbsent);
    return made;
}
CFSetRef CFSetCreateCopy(CFAllocatorRef allocator, CFSetRef set) {
    if (TqAllocatorIsStatic(allocator) && (TQ_IS(set, TqSet) || TQ_IS(set, TqEmptySet)))
        return CFRetain(set);
    return create_copy(allocator, TQ_CLASS_ADDRESS(TqSet), set);
}
CFMutableSetRef CFSetCreateMutableCopy(CFAllocatorRef allocator, CFIndex capacity, CFSetRef set) {
    (void)capacity;
    return create_copy(allocator, TQ_CLASS_ADDRESS(TqMutableSet), set);
}

CFIndex CFSetGetCount(CFSetRef set) { return (CFIndex)[SET(set) count]; }
Boolean CFSetGetValueIfPresent(CFSetRef set, const void *candidate, const void **value) {
    const void *found;
    TqTable *table = table_in(set);
    if (table) {
        CFIndex place = !candidate && table->key->equality == TqEqualObjects ? -1 : TqTableFind(table, candidate);
        if (place < 0)
            return false;
        found = TqTableKey(table, place);
    } else {
        found = [SET(set) member:(id)candidate];
        if (!found)
            return false;
    }
    if (value)
        *value = found;
    return true;
}
const void *CFSetGetValue(CFSetRef set, const void *value) {
    const void *found = NULL;
    CFSetGetValueIfPresent(set, value, &found);
    return found;
}
Boolean CFSetContainsValue(CFSetRef set, const void *value) { return CFSetGetValueIfPresent(set, value, NULL); }
CFIndex CFSetGetCountOfValue(CFSetRef set, const void *value) { return CFSetContainsValue(set, value); }
void CFSetGetValues(CFSetRef set, const void **values) {
    MEMBERS(members, count, SET(set));
    if (count)
        memcpy(values, members, (size_t)count * sizeof *values);
}
void CFSetApplyFunction(CFSetRef set, CFSetApplierFunction function, void *context) {
    MEMBERS(members, count, SET(set));
    for (CFIndex i = 0; i < count; i++)
        function(members[i], context);
}

/* An immutable one is left as it is. */
static bool put(CFMutableSetRef set, const void *value, TqPut how) {
    if (TQ_IS(set, TqMutableSet))
        TqTablePut(table_in(set), value, NULL, how);
    return TQ_IS(set, TqMutableSet);
}
void CFSetAddValue(CFMutableSetRef set, const void *value) {
    if (!put(set, value, TqPutIfAbsent))
        [MUTABLE(set) addObject:(id)value];
}
void CFSetSetValue(CFMutableSetRef set, const void *value) {
    if (!put(set, value, TqPutAlways)) {
        [MUTABLE(set) removeObject:(id)value];
        [MUTABLE(set) addObject:(id)value];
    }
}
void CFSetReplaceValue(CFMutableSetRef set, const void *value) {
    if (!put(set, value, TqPutIfPresent) && [MUTABLE(set) containsObject:(id)value]) {
        [MUTABLE(set) removeObject:(id)value];
        [MUTABLE(set) addObject:(id)value];
    }
}
void CFSetRemoveValue(CFMutableSetRef set, const void *value) {
    if (TQ_IS(set, TqMutableSet))
        TqTableRemove(table_in(set), value);
    else
        [MUTABLE(set) removeObject:(id)value];
}
void CFSetRemoveAllValues(CFMutableSetRef set) { [MUTABLE(set) removeAllObjects]; }

/* ---- CFBag */

#define BAG(B) (&((TqSetLayout *)(uintptr_t)(B))->table)

CFTypeID CFBagGetTypeID(void) { return TqTypeBag; }

CFMutableBagRef CFBagCreateMutable(CFAllocatorRef allocator, CFIndex capacity, const CFBagCallBacks *callbacks) {
    (void)capacity;
    return create(allocator, TQ_CLASS_ADDRESS(TqBag), HOLD(callbacks), 0);
}
CFBagRef CFBagCreate(CFAllocatorRef allocator, const void **values, CFIndex count, const CFBagCallBacks *callbacks) {
    CFMutableBagRef bag = CFBagCreateMutable(allocator, 0, callbacks);
    for (CFIndex i = 0; bag && i < count; i++)
        CFBagAddValue(bag, values[i]);
    return bag;
}
CFMutableBagRef CFBagCreateMutableCopy(CFAllocatorRef allocator, CFIndex capacity, CFBagRef bag) {
    (void)capacity;
    TqSetLayout *made = create(allocator, TQ_CLASS_ADDRESS(TqBag), TqHoldKeep(BAG(bag)->key), BAG(bag)->count);
    for (CFIndex i = -1; made && TqTableNext(BAG(bag), &i);)
        for (CFIndex times = TqTableCount(BAG(bag), i); times > 0; times--)
            TqTableCountUp(&made->table, TqTableKey(BAG(bag), i));
    return (CFMutableBagRef)made;
}
CFBagRef CFBagCreateCopy(CFAllocatorRef allocator, CFBagRef bag) { return CFBagCreateMutableCopy(allocator, 0, bag); }

CFIndex CFBagGetCount(CFBagRef bag) {
    CFIndex count = 0;
    for (CFIndex i = -1; TqTableNext(BAG(bag), &i);)
        count += TqTableCount(BAG(bag), i);
    return count;
}
CFIndex CFBagGetCountOfValue(CFBagRef bag, const void *value) {
    CFIndex place = TqTableFind(BAG(bag), value);
    return place < 0 ? 0 : TqTableCount(BAG(bag), place);
}
Boolean CFBagContainsValue(CFBagRef bag, const void *value) { return TqTableFind(BAG(bag), value) >= 0; }
Boolean CFBagGetValueIfPresent(CFBagRef bag, const void *candidate, const void **value) {
    CFIndex place = TqTableFind(BAG(bag), candidate);
    if (place >= 0 && value)
        *value = TqTableKey(BAG(bag), place);
    return place >= 0;
}
const void *CFBagGetValue(CFBagRef bag, const void *value) {
    const void *found = NULL;
    CFBagGetValueIfPresent(bag, value, &found);
    return found;
}
void CFBagGetValues(CFBagRef bag, const void **values) {
    for (CFIndex i = -1; TqTableNext(BAG(bag), &i);)
        for (CFIndex times = TqTableCount(BAG(bag), i); times > 0; times--)
            *values++ = TqTableKey(BAG(bag), i);
}
void CFBagApplyFunction(CFBagRef bag, CFBagApplierFunction function, void *context) {
    CFIndex count = CFBagGetCount(bag);
    TQ_ROOM(values, count);
    CFBagGetValues(bag, values);
    for (CFIndex i = 0; i < count; i++)
        function(values[i], context);
}
void CFBagAddValue(CFMutableBagRef bag, const void *value) { TqTableCountUp(BAG(bag), value); }
void CFBagReplaceValue(CFMutableBagRef bag, const void *value) { TqTablePut(BAG(bag), value, NULL, TqPutIfPresent); }
void CFBagSetValue(CFMutableBagRef bag, const void *value) {
    if (CFBagContainsValue(bag, value))
        CFBagReplaceValue(bag, value);
    else
        CFBagAddValue(bag, value);
}
void CFBagRemoveValue(CFMutableBagRef bag, const void *value) { TqTableCountDown(BAG(bag), value); }
void CFBagRemoveAllValues(CFMutableBagRef bag) { TqTableRemoveAll(BAG(bag)); }

/* What CFCopyDescription says of a bag, or of a set whose members are no objects, or NULL. */
CFStringRef TqSetCopyDescription(CFTypeRef set, const char *head) {
    TqTable *table = table_in(set);
    bool bag = TQ_IS(set, TqBag);
    if (!table || (!bag && TqHoldsObjects(table->key)))
        return NULL;
    CFMutableStringRef text = CFStringCreateMutable(NULL, 0);
    CFStringAppendFormat(text, NULL, CFSTR("%s{type = %s %s, count = %ld,\nentries =>\n"), head,
                         TQ_IS(set, TqSet) ? "immutable" : "mutable", bag ? "bag" : "set",
                         bag ? CFBagGetCount((CFBagRef)set) : table->count);
    for (CFIndex i = -1; TqTableNext(table, &i);) {
        const void *value = TqTableKey(table, i);
        CFStringRef one = table->key->describe ? table->key->describe(value) : CFStringCreateWithFormat(NULL, NULL, CFSTR("<%p>"), value);
        CFStringAppendFormat(text, NULL, CFSTR("\t%ld : %@"), i, one);
        if (bag)
            CFStringAppendFormat(text, NULL, CFSTR(" (%ld)"), TqTableCount(table, i));
        CFStringAppend(text, CFSTR("\n"));
        if (one)
            CFRelease(one);
    }
    CFStringAppend(text, CFSTR("}\n"));
    return text;
}
