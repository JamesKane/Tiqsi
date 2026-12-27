/* SPDX-License-Identifier: BSD-2-Clause */
/* What the functions of strings use of each other (docs/lld/string-storage.md). */
#ifndef TQ_TEXT_H
#define TQ_TEXT_H

#include <locale.h>
#include <stdarg.h>
#include <string.h>
#if defined(__APPLE__) || defined(__FreeBSD__)
#include <xlocale.h>
#endif

#include "TqInternal.h"
#include "TqUnicode.h"

/* ---- Reading any string (§4 there) */

enum { TqReaderSize = 64 };

typedef struct {
    TqCharacters direct;
    CFStringRef string;
    CFIndex length, start, held; /* the buffer has the units from start on */
    bool ours;
    UniChar buffer[TqReaderSize];
} TqReader;

/* The reader is not copied: direct may point into it. */
void TqReaderOpen(TqReader *reader, CFStringRef string);
UniChar TqReaderFill(TqReader *reader, CFIndex index);

static inline UniChar TqRead(TqReader *reader, CFIndex index) {
    if (reader->ours)
        return TqCharacterAt(&reader->direct, index);
    if (index >= reader->start && index < reader->start + reader->held)
        return reader->buffer[index - reader->start];
    return TqReaderFill(reader, index);
}

/* A TqUnitAt whose text is a reader. */
uint32_t TqReadUnit(void *reader, long index);

static inline uint32_t TqReadCharacter(TqReader *reader, CFIndex index, CFIndex end, int *units) {
    uint32_t c = TqRead(reader, index);
    if (!TqIsHigh(c)) {
        *units = 1;
        return c;
    }
    return TqCharacterFrom(TqReadUnit, reader, index, end, units);
}

void TqReadUnits(TqReader *reader, CFRange range, UniChar *units);

/* ---- Text that is being made */

typedef struct {
    UniChar *units;
    CFIndex length, capacity;
    UniChar inside[TqReaderSize];
} TqUnits;

#define TQ_UNITS(NAME) __attribute__((cleanup(TqUnitsEnd))) TqUnits NAME; TqUnitsBegin(&NAME)
void TqUnitsBegin(TqUnits *text);
void TqUnitsEnd(TqUnits *text);
/* Room for more units after the last, which the caller fills and counts. */
UniChar *TqUnitsRoom(TqUnits *text, CFIndex count);
void TqUnitsPut(TqUnits *text, uint32_t character);
void TqUnitsPutRange(TqUnits *text, TqReader *reader, CFRange range);

/* ---- Making strings. The caller releases them. */

CFStringRef TqStringCreateUnits(CFAllocatorRef allocator, const UniChar *units, CFIndex length);
CFStringRef TqStringCreateRange(CFAllocatorRef allocator, TqReader *reader, CFRange range);
static inline CFStringRef TqStringCreateText(CFAllocatorRef allocator, const TqUnits *text) {
    return TqStringCreateUnits(allocator, text->units, text->length);
}

/* What frees the characters of a string or the bytes of data that are not copied. */
typedef struct {
    CFAllocatorRef allocator;               /* kCFAllocatorNull frees nothing */
    void (^block)(void *bytes, unsigned long length); /* if there is one, it does it */
} TqDeallocator;
void TqDeallocatorKeep(TqDeallocator *deallocator);
void TqDeallocatorRun(TqDeallocator *deallocator, void *bytes, unsigned long length);
/* The bytes are ASCII if units is false. */
CFStringRef TqStringCreateOuter(CFAllocatorRef allocator, const void *characters, CFIndex length, bool units,
                                TqDeallocator deallocator);

CFMutableStringRef TqMutableStringCreate(CFAllocatorRef allocator, CFIndex capacity);
bool TqStringIsOurMutable(CFTypeRef string);
/* The one change of a mutable string of ours. */
void TqMutableStringReplace(CFMutableStringRef string, CFRange range, CFStringRef replacement);
/* Of any mutable string. A string that is not mutable is left as it is. */
void TqStringReplace(CFMutableStringRef string, CFRange range, CFStringRef replacement);
void TqStringAppendText(CFMutableStringRef string, const TqUnits *text);

/* ---- Raising */

_Noreturn void TqRaiseRange(CFTypeRef receiver, const char *method);
_Noreturn void TqRaiseNil(CFTypeRef receiver, const char *method);
#define TQ_CHECK_NIL(ARGUMENT) do { if (!(ARGUMENT)) TqRaiseNil((CFTypeRef)self, sel_getName(_cmd)); } while (0)
#define TQ_CHECK_RANGE(RANGE, LENGTH)                                                               \
    do {                                                                                            \
        if ((RANGE).location > (LENGTH) || (RANGE).length > (LENGTH) - (RANGE).location)            \
            TqRaiseRange((CFTypeRef)self, sel_getName(_cmd));                                       \
    } while (0)

