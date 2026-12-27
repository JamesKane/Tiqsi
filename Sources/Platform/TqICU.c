/* SPDX-License-Identifier: BSD-2-Clause */
/* ICU behind TqLocaleData.h. No other file includes a header of ICU (docs/lld/locale-seam.md §1). */
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <unicode/ubrk.h>
#include <unicode/ucal.h>
#include <unicode/ucol.h>
#include <unicode/ucurr.h>
#include <unicode/udat.h>
#include <unicode/uenum.h>
#include <unicode/uidna.h>
#include <unicode/uloc.h>
#include <unicode/ulocdata.h>
#include <unicode/unum.h>
#include <unicode/uregex.h>
#include <unicode/uset.h>
#include <unicode/ustring.h>
#include <unicode/utrans.h>

#include "TqLocaleData.h"
#include "TqPattern.h"

enum { Room = 512 };
#define LENGTH(ARRAY) ((int)(sizeof(ARRAY) / sizeof *(ARRAY)))

static CFStringRef text_of(const UChar *text, int32_t length) { return CFStringCreateWithCharacters(NULL, (const UniChar *)text, length); }
static CFStringRef ascii(const char *text) { return CFStringCreateWithCString(NULL, text, kCFStringEncodingASCII); }
static void widen(const char *text, UChar *result, int size) { u_uastrncpy(result, text, size - 1), result[size - 1] = 0; }
static double milliseconds(CFAbsoluteTime time) { return floor((time + kCFAbsoluteTimeIntervalSince1970) * 1000); }

/* ---- Identifiers */

void TqDataPart(const char *identifier, TqLocalePart part, char *text, size_t size) {
    UErrorCode error = U_ZERO_ERROR;
    int32_t (*functions[])(const char *, char *, int32_t, UErrorCode *) = {uloc_getLanguage, uloc_getScript, uloc_getCountry, uloc_getVariant};
    *text = 0;
    functions[part](identifier, text, (int32_t)size, &error);
    if (U_FAILURE(error) || error == U_STRING_NOT_TERMINATED_WARNING)
        *text = 0;
}

bool TqDataKeyword(const char *identifier, const char *key, char *value, size_t size) {
    UErrorCode error = U_ZERO_ERROR;
    return uloc_getKeywordValue(identifier, key, value, (int32_t)size, &error) > 0 && error == U_ZERO_ERROR;
}

void TqDataKeywords(const char *identifier, void (*take)(const char *, const char *, void *), void *info) {
    UErrorCode error = U_ZERO_ERROR;
    UEnumeration *keys = uloc_openKeywords(identifier, &error);
    if (!keys)
        return;
    char value[Room];
    for (const char *key; (key = uenum_next(keys, NULL, &error)) && U_SUCCESS(error); )
        if (TqDataKeyword(identifier, key, value, sizeof value))
            take(key, value, info);
    uenum_close(keys);
}

void TqDataSetKeyword(char *identifier, size_t size, const char *key, const char *value) {
    UErrorCode error = U_ZERO_ERROR;
    char kept[Room];
    if (strlen(identifier) >= sizeof kept)
        return;
    strcpy(kept, identifier);
    uloc_setKeywordValue(key, value, identifier, (int32_t)size, &error);
    if (error != U_ZERO_ERROR && strlen(kept) < size)
        strcpy(identifier, kept);
}

typedef struct {
    char *identifier;
    size_t size;
} Added;
static void add_keyword(const char *key, const char *value, void *info) {
    Added *added = info;
    TqDataSetKeyword(added->identifier, added->size, key, value);
}
void TqDataAddKeywords(char *identifier, size_t size, const char *keywords) {
    Added added = {identifier, size};
    TqDataKeywords(keywords, add_keyword, &added);
}

bool TqDataVariantKeywords(const char *identifier, char *keywords, size_t size) {
    UErrorCode error = U_ZERO_ERROR;
    char canonical[Room];
    int32_t length = uloc_canonicalize(identifier, canonical, sizeof canonical, &error);
    const char *found = error == U_ZERO_ERROR && length < (int32_t)sizeof canonical ? strchr(canonical, '@') : NULL;
    *keywords = 0;
    if (!found || strlen(found) >= size)
        return false;
    strcpy(keywords, found);
    return true;
}

void TqDataLikely(const char *identifier, char *result, size_t size) {
    UErrorCode error = U_ZERO_ERROR;
    uloc_addLikelySubtags(identifier, result, (int32_t)size, &error);
    if (error != U_ZERO_ERROR)
        *result = 0;
}

static void append(CFMutableArrayRef list, CFStringRef text) {
    if (text) {
        CFArrayAppendValue(list, text);
        CFRelease(text);
    }
}

