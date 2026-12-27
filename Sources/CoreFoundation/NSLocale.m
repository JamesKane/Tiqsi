/* SPDX-License-Identifier: BSD-2-Clause */
/* NSLocale and CFLocale (docs/lld/locale-seam.md §2, §3). */
#include <CoreFoundation/CFCalendar.h>
#include <CoreFoundation/CFPreferences.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSCalendar.h>
#import <Foundation/NSCharacterSet.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSLocale.h>
#import <Foundation/NSString.h>
#import <Foundation/NSValue.h>

#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>

#include "TqBundle.h"
#include "TqLocale.h"
#include "TqRuntime.h"
#include "TqUncounted.h"

#define KEY(NAME, VALUE)                                                                            \
    const CFLocaleKey kCFLocale##NAME = CFSTR(VALUE);                                               \
    NSLocaleKey const NSLocale##NAME = @VALUE
KEY(Identifier, "kCFLocaleIdentifierKey");
KEY(LanguageCode, "kCFLocaleLanguageCodeKey");
KEY(CountryCode, "kCFLocaleCountryCodeKey");
KEY(ScriptCode, "kCFLocaleScriptCodeKey");
KEY(VariantCode, "kCFLocaleVariantCodeKey");
KEY(ExemplarCharacterSet, "kCFLocaleExemplarCharacterSetKey");
KEY(Calendar, "kCFLocaleCalendarKey");
KEY(CollationIdentifier, "collation");
KEY(UsesMetricSystem, "kCFLocaleUsesMetricSystemKey");
KEY(MeasurementSystem, "kCFLocaleMeasurementSystemKey");
KEY(DecimalSeparator, "kCFLocaleDecimalSeparatorKey");
KEY(GroupingSeparator, "kCFLocaleGroupingSeparatorKey");
KEY(CurrencySymbol, "kCFLocaleCurrencySymbolKey");
KEY(CurrencyCode, "currency");
KEY(CollatorIdentifier, "kCFLocaleCollatorIdentifierKey");
KEY(QuotationBeginDelimiterKey, "kCFLocaleQuotationBeginDelimiterKey");
KEY(QuotationEndDelimiterKey, "kCFLocaleQuotationEndDelimiterKey");
KEY(AlternateQuotationBeginDelimiterKey, "kCFLocaleAlternateQuotationBeginDelimiterKey");
KEY(AlternateQuotationEndDelimiterKey, "kCFLocaleAlternateQuotationEndDelimiterKey");
const CFLocaleKey kCFLocaleCalendarIdentifier = CFSTR("calendar");
const CFNotificationName kCFLocaleCurrentLocaleDidChangeNotification = CFSTR("kCFLocaleCurrentLocaleDidChangeNotification");
NSNotificationName const NSCurrentLocaleDidChangeNotification = @"kCFLocaleCurrentLocaleDidChangeNotification";

#define CALENDAR(NAME, VALUE)                                                                       \
    const CFCalendarIdentifier kCF##NAME##Calendar = CFSTR(VALUE);                                  \
    NSString *const NS##NAME##Calendar = @VALUE
CALENDAR(Gregorian, "gregorian");
CALENDAR(Buddhist, "buddhist");
CALENDAR(Chinese, "chinese");
CALENDAR(Hebrew, "hebrew");
CALENDAR(Islamic, "islamic");
CALENDAR(IslamicCivil, "islamic-civil");
CALENDAR(Japanese, "japanese");
CALENDAR(RepublicOfChina, "roc");
CALENDAR(Persian, "persian");
CALENDAR(Indian, "indian");
CALENDAR(ISO8601, "iso8601");
const CFCalendarIdentifier kCFIslamicTabularCalendar = CFSTR("islamic-tbla");
const CFCalendarIdentifier kCFIslamicUmmAlQuraCalendar = CFSTR("islamic-umalqura");

/* ---- The object */

struct TqLocale {
    TqInstance base;
    CFStringRef identifier;
    char name[TqLongestIdentifier]; /* the same in ASCII */
    pthread_mutex_t lock;           /* of what follows */
    CFMutableDictionaryRef answers; /* kCFNull is a known absence */
    bool has_numbers;
    TqNumberSymbols numbers;
    pthread_mutex_t collating;      /* held while the collator is used */
    TqCollator *collator;
};

@interface TqConcreteLocale : NSLocale
@end
@interface TqCurrentLocale : NSLocale
@end
@interface TqLocalePlaceholder : NSLocale
@end
TQ_DECLARE_CLASS(TqConcreteLocale);
TQ_DECLARE_CLASS(TqCurrentLocale);
TQ_DECLARE_CLASS(TqLocalePlaceholder);
static const TqInstance placeholder = {TQ_CLASS_ADDRESS(TqLocalePlaceholder), TqTypeLocale};
static const TqInstance following = {TQ_CLASS_ADDRESS(TqCurrentLocale), TqTypeLocale};

