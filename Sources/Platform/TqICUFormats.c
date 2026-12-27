/* SPDX-License-Identifier: BSD-2-Clause */
/* ICU behind TqFormatData.h (docs/lld/formatters.md §1). */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <unicode/ucal.h>
#include <unicode/uclean.h>
#include <unicode/udat.h>
#include <unicode/udatpg.h>
#include <unicode/uloc.h>
#include <unicode/unum.h>
#include <unicode/unumberformatter.h>
#include <unicode/upluralrules.h>
#include <unicode/ustring.h>

#include "TqFormatData.h"
#include "TqLocaleData.h"

enum { Room = 512 };
#define LENGTH(ARRAY) ((int)(sizeof(ARRAY) / sizeof *(ARRAY)))

static CFStringRef text_of(const UChar *text, int32_t length) { return CFStringCreateWithCharacters(NULL, (const UniChar *)text, length); }

/* The characters of a string for as long as the block runs. */
typedef struct {
    UChar room[256], *all;
    int32_t length;
} Wide;
static void widen(Wide *wide, CFStringRef text) {
    CFIndex length = text ? CFStringGetLength(text) : 0;
    wide->length = length > INT32_MAX / 4 ? 0 : (int32_t)length;
    wide->all = wide->length < LENGTH(wide->room) ? wide->room : malloc(((size_t)wide->length + 1) * sizeof(UChar));
    if (!wide->all)
        wide->all = wide->room, wide->length = 0;
    if (wide->length)
        CFStringGetCharacters(text, CFRangeMake(0, wide->length), (UniChar *)wide->all);
    wide->all[wide->length] = 0;
}
static void narrow(Wide *wide) {
    if (wide->all != wide->room)
        free(wide->all);
}
/* The text that CALL writes into (text, room): twice if the first room is too small. */
#define COPY(RESULT, CALL)                                                                          \
    do {                                                                                            \
        UChar small_[Room], *text = small_;                                                         \
        int32_t room = Room;                                                                        \
        UErrorCode error = U_ZERO_ERROR;                                                            \
        int32_t length_ = CALL;                                                                     \
        if (error == U_BUFFER_OVERFLOW_ERROR && (text = malloc(((size_t)length_ + 1) * sizeof(UChar)))) { \
            error = U_ZERO_ERROR;                                                                   \
            room = length_ + 1;                                                                     \
            length_ = CALL;                                                                         \
        }                                                                                           \
        RESULT = text && U_SUCCESS(error) ? text_of(text, length_) : NULL;                          \
        if (text != small_)                                                                         \
            free(text);                                                                             \
    } while (0)

/* ---- Numbers */

#define NUMBER ((UNumberFormat *)format)

TqNumberFormat *TqNumberFormatOpen(const char *locale, int style) {
    static const UNumberFormatStyle styles[] = {
        UNUM_DECIMAL, UNUM_DECIMAL, UNUM_CURRENCY, UNUM_PERCENT, UNUM_SCIENTIFIC, UNUM_SPELLOUT, UNUM_ORDINAL, UNUM_DURATION, UNUM_CURRENCY_ISO,
        UNUM_CURRENCY_PLURAL, UNUM_CURRENCY_ACCOUNTING};
    UErrorCode error = U_ZERO_ERROR;
    UNumberFormat *format = unum_open(style >= 0 && style < LENGTH(styles) ? styles[style] : UNUM_DECIMAL, NULL, 0, locale, NULL, &error);
    if (U_FAILURE(error)) {
        unum_close(format);
        return NULL;
    }
    if (!style) {
        unum_applyPattern(format, false, u"#", 1, NULL, &error);
        unum_setAttribute(format, UNUM_MAX_INTEGER_DIGITS, 42);
        unum_setAttribute(format, UNUM_MIN_INTEGER_DIGITS, 1);
        unum_setAttribute(format, UNUM_MAX_FRACTION_DIGITS, 0);
    }
    return (TqNumberFormat *)format;
}
void TqNumberFormatClose(TqNumberFormat *format) {
    if (format)
        unum_close(NUMBER);
}