CFArrayRef TqDataCopyList(TqDataList list) {
    CFMutableArrayRef result = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    if (list == TqListLocales) {
        for (int32_t i = 0; i < uloc_countAvailable(); i++)
            append(result, ascii(uloc_getAvailable(i)));
    } else if (list == TqListLanguages || list == TqListRegions) {
        for (const char *const *each = list == TqListLanguages ? uloc_getISOLanguages() : uloc_getISOCountries(); *each; each++)
            append(result, ascii(*each));
    } else if (list == TqListZones) {
        UErrorCode error = U_ZERO_ERROR;
        UEnumeration *all = ucal_openTimeZoneIDEnumeration(UCAL_ZONE_TYPE_CANONICAL_LOCATION, NULL, NULL, &error);
        int32_t length;
        for (const UChar *each; all && (each = uenum_unext(all, &length, &error)); ) {
            UChar now[128]; /* ICU keeps names of old, as Asia/Calcutta */
            UErrorCode unknown = U_ZERO_ERROR;
            int32_t now_length = ucal_getIanaTimeZoneID(each, length, now, LENGTH(now), &unknown);
            append(result, unknown == U_ZERO_ERROR ? text_of(now, now_length) : text_of(each, length));
        }
        uenum_close(all);
    } else {
        UErrorCode error = U_ZERO_ERROR;
        UEnumeration *all = ucurr_openISOCurrencies(list == TqListCurrencies ? UCURR_ALL : UCURR_COMMON | UCURR_NON_DEPRECATED, &error);
        for (const char *each; all && (each = uenum_next(all, NULL, &error)); )
            append(result, ascii(each));
        uenum_close(all);
    }
    return result;
}

uint32_t TqDataWindowsCode(const char *identifier) { return uloc_getLCID(identifier); }
bool TqDataFromWindowsCode(uint32_t code, char *identifier, size_t size) {
    UErrorCode error = U_ZERO_ERROR;
    return uloc_getLocaleForLCID(code, identifier, (int32_t)size, &error) > 0 && error == U_ZERO_ERROR;
}

int TqDataDirection(const char *language, bool of_lines) {
    UErrorCode error = U_ZERO_ERROR;
    ULayoutType type = of_lines ? uloc_getLineOrientation(language, &error) : uloc_getCharacterOrientation(language, &error);
    if (U_FAILURE(error))
        return 0;
    switch (type) {
    case ULOC_LAYOUT_LTR: return 1;
    case ULOC_LAYOUT_RTL: return 2;
    case ULOC_LAYOUT_TTB: return 3;
    case ULOC_LAYOUT_BTT: return 4;
    default: return 0;
    }
}

/* ---- What a locale has */

CFStringRef TqDataCopyName(const char *locale, TqDataName name, const char *keyword, const char *value) {
    UErrorCode error = U_ZERO_ERROR;
    UChar text[Room], code[Room];
    char identifier[Room];
    int32_t length = 0;
    if (strlen(value) >= sizeof identifier - 8 || (keyword && strlen(keyword) + strlen(value) >= sizeof identifier - 8))
        return NULL;
    widen(value, code, Room);
    switch (name) {
    case TqNameLocale: length = uloc_getDisplayName(value, locale, text, Room, &error); break;
    case TqNameLanguage: length = uloc_getDisplayLanguage(value, locale, text, Room, &error); break;
    case TqNameScript:
        snprintf(identifier, sizeof identifier, "und_%s", value);
        length = uloc_getDisplayScript(identifier, locale, text, Room, &error);
        break;
    case TqNameRegion:
        snprintf(identifier, sizeof identifier, "und_%s", value);
        length = uloc_getDisplayCountry(identifier, locale, text, Room, &error);
        break;
    case TqNameVariant:
        snprintf(identifier, sizeof identifier, "en_US_%s", value);
        length = uloc_getDisplayVariant(identifier, locale, text, Room, &error);
        break;
    case TqNameKeyword:
        snprintf(identifier, sizeof identifier, "en@%s=%s", keyword, value);
        length = uloc_getDisplayKeywordValue(identifier, keyword, locale, text, Room, &error);
        break;
    case TqNameCurrency:
    case TqNameCurrencySymbol: {
        UBool choice;
        const UChar *found = strlen(value) != 3 ? NULL
            : ucurr_getName(code, locale, name == TqNameCurrency ? UCURR_LONG_NAME : UCURR_SYMBOL_NAME, &choice, &length, &error);
        if (!found || U_FAILURE(error) || (error == U_USING_DEFAULT_WARNING && name == TqNameCurrency))
            return NULL;
        return text_of(found, length);
    }
    }
    if (U_FAILURE(error) || error == U_USING_DEFAULT_WARNING || error == U_STRING_NOT_TERMINATED_WARNING || !length)
        return NULL;
    text[length] = 0;
    if (!u_strcasecmp(text, code, 0) && name != TqNameLocale)
        return NULL;
    if (name == TqNameLocale) { /* its language must have a name */
        char language[16];
        UChar of_language[Room];
        TqDataPart(value, TqPartLanguage, language, sizeof language);
        error = U_ZERO_ERROR;
        uloc_getDisplayLanguage(value, locale, of_language, Room, &error);
        if (error == U_USING_DEFAULT_WARNING || U_FAILURE(error))
            return NULL;
    }
    return text_of(text, length);
}