void TqCopyText(char *to, const char *from, size_t size) {
    size_t length = strnlen(from, size - 1);
    memcpy(to, from, length);
    to[length] = 0;
}

static pthread_mutex_t table_lock = PTHREAD_MUTEX_INITIALIZER;

TqLocale *TqLocaleNamed(CFStringRef identifier) {
    static CFMutableDictionaryRef table;
    CFStringRef canonical = CFLocaleCreateCanonicalLocaleIdentifierFromString(NULL, identifier);
    if (!canonical)
        canonical = CFStringCreateCopy(NULL, identifier);
    pthread_mutex_lock(&table_lock);
    if (!table)
        table = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    TqLocale *locale = (TqLocale *)CFDictionaryGetValue(table, canonical);
    if (!locale) {
        locale = TqCreate(NULL, TQ_CLASS_ADDRESS(TqConcreteLocale), TqTypeLocale, sizeof *locale);
        if (!locale)
            TqFail("no memory for a locale");
        locale->identifier = CFRetain(canonical);
        if (!CFStringGetCString(canonical, locale->name, sizeof locale->name, kCFStringEncodingASCII))
            *locale->name = 0;
        locale->answers = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        pthread_mutex_init(&locale->lock, NULL);
        pthread_mutex_init(&locale->collating, NULL);
        CFDictionarySetValue(table, canonical, locale);
        CFRelease(locale); /* the table has it, for ever */
    }
    pthread_mutex_unlock(&table_lock);
    CFRelease(canonical);
    return locale;
}

TqLocale *TqLocaleOf(CFTypeRef object) {
    if (!object)
        return NULL;
    if (TQ_IS(object, TqConcreteLocale))
        return (TqLocale *)object;
    if (object == (CFTypeRef)&following)
        return TqLocaleCurrent();
    if (![(id)object isKindOfClass:[NSLocale class]])
        return NULL;
    NSString *identifier = [(NSLocale *)object localeIdentifier];
    return TqLocaleNamed(identifier ? (CFStringRef)identifier : CFSTR(""));
}

const char *TqLocaleName(const TqLocale *locale) { return locale->name; }

const TqNumberSymbols *TqLocaleNumbers(TqLocale *locale) {
    pthread_mutex_lock(&locale->lock);
    if (!locale->has_numbers) {
        TqDataNumberSymbols(locale->name, &locale->numbers);
        locale->has_numbers = true;
    }
    pthread_mutex_unlock(&locale->lock);
    return &locale->numbers;
}

/* ---- The current one */

static CFStringRef copy_current_identifier(void) {
    CFPropertyListRef chosen = CFPreferencesCopyAppValue(CFSTR("AppleLocale"), kCFPreferencesCurrentApplication);
    if (chosen && CFGetTypeID(chosen) == CFStringGetTypeID())
        return chosen;
    if (chosen)
        CFRelease(chosen);
    const char *variables[] = {"LC_ALL", "LC_CTYPE", "LANG"};
    for (int i = 0; i < 3; i++) {
        const char *value = getenv(variables[i]);
        if (!value || !*value)
            continue;
        char name[TqLongestIdentifier];
        TqCopyText(name, value, sizeof name);
        name[strcspn(name, ".@")] = 0;
        if (*name && strcmp(name, "C") && strcmp(name, "POSIX") && strcmp(name, "UTF-8")) /* the last is a Mac's terminal's */
            return CFStringCreateWithCString(NULL, name, kCFStringEncodingASCII);
        break; /* the first that is set decides */
    }
    CFArrayRef languages = TqLanguagesCopyPreferred();
    char language[TqLongestIdentifier] = "en", full[TqLongestIdentifier], part[16], region[16];
    if (CFArrayGetCount(languages))
        CFStringGetCString(CFArrayGetValueAtIndex(languages, 0), language, sizeof language, kCFStringEncodingASCII);
    CFRelease(languages);
    TqDataLikely(language, full, sizeof full);
    TqDataPart(language, TqPartRegion, region, sizeof region);
    TqDataPart(*region ? language : full, TqPartRegion, region, sizeof region);
    TqDataPart(full, TqPartLanguage, part, sizeof part);
    return *part ? CFStringCreateWithFormat(NULL, NULL, CFSTR("%s%s%s"), part, *region ? "_" : "", region) : CFSTR("en_US");
}

TqLocale *TqLocaleCurrent(void) {
    static TqLocale *_Atomic last;
    CFStringRef identifier = copy_current_identifier();
    TqLocale *locale = last;
    if (!locale || !CFEqual(locale->identifier, identifier)) /* one that is not canonical is made so each time */
        last = locale = TqLocaleNamed(identifier);
    CFRelease(identifier);
    return locale;
}

/* ---- Answers */