CFStringRef TqNumberFormatCopyPattern(TqNumberFormat *format) {
    CFStringRef result;
    COPY(result, unum_toPattern(NUMBER, false, text, room, &error));
    return result;
}
bool TqNumberFormatSetPattern(TqNumberFormat *format, CFStringRef pattern) {
    UErrorCode error = U_ZERO_ERROR;
    Wide wide;
    widen(&wide, pattern);
    unum_applyPattern(NUMBER, false, wide.all, wide.length, NULL, &error);
    narrow(&wide);
    return U_SUCCESS(error);
}

static const UNumberFormatAttribute settings[] = {
    UNUM_GROUPING_USED, UNUM_DECIMAL_ALWAYS_SHOWN, UNUM_MAX_INTEGER_DIGITS, UNUM_MIN_INTEGER_DIGITS, UNUM_MAX_FRACTION_DIGITS, UNUM_MIN_FRACTION_DIGITS,
    UNUM_GROUPING_SIZE, UNUM_SECONDARY_GROUPING_SIZE, UNUM_ROUNDING_MODE, UNUM_FORMAT_WIDTH, UNUM_PADDING_POSITION, UNUM_SIGNIFICANT_DIGITS_USED,
    UNUM_MIN_SIGNIFICANT_DIGITS, UNUM_MAX_SIGNIFICANT_DIGITS, UNUM_MULTIPLIER, UNUM_LENIENT_PARSE};
long TqNumberFormatGet(TqNumberFormat *format, TqNumberSetting setting) { return unum_getAttribute(NUMBER, settings[setting]); }
void TqNumberFormatSet(TqNumberFormat *format, TqNumberSetting setting, long value) {
    unum_setAttribute(NUMBER, settings[setting], (int32_t)(value > INT32_MAX ? INT32_MAX : value < INT32_MIN ? INT32_MIN : value));
}
double TqNumberFormatIncrement(TqNumberFormat *format) { return unum_getDoubleAttribute(NUMBER, UNUM_ROUNDING_INCREMENT); }
void TqNumberFormatSetIncrement(TqNumberFormat *format, double increment) { unum_setDoubleAttribute(NUMBER, UNUM_ROUNDING_INCREMENT, increment); }

static const UNumberFormatTextAttribute texts[] = {UNUM_POSITIVE_PREFIX, UNUM_POSITIVE_SUFFIX, UNUM_NEGATIVE_PREFIX, UNUM_NEGATIVE_SUFFIX,
                                                   UNUM_PADDING_CHARACTER, UNUM_CURRENCY_CODE};
static const UNumberFormatSymbol symbols[] = {
    UNUM_DECIMAL_SEPARATOR_SYMBOL, UNUM_GROUPING_SEPARATOR_SYMBOL, UNUM_PERCENT_SYMBOL, UNUM_PERMILL_SYMBOL, UNUM_MINUS_SIGN_SYMBOL,
    UNUM_PLUS_SIGN_SYMBOL, UNUM_EXPONENTIAL_SYMBOL, UNUM_INFINITY_SYMBOL, UNUM_NAN_SYMBOL, UNUM_CURRENCY_SYMBOL, UNUM_INTL_CURRENCY_SYMBOL,
    UNUM_MONETARY_SEPARATOR_SYMBOL, UNUM_MONETARY_GROUPING_SEPARATOR_SYMBOL};
CFStringRef TqNumberFormatCopyText(TqNumberFormat *format, TqNumberText which) {
    CFStringRef result;
    if (which < LENGTH(texts))
        COPY(result, unum_getTextAttribute(NUMBER, texts[which], text, room, &error));
    else
        COPY(result, unum_getSymbol(NUMBER, symbols[which - LENGTH(texts)], text, room, &error));
    return result;
}
void TqNumberFormatSetText(TqNumberFormat *format, TqNumberText which, CFStringRef value) {
    UErrorCode error = U_ZERO_ERROR;
    Wide wide;
    widen(&wide, value);
    if (which < LENGTH(texts))
        unum_setTextAttribute(NUMBER, texts[which], wide.all, wide.length, &error);
    else
        unum_setSymbol(NUMBER, symbols[which - LENGTH(texts)], wide.all, wide.length, &error);
    narrow(&wide);
}

