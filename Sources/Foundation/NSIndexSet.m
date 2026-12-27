/* SPDX-License-Identifier: BSD-2-Clause */
/* A set of indexes is a list of ranges, sorted, with a gap between each two. */
#import <Foundation/NSIndexSet.h>
#import <Foundation/NSString.h>

#include <stdlib.h>
#include <string.h>

#include "TqInternal.h"

static void check(id self, SEL selector, NSRange range) {
    if (range.location >= NSNotFound || range.length > NSNotFound - range.location)
        TqRaise(TqRangeException, "*** -[%s %s]: Range {%lu, %lu} exceeds maximum index value of NSNotFound - 1",
                object_getClassName(self), sel_getName(selector), range.location, range.length);
}

@implementation NSIndexSet

- (instancetype)init { return [super init]; }
- (instancetype)initWithIndexesInRange:(NSRange)range {
    if (range.length)
        check(self, _cmd, range);
    self = [super init];
    if (self && range.length) {
        _ranges = malloc(sizeof range);
        if (!_ranges)
            TqFail("no memory for an index set");
        _ranges[0] = range;
        _rangeCount = _rangeCapacity = 1;
    }
    return self;
}
- (instancetype)initWithIndex:(NSUInteger)index { return [self initWithIndexesInRange:NSMakeRange(index, 1)]; }
- (instancetype)initWithIndexSet:(NSIndexSet *)other {
    if (!other)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: index set argument is nil", object_getClassName(self), sel_getName(_cmd));
    self = [super init];
    if (self && other->_rangeCount) {
        _ranges = malloc(other->_rangeCount * sizeof *_ranges);
        if (!_ranges)
            TqFail("no memory for an index set");
        memcpy(_ranges, other->_ranges, other->_rangeCount * sizeof *_ranges);
        _rangeCount = _rangeCapacity = other->_rangeCount;
    }
    return self;
}
- (void)dealloc {
    free(_ranges);
    [super dealloc];
}
+ (instancetype)indexSet { return [[[self alloc] init] autorelease]; }
+ (instancetype)indexSetWithIndex:(NSUInteger)index { return [[[self alloc] initWithIndex:index] autorelease]; }
+ (instancetype)indexSetWithIndexesInRange:(NSRange)range { return [[[self alloc] initWithIndexesInRange:range] autorelease]; }

- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self isKindOfClass:[NSMutableIndexSet class]] ? [[NSIndexSet alloc] initWithIndexSet:self] : [self retain];
}
- (id)mutableCopyWithZone:(NSZone *)zone { return [[NSMutableIndexSet allocWithZone:zone] initWithIndexSet:self]; }

/* The first range that ends after index. */
static NSUInteger range_after(NSIndexSet *self, NSUInteger index) {
    NSUInteger low = 0, high = self->_rangeCount;
    while (low < high) {
        NSUInteger middle = low + (high - low) / 2;
        if (NSMaxRange(self->_ranges[middle]) > index)
            high = middle;
        else
            low = middle + 1;
    }
    return low;
}

- (NSUInteger)count {
    NSUInteger count = 0;
    for (NSUInteger i = 0; i < _rangeCount; i++)
        count += _ranges[i].length;
    return count;
}
- (NSUInteger)firstIndex { return _rangeCount ? _ranges[0].location : NSNotFound; }
- (NSUInteger)lastIndex { return _rangeCount ? NSMaxRange(_ranges[_rangeCount - 1]) - 1 : NSNotFound; }
- (NSUInteger)indexGreaterThanOrEqualToIndex:(NSUInteger)index {
    NSUInteger i = range_after(self, index);
    return i == _rangeCount ? NSNotFound : MAX(index, _ranges[i].location);
}
- (NSUInteger)indexGreaterThanIndex:(NSUInteger)index {
    return index >= NSNotFound ? NSNotFound : [self indexGreaterThanOrEqualToIndex:index + 1];
}
- (NSUInteger)indexLessThanOrEqualToIndex:(NSUInteger)index {
    NSUInteger i = range_after(self, index);
    if (i < _rangeCount && _ranges[i].location <= index)
        return index;
    return i ? NSMaxRange(_ranges[i - 1]) - 1 : NSNotFound;
}
- (NSUInteger)indexLessThanIndex:(NSUInteger)index { return index ? [self indexLessThanOrEqualToIndex:index - 1] : NSNotFound; }

- (BOOL)containsIndex:(NSUInteger)index { return [self containsIndexesInRange:NSMakeRange(index, 1)]; }
- (BOOL)containsIndexesInRange:(NSRange)range {
    NSUInteger i = range_after(self, range.location);
    return range.length && i < _rangeCount && _ranges[i].location <= range.location
        && NSMaxRange(_ranges[i]) - range.location >= range.length;
}
- (BOOL)containsIndexes:(NSIndexSet *)other {
    for (NSUInteger i = 0; other && i < other->_rangeCount; i++)
        if (![self containsIndexesInRange:other->_ranges[i]])
            return NO;
    return YES;
}
- (BOOL)intersectsIndexesInRange:(NSRange)range {
    NSUInteger i = range_after(self, range.location);
    return range.length && i < _rangeCount && (_ranges[i].location <= range.location || _ranges[i].location - range.location < range.length);
}
- (NSUInteger)countOfIndexesInRange:(NSRange)range {
    NSUInteger count = 0;
    for (NSUInteger i = range_after(self, range.location); i < _rangeCount; i++) {
        NSRange both = NSIntersectionRange(_ranges[i], range);
        if (!both.length)
            break;
        count += both.length;
    }
    return count;
}