static CFStringRef copy_part(const char *name, TqLocalePart part, bool always) {
    char text[TqLongestIdentifier];
    TqDataPart(name, part, text, sizeof text);
    return *text || always ? CFStringCreateWithCString(NULL, text, kCFStringEncodingASCII) : NULL;
}
static CFStringRef copy_ascii(const char *text) { return CFStringCreateWithCString(NULL, text, kCFStringEncodingASCII); }
static CFStringRef copy_symbol(const UniChar text[8]) {
    CFIndex length = 0;
    while (length < 8 && text[length])
        length++;
    return CFStringCreateWithCharacters(NULL, text, length);
}

/* The measures of no locale at all are American, as on a Mac. */
static int measures(const TqLocale *locale) { return !*locale->name ? 1 : strcmp(locale->name, "root") ? TqDataMeasures(locale->name) : 0; }

static CFTypeRef copy_answer(TqLocale *locale, CFStringRef key) {
    const char *name = locale->name;
    char text[TqLongestIdentifier], currency[4];
#define IS(NAME) CFEqual(key, kCFLocale##NAME)
    if (IS(LanguageCode))
        return !strcmp(name, "root") ? CFSTR("root") : copy_part(name, TqPartLanguage, true);
    if (IS(CountryCode))
        return copy_part(name, TqPartRegion, false);
    if (IS(ScriptCode))
        return copy_part(name, TqPartScript, false);
    if (IS(VariantCode))
        return copy_part(name, TqPartVariant, false);
    if (IS(ExemplarCharacterSet))
        return TqDataCopyLetters(name);
    if (IS(CalendarIdentifier) || IS(Calendar)) {
        TqDataCalendar(name, text, sizeof text);
        CFStringRef identifier = copy_ascii(text);
        if (IS(CalendarIdentifier))
            return identifier;
        CFCalendarRef calendar = CFCalendarCreateWithIdentifier(NULL, identifier);
        if (calendar)
            CFCalendarSetLocale(calendar, (CFLocaleRef)(void *)locale);
        CFRelease(identifier);
        return calendar;
    }
    if (IS(CollationIdentifier))
        return copy_ascii(TqDataKeyword(name, "collation", text, sizeof text) ? text : "standard");
    if (IS(UsesMetricSystem))
        return CFRetain(measures(locale) == 1 ? kCFBooleanFalse : kCFBooleanTrue);
    if (IS(MeasurementSystem))
        return CFRetain(measures(locale) == 1 ? CFSTR("U.S.") : measures(locale) == 2 ? CFSTR("U.K.") : CFSTR("Metric"));
    if (IS(DecimalSeparator))
        return copy_symbol(TqLocaleNumbers(locale)->decimal);
    if (IS(GroupingSeparator))
        return copy_symbol(TqLocaleNumbers(locale)->group);
    if (IS(CurrencyCode))
        return TqDataCurrency(name, currency) ? copy_ascii(currency) : NULL;
    if (IS(CurrencySymbol)) {
        CFStringRef symbol = TqDataCurrency(name, currency) ? TqDataCopyName(name, TqNameCurrencySymbol, NULL, currency) : NULL;
        return symbol ? symbol : CFStringCreateWithCharacters(NULL, (const UniChar[]){0xA4}, 1);
    }
    if (IS(QuotationBeginDelimiterKey))
        return TqDataCopyQuote(name, TqQuoteBegin);
    if (IS(QuotationEndDelimiterKey))
        return TqDataCopyQuote(name, TqQuoteEnd);
    if (IS(AlternateQuotationBeginDelimiterKey))
        return TqDataCopyQuote(name, TqOtherQuoteBegin);
    if (IS(AlternateQuotationEndDelimiterKey))
        return TqDataCopyQuote(name, TqOtherQuoteEnd);
#undef IS
    return NULL;
}

/* Not retained: the locale keeps it. */
static CFTypeRef answer(TqLocale *locale, CFStringRef key) {
    if (!key)
        return NULL;
    if (CFEqual(key, kCFLocaleIdentifier) || CFEqual(key, kCFLocaleCollatorIdentifier))
        return locale->identifier;
    pthread_mutex_lock(&locale->lock);
    CFTypeRef found = CFDictionaryGetValue(locale->answers, key);
    pthread_mutex_unlock(&locale->lock);
    if (!found) {
        CFTypeRef made = copy_answer(locale, key);
        pthread_mutex_lock(&locale->lock);
        CFDictionaryAddValue(locale->answers, key, made ? made : kCFNull);
        found = CFDictionaryGetValue(locale->answers, key);
        pthread_mutex_unlock(&locale->lock);
        if (made)
            CFRelease(made);
    }
    return found == kCFNull ? NULL : found;
}

