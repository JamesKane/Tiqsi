/* SPDX-License-Identifier: BSD-2-Clause */
/* Collections that are a property of an object, read or changed by its methods for elements
   (docs/lld/key-value.md §1, §2). */
#include "TqKeyValue.h"

#include <objc/message.h>

/* ---- To read */

@interface TqKeyArray : NSArray {
@public
    id object;
    SEL count, one, several;
}
@end
@implementation TqKeyArray
- (void)dealloc {
    [object release];
    [super dealloc];
}
- (NSUInteger)count { return TQ_SEND(NSUInteger)(object, count); }
- (id)objectAtIndex:(NSUInteger)index {
    if (one)
        return TQ_SEND(id, NSUInteger)(object, one, index);
    return [TQ_SEND(NSArray *, NSIndexSet *)(object, several, [NSIndexSet indexSetWithIndex:index]) firstObject];
}
- (NSArray *)objectsAtIndexes:(NSIndexSet *)indexes {
    return several ? TQ_SEND(NSArray *, NSIndexSet *)(object, several, indexes) : [super objectsAtIndexes:indexes];
}
@end

@interface TqKeySet : NSSet {
@public
    id object;
    SEL count, enumerator, member;
}
@end
@implementation TqKeySet
- (void)dealloc {
    [object release];
    [super dealloc];
}
- (NSUInteger)count { return TQ_SEND(NSUInteger)(object, count); }
- (id)member:(id)each { return TQ_SEND(id, id)(object, member, each); }
- (NSEnumerator *)objectEnumerator { return TQ_SEND(NSEnumerator *)(object, enumerator); }
@end

NSArray *TqKeyValueArray(id object, NSString *key) {
    Class class = object_getClass(object);
    TqKeyArray *made = [[[TqKeyArray alloc] init] autorelease];
    made->object = [object retain];
    made->count = TqKeySelector(class, "countOf%K", key);
    made->one = TqKeySelector(class, "objectIn%KAtIndex:", key);
    made->several = TqKeySelector(class, "%kAtIndexes:", key);
    return made;
}
NSSet *TqKeyValueSet(id object, NSString *key) {
    Class class = object_getClass(object);
    TqKeySet *made = [[[TqKeySet alloc] init] autorelease];
    made->object = [object retain];
    made->count = TqKeySelector(class, "countOf%K", key);
    made->enumerator = TqKeySelector(class, "enumeratorOf%K", key);
    made->member = TqKeySelector(class, "memberOf%K:", key);
    return made;
}

/* ---- To change. A change is announced once, and then made by the implementations of the original class. */

/* A method of the original class, or nothing. */
#define CALL(selector, ...) ((void (*)(id, SEL, __VA_ARGS__))(void *)class_getMethodImplementation(original, selector))
#define HAS(name) SEL name = TqKeySelector(original, formats.name, key)

/* The property as a whole, changed in a copy by the block, or in the field itself. */
static void change_whole(id object, Class original, NSString *key, Class kind, void (^change)(id whole)) {
    const TqAccess *access = TqWriting(original, key);
    if (!access) {
        [object setValue:nil forUndefinedKey:key];
        return;
    }
    id whole = [object valueForKey:key];
    if (access->kind == TqAccessField && [whole isKindOfClass:kind]) {
        change(whole);
        return;
    }
    id copy = whole ? [[whole mutableCopy] autorelease] : [[[kind alloc] init] autorelease];
    change(copy);
    TqWrite(object, original, access, copy, key);
}

/* An array or an ordered set. */
@interface TqKeyList : NSObject {
@public
    id object;
    NSString *key;
    Class kind;
}
@end
@implementation TqKeyList
- (void)dealloc {
    [object release];
    [key release];
    [super dealloc];
}

