/* SPDX-License-Identifier: BSD-2-Clause */
/* CFDateFormatter: a record of what was set, and a format that is made from it (docs/lld/formatters.md §2, §4). */
#include <CoreFoundation/CFCalendar.h>
#include <CoreFoundation/CFDateFormatter.h>
#import <Foundation/NSObject.h>

#include <math.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#include "TqDateFormatter.h"
#include "TqFormatData.h"
#include "TqLocale.h"
#include "TqRuntime.h"

#define KEYS(X)                                                                                                                              \
    X(IsLenient, "IsLenientKey") X(TimeZone, "TimeZoneKey") X(CalendarName, "CalendarIdentifierKey") X(DefaultFormat, "DefaultFormatKey")    \
    X(TwoDigitStartDate, "TwoDigitStartDateKey") X(DefaultDate, "DefaultDateKey") X(Calendar, "CalendarKey") X(AMSymbol, "AMSymbolKey")      \
    X(PMSymbol, "PMSymbolKey") X(GregorianStartDate, "GregorianStartDateKey")                                                                \
    X(DoesRelativeDateFormattingKey, "DoesRelativeDateFormattingKey")
/* In the order of TqDataSymbols. */
#define LISTS(X)                                                                                                                             \
    X(EraSymbols) X(LongEraSymbols) X(MonthSymbols) X(ShortMonthSymbols) X(VeryShortMonthSymbols) X(StandaloneMonthSymbols)                  \
    X(ShortStandaloneMonthSymbols) X(VeryShortStandaloneMonthSymbols) X(WeekdaySymbols) X(ShortWeekdaySymbols) X(VeryShortWeekdaySymbols)    \
    X(StandaloneWeekdaySymbols) X(ShortStandaloneWeekdaySymbols) X(VeryShortStandaloneWeekdaySymbols) X(QuarterSymbols)                      \
    X(ShortQuarterSymbols) X(StandaloneQuarterSymbols) X(ShortStandaloneQuarterSymbols)
#define KEY(NAME, TEXT) const CFDateFormatterKey kCFDateFormatter##NAME = CFSTR("kCFDateFormatter" TEXT);
#define LIST(NAME) const CFDateFormatterKey kCFDateFormatter##NAME = CFSTR("kCFDateFormatter" #NAME "Key");
KEYS(KEY)
LISTS(LIST)
#define ADDRESS(NAME) &kCFDateFormatter##NAME,
static const CFDateFormatterKey *const lists[] = {LISTS(ADDRESS)};
enum { Lists = sizeof lists / sizeof *lists };

typedef struct {
    TqInstance base;
    pthread_mutex_t lock;
    CFLocaleRef locale;
    CFIndex date_style, time_style;
    CFStringRef pattern;           /* NULL for that of the styles */
    CFStringRef shown;             /* what GetFormat gave last */
    CFMutableDictionaryRef values; /* what was set, by the keys */
    TqDateFormat *format;          /* NULL until it is needed */
} Formatter;

@interface TqDateFormatter : NSObject
@end
TQ_DECLARE_CLASS(TqDateFormatter);

static Formatter *of(CFDateFormatterRef formatter) { return (Formatter *)(void *)formatter; }

CFTypeID CFDateFormatterGetTypeID(void) { return TqTypeDateFormatter; }

CFDateFormatterRef CFDateFormatterCreate(CFAllocatorRef allocator, CFLocaleRef locale, CFDateFormatterStyle date_style, CFDateFormatterStyle time_style) {
    Formatter *formatter = TqCreate(allocator, TQ_CLASS_ADDRESS(TqDateFormatter), TqTypeDateFormatter, sizeof *formatter);
    if (!formatter)
        return NULL;
    pthread_mutex_init(&formatter->lock, NULL);
    formatter->locale = locale ? CFRetain(locale) : CFLocaleCopyCurrent();
    formatter->date_style = date_style;
    formatter->time_style = time_style;
    formatter->values = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    return (CFDateFormatterRef)(void *)formatter;
}