static CFStringRef copy_display_name(TqLocale *locale, CFStringRef key, CFStringRef value) {
    char text[TqLongestIdentifier];
    if (!key || !value || !CFStringGetCString(value, text, sizeof text, kCFStringEncodingASCII) || !*text)
        return NULL;
    const char *name = locale->name;
#define IS(NAME) CFEqual(key, kCFLocale##NAME)
    if (IS(Identifier))
        return TqDataCopyName(name, TqNameLocale, NULL, text);
    if (IS(LanguageCode))
        return TqDataCopyName(name, TqNameLanguage, NULL, text);
    if (IS(CountryCode))
        return TqDataCopyName(name, TqNameRegion, NULL, text);
    if (IS(ScriptCode))
        return TqDataCopyName(name, TqNameScript, NULL, text);
    if (IS(VariantCode))
        return TqDataCopyName(name, TqNameVariant, NULL, text);
    if (IS(CalendarIdentifier) || IS(Calendar))
        return TqDataCopyName(name, TqNameKeyword, "calendar", text);
    if (IS(CollationIdentifier))
        return TqDataCopyName(name, TqNameKeyword, "collation", text);
    if (IS(CurrencyCode))
        return TqDataCopyName(name, TqNameCurrency, NULL, text);
    if (IS(CurrencySymbol))
        return TqDataCopyName(name, TqNameCurrencySymbol, NULL, text);
#undef IS
    return NULL;
}

/* ---- Comparing (§4 there) */

/* The text of a range, without what no reader sees if asked. */
static void take(TqUnits *text, CFStringRef string, CFRange range) {
    TqReader reader;
    TqReaderOpen(&reader, string);
    TqUnitsPutRange(text, &reader, range);
}
static bool is_unseen(UniChar unit) { return unit == 0xAD || (unit >= 0x200B && unit <= 0x200F) || (unit >= 0x2060 && unit <= 0x2064) || unit == 0xFEFF; }
static bool is_digit(UniChar unit) { return unit >= '0' && unit <= '9'; }
static CFComparisonResult compare_units(const TqUnits *a, const TqUnits *b, bool digits, bool with_unseen) {
    CFIndex i = 0, j = 0;
    for (;; i++, j++) {
        while (!with_unseen && i < a->length && is_unseen(a->units[i]))
            i++;
        while (!with_unseen && j < b->length && is_unseen(b->units[j]))
            j++;
        if (i >= a->length || j >= b->length)
            return i < a->length ? kCFCompareGreaterThan : j < b->length ? kCFCompareLessThan : kCFCompareEqualTo;
        if (a->units[i] == b->units[j])
            continue;
        if (digits && a->length != b->length && is_digit(a->units[i]) && is_digit(b->units[j])) /* 1 before 01 */
            return a->length < b->length ? kCFCompareLessThan : kCFCompareGreaterThan;
        return a->units[i] < b->units[j] ? kCFCompareLessThan : kCFCompareGreaterThan;
    }
}

CFOptionFlags TqOptionsInLocale(CFOptionFlags options, TqLocale *locale) {
    return locale && options & TqCaseInsensitive && (!strncmp(locale->name, "tr", 2) || !strncmp(locale->name, "az", 2)) ? options | TqTurkic : options;
}

CFComparisonResult TqCompareInLocale(CFStringRef a, CFRange range, CFStringRef b, CFOptionFlags options, TqLocale *locale) {
    options = TqOptionsInLocale(options, locale);
    CFComparisonResult plain = TqStringCompare(a, range, b, options);
    if (!locale || plain == kCFCompareEqualTo)
        return plain;
    bool taken = !pthread_mutex_trylock(&locale->collating);
    if (taken && !locale->collator)
        locale->collator = TqCollatorOpen(locale->name);
    TqCollator *collator = taken ? locale->collator : TqCollatorOpen(locale->name);
    if (collator) {
        TQ_UNITS(x);
        TQ_UNITS(y);
        take(&x, a, range);
        take(&y, b, CFRangeMake(0, CFStringGetLength(b)));
        bool digits = options & TqNumeric, last_step = options & (TqForcedOrdering | TqLiteral);
#define COLLATE(LEVEL, CASE) TqCollate(collator, LEVEL, CASE, digits, x.units, x.length, y.units, y.length)
        int order = COLLATE(TqLevelPrimary, false);
        if (!order)
            order = COLLATE(options & TqDiacriticInsensitive ? TqLevelPrimary : TqLevelSecondary, !(options & TqCaseInsensitive));
        if (!order && last_step)
            order = COLLATE(TqLevelTertiary, true);
        plain = order ? order : last_step ? compare_units(&x, &y, digits, options & TqForcedOrdering) : kCFCompareEqualTo;
#undef COLLATE
    }
    if (taken)
        pthread_mutex_unlock(&locale->collating);
    else
        TqCollatorClose(collator);
    return plain;
}

/* ---- Case (§5 there) */

