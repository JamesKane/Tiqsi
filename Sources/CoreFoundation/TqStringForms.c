/* SPDX-License-Identifier: BSD-2-Clause */
/* The forms in which a string of ours is stored: the compiler's three (docs/lld/constants.md §2) and those of
   one made while running (docs/lld/string-storage.md §1). */
#include <stdlib.h>
#include <string.h>

#include "TqConstants.h"
#include "TqInternal.h"
#include "TqRuntime.h"
#include "TqText.h"

TQ_DECLARE_CLASS(TqCFConstantString);
TQ_DECLARE_CLASS(TqString);
TQ_DECLARE_CLASS(TqOuterString);
TQ_DECLARE_CLASS(TqMutableString);
#if TQ_HAS_PACKED_STRINGS
TQ_DECLARE_CLASS(TqPackedString);
TQ_DECLARE_CLASS(NSConstantString);
#endif

/* Bit 17 of an instance's word: the characters are units and not ASCII. */
enum { TqStringIsUnits = 1 << 17 };

typedef struct {
    TqInstance base; /* in the upper half the hash, 0 if it is not computed */
    CFIndex length;
    union { uint8_t bytes[1]; UniChar units[1]; } characters[];
} TqStringLayout;

typedef struct {
    TqInstance base;
    CFIndex length;
    const void *characters;
    TqDeallocator deallocator;
} TqOuterStringLayout;

typedef struct {
    TqInstance base;
    CFIndex length;
    void *characters;
    CFIndex capacity;
} TqMutableStringLayout;

static size_t width(const TqInstance *base) {
    return base->info & TqStringIsUnits ? sizeof(UniChar) : 1;
}

static CFStringRef empty(void) {
    return CFRetain(CFSTR(""));
}

/* Zeroed, with room for a closing zero. */
static TqStringLayout *new_string(CFAllocatorRef allocator, CFIndex length, bool units) {
    TqStringLayout *string = TqCreate(allocator, TQ_CLASS_ADDRESS(TqString), TqTypeString,
                                      sizeof *string + (size_t)(length + 1) * (units ? sizeof(UniChar) : 1));
    if (!string)
        return NULL;
    string->length = length;
    if (units)
        string->base.info |= TqStringIsUnits;
    return string;
}

CFStringRef TqStringCreateASCII(const char *characters, size_t length) {
    TqStringLayout *string = new_string(NULL, (CFIndex)length, false);
    if (!string)
        TqFail("no memory for a string of %zu characters", length);
    memcpy(string->characters, characters, length);
    return (CFStringRef)string;
}

static bool is_ascii(const UniChar *units, CFIndex length) {
    UniChar all = 0;
    for (CFIndex i = 0; i < length; i++)
        all |= units[i];
    return all < 0x80;
}

CFStringRef TqStringCreateUnits(CFAllocatorRef allocator, const UniChar *units, CFIndex length) {
    if (length == 0)
        return empty();
    bool ascii = is_ascii(units, length);
    TqStringLayout *string = new_string(allocator, length, !ascii);
    if (!string)
        return NULL;
    if (ascii)
        for (CFIndex i = 0; i < length; i++)
            string->characters->bytes[i] = (uint8_t)units[i];
    else
        memcpy(string->characters, units, (size_t)length * sizeof *units);
    return (CFStringRef)string;
}

CFStringRef TqStringCreateRange(CFAllocatorRef allocator, TqReader *reader, CFRange range) {
    if (range.length == 0)
        return empty();
    if (reader->ours && reader->direct.units)
        return TqStringCreateUnits(allocator, reader->direct.units + range.location, range.length);
    if (reader->ours) {
        TqStringLayout *string = new_string(allocator, range.length, false);
        if (string)
            memcpy(string->characters, reader->direct.bytes + range.location, (size_t)range.length);
        return (CFStringRef)string;
    }
    TQ_UNITS(text);
    TqUnitsPutRange(&text, reader, range);
    return TqStringCreateText(allocator, &text);
}

/* ---- Characters outside */

extern void *_Block_copy(const void *block);
extern void _Block_release(const void *block);

void TqDeallocatorKeep(TqDeallocator *deallocator) {
    if (deallocator->block)
        deallocator->block = _Block_copy(deallocator->block);
    else if (deallocator->allocator)
        CFRetain(deallocator->allocator);
}

void TqDeallocatorRun(TqDeallocator *deallocator, void *bytes, unsigned long length) {
    if (deallocator->block) {
        deallocator->block(bytes, length);
        _Block_release(deallocator->block);
    } else {
        TqDeallocate(deallocator->allocator, bytes);
        if (deallocator->allocator)
            CFRelease(deallocator->allocator);
    }
}