typedef struct { const char *insert_one, *insert, *remove_one, *remove, *replace_one, *replace; } ListFormats;
static const ListFormats formats = {"insertObject:in%KAtIndex:", "insert%K:atIndexes:", "removeObjectFrom%KAtIndex:", "remove%KAtIndexes:",
                                    "replaceObjectIn%KAtIndex:withObject:", "replace%KAtIndexes:with%K:"};

/* By its methods for elements, if it has some to insert and some to remove. */
static bool changes_elements(Class original, NSString *key) {
    HAS(insert_one);
    HAS(insert);
    HAS(remove_one);
    HAS(remove);
    return (insert_one || insert) && (remove_one || remove);
}

static void insert_elements(id object, Class original, NSString *key, NSArray *objects, NSIndexSet *indexes) {
    HAS(insert_one);
    HAS(insert);
    if (insert && (!insert_one || [indexes count] != 1)) {
        CALL(insert, id, id)(object, insert, objects, indexes);
        return;
    }
    __block NSUInteger next = 0;
    [indexes enumerateIndexesUsingBlock:^(NSUInteger index, BOOL *stop) {
        (void)stop;
        CALL(insert_one, id, NSUInteger)(object, insert_one, [objects objectAtIndex:next++], index);
    }];
}
static void remove_elements(id object, Class original, NSString *key, NSIndexSet *indexes) {
    HAS(remove_one);
    HAS(remove);
    if (remove && (!remove_one || [indexes count] != 1)) {
        CALL(remove, id)(object, remove, indexes);
        return;
    }
    [indexes enumerateIndexesWithOptions:NSEnumerationReverse usingBlock:^(NSUInteger index, BOOL *stop) {
        (void)stop;
        CALL(remove_one, NSUInteger)(object, remove_one, index);
    }];
}

- (void)change:(NSKeyValueChange)change at:(NSIndexSet *)indexes with:(NSArray *)objects {
    if (change != NSKeyValueChangeRemoval && [objects count] != [indexes count])
        [NSException raise:NSInvalidArgumentException format:@"%lu objects for %lu indexes of the key %@", [objects count], [indexes count], key];
    Class original = TqOriginalClass(object);
    bool announces = TqAnnounces(object, key);
    if (announces)
        [object willChange:change valuesAtIndexes:indexes forKey:key];
    if (changes_elements(original, key)) {
        HAS(replace_one);
        HAS(replace);
        if (change == NSKeyValueChangeInsertion)
            insert_elements(object, original, key, objects, indexes);
        else if (change == NSKeyValueChangeRemoval)
            remove_elements(object, original, key, indexes);
        else if (replace_one && [indexes count] == 1)
            CALL(replace_one, NSUInteger, id)(object, replace_one, [indexes firstIndex], [objects objectAtIndex:0]);
        else if (replace)
            CALL(replace, id, id)(object, replace, indexes, objects);
        else {
            remove_elements(object, original, key, indexes);
            insert_elements(object, original, key, objects, indexes);
        }
    } else
        change_whole(object, original, key, kind, ^(id whole) {
            if (change == NSKeyValueChangeInsertion)
                [whole insertObjects:objects atIndexes:indexes];
            else if (change == NSKeyValueChangeRemoval)
                [whole removeObjectsAtIndexes:indexes];
            else
                [whole replaceObjectsAtIndexes:indexes withObjects:objects];
        });
    if (announces)
        [object didChange:change valuesAtIndexes:indexes forKey:key];
}
@end

static TqKeyList *list_of(id object, NSString *key, Class kind) {
    TqKeyList *list = [[TqKeyList alloc] init];
    list->object = [object retain];
    list->key = [key copy];
    list->kind = kind;
    return list;
}

/* nil in a list literal would be its end: the program's own method, or the collection, is to refuse it. */
static NSArray *only(id each) {
    if (!each)
        [NSException raise:NSInvalidArgumentException format:@"*** -[__NSArrayM insertObject:atIndex:]: object cannot be nil"];
    return [NSArray arrayWithObject:each];
}