CFStringRef TqCreateInCase(CFStringRef string, TqLocaleCase to, TqLocale *locale) {
    static const char *const special[] = {"tr", "az", "lt", "el", "hy", "nl"};
    if (!locale)
        return NULL;
    for (size_t i = 0; i < sizeof special / sizeof *special; i++)
        if (!strncmp(locale->name, special[i], 2) && !(locale->name[2] >= 'a' && locale->name[2] <= 'z')) {
            TQ_UNITS(text);
            take(&text, string, CFRangeMake(0, CFStringGetLength(string)));
            return TqDataCopyInCase(locale->name, to, text.units, text.length);
        }
    return NULL;
}

/* ---- Numbers (§6 there) */

static void put_symbol(TqUnits *text, const UniChar symbol[8]) {
    for (int i = 0; i < 8 && symbol[i]; i++)
        TqUnitsPut(text, symbol[i]);
}

void TqPutNumberInLocale(TqUnits *text, const char *number, size_t length, size_t width, bool left, TqLocale *locale) {
    const TqNumberSymbols *symbols = TqLocaleNumbers(locale);
    TQ_UNITS(made);
    size_t i = 0;
    if (number[i] == '-' || number[i] == '+')
        put_symbol(&made, number[i++] == '-' ? symbols->minus : symbols->plus);
    else if (number[i] == ' ')
        TqUnitsPut(&made, number[i++]);
    if (number[i] == 'i' || number[i] == 'I' || number[i] == 'n' || number[i] == 'N') {
        put_symbol(&made, number[i] == 'i' || number[i] == 'I' ? symbols->infinity : symbols->nan);
        i = length;
    }
    size_t digits = strspn(number + i, "0123456789");
    if (digits > length - i)
        digits = length - i;
    int first = symbols->first_group, others = symbols->other_groups;
    bool grouped = first > 0 && digits >= (size_t)(first + symbols->least_grouped);
    for (size_t left_over = digits; left_over > 0; left_over--) {
        TqUnitsPut(&made, (UniChar)(symbols->zero + number[i++] - '0'));
        size_t after = left_over - 1;
        if (grouped && after >= (size_t)first && (after - (size_t)first) % (size_t)others == 0)
            put_symbol(&made, symbols->group);
    }
    for (; i < length; i++) {
        char c = number[i];
        if (c >= '0' && c <= '9')
            TqUnitsPut(&made, (UniChar)(symbols->zero + c - '0'));
        else if (c == '.')
            put_symbol(&made, symbols->decimal);
        else if (c == 'e' || c == 'E')
            put_symbol(&made, symbols->exponent);
        else if (c == '-' || c == '+')
            put_symbol(&made, c == '-' ? symbols->minus : symbols->plus);
        else
            TqUnitsPut(&made, (uint8_t)c);
    }
    size_t space = width > (size_t)made.length ? width - (size_t)made.length : 0;
    for (size_t k = 0; !left && k < space; k++)
        TqUnitsPut(text, ' ');
    for (CFIndex k = 0; k < made.length; k++)
        TqUnitsPut(text, made.units[k]);
    for (size_t k = 0; left && k < space; k++)
        TqUnitsPut(text, ' ');
}

/* ---- CFLocale */

static inline CFLocaleRef cf(const TqLocale *locale) { return (CFLocaleRef)(const void *)locale; }

CFTypeID CFLocaleGetTypeID(void) { return TqTypeLocale; }
CFLocaleRef CFLocaleGetSystem(void) { return cf(TqLocaleNamed(CFSTR(""))); }
CFLocaleRef CFLocaleCopyCurrent(void) { return CFRetain(cf(TqLocaleCurrent())); }
CFArrayRef CFLocaleCopyAvailableLocaleIdentifiers(void) { return TqDataCopyList(TqListLocales); }
CFArrayRef CFLocaleCopyISOLanguageCodes(void) { return TqDataCopyList(TqListLanguages); }
CFArrayRef CFLocaleCopyISOCountryCodes(void) { return TqDataCopyList(TqListRegions); }
CFArrayRef CFLocaleCopyISOCurrencyCodes(void) { return TqDataCopyList(TqListCurrencies); }
CFArrayRef CFLocaleCopyCommonISOCurrencyCodes(void) { return TqDataCopyList(TqListCommonCurrencies); }
CFArrayRef CFLocaleCopyPreferredLanguages(void) { return TqLanguagesCopyPreferred(); }