CFStringRef TqStringCreateOuter(CFAllocatorRef allocator, const void *characters, CFIndex length, bool units,
                                TqDeallocator deallocator) {
    TqOuterStringLayout *string = TqCreate(allocator, TQ_CLASS_ADDRESS(TqOuterString), TqTypeString, sizeof *string);
    if (!string)
        return NULL;
    string->length = length;
    string->characters = characters;
    string->deallocator = deallocator;
    TqDeallocatorKeep(&string->deallocator);
    if (units)
        string->base.info |= TqStringIsUnits;
    return (CFStringRef)string;
}

/* The deallocs of the classes. */
void TqOuterStringEnd(void *object) {
    TqOuterStringLayout *string = object;
    TqDeallocatorRun(&string->deallocator, (void *)(uintptr_t)string->characters, (unsigned long)string->length);
    TqDestroy(object);
}

void TqMutableStringEnd(void *object) {
    free(((TqMutableStringLayout *)object)->characters);
    TqDestroy(object);
}

/* ---- A mutable string (docs/lld/string-storage.md §3) */

bool TqStringIsOurMutable(CFTypeRef string) {
    return TQ_IS(string, TqMutableString);
}

static void reserve(TqMutableStringLayout *string, CFIndex capacity) {
    if (capacity <= string->capacity)
        return;
    CFIndex grown = string->capacity + string->capacity / 2;
    if (capacity < grown)
        capacity = grown;
    if (capacity < 16)
        capacity = 16;
    void *moved = capacity < INTPTR_MAX / 2 ? realloc(string->characters, (size_t)capacity * width(&string->base)) : NULL;
    if (!moved)
        TqFail("no memory for a string of %ld characters", capacity);
    string->characters = moved;
    string->capacity = capacity;
}

static void widen(TqMutableStringLayout *string, CFIndex capacity) {
    if (capacity < string->capacity)
        capacity = string->capacity;
    UniChar *units = malloc((size_t)(capacity ? capacity : 1) * sizeof *units);
    if (!units)
        TqFail("no memory for a string of %ld characters", capacity);
    const uint8_t *bytes = string->characters;
    for (CFIndex i = 0; i < string->length; i++)
        units[i] = bytes[i];
    free(string->characters);
    string->characters = units;
    string->capacity = capacity;
    string->base.info |= TqStringIsUnits;
}

CFMutableStringRef TqMutableStringCreate(CFAllocatorRef allocator, CFIndex capacity) {
    TqMutableStringLayout *string =
        TqCreate(allocator, TQ_CLASS_ADDRESS(TqMutableString), TqTypeString, sizeof *string);
    if (string && capacity > 0)
        reserve(string, capacity < 1 << 20 ? capacity : 1 << 20);
    return (CFMutableStringRef)string;
}

/* The replacement does not lie in the string. */
static void replace(TqMutableStringLayout *string, CFRange range, const uint8_t *bytes, const UniChar *units,
                    CFIndex count) {
    CFIndex length = string->length - range.length + count, after = range.location + range.length;
    if (units && !(string->base.info & TqStringIsUnits)) {
        if (is_ascii(units, count)) {
            reserve(string, length);
            uint8_t *place = string->characters;
            memmove(place + range.location + count, place + after, (size_t)(string->length - after));
            for (CFIndex i = 0; i < count; i++)
                place[range.location + i] = (uint8_t)units[i];
            string->length = length;
            return;
        }
        widen(string, length);
    }
    reserve(string, length);
    size_t size = width(&string->base);
    uint8_t *place = string->characters;
    if (length == 0) {
        string->length = 0;
        return;
    }
    memmove(place + (size_t)(range.location + count) * size, place + (size_t)after * size,
            (size_t)(string->length - after) * size);
    if (size == 1 || units) {
        if (count)
            memcpy(place + (size_t)range.location * size, size == 1 ? (const void *)bytes : units, (size_t)count * size);
    } else {
        for (CFIndex i = 0; i < count; i++)
            ((UniChar *)string->characters)[range.location + i] = bytes[i];
    }
    string->length = length;
}

void TqMutableStringReplace(CFMutableStringRef object, CFRange range, CFStringRef replacement) {
    TqMutableStringLayout *string = (TqMutableStringLayout *)object;
    TqReader reader;
    TqReaderOpen(&reader, replacement);
    if (reader.ours) {
        const char *start = reader.direct.bytes ? (const char *)reader.direct.bytes : (const char *)reader.direct.units;
        const char *own = string->characters;
        if (!own || start < own || start >= own + (size_t)string->capacity * width(&string->base)) {
            replace(string, range, reader.direct.bytes, reader.direct.units, reader.length);
            return;
        }
    }
    TQ_UNITS(text);
    TqUnitsPutRange(&text, &reader, CFRangeMake(0, reader.length));
    replace(string, range, NULL, text.units, text.length);
}