CFDateFormatterRef TqDateFormatterCopy(CFDateFormatterRef opaque) {
    Formatter *from = of(opaque);
    pthread_mutex_lock(&from->lock);
    CFDateFormatterRef made = CFDateFormatterCreate(NULL, from->locale, from->date_style, from->time_style);
    Formatter *to = of(made);
    if (from->pattern)
        to->pattern = CFRetain(from->pattern);
    CFRelease(to->values);
    to->values = CFDictionaryCreateMutableCopy(NULL, 0, from->values);
    CFTypeRef calendar = CFDictionaryGetValue(from->values, kCFDateFormatterCalendar);
    if (calendar) {
        calendar = [(id)calendar copy];
        CFDictionarySetValue(to->values, kCFDateFormatterCalendar, calendar);
        CFRelease(calendar);
    }
    pthread_mutex_unlock(&from->lock);
    return made;
}

/* ---- With the lock */

static void drop(Formatter *formatter) {
    TqDateFormatClose(formatter->format);
    formatter->format = NULL;
}
static CFTypeRef set_value(Formatter *formatter, CFStringRef key) { return CFDictionaryGetValue(formatter->values, key); }
static bool is_set(Formatter *formatter, CFStringRef key) {
    CFTypeRef value = set_value(formatter, key);
    return value && CFEqual(value, kCFBooleanTrue);
}
static CFTimeZoneRef copy_zone(Formatter *formatter) {
    CFTypeRef zone = set_value(formatter, kCFDateFormatterTimeZone);
    return zone ? CFRetain(zone) : CFTimeZoneCopyDefault();
}
static CFCalendarRef copy_calendar(Formatter *formatter) {
    CFTypeRef calendar = set_value(formatter, kCFDateFormatterCalendar);
    if (calendar)
        return (CFCalendarRef)CFRetain(calendar);
    CFStringRef name = set_value(formatter, kCFDateFormatterCalendarName);
    if (!name)
        name = CFLocaleGetValue(formatter->locale, kCFLocaleCalendarIdentifier);
    CFCalendarRef made = name ? CFCalendarCreateWithIdentifier(NULL, name) : NULL;
    if (!made)
        made = CFCalendarCreateWithIdentifier(NULL, kCFGregorianCalendar);
    CFCalendarSetLocale(made, formatter->locale);
    CFTimeZoneRef zone = copy_zone(formatter);
    CFCalendarSetTimeZone(made, zone);
    CFRelease(zone);
    return made;
}