CFLocaleIdentifier CFLocaleCreateLocaleIdentifierFromWindowsLocaleCode(CFAllocatorRef allocator, uint32_t code) {
    char text[TqLongestIdentifier];
    return TqDataFromWindowsCode(code, text, sizeof text) ? CFStringCreateWithCString(allocator, text, kCFStringEncodingASCII) : NULL;
}
static bool get_ascii(CFStringRef string, char *text, size_t size) {
    return string && CFStringGetCString(string, text, (CFIndex)size, kCFStringEncodingASCII);
}
uint32_t CFLocaleGetWindowsLocaleCodeFromLocaleIdentifier(CFLocaleIdentifier identifier) {
    char text[TqLongestIdentifier];
    return get_ascii(identifier, text, sizeof text) ? TqDataWindowsCode(text) : 0;
}
static CFLocaleLanguageDirection direction(CFStringRef language, bool of_lines) {
    char text[TqLongestIdentifier];
    return get_ascii(language, text, sizeof text) ? TqDataDirection(text, of_lines) : kCFLocaleLanguageDirectionUnknown;
}
CFLocaleLanguageDirection CFLocaleGetLanguageCharacterDirection(CFStringRef language) { return direction(language, false); }
CFLocaleLanguageDirection CFLocaleGetLanguageLineDirection(CFStringRef language) { return direction(language, true); }

static void take_keyword(const char *key, const char *value, void *info) {
    CFStringRef name = copy_ascii(key), text = copy_ascii(value);
    if (name && text)
        CFDictionarySetValue(info, name, text);
    if (name)
        CFRelease(name);
    if (text)
        CFRelease(text);
}
CFDictionaryRef CFLocaleCreateComponentsFromLocaleIdentifier(CFAllocatorRef allocator, CFLocaleIdentifier identifier) {
    CFMutableDictionaryRef parts = CFDictionaryCreateMutable(allocator, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    const CFStringRef keys[] = {kCFLocaleLanguageCode, kCFLocaleScriptCode, kCFLocaleCountryCode, kCFLocaleVariantCode};
    char text[TqLongestIdentifier];
    if (get_ascii(identifier, text, sizeof text)) {
        for (int part = TqPartLanguage; part <= TqPartVariant; part++) {
            CFStringRef value = copy_part(text, part, false);
            if (value) {
                CFDictionarySetValue(parts, keys[part], value);
                CFRelease(value);
            }
        }
        TqDataKeywords(text, take_keyword, parts);
    }
    return parts;
}

CFLocaleIdentifier CFLocaleCreateLocaleIdentifierFromComponents(CFAllocatorRef allocator, CFDictionaryRef parts) {
    if (!parts)
        return NULL;
    const CFStringRef order[] = {kCFLocaleLanguageCode, kCFLocaleScriptCode, kCFLocaleCountryCode, kCFLocaleVariantCode};
    char texts[4][TqLongestIdentifier] = {{0}}, result[4 * TqLongestIdentifier];
    for (int i = 0; i < 4; i++)
        get_ascii(CFDictionaryGetValue(parts, order[i]), texts[i], sizeof texts[i]);
    const char *variant = texts[3];
    snprintf(result, TqLongestIdentifier, "%s%s%s%s%s%s%s", texts[0], *texts[1] ? "_" : "", texts[1], *texts[2] || *variant ? "_" : "", texts[2],
             *variant ? "_" : "", variant);
    for (id key in (NSDictionary *)parts) {
        id value = [(NSDictionary *)parts objectForKey:key];
        char name[TqLongestIdentifier], text[TqLongestIdentifier];
        if (CFEqual(key, order[0]) || CFEqual(key, order[1]) || CFEqual(key, order[2]) || CFEqual(key, order[3]))
            continue;
        if ([key isEqual:NSLocaleCalendar]) {
            key = (id)kCFLocaleCalendarIdentifier;
            value = [value isKindOfClass:[NSCalendar class]] ? [value calendarIdentifier] : value;
        }
        if ([key isKindOfClass:[NSString class]] && [value isKindOfClass:[NSString class]] && get_ascii((CFStringRef)key, name, sizeof name) &&
            get_ascii((CFStringRef)value, text, sizeof text))
            TqDataSetKeyword(result, sizeof result, name, text);
    }
    return CFStringCreateWithCString(allocator, result, kCFStringEncodingASCII);
}

CFLocaleRef CFLocaleCreate(CFAllocatorRef allocator, CFLocaleIdentifier identifier) {
    (void)allocator;
    return identifier ? CFRetain(cf(TqLocaleNamed(identifier))) : NULL;
}
CFLocaleRef CFLocaleCreateCopy(CFAllocatorRef allocator, CFLocaleRef locale) {
    (void)allocator;
    return CFRetain(locale);
}
CFLocaleIdentifier CFLocaleGetIdentifier(CFLocaleRef locale) { return TqLocaleOf(locale)->identifier; }
CFTypeRef CFLocaleGetValue(CFLocaleRef locale, CFLocaleKey key) { return answer(TqLocaleOf(locale), key); }
CFStringRef CFLocaleCopyDisplayNameForPropertyValue(CFLocaleRef locale, CFLocaleKey key, CFStringRef value) {
    return copy_display_name(TqLocaleOf(locale), key, value);
}

/* ---- NSLocale */

@implementation NSLocale
+ (instancetype)allocWithZone:(NSZone *)zone {
    return self == [NSLocale class] ? (id)&placeholder : [super allocWithZone:zone];
}
- (CFTypeID)tq_typeID { return TqTypeLocale; }
- (instancetype)init { return [self initWithLocaleIdentifier:@""]; }
- (instancetype)initWithLocaleIdentifier:(NSString *)identifier { /* of a program's subclass */
    (void)identifier;
    return [super init];
}
- (id)objectForKey:(NSLocaleKey)key {
    (void)key;
    TqRaise(TqInvalidArgument, "*** -[%s %s]: method only defined for abstract class.  Define -[%s %s]!", object_getClassName(self),
            sel_getName(_cmd), object_getClassName(self), sel_getName(_cmd));
}
- (NSString *)displayNameForKey:(NSLocaleKey)key value:(id)value {
    if ([value isKindOfClass:[NSCalendar class]])
        value = [value calendarIdentifier];
    return [value isKindOfClass:[NSString class]]
               ? [(NSString *)copy_display_name(TqLocaleOf(self), (CFStringRef)key, (CFStringRef)value) autorelease] : nil;
}
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}
- (BOOL)isEqual:(id)object {
    return self == object || ([object isKindOfClass:[NSLocale class]] && [[self localeIdentifier] isEqual:[object localeIdentifier]]);
}
- (NSUInteger)hash { return [[self localeIdentifier] hash]; }
@end