- (NSUInteger)getIndexes:(NSUInteger *)buffer maxCount:(NSUInteger)room inIndexRange:(NSRangePointer)within {
    NSRange range = within ? *within : NSMakeRange(0, NSNotFound);
    NSUInteger count = 0, end = NSMaxRange(range);
    NSUInteger index = range.length ? [self indexGreaterThanOrEqualToIndex:range.location] : NSNotFound;
    while (count < room && index != NSNotFound && index < end) {
        buffer[count++] = index;
        index = [self indexGreaterThanIndex:index];
    }
    if (within) {
        NSUInteger next = count == room && count ? buffer[count - 1] + 1 : end;
        *within = NSMakeRange(next, end - next);
    }
    return count;
}

- (BOOL)isEqualToIndexSet:(NSIndexSet *)other {
    return self == other || (other && other->_rangeCount == _rangeCount
        && (!_rangeCount || !memcmp(_ranges, other->_ranges, _rangeCount * sizeof *_ranges)));
}
- (BOOL)isEqual:(id)object { return self == object || ([object isKindOfClass:[NSIndexSet class]] && [self isEqualToIndexSet:object]); }
- (NSUInteger)hash { return [self firstIndex] == NSNotFound ? 0 : [self firstIndex] + [self lastIndex] + [self count]; }

- (NSString *)description {
    NSMutableString *text = [NSMutableString stringWithFormat:@"<%s: %p>", object_getClassName(self), (void *)self];
    if (!_rangeCount) {
        [text appendString:@"(no indexes)"];
        return text;
    }
    [text appendFormat:@"[number of indexes: %lu (in %lu ranges), indexes: (", [self count], _rangeCount];
    for (NSUInteger i = 0; i < _rangeCount; i++) {
        [text appendFormat:i ? @" %lu" : @"%lu", _ranges[i].location];
        if (_ranges[i].length > 1)
            [text appendFormat:@"-%lu", NSMaxRange(_ranges[i]) - 1];
    }
    [text appendString:@")]"];
    return text;
}

/* ---- Blocks. The set may change meanwhile: each step looks again. */

- (void)enumerateRangesInRange:(NSRange)range options:(NSEnumerationOptions)options usingBlock:(void (^)(NSRange, BOOL *))block {
    BOOL stop = NO, reverse = (options & NSEnumerationReverse) != 0;
    NSIndexSet *set = [[self copy] autorelease];
    for (NSUInteger step = 0; step < set->_rangeCount && !stop; step++) {
        NSRange both = NSIntersectionRange(set->_ranges[reverse ? set->_rangeCount - 1 - step : step], range);
        if (both.length)
            block(both, &stop);
    }
}
- (void)enumerateRangesWithOptions:(NSEnumerationOptions)options usingBlock:(void (^)(NSRange, BOOL *))block {
    [self enumerateRangesInRange:NSMakeRange(0, NSNotFound) options:options usingBlock:block];
}
- (void)enumerateRangesUsingBlock:(void (^)(NSRange, BOOL *))block { [self enumerateRangesWithOptions:0 usingBlock:block]; }

- (void)enumerateIndexesInRange:(NSRange)range options:(NSEnumerationOptions)options usingBlock:(void (^)(NSUInteger, BOOL *))block {
    if (!block)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: block is nil", object_getClassName(self), sel_getName(_cmd));
    [self enumerateRangesInRange:range options:options usingBlock:^(NSRange part, BOOL *stop) {
        for (NSUInteger i = 0; i < part.length && !*stop; i++)
            block(options & NSEnumerationReverse ? NSMaxRange(part) - 1 - i : part.location + i, stop);
    }];
}
- (void)enumerateIndexesWithOptions:(NSEnumerationOptions)options usingBlock:(void (^)(NSUInteger, BOOL *))block {
    [self enumerateIndexesInRange:NSMakeRange(0, NSNotFound) options:options usingBlock:block];
}
- (void)enumerateIndexesUsingBlock:(void (^)(NSUInteger, BOOL *))block { [self enumerateIndexesWithOptions:0 usingBlock:block]; }