static TqDateFormat *format_of(Formatter *formatter) {
    if (formatter->format)
        return formatter->format;
    char locale[256], kind[64], zone[128];
    TqCopyText(locale, TqLocaleName(TqLocaleOf(formatter->locale)), sizeof locale);
    CFCalendarRef calendar = copy_calendar(formatter);
    CFTimeZoneRef time_zone = copy_zone(formatter);
    if (CFStringGetCString(CFCalendarGetIdentifier(calendar), kind, sizeof kind, kCFStringEncodingUTF8))
        TqDataSetKeyword(locale, sizeof locale, "calendar", kind);
    if (!CFStringGetCString(CFTimeZoneGetName(time_zone), zone, sizeof zone, kCFStringEncodingUTF8))
        strcpy(zone, "GMT");
    TqDateFormat *format = TqDateFormatOpen(locale, zone, (int)formatter->date_style, (int)formatter->time_style);
    if (!format)
        TqFail("ICU has no format for dates in the locale %s", locale);
    if (formatter->pattern)
        TqDateFormatSetPattern(format, formatter->pattern);
    TqDateFormatSetWeeks(format, (int)CFCalendarGetFirstWeekday(calendar), (int)CFCalendarGetMinimumDaysInFirstWeek(calendar));
    CFTypeRef value = set_value(formatter, kCFDateFormatterGregorianStartDate);
    if (value)
        TqDateFormatSetChange(format, CFDateGetAbsoluteTime(value));
    TqDateFormatSetLenient(format, is_set(formatter, kCFDateFormatterIsLenient));
    /* After what gives the format another calendar, since that brings a century of its own. */
    value = set_value(formatter, kCFDateFormatterTwoDigitStartDate);
    TqDateFormatSetTwoDigitStart(format, value ? CFDateGetAbsoluteTime(value) : TqTwoDigitStart);
    for (int i = 0; i < Lists; i++)
        if ((value = set_value(formatter, *lists[i])))
            TqDateFormatSetSymbols(format, i, value);
    CFStringRef halves[2] = {set_value(formatter, kCFDateFormatterAMSymbol), set_value(formatter, kCFDateFormatterPMSymbol)};
    if (halves[0] || halves[1]) {
        CFArrayRef own = TqDateFormatCopySymbols(format, TqSymbolsHalfDays);
        for (int i = 0; i < 2; i++)
            if (!halves[i])
                halves[i] = CFArrayGetCount(own) > i ? CFArrayGetValueAtIndex(own, i) : CFSTR("");
        CFArrayRef both = CFArrayCreate(NULL, (const void **)halves, 2, &kCFTypeArrayCallBacks);
        TqDateFormatSetSymbols(format, TqSymbolsHalfDays, both);
        CFRelease(both);
        CFRelease(own);
    }
    CFRelease(calendar);
    CFRelease(time_zone);
    return formatter->format = format;
}

/* Today and its like, with the time if there is a style for it. NULL if there is no word, or no wish for one. */
static CFStringRef copy_relative(Formatter *formatter, CFAbsoluteTime time) {
    if (!formatter->date_style || formatter->pattern || !is_set(formatter, kCFDateFormatterDoesRelativeDateFormattingKey))
        return NULL;
    CFTimeZoneRef zone = copy_zone(formatter);
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    double day = floor((time + CFTimeZoneGetSecondsFromGMT(zone, time)) / 86400) - floor((now + CFTimeZoneGetSecondsFromGMT(zone, now)) / 86400);
    CFStringRef word = NULL;
    const char *locale = TqLocaleName(TqLocaleOf(formatter->locale));
    if (fabs(day) <= 7)
        word = TqDataCopyRelativeDay(locale, (int)day);
    if (word && formatter->time_style) {
        char name[128];
        if (!CFStringGetCString(CFTimeZoneGetName(zone), name, sizeof name, kCFStringEncodingUTF8))
            strcpy(name, "GMT");
        TqDateFormat *clock = TqDateFormatOpen(locale, name, 0, (int)formatter->time_style);
        CFStringRef hours = clock ? TqDateFormatCopy(clock, time) : NULL, join = TqDataCopyJoin(locale, (int)formatter->date_style);
        if (hours && join) {
            CFMutableStringRef both = CFStringCreateMutableCopy(NULL, 0, join);
            CFStringFindAndReplace(both, CFSTR("'"), CFSTR(""), CFRangeMake(0, CFStringGetLength(both)), 0);
            CFStringFindAndReplace(both, CFSTR("{1}"), word, CFRangeMake(0, CFStringGetLength(both)), 0);
            CFStringFindAndReplace(both, CFSTR("{0}"), hours, CFRangeMake(0, CFStringGetLength(both)), 0);
            CFRelease(word);
            word = both;
        }
        if (hours)
            CFRelease(hours);
        if (join)
            CFRelease(join);
        TqDateFormatClose(clock);
    }
    CFRelease(zone);
    return word;
}

/* ---- The functions */

#define WITH(FORMATTER, ...)                  \
    do {                                      \
        Formatter *formatter = of(FORMATTER); \
        pthread_mutex_lock(&formatter->lock); \
        __VA_ARGS__;                          \
        pthread_mutex_unlock(&formatter->lock); \
    } while (0)

