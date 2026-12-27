/* SPDX-License-Identifier: BSD-2-Clause */
/* The one hash table (docs/lld/hash-tables.md §3, §4). */
#import <Foundation/NSObject.h>

#include "TqCollections.h"
#include "TqRuntime.h"

enum { WithoutIndex = 8 };


/* The upper half is mixed from all the bits, and its high bits are the place in the index. */
static uint32_t hash_of(const TqHold *hold, const void *key) {
    CFHashCode hash = hold->equality == TqEqualObjects ? [(id)key hash]
        : hold->equality == TqEqualCalled && hold->hash ? hold->hash(key) : (CFHashCode)key;
    uint32_t mixed = (uint32_t)((hash * 0x9E3779B97F4A7C15u) >> 32);
    return mixed ? mixed : 1;
}

/* ---- The places of keys and values, where a weak reference is one of the runtime's */

static const void *load(const TqHold *hold, const void **place) {
    return hold->memory == TqMemoryWeak ? objc_loadWeak((id *)place) : *place;
}

static void store(const TqHold *hold, const void **place, const void *value) {
    if (hold->memory == TqMemoryWeak)
        objc_initWeak((id *)place, (id)value);
    else
        *place = value;
}

static void move(const TqHold *hold, const void **to, const void **from) {
    if (hold->memory == TqMemoryWeak)
        objc_moveWeak((id *)to, (id *)from);
    else
        *to = *from;
}

/* What is to be let go when the table is whole, or NULL and true if there is nothing. */
static const void *take_out(const TqHold *hold, const void **place) {
    if (hold->memory != TqMemoryWeak)
        return *place;
    objc_destroyWeak((id *)place);
    return NULL;
}

/* An entry with an object that is gone. */
static bool is_dead(const TqTable *table, CFIndex place) {
    if (table->key->memory == TqMemoryWeak && !load(table->key, &table->keys[place]))
        return true;
    return table->kind == TqTableOfValues && table->value->memory == TqMemoryWeak && !load(table->value, &table->values[place]);
}

static bool is_weak(const TqTable *table) {
    return table->key->memory == TqMemoryWeak || (table->kind == TqTableOfValues && table->value->memory == TqMemoryWeak);
}

/* ---- The index */

static uint32_t home_of(const TqTable *table, uint32_t hash) {
    return hash >> (32 - table->index_bits);
}

static void index_entry(TqTable *table, CFIndex place) {
    uint32_t mask = (1u << table->index_bits) - 1, at = home_of(table, table->hashes[place]);
    while (table->index[at])
        at = (at + 1) & mask;
    table->index[at] = (uint32_t)place + 1;
}

/* The later entries of the run move back into the gap. */
static void unindex_entry(TqTable *table, CFIndex place) {
    uint32_t mask = (1u << table->index_bits) - 1, at = home_of(table, table->hashes[place]);
    while (table->index[at] != (uint32_t)place + 1)
        at = (at + 1) & mask;
    for (uint32_t next = (at + 1) & mask; table->index[next]; next = (next + 1) & mask) {
        uint32_t home = home_of(table, table->hashes[table->index[next] - 1]);
        if (((next - home) & mask) >= ((next - at) & mask)) {
            table->index[at] = table->index[next];
            at = next;
        }
    }
    table->index[at] = 0;
}

/* ---- Making room */

