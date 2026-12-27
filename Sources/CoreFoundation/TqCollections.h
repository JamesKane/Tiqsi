/* SPDX-License-Identifier: BSD-2-Clause */
/* The storage under every collection (docs/lld/hash-tables.md). */
#ifndef TQ_COLLECTIONS_H
#define TQ_COLLECTIONS_H

#include <stdlib.h>
#include <string.h>

#include "TqInternal.h"

/* ---- How an element is held */

typedef enum { TqMemoryNone, TqMemoryStrong, TqMemoryCopied, TqMemoryWeak, TqMemoryCalled } TqMemory;
typedef enum { TqEqualPointers, TqEqualObjects, TqEqualCalled } TqEquality;

typedef struct {
    TqMemory memory;
    TqEquality equality;
    bool made; /* by TqHoldMake, for one collection */
    const void *(*retain)(CFAllocatorRef allocator, const void *value);
    void (*release)(CFAllocatorRef allocator, const void *value);
    CFStringRef (*describe)(const void *value);
    Boolean (*equal)(const void *a, const void *b);
    CFHashCode (*hash)(const void *value);
} TqHold;

TQ_SHARED extern const TqHold TqHoldObjects, TqHoldCopied, TqHoldNothing;

/* The hold of these callbacks: a static one if they are ours, or one that TqHoldEnd frees. */
const TqHold *TqHoldMake(const TqHold *callbacks);
const TqHold *TqHoldKeep(const TqHold *hold);
void TqHoldEnd(const TqHold *hold);
/* Whether its elements are objects to C functions too. */
static inline bool TqHoldsObjects(const TqHold *hold) {
    return hold->memory == TqMemoryStrong || hold->memory == TqMemoryCopied;
}

/* Not for weak references, which only a table has. What it answers is held. */
const void *TqHoldTake(const TqHold *hold, CFAllocatorRef allocator, const void *value);
void TqHoldLetGo(const TqHold *hold, CFAllocatorRef allocator, const void *value);
TQ_SHARED bool TqHoldEqual(const TqHold *hold, const void *a, const void *b);

/* ---- Lists */

typedef struct {
    const void **room;
    CFIndex first, count, capacity;
} TqList;

static inline const void **TqListValues(const TqList *list) { return list->room + list->first; }
/* Opens or closes a gap: afterwards the places of range are count places, with nothing in them. */
void TqListChange(TqList *list, CFRange range, CFIndex count);
void TqListEnd(TqList *list);

/* ---- Tables */

typedef enum { TqTableOfKeys, TqTableOfValues, TqTableOfCounts } TqTableKind;

typedef struct {
    TqTableKind kind;
    const TqHold *key, *value;
    CFAllocatorRef allocator; /* of the holds; the collection retains it */
    void *room;               /* one block, in which the four arrays are */
    const void **keys;
    const void **values;      /* or counts */
    uint32_t *hashes;         /* 0 is an entry that is gone */
    uint32_t *index;          /* place + 1; NULL up to 8 entries */
    int index_bits;
    CFIndex used, count, capacity;
    unsigned long changes;
} TqTable;

/* The table takes over the holds. */
TQ_SHARED void TqTableBegin(TqTable *table, TqTableKind kind, const TqHold *key, const TqHold *value, CFAllocatorRef allocator,
                  CFIndex expected);
TQ_SHARED void TqTableEnd(TqTable *table);

/* The place of a key, or -1. */
TQ_SHARED CFIndex TqTableFind(const TqTable *table, const void *key);
typedef enum { TqPutAlways, TqPutIfAbsent, TqPutIfPresent } TqPut;
/* Whether the key was there before. */
TQ_SHARED bool TqTablePut(TqTable *table, const void *key, const void *value, TqPut put);
TQ_SHARED bool TqTableRemove(TqTable *table, const void *key);
TQ_SHARED void TqTableRemoveAll(TqTable *table);
/* One more or one less of a key in a table of counts. */
void TqTableCountUp(TqTable *table, const void *key);
/* Of a key that is there. */
void TqTableCountMore(TqTable *table, const void *key, CFIndex more);
void TqTableCountDown(TqTable *table, const void *key);

/* for (CFIndex i = -1; TqTableNext(table, &i);) goes through the entries in their order. */
TQ_SHARED bool TqTableNext(const TqTable *table, CFIndex *place);
TQ_SHARED const void *TqTableKey(const TqTable *table, CFIndex place);
TQ_SHARED const void *TqTableValue(const TqTable *table, CFIndex place);
static inline CFIndex TqTableCount(const TqTable *table, CFIndex place) { return (CFIndex)(intptr_t)table->values[place]; }
/* Each of keys and values may be NULL. */
void TqTableGet(const TqTable *table, const void **keys, const void **values);

/* ---- Sorting, with equal elements in their order */

typedef CFComparisonResult (*TqComparison)(const void *a, const void *b, void *context);
/* Raises what the comparison raises, and then values are as they were. */
TQ_SHARED void TqSort(const void **values, CFIndex count, TqComparison compare, void *context);
CFComparisonResult TqCompareByBlock(const void *a, const void *b, void *block);

/* A block of memory for the time of a function: a small one is on the stack.
   TQ_ROOM(names, 10) declares const void **names. */
static inline void TqRoomEnd(void *pointer) {
    free(*(void **)pointer);
}
void *TqRoom(CFIndex count);
#define TQ_ROOM(NAME, COUNT)                                                                        \
    const void *NAME##_inside[32];                                                                  \
    __attribute__((cleanup(TqRoomEnd))) void *NAME##_outside = (COUNT) > 32 ? TqRoom(COUNT) : NULL; \
    const void **NAME = NAME##_outside ? NAME##_outside : NAME##_inside

/* ---- Collections in descriptions (docs/lld/hash-tables.md §8) */

#ifdef __OBJC__
@class NSString, NSMutableString;
/* The object as an element of a collection at this depth. */
TQ_SHARED NSString *TqDescribeElement(id object, id locale, NSUInteger depth);
NSString *TqDescribeQuoted(NSString *text); /* always in quotation marks */
TQ_SHARED void TqAppendDepth(NSMutableString *text, NSUInteger depth);
#endif

#endif
