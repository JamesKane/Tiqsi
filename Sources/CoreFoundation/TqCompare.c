/* SPDX-License-Identifier: BSD-2-Clause */
/* Equality, comparing and searching (docs/lld/string-storage.md §5, §6). */
#include "TqText.h"

bool TqStringsAreEqual(CFStringRef a, CFStringRef b) {
    if (a == b)
        return true;
    TqReader x, y;
    TqReaderOpen(&x, a);
    TqReaderOpen(&y, b);
    if (x.length != y.length)
        return false;
    if (x.ours && y.ours && !x.direct.bytes == !y.direct.bytes)
        return x.length == 0 || (x.direct.bytes ? !memcmp(x.direct.bytes, y.direct.bytes, (size_t)x.length)
                                                : !memcmp(x.direct.units, y.direct.units, (size_t)x.length * 2));
    for (CFIndex i = 0; i < x.length; i++)
        if (TqRead(&x, i) != TqRead(&y, i))
            return false;
    return true;
}

/* ---- What is compared: characters, decomposed and folded as the options ask */

enum { MostMarks = 32 }; /* more marks than these on one letter are put in order in parts */

typedef struct {
    TqReader *reader;
    CFIndex index, end;    /* what is not yet read */
    CFOptionFlags options;
    int first, count;      /* what is read and not yet taken */
    uint32_t held[(MostMarks + 1) * TqLongestMapping * 4 + TqLongestDecomposition * TqLongestMapping * 4];
} TqStream;

static void open_stream(TqStream *stream, TqReader *reader, CFIndex index, CFIndex end, CFOptionFlags options) {
    if (options & TqDiacriticInsensitive)
        options &= ~(CFOptionFlags)TqLiteral;
    stream->reader = reader;
    stream->index = index;
    stream->end = end;
    stream->options = options;
    stream->first = stream->count = 0;
}

static void hold(TqStream *stream, uint32_t c) {
    CFOptionFlags options = stream->options;
    if (options & TqTurkic && (c == 'I' || c == 0x130)) {
        stream->held[stream->count++] = c == 'I' ? 0x131 : 'i';
        return;
    }
    if (c < 0x80) {
        if (options & TqCaseInsensitive && c >= 'A' && c <= 'Z')
            c |= 0x20;
        stream->held[stream->count++] = c;
        return;
    }
    uint32_t parts[TqLongestDecomposition];
    int count = 1;
    parts[0] = options & TqWidthInsensitive ? TqFoldWidth(c) : c;
    if (!(options & TqLiteral))
        count = TqDecompose(parts[0], false, parts);
    for (int i = 0; i < count; i++) {
        uint32_t folded[TqLongestMapping] = {parts[i]};
        int length = options & TqCaseInsensitive ? TqMapCase(parts[i], TqToFolded, folded) : 1;
        for (int j = 0; j < length; j++) {
            uint32_t again[TqLongestDecomposition] = {folded[j]};
            int pieces = options & TqLiteral || folded[j] == parts[i] ? 1 : TqDecompose(folded[j], false, again);
            for (int k = 0; k < pieces; k++)
                if (!(options & TqDiacriticInsensitive) || !(TqIsMarkCategory(TqUnicodeOf(again[k])->category)
                                                             && TqIsExtending(again[k])))
                    stream->held[stream->count++] = again[k];
        }
    }
}

static void put_in_order(uint32_t *characters, int count) {
    for (int i = 1; i < count; i++) {
        uint32_t c = characters[i];
        int class = c < 0x300 ? 0 : TqUnicodeOf(c)->combining, j = i;
        if (!class)
            continue;
        for (; j > 0 && TqUnicodeOf(characters[j - 1])->combining > class; j--)
            characters[j] = characters[j - 1];
        characters[j] = c;
    }
}