static void symbol(const UNumberFormat *format, UNumberFormatSymbol which, UniChar result[8]) {
    UErrorCode error = U_ZERO_ERROR;
    UChar text[8] = {0};
    int32_t length = unum_getSymbol(format, which, text, LENGTH(text), &error);
    if (U_SUCCESS(error) && length < LENGTH(text))
        memcpy(result, text, sizeof text);
}

void TqDataNumberSymbols(const char *locale, TqNumberSymbols *symbols) {
    UErrorCode error = U_ZERO_ERROR;
    *symbols = (TqNumberSymbols){'0', {'.'}, {0}, {'-'}, {'+'}, {'E'}, {0x221E}, {'N', 'a', 'N'}, 0, 0, 1};
    UNumberFormat *format = unum_open(UNUM_DECIMAL, NULL, 0, locale, NULL, &error);
    if (U_FAILURE(error)) {
        unum_close(format);
        return;
    }
    UniChar zero[8] = {'0'};
    symbol(format, UNUM_ZERO_DIGIT_SYMBOL, zero);
    symbols->zero = zero[1] ? '0' : zero[0]; /* digits beyond the first plane are not used by any locale of itself */
    symbol(format, UNUM_DECIMAL_SEPARATOR_SYMBOL, symbols->decimal);
    symbol(format, UNUM_GROUPING_SEPARATOR_SYMBOL, symbols->group);
    symbol(format, UNUM_MINUS_SIGN_SYMBOL, symbols->minus);
    symbol(format, UNUM_PLUS_SIGN_SYMBOL, symbols->plus);
    symbol(format, UNUM_EXPONENTIAL_SYMBOL, symbols->exponent);
    symbol(format, UNUM_INFINITY_SYMBOL, symbols->infinity);
    symbol(format, UNUM_NAN_SYMBOL, symbols->nan);
    if (unum_getAttribute(format, UNUM_GROUPING_USED)) {
        symbols->first_group = unum_getAttribute(format, UNUM_GROUPING_SIZE);
        symbols->other_groups = unum_getAttribute(format, UNUM_SECONDARY_GROUPING_SIZE);
        if (symbols->other_groups <= 0)
            symbols->other_groups = symbols->first_group;
        /* Asked for, the attribute only says that the locale decides. So 1000 tells whether one digit is enough. */
        unum_setAttribute(format, UNUM_MINIMUM_GROUPING_DIGITS, UNUM_MINIMUM_GROUPING_DIGITS_AUTO);
        UChar thousand[32];
        int64_t least = 1;
        for (int i = 0; i < symbols->first_group && i < 6; i++)
            least *= 10;
        error = U_ZERO_ERROR;
        int32_t length = unum_formatInt64(format, least, thousand, LENGTH(thousand), NULL, &error);
        symbols->least_grouped = U_SUCCESS(error) && length == symbols->first_group + 1 ? 2 : 1;
    }
    unum_close(format);
}

CFStringRef TqDataCopyQuote(const char *locale, TqDataQuote quote) {
    static const ULocaleDataDelimiterType types[] = {ULOCDATA_QUOTATION_START, ULOCDATA_QUOTATION_END, ULOCDATA_ALT_QUOTATION_START,
                                                     ULOCDATA_ALT_QUOTATION_END};
    UErrorCode error = U_ZERO_ERROR;
    ULocaleData *data = ulocdata_open(locale, &error);
    UChar text[16];
    int32_t length = ulocdata_getDelimiter(data, types[quote], text, LENGTH(text), &error);
    ulocdata_close(data);
    return U_SUCCESS(error) && length <= LENGTH(text) ? text_of(text, length) : NULL;
}

int TqDataMeasures(const char *locale) {
    UErrorCode error = U_ZERO_ERROR;
    UMeasurementSystem system = ulocdata_getMeasurementSystem(locale, &error);
    return U_FAILURE(error) ? 0 : system == UMS_US ? 1 : system == UMS_UK ? 2 : 0;
}

