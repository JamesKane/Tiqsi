/* SPDX-License-Identifier: BSD-2-Clause */
/* Numbers, dates and measures as texts: the part of the interface over ICU that the formatters use (docs/lld/formatters.md §1).
   Sources/Platform/TqICUFormats.c is behind it. A string that is returned is the caller's to release, and NULL if there is no answer. A
   format is used by one thread at a time. */
#ifndef TQ_FORMAT_DATA_H
#define TQ_FORMAT_DATA_H

#include <CoreFoundation/CoreFoundation.h>

#pragma GCC visibility push(default)

/* ---- Numbers */

typedef struct TqNumberFormat TqNumberFormat;
/* The style as NSNumberFormatterStyle. NULL if the locale has none of the style. */
TqNumberFormat *TqNumberFormatOpen(const char *locale, int style);
void TqNumberFormatClose(TqNumberFormat *format);

/* A pattern of UTS 35, with one for negative numbers after a semicolon. */
CFStringRef TqNumberFormatCopyPattern(TqNumberFormat *format);
bool TqNumberFormatSetPattern(TqNumberFormat *format, CFStringRef pattern);

typedef enum {
    TqNumberGroups, TqNumberPointAlways, TqNumberMostWhole, TqNumberLeastWhole, TqNumberMostFraction, TqNumberLeastFraction, TqNumberGroupSize,
    TqNumberOtherGroupSize, TqNumberRounding, TqNumberWidth, TqNumberPadPlace, TqNumberSignificant, TqNumberLeastSignificant, TqNumberMostSignificant,
    TqNumberMultiplier, TqNumberLenient,
} TqNumberSetting;
long TqNumberFormatGet(TqNumberFormat *format, TqNumberSetting setting);
void TqNumberFormatSet(TqNumberFormat *format, TqNumberSetting setting, long value);
double TqNumberFormatIncrement(TqNumberFormat *format);
void TqNumberFormatSetIncrement(TqNumberFormat *format, double increment);

typedef enum {
    TqNumberPositivePrefix, TqNumberPositiveSuffix, TqNumberNegativePrefix, TqNumberNegativeSuffix, TqNumberPad, TqNumberCurrencyCode,
    /* symbols */
    TqNumberPoint, TqNumberGroup, TqNumberPercent, TqNumberPerMill, TqNumberMinus, TqNumberPlus, TqNumberExponent, TqNumberInfinity, TqNumberNaN,
    TqNumberCurrencySymbol, TqNumberInternationalSymbol, TqNumberCurrencyPoint, TqNumberCurrencyGroup,
} TqNumberText;
CFStringRef TqNumberFormatCopyText(TqNumberFormat *format, TqNumberText which);
void TqNumberFormatSetText(TqNumberFormat *format, TqNumberText which, CFStringRef text);

CFStringRef TqNumberFormatCopyReal(TqNumberFormat *format, double number);
CFStringRef TqNumberFormatCopyWhole(TqNumberFormat *format, int64_t number);
/* The number in ASCII, of any length. */
CFStringRef TqNumberFormatCopyDigits(TqNumberFormat *format, const char *digits);
/* From *place on, which is then behind what was read. */
bool TqNumberFormatReadReal(TqNumberFormat *format, const UniChar *text, CFIndex length, CFIndex *place, double *number);
bool TqNumberFormatReadWhole(TqNumberFormat *format, const UniChar *text, CFIndex length, CFIndex *place, int64_t *number);

/* ---- Dates */

typedef struct TqDateFormat TqDateFormat;
/* The styles as NSDateFormatterStyle. */
TqDateFormat *TqDateFormatOpen(const char *locale, const char *zone, int date_style, int time_style);
void TqDateFormatClose(TqDateFormat *format);
CFStringRef TqDateFormatCopyPattern(TqDateFormat *format);
void TqDateFormatSetPattern(TqDateFormat *format, CFStringRef pattern);
void TqDateFormatSetWeeks(TqDateFormat *format, int first_weekday, int least_days);
void TqDateFormatSetLenient(TqDateFormat *format, bool lenient);
/* The first day of Gregory's calendar, and the first of the hundred years that two digits may mean. */
void TqDateFormatSetChange(TqDateFormat *format, CFAbsoluteTime time);
CFAbsoluteTime TqDateFormatChange(TqDateFormat *format);
void TqDateFormatSetTwoDigitStart(TqDateFormat *format, CFAbsoluteTime time);
CFAbsoluteTime TqDateFormatTwoDigitStart(TqDateFormat *format);
/* By TqDataSymbols of TqLocaleData.h. */
CFArrayRef TqDateFormatCopySymbols(TqDateFormat *format, int symbols);
void TqDateFormatSetSymbols(TqDateFormat *format, int symbols, CFArrayRef texts);
CFStringRef TqDateFormatCopy(TqDateFormat *format, CFAbsoluteTime time);
/* What the text does not say is as in the time that *result has. */
bool TqDateFormatRead(TqDateFormat *format, const UniChar *text, CFIndex length, CFIndex *place, CFAbsoluteTime *result);
/* Today, Yesterday and so on, or NULL if there is no word for a day so far off. */
CFStringRef TqDataCopyRelativeDay(const char *locale, int days);
/* The pattern of a locale for the fields of a template. */
CFStringRef TqDataCopyPatternOfTemplate(const char *locale, CFStringRef template);
/* How a date and a time are put together: a pattern with {1} for the date and {0} for the time. */
CFStringRef TqDataCopyJoin(const char *locale, int date_style);

/* ---- Measures */

typedef enum { TqMeasureShort = 1, TqMeasureMedium, TqMeasureLong } TqMeasureWidth; /* as NSFormattingUnitStyle */
/* The number with its unit, whose name is CLDR's, as kilometer-per-hour. The range is of the number. NULL if the unit is not known. */
CFStringRef TqDataCopyMeasure(const char *locale, const char *unit, TqMeasureWidth width, double number, int most_fraction, CFRange *range);
/* zero, one, two, few, many or other. */
CFStringRef TqDataCopyPlural(const char *locale, double number);

#pragma GCC visibility pop
#endif
