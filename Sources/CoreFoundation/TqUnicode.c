/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/unicode-tables.md */
#include "TqUnicode.h"

enum { HangulS = 0xAC00, HangulL = 0x1100, HangulV = 0x1161, HangulT = 0x11A7,
       CountL = 19, CountV = 21, CountT = 28, CountS = CountL * CountV * CountT };

static int take(uint16_t place, int length, uint32_t *result) {
    int count = 0;
    for (int i = 0; i < length; i++) {
        uint32_t c = TqUnicodePool[place + i];
        if (TqIsHigh(c))
            c = TqJoin(c, TqUnicodePool[place + ++i]);
        result[count++] = c;
    }
    return count;
}

int TqDecompose(uint32_t c, bool compatible, uint32_t *result) {
    if (c - HangulS < CountS) {
        uint32_t s = c - HangulS;
        result[0] = HangulL + s / (CountV * CountT);
        result[1] = HangulV + s % (CountV * CountT) / CountT;
        result[2] = HangulT + s % CountT;
        return s % CountT ? 3 : 2;
    }
    if (c >= 0xA0 && TqUnicodeOf(c)->flags & (compatible ? TqHasCanonical | TqHasCompatible : TqHasCanonical)) {
        uint32_t low = 0, high = TqUnicodeDecompositionsCount;
        while (low < high) {
            uint32_t middle = (low + high) / 2;
            const TqDecomposition *entry = &TqUnicodeDecompositions[middle];
            if (entry->character == c)
                return compatible ? take(entry->compatible, entry->compatible_length, result)
                                  : take(entry->canonical, entry->canonical_length, result);
            if (entry->character < c)
                low = middle + 1;
            else
                high = middle;
        }
    }
    result[0] = c;
    return 1;
}

uint32_t TqCompose(uint32_t first, uint32_t second) {
    if (first - HangulL < CountL && second - HangulV < CountV)
        return HangulS + ((first - HangulL) * CountV + second - HangulV) * CountT;
    if (first - HangulS < CountS && (first - HangulS) % CountT == 0 && second > HangulT && second < HangulT + CountT)
        return first + second - HangulT;
    if (second < 0x300)
        return 0;
    uint32_t low = 0, high = TqUnicodePairsCount;
    while (low < high) {
        uint32_t middle = (low + high) / 2;
        const TqPair *pair = &TqUnicodePairs[middle];
        if (pair->first == first && pair->second == second)
            return pair->composed;
        if (pair->first < first || (pair->first == first && pair->second < second))
            low = middle + 1;
        else
            high = middle;
    }
    return 0;
}

int TqMapCase(uint32_t c, TqCaseMapping mapping, uint32_t *result) {
    if (c < 0x80) {
        bool changes = mapping == TqToUpper || mapping == TqToTitle ? c >= 'a' && c <= 'z' : c >= 'A' && c <= 'Z';
        result[0] = changes ? c ^ 0x20 : c;
        return 1;
    }
    const TqUnicodeRecord *record = TqUnicodeOf(c);
    if (record->several) {
        uint32_t low = 0, high = TqUnicodeMappingsCount;
        while (low < high) {
            uint32_t middle = (low + high) / 2;
            const TqMapping *entry = &TqUnicodeMappings[middle];
            if (entry->kind == mapping && entry->character == c)
                return take(entry->place, entry->length, result);
            if (entry->kind < mapping || (entry->kind == mapping && entry->character < c))
                low = middle + 1;
            else
                high = middle;
        }
    }
    int32_t add = mapping == TqToUpper ? record->upper : mapping == TqToLower ? record->lower
                : mapping == TqToTitle ? record->title : record->fold;
    result[0] = (uint32_t)((int32_t)c + add);
    return 1;
}

uint32_t TqFoldWidth(uint32_t c) {
    if (c < 0xFF00 || c > 0xFFEF)
        return c;
    uint32_t low = 0, high = TqUnicodeWidthsCount;
    while (low < high) {
        uint32_t middle = (low + high) / 2;
        if (TqUnicodeWidths[middle].from == c)
            return TqUnicodeWidths[middle].to;
        if (TqUnicodeWidths[middle].from < c)
            low = middle + 1;
        else
            high = middle;
    }
    return c;
}

/* ---- Clusters */

