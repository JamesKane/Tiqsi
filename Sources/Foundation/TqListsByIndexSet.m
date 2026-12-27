/* SPDX-License-Identifier: BSD-2-Clause */
/* What arrays and ordered sets do with an NSIndexSet, whose class is in this library. */
#import <Foundation/NSArray.h>
#import <Foundation/NSIndexSet.h>
#import <Foundation/NSOrderedSet.h>

#include <stdlib.h>

#include "TqInternal.h"

static void check(id self, SEL selector, NSIndexSet *indexes, NSUInteger count) {
    if (!indexes)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: index set cannot be nil", object_getClassName(self), sel_getName(selector));
    NSUInteger last = [indexes lastIndex];
    if (last != NSNotFound && last >= count) {
        if (!count)
            TqRaise(TqRangeException, "*** -[%s %s]: index %lu in index set beyond bounds for empty array", object_getClassName(self),
                    sel_getName(selector), last);
        TqRaise(TqRangeException, "*** -[%s %s]: index %lu in index set beyond bounds [0 .. %lu]", object_getClassName(self),
                sel_getName(selector), last, count - 1);
    }
}
static void check_count(id self, SEL selector, NSArray *objects, NSIndexSet *indexes) {
    if ([objects count] != [indexes count])
        TqRaise(TqInvalidArgument, "*** -[%s %s]: count of array (%lu) differs from count of index set (%lu)",
                object_getClassName(self), sel_getName(selector), [objects count], [indexes count]);
}

/* An array or an ordered set. */
#define LIST(SELF) ((NSArray *)(SELF))

static NSArray *objects_at(id self, SEL selector, NSIndexSet *indexes) {
    check(self, selector, indexes, [LIST(self) count]);
    NSMutableArray *result = [NSMutableArray array];
    [indexes enumerateIndexesUsingBlock:^(NSUInteger index, BOOL *stop) {
        (void)stop;
        [result addObject:[LIST(self) objectAtIndex:index]];
    }];
    return [[result copy] autorelease];
}
static void enumerate(id self, SEL selector, NSIndexSet *indexes, NSEnumerationOptions options, void (^block)(id, NSUInteger, BOOL *)) {
    if (!block)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: block cannot be nil", object_getClassName(self), sel_getName(selector));
    check(self, selector, indexes, [LIST(self) count]);
    [indexes enumerateIndexesWithOptions:options usingBlock:^(NSUInteger index, BOOL *stop) {
        block([LIST(self) objectAtIndex:index], index, stop);
    }];
}
static NSIndexSet *passing(id self, SEL selector, NSIndexSet *indexes, NSEnumerationOptions options, BOOL (^test)(id, NSUInteger, BOOL *)) {
    NSMutableIndexSet *result = [NSMutableIndexSet indexSet];
    if (!test)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: predicate cannot be nil", object_getClassName(self), sel_getName(selector));
    enumerate(self, selector, indexes, options, ^(id object, NSUInteger index, BOOL *stop) {
        if (test(object, index, stop))
            [result addIndex:index];
    });
    return [[result copy] autorelease];
}
static NSIndexSet *all(id self) { return [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, [LIST(self) count])]; }

@implementation NSArray (TqIndexSets)
- (NSArray *)objectsAtIndexes:(NSIndexSet *)indexes { return objects_at(self, _cmd, indexes); }
- (void)enumerateObjectsAtIndexes:(NSIndexSet *)indexes options:(NSEnumerationOptions)options
                       usingBlock:(void (^)(id, NSUInteger, BOOL *))block {
    enumerate(self, _cmd, indexes, options, block);
}
- (NSUInteger)indexOfObjectAtIndexes:(NSIndexSet *)indexes options:(NSEnumerationOptions)options
                         passingTest:(BOOL (^)(id, NSUInteger, BOOL *))test {
    __block NSUInteger found = NSNotFound;
    enumerate(self, _cmd, indexes, options, ^(id object, NSUInteger index, BOOL *stop) {
        if (test(object, index, stop)) {
            found = index;
            *stop = YES;
        }
    });
    return found;
}
- (NSIndexSet *)indexesOfObjectsAtIndexes:(NSIndexSet *)indexes options:(NSEnumerationOptions)options
                              passingTest:(BOOL (^)(id, NSUInteger, BOOL *))test {
    return passing(self, _cmd, indexes, options, test);
}
- (NSIndexSet *)indexesOfObjectsWithOptions:(NSEnumerationOptions)options passingTest:(BOOL (^)(id, NSUInteger, BOOL *))test {
    return passing(self, _cmd, all(self), options, test);
}
- (NSIndexSet *)indexesOfObjectsPassingTest:(BOOL (^)(id, NSUInteger, BOOL *))test { return passing(self, _cmd, all(self), 0, test); }
@end