@implementation NSLocale (NSExtendedLocale)
- (NSString *)localeIdentifier { return [self objectForKey:NSLocaleIdentifier]; }
- (NSString *)languageCode { return [self objectForKey:NSLocaleLanguageCode]; }
- (NSString *)countryCode { return [self objectForKey:NSLocaleCountryCode]; }
- (NSString *)regionCode { return [self countryCode]; }
- (NSString *)scriptCode { return [self objectForKey:NSLocaleScriptCode]; }
- (NSString *)variantCode { return [self objectForKey:NSLocaleVariantCode]; }
- (NSString *)languageIdentifier {
    NSString *language = [self languageCode], *script = [self scriptCode], *region = [self countryCode];
    if ([script length])
        language = [NSString stringWithFormat:@"%@-%@", language, script];
    return [region length] ? [NSString stringWithFormat:@"%@-%@", language, region] : language;
}
- (NSCharacterSet *)exemplarCharacterSet { return [self objectForKey:NSLocaleExemplarCharacterSet]; }
- (NSString *)calendarIdentifier { return [[self objectForKey:NSLocaleCalendar] calendarIdentifier]; }
- (NSString *)collationIdentifier { return [self objectForKey:NSLocaleCollationIdentifier]; }
- (BOOL)usesMetricSystem { return [[self objectForKey:NSLocaleUsesMetricSystem] boolValue]; }
- (NSString *)decimalSeparator { return [self objectForKey:NSLocaleDecimalSeparator]; }
- (NSString *)groupingSeparator { return [self objectForKey:NSLocaleGroupingSeparator]; }
- (NSString *)currencySymbol { return [self objectForKey:NSLocaleCurrencySymbol]; }
- (NSString *)currencyCode { return [self objectForKey:NSLocaleCurrencyCode]; }
- (NSString *)collatorIdentifier { return [self objectForKey:NSLocaleCollatorIdentifier]; }
- (NSString *)quotationBeginDelimiter { return [self objectForKey:NSLocaleQuotationBeginDelimiterKey]; }
- (NSString *)quotationEndDelimiter { return [self objectForKey:NSLocaleQuotationEndDelimiterKey]; }
- (NSString *)alternateQuotationBeginDelimiter { return [self objectForKey:NSLocaleAlternateQuotationBeginDelimiterKey]; }
- (NSString *)alternateQuotationEndDelimiter { return [self objectForKey:NSLocaleAlternateQuotationEndDelimiterKey]; }

- (NSString *)localizedStringForLocaleIdentifier:(NSString *)value { return [self displayNameForKey:NSLocaleIdentifier value:value]; }
- (NSString *)localizedStringForLanguageCode:(NSString *)value { return [self displayNameForKey:NSLocaleLanguageCode value:value]; }
- (NSString *)localizedStringForCountryCode:(NSString *)value { return [self displayNameForKey:NSLocaleCountryCode value:value]; }
- (NSString *)localizedStringForScriptCode:(NSString *)value { return [self displayNameForKey:NSLocaleScriptCode value:value]; }
- (NSString *)localizedStringForVariantCode:(NSString *)value { return [self displayNameForKey:NSLocaleVariantCode value:value]; }
- (NSString *)localizedStringForCalendarIdentifier:(NSString *)value { return [self displayNameForKey:NSLocaleCalendar value:value]; }
- (NSString *)localizedStringForCollationIdentifier:(NSString *)value {
    return [self displayNameForKey:NSLocaleCollationIdentifier value:value];
}
- (NSString *)localizedStringForCurrencyCode:(NSString *)value { return [self displayNameForKey:NSLocaleCurrencyCode value:value]; }
- (NSString *)localizedStringForCollatorIdentifier:(NSString *)value { return [self displayNameForKey:NSLocaleIdentifier value:value]; }
@end

