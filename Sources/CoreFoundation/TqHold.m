/* SPDX-License-Identifier: BSD-2-Clause */
/* How a collection holds an element (docs/lld/hash-tables.md §1), lists (§2) and sorting (§7). */
#import <Foundation/NSObject.h>

#include "TqCollections.h"
#include "TqRuntime.h"

static CFStringRef describe(const void *object) { return CFCopyDescription(object); }

const TqHold TqHoldObjects = {.memory = TqMemoryStrong, .equality = TqEqualObjects, .describe = describe};
const TqHold TqHoldCopied = {.memory = TqMemoryCopied, .equality = TqEqualObjects, .describe = describe};
const TqHold TqHoldNothing = {.memory = TqMemoryNone, .equality = TqEqualPointers};

/* A type's own callbacks are CFRetain and the rest, whatever structure they are in. */
const void *TqRetainCallBack(CFAllocatorRef allocator, const void *value);
void TqReleaseCallBack(CFAllocatorRef allocator, const void *value);
const void *TqCopyStringCallBack(CFAllocatorRef allocator, const void *value);

const TqHold *TqHoldMake(const TqHold *callbacks) {
    bool equality = callbacks->equal == CFEqual && callbacks->hash == CFHash;
    if (callbacks->release == TqReleaseCallBack && equality) {
        if (callbacks->retain == TqRetainCallBack)
            return &TqHoldObjects;
        if (callbacks->retain == TqCopyStringCallBack)
            return &TqHoldCopied;
    }
    if (!callbacks->retain && !callbacks->release && !callbacks->equal && !callbacks->hash && !callbacks->describe)
        return &TqHoldNothing;
    TqHold *hold = malloc(sizeof *hold);
    if (!hold)
        TqFail("no memory for the callbacks of a collection");
    *hold = *callbacks;
    hold->made = true;
    hold->memory = TqMemoryCalled;
    hold->equality = TqEqualCalled;
    return hold;
}

const TqHold *TqHoldKeep(const TqHold *hold) {
    if (!hold->made)
        return hold;
    TqHold *copy = malloc(sizeof *copy);
    if (!copy)
        TqFail("no memory for the callbacks of a collection");
    *copy = *hold;
    return copy;
}

void TqHoldEnd(const TqHold *hold) {
    if (hold && hold->made)
        free((void *)(uintptr_t)hold);
}

const void *TqHoldTake(const TqHold *hold, CFAllocatorRef allocator, const void *value) {
    switch (hold->memory) {
    case TqMemoryStrong: return objc_retain((id)value);
    case TqMemoryCopied: return [(id<NSCopying>)value copyWithZone:nil];
    case TqMemoryCalled: return hold->retain ? hold->retain(allocator, value) : value;
    default: return value;
    }
}

void TqHoldLetGo(const TqHold *hold, CFAllocatorRef allocator, const void *value) {
    switch (hold->memory) {
    case TqMemoryStrong:
    case TqMemoryCopied: objc_release((id)value); break;
    case TqMemoryCalled:
        if (hold->release)
            hold->release(allocator, value);
        break;
    default: break;
    }
}

bool TqHoldEqual(const TqHold *hold, const void *a, const void *b) {
    if (a == b)
        return true;
    switch (hold->equality) {
    case TqEqualObjects: return a && b && [(id)a isEqual:(id)b];
    case TqEqualCalled: return hold->equal && hold->equal(a, b);
    default: return false;
    }
}

/* ---- Lists */

void TqListEnd(TqList *list) {
    free(list->room);
    *list = (TqList){0};
}

static void move(TqList *list, const void **room, CFIndex first, CFRange range, CFIndex count) {
    const void **from = TqListValues(list);
    CFIndex after = range.location + range.length;
    if (range.location)
        memmove(room + first, from, (size_t)range.location * sizeof *room);
    if (list->count > after)
        memmove(room + first + range.location + count, from + after, (size_t)(list->count - after) * sizeof *room);
}

void TqListChange(TqList *list, CFRange range, CFIndex count) {
    CFIndex before = range.location, after = list->count - range.location - range.length;
    CFIndex total = before + count + after, more = count - range.length;
    if (total > list->capacity || (list->capacity > 32 && total < list->capacity / 4)) {
        CFIndex capacity = total > list->capacity ? list->capacity + list->capacity / 2 : total * 2;
        if (capacity < total)
            capacity = total;
        if (capacity < 8)
            capacity = 8;
        const void **room = (size_t)total < SIZE_MAX / 16 ? malloc((size_t)capacity * sizeof *room) : NULL;
        if (!room)
            TqFail("no memory for %ld elements", total);
        CFIndex spare = capacity - total, first = before < after ? spare : 0;
        if (before && after)
            first = spare / 2;
        if (list->room)
            move(list, room, first, range, count);
        free(list->room);
        *list = (TqList){room, first, total, capacity};
        return;
    }
    /* The shorter side moves, if there is room beyond it. */
    const void **values = TqListValues(list);
    CFIndex beyond = list->capacity - list->first - list->count;
    if (before < after ? list->first >= more : beyond < more && list->first >= more) {
        memmove(values - more, values, (size_t)before * sizeof *values);
        list->first -= more;
    } else if (beyond >= more) {
        memmove(values + before + count, values + before + range.length, (size_t)after * sizeof *values);
    } else { /* room enough, but some on each side */
        CFIndex first = (list->capacity - total) / 2;
        const void **room = list->room;
        /* The two parts move by different distances, so the one that would be written over goes first. */
        if (first < list->first) {
            memmove(room + first, values, (size_t)before * sizeof *values);
            memmove(room + first + before + count, values + before + range.length, (size_t)after * sizeof *values);
        } else {
            memmove(room + first + before + count, values + before + range.length, (size_t)after * sizeof *values);
            memmove(room + first, values, (size_t)before * sizeof *values);
        }
        list->first = first;
    }
    list->count = total;
}

/* ---- Sorting */

void *TqRoom(CFIndex count) {
    void *room = (size_t)count < SIZE_MAX / 16 ? malloc((size_t)count * sizeof(void *)) : NULL;
    if (!room)
        TqFail("no memory for %ld elements", count);
    return room;
}

static void merge_sort(const void **values, const void **room, CFIndex count, TqComparison compare, void *context) {
    if (count <= 8) {
        for (CFIndex i = 1; i < count; i++) {
            const void *value = values[i];
            CFIndex place = i;
            for (; place > 0 && compare(values[place - 1], value, context) > 0; place--)
                values[place] = values[place - 1];
            values[place] = value;
        }
        return;
    }
    CFIndex half = count / 2;
    merge_sort(values, room, half, compare, context);
    merge_sort(values + half, room, count - half, compare, context);
    if (compare(values[half - 1], values[half], context) <= 0)
        return;
    memcpy(room, values, (size_t)half * sizeof *room);
    CFIndex left = 0, right = half, to = 0;
    while (left < half && right < count)
        values[to++] = compare(room[left], values[right], context) <= 0 ? room[left++] : values[right++];
    memcpy(values + to, room + left, (size_t)(half - left) * sizeof *room);
}

void TqSort(const void **values, CFIndex count, TqComparison compare, void *context) {
    if (count < 2)
        return;
    TQ_ROOM(sorted, count * 2);
    memcpy(sorted, values, (size_t)count * sizeof *values);
    merge_sort(sorted, sorted + count, count, compare, context);
    memcpy(values, sorted, (size_t)count * sizeof *values);
}

CFComparisonResult TqCompareByBlock(const void *a, const void *b, void *block) {
    return ((NSComparator)block)((id)a, (id)b);
}