bool TqDataCurrency(const char *locale, char code[4]) {
    UErrorCode error = U_ZERO_ERROR;
    UChar text[8];
    int32_t length = ucurr_forLocale(locale, text, LENGTH(text), &error);
    if (U_FAILURE(error) || length != 3)
        return false;
    for (int i = 0; i < 4; i++)
        code[i] = i < 3 ? (char)text[i] : 0;
    return true;
}

CFCharacterSetRef TqDataCopyLetters(const char *locale) {
    CFMutableCharacterSetRef result = CFCharacterSetCreateMutable(NULL);
    UErrorCode error = U_ZERO_ERROR;
    ULocaleData *data = ulocdata_open(locale, &error);
    USet *set = ulocdata_getExemplarSet(data, NULL, 0, ULOCDATA_ES_STANDARD, &error);
    for (int32_t i = 0; set && U_SUCCESS(error) && i < uset_getItemCount(set); i++) {
        UChar32 first, last;
        UChar text[32];
        int32_t length = uset_getItem(set, i, &first, &last, text, LENGTH(text), &error);
        if (length == 0)
            CFCharacterSetAddCharactersInRange(result, CFRangeMake(first, last - first + 1));
        error = U_ZERO_ERROR; /* a piece of text that is too long is no character */
    }
    uset_close(set);
    ulocdata_close(data);
    return result;
}

/* ICU's name for a calendar, and NSCalendarIdentifier's. */
static const char *const calendars[][2] = {{"gregory", "gregorian"}, {"ethioaa", "ethiopic-amete-alem"}, {"islamicc", "islamic-civil"}};

void TqDataCalendar(const char *locale, char *name, size_t size) {
    UErrorCode error = U_ZERO_ERROR;
    if (!TqDataKeyword(locale, "calendar", name, size)) {
        UEnumeration *preferred = ucal_getKeywordValuesForLocale("calendar", locale, true, &error);
        const char *first = preferred ? uenum_next(preferred, NULL, &error) : NULL;
        strcpy(name, first && strlen(first) < size ? first : "gregorian");
        uenum_close(preferred);
    }
    for (int i = 0; i < LENGTH(calendars); i++)
        if (!strcmp(name, calendars[i][0]))
            strcpy(name, calendars[i][1]);
}

/* ---- Collation */

static UCollator *opened(TqCollator *collator) { return (UCollator *)collator; }
TqCollator *TqCollatorOpen(const char *locale) {
    UErrorCode error = U_ZERO_ERROR;
    UCollator *collator = ucol_open(locale, &error);
    if (U_FAILURE(error))
        return NULL;
    ucol_setAttribute(collator, UCOL_NORMALIZATION_MODE, UCOL_ON, &error);
    ucol_setAttribute(collator, UCOL_ALTERNATE_HANDLING, UCOL_NON_IGNORABLE, &error);
    return (TqCollator *)collator;
}
void TqCollatorClose(TqCollator *collator) {
    if (collator)
        ucol_close(opened(collator));
}
int TqCollate(TqCollator *collator, TqCollationLevel level, bool with_case, bool digits_by_value, const UniChar *a, CFIndex a_length,
              const UniChar *b, CFIndex b_length) {
    static const UColAttributeValue levels[] = {UCOL_PRIMARY, UCOL_SECONDARY, UCOL_TERTIARY};
    UErrorCode error = U_ZERO_ERROR;
    ucol_setAttribute(opened(collator), UCOL_STRENGTH, levels[level], &error);
    ucol_setAttribute(opened(collator), UCOL_CASE_LEVEL, with_case ? UCOL_ON : UCOL_OFF, &error);
    ucol_setAttribute(opened(collator), UCOL_NUMERIC_COLLATION, digits_by_value ? UCOL_ON : UCOL_OFF, &error);
    return ucol_strcoll(opened(collator), (const UChar *)a, (int32_t)a_length, (const UChar *)b, (int32_t)b_length);
}

/* ---- Changing text */

CFStringRef TqDataCopyInCase(const char *locale, TqLocaleCase to, const UniChar *text, CFIndex length) {
    const UChar *source = (const UChar *)text;
    int32_t size = (int32_t)length * 3 + 8, made = 0;
    UChar *result = malloc((size_t)size * sizeof *result);
    UErrorCode error = U_ZERO_ERROR;
    if (!result)
        return NULL;
    switch (to) {
    case TqLocaleLower: made = u_strToLower(result, size, source, (int32_t)length, locale, &error); break;
    case TqLocaleUpper: made = u_strToUpper(result, size, source, (int32_t)length, locale, &error); break;
    case TqLocaleTitle: made = u_strToTitle(result, size, source, (int32_t)length, NULL, locale, &error); break;
    }
    CFStringRef string = U_SUCCESS(error) && made <= size ? text_of(result, made) : NULL;
    free(result);
    return string;
}