/* Reads until a character is held. False at the end. */
static bool fill(TqStream *stream) {
    while (stream->first == stream->count) {
        if (stream->index >= stream->end)
            return false;
        stream->first = stream->count = 0;
        if (stream->options & TqLiteral) {
            hold(stream, TqRead(stream->reader, stream->index++));
            continue;
        }
        int units;
        hold(stream, TqReadCharacter(stream->reader, stream->index, stream->end, &units));
        stream->index += units;
        int marks = 0;
        while (stream->index < stream->end && marks < MostMarks) {
            uint32_t next = TqReadCharacter(stream->reader, stream->index, stream->end, &units);
            if (next < 0x300 || !TqUnicodeOf(next)->combining)
                break;
            hold(stream, next);
            stream->index += units;
            marks++;
        }
        if (stream->count > 1)
            put_in_order(stream->held, stream->count);
    }
    return true;
}

static bool is_digit(uint32_t c) {
    return c >= '0' && c <= '9';
}

/* Takes a run of digits from each and compares the values. */
static int compare_digits(TqStream *a, TqStream *b) {
    while (fill(a) && a->held[a->first] == '0')
        a->first++;
    while (fill(b) && b->held[b->first] == '0')
        b->first++;
    int difference = 0;
    for (;;) {
        bool more_a = fill(a) && is_digit(a->held[a->first]), more_b = fill(b) && is_digit(b->held[b->first]);
        if (!more_a || !more_b)
            return more_a ? 1 : more_b ? -1 : difference;
        uint32_t x = a->held[a->first++], y = b->held[b->first++];
        if (!difference)
            difference = (x > y) - (x < y);
    }
}

CFComparisonResult TqStringCompare(CFStringRef a, CFRange range, CFStringRef b, CFOptionFlags options) {
    TqReader x, y;
    TqReaderOpen(&x, a);
    TqReaderOpen(&y, b);
    TqStream s, t;
    open_stream(&s, &x, range.location, range.location + range.length, options);
    open_stream(&t, &y, 0, y.length, options);
    for (;;) {
        bool more_a = fill(&s), more_b = fill(&t);
        if (!more_a || !more_b) {
            if (more_a || more_b)
                return more_a ? kCFCompareGreaterThan : kCFCompareLessThan;
            break;
        }
        uint32_t p = s.held[s.first], q = t.held[t.first];
        if (options & TqNumeric && is_digit(p) && is_digit(q)) {
            int difference = compare_digits(&s, &t);
            if (difference)
                return difference;
            continue;
        }
        if (p != q)
            return p < q ? kCFCompareLessThan : kCFCompareGreaterThan;
        s.first++;
        t.first++;
    }
    if (options & TqForcedOrdering
        && options & (TqCaseInsensitive | TqNumeric | TqDiacriticInsensitive | TqWidthInsensitive | TqForcedOrdering))
        return TqStringCompare(a, range, b, TqLiteral);
    return kCFCompareEqualTo;
}

/* ---- Searching */

static bool may_begin(TqReader *reader, CFIndex index, CFIndex least) {
    if (index == least)
        return true;
    int units;
    uint32_t last = TqRead(reader, index - 1);
    if (TqIsLow(TqRead(reader, index)) && TqIsHigh(last))
        return false;
    return last < 0x900 || TqUnicodeOf(last)->combining != TqVirama
           || !TqIsLetterCategory(TqUnicodeOf(TqReadCharacter(reader, index, reader->length, &units))->category);
}

/* index is after a match and before end. */
static bool may_end(TqReader *reader, CFIndex index, CFIndex end) {
    int units;
    uint32_t next = TqReadCharacter(reader, index, end, &units);
    if (TqIsExtending(next) || (TqIsLow(next) && TqIsHigh(TqRead(reader, index - 1))))
        return false;
    unsigned cluster = next < 0x1100 ? TqClusterOther : TqUnicodeOf(next)->cluster;
    if (cluster != TqClusterV && cluster != TqClusterT)
        return true;
    unsigned last = TqUnicodeOf(TqRead(reader, index - 1))->cluster;
    return cluster == TqClusterV ? last != TqClusterL && last != TqClusterV && last != TqClusterLV
                                 : last != TqClusterV && last != TqClusterT && last != TqClusterLV && last != TqClusterLVT;
}

