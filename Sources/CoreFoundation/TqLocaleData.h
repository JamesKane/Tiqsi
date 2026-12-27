/* SPDX-License-Identifier: BSD-2-Clause */
/* What is known of locales, calendars and languages: the interface over ICU (docs/lld/locale-seam.md §1).
   Sources/Platform/TqICU.c is behind it. A string that is returned is the caller's to release, and NULL if there is
   no answer. Identifiers and names are ASCII. */
#ifndef TQ_LOCALE_DATA_H
#define TQ_LOCALE_DATA_H

#include <CoreFoundation/CoreFoundation.h>

enum { TqLongestIdentifier = 157 };

/* ---- Identifiers */

typedef enum { TqPartLanguage, TqPartScript, TqPartRegion, TqPartVariant } TqLocalePart;
/* An empty text if the identifier has none. */
void TqDataPart(const char *identifier, TqLocalePart part, char *text, size_t size);
bool TqDataKeyword(const char *identifier, const char *key, char *value, size_t size);
void TqDataKeywords(const char *identifier, void (*take)(const char *key, const char *value, void *info), void *info);
/* Changes the identifier in place. */
void TqDataSetKeyword(char *identifier, size_t size, const char *key, const char *value);
void TqDataAddKeywords(char *identifier, size_t size, const char *keywords);
/* The keywords, from their @ on, that a variant stands for. */
bool TqDataVariantKeywords(const char *identifier, char *keywords, size_t size);
void TqDataLikely(const char *identifier, char *result, size_t size);

typedef enum { TqListLocales, TqListLanguages, TqListRegions, TqListCurrencies, TqListCommonCurrencies, TqListZones } TqDataList;
CFArrayRef TqDataCopyList(TqDataList list);
uint32_t TqDataWindowsCode(const char *identifier);
bool TqDataFromWindowsCode(uint32_t code, char *identifier, size_t size);
/* As CFLocaleLanguageDirection. */
int TqDataDirection(const char *language, bool of_lines);

/* ---- What a locale has */

typedef enum {
    TqNameLocale, TqNameLanguage, TqNameScript, TqNameRegion, TqNameVariant, /* of a part, or of an identifier */
    TqNameKeyword,                                                           /* of a value of a keyword */
    TqNameCurrency, TqNameCurrencySymbol,
} TqDataName;
/* NULL if there is only the code itself. The keyword is NULL but for TqNameKeyword. */
CFStringRef TqDataCopyName(const char *locale, TqDataName name, const char *keyword, const char *value);

typedef struct {
    UniChar zero;                 /* the first of ten digits, one after the other */
    UniChar decimal[8], group[8], minus[8], plus[8], exponent[8], infinity[8], nan[8]; /* each ends with a 0 */
    int first_group, other_groups; /* 0 is none */
    int least_grouped;             /* so many digits must be before the first separator */
} TqNumberSymbols;
void TqDataNumberSymbols(const char *locale, TqNumberSymbols *symbols);

typedef enum { TqQuoteBegin, TqQuoteEnd, TqOtherQuoteBegin, TqOtherQuoteEnd } TqDataQuote;
CFStringRef TqDataCopyQuote(const char *locale, TqDataQuote quote);
/* 0 metric, 1 of the United States, 2 of the United Kingdom. */
int TqDataMeasures(const char *locale);
bool TqDataCurrency(const char *locale, char code[4]);
CFCharacterSetRef TqDataCopyLetters(const char *locale);
/* The calendar of a region, in the names of NSCalendarIdentifier. */
void TqDataCalendar(const char *locale, char *name, size_t size);

/* ---- Text */

/* A collator is used by one thread at a time. */
typedef struct TqCollator TqCollator;
TqCollator *TqCollatorOpen(const char *locale);
void TqCollatorClose(TqCollator *collator);
typedef enum { TqLevelPrimary, TqLevelSecondary, TqLevelTertiary } TqCollationLevel;
int TqCollate(TqCollator *collator, TqCollationLevel level, bool with_case, bool digits_by_value, const UniChar *a, CFIndex a_length,
              const UniChar *b, CFIndex b_length);

typedef enum { TqLocaleLower, TqLocaleUpper, TqLocaleTitle } TqLocaleCase;
CFStringRef TqDataCopyInCase(const char *locale, TqLocaleCase to, const UniChar *text, CFIndex length);