CFLocaleRef CFDateFormatterGetLocale(CFDateFormatterRef formatter) { return of(formatter)->locale; }
CFDateFormatterStyle CFDateFormatterGetDateStyle(CFDateFormatterRef formatter) { return of(formatter)->date_style; }
CFDateFormatterStyle CFDateFormatterGetTimeStyle(CFDateFormatterRef formatter) { return of(formatter)->time_style; }

CFStringRef TqDateFormatterCopyFormat(CFDateFormatterRef opaque) {
    CFStringRef result;
    WITH(opaque, result = formatter->pattern ? CFRetain(formatter->pattern) : TqDateFormatCopyPattern(format_of(formatter)));
    return result;
}
CFStringRef CFDateFormatterGetFormat(CFDateFormatterRef opaque) {
    CFStringRef made = TqDateFormatterCopyFormat(opaque), old;
    WITH(opaque, {
        if (formatter->shown && made && CFEqual(formatter->shown, made))
            old = made;
        else
            old = formatter->shown, formatter->shown = made;
        made = formatter->shown;
    });
    if (old)
        CFRelease(old);
    return made;
}
void CFDateFormatterSetFormat(CFDateFormatterRef opaque, CFStringRef pattern) {
    CFStringRef copy = pattern ? CFStringCreateCopy(NULL, pattern) : NULL, old;
    WITH(opaque, old = formatter->pattern; formatter->pattern = copy; drop(formatter));
    if (old)
        CFRelease(old);
}
void TqDateFormatterSetStyles(CFDateFormatterRef opaque, CFIndex date_style, CFIndex time_style) {
    CFStringRef old;
    WITH(opaque, old = formatter->pattern; formatter->pattern = NULL; formatter->date_style = date_style; formatter->time_style = time_style;
         drop(formatter));
    if (old)
        CFRelease(old);
}
void TqDateFormatterSetLocale(CFDateFormatterRef opaque, CFLocaleRef locale) {
    CFLocaleRef copy = locale ? CFRetain(locale) : CFLocaleCopyCurrent(), old;
    WITH(opaque, old = formatter->locale; formatter->locale = copy; drop(formatter));
    CFRelease(old);
}

void CFDateFormatterSetProperty(CFDateFormatterRef opaque, CFStringRef key, CFTypeRef value) {
    if (CFEqual(key, kCFDateFormatterDefaultFormat))
        return;
    bool copied = value && (CFGetTypeID(value) == CFCalendarGetTypeID() || CFGetTypeID(value) == CFArrayGetTypeID());
    if (copied)
        value = [(id)value copy];
    WITH(opaque, {
        if (value)
            CFDictionarySetValue(formatter->values, key, value);
        else
            CFDictionaryRemoveValue(formatter->values, key);
        drop(formatter);
    });
    if (copied)
        CFRelease(value);
}
CFTypeRef CFDateFormatterCopyProperty(CFDateFormatterRef opaque, CFDateFormatterKey key) {
    CFTypeRef result = NULL;
    WITH(opaque, {
        CFTypeRef value = set_value(formatter, key);
        if (value) {
            result = CFRetain(value);
        } else if (CFEqual(key, kCFDateFormatterTimeZone)) {
            result = copy_zone(formatter);
        } else if (CFEqual(key, kCFDateFormatterCalendar)) {
            result = copy_calendar(formatter);
        } else if (CFEqual(key, kCFDateFormatterCalendarName)) {
            CFCalendarRef calendar = copy_calendar(formatter);
            result = CFRetain(CFCalendarGetIdentifier(calendar));
            CFRelease(calendar);
        } else if (CFEqual(key, kCFDateFormatterIsLenient) || CFEqual(key, kCFDateFormatterDoesRelativeDateFormattingKey)) {
            result = CFRetain(kCFBooleanFalse);
        } else if (CFEqual(key, kCFDateFormatterTwoDigitStartDate)) {
            result = CFDateCreate(NULL, TqTwoDigitStart);
        } else if (CFEqual(key, kCFDateFormatterGregorianStartDate)) {
            result = CFDateCreate(NULL, TqDateFormatChange(format_of(formatter)));
        } else if (CFEqual(key, kCFDateFormatterDefaultFormat)) {
            CFDateFormatterRef plain = CFDateFormatterCreate(NULL, formatter->locale, formatter->date_style, formatter->time_style);
            result = TqDateFormatterCopyFormat(plain);
            CFRelease(plain);
        } else if (CFEqual(key, kCFDateFormatterAMSymbol) || CFEqual(key, kCFDateFormatterPMSymbol)) {
            CFArrayRef halves = TqDateFormatCopySymbols(format_of(formatter), TqSymbolsHalfDays);
            CFIndex which = CFEqual(key, kCFDateFormatterPMSymbol);
            result = CFArrayGetCount(halves) > which ? CFRetain(CFArrayGetValueAtIndex(halves, which)) : NULL;
            CFRelease(halves);
        } else {
            for (int i = 0; i < Lists; i++)
                if (CFEqual(key, *lists[i]))
                    result = TqDateFormatCopySymbols(format_of(formatter), i);
        }
    });
    return result;
}