uint32_t TqCharacterFrom(TqUnitAt at, void *text, long index, long length, int *units) {
    uint32_t c = at(text, index);
    *units = 1;
    if (TqIsHigh(c) && index + 1 < length) {
        uint32_t low = at(text, index + 1);
        if (TqIsLow(low)) {
            *units = 2;
            return TqJoin(c, low);
        }
    }
    return c;
}

/* The character that ends before index, whose first unit is put in *start. */
static uint32_t before(TqUnitAt at, void *text, long index, long *start) {
    uint32_t c = at(text, index - 1);
    *start = index - 1;
    if (TqIsLow(c) && index > 1) {
        uint32_t high = at(text, index - 2);
        if (TqIsHigh(high)) {
            *start = index - 2;
            return TqJoin(high, c);
        }
    }
    return c;
}

/* Whether there is a bound at index, between two characters. */
static bool is_bound(TqUnitAt at, void *text, long index, long length, bool spacing) {
    int units;
    long place;
    uint32_t next = TqCharacterFrom(at, text, index, length, &units), last = before(at, text, index, &place);
    if (next < 0x300 && last < 0x300 && next != 0xA9 && next != 0xAE)
        return true;
    const TqUnicodeRecord *b = TqUnicodeOf(next), *a = TqUnicodeOf(last);

    /* The last character that is not a mark which extends, and whether a virama is among those. */
    const TqUnicodeRecord *base = a;
    bool virama = false, linked = false, only_conjunct = true;
    long base_place = place;
    while (base->cluster == TqClusterExtend || base->cluster == TqClusterZWJ) {
        virama |= base->combining == TqVirama && base->cluster == TqClusterExtend;
        linked |= base->flags & TqIsLinker;
        only_conjunct &= (base->flags & (TqIsLinker | TqIsConjunctExtend)) != 0;
        if (base_place == 0) {
            base = NULL;
            break;
        }
        base = TqUnicodeOf(before(at, text, base_place, &base_place));
    }

    if (next == 0x200C)
        return !(base && base->flags & TqIsEmoji);
    switch (b->cluster) {
    case TqClusterCR:
    case TqClusterLF:
    case TqClusterControl: return true;
    case TqClusterExtend:
    case TqClusterZWJ: return false;
    case TqClusterSpacing: return !spacing;
    case TqClusterL: if (a->cluster == TqClusterL) return false; break;
    case TqClusterLV:
    case TqClusterLVT: if (a->cluster == TqClusterL) return false; break;
    case TqClusterV:
        if (a->cluster == TqClusterL || a->cluster == TqClusterV || a->cluster == TqClusterLV) return false;
        break;
    case TqClusterT:
        if (a->cluster == TqClusterV || a->cluster == TqClusterT || a->cluster == TqClusterLV
            || a->cluster == TqClusterLVT)
            return false;
        break;
    case TqClusterRegional: {
        long count = 0, index_before = index;
        while (index_before > 0 && TqUnicodeOf(before(at, text, index_before, &index_before))->cluster == TqClusterRegional)
            count++;
        return count % 2 == 0;
    }
    }
    if (b->category == TqMc)
        return !spacing;
    bool hangul = b->cluster >= TqClusterL && b->cluster <= TqClusterLVT;
    if (virama && base && !hangul && TqIsLetterCategory(b->category)) {
        /* Spacing marks may be between the letter and the virama too. */
        while (TqIsMarkCategory(base->category) && base_place > 0)
            base = TqUnicodeOf(before(at, text, base_place, &base_place));
        if (TqIsLetterCategory(base->category))
            return false;
    }
    if (linked && only_conjunct && base && base->flags & TqIsConsonant && b->flags & TqIsConsonant)
        return false;
    if (b->flags & TqIsEmoji && base) {
        if (base->cluster == TqClusterPrepend)
            return false;
        if (a->cluster == TqClusterZWJ && base->flags & TqIsEmoji)
            return false;
    }
    return true;
}

static bool is_between(TqUnitAt at, void *text, long index, long length) {
    return index == 0 || index == length || !(TqIsLow(at(text, index)) && TqIsHigh(at(text, index - 1)));
}

void TqClusterAround(TqUnitAt at, void *text, long index, long length, bool spacing, long *start, long *end) {
    long first = index, last = index + 1;
    while (first > 0 && (!is_between(at, text, first, length) || !is_bound(at, text, first, length, spacing)))
        first--;
    while (last < length && (!is_between(at, text, last, length) || !is_bound(at, text, last, length, spacing)))
        last++;
    *start = first;
    *end = last;
}