bool TqDataTransform(CFStringRef name, bool reverse, CFMutableStringRef text, CFRange *range) {
    UErrorCode error = U_ZERO_ERROR;
    CFIndex length = CFStringGetLength(name);
    UChar identifier[Room];
    if (length > Room || length == 0)
        return false;
    CFStringGetCharacters(name, CFRangeMake(0, length), (UniChar *)identifier);
    UTransliterator *transform = utrans_openU(identifier, (int32_t)length, reverse ? UTRANS_REVERSE : UTRANS_FORWARD, NULL, 0, NULL, &error);
    if (U_FAILURE(error) || !transform)
        return false;
    int32_t count = (int32_t)range->length, limit;
    bool done = false;
    for (int32_t size = count * 4 + 64; !done; size *= 4) {
        UChar *units = malloc((size_t)size * sizeof *units);
        if (!units)
            break;
        CFStringGetCharacters(text, *range, (UniChar *)units);
        int32_t made = limit = count;
        error = U_ZERO_ERROR;
        utrans_transUChars(transform, units, &made, size, 0, &limit, &error);
        if (U_SUCCESS(error)) {
            CFStringRef changed = text_of(units, made);
            CFStringReplace(text, *range, changed);
            CFRelease(changed);
            range->length = made;
            done = true;
        }
        free(units);
        if (error != U_BUFFER_OVERFLOW_ERROR)
            break;
    }
    utrans_close(transform);
    return done;
}

/* ---- Breaks */

static UBreakIterator *breaks(TqBreaker *breaker) { return (UBreakIterator *)breaker; }
TqBreaker *TqBreakerOpen(const char *locale, TqBreakKind kind, const UniChar *text, CFIndex length) {
    static const UBreakIteratorType types[] = {UBRK_WORD, UBRK_SENTENCE, UBRK_LINE};
    UErrorCode error = U_ZERO_ERROR;
    UBreakIterator *breaker = ubrk_open(types[kind], locale, (const UChar *)text, (int32_t)length, &error);
    if (U_FAILURE(error)) {
        ubrk_close(breaker);
        return NULL;
    }
    return (TqBreaker *)breaker;
}
void TqBreakerClose(TqBreaker *breaker) {
    if (breaker)
        ubrk_close(breaks(breaker));
}
CFIndex TqBreakAfter(TqBreaker *breaker, CFIndex index) { return ubrk_following(breaks(breaker), (int32_t)index); }
CFIndex TqBreakAt(TqBreaker *breaker, CFIndex index) {
    return ubrk_isBoundary(breaks(breaker), (int32_t)index) ? index : ubrk_preceding(breaks(breaker), (int32_t)index);
}
bool TqBreakIsWord(TqBreaker *breaker) { return ubrk_getRuleStatus(breaks(breaker)) >= UBRK_WORD_NONE_LIMIT; }

/* ---- Time */

static CFStringRef copy_date(const char *locale, const char *zone, const char *pattern, UDateFormatStyle style, CFAbsoluteTime time) {
    UErrorCode error = U_ZERO_ERROR;
    UChar name[128], form[16], text[Room];
    widen(zone, name, LENGTH(name));
    widen(pattern ? pattern : "", form, LENGTH(form));
    UDateFormat *format = udat_open(pattern ? UDAT_PATTERN : style, pattern ? UDAT_PATTERN : style, locale, name, -1, form,
                                    pattern ? -1 : 0, &error);
    if (U_FAILURE(error)) {
        udat_close(format);
        return NULL;
    }
    int32_t length = udat_format(format, milliseconds(time), text, Room, NULL, &error);
    udat_close(format);
    return U_SUCCESS(error) && length <= Room ? text_of(text, length) : NULL;
}

CFStringRef TqDataCopyZoneName(const char *locale, const char *zone, TqZoneName name, CFAbsoluteTime time) {
    if (name == TqZoneGeneric || name == TqZoneShortGeneric)
        return copy_date(locale, zone, name == TqZoneGeneric ? "vvvv" : "v", UDAT_FULL, time);
    static const UCalendarDisplayNameType types[] = {UCAL_STANDARD, UCAL_SHORT_STANDARD, UCAL_DST, UCAL_SHORT_DST};
    UErrorCode error = U_ZERO_ERROR;
    UChar zone_name[128], text[Room];
    widen(zone, zone_name, LENGTH(zone_name));
    UCalendar *calendar = ucal_open(zone_name, -1, locale, UCAL_DEFAULT, &error);
    int32_t length = ucal_getTimeZoneDisplayName(calendar, types[name], locale, text, Room, &error);
    ucal_close(calendar);
    return U_SUCCESS(error) && length <= Room ? text_of(text, length) : NULL;
}

