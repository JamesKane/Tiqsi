/* SPDX-License-Identifier: BSD-2-Clause */
/* Going through a collection (docs/lld/hash-tables.md §5). */
#import <Foundation/NSEnumerator.h>

#include "TqCollections.h"

/* Over anything with count and objectAtIndex:. */
TQ_SHARED NSEnumerator *TqEnumeratorOfList(id list, bool backwards);
/* Over the table inside a collection, its keys or its values. */
TQ_SHARED NSEnumerator *TqEnumeratorOfTable(id collection, const TqTable *table, bool values);
/* Over a dictionary's values by its key enumerator. */
NSEnumerator *TqEnumeratorOfValues(id dictionary);

/* What countByEnumeratingWithState:objects:count: does. */
NSUInteger TqEnumerateValues(NSFastEnumerationState *state, const void *const *values, CFIndex count, const unsigned long *changes);
TQ_SHARED NSUInteger TqEnumerateTable(NSFastEnumerationState *state, id __unsafe_unretained *buffer, NSUInteger room, const TqTable *table);
TQ_SHARED NSUInteger TqEnumerateList(NSFastEnumerationState *state, id __unsafe_unretained *buffer, NSUInteger room, id list);
NSUInteger TqEnumerateBy(NSFastEnumerationState *state, id __unsafe_unretained *buffer, NSUInteger room, NSEnumerator *enumerator);