CFStringRef TqNumberFormatCopyReal(TqNumberFormat *format, double number) {
    CFStringRef result;
    COPY(result, unum_formatDouble(NUMBER, number, text, room, NULL, &error));
    return result;
}
CFStringRef TqNumberFormatCopyWhole(TqNumberFormat *format, int64_t number) {
    CFStringRef result;
    COPY(result, unum_formatInt64(NUMBER, number, text, room, NULL, &error));
    return result;
}
CFStringRef TqNumberFormatCopyDigits(TqNumberFormat *format, const char *digits) {
    CFStringRef result;
    COPY(result, unum_formatDecimal(NUMBER, digits, (int32_t)strlen(digits), text, room, NULL, &error));
    return result;
}

bool TqNumberFormatReadReal(TqNumberFormat *format, const UniChar *text, CFIndex length, CFIndex *place, double *number) {
    UErrorCode error = U_ZERO_ERROR;
    int32_t at = (int32_t)*place;
    if (length > INT32_MAX)
        return false;
    unum_setAttribute(NUMBER, UNUM_PARSE_INT_ONLY, 0);
    *number = unum_parseDouble(NUMBER, (const UChar *)text, (int32_t)length, &at, &error);
    *place = at;
    return U_SUCCESS(error);
}
bool TqNumberFormatReadWhole(TqNumberFormat *format, const UniChar *text, CFIndex length, CFIndex *place, int64_t *number) {
    UErrorCode error = U_ZERO_ERROR;
    int32_t at = (int32_t)*place;
    if (length > INT32_MAX)
        return false;
    unum_setAttribute(NUMBER, UNUM_PARSE_INT_ONLY, 1);
    *number = unum_parseInt64(NUMBER, (const UChar *)text, (int32_t)length, &at, &error);
    *place = at;
    return U_SUCCESS(error);
}

/* ---- Dates */

struct TqDateFormat {
    UDateFormat *date;
    UCalendar *calendar; /* what a parsed text is put into */
};
static double milliseconds(CFAbsoluteTime time) { return floor((time + kCFAbsoluteTimeIntervalSince1970) * 1000 + 1e-3); }
static CFAbsoluteTime from_milliseconds(double time) { return (time - kCFAbsoluteTimeIntervalSince1970 * 1000) / 1000; }

/* English has the word of the long style in the medium one too, on a Mac. */
static bool joined_as_long(const char *locale) {
    char language[16];
    UErrorCode error = U_ZERO_ERROR;
    uloc_getLanguage(locale, language, sizeof language, &error);
    return !strcmp(language, "en");
}
static void set_pattern(UDateFormat *date, const UChar *pattern, int32_t length) { udat_applyPattern(date, false, pattern, length); }