/* Where a match that begins at index ends, or kCFNotFound. */
static CFIndex match(TqReader *reader, CFIndex index, CFIndex end, TqReader *wanted, CFOptionFlags options) {
    TqStream s, t;
    open_stream(&s, reader, index, end, options);
    open_stream(&t, wanted, 0, wanted->length, options);
    while (fill(&t)) {
        if (!fill(&s) || s.held[s.first] != t.held[t.first])
            return kCFNotFound;
        s.first++;
        t.first++;
    }
    if (s.first != s.count)
        return kCFNotFound; /* inside what one character became */
    CFIndex found = s.index;
    if (s.options & TqLiteral)
        return found;
    if (options & TqDiacriticInsensitive)
        for (int units; found < end && TqIsExtending(TqReadCharacter(reader, found, end, &units)); )
            found += units;
    return found == index || (found < end && !may_end(reader, found, end)) ? kCFNotFound : found;
}

CFRange TqStringFind(CFStringRef string, CFStringRef sought, CFRange range, CFOptionFlags options) {
    static const CFRange none = {kCFNotFound, 0};
    TqReader reader, wanted;
    TqReaderOpen(&reader, string);
    TqReaderOpen(&wanted, sought);
    if (wanted.length == 0 || range.length == 0)
        return none;
    CFIndex end = range.location + range.length;
    bool plain = !(options & (TqCaseInsensitive | TqDiacriticInsensitive | TqWidthInsensitive));
    /* Two different ASCII characters can only be equal in case. */
    uint32_t first = TqRead(&wanted, 0);
    bool backwards = options & TqBackwards;
    for (CFIndex step = 0; step < range.length; step++) {
        CFIndex index = backwards ? end - 1 - step : range.location + step;
        uint32_t c = TqRead(&reader, index);
        bool possible = !(c < 0x80 && first < 0x80) || (plain ? c == first : (c | 0x20) == (first | 0x20));
        if (possible && (options & TqLiteral || may_begin(&reader, index, range.location))) {
            CFIndex found = match(&reader, index, end, &wanted, options);
            if (found != kCFNotFound && !(options & TqAnchored && backwards && found != end))
                return CFRangeMake(index, found - index);
        }
        if (options & TqAnchored && !backwards)
            break;
    }
    return none;
}

bool TqStringHasEnd(CFStringRef string, CFStringRef part, bool at_end) {
    TqReader x, y;
    TqReaderOpen(&x, string);
    TqReaderOpen(&y, part);
    if (y.length == 0 || y.length > x.length)
        return false;
    CFIndex start = at_end ? x.length - y.length : 0;
    for (CFIndex i = 0; i < y.length; i++)
        if (TqRead(&x, start + i) != TqRead(&y, i))
            return false;
    return true;
}

CFIndex TqReplaceAll(CFMutableStringRef string, CFStringRef wanted, CFStringRef replacement, CFRange range,
                     CFOptionFlags options) {
    TQ_UNITS(text);
    TqReader reader, new_part;
    TqReaderOpen(&reader, string);
    TqReaderOpen(&new_part, replacement);
    CFIndex count = 0, start = range.location, end = range.location + range.length;
    if (options & (TqAnchored | TqBackwards)) {
        /* From the end, so that what is found stays where it is. */
        for (CFRange left = range;;) {
            CFRange found = TqStringFind(string, wanted, left, options);
            if (found.location == kCFNotFound)
                return count;
            TqStringReplace(string, found, replacement);
            count++;
            if (options & TqBackwards)
                left.length = found.location - left.location;
            else
                left = CFRangeMake(found.location + new_part.length, left.length - found.length);
        }
    }
    for (;;) {
        CFRange found = TqStringFind(string, wanted, CFRangeMake(start, end - start), options);
        if (found.location == kCFNotFound)
            break;
        TqUnitsPutRange(&text, &reader, CFRangeMake(start, found.location - start));
        TqUnitsPutRange(&text, &new_part, CFRangeMake(0, new_part.length));
        start = found.location + found.length;
        count++;
    }
    if (count) {
        CFStringRef made = TqStringCreateText(NULL, &text);
        TqStringReplace(string, CFRangeMake(range.location, start - range.location), made);
        CFRelease(made);
    }
    return count;
}