CFStringRef TqDataCopyFullDate(const char *locale, const char *zone, CFAbsoluteTime time) {
    return copy_date(locale, zone, NULL, UDAT_FULL, time);
}

CFStringRef TqDataCopyVersionOfZones(void) {
    UErrorCode error = U_ZERO_ERROR;
    const char *version = ucal_getTZDataVersion(&error);
    return U_SUCCESS(error) ? ascii(version) : NULL;
}

/* ---- Calendars, in GMT */

static UCalendar *open_calendar(const char *locale, const char *identifier) {
    UErrorCode error = U_ZERO_ERROR;
    char name[Room];
    if (strlen(locale) >= sizeof name)
        return NULL;
    strcpy(name, locale);
    TqDataSetKeyword(name, sizeof name, "calendar", identifier);
    UCalendar *calendar = ucal_open(u"GMT", 3, name, UCAL_DEFAULT, &error);
    if (U_SUCCESS(error))
        return calendar;
    ucal_close(calendar);
    return NULL;
}
static UCalendar *calendar_of(TqDataCalendarOpen *calendar) { return (UCalendar *)calendar; }
TqDataCalendarOpen *TqDataCalendarMake(const char *identifier) { return (TqDataCalendarOpen *)open_calendar("en_US", identifier); }
void TqDataCalendarClose(TqDataCalendarOpen *calendar) {
    if (calendar)
        ucal_close(calendar_of(calendar));
}

static const double day_length = 86400000, first_day = 978307200000;

static void set_day(UCalendar *calendar, long day) {
    UErrorCode error = U_ZERO_ERROR;
    ucal_setMillis(calendar, (double)day * day_length + first_day, &error);
}
static long get_day(UCalendar *calendar) {
    UErrorCode error = U_ZERO_ERROR;
    return (long)floor((ucal_getMillis(calendar, &error) - first_day) / day_length);
}
static int get(UCalendar *calendar, UCalendarDateFields field) {
    UErrorCode error = U_ZERO_ERROR;
    return ucal_get(calendar, field, &error);
}

void TqDataDayFrom(TqDataCalendarOpen *opened, long day, TqDataDay *result) {
    UCalendar *calendar = calendar_of(opened);
    set_day(calendar, day);
    *result = (TqDataDay){day, get(calendar, UCAL_ERA), get(calendar, UCAL_YEAR), get(calendar, UCAL_EXTENDED_YEAR), get(calendar, UCAL_MONTH) + 1,
                          get(calendar, UCAL_DATE), get(calendar, UCAL_DAY_OF_YEAR), get(calendar, UCAL_IS_LEAP_MONTH) != 0};
}
long TqDataDayOf(TqDataCalendarOpen *opened, const TqDataDay *parts) {
    UCalendar *calendar = calendar_of(opened);
    ucal_clear(calendar);
    if (parts->era < 0) {
        ucal_set(calendar, UCAL_EXTENDED_YEAR, parts->extended);
    } else {
        ucal_set(calendar, UCAL_ERA, parts->era);
        ucal_set(calendar, UCAL_YEAR, parts->year);
    }
    ucal_set(calendar, UCAL_MONTH, parts->month - 1);
    if (parts->leap)
        ucal_set(calendar, UCAL_IS_LEAP_MONTH, 1);
    ucal_set(calendar, UCAL_DATE, parts->date);
    return get_day(calendar);
}
static long add(TqDataCalendarOpen *opened, UCalendarDateFields field, long day, long amount) {
    UErrorCode error = U_ZERO_ERROR;
    set_day(calendar_of(opened), day);
    ucal_add(calendar_of(opened), field, (int32_t)amount, &error);
    return U_SUCCESS(error) ? get_day(calendar_of(opened)) : day;
}
long TqDataAddMonths(TqDataCalendarOpen *calendar, long day, long months) { return add(calendar, UCAL_MONTH, day, months); }
long TqDataAddYears(TqDataCalendarOpen *calendar, long day, long years) { return add(calendar, UCAL_EXTENDED_YEAR, day, years); }

