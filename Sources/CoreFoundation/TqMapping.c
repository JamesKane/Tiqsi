/* SPDX-License-Identifier: BSD-2-Clause */
/* Normal forms, case and folding of whole strings (docs/lld/unicode-tables.md §4), and the numbers in them
   (docs/lld/string-storage.md §8). */
#include <locale.h>
#include <math.h>
#include <stdlib.h>
#if defined(__APPLE__) || defined(__FreeBSD__)
#include <xlocale.h>
#endif

#include "TqText.h"

/* Characters whose marks are put in order when the next letter comes. */
typedef struct {
    uint32_t *characters;
    int count, capacity;
    uint32_t inside[64];
} Run;

static void end_run(Run *run) {
    if (run->characters != run->inside)
        free(run->characters);
}

static void add(Run *run, uint32_t c) {
    if (run->count == run->capacity) {
        bool inside = run->characters == run->inside;
        uint32_t *moved = realloc(inside ? NULL : run->characters, (size_t)run->capacity * 2 * sizeof c);
        if (!moved)
            TqFail("no memory for %d marks", run->capacity);
        if (inside)
            memcpy(moved, run->inside, sizeof run->inside);
        run->characters = moved;
        run->capacity *= 2;
    }
    int class = c < 0x300 ? 0 : TqUnicodeOf(c)->combining, i = run->count++;
    for (; class && i > 0 && TqUnicodeOf(run->characters[i - 1])->combining > class; i--)
        run->characters[i] = run->characters[i - 1];
    run->characters[i] = c;
}

static void compose(Run *run) {
    int kept = 1, last_class = 0;
    if (run->count < 2 || TqUnicodeOf(run->characters[0])->combining)
        return;
    for (int i = 1; i < run->count; i++) {
        uint32_t c = run->characters[i];
        int class = TqUnicodeOf(c)->combining;
        uint32_t both = kept == 1 || last_class < class ? TqCompose(run->characters[0], c) : 0;
        if (both) {
            run->characters[0] = both;
        } else {
            run->characters[kept++] = c;
            last_class = class;
        }
    }
    run->count = kept;
}

static void put_run(TqUnits *text, Run *run) {
    for (int i = 0; i < run->count; i++)
        TqUnitsPut(text, run->characters[i]);
    run->count = 0;
}

static bool is_kept_in_paths(uint32_t c) {
    return (c >= 0x2000 && c < 0x3000) || (c >= 0xF900 && c < 0xFB00) || (c >= 0x2F800 && c < 0x2FB00);
}

void TqNormalize(TqUnits *text, TqReader *reader, TqNormalForm form) {
    __attribute__((cleanup(end_run))) Run run = {.capacity = 64};
    run.characters = run.inside;
    bool composed = form == TqFormC || form == TqFormKC;
    for (CFIndex index = 0; index < reader->length;) {
        int units;
        uint32_t parts[TqLongestDecomposition];
        uint32_t c = TqReadCharacter(reader, index, reader->length, &units);
        index += units;
        int count = 1;
        if (form == TqFormPath && is_kept_in_paths(c))
            parts[0] = c;
        else
            count = TqDecompose(c, form == TqFormKD || form == TqFormKC, parts);
        for (int i = 0; i < count; i++) {
            bool letter = parts[i] < 0x300 || !TqUnicodeOf(parts[i])->combining;
            if (letter && run.count) {
                if (composed) {
                    compose(&run);
                    /* A letter may join the letter before it, if nothing is between. */
                    uint32_t both = run.count == 1 ? TqCompose(run.characters[0], parts[i]) : 0;
                    if (both) {
                        run.characters[0] = both;
                        continue;
                    }
                }
                put_run(text, &run);
            }
            add(&run, parts[i]);
        }
    }
    if (composed)
        compose(&run);
    put_run(text, &run);
}