/* Moves the entries that live into new arrays of this capacity. */
static void rebuild(TqTable *table, CFIndex capacity) {
    TqTable old = *table;
    int bits = 0;
    if (capacity > WithoutIndex) {
        bits = 4;
        while ((3l << bits) / 4 < capacity)
            bits++;
        if (bits > 31)
            TqFail("a table of %ld entries", capacity);
        if (old.count) /* not for one that is made in its full size */
            capacity = (3l << bits) / 4;
    }
    size_t columns = table->kind == TqTableOfKeys ? 1 : 2, index_size = bits ? sizeof(uint32_t) << bits : 0;
    size_t entries = (size_t)capacity;
    char *room = calloc(1, entries * (columns * sizeof(void *) + sizeof(uint32_t)) + index_size + 1);
    if (!room)
        TqFail("no memory for a table of %ld entries", capacity);
    table->room = room;
    table->keys = (const void **)(void *)room;
    table->values = columns == 2 ? table->keys + entries : NULL;
    table->hashes = (uint32_t *)(void *)(table->keys + columns * entries);
    table->index = bits ? table->hashes + entries : NULL;
    table->index_bits = bits;
    table->capacity = capacity;
    table->used = 0;
    for (CFIndex i = 0; i < old.used; i++) {
        if (!old.hashes[i])
            continue;
        CFIndex place = table->used++;
        table->hashes[place] = old.hashes[i];
        move(table->key, &table->keys[place], &old.keys[i]);
        if (table->kind == TqTableOfValues)
            move(table->value, &table->values[place], &old.values[i]);
        else if (table->kind == TqTableOfCounts)
            table->values[place] = old.values[i];
        if (bits)
            index_entry(table, place);
    }
    free(old.room);
}

static void remove_at(TqTable *table, CFIndex place) {
    bool has_value = table->kind == TqTableOfValues;
    if (table->index)
        unindex_entry(table, place);
    table->hashes[place] = 0;
    const void *key = take_out(table->key, &table->keys[place]);
    const void *value = has_value ? take_out(table->value, &table->values[place]) : NULL;
    table->keys[place] = NULL;
    if (table->values)
        table->values[place] = NULL;
    table->count--;
    table->changes++;
    while (table->used > 0 && !table->hashes[table->used - 1])
        table->used--;
    if (has_value)
        TqHoldLetGo(table->value, table->allocator, value);
    TqHoldLetGo(table->key, table->allocator, key);
}

static void make_room(TqTable *table) {
    if (is_weak(table))
        for (CFIndex i = 0; i < table->used; i++)
            if (table->hashes[i] && is_dead(table, i))
                remove_at(table, i);
    if (table->used < table->capacity)
        return;
    CFIndex count = table->count;
    rebuild(table, count < 4 ? WithoutIndex / 2 : count + count / 2 + 1);
}

/* ---- The functions */

void TqTableBegin(TqTable *table, TqTableKind kind, const TqHold *key, const TqHold *value, CFAllocatorRef allocator,
                  CFIndex expected) {
    *table = (TqTable){.kind = kind, .key = key, .value = value, .allocator = allocator};
    if (expected > 0)
        rebuild(table, expected);
}

/* Lets go of everything in arrays that the table no longer has. */
static void end_entries(TqTable *old) {
    for (CFIndex i = 0; i < old->used; i++) {
        if (!old->hashes[i])
            continue;
        const void *key = take_out(old->key, &old->keys[i]);
        if (old->kind == TqTableOfValues)
            TqHoldLetGo(old->value, old->allocator, take_out(old->value, &old->values[i]));
        TqHoldLetGo(old->key, old->allocator, key);
    }
    free(old->room);
}

void TqTableRemoveAll(TqTable *table) {
    TqTable old = *table;
    *table = (TqTable){.kind = old.kind, .key = old.key, .value = old.value, .allocator = old.allocator, .changes = old.changes + 1};
    end_entries(&old);
}

void TqTableEnd(TqTable *table) {
    TqTableRemoveAll(table);
    TqHoldEnd(table->key);
    TqHoldEnd(table->value);
}

static CFIndex find(const TqTable *table, const void *key, uint32_t hash) {
    const TqHold *hold = table->key;
    if (!table->index) {
        for (CFIndex i = 0; i < table->used; i++)
            if (table->hashes[i] == hash && TqHoldEqual(hold, key, load(hold, &table->keys[i])))
                return i;
        return -1;
    }
    uint32_t mask = (1u << table->index_bits) - 1;
    for (uint32_t at = home_of(table, hash); table->index[at]; at = (at + 1) & mask) {
        CFIndex place = table->index[at] - 1;
        if (table->hashes[place] == hash && TqHoldEqual(hold, key, load(hold, &table->keys[place])))
            return place;
    }
    return -1;
}

CFIndex TqTableFind(const TqTable *table, const void *key) {
    if (!table->count)
        return -1;
    CFIndex place = find(table, key, hash_of(table->key, key));
    return place >= 0 && is_weak(table) && is_dead(table, place) ? -1 : place;
}