static UDateFormat *open_date(const char *locale, const char *zone, int date_style, int time_style) {
    static const UDateFormatStyle styles[] = {UDAT_NONE, UDAT_SHORT, UDAT_MEDIUM, UDAT_LONG, UDAT_FULL};
    UErrorCode error = U_ZERO_ERROR;
    UChar name[128];
    u_uastrncpy(name, zone, LENGTH(name) - 1), name[LENGTH(name) - 1] = 0;
    UDateFormat *date = date_style || time_style ? udat_open(styles[time_style], styles[date_style], locale, name, -1, NULL, 0, &error) :
                                                   udat_open(UDAT_PATTERN, UDAT_PATTERN, locale, name, -1, u"", 0, &error);
    if (U_SUCCESS(error))
        return date;
    udat_close(date);
    return NULL;
}
TqDateFormat *TqDateFormatOpen(const char *locale, const char *zone, int date_style, int time_style) {
#define STYLE(VALUE) (VALUE < 0 || VALUE > 4 ? 0 : VALUE)
    date_style = STYLE(date_style), time_style = STYLE(time_style);
    UDateFormat *date = open_date(locale, zone, date_style, time_style);
    if (!date)
        return NULL;
    if (date_style == 2 && time_style && joined_as_long(locale)) {
        UDateFormat *day = open_date(locale, zone, date_style, 0), *time = open_date(locale, zone, 0, time_style);
        CFStringRef join = TqDataCopyJoin(locale, 3);
        if (day && time && join) {
            CFStringRef parts[2] = {TqDateFormatCopyPattern(&(TqDateFormat){time, NULL}), TqDateFormatCopyPattern(&(TqDateFormat){day, NULL})};
            CFMutableStringRef pattern = CFStringCreateMutableCopy(NULL, 0, join);
            for (int i = 0; i < 2; i++) {
                CFStringFindAndReplace(pattern, i ? CFSTR("{1}") : CFSTR("{0}"), parts[i], CFRangeMake(0, CFStringGetLength(pattern)), 0);
                CFRelease(parts[i]);
            }
            Wide wide;
            widen(&wide, pattern);
            set_pattern(date, wide.all, wide.length);
            narrow(&wide);
            CFRelease(pattern);
        }
        if (join)
            CFRelease(join);
        udat_close(day);
        udat_close(time);
    }
    TqDateFormat *format = calloc(1, sizeof *format);
    UErrorCode error = U_ZERO_ERROR;
    if (format)
        *format = (TqDateFormat){date, ucal_clone(udat_getCalendar(date), &error)};
    if (!format || U_FAILURE(error)) {
        udat_close(date);
        free(format);
        return NULL;
    }
    return format;
}
void TqDateFormatClose(TqDateFormat *format) {
    if (!format)
        return;
    udat_close(format->date);
    ucal_close(format->calendar);
    free(format);
}
CFStringRef TqDateFormatCopyPattern(TqDateFormat *format) {
    CFStringRef result;
    COPY(result, udat_toPattern(format->date, false, text, room, &error));
    return result;
}
void TqDateFormatSetPattern(TqDateFormat *format, CFStringRef pattern) {
    Wide wide;
    widen(&wide, pattern);
    set_pattern(format->date, wide.all, wide.length);
    narrow(&wide);
}
/* Both calendars at once: that of the format cannot be reached to be changed, but be replaced. */
static void use_calendar(TqDateFormat *format) { udat_setCalendar(format->date, format->calendar); }
void TqDateFormatSetWeeks(TqDateFormat *format, int first_weekday, int least_days) {
    ucal_setAttribute(format->calendar, UCAL_FIRST_DAY_OF_WEEK, first_weekday);
    ucal_setAttribute(format->calendar, UCAL_MINIMAL_DAYS_IN_FIRST_WEEK, least_days);
    use_calendar(format);
}
void TqDateFormatSetLenient(TqDateFormat *format, bool lenient) {
    ucal_setAttribute(format->calendar, UCAL_LENIENT, lenient);
    use_calendar(format);
    udat_setLenient(format->date, lenient);
}
void TqDateFormatSetChange(TqDateFormat *format, CFAbsoluteTime time) {
    UErrorCode error = U_ZERO_ERROR;
    ucal_setGregorianChange(format->calendar, milliseconds(time), &error);
    use_calendar(format);
}
CFAbsoluteTime TqDateFormatChange(TqDateFormat *format) {
    UErrorCode error = U_ZERO_ERROR;
    double time = ucal_getGregorianChange(format->calendar, &error);
    return U_SUCCESS(error) ? from_milliseconds(time) : -13197600000.0; /* 15 October 1582 */
}
void TqDateFormatSetTwoDigitStart(TqDateFormat *format, CFAbsoluteTime time) {
    UErrorCode error = U_ZERO_ERROR;
    udat_set2DigitYearStart(format->date, milliseconds(time), &error);
}
CFAbsoluteTime TqDateFormatTwoDigitStart(TqDateFormat *format) {
    UErrorCode error = U_ZERO_ERROR;
    return from_milliseconds(udat_get2DigitYearStart(format->date, &error));
}

static const UDateFormatSymbolType kinds[] = {
    UDAT_ERAS, UDAT_ERA_NAMES, UDAT_MONTHS, UDAT_SHORT_MONTHS, UDAT_NARROW_MONTHS, UDAT_STANDALONE_MONTHS, UDAT_STANDALONE_SHORT_MONTHS,
    UDAT_STANDALONE_NARROW_MONTHS, UDAT_WEEKDAYS, UDAT_SHORT_WEEKDAYS, UDAT_NARROW_WEEKDAYS, UDAT_STANDALONE_WEEKDAYS,
    UDAT_STANDALONE_SHORT_WEEKDAYS, UDAT_STANDALONE_NARROW_WEEKDAYS, UDAT_QUARTERS, UDAT_SHORT_QUARTERS, UDAT_STANDALONE_QUARTERS,
    UDAT_STANDALONE_SHORT_QUARTERS, UDAT_AM_PMS};