/* A sigma is final after a cased letter and not before one. */
static bool is_final_sigma(TqReader *reader, CFIndex index) {
    bool before = false;
    int units;
    for (CFIndex i = index - 1; i >= 0; i--) {
        uint32_t c = TqRead(reader, i);
        if (TqIsLow(c) && i > 0 && TqIsHigh(TqRead(reader, i - 1)))
            c = TqJoin(TqRead(reader, --i), c);
        unsigned flags = TqUnicodeOf(c)->flags;
        if (!(flags & TqIsCaseIgnorable)) {
            before = flags & TqIsCased;
            break;
        }
    }
    if (!before)
        return false;
    for (CFIndex i = index + 1; i < reader->length; i += units) {
        unsigned flags = TqUnicodeOf(TqReadCharacter(reader, i, reader->length, &units))->flags;
        if (!(flags & TqIsCaseIgnorable))
            return !(flags & TqIsCased);
    }
    return true;
}

void TqChangeCase(TqUnits *text, TqReader *reader, TqCaseMapping mapping) {
    bool in_word = false;
    int units;
    for (CFIndex index = 0; index < reader->length; index += units) {
        uint32_t c = TqReadCharacter(reader, index, reader->length, &units), result[TqLongestMapping];
        TqCaseMapping now = mapping == TqToTitle && in_word ? TqToLower : mapping;
        if (mapping == TqToTitle) {
            const TqUnicodeRecord *record = TqUnicodeOf(c);
            if (!(in_word && (TqIsMarkCategory(record->category) || c == '\'' || c == 0x2019 || c == 0xAD)))
                in_word = record->flags & TqIsCased;
        }
        if (now == TqToLower && c == 0x3A3 && is_final_sigma(reader, index)) {
            TqUnitsPut(text, 0x3C2);
            continue;
        }
        int count = TqMapCase(c, now, result);
        for (int i = 0; i < count; i++)
            TqUnitsPut(text, result[i]);
    }
}

void TqFold(TqUnits *text, TqReader *reader, CFOptionFlags options) {
    TQ_UNITS(plain);
    TqReader decomposed;
    CFStringRef made = NULL;
    if (options & TqDiacriticInsensitive) {
        TqNormalize(&plain, reader, TqFormD);
        made = TqStringCreateText(NULL, &plain);
        TqReaderOpen(&decomposed, made);
        reader = &decomposed;
        plain.length = 0;
    }
    int units;
    for (CFIndex index = 0; index < reader->length; index += units) {
        uint32_t c = TqReadCharacter(reader, index, reader->length, &units), result[TqLongestMapping];
        if (options & TqDiacriticInsensitive && c >= 0x300 && TqIsExtending(c)
            && TqIsMarkCategory(TqUnicodeOf(c)->category))
            continue;
        result[0] = options & TqWidthInsensitive ? TqFoldWidth(c) : c;
        int count = options & TqCaseInsensitive ? TqMapCase(result[0], TqToFolded, result) : 1;
        for (int i = 0; i < count; i++)
            if (!(options & TqDiacriticInsensitive && result[i] >= 0x300 && TqIsExtending(result[i])))
                TqUnitsPut(options & TqDiacriticInsensitive ? &plain : text, result[i]);
    }
    if (made) {
        CFRelease(made);
        made = TqStringCreateText(NULL, &plain); /* Hangul was decomposed too */
        TqReaderOpen(&decomposed, made);
        TqNormalize(text, &decomposed, TqFormC);
        CFRelease(made);
    }
}

CFRange TqClusterRange(CFStringRef string, CFIndex index, bool spacing) {
    TqReader reader;
    TqReaderOpen(&reader, string);
    long start, end;
    TqClusterAround(TqReadUnit, &reader, index, reader.length, spacing, &start, &end);
    return CFRangeMake(start, end - start);
}

/* ---- Numbers */

static CFIndex after_space(TqReader *reader) {
    CFIndex index = 0;
    for (; index < reader->length; index++) {
        UniChar c = TqRead(reader, index);
        if (!(c == ' ' || (c >= 9 && c <= 13) || c == 0x85 || (c >= 0xA0 && TqUnicodeOf(c)->category >= TqZl)))
            break;
    }
    return index;
}