/* The key is held already. */
static CFIndex add(TqTable *table, const void *held_key, uint32_t hash) {
    if (table->used == table->capacity)
        make_room(table);
    CFIndex place = table->used++;
    table->hashes[place] = hash;
    store(table->key, &table->keys[place], held_key);
    if (table->index)
        index_entry(table, place);
    table->count++;
    return place;
}

bool TqTablePut(TqTable *table, const void *key, const void *value, TqPut put) {
    uint32_t hash = hash_of(table->key, key);
    CFIndex place = table->count ? find(table, key, hash) : -1;
    if (place >= 0 && is_weak(table) && is_dead(table, place)) {
        remove_at(table, place);
        place = -1;
    }
    if (place < 0 ? put == TqPutIfPresent : put == TqPutIfAbsent)
        return place >= 0;
    bool has_value = table->kind == TqTableOfValues;
    if (place < 0) {
        const void *held = TqHoldTake(table->key, table->allocator, key);
        if (has_value)
            value = TqHoldTake(table->value, table->allocator, value);
        place = add(table, held, hash);
        if (has_value)
            store(table->value, &table->values[place], value);
        table->changes++;
        return false;
    }
    /* The key of a CoreFoundation dictionary is replaced too, as on a Mac. A copied one stays. */
    bool new_key = table->key->memory == TqMemoryStrong || table->key->memory == TqMemoryCalled;
    const void *old_value = NULL, *old_key = NULL;
    if (has_value) {
        value = TqHoldTake(table->value, table->allocator, value);
        old_value = take_out(table->value, &table->values[place]);
        store(table->value, &table->values[place], value);
    }
    if (new_key) {
        old_key = table->keys[place];
        table->keys[place] = TqHoldTake(table->key, table->allocator, key);
    }
    table->changes++;
    if (has_value)
        TqHoldLetGo(table->value, table->allocator, old_value);
    if (new_key)
        TqHoldLetGo(table->key, table->allocator, old_key);
    return true;
}

bool TqTableRemove(TqTable *table, const void *key) {
    CFIndex place = table->count ? find(table, key, hash_of(table->key, key)) : -1;
    if (place < 0)
        return false;
    remove_at(table, place);
    if (table->used > 2 * WithoutIndex && table->count < table->used / 2)
        rebuild(table, table->count + table->count / 2 + 1);
    return true;
}

void TqTableCountUp(TqTable *table, const void *key) {
    uint32_t hash = hash_of(table->key, key);
    CFIndex place = table->count ? find(table, key, hash) : -1;
    if (place < 0)
        place = add(table, TqHoldTake(table->key, table->allocator, key), hash);
    table->values[place] = (const void *)(TqTableCount(table, place) + 1);
    table->changes++;
}

void TqTableCountMore(TqTable *table, const void *key, CFIndex more) {
    CFIndex place = TqTableFind(table, key);
    table->values[place] = (const void *)(TqTableCount(table, place) + more);
}

void TqTableCountDown(TqTable *table, const void *key) {
    CFIndex place = TqTableFind(table, key);
    if (place < 0)
        return;
    if (TqTableCount(table, place) == 1) {
        TqTableRemove(table, key);
        return;
    }
    table->values[place] = (const void *)(TqTableCount(table, place) - 1);
    table->changes++;
}

bool TqTableNext(const TqTable *table, CFIndex *place) {
    bool weak = is_weak(table);
    while (++*place < table->used)
        if (table->hashes[*place] && (!weak || !is_dead(table, *place)))
            return true;
    return false;
}

const void *TqTableKey(const TqTable *table, CFIndex place) { return load(table->key, &table->keys[place]); }
const void *TqTableValue(const TqTable *table, CFIndex place) { return load(table->value, &table->values[place]); }

void TqTableGet(const TqTable *table, const void **keys, const void **values) {
    CFIndex count = 0;
    for (CFIndex i = -1; TqTableNext(table, &i); count++) {
        if (keys)
            keys[count] = TqTableKey(table, i);
        if (values)
            values[count] = TqTableValue(table, i);
    }
}