CFStringRef CFDateFormatterCreateStringWithAbsoluteTime(CFAllocatorRef allocator, CFDateFormatterRef opaque, CFAbsoluteTime time) {
    (void)allocator;
    CFStringRef result;
    WITH(opaque, if (!(result = copy_relative(formatter, time))) result = TqDateFormatCopy(format_of(formatter), time));
    return result;
}
CFStringRef CFDateFormatterCreateStringWithDate(CFAllocatorRef allocator, CFDateFormatterRef formatter, CFDateRef date) {
    return CFDateFormatterCreateStringWithAbsoluteTime(allocator, formatter, CFDateGetAbsoluteTime(date));
}

/* 1 January 2000, 00:00, by the clocks of the zone. */
static CFAbsoluteTime usual_start(Formatter *formatter) {
    CFTimeZoneRef zone = copy_zone(formatter);
    const CFAbsoluteTime day = -366 * 86400.0;
    CFAbsoluteTime result = day - CFTimeZoneGetSecondsFromGMT(zone, day);
    CFRelease(zone);
    return result;
}

/* ---- A slash for a hyphen */

static bool separates(UniChar unit) { return unit == '-' || unit == '/' || unit == '.' || unit == ',' || unit == ':' || unit == ' '; }
/* The end of the run of separators, or of others, from index on. A quoted text of a pattern is no separator. */
static CFIndex run_end(const UniChar *units, CFIndex length, CFIndex index, bool pattern) {
    bool kind = separates(units[index]), quoted = false;
    for (; index < length && (quoted || separates(units[index]) == kind); index++)
        if (pattern && units[index] == '\'')
            quoted = !quoted;
    return index;
}
/* A mark between two fields of a pattern stands for any other mark or a space, as on a Mac. The text with the pattern's own marks is put into result,
   and into places where each unit comes from. The length, or 0 if the marks do not answer to each other. */