void TqStringReplace(CFMutableStringRef string, CFRange range, CFStringRef replacement) {
    if (TqStringIsOurMutable(string))
        TqMutableStringReplace(string, range, replacement);
    else if (TqIsMutableString(string))
        TqSendReplace(string, range, replacement);
}

void TqStringAppendText(CFMutableStringRef string, const TqUnits *text) {
    if (text->length == 0)
        return;
    if (TqStringIsOurMutable(string)) {
        TqMutableStringLayout *layout = (TqMutableStringLayout *)string;
        replace(layout, CFRangeMake(layout->length, 0), NULL, text->units, text->length);
        return;
    }
    CFStringRef made = TqStringCreateText(NULL, text);
    TqStringReplace(string, CFRangeMake(CFStringGetLength(string), 0), made);
    CFRelease(made);
}

/* ---- The hash, which three of the forms keep (docs/lld/constants.md §6) */

static CFHashCode hash_of(CFStringRef string) {
    TqReader reader;
    TqReaderOpen(&reader, string);
    uint32_t hash = 0x811C9DC5u ^ (uint32_t)reader.length;
    CFIndex length = reader.length, starts[3] = {0, length / 2 - 16, length - 32};
    int parts = 3;
    CFIndex size = 32;
    if (length <= 96) {
        parts = 1;
        size = length;
    }
    for (int part = 0; part < parts; part++)
        for (CFIndex i = 0; i < size; i++)
            hash = (hash ^ TqRead(&reader, starts[part] + i)) * 0x01000193u;
    hash ^= hash >> 15;
    return hash ? hash : 1;
}

CFHashCode TqStringHash(CFStringRef string) {
    uint32_t *kept = NULL;
    if (TQ_IS(string, TqString))
        kept = (uint32_t *)&((TqStringLayout *)(uintptr_t)string)->base.info + 1; /* both systems are little-endian */
#if TQ_HAS_PACKED_STRINGS
    else if (TQ_IS(string, NSConstantString))
        kept = &((TqRuntimeConstantStringLayout *)(uintptr_t)string)->hash;
#endif
    uint32_t hash = kept ? __atomic_load_n(kept, __ATOMIC_RELAXED) : 0;
    if (!hash) {
        hash = (uint32_t)hash_of(string);
        if (kept)
            __atomic_store_n(kept, hash, __ATOMIC_RELAXED);
    }
    return hash;
}

/* ---- Every form */

bool TqStringGetCharacters(CFTypeRef string, TqCharacters *characters) {
    void *class = object_getClass((id)string);
    characters->bytes = NULL;
    characters->units = NULL;

    if (class == TQ_CLASS_ADDRESS(TqCFConstantString)) {
        const TqCFConstantStringLayout *layout = string;
        characters->length = layout->length;
        if (layout->flags & TqCFConstantStringIsUnits)
            characters->units = layout->characters;
        else
            characters->bytes = layout->characters;
        return true;
    }
#if TQ_HAS_PACKED_STRINGS
    if (class == TQ_CLASS_ADDRESS(TqPackedString)) {
        uintptr_t packed = (uintptr_t)string;
        characters->length = (packed >> 3) & 0x1F;
        for (CFIndex i = 0; i < characters->length; i++)
            characters->unpacked[i] = (packed >> (57 - 7 * i)) & 0x7F;
        characters->bytes = characters->unpacked;
        return true;
    }
    if (class == TQ_CLASS_ADDRESS(NSConstantString)) {
        const TqRuntimeConstantStringLayout *layout = string;
        characters->length = layout->length;
        switch (layout->flags & TqRuntimeConstantStringForm) {
        case TqRuntimeConstantStringASCII: characters->bytes = layout->characters; break;
        case TqRuntimeConstantStringUnits: characters->units = layout->characters; break;
        default: TqFail("a constant string of an unknown form, flags %#x", layout->flags);
        }
        return true;
    }
#endif
    const TqInstance *base = string;
    const void *start;
    if (class == TQ_CLASS_ADDRESS(TqString)) {
        characters->length = ((const TqStringLayout *)string)->length;
        start = ((const TqStringLayout *)string)->characters;
    } else if (class == TQ_CLASS_ADDRESS(TqMutableString)) {
        characters->length = ((const TqMutableStringLayout *)string)->length;
        start = ((const TqMutableStringLayout *)string)->characters;
        if (!start)
            start = "";
    } else if (class == TQ_CLASS_ADDRESS(TqOuterString)) {
        characters->length = ((const TqOuterStringLayout *)string)->length;
        start = ((const TqOuterStringLayout *)string)->characters;
    } else {
        return false;
    }
    if (base->info & TqStringIsUnits)
        characters->units = start;
    else
        characters->bytes = start;
    return true;
}