int64_t TqStringInteger(CFStringRef string, int64_t least, int64_t most) {
    TqReader reader;
    TqReaderOpen(&reader, string);
    CFIndex index = after_space(&reader);
    bool negative = false;
    if (index < reader.length && (TqRead(&reader, index) == '-' || TqRead(&reader, index) == '+'))
        negative = TqRead(&reader, index++) == '-';
    uint64_t limit = negative ? -(uint64_t)least : (uint64_t)most, value = 0;
    int units;
    for (; index < reader.length; index += units) {
        uint32_t c = TqReadCharacter(&reader, index, reader.length, &units);
        unsigned digit = c < 0x80 ? c - '0' : TqUnicodeOf(c)->digit;
        if (digit > 9)
            break;
        value = value > (limit - digit) / 10 ? limit : value * 10 + digit;
    }
    return (int64_t)(negative ? -value : value);
}

locale_t TqCLocale(void) {
    static locale_t locale;
    locale_t found = __atomic_load_n(&locale, __ATOMIC_ACQUIRE);
    if (!found) {
        locale_t made = newlocale(LC_ALL_MASK, "C", (locale_t)0);
        if (__atomic_compare_exchange_n(&locale, &found, made, false, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE))
            found = made;
        else
            freelocale(made);
    }
    return found;
}

double TqStringDouble(CFStringRef string) {
    TqReader reader;
    TqReaderOpen(&reader, string);
    CFIndex index = after_space(&reader), length = 0;
    char small[128], *text = reader.length - index < (CFIndex)sizeof small ? small : malloc((size_t)(reader.length - index) + 1);
    if (!text)
        TqFail("no memory for a number");
#define NEXT (index < reader.length ? TqRead(&reader, index) : 0)
    if (NEXT == '-' || NEXT == '+')
        text[length++] = (char)TqRead(&reader, index++);
    CFIndex digits = 0;
    for (; NEXT >= '0' && NEXT <= '9'; index++, digits++)
        text[length++] = (char)NEXT;
    if (NEXT == '.')
        for (text[length++] = '.', index++; NEXT >= '0' && NEXT <= '9'; index++, digits++)
            text[length++] = (char)NEXT;
    if (digits && (NEXT == 'e' || NEXT == 'E')) {
        CFIndex kept = length;
        text[length++] = 'e';
        index++;
        if (NEXT == '-' || NEXT == '+')
            text[length++] = (char)TqRead(&reader, index++);
        if (!(NEXT >= '0' && NEXT <= '9'))
            length = kept;
        else
            for (; NEXT >= '0' && NEXT <= '9'; index++)
                text[length++] = (char)NEXT;
    }
#undef NEXT
    text[length] = 0;
    double value = digits ? strtod_l(text, NULL, TqCLocale()) : 0;
    if (text != small)
        free(text);
    return value;
}

bool TqStringBoolean(CFStringRef string) {
    TqReader reader;
    TqReaderOpen(&reader, string);
    CFIndex index = after_space(&reader);
    if (index < reader.length && (TqRead(&reader, index) == '-' || TqRead(&reader, index) == '+'))
        index++;
    while (index < reader.length && TqRead(&reader, index) == '0')
        index++;
    if (index == reader.length)
        return false;
    UniChar c = TqRead(&reader, index);
    return c == 'Y' || c == 'y' || c == 'T' || c == 't' || (c >= '1' && c <= '9');
}

int TqDigitOf(uint32_t character) {
    if (character < 0x80)
        return character >= '0' && character <= '9' ? (int)character - '0' : -1;
    int digit = TqUnicodeOf(character)->digit;
    return digit <= 9 ? digit : -1;
}
double TqRealFrom(const char *text) { return strtod_l(text, NULL, TqCLocale()); }