static CFIndex with_marks_of(CFStringRef pattern, const UniChar *text, CFIndex length, UniChar *result, CFIndex *places, CFIndex room) {
    CFIndex pattern_length = CFStringGetLength(pattern), made = 0, at = 0;
    if (!length || !pattern_length || pattern_length > 256 || separates(text[0]))
        return 0;
    UniChar marks[256];
    CFStringGetCharacters(pattern, CFRangeMake(0, pattern_length), marks);
    if (separates(marks[0]))
        return 0;
    for (CFIndex i = 0; i < length;) {
        CFIndex end = run_end(text, length, i, false);
        if (at >= pattern_length)
            return 0;
        CFIndex mark_end = run_end(marks, pattern_length, at, true);
        const UniChar *from = text + i;
        CFIndex count = end - i;
        if (separates(text[i])) {
            bool colon = false, spaces = true;
            for (CFIndex k = at; k < mark_end; k++)
                colon |= marks[k] == ':', spaces &= marks[k] == ' ';
            for (CFIndex k = i; k < end; k++)
                if ((text[k] == ':' && !colon) || (spaces && text[k] != ' '))
                    return 0;
            from = marks + at;
            count = mark_end - at;
        }
        if (made + count > room)
            return 0;
        for (CFIndex k = 0; k < count; k++) {
            result[made] = from[k];
            places[made++] = i;
        }
        i = end;
        at = mark_end;
    }
    return at == pattern_length ? made : 0;
}

Boolean CFDateFormatterGetAbsoluteTimeFromString(CFDateFormatterRef opaque, CFStringRef string, CFRange *range, CFAbsoluteTime *time) {
    CFIndex length = CFStringGetLength(string);
    CFRange within = range ? *range : CFRangeMake(0, length);
    if (within.location < 0 || within.location > length || within.length < 0)
        return false;
    if (within.length > length - within.location)
        within.length = length - within.location;
    UniChar *units = malloc((size_t)within.length * sizeof(UniChar) + 2);
    if (!units)
        TqFail("no memory for a text of %ld units", (long)within.length);
    CFStringGetCharacters(string, within, units);
    CFIndex place = 0;
    CFAbsoluteTime found;
    bool read;
    WITH(opaque, {
        CFDateRef start = set_value(formatter, kCFDateFormatterDefaultDate);
        found = start ? CFDateGetAbsoluteTime(start) : usual_start(formatter);
        CFAbsoluteTime begin = found;
        TqDateFormat *format = format_of(formatter);
        read = TqDateFormatRead(format, units, within.length, &place, &found);
        if (!read) {
            enum { Room = 256 };
            UniChar marked[Room];
            CFIndex places[Room];
            CFStringRef pattern = TqDateFormatCopyPattern(format);
            CFIndex count = pattern ? with_marks_of(pattern, units, within.length, marked, places, Room) : 0;
            if (pattern)
                CFRelease(pattern);
            if (count) {
                place = 0;
                found = begin;
                read = TqDateFormatRead(format, marked, count, &place, &found);
                place = read && place < count ? places[place] : within.length;
            }
        }
    });
    free(units);
    if (!read)
        return false;
    if (range)
        *range = CFRangeMake(within.location, place);
    if (time)
        *time = found;
    return true;
}
CFDateRef CFDateFormatterCreateDateFromString(CFAllocatorRef allocator, CFDateFormatterRef formatter, CFStringRef string, CFRange *range) {
    CFAbsoluteTime time;
    return CFDateFormatterGetAbsoluteTimeFromString(formatter, string, range, &time) ? CFDateCreate(allocator, time) : NULL;
}

CFStringRef CFDateFormatterCreateDateFormatFromTemplate(CFAllocatorRef allocator, CFStringRef template, CFOptionFlags options, CFLocaleRef locale) {
    (void)allocator;
    (void)options;
    return TqDataCopyPatternOfTemplate(TqLocaleName(locale ? TqLocaleOf(locale) : TqLocaleCurrent()), template);
}

@implementation TqDateFormatter
- (CFTypeID)tq_typeID { return TqTypeDateFormatter; }
- (void)dealloc {
    Formatter *formatter = (Formatter *)(void *)self;
    drop(formatter);
    CFRelease(formatter->locale);
    CFRelease(formatter->values);
    if (formatter->pattern)
        CFRelease(formatter->pattern);
    if (formatter->shown)
        CFRelease(formatter->shown);
    pthread_mutex_destroy(&formatter->lock);
    TqDestroy(self);
    return;
    [super dealloc]; /* not reached: TqDestroy has ended the object */
}
@end