@implementation NSLocale (NSLocaleCreation)
+ (NSLocale *)autoupdatingCurrentLocale { return (id)&following; }
+ (NSLocale *)currentLocale { return (id)TqLocaleCurrent(); }
+ (NSLocale *)systemLocale { return (id)CFLocaleGetSystem(); }
+ (instancetype)localeWithLocaleIdentifier:(NSString *)identifier {
    return identifier ? [[[self alloc] initWithLocaleIdentifier:identifier] autorelease] : nil;
}
@end

@implementation NSLocale (NSLocaleGeneralInfo)
+ (NSArray *)availableLocaleIdentifiers { return [(NSArray *)CFLocaleCopyAvailableLocaleIdentifiers() autorelease]; }
+ (NSArray *)ISOLanguageCodes { return [(NSArray *)CFLocaleCopyISOLanguageCodes() autorelease]; }
+ (NSArray *)ISOCountryCodes { return [(NSArray *)CFLocaleCopyISOCountryCodes() autorelease]; }
+ (NSArray *)ISOCurrencyCodes { return [(NSArray *)CFLocaleCopyISOCurrencyCodes() autorelease]; }
+ (NSArray *)commonISOCurrencyCodes { return [(NSArray *)CFLocaleCopyCommonISOCurrencyCodes() autorelease]; }
+ (NSArray *)preferredLanguages { return [(NSArray *)CFLocaleCopyPreferredLanguages() autorelease]; }
+ (NSDictionary *)componentsFromLocaleIdentifier:(NSString *)identifier {
    return [(NSDictionary *)CFLocaleCreateComponentsFromLocaleIdentifier(NULL, (CFStringRef)identifier) autorelease];
}
+ (NSString *)localeIdentifierFromComponents:(NSDictionary *)parts {
    return [(NSString *)CFLocaleCreateLocaleIdentifierFromComponents(NULL, (CFDictionaryRef)parts) autorelease];
}
+ (NSString *)canonicalLocaleIdentifierFromString:(NSString *)identifier {
    return [(NSString *)CFLocaleCreateCanonicalLocaleIdentifierFromString(NULL, (CFStringRef)identifier) autorelease];
}
+ (NSString *)canonicalLanguageIdentifierFromString:(NSString *)identifier {
    return [(NSString *)CFLocaleCreateCanonicalLanguageIdentifierFromString(NULL, (CFStringRef)identifier) autorelease];
}
+ (NSString *)localeIdentifierFromWindowsLocaleCode:(uint32_t)code {
    return [(NSString *)CFLocaleCreateLocaleIdentifierFromWindowsLocaleCode(NULL, code) autorelease];
}
+ (uint32_t)windowsLocaleCodeFromLocaleIdentifier:(NSString *)identifier {
    return CFLocaleGetWindowsLocaleCodeFromLocaleIdentifier((CFStringRef)identifier);
}
+ (NSLocaleLanguageDirection)characterDirectionForLanguage:(NSString *)language {
    return (NSLocaleLanguageDirection)CFLocaleGetLanguageCharacterDirection((CFStringRef)language);
}
+ (NSLocaleLanguageDirection)lineDirectionForLanguage:(NSString *)language {
    return (NSLocaleLanguageDirection)CFLocaleGetLanguageLineDirection((CFStringRef)language);
}
@end

/* A calendar may be changed by who asked for it, so each gets its own. */
static id object_for(TqLocale *locale, NSString *key) {
    id value = (id)answer(locale, (CFStringRef)key);
    return value && [key isEqual:NSLocaleCalendar] ? [[value copy] autorelease] : value;
}

@implementation TqConcreteLocale
- (id)objectForKey:(NSLocaleKey)key { return object_for((TqLocale *)self, key); }
- (NSString *)localeIdentifier { return (NSString *)((TqLocale *)self)->identifier; }
- (NSString *)calendarIdentifier { return (NSString *)answer((TqLocale *)self, kCFLocaleCalendarIdentifier); }
@end

@implementation TqCurrentLocale
- (id)objectForKey:(NSLocaleKey)key { return object_for(TqLocaleCurrent(), key); }
TQ_NEVER_COUNTED
@end

@implementation TqLocalePlaceholder
- (instancetype)initWithLocaleIdentifier:(NSString *)identifier {
    return identifier ? (id)CFLocaleCreate(NULL, (CFStringRef)identifier) : nil;
}
TQ_NEVER_COUNTED
@end