int TqDataFieldLimit(TqDataCalendarOpen *calendar, TqDataField field, TqDataLimit limit) {
    static const UCalendarDateFields fields[] = {UCAL_ERA, UCAL_YEAR, UCAL_MONTH, UCAL_DATE, UCAL_WEEK_OF_YEAR, UCAL_WEEK_OF_MONTH};
    static const UCalendarLimitType limits[] = {UCAL_LEAST_MAXIMUM, UCAL_MAXIMUM, UCAL_MINIMUM};
    UErrorCode error = U_ZERO_ERROR;
    return ucal_getLimit(calendar_of(calendar), fields[field], limits[limit], &error);
}

void TqDataWeeks(const char *locale, int *first_weekday, int *least_days, int *weekend_first, int *weekend_last) {
    *first_weekday = 1, *least_days = 1, *weekend_first = 7, *weekend_last = 1;
    UCalendar *calendar = open_calendar(locale, "gregorian");
    if (!calendar)
        return;
    *first_weekday = ucal_getAttribute(calendar, UCAL_FIRST_DAY_OF_WEEK);
    *least_days = ucal_getAttribute(calendar, UCAL_MINIMAL_DAYS_IN_FIRST_WEEK);
    bool free_day[8] = {false};
    for (int day = 1; day <= 7; day++) {
        UErrorCode error = U_ZERO_ERROR;
        free_day[day] = ucal_getDayOfWeekType(calendar, (UCalendarDaysOfWeek)day, &error) != UCAL_WEEKDAY;
    }
    for (int day = 1; day <= 7; day++)
        if (free_day[day]) {
            if (!free_day[day == 1 ? 7 : day - 1])
                *weekend_first = day;
            if (!free_day[day == 7 ? 1 : day + 1])
                *weekend_last = day;
        }
    ucal_close(calendar);
}

CFArrayRef TqDataCopySymbols(const char *locale, const char *calendar, TqDataSymbols symbols) {
    static const UDateFormatSymbolType types[] = {
        UDAT_ERAS, UDAT_ERA_NAMES, UDAT_MONTHS, UDAT_SHORT_MONTHS, UDAT_NARROW_MONTHS, UDAT_STANDALONE_MONTHS, UDAT_STANDALONE_SHORT_MONTHS,
        UDAT_STANDALONE_NARROW_MONTHS, UDAT_WEEKDAYS, UDAT_SHORT_WEEKDAYS, UDAT_NARROW_WEEKDAYS, UDAT_STANDALONE_WEEKDAYS,
        UDAT_STANDALONE_SHORT_WEEKDAYS, UDAT_STANDALONE_NARROW_WEEKDAYS, UDAT_QUARTERS, UDAT_SHORT_QUARTERS, UDAT_STANDALONE_QUARTERS,
        UDAT_STANDALONE_SHORT_QUARTERS, UDAT_AM_PMS};
    UErrorCode error = U_ZERO_ERROR;
    char name[Room];
    if (strlen(locale) >= sizeof name)
        return NULL;
    strcpy(name, locale);
    TqDataSetKeyword(name, sizeof name, "calendar", calendar);
    UDateFormat *format = udat_open(UDAT_FULL, UDAT_FULL, name, u"GMT", 3, NULL, 0, &error);
    if (U_FAILURE(error)) {
        udat_close(format);
        return NULL;
    }
    CFMutableArrayRef result = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    bool weekdays = symbols >= TqSymbolsWeekdays && symbols <= TqSymbolsVeryShortAloneWeekdays; /* they are counted from 1 */
    for (int32_t i = weekdays; i < udat_countSymbols(format, types[symbols]); i++) {
        UChar text[Room];
        error = U_ZERO_ERROR;
        int32_t length = udat_getSymbols(format, types[symbols], i, text, Room, &error);
        append(result, text_of(text, U_SUCCESS(error) && length <= Room ? length : 0));
    }
    udat_close(format);
    return result;
}

/* ---- Hosts */

int TqDataHostInASCII(const char *host, long length, char *result, int room) {
    UErrorCode error = U_ZERO_ERROR;
    if (length > room)
        return 0;
    UIDNA *rules = uidna_openUTS46(UIDNA_NONTRANSITIONAL_TO_ASCII | UIDNA_CHECK_BIDI | UIDNA_CHECK_CONTEXTJ, &error);
    if (U_FAILURE(error))
        return 0;
    UIDNAInfo info = UIDNA_INFO_INITIALIZER;
    int32_t made = uidna_nameToASCII_UTF8(rules, host, (int32_t)length, result, room, &info, &error);
    uidna_close(rules);
    return U_SUCCESS(error) && !info.errors && made <= room ? made : 0;
}

