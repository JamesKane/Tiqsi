/* SPDX-License-Identifier: BSD-2-Clause */
/* The order of objects by their keys (docs/designs/dynamic.md §5). */
#import <Foundation/Foundation.h>
#include <objc/message.h>

#include "TqArchive.h"
#include "TqRuntime.h"

@implementation NSSortDescriptor

+ (instancetype)sortDescriptorWithKey:(NSString *)key ascending:(BOOL)ascending { return [[[self alloc] initWithKey:key ascending:ascending] autorelease]; }
+ (instancetype)sortDescriptorWithKey:(NSString *)key ascending:(BOOL)ascending selector:(SEL)selector {
    return [[[self alloc] initWithKey:key ascending:ascending selector:selector] autorelease];
}
+ (instancetype)sortDescriptorWithKey:(NSString *)key ascending:(BOOL)ascending comparator:(NSComparator)comparator {
    return [[[self alloc] initWithKey:key ascending:ascending comparator:comparator] autorelease];
}

- (instancetype)initWithKey:(NSString *)key ascending:(BOOL)ascending { return [self initWithKey:key ascending:ascending selector:@selector(compare:)]; }
- (instancetype)initWithKey:(NSString *)key ascending:(BOOL)ascending selector:(SEL)selector {
    if ((self = [super init]))
        _tq_key = [key copy], _tq_ascending = ascending, _tq_selector = selector;
    return self;
}
- (instancetype)initWithKey:(NSString *)key ascending:(BOOL)ascending comparator:(NSComparator)comparator {
    if ((self = [super init]))
        _tq_key = [key copy], _tq_ascending = ascending, _tq_comparator = [comparator copy];
    return self;
}
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    if (_tq_comparator)
        TqRaise(TqInvalidArgument, "a sort descriptor with a block cannot be encoded");
    [coder encodeObject:_tq_key forKey:@"NSKey"];
    [coder encodeBool:_tq_ascending forKey:@"NSAscending"];
    [coder encodeObject:_tq_selector ? NSStringFromSelector(_tq_selector) : nil forKey:@"NSSelector"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSString *key = TqDecode(coder, [NSString class], @"NSKey"), *selector = TqDecode(coder, [NSString class], @"NSSelector");
    self = [self initWithKey:key ascending:[coder decodeBoolForKey:@"NSAscending"] selector:selector ? NSSelectorFromString(selector) : @selector(compare:)];
    if (self)
        _tq_locked = [coder requiresSecureCoding];
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}
- (void)dealloc {
    [_tq_key release];
    [_tq_comparator release];
    [super dealloc];
}

- (NSString *)key { return _tq_key; }
- (BOOL)ascending { return _tq_ascending; }
- (SEL)selector { return _tq_selector; }
- (NSComparator)comparator { return _tq_comparator; }
- (void)allowEvaluation { _tq_locked = NO; }

- (id)reversedSortDescriptor {
    if (_tq_comparator)
        return [[[[self class] alloc] initWithKey:_tq_key ascending:!_tq_ascending comparator:_tq_comparator] autorelease];
    return [[[[self class] alloc] initWithKey:_tq_key ascending:!_tq_ascending selector:_tq_selector] autorelease];
}

- (NSComparisonResult)compareObject:(id)a toObject:(id)b {
    if (_tq_locked)
        TqRaise((CFStringRef)NSInternalInconsistencyException, "the sort descriptor is from a secure archive, and -allowEvaluation was not sent to it");
    if ([_tq_key length])
        a = [a valueForKeyPath:_tq_key], b = [b valueForKeyPath:_tq_key];
    NSComparisonResult order;
    if (!a || !b)
        order = a ? NSOrderedDescending : b ? NSOrderedAscending : NSOrderedSame;
    else if (_tq_comparator)
        order = ((NSComparator)_tq_comparator)(a, b);
    else
        order = TQ_SEND(NSComparisonResult, id)(a, _tq_selector, b);
    if (_tq_ascending)
        return order;
    return order < 0 ? NSOrderedDescending : order > 0 ? NSOrderedAscending : NSOrderedSame;
}

- (BOOL)isEqual:(id)other {
    if (self == other)
        return YES;
    if (![other isKindOfClass:[NSSortDescriptor class]])
        return NO;
    NSSortDescriptor *that = other;
    return _tq_ascending == that->_tq_ascending && _tq_comparator == that->_tq_comparator && sel_isEqual(_tq_selector, that->_tq_selector) &&
           (_tq_key == that->_tq_key || [_tq_key isEqualToString:that->_tq_key]);
}
- (NSUInteger)hash { return [_tq_key hash] ^ (NSUInteger)_tq_ascending; }

- (NSString *)description {
    NSString *how = _tq_comparator ? [NSString stringWithFormat:@"BLOCK(%p)", (void *)_tq_comparator] : _tq_selector ? NSStringFromSelector(_tq_selector) : nil;
    return [NSString stringWithFormat:@"(%@, %@, NO, %@)", _tq_key ? _tq_key : @"", _tq_ascending ? @"ascending" : @"descending", how];
}

@end

static NSComparator by(NSArray *descriptors) {
    return [[^NSComparisonResult(id a, id b) {
        for (NSSortDescriptor *each in descriptors) {
            NSComparisonResult order = [each compareObject:a toObject:b];
            if (order != NSOrderedSame)
                return order;
        }
        return NSOrderedSame;
    } copy] autorelease];
}

@implementation NSArray (NSSortDescriptorSorting)
- (NSArray *)sortedArrayUsingDescriptors:(NSArray *)descriptors { return [self sortedArrayWithOptions:NSSortStable usingComparator:by(descriptors)]; }
@end
@implementation NSMutableArray (NSSortDescriptorSorting)
- (void)sortUsingDescriptors:(NSArray *)descriptors { [self sortWithOptions:NSSortStable usingComparator:by(descriptors)]; }
@end
@implementation NSSet (NSSortDescriptorSorting)
- (NSArray *)sortedArrayUsingDescriptors:(NSArray *)descriptors { return [[self allObjects] sortedArrayUsingDescriptors:descriptors]; }
@end
@implementation NSOrderedSet (NSKeyValueSorting)
- (NSArray *)sortedArrayUsingDescriptors:(NSArray *)descriptors { return [self sortedArrayWithOptions:NSSortStable usingComparator:by(descriptors)]; }
@end
@implementation NSMutableOrderedSet (NSKeyValueSorting)
- (void)sortUsingDescriptors:(NSArray *)descriptors { [self sortWithOptions:NSSortStable usingComparator:by(descriptors)]; }
@end
