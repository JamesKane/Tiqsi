/* SPDX-License-Identifier: BSD-2-Clause */
#import <Foundation/NSIndexPath.h>
#import <Foundation/NSString.h>

#include <stdlib.h>
#include <string.h>

#include "TqInternal.h"

@implementation NSIndexPath

- (instancetype)init { return [self initWithIndexes:NULL length:0]; }
- (instancetype)initWithIndex:(NSUInteger)index { return [self initWithIndexes:&index length:1]; }
- (instancetype)initWithIndexes:(const NSUInteger [])indexes length:(NSUInteger)length {
    self = [super init];
    if (self && length) {
        _indexes = malloc(length * sizeof *_indexes);
        if (!_indexes)
            TqFail("no memory for an index path");
        memcpy(_indexes, indexes, length * sizeof *_indexes);
        _length = length;
    }
    return self;
}
- (void)dealloc {
    free(_indexes);
    [super dealloc];
}
+ (instancetype)indexPathWithIndex:(NSUInteger)index { return [[[self alloc] initWithIndex:index] autorelease]; }
+ (instancetype)indexPathWithIndexes:(const NSUInteger [])indexes length:(NSUInteger)length {
    return [[[self alloc] initWithIndexes:indexes length:length] autorelease];
}
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}

- (NSUInteger)length { return _length; }
- (NSUInteger)indexAtPosition:(NSUInteger)position { return position < _length ? _indexes[position] : NSNotFound; }
- (void)getIndexes:(NSUInteger *)indexes range:(NSRange)range {
    if (range.location > _length || range.length > _length - range.location)
        TqRaise(TqRangeException, "*** -[%s %s]: range {%lu, %lu} beyond bounds (%lu)", object_getClassName(self), sel_getName(_cmd),
                range.location, range.length, _length);
    if (range.length)
        memcpy(indexes, _indexes + range.location, range.length * sizeof *indexes);
}
- (void)getIndexes:(NSUInteger *)indexes { [self getIndexes:indexes range:NSMakeRange(0, _length)]; }

- (NSIndexPath *)indexPathByAddingIndex:(NSUInteger)index {
    NSUInteger *indexes = malloc((_length + 1) * sizeof *indexes);
    if (!indexes)
        TqFail("no memory for an index path");
    [self getIndexes:indexes];
    indexes[_length] = index;
    NSIndexPath *result = [NSIndexPath indexPathWithIndexes:indexes length:_length + 1];
    free(indexes);
    return result;
}
- (NSIndexPath *)indexPathByRemovingLastIndex { return [NSIndexPath indexPathWithIndexes:_indexes length:_length ? _length - 1 : 0]; }

- (NSComparisonResult)compare:(NSIndexPath *)other {
    if (!other)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: nil argument", object_getClassName(self), sel_getName(_cmd));
    for (NSUInteger i = 0; i < _length && i < other->_length; i++)
        if (_indexes[i] != other->_indexes[i])
            return _indexes[i] < other->_indexes[i] ? NSOrderedAscending : NSOrderedDescending;
    return _length < other->_length ? NSOrderedAscending : _length > other->_length ? NSOrderedDescending : NSOrderedSame;
}
- (BOOL)isEqual:(id)object {
    return self == object || ([object isKindOfClass:[NSIndexPath class]] && [self compare:object] == NSOrderedSame);
}
- (NSUInteger)hash {
    NSUInteger hash = _length;
    for (NSUInteger i = 0; i < _length; i++)
        hash = hash * 31 + _indexes[i];
    return hash;
}

- (NSString *)description {
    NSMutableString *text = [NSMutableString stringWithFormat:@"<%s: %p> {length = %lu, path = ", object_getClassName(self),
                                                              (void *)self, _length];
    for (NSUInteger i = 0; i < _length; i++)
        [text appendFormat:i ? @" - %lu" : @"%lu", _indexes[i]];
    [text appendString:@"}"];
    return text;
}

@end