/* The text is not copied. */
typedef struct TqBreaker TqBreaker;
typedef enum { TqBreakWords, TqBreakSentences, TqBreakLines } TqBreakKind;
TqBreaker *TqBreakerOpen(const char *locale, TqBreakKind kind, const UniChar *text, CFIndex length);
void TqBreakerClose(TqBreaker *breaker);
/* The first place to break after index, or -1. */
CFIndex TqBreakAfter(TqBreaker *breaker, CFIndex index);
/* The last at or before index, which is where a piece begins. */
CFIndex TqBreakAt(TqBreaker *breaker, CFIndex index);
/* Whether the piece before the place that was found last is a word: letters, numbers or ideographs. */
bool TqBreakIsWord(TqBreaker *breaker);

/* False if there is no transform of this name. The text and the range are changed. */
bool TqDataTransform(CFStringRef name, bool reverse, CFMutableStringRef text, CFRange *range);

/* ---- Time */

typedef enum { TqZoneStandard, TqZoneShortStandard, TqZoneDaylight, TqZoneShortDaylight, TqZoneGeneric, TqZoneShortGeneric } TqZoneName;
CFStringRef TqDataCopyZoneName(const char *locale, const char *zone, TqZoneName name, CFAbsoluteTime time);
/* A date in full, as in Monday, January 1, 2001 at 12:00:00 AM Greenwich Mean Time. */
CFStringRef TqDataCopyFullDate(const char *locale, const char *zone, CFAbsoluteTime time);

typedef struct {
    long day;                                     /* since 1 January 2001 */
    int era, year, extended, month, date, day_of_year; /* the month and the days from 1; extended counts without eras */
    bool leap;
} TqDataDay;
/* A calendar is used by one thread at a time. */
typedef struct TqDataCalendarOpen TqDataCalendarOpen;
TqDataCalendarOpen *TqDataCalendarMake(const char *identifier);
void TqDataCalendarClose(TqDataCalendarOpen *calendar);
void TqDataDayFrom(TqDataCalendarOpen *calendar, long day, TqDataDay *result);
/* From era, year, month, leap and date, of which month and date may be out of range; or from extended, if era is -1. */
long TqDataDayOf(TqDataCalendarOpen *calendar, const TqDataDay *parts);
long TqDataAddMonths(TqDataCalendarOpen *calendar, long day, long months);
long TqDataAddYears(TqDataCalendarOpen *calendar, long day, long years);
typedef enum { TqLimitLeastMost, TqLimitMost, TqLimitLeast } TqDataLimit;
typedef enum { TqFieldEra, TqFieldYear, TqFieldMonth, TqFieldDate, TqFieldWeekOfYear, TqFieldWeekOfMonth } TqDataField;
int TqDataFieldLimit(TqDataCalendarOpen *calendar, TqDataField field, TqDataLimit limit);

/* What weeks are in a region. */
void TqDataWeeks(const char *locale, int *first_weekday, int *least_days, int *weekend_first, int *weekend_last);
/* The names of months, days and so on, in a list, or NULL. */
typedef enum {
    TqSymbolsEras, TqSymbolsLongEras, TqSymbolsMonths, TqSymbolsShortMonths, TqSymbolsVeryShortMonths, TqSymbolsAloneMonths,
    TqSymbolsShortAloneMonths, TqSymbolsVeryShortAloneMonths, TqSymbolsWeekdays, TqSymbolsShortWeekdays, TqSymbolsVeryShortWeekdays,
    TqSymbolsAloneWeekdays, TqSymbolsShortAloneWeekdays, TqSymbolsVeryShortAloneWeekdays, TqSymbolsQuarters, TqSymbolsShortQuarters,
    TqSymbolsAloneQuarters, TqSymbolsShortAloneQuarters, TqSymbolsHalfDays,
} TqDataSymbols;
CFArrayRef TqDataCopySymbols(const char *locale, const char *calendar, TqDataSymbols symbols);
CFStringRef TqDataCopyVersionOfZones(void);

/* ---- Hosts */

/* The host, which is UTF-8, by UTS 46 and in Punycode. The length of the result, or 0 if it has no such form. */
__attribute__((visibility("default"))) int TqDataHostInASCII(const char *host, long length, char *result, int room);
/* The other way: Punycode as the characters that it stands for, in UTF-8. */
__attribute__((visibility("default"))) int TqDataHostInUnicode(const char *host, long length, char *result, int room);

#endif