/* ---- Encodings (docs/lld/encodings.md) */

typedef enum { TqConverted, TqNoRoom, TqNotConvertible } TqConversionEnd;

typedef struct {
    CFIndex read, written;
    TqConversionEnd end;
} TqConversion;

typedef enum { TqLossNone, TqLossByte, TqLossTable } TqLoss;

bool TqEncodingIsKnown(CFStringEncoding encoding);
/* The units of range in an encoding with its order of bytes. With bytes NULL it counts. */
TqConversion TqEncode(TqReader *reader, CFRange range, CFStringEncoding encoding, TqLoss loss, uint8_t loss_byte,
                      uint8_t *bytes, CFIndex size);
/* NULL if they cannot be converted. If marked, a byte-order mark is obeyed and removed. */
typedef enum { TqMarkIsText, TqMarkIsObeyed } TqByteOrderMark;
CFStringRef TqDecode(CFAllocatorRef allocator, const uint8_t *bytes, CFIndex size, CFStringEncoding encoding,
                     TqByteOrderMark mark);
/* The mark that comes before text in this encoding, of 0, 2 or 4 bytes. */
int TqByteOrderMarkOf(CFStringEncoding encoding, uint8_t mark[4]);
bool TqEncodingExtendsASCII(CFStringEncoding encoding);
CFStringEncoding TqEncodingFromNS(unsigned long encoding);
/* A zero-terminated copy, which malloc allocated, or NULL. */
char *TqCopyCString(CFStringRef string, CFStringEncoding encoding);

/* ---- Comparing and searching (docs/lld/string-storage.md §6) */

enum { TqCaseInsensitive = 1, TqLiteral = 2, TqBackwards = 4, TqAnchored = 8, TqNumeric = 64,
       TqDiacriticInsensitive = 128, TqWidthInsensitive = 256, TqForcedOrdering = 512,
       TqTurkic = 1 << 20 }; /* I is the capital of a letter without a dot, if case is ignored */

bool TqStringsAreEqual(CFStringRef a, CFStringRef b);
CFHashCode TqStringHash(CFStringRef string);
/* Comparing takes as much of the range as there is, as on a Mac. */
static inline CFRange TqClampRange(CFRange range, CFIndex length) {
    CFIndex start = range.location < 0 || range.location > length ? length : range.location;
    return CFRangeMake(start, range.length < 0 || range.length > length - start ? length - start : range.length);
}
CFComparisonResult TqStringCompare(CFStringRef a, CFRange range, CFStringRef b, CFOptionFlags options);
/* The location is kCFNotFound if there is none. */
CFRange TqStringFind(CFStringRef string, CFStringRef wanted, CFRange range, CFOptionFlags options);
bool TqStringHasEnd(CFStringRef string, CFStringRef part, bool at_end);
CFIndex TqReplaceAll(CFMutableStringRef string, CFStringRef wanted, CFStringRef replacement, CFRange range,
                     CFOptionFlags options);

/* ---- Mapping (docs/lld/unicode-tables.md §4) */

/* TqFormPath is D as the names of files on a Mac have it, which leaves some blocks as they are. */
typedef enum { TqFormD, TqFormKD, TqFormC, TqFormKC, TqFormPath } TqNormalForm;
void TqNormalize(TqUnits *text, TqReader *reader, TqNormalForm form);
void TqChangeCase(TqUnits *text, TqReader *reader, TqCaseMapping mapping);
void TqFold(TqUnits *text, TqReader *reader, CFOptionFlags options);
CFRange TqClusterRange(CFStringRef string, CFIndex index, bool spacing);

/* ---- Numbers in strings (docs/lld/string-storage.md §8) */

int64_t TqStringInteger(CFStringRef string, int64_t least, int64_t most);
double TqStringDouble(CFStringRef string);
bool TqStringBoolean(CFStringRef string);
/* The C library's locale "C", whatever locale a program has set. */
locale_t TqCLocale(void);

/* ---- Formats (docs/lld/format-strings.md) */

/* As a locale: objects are asked for description. Otherwise, also with no locale, for descriptionWithLocale: if they
   have it. */
extern const char TqPlainDescriptions;

/* A format whose words follow a number: a new string with the rules of an entry of a .stringsdict (docs/lld/format-strings.md §10). Raises if the entry is none.
   Retained. */
CFStringRef TqCreatePluralFormat(CFDictionaryRef entry);
TQ_SHARED void TqFormat(CFMutableStringRef result, CFStringRef format, CFTypeRef locale, va_list arguments);
CFStringRef TqCreateWithFormat(CFAllocatorRef allocator, CFTypeRef locale, CFStringRef format, va_list arguments);

/* Messages for any string. */
void TqSendGetCharacters(CFTypeRef string, CFRange range, UniChar *units);
void TqSendReplace(CFMutableStringRef string, CFRange range, CFStringRef replacement);
bool TqIsMutableString(CFTypeRef string);

#endif