@implementation NSMutableArray (TqIndexSets)
/* Each index is one of the array as it is after the insertion. */
- (void)insertObjects:(NSArray *)objects atIndexes:(NSIndexSet *)indexes {
    check_count(self, _cmd, objects, indexes);
    check(self, _cmd, indexes, [self count] + [indexes count]);
    __block NSUInteger next = 0;
    [indexes enumerateIndexesUsingBlock:^(NSUInteger index, BOOL *stop) {
        (void)stop;
        [self insertObject:[objects objectAtIndex:next++] atIndex:index];
    }];
}
- (void)removeObjectsAtIndexes:(NSIndexSet *)indexes {
    check(self, _cmd, indexes, [self count]);
    [indexes enumerateRangesWithOptions:NSEnumerationReverse usingBlock:^(NSRange range, BOOL *stop) {
        (void)stop;
        [self removeObjectsInRange:range];
    }];
}
- (void)replaceObjectsAtIndexes:(NSIndexSet *)indexes withObjects:(NSArray *)objects {
    check_count(self, _cmd, objects, indexes);
    check(self, _cmd, indexes, [self count]);
    __block NSUInteger next = 0;
    [indexes enumerateIndexesUsingBlock:^(NSUInteger index, BOOL *stop) {
        (void)stop;
        [self replaceObjectAtIndex:index withObject:[objects objectAtIndex:next++]];
    }];
}
@end

@implementation NSOrderedSet (TqIndexSets)
- (NSArray *)objectsAtIndexes:(NSIndexSet *)indexes { return objects_at(self, _cmd, indexes); }
- (void)enumerateObjectsAtIndexes:(NSIndexSet *)indexes options:(NSEnumerationOptions)options
                       usingBlock:(void (^)(id, NSUInteger, BOOL *))block {
    enumerate(self, _cmd, indexes, options, block);
}
- (NSIndexSet *)indexesOfObjectsWithOptions:(NSEnumerationOptions)options passingTest:(BOOL (^)(id, NSUInteger, BOOL *))test {
    return passing(self, _cmd, all(self), options, test);
}
- (NSIndexSet *)indexesOfObjectsPassingTest:(BOOL (^)(id, NSUInteger, BOOL *))test { return passing(self, _cmd, all(self), 0, test); }
@end

@implementation NSMutableOrderedSet (TqIndexSets)
- (void)insertObjects:(NSArray *)objects atIndexes:(NSIndexSet *)indexes {
    check_count(self, _cmd, objects, indexes);
    check(self, _cmd, indexes, [self count] + [indexes count]);
    __block NSUInteger next = 0;
    [indexes enumerateIndexesUsingBlock:^(NSUInteger index, BOOL *stop) {
        (void)stop;
        [self insertObject:[objects objectAtIndex:next++] atIndex:MIN(index, [self count])];
    }];
}
- (void)removeObjectsAtIndexes:(NSIndexSet *)indexes {
    check(self, _cmd, indexes, [self count]);
    [indexes enumerateRangesWithOptions:NSEnumerationReverse usingBlock:^(NSRange range, BOOL *stop) {
        (void)stop;
        [self removeObjectsInRange:range];
    }];
}
- (void)replaceObjectsAtIndexes:(NSIndexSet *)indexes withObjects:(NSArray *)objects {
    check_count(self, _cmd, objects, indexes);
    check(self, _cmd, indexes, [self count]);
    __block NSUInteger next = 0;
    [indexes enumerateIndexesUsingBlock:^(NSUInteger index, BOOL *stop) {
        (void)stop;
        [self replaceObjectAtIndex:index withObject:[objects objectAtIndex:next++]];
    }];
}
/* The index is one of the set without the objects that move. */
- (void)moveObjectsAtIndexes:(NSIndexSet *)indexes toIndex:(NSUInteger)index {
    NSArray *objects = [self objectsAtIndexes:indexes];
    [self removeObjectsAtIndexes:indexes];
    if (index > [self count])
        TqRaise(TqRangeException, "*** -[%s %s]: index %lu beyond bounds (%lu)", object_getClassName(self), sel_getName(_cmd), index,
                [self count]);
    for (NSUInteger i = 0; i < [objects count]; i++)
        [self insertObject:[objects objectAtIndex:i] atIndex:index + i];
}
@end