static int first_of(int kind) { return kind >= TqSymbolsWeekdays && kind <= TqSymbolsVeryShortAloneWeekdays; } /* weekdays count from 1 */
CFArrayRef TqDateFormatCopySymbols(TqDateFormat *format, int kind) {
    CFMutableArrayRef result = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    for (int32_t i = first_of(kind); i < udat_countSymbols(format->date, kinds[kind]); i++) {
        CFStringRef each;
        COPY(each, udat_getSymbols(format->date, kinds[kind], i, text, room, &error));
        CFArrayAppendValue(result, each ? each : CFSTR(""));
        if (each)
            CFRelease(each);
    }
    return result;
}
void TqDateFormatSetSymbols(TqDateFormat *format, int kind, CFArrayRef values) {
    int32_t first = first_of(kind), count = udat_countSymbols(format->date, kinds[kind]);
    for (CFIndex i = 0; i < CFArrayGetCount(values) && i + first < count; i++) {
        UErrorCode error = U_ZERO_ERROR;
        Wide wide;
        widen(&wide, CFArrayGetValueAtIndex(values, i));
        udat_setSymbols(format->date, kinds[kind], first + (int32_t)i, wide.all, wide.length, &error);
        narrow(&wide);
    }
}

CFStringRef TqDateFormatCopy(TqDateFormat *format, CFAbsoluteTime time) {
    CFStringRef result;
    COPY(result, udat_format(format->date, milliseconds(time), text, room, NULL, &error));
    return result;
}
bool TqDateFormatRead(TqDateFormat *format, const UniChar *text, CFIndex length, CFIndex *place, CFAbsoluteTime *result) {
    UErrorCode error = U_ZERO_ERROR;
    int32_t at = (int32_t)*place;
    if (length > INT32_MAX)
        return false;
    ucal_setMillis(format->calendar, milliseconds(*result), &error);
    udat_parseCalendar(format->date, format->calendar, (const UChar *)text, (int32_t)length, &at, &error);
    double time = ucal_getMillis(format->calendar, &error);
    *place = at;
    *result = from_milliseconds(time);
    return U_SUCCESS(error);
}

CFStringRef TqDataCopyRelativeDay(const char *locale, int days) {
    UErrorCode error = U_ZERO_ERROR;
    UDateFormat *date = udat_open(UDAT_NONE, UDAT_RELATIVE | UDAT_LONG, locale, u"GMT", 3, NULL, 0, &error);
    UDateFormat *plain = udat_open(UDAT_NONE, UDAT_LONG, locale, u"GMT", 3, NULL, 0, &error);
    CFStringRef word = NULL, usual = NULL;
    double time = ucal_getNow() + days * 86400000.0;
    if (U_SUCCESS(error)) {
        udat_setContext(date, UDISPCTX_CAPITALIZATION_FOR_UI_LIST_OR_MENU, &error);
        error = U_ZERO_ERROR;
        COPY(word, udat_format(date, time, text, room, NULL, &error));
        COPY(usual, udat_format(plain, time, text, room, NULL, &error));
    }
    if (word && usual && CFEqual(word, usual))
        CFRelease(word), word = NULL;
    if (usual)
        CFRelease(usual);
    udat_close(date);
    udat_close(plain);
    return word;
}