int TqDataHostInUnicode(const char *host, long length, char *result, int room) {
    UErrorCode error = U_ZERO_ERROR;
    if (length > room)
        return 0;
    UIDNA *rules = uidna_openUTS46(UIDNA_NONTRANSITIONAL_TO_UNICODE | UIDNA_CHECK_BIDI | UIDNA_CHECK_CONTEXTJ, &error);
    if (U_FAILURE(error))
        return 0;
    UIDNAInfo info = UIDNA_INFO_INITIALIZER;
    int32_t made = uidna_nameToUnicodeUTF8(rules, host, (int32_t)length, result, room, &info, &error);
    uidna_close(rules);
    return U_SUCCESS(error) && !info.errors && made <= room ? made : 0;
}

/* ---- Regular expressions. A TqRegex is ICU's own object. */

TqRegex *TqRegexOpen(const UniChar *text, CFIndex length, unsigned options, const char **error) {
    static const uint32_t flags[] = {UREGEX_CASE_INSENSITIVE, UREGEX_COMMENTS, UREGEX_LITERAL, UREGEX_DOTALL, UREGEX_MULTILINE, UREGEX_UNIX_LINES,
                                     UREGEX_UWORD};
    uint32_t wanted = 0;
    for (int i = 0; i < LENGTH(flags); i++)
        if (options & 1u << i)
            wanted |= flags[i];
    UErrorCode code = U_ZERO_ERROR;
    URegularExpression *made = length > INT32_MAX ? NULL : uregex_open((const UChar *)text, (int32_t)length, wanted, NULL, &code);
    if (made && U_SUCCESS(code))
        return (TqRegex *)made;
    if (error)
        *error = u_errorName(code);
    uregex_close(made);
    return NULL;
}
TqRegex *TqRegexClone(const TqRegex *regex) {
    UErrorCode code = U_ZERO_ERROR;
    return (TqRegex *)uregex_clone((const URegularExpression *)regex, &code);
}
void TqRegexClose(TqRegex *regex) { uregex_close((URegularExpression *)regex); }
int TqRegexGroups(const TqRegex *regex) {
    UErrorCode code = U_ZERO_ERROR;
    return uregex_groupCount((URegularExpression *)(uintptr_t)regex, &code);
}
int TqRegexGroupNamed(const TqRegex *regex, const char *name) {
    UErrorCode code = U_ZERO_ERROR;
    int number = uregex_groupNumberFromCName((URegularExpression *)(uintptr_t)regex, name, -1, &code);
    return U_SUCCESS(code) ? number : -1;
}

typedef struct {
    TqRegexTake take;
    void *info;
    bool stopped;
} Watch;
static UBool on_progress(const void *context, int64_t index) {
    Watch *watch = (Watch *)(uintptr_t)context;
    (void)index;
    if (!watch->stopped && !watch->take(NULL, 0, 1, watch->info))
        watch->stopped = true;
    return !watch->stopped;
}
static UBool on_steps(const void *context, int32_t steps) { return on_progress(context, steps); }

void TqRegexRun(TqRegex *regex, const UniChar *text, CFIndex length, CFRange range, unsigned options, TqRegexTake take, void *info) {
    URegularExpression *own = (URegularExpression *)regex;
    UErrorCode code = U_ZERO_ERROR;
    Watch watch = {take, info, false};
    int groups = uregex_groupCount(own, &code) + 1;
    CFRange *ranges = calloc((size_t)groups, sizeof *ranges);
    uregex_setText(own, (const UChar *)text, (int32_t)length, &code);
    uregex_setRegion(own, (int32_t)range.location, (int32_t)(range.location + range.length), &code);
    uregex_useTransparentBounds(own, options & 8 ? true : false, &code);
    uregex_useAnchoringBounds(own, options & 16 ? false : true, &code);
    if (options & 1) {
        uregex_setFindProgressCallback(own, on_progress, &watch, &code);
        uregex_setMatchCallback(own, on_steps, &watch, &code);
    }
    unsigned flags = 0;
    while (!watch.stopped && U_SUCCESS(code)) {
        bool found = options & 4 ? uregex_lookingAt(own, -1, &code) : uregex_findNext(own, &code);
        flags = (uregex_hitEnd(own, &code) ? 4u : 0) | (uregex_requireEnd(own, &code) ? 8u : 0);
        if (!found || U_FAILURE(code))
            break;
        for (int i = 0; i < groups; i++) {
            int32_t from = uregex_start(own, i, &code), to = uregex_end(own, i, &code);
            ranges[i] = from < 0 ? CFRangeMake(kCFNotFound, 0) : CFRangeMake(from, to - from);
        }
        if (!take(ranges, groups, flags, info))
            watch.stopped = true;
        if (options & 4)
            break;
    }
    free(ranges);
    if (!watch.stopped && options & 2)
        take(NULL, 0, 2 | flags | (U_FAILURE(code) ? 16u : 0), info);
}
