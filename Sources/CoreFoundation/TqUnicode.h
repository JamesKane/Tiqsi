/* SPDX-License-Identifier: BSD-2-Clause */
/* Unicode's properties, and the rules that read them (docs/lld/unicode-tables.md). A character here is a code
   point; half a pair of surrogates stands for itself. */
#ifndef TQ_UNICODE_H
#define TQ_UNICODE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

/* The order of tools/unicode/make-tables. */
enum { TqCn, TqCc, TqCf, TqCo, TqCs, TqLl, TqLm, TqLo, TqLt, TqLu, TqMc, TqMe, TqMn, TqNd, TqNl, TqNo,
       TqPc, TqPd, TqPe, TqPf, TqPi, TqPo, TqPs, TqSc, TqSk, TqSm, TqSo, TqZl, TqZp, TqZs };
enum { TqClusterOther, TqClusterCR, TqClusterLF, TqClusterControl, TqClusterExtend, TqClusterZWJ,
       TqClusterRegional, TqClusterPrepend, TqClusterSpacing, TqClusterL, TqClusterV, TqClusterT, TqClusterLV,
       TqClusterLVT };
enum { TqIsEmoji = 1, TqIsLinker = 2, TqIsConsonant = 4, TqIsConjunctExtend = 8, TqHasCanonical = 16,
       TqHasCompatible = 32, TqIsCased = 64, TqIsCaseIgnorable = 128 };
enum { TqVirama = 9 }; /* its combining class */

typedef struct {
    uint8_t category, combining, cluster, flags, digit, several;
    int32_t upper, lower, title, fold; /* what is added to the character */
} TqUnicodeRecord;

typedef struct {
    uint32_t character;
    uint16_t canonical, compatible; /* places in the pool */
    uint8_t canonical_length, compatible_length;
} TqDecomposition;

typedef struct {
    uint32_t character;
    uint16_t place;
    uint8_t kind, length;
} TqMapping;

typedef struct {
    uint32_t first, second, composed;
} TqPair;

typedef struct {
    uint16_t from, to;
} TqWidth;

extern const TqUnicodeRecord TqUnicodeRecords[];
extern const uint16_t TqUnicodeStage1[], TqUnicodeStage2[], TqUnicodePool[];
extern const TqDecomposition TqUnicodeDecompositions[];
extern const TqMapping TqUnicodeMappings[];
extern const TqPair TqUnicodePairs[];
extern const TqWidth TqUnicodeWidths[];
extern const uint32_t TqUnicodeDecompositionsCount, TqUnicodeMappingsCount, TqUnicodePairsCount, TqUnicodeWidthsCount;

static inline const TqUnicodeRecord *TqUnicodeOf(uint32_t c) {
    return &TqUnicodeRecords[c < 0x110000 ? TqUnicodeStage2[TqUnicodeStage1[c >> 7] * 128 + (c & 127)] : 0];
}

static inline bool TqIsLetterCategory(unsigned category) { return category >= TqLl && category <= TqLu; }
static inline bool TqIsMarkCategory(unsigned category) { return category >= TqMc && category <= TqMn; }

static inline bool TqIsHigh(uint32_t unit) { return (unit & 0xFC00) == 0xD800; }
static inline bool TqIsLow(uint32_t unit) { return (unit & 0xFC00) == 0xDC00; }
static inline uint32_t TqJoin(uint32_t high, uint32_t low) { return 0x10000 + ((high - 0xD800) << 10) + (low - 0xDC00); }
/* The units of a character, of which there are 1 or 2. */
static inline int TqPutUnits(uint32_t c, uint16_t *units) {
    if (c < 0x10000) {
        units[0] = (uint16_t)c;
        return 1;
    }
    units[0] = (uint16_t)(0xD800 + ((c - 0x10000) >> 10));
    units[1] = (uint16_t)(0xDC00 + ((c - 0x10000) & 0x3FF));
    return 2;
}

/* The longest results of the next two. */
enum { TqLongestDecomposition = 18, TqLongestMapping = 3 };

/* The full decomposition, or the character itself. */
int TqDecompose(uint32_t c, bool compatible, uint32_t *result);
/* What the two compose to, or 0. */
uint32_t TqCompose(uint32_t first, uint32_t second);

typedef enum { TqToUpper, TqToLower, TqToTitle, TqToFolded } TqCaseMapping;
int TqMapCase(uint32_t c, TqCaseMapping mapping, uint32_t *result);
uint32_t TqFoldWidth(uint32_t c);
/* Joins what is before it, and is ignored if marks are (§4 there). */
static inline bool TqIsExtending(uint32_t c) {
    unsigned cluster = c < 0x300 ? TqClusterOther : TqUnicodeOf(c)->cluster;
    return cluster == TqClusterExtend;
}

/* Text of units from which characters are read: a string, or an array. */
typedef uint32_t (*TqUnitAt)(void *text, long index);

/* The character at index, and the length of it in units. A pair is one only from its first unit. */
uint32_t TqCharacterFrom(TqUnitAt at, void *text, long index, long length, int *units);
/* The first unit of the composed character sequence that has the unit at index, and the one after its last.
   Without the spacing marks it is a cluster of the older kind (§6 there). */
void TqClusterAround(TqUnitAt at, void *text, long index, long length, bool spacing, long *start, long *end);

#endif