CFStringRef TqDataCopyJoin(const char *locale, int date_style) {
    static const UDateFormatStyle styles[] = {UDAT_NONE, UDAT_SHORT, UDAT_MEDIUM, UDAT_LONG, UDAT_FULL};
    UErrorCode error = U_ZERO_ERROR;
    CFStringRef result = NULL;
    /* The pattern of both, without that of each. */
    UDateFormat *both = udat_open(UDAT_SHORT, styles[date_style], locale, u"GMT", 3, NULL, 0, &error);
    UDateFormat *day = udat_open(UDAT_NONE, styles[date_style], locale, u"GMT", 3, NULL, 0, &error);
    UDateFormat *time = udat_open(UDAT_SHORT, UDAT_NONE, locale, u"GMT", 3, NULL, 0, &error);
    if (U_SUCCESS(error)) {
        CFStringRef all = TqDateFormatCopyPattern(&(TqDateFormat){both, NULL}), first = TqDateFormatCopyPattern(&(TqDateFormat){day, NULL}),
                    second = TqDateFormatCopyPattern(&(TqDateFormat){time, NULL});
        CFRange a = CFStringFind(all, first, 0), b = CFStringFind(all, second, 0);
        if (a.length && b.length) {
            CFMutableStringRef made = CFStringCreateMutableCopy(NULL, 0, all);
            CFStringReplace(made, a.location > b.location ? a : b, a.location > b.location ? CFSTR("{1}") : CFSTR("{0}"));
            CFStringReplace(made, a.location > b.location ? b : a, a.location > b.location ? CFSTR("{0}") : CFSTR("{1}"));
            result = made;
        }
        CFRelease(all), CFRelease(first), CFRelease(second);
    }
    udat_close(both);
    udat_close(day);
    udat_close(time);
    return result;
}
CFStringRef TqDataCopyPatternOfTemplate(const char *locale, CFStringRef template) {
    UErrorCode error = U_ZERO_ERROR;
    UDateTimePatternGenerator *generator = udatpg_open(locale, &error);
    CFStringRef result = NULL;
    if (U_SUCCESS(error)) {
        if (joined_as_long(locale)) {
            CFStringRef join = TqDataCopyJoin(locale, 3);
            Wide wide;
            widen(&wide, join);
            if (join) {
                udatpg_setDateTimeFormat(generator, wide.all, wide.length);
                for (int style = UDAT_FULL; style <= UDAT_SHORT; style++) {
                    UErrorCode ignored = U_ZERO_ERROR;
                    udatpg_setDateTimeFormatForStyle(generator, (UDateFormatStyle)style, wide.all, wide.length, &ignored);
                }
                CFRelease(join);
            }
            narrow(&wide);
        }
        Wide wide;
        widen(&wide, template);
        COPY(result, udatpg_getBestPatternWithOptions(generator, wide.all, wide.length, UDATPG_MATCH_NO_OPTIONS, text, room, &error));
        narrow(&wide);
    }
    udatpg_close(generator);
    return result;
}

/* ---- Measures */

static UFormattedNumber *formatted(const char *locale, const char *skeleton, double number, UErrorCode *error) {
    UChar wide[Room];
    u_uastrncpy(wide, skeleton, LENGTH(wide) - 1), wide[LENGTH(wide) - 1] = 0;
    UNumberFormatter *formatter = unumf_openForSkeletonAndLocale(wide, -1, locale, error);
    UFormattedNumber *result = unumf_openResult(error);
    unumf_formatDouble(formatter, number, result, error);
    unumf_close(formatter);
    return result;
}
CFStringRef TqDataCopyMeasure(const char *locale, const char *unit, TqMeasureWidth width, double number, int most_fraction, CFRange *range) {
    static const char *const widths[] = {"", "unit-width-narrow", "unit-width-short", "unit-width-full-name"};
    char skeleton[Room], digits[32] = ".";
    for (int i = 0; i < most_fraction && i < 20; i++)
        strcat(digits, "#");
    snprintf(skeleton, sizeof skeleton, "unit/%s %s %s rounding-mode-half-even", unit, widths[width], most_fraction > 0 ? digits : "precision-integer");
    UErrorCode error = U_ZERO_ERROR;
    UFormattedNumber *result = formatted(locale, skeleton, number, &error);
    CFStringRef made = NULL;
    if (U_SUCCESS(error)) {
        COPY(made, unumf_resultToString(result, text, room, &error));
        /* The number is from its first field to its last. */
        UFieldPosition field = {UNUM_INTEGER_FIELD, 0, 0};
        CFIndex begin = 0, end = 0;
        if (unumf_resultNextFieldPosition(result, &field, &error))
            begin = field.beginIndex, end = field.endIndex;
        const int others[] = {UNUM_FRACTION_FIELD, UNUM_SIGN_FIELD};
        for (int i = 0; i < 2; i++) {
            UFieldPosition other = {others[i], 0, 0};
            if (unumf_resultNextFieldPosition(result, &other, &error)) {
                if (other.beginIndex < begin)
                    begin = other.beginIndex;
                if (other.endIndex > end)
                    end = other.endIndex;
            }
        }
        *range = CFRangeMake(begin, end - begin);
    }
    unumf_closeResult(result);
    return made;
}
CFStringRef TqDataCopyPlural(const char *locale, double number) {
    UErrorCode error = U_ZERO_ERROR;
    UPluralRules *rules = uplrules_open(locale, &error);
    CFStringRef result = NULL;
    if (U_SUCCESS(error))
        COPY(result, uplrules_select(rules, number, text, room, &error));
    uplrules_close(rules);
    return result;
}
