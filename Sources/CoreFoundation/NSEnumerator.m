/* SPDX-License-Identifier: BSD-2-Clause */
#import <Foundation/NSArray.h>
#import <Foundation/NSDictionary.h>

#include "TqEnumerators.h"
#include "TqRuntime.h"

static unsigned long never; /* what is watched where nothing can be seen to change */

@implementation NSEnumerator
- (id)nextObject {
    TqRaise(TqInvalidArgument, "*** -nextObject only defined for abstract class.  Define -[%s nextObject]!", object_getClassName(self));
}
- (NSArray *)allObjects {
    NSMutableArray *result = [NSMutableArray array];
    for (id object; (object = [self nextObject]);)
        [result addObject:object];
    return [[result copy] autorelease];
}
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state objects:(id __unsafe_unretained [])buffer count:(NSUInteger)room {
    return TqEnumerateBy(state, buffer, room, self);
}
@end

@interface TqListEnumerator : NSEnumerator {
    id _list;
    NSUInteger _next; /* backwards: one more than the place */
    bool _backwards;
}
@end
@implementation TqListEnumerator
- (id)initWithList:(id)list backwards:(bool)backwards {
    self = [super init];
    _list = [list retain];
    _backwards = backwards;
    _next = backwards ? [list count] : 0;
    return self;
}
- (id)nextObject {
    if (!_list)
        return nil;
    NSUInteger count = [_list count];
    if (_backwards && _next > count)
        _next = count;
    if (_backwards ? _next > 0 : _next < count)
        return [_list objectAtIndex:_backwards ? --_next : _next++];
    [_list release];
    _list = nil;
    return nil;
}
- (void)dealloc {
    [_list release];
    [super dealloc];
}
@end

@interface TqTableEnumerator : NSEnumerator {
    id _collection;
    const TqTable *_table;
    CFIndex _place;
    bool _values;
}
@end
@implementation TqTableEnumerator
- (id)initWithCollection:(id)collection table:(const TqTable *)table values:(bool)values {
    self = [super init];
    _collection = [collection retain];
    _table = table;
    _place = -1;
    _values = values;
    return self;
}
- (id)nextObject {
    if (!_collection)
        return nil;
    if (TqTableNext(_table, &_place))
        return (id)(_values ? TqTableValue(_table, _place) : TqTableKey(_table, _place));
    [_collection release];
    _collection = nil;
    return nil;
}
- (void)dealloc {
    [_collection release];
    [super dealloc];
}
@end

@interface TqValueEnumerator : NSEnumerator {
    NSDictionary *_dictionary;
    NSEnumerator *_keys;
}
@end
@implementation TqValueEnumerator
- (id)initWithDictionary:(NSDictionary *)dictionary {
    self = [super init];
    _dictionary = [dictionary retain];
    _keys = [[dictionary keyEnumerator] retain];
    return self;
}
- (id)nextObject {
    id key = [_keys nextObject];
    return key ? [_dictionary objectForKey:key] : nil;
}
- (void)dealloc {
    [_keys release];
    [_dictionary release];
    [super dealloc];
}
@end

NSEnumerator *TqEnumeratorOfList(id list, bool backwards) {
    return [[[TqListEnumerator alloc] initWithList:list backwards:backwards] autorelease];
}
NSEnumerator *TqEnumeratorOfTable(id collection, const TqTable *table, bool values) {
    return [[[TqTableEnumerator alloc] initWithCollection:collection table:table values:values] autorelease];
}
NSEnumerator *TqEnumeratorOfValues(id dictionary) {
    return [[[TqValueEnumerator alloc] initWithDictionary:dictionary] autorelease];
}

/* ---- Fast enumeration */

NSUInteger TqEnumerateValues(NSFastEnumerationState *state, const void *const *values, CFIndex count, const unsigned long *changes) {
    if (state->state)
        return 0;
    state->state = 1;
    state->mutationsPtr = changes ? (unsigned long *)(uintptr_t)changes : &never;
    state->itemsPtr = (id __unsafe_unretained *)(uintptr_t)values;
    return (NSUInteger)count;
}

NSUInteger TqEnumerateTable(NSFastEnumerationState *state, id __unsafe_unretained *buffer, NSUInteger room, const TqTable *table) {
    if (table->used == table->count && table->key->memory != TqMemoryWeak
        && !(table->kind == TqTableOfValues && table->value->memory == TqMemoryWeak))
        return TqEnumerateValues(state, table->keys, table->count, &table->changes);
    /* extra[0] is the place after the last one given. */
    if (!state->state) {
        state->state = 1;
        state->mutationsPtr = (unsigned long *)(uintptr_t)&table->changes;
    }
    CFIndex place = (CFIndex)state->extra[0] - 1;
    NSUInteger count = 0;
    while (count < room && TqTableNext(table, &place)) {
        id key = (id)TqTableKey(table, place);
        if (key || table->key->equality == TqEqualPointers)
            buffer[count++] = key;
    }
    state->extra[0] = (unsigned long)place + 1;
    state->itemsPtr = buffer;
    return count;
}

NSUInteger TqEnumerateList(NSFastEnumerationState *state, id __unsafe_unretained *buffer, NSUInteger room, id list) {
    NSUInteger all = [list count], count = 0;
    state->mutationsPtr = &never;
    state->itemsPtr = buffer;
    while (count < room && state->state < all)
        buffer[count++] = [list objectAtIndex:state->state++];
    return count;
}

NSUInteger TqEnumerateBy(NSFastEnumerationState *state, id __unsafe_unretained *buffer, NSUInteger room, NSEnumerator *enumerator) {
    NSUInteger count = 0;
    state->state = 1;
    state->mutationsPtr = &never;
    state->itemsPtr = buffer;
    while (count < room && (buffer[count] = [enumerator nextObject]))
        count++;
    return count;
}