#define CHANGES_ELEMENTS                                                                            \
    -(void)dealloc {                                                                                \
        [list release];                                                                             \
        [super dealloc];                                                                            \
    }                                                                                               \
    -(void)insertObject : (id)each atIndex : (NSUInteger)index {                                    \
        [list change:NSKeyValueChangeInsertion at:[NSIndexSet indexSetWithIndex:index] with:only(each)]; \
    }                                                                                               \
    -(void)insertObjects : (NSArray *)objects atIndexes : (NSIndexSet *)indexes {                   \
        [list change:NSKeyValueChangeInsertion at:indexes with:objects];                            \
    }                                                                                               \
    -(void)removeObjectAtIndex : (NSUInteger)index {                                                \
        [list change:NSKeyValueChangeRemoval at:[NSIndexSet indexSetWithIndex:index] with:nil];     \
    }                                                                                               \
    -(void)removeObjectsAtIndexes : (NSIndexSet *)indexes { [list change:NSKeyValueChangeRemoval at:indexes with:nil]; } \
    -(void)replaceObjectAtIndex : (NSUInteger)index withObject : (id)each {                         \
        [list change:NSKeyValueChangeReplacement at:[NSIndexSet indexSetWithIndex:index] with:only(each)]; \
    }                                                                                               \
    -(void)replaceObjectsAtIndexes : (NSIndexSet *)indexes withObjects : (NSArray *)objects {       \
        [list change:NSKeyValueChangeReplacement at:indexes with:objects];                          \
    }                                                                                               \
    -(NSUInteger)count { return [(NSArray *)[list->object valueForKey:list->key] count]; }          \
    -(id)objectAtIndex : (NSUInteger)index { return [[list->object valueForKey:list->key] objectAtIndex:index]; }

@interface TqKeyMutableArray : NSMutableArray {
@public
    TqKeyList *list;
}
@end
@implementation TqKeyMutableArray
CHANGES_ELEMENTS
- (void)addObject:(id)each { [self insertObject:each atIndex:[self count]]; }
- (void)removeLastObject { [self removeObjectAtIndex:[self count] - 1]; }
@end

@interface TqKeyMutableOrderedSet : NSMutableOrderedSet {
@public
    TqKeyList *list;
}
@end
@implementation TqKeyMutableOrderedSet
CHANGES_ELEMENTS
- (NSUInteger)indexOfObject:(id)each { return [[list->object valueForKey:list->key] indexOfObject:each]; }
@end

@interface TqKeyMutableSet : NSMutableSet {
@public
    id object;
    NSString *key;
}
@end
@implementation TqKeyMutableSet
- (void)dealloc {
    [object release];
    [key release];
    [super dealloc];
}
- (NSUInteger)count { return [(NSSet *)[object valueForKey:key] count]; }
- (id)member:(id)each { return [[object valueForKey:key] member:each]; }
- (NSEnumerator *)objectEnumerator { return [[object valueForKey:key] objectEnumerator]; }

typedef struct { const char *add_one, *add, *remove_one, *remove, *intersect, *set; } SetFormats;