- (NSUInteger)indexInRange:(NSRange)range options:(NSEnumerationOptions)options passingTest:(BOOL (^)(NSUInteger, BOOL *))test {
    __block NSUInteger found = NSNotFound;
    [self enumerateIndexesInRange:range options:options usingBlock:^(NSUInteger index, BOOL *stop) {
        if (test(index, stop)) {
            found = index;
            *stop = YES;
        }
    }];
    return found;
}
- (NSUInteger)indexWithOptions:(NSEnumerationOptions)options passingTest:(BOOL (^)(NSUInteger, BOOL *))test {
    return [self indexInRange:NSMakeRange(0, NSNotFound) options:options passingTest:test];
}
- (NSUInteger)indexPassingTest:(BOOL (^)(NSUInteger, BOOL *))test { return [self indexWithOptions:0 passingTest:test]; }
- (NSIndexSet *)indexesInRange:(NSRange)range options:(NSEnumerationOptions)options passingTest:(BOOL (^)(NSUInteger, BOOL *))test {
    NSMutableIndexSet *result = [NSMutableIndexSet indexSet];
    [self enumerateIndexesInRange:range options:options usingBlock:^(NSUInteger index, BOOL *stop) {
        if (test(index, stop))
            [result addIndex:index];
    }];
    return result;
}
- (NSIndexSet *)indexesWithOptions:(NSEnumerationOptions)options passingTest:(BOOL (^)(NSUInteger, BOOL *))test {
    return [self indexesInRange:NSMakeRange(0, NSNotFound) options:options passingTest:test];
}
- (NSIndexSet *)indexesPassingTest:(BOOL (^)(NSUInteger, BOOL *))test { return [self indexesWithOptions:0 passingTest:test]; }

@end

@implementation NSMutableIndexSet

/* The ranges from first on, removed in number, become these. */
static void change(NSMutableIndexSet *self, NSUInteger first, NSUInteger removed, const NSRange *ranges, NSUInteger count) {
    NSUInteger total = self->_rangeCount - removed + count;
    if (total > self->_rangeCapacity) {
        NSUInteger capacity = MAX(total, self->_rangeCapacity * 2);
        NSRange *moved = realloc(self->_ranges, capacity * sizeof *moved);
        if (!moved)
            TqFail("no memory for an index set");
        self->_ranges = moved;
        self->_rangeCapacity = capacity;
    }
    NSUInteger after = self->_rangeCount - first - removed;
    if (after)
        memmove(self->_ranges + first + count, self->_ranges + first + removed, after * sizeof *ranges);
    if (count)
        memcpy(self->_ranges + first, ranges, count * sizeof *ranges);
    self->_rangeCount = total;
}

- (void)addIndexesInRange:(NSRange)range {
    if (!range.length)
        return;
    check(self, _cmd, range);
    /* What touches it joins it. */
    NSUInteger first = range_after(self, range.location ? range.location - 1 : 0), last = first;
    while (last < _rangeCount && _ranges[last].location <= NSMaxRange(range))
        range = NSUnionRange(range, _ranges[last++]);
    change(self, first, last - first, &range, 1);
}
- (void)removeIndexesInRange:(NSRange)range {
    if (!range.length)
        return;
    check(self, _cmd, range);
    NSUInteger first = range_after(self, range.location), last = first, end = NSMaxRange(range), count = 0;
    NSRange left[2];
    for (; last < _rangeCount && _ranges[last].location < end; last++) {
        NSRange old = _ranges[last];
        if (old.location < range.location)
            left[count++] = NSMakeRange(old.location, range.location - old.location);
        if (NSMaxRange(old) > end)
            left[count++] = NSMakeRange(end, NSMaxRange(old) - end);
    }
    change(self, first, last - first, left, count);
}
- (void)addIndex:(NSUInteger)index { [self addIndexesInRange:NSMakeRange(index, 1)]; }
- (void)removeIndex:(NSUInteger)index { [self removeIndexesInRange:NSMakeRange(index, 1)]; }
- (void)removeAllIndexes { _rangeCount = 0; }
- (void)addIndexes:(NSIndexSet *)other {
    if (other == self)
        return;
    [other enumerateRangesUsingBlock:^(NSRange range, BOOL *stop) {
        (void)stop;
        [self addIndexesInRange:range];
    }];
}
- (void)removeIndexes:(NSIndexSet *)other {
    [other enumerateRangesUsingBlock:^(NSRange range, BOOL *stop) {
        (void)stop;
        [self removeIndexesInRange:range];
    }];
}

/* Up it leaves a gap; down it takes away the indexes that it moves over. */
- (void)shiftIndexesStartingAtIndex:(NSUInteger)index by:(NSInteger)delta {
    if (!delta)
        return;
    NSUInteger distance = delta < 0 ? -(NSUInteger)delta : (NSUInteger)delta;
    if (delta < 0) {
        NSUInteger start = index > distance ? index - distance : 0;
        [self removeIndexesInRange:NSMakeRange(start, index - start)];
    }
    NSMutableIndexSet *moved = [NSMutableIndexSet indexSet];
    [self enumerateRangesInRange:NSMakeRange(index, NSNotFound - index) options:0 usingBlock:^(NSRange range, BOOL *stop) {
        (void)stop;
        range.location = delta < 0 ? range.location - distance : range.location + distance;
        [moved addIndexesInRange:range];
    }];
    [self removeIndexesInRange:NSMakeRange(index, NSNotFound - index)];
    [self addIndexes:moved];
}

@end