static void change_set(id object, NSString *key, NSKeyValueSetMutationKind mutation, NSSet *objects) {
    static const SetFormats formats = {"add%KObject:", "add%K:", "remove%KObject:", "remove%K:", "intersect%K:", "set%K:"};
    Class original = TqOriginalClass(object);
    HAS(add_one);
    HAS(add);
    HAS(remove_one);
    HAS(remove);
    HAS(intersect);
    HAS(set);
    bool announces = TqAnnounces(object, key);
    if (announces)
        [object willChangeValueForKey:key withSetMutation:mutation usingObjects:objects];
    void (^adds)(NSSet *) = ^(NSSet *each) {
        if (add && (!add_one || [each count] != 1))
            CALL(add, id)(object, add, each);
        else
            for (id one in each)
                CALL(add_one, id)(object, add_one, one);
    };
    void (^removes)(NSSet *) = ^(NSSet *each) {
        if (remove && (!remove_one || [each count] != 1))
            CALL(remove, id)(object, remove, each);
        else
            for (id one in each)
                CALL(remove_one, id)(object, remove_one, one);
    };
    if ((add_one || add) && (remove_one || remove)) {
        if (mutation == NSKeyValueUnionSetMutation)
            adds(objects);
        else if (mutation == NSKeyValueMinusSetMutation)
            removes(objects);
        else if (mutation == NSKeyValueIntersectSetMutation && intersect)
            CALL(intersect, id)(object, intersect, objects);
        else if (mutation == NSKeyValueSetSetMutation && set)
            CALL(set, id)(object, set, objects);
        else {
            NSMutableSet *surplus = [[[object valueForKey:key] mutableCopy] autorelease];
            [surplus minusSet:objects];
            removes(surplus);
            if (mutation == NSKeyValueSetSetMutation) {
                NSMutableSet *lacking = [[objects mutableCopy] autorelease];
                [lacking minusSet:[object valueForKey:key]];
                adds(lacking);
            }
        }
    } else
        change_whole(object, original, key, [NSMutableSet class], ^(id whole) {
            switch (mutation) {
            case NSKeyValueUnionSetMutation: [whole unionSet:objects]; break;
            case NSKeyValueMinusSetMutation: [whole minusSet:objects]; break;
            case NSKeyValueIntersectSetMutation: [whole intersectSet:objects]; break;
            case NSKeyValueSetSetMutation: [whole setSet:objects]; break;
            }
        });
    if (announces)
        [object didChangeValueForKey:key withSetMutation:mutation usingObjects:objects];
}

- (void)addObject:(id)each { change_set(object, key, NSKeyValueUnionSetMutation, [NSSet setWithArray:only(each)]); }
- (void)removeObject:(id)each { change_set(object, key, NSKeyValueMinusSetMutation, [NSSet setWithArray:only(each)]); }
- (void)unionSet:(NSSet *)objects { change_set(object, key, NSKeyValueUnionSetMutation, objects); }
- (void)minusSet:(NSSet *)objects { change_set(object, key, NSKeyValueMinusSetMutation, objects); }
- (void)intersectSet:(NSSet *)objects { change_set(object, key, NSKeyValueIntersectSetMutation, objects); }
- (void)setSet:(NSSet *)objects { change_set(object, key, NSKeyValueSetSetMutation, objects); }
- (void)addObjectsFromArray:(NSArray *)objects { [self unionSet:[NSSet setWithArray:objects]]; }
- (void)removeAllObjects { [self intersectSet:[NSSet set]]; }
@end

@implementation NSObject (TqKeyValueProxies)

static void need(id object, NSString *key, SEL selector) {
    if (!key)
        [NSException raise:NSInvalidArgumentException format:@"*** -[%@ %s]: attempt to retrieve a value for a nil key", [object class], sel_getName(selector)];
}
- (NSMutableArray *)mutableArrayValueForKey:(NSString *)key {
    need(self, key, _cmd);
    TqKeyMutableArray *made = [[[TqKeyMutableArray alloc] init] autorelease];
    made->list = list_of(self, key, [NSMutableArray class]);
    return made;
}
- (NSMutableOrderedSet *)mutableOrderedSetValueForKey:(NSString *)key {
    need(self, key, _cmd);
    TqKeyMutableOrderedSet *made = [[[TqKeyMutableOrderedSet alloc] init] autorelease];
    made->list = list_of(self, key, [NSMutableOrderedSet class]);
    return made;
}
- (NSMutableSet *)mutableSetValueForKey:(NSString *)key {
    need(self, key, _cmd);
    TqKeyMutableSet *made = [[[TqKeyMutableSet alloc] init] autorelease];
    made->object = [self retain];
    made->key = [key copy];
    return made;
}

@end
