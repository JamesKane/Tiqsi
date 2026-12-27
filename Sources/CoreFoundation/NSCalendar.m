/* SPDX-License-Identifier: BSD-2-Clause */
/* NSCalendar and CFCalendar, over TqCalendar.h (docs/lld/calendars.md §9). */
#import <Foundation/NSArray.h>
#import <Foundation/NSCalendar.h>
#import <Foundation/NSLocale.h>
#import <Foundation/NSString.h>
#import <Foundation/NSTimeZone.h>

#include <stdarg.h>
#include <string.h>

#include "TqCalendar.h"
#include "TqLocale.h"
#include "TqRuntime.h"
#include "TqUncounted.h"

NSCalendarIdentifier const NSCalendarIdentifierGregorian = @"gregorian";
NSCalendarIdentifier const NSCalendarIdentifierBuddhist = @"buddhist";
NSCalendarIdentifier const NSCalendarIdentifierChinese = @"chinese";
NSCalendarIdentifier const NSCalendarIdentifierCoptic = @"coptic";
NSCalendarIdentifier const NSCalendarIdentifierEthiopicAmeteMihret = @"ethiopic";
NSCalendarIdentifier const NSCalendarIdentifierEthiopicAmeteAlem = @"ethiopic-amete-alem";
NSCalendarIdentifier const NSCalendarIdentifierHebrew = @"hebrew";
NSCalendarIdentifier const NSCalendarIdentifierISO8601 = @"iso8601";
NSCalendarIdentifier const NSCalendarIdentifierIndian = @"indian";
NSCalendarIdentifier const NSCalendarIdentifierIslamic = @"islamic";
NSCalendarIdentifier const NSCalendarIdentifierIslamicCivil = @"islamic-civil";
NSCalendarIdentifier const NSCalendarIdentifierJapanese = @"japanese";
NSCalendarIdentifier const NSCalendarIdentifierPersian = @"persian";
NSCalendarIdentifier const NSCalendarIdentifierRepublicOfChina = @"roc";
NSCalendarIdentifier const NSCalendarIdentifierIslamicTabular = @"islamic-tbla";
NSCalendarIdentifier const NSCalendarIdentifierIslamicUmmAlQura = @"islamic-umalqura";
NSNotificationName const NSCalendarDayChangedNotification = @"NSCalendarDayChangedNotification";

@interface TqConcreteCalendar : NSCalendar
@end
@interface TqCurrentCalendar : NSCalendar
@end
@interface TqCalendarPlaceholder : NSCalendar
@end
TQ_DECLARE_CLASS(TqConcreteCalendar);
TQ_DECLARE_CLASS(TqCurrentCalendar);
TQ_DECLARE_CLASS(TqCalendarPlaceholder);
static const TqInstance placeholder = {TQ_CLASS_ADDRESS(TqCalendarPlaceholder), TqTypeCalendar};
static const TqInstance following = {TQ_CLASS_ADDRESS(TqCurrentCalendar), TqTypeCalendar};

/* ---- The object */

/* What a locale decides, as far as the program has not. */
static void take_weeks(TqCalendar *calendar) {
    int first, least, ignored;
    TqDataWeeks(TqLocaleName(TqLocaleOf(calendar->locale)), &first, &least, &ignored, &ignored);
    if (CFStringGetLength(CFLocaleGetIdentifier(calendar->locale)) == 0)
        first = 1, least = 1;
    if (calendar->kind == TqCalendarKind(kCFISO8601Calendar, &(CFStringRef){NULL}))
        first = 2, least = 4;
    if (!calendar->first_is_set)
        calendar->first_weekday = first;
    if (!calendar->least_is_set)
        calendar->least_days = least;
}

static TqCalendar *create(CFStringRef name, CFLocaleRef locale, CFTimeZoneRef zone) {
    CFStringRef identifier;
    int kind = TqCalendarKind(name, &identifier);
    TqCalendar *calendar = kind < 0 ? NULL : TqCreate(NULL, TQ_CLASS_ADDRESS(TqConcreteCalendar), TqTypeCalendar, sizeof *calendar);
    if (!calendar)
        return NULL;
    calendar->kind = kind;
    calendar->identifier = identifier;
    calendar->locale = CFRetain(locale ? locale : CFLocaleGetSystem());
    calendar->zone = zone ? CFRetain(zone) : CFTimeZoneCopyDefault();
    take_weeks(calendar);
    if (TqDaysOpen(calendar))
        return calendar;
    CFRelease(calendar);
    return NULL;
}

static TqCalendar *create_copy(const TqCalendar *calendar) {
    TqCalendar *copy = create(calendar->identifier, calendar->locale, calendar->zone);
    if (copy) {
        copy->first_weekday = calendar->first_weekday, copy->first_is_set = calendar->first_is_set;
        copy->least_days = calendar->least_days, copy->least_is_set = calendar->least_is_set;
    }
    return copy;
}

static TqCalendar *create_current(void) {
    TqLocale *locale = TqLocaleCurrent();
    char name[TqLongestIdentifier];
    TqDataCalendar(TqLocaleName(locale), name, sizeof name);
    CFStringRef identifier = CFStringCreateWithCString(NULL, name, kCFStringEncodingASCII);
    TqCalendar *calendar = create(identifier, (CFLocaleRef)(void *)locale, NULL);
    CFRelease(identifier);
    return calendar ? calendar : create(kCFGregorianCalendar, (CFLocaleRef)(void *)locale, NULL);
}

TqCalendar *TqCalendarOf(CFTypeRef calendar) {
    if (TQ_IS(calendar, TqConcreteCalendar))
        return (TqCalendar *)(uintptr_t)calendar;
    if (calendar == (CFTypeRef)&following)
        return (TqCalendar *)[(id)create_current() autorelease];
    TqRaise(TqInvalidArgument, "*** a calendar of the class %s has no days of its own", object_getClassName((id)calendar));
}

/* The one unit of a mask, or 0. */
static TqUnit unit_of(CFOptionFlags mask) {
    uint32_t known = (uint32_t)mask & (TqAllUnits | TQ_BIT(TqWeek));
    return known && !(known & (known - 1)) ? (TqUnit)__builtin_ctz(known) : 0;
}

/* ---- CFCalendar */

CFTypeID CFCalendarGetTypeID(void) { return TqTypeCalendar; }
CFCalendarRef CFCalendarCopyCurrent(void) { return (CFCalendarRef)create_current(); }
CFCalendarRef CFCalendarCreateWithIdentifier(CFAllocatorRef allocator, CFCalendarIdentifier identifier) {
    (void)allocator;
    return (CFCalendarRef)create(identifier, NULL, NULL);
}
CFCalendarIdentifier CFCalendarGetIdentifier(CFCalendarRef calendar) { return TqCalendarOf(calendar)->identifier; }
CFLocaleRef CFCalendarCopyLocale(CFCalendarRef calendar) { return CFRetain(TqCalendarOf(calendar)->locale); }
void CFCalendarSetLocale(CFCalendarRef opaque, CFLocaleRef locale) {
    TqCalendar *calendar = TqCalendarOf(opaque);
    CFLocaleRef before = calendar->locale;
    calendar->locale = CFRetain(locale ? locale : CFLocaleGetSystem());
    CFRelease(before);
    take_weeks(calendar);
}
CFTimeZoneRef CFCalendarCopyTimeZone(CFCalendarRef calendar) { return CFRetain(TqCalendarOf(calendar)->zone); }
void CFCalendarSetTimeZone(CFCalendarRef opaque, CFTimeZoneRef zone) {
    TqCalendar *calendar = TqCalendarOf(opaque);
    CFTimeZoneRef before = calendar->zone;
    calendar->zone = zone ? CFRetain(zone) : CFTimeZoneCopyDefault();
    CFRelease(before);
}
CFIndex CFCalendarGetFirstWeekday(CFCalendarRef calendar) { return TqCalendarOf(calendar)->first_weekday; }
void CFCalendarSetFirstWeekday(CFCalendarRef opaque, CFIndex weekday) {
    TqCalendar *calendar = TqCalendarOf(opaque);
    if (weekday < 1 || weekday > 7)
        return;
    calendar->first_weekday = (int)weekday, calendar->first_is_set = true;
}
CFIndex CFCalendarGetMinimumDaysInFirstWeek(CFCalendarRef calendar) { return TqCalendarOf(calendar)->least_days; }
void CFCalendarSetMinimumDaysInFirstWeek(CFCalendarRef opaque, CFIndex days) {
    TqCalendar *calendar = TqCalendarOf(opaque);
    if (days < 1 || days > 7)
        return;
    calendar->least_days = (int)days, calendar->least_is_set = true;
}

static const CFRange nowhere = {kCFNotFound, kCFNotFound};
CFRange CFCalendarGetMinimumRangeOfUnit(CFCalendarRef calendar, CFCalendarUnit unit) { return TqLimits(TqCalendarOf(calendar), unit_of(unit), false); }
CFRange CFCalendarGetMaximumRangeOfUnit(CFCalendarRef calendar, CFCalendarUnit unit) { return TqLimits(TqCalendarOf(calendar), unit_of(unit), true); }
CFRange CFCalendarGetRangeOfUnit(CFCalendarRef calendar, CFCalendarUnit smaller, CFCalendarUnit larger, CFAbsoluteTime time) {
    TqUnit a = unit_of(smaller), b = unit_of(larger);
    return a && b ? TqRangeIn(TqCalendarOf(calendar), a, b, time) : nowhere;
}
CFIndex CFCalendarGetOrdinalityOfUnit(CFCalendarRef calendar, CFCalendarUnit smaller, CFCalendarUnit larger, CFAbsoluteTime time) {
    TqUnit a = unit_of(smaller), b = unit_of(larger);
    int64_t ordinal = a && b ? TqOrdinalIn(TqCalendarOf(calendar), a, b, time) : 0;
    return ordinal ? (CFIndex)ordinal : kCFNotFound;
}
Boolean CFCalendarGetTimeRangeOfUnit(CFCalendarRef calendar, CFCalendarUnit unit, CFAbsoluteTime time, CFAbsoluteTime *start, CFTimeInterval *length) {
    CFAbsoluteTime from;
    CFTimeInterval lasts;
    if (!unit_of(unit) || !TqTimeRange(TqCalendarOf(calendar), unit_of(unit), time, &from, &lasts))
        return false;
    if (start)
        *start = from;
    if (length)
        *length = lasts;
    return true;
}

static TqUnit unit_of_letter(char letter) {
    switch (letter) {
    case 'G': return TqEra;
    case 'y': return TqYear;
    case 'M': return TqMonth;
    case 'd': return TqDay;
    case 'H': return TqHour;
    case 'm': return TqMinute;
    case 's': return TqSecond;
    case 'w': return TqWeekOfYear;
    case 'W': return TqWeekOfMonth;
    case 'Y': return TqYearOfWeeks;
    case 'E': return TqWeekday;
    case 'D': return TqDayOfYear;
    case 'F': return TqWeekdayOrdinal;
    case 'Q': return TqQuarter;
    default: return 0;
    }
}
static bool units_of(const char *letters, uint32_t *units) {
    *units = 0;
    for (const char *each = letters; *each; each++) {
        if (!unit_of_letter(*each))
            return false;
        *units |= TQ_BIT(unit_of_letter(*each));
    }
    return true;
}
#define TAKE(PARTS, LETTERS)                                                                        \
    do {                                                                                            \
        va_list list;                                                                               \
        va_start(list, LETTERS);                                                                    \
        for (const char *each = LETTERS; *each; each++)                                             \
            (PARTS).value[unit_of_letter(*each)] = va_arg(list, int);                               \
        va_end(list);                                                                               \
    } while (0)
#define GIVE(PARTS, LETTERS)                                                                        \
    do {                                                                                            \
        va_list list;                                                                               \
        va_start(list, LETTERS);                                                                    \
        for (const char *each = LETTERS; *each; each++)                                             \
            *va_arg(list, int *) = (int)(PARTS).value[unit_of_letter(*each)];                       \
        va_end(list);                                                                               \
    } while (0)

Boolean CFCalendarComposeAbsoluteTime(CFCalendarRef calendar, CFAbsoluteTime *time, const char *letters, ...) {
    TqParts parts = {.leap = false};
    if (!units_of(letters, &parts.set))
        return false;
    TAKE(parts, letters);
    *time = TqDateMake(TqCalendarOf(calendar), &parts);
    return true;
}
Boolean CFCalendarDecomposeAbsoluteTime(CFCalendarRef calendar, CFAbsoluteTime time, const char *letters, ...) {
    TqParts parts;
    uint32_t units;
    if (!units_of(letters, &units))
        return false;
    TqDateParts(TqCalendarOf(calendar), time, units, &parts);
    GIVE(parts, letters);
    return true;
}
Boolean CFCalendarAddComponents(CFCalendarRef calendar, CFAbsoluteTime *time, CFOptionFlags options, const char *letters, ...) {
    TqParts parts = {.leap = false};
    if (!units_of(letters, &parts.set))
        return false;
    TAKE(parts, letters);
    *time = TqAdd(TqCalendarOf(calendar), *time, &parts, options & kCFCalendarComponentsWrap);
    return true;
}
Boolean CFCalendarGetComponentDifference(CFCalendarRef calendar, CFAbsoluteTime from, CFAbsoluteTime to, CFOptionFlags options, const char *letters,
                                         ...) {
    (void)options;
    TqParts parts;
    uint32_t units;
    if (!units_of(letters, &units))
        return false;
    TqDifference(TqCalendarOf(calendar), from, to, units, &parts);
    GIVE(parts, letters);
    return true;
}

/* ---- Between NSDateComponents and TqParts */

static void read_parts(NSDateComponents *components, TqParts *parts) {
    *parts = (TqParts){.leap = [components isLeapMonth], .leap_set = [components isLeapMonth]};
    for (int unit = TqEra; unit < TqUnitEnd; unit++) {
        if (unit == TqWeek)
            continue;
        NSInteger value = [components valueForComponent:TQ_BIT(unit)];
        if (value != NSDateComponentUndefined) {
            parts->value[unit] = value;
            parts->set |= TQ_BIT(unit);
        }
    }
}
static NSDateComponents *write_parts(const TqParts *parts) {
    NSDateComponents *components = [[[NSDateComponents alloc] init] autorelease];
    for (int unit = TqEra; unit < TqUnitEnd; unit++)
        if (parts->set & TQ_BIT(unit))
            [components setValue:parts->value[unit] forComponent:TQ_BIT(unit)];
    if (parts->leap_set)
        [components setLeapMonth:parts->leap];
    return components;
}
static NSDate *date(CFAbsoluteTime time) { return [NSDate dateWithTimeIntervalSinceReferenceDate:time]; }
static NSRange ns(CFRange range) { return range.location == kCFNotFound ? NSMakeRange(NSNotFound, NSNotFound) : NSMakeRange((NSUInteger)range.location, (NSUInteger)range.length); }

/* ---- NSCalendar. The methods here serve every calendar of ours, also the one that follows the current. */

#define SELF TqCalendarOf(self)
#define CF ((CFCalendarRef)SELF)
#define TIME(DATE) [DATE timeIntervalSinceReferenceDate]

@implementation NSCalendar
+ (instancetype)allocWithZone:(NSZone *)zone { return self == [NSCalendar class] ? (id)&placeholder : [super allocWithZone:zone]; }
+ (NSCalendar *)currentCalendar { return [(id)create_current() autorelease]; }
+ (NSCalendar *)autoupdatingCurrentCalendar { return (id)&following; }
+ (NSCalendar *)calendarWithIdentifier:(NSCalendarIdentifier)identifier { return [(id)create((CFStringRef)identifier, NULL, NULL) autorelease]; }
- (instancetype)initWithCalendarIdentifier:(NSCalendarIdentifier)identifier { /* of a program's subclass */
    (void)identifier;
    return [super init];
}
- (CFTypeID)tq_typeID { return TqTypeCalendar; }
- (id)copyWithZone:(NSZone *)zone { (void)zone; return (id)create_copy(SELF); }
- (NSUInteger)hash { return [[self calendarIdentifier] hash]; }
- (BOOL)isEqual:(id)object {
    if (self == object)
        return YES;
    if (!TQ_IS(self, TqConcreteCalendar) || !object || !TQ_IS(object, TqConcreteCalendar))
        return NO;
    const TqCalendar *a = SELF, *b = TqCalendarOf(object);
    return a->kind == b->kind && a->first_weekday == b->first_weekday && a->least_days == b->least_days && CFEqual(a->locale, b->locale) && CFEqual(a->zone, b->zone);
}

- (NSCalendarIdentifier)calendarIdentifier { return (NSString *)SELF->identifier; }
- (NSLocale *)locale { return (NSLocale *)SELF->locale; }
- (void)setLocale:(NSLocale *)locale { CFCalendarSetLocale(CF, (CFLocaleRef)locale); }
- (NSTimeZone *)timeZone { return (NSTimeZone *)SELF->zone; }
- (void)setTimeZone:(NSTimeZone *)zone { CFCalendarSetTimeZone(CF, (CFTimeZoneRef)zone); }
- (NSUInteger)firstWeekday { return (NSUInteger)SELF->first_weekday; }
- (void)setFirstWeekday:(NSUInteger)weekday { CFCalendarSetFirstWeekday(CF, (CFIndex)weekday); }
- (NSUInteger)minimumDaysInFirstWeek { return (NSUInteger)SELF->least_days; }
- (void)setMinimumDaysInFirstWeek:(NSUInteger)days { CFCalendarSetMinimumDaysInFirstWeek(CF, (CFIndex)days); }

- (NSArray *)tq_symbols:(TqDataSymbols)symbols {
    const TqCalendar *calendar = SELF;
    char name[TqLongestIdentifier];
    CFStringGetCString(calendar->identifier, name, sizeof name, kCFStringEncodingASCII);
    return [(NSArray *)TqDataCopySymbols(TqLocaleName(TqLocaleOf(calendar->locale)), name, symbols) autorelease];
}
#define SYMBOLS(METHOD, WHICH) - (NSArray *)METHOD { return [self tq_symbols:TqSymbols##WHICH]; }
SYMBOLS(eraSymbols, Eras)
SYMBOLS(longEraSymbols, LongEras)
SYMBOLS(monthSymbols, Months)
SYMBOLS(shortMonthSymbols, ShortMonths)
SYMBOLS(veryShortMonthSymbols, VeryShortMonths)
SYMBOLS(standaloneMonthSymbols, AloneMonths)
SYMBOLS(shortStandaloneMonthSymbols, ShortAloneMonths)
SYMBOLS(veryShortStandaloneMonthSymbols, VeryShortAloneMonths)
SYMBOLS(weekdaySymbols, Weekdays)
SYMBOLS(shortWeekdaySymbols, ShortWeekdays)
SYMBOLS(veryShortWeekdaySymbols, VeryShortWeekdays)
SYMBOLS(standaloneWeekdaySymbols, AloneWeekdays)
SYMBOLS(shortStandaloneWeekdaySymbols, ShortAloneWeekdays)
SYMBOLS(veryShortStandaloneWeekdaySymbols, VeryShortAloneWeekdays)
SYMBOLS(quarterSymbols, Quarters)
SYMBOLS(shortQuarterSymbols, ShortQuarters)
SYMBOLS(standaloneQuarterSymbols, AloneQuarters)
SYMBOLS(shortStandaloneQuarterSymbols, ShortAloneQuarters)
- (NSString *)AMSymbol { return [[self tq_symbols:TqSymbolsHalfDays] firstObject]; }
- (NSString *)PMSymbol { return [[self tq_symbols:TqSymbolsHalfDays] lastObject]; }

/* ---- Ranges */

- (NSRange)minimumRangeOfUnit:(NSCalendarUnit)unit { return ns(TqLimits(SELF, unit_of(unit), false)); }
- (NSRange)maximumRangeOfUnit:(NSCalendarUnit)unit { return ns(TqLimits(SELF, unit_of(unit), true)); }
- (NSRange)rangeOfUnit:(NSCalendarUnit)smaller inUnit:(NSCalendarUnit)larger forDate:(NSDate *)when {
    return ns(CFCalendarGetRangeOfUnit(CF, (CFCalendarUnit)smaller, (CFCalendarUnit)larger, TIME(when)));
}
- (NSUInteger)ordinalityOfUnit:(NSCalendarUnit)smaller inUnit:(NSCalendarUnit)larger forDate:(NSDate *)when {
    CFIndex ordinal = CFCalendarGetOrdinalityOfUnit(CF, (CFCalendarUnit)smaller, (CFCalendarUnit)larger, TIME(when));
    return ordinal == kCFNotFound ? NSNotFound : (NSUInteger)ordinal;
}
- (BOOL)rangeOfUnit:(NSCalendarUnit)unit startDate:(NSDate **)start interval:(NSTimeInterval *)length forDate:(NSDate *)when {
    CFAbsoluteTime from;
    if (!CFCalendarGetTimeRangeOfUnit(CF, (CFCalendarUnit)unit, TIME(when), &from, length))
        return NO;
    if (start)
        *start = date(from);
    return YES;
}

/* ---- Components */

- (NSDate *)dateFromComponents:(NSDateComponents *)components {
    if (!components)
        return nil;
    TqCalendar *calendar = SELF;
    NSTimeZone *zone = [components timeZone];
    if (zone && !CFEqual((CFTimeZoneRef)zone, calendar->zone)) {
        calendar = (TqCalendar *)[(id)create_copy(calendar) autorelease];
        CFCalendarSetTimeZone((CFCalendarRef)calendar, (CFTimeZoneRef)zone);
    }
    TqParts parts;
    read_parts(components, &parts);
    return date(TqDateMake(calendar, &parts));
}
- (NSDateComponents *)components:(NSCalendarUnit)units fromDate:(NSDate *)when {
    if (!when)
        return nil;
    TqParts parts;
    TqDateParts(SELF, TIME(when), (uint32_t)units, &parts);
    NSDateComponents *components = write_parts(&parts);
    if (units & NSCalendarUnitCalendar)
        [components setCalendar:self];
    if (units & NSCalendarUnitTimeZone)
        [components setTimeZone:[self timeZone]];
    return components;
}
- (NSInteger)component:(NSCalendarUnit)unit fromDate:(NSDate *)when {
    TqUnit known = unit_of(unit);
    if (!known)
        return 0;
    TqParts parts;
    TqDateParts(SELF, TIME(when), TQ_BIT(known), &parts);
    return parts.value[known];
}
- (NSDateComponents *)componentsInTimeZone:(NSTimeZone *)zone fromDate:(NSDate *)when {
    NSCalendar *there = [[self copy] autorelease];
    [there setTimeZone:zone];
    return [there components:TqAllUnits | NSCalendarUnitCalendar | NSCalendarUnitTimeZone fromDate:when];
}
#define GET(POINTER, UNIT) if (POINTER) *POINTER = parts.value[UNIT]
- (void)getEra:(NSInteger *)era year:(NSInteger *)year month:(NSInteger *)month day:(NSInteger *)day fromDate:(NSDate *)when {
    TqParts parts;
    TqDateParts(SELF, TIME(when), TqAllUnits, &parts);
    GET(era, TqEra); GET(year, TqYear); GET(month, TqMonth); GET(day, TqDay);
}
- (void)getEra:(NSInteger *)era yearForWeekOfYear:(NSInteger *)year weekOfYear:(NSInteger *)week weekday:(NSInteger *)weekday fromDate:(NSDate *)when {
    TqParts parts;
    TqDateParts(SELF, TIME(when), TqAllUnits, &parts);
    GET(era, TqEra); GET(year, TqYearOfWeeks); GET(week, TqWeekOfYear); GET(weekday, TqWeekday);
}
- (void)getHour:(NSInteger *)hour minute:(NSInteger *)minute second:(NSInteger *)second nanosecond:(NSInteger *)nanosecond fromDate:(NSDate *)when {
    TqParts parts;
    TqDateParts(SELF, TIME(when), TqAllUnits, &parts);
    GET(hour, TqHour); GET(minute, TqMinute); GET(second, TqSecond); GET(nanosecond, TqNanosecond);
}
#undef GET
- (NSDate *)dateWithEra:(NSInteger)era year:(NSInteger)year month:(NSInteger)month day:(NSInteger)day hour:(NSInteger)hour minute:(NSInteger)minute
                 second:(NSInteger)second nanosecond:(NSInteger)nanosecond {
    TqParts parts = {.value = {[TqEra] = era, [TqYear] = year, [TqMonth] = month, [TqDay] = day, [TqHour] = hour, [TqMinute] = minute, [TqSecond] = second,
                               [TqNanosecond] = nanosecond},
                     .set = TQ_BIT(TqEra) | TQ_BIT(TqYear) | TQ_BIT(TqMonth) | TQ_BIT(TqDay) | TQ_BIT(TqHour) | TQ_BIT(TqMinute) | TQ_BIT(TqSecond) |
                            TQ_BIT(TqNanosecond)};
    return date(TqDateMake(SELF, &parts));
}
- (NSDate *)dateWithEra:(NSInteger)era yearForWeekOfYear:(NSInteger)year weekOfYear:(NSInteger)week weekday:(NSInteger)weekday hour:(NSInteger)hour
                 minute:(NSInteger)minute second:(NSInteger)second nanosecond:(NSInteger)nanosecond {
    TqParts parts = {.value = {[TqEra] = era, [TqYearOfWeeks] = year, [TqWeekOfYear] = week, [TqWeekday] = weekday, [TqHour] = hour, [TqMinute] = minute,
                               [TqSecond] = second, [TqNanosecond] = nanosecond},
                     .set = TQ_BIT(TqEra) | TQ_BIT(TqYearOfWeeks) | TQ_BIT(TqWeekOfYear) | TQ_BIT(TqWeekday) | TQ_BIT(TqHour) | TQ_BIT(TqMinute) |
                            TQ_BIT(TqSecond) | TQ_BIT(TqNanosecond)};
    return date(TqDateMake(SELF, &parts));
}

/* ---- Adding and differences */

- (NSDate *)dateByAddingComponents:(NSDateComponents *)components toDate:(NSDate *)when options:(NSCalendarOptions)options {
    TqParts parts;
    read_parts(components, &parts);
    return date(TqAdd(SELF, TIME(when), &parts, options & NSCalendarWrapComponents));
}
- (NSDate *)dateByAddingUnit:(NSCalendarUnit)unit value:(NSInteger)value toDate:(NSDate *)when options:(NSCalendarOptions)options {
    TqUnit known = unit_of(unit);
    if (!known)
        return nil;
    TqParts parts = {.set = TQ_BIT(known)};
    parts.value[known] = value;
    return date(TqAdd(SELF, TIME(when), &parts, options & NSCalendarWrapComponents));
}
- (NSDateComponents *)components:(NSCalendarUnit)units fromDate:(NSDate *)from toDate:(NSDate *)to options:(NSCalendarOptions)options {
    (void)options;
    TqParts parts;
    TqDifference(SELF, TIME(from), TIME(to), (uint32_t)units, &parts);
    return write_parts(&parts);
}
- (NSDateComponents *)components:(NSCalendarUnit)units fromDateComponents:(NSDateComponents *)from toDateComponents:(NSDateComponents *)to
                         options:(NSCalendarOptions)options {
    return [self components:units fromDate:[self dateFromComponents:from] toDate:[self dateFromComponents:to] options:options];
}

/* ---- Days, weekends, comparing */

static CFAbsoluteTime start_of(TqCalendar *calendar, TqUnit unit, CFAbsoluteTime time) {
    CFAbsoluteTime start = time;
    CFTimeInterval length;
    TqTimeRange(calendar, unit, time, &start, &length);
    return start;
}
- (NSDate *)startOfDayForDate:(NSDate *)when { return date(start_of(SELF, TqDay, TIME(when))); }
- (NSComparisonResult)compareDate:(NSDate *)a toDate:(NSDate *)b toUnitGranularity:(NSCalendarUnit)unit {
    TqCalendar *calendar = SELF;
    TqUnit known = unit_of(unit);
    CFAbsoluteTime x = TIME(a), y = TIME(b);
    if (known)
        x = start_of(calendar, known, x), y = start_of(calendar, known, y);
    return x < y ? NSOrderedAscending : x > y ? NSOrderedDescending : NSOrderedSame;
}
- (BOOL)isDate:(NSDate *)a equalToDate:(NSDate *)b toUnitGranularity:(NSCalendarUnit)unit {
    return [self compareDate:a toDate:b toUnitGranularity:unit] == NSOrderedSame;
}
static long day_of(TqCalendar *calendar, NSDate *when) { return TqLocal(calendar, TIME(when)).day; }
- (BOOL)isDate:(NSDate *)a inSameDayAsDate:(NSDate *)b { return day_of(SELF, a) == day_of(SELF, b); }
- (BOOL)isDateInToday:(NSDate *)when { return day_of(SELF, when) == day_of(SELF, [NSDate date]); }
- (BOOL)isDateInYesterday:(NSDate *)when { return day_of(SELF, when) == day_of(SELF, [NSDate date]) - 1; }
- (BOOL)isDateInTomorrow:(NSDate *)when { return day_of(SELF, when) == day_of(SELF, [NSDate date]) + 1; }

/* The weekend that began last, by the day. */
static void weekend(const TqCalendar *calendar, long day, long *start, long *end) {
    int ignored, first, last;
    TqDataWeeks(TqLocaleName(TqLocaleOf(calendar->locale)), &ignored, &ignored, &first, &last);
    *start = day - (TqWeekdayOf(day) - first + 7) % 7;
    *end = *start + (last - first + 7) % 7 + 1;
}
static void give_days(TqCalendar *calendar, long start, long end, NSDate **from, NSTimeInterval *length) {
    CFAbsoluteTime time = TqAbsolute(calendar, start, 0);
    if (from)
        *from = date(time);
    if (length)
        *length = TqAbsolute(calendar, end, 0) - time;
}
- (BOOL)rangeOfWeekendStartDate:(NSDate **)from interval:(NSTimeInterval *)length containingDate:(NSDate *)when {
    long day = day_of(SELF, when), start, end;
    weekend(SELF, day, &start, &end);
    if (day >= end)
        return NO;
    give_days(SELF, start, end, from, length);
    return YES;
}
- (BOOL)isDateInWeekend:(NSDate *)when { return [self rangeOfWeekendStartDate:NULL interval:NULL containingDate:when]; }
- (BOOL)nextWeekendStartDate:(NSDate **)from interval:(NSTimeInterval *)length options:(NSCalendarOptions)options afterDate:(NSDate *)when {
    long day = day_of(SELF, when), start, end;
    weekend(SELF, day, &start, &end);
    long by = !(options & NSCalendarSearchBackwards) ? 7 : day < end ? -7 : 0;
    give_days(SELF, start + by, end + by, from, length);
    return YES;
}

/* ---- Matching */

static CFOptionFlags matching(NSCalendarOptions options) { return (CFOptionFlags)options & ~(CFOptionFlags)NSCalendarWrapComponents; }

typedef void (^TqDateBlock)(NSDate *, BOOL, BOOL *);
static bool call_block(CFAbsoluteTime time, bool exact, void *info) {
    BOOL stop = NO;
    @autoreleasepool {
        (*(TqDateBlock *)info)(date(time), exact, &stop);
    }
    return !stop;
}
static bool keep_first(CFAbsoluteTime time, bool exact, void *info) {
    (void)exact;
    *(CFAbsoluteTime *)info = time;
    return false;
}
/* Not a number if there is none. */
static CFAbsoluteTime next_match(TqCalendar *calendar, CFAbsoluteTime start, const TqParts *parts, NSCalendarOptions options) {
    CFAbsoluteTime found = __builtin_nan("");
    TqMatch(calendar, start, parts, matching(options), keep_first, &found);
    return found;
}
static NSDate *date_or_nil(CFAbsoluteTime time) { return time == time ? date(time) : nil; }

- (void)enumerateDatesStartingAfterDate:(NSDate *)start matchingComponents:(NSDateComponents *)components options:(NSCalendarOptions)options
                             usingBlock:(void (^)(NSDate *, BOOL, BOOL *))block {
    TqParts parts;
    read_parts(components, &parts);
    TqMatch(SELF, TIME(start), &parts, matching(options), call_block, &block);
}
- (NSDate *)nextDateAfterDate:(NSDate *)start matchingComponents:(NSDateComponents *)components options:(NSCalendarOptions)options {
    TqParts parts;
    read_parts(components, &parts);
    return date_or_nil(next_match(SELF, TIME(start), &parts, options));
}
- (NSDate *)nextDateAfterDate:(NSDate *)start matchingUnit:(NSCalendarUnit)unit value:(NSInteger)value options:(NSCalendarOptions)options {
    TqUnit known = unit_of(unit);
    TqParts parts = {.set = known ? TQ_BIT(known) : 0};
    parts.value[known] = value;
    return date_or_nil(next_match(SELF, TIME(start), &parts, options));
}
static TqParts clock_parts(NSInteger hour, NSInteger minute, NSInteger second) {
    return (TqParts){.value = {[TqHour] = hour, [TqMinute] = minute, [TqSecond] = second}, .set = TQ_BIT(TqHour) | TQ_BIT(TqMinute) | TQ_BIT(TqSecond)};
}
- (NSDate *)nextDateAfterDate:(NSDate *)start matchingHour:(NSInteger)hour minute:(NSInteger)minute second:(NSInteger)second
                      options:(NSCalendarOptions)options {
    TqParts parts = clock_parts(hour, minute, second);
    return date_or_nil(next_match(SELF, TIME(start), &parts, options));
}
- (NSDate *)dateBySettingUnit:(NSCalendarUnit)unit value:(NSInteger)value ofDate:(NSDate *)when options:(NSCalendarOptions)options {
    return [self component:unit fromDate:when] == value ? [[when retain] autorelease] : [self nextDateAfterDate:when matchingUnit:unit value:value options:options];
}
/* Within the day of the date. */
- (NSDate *)dateBySettingHour:(NSInteger)hour minute:(NSInteger)minute second:(NSInteger)second ofDate:(NSDate *)when options:(NSCalendarOptions)options {
    TqCalendar *calendar = SELF;
    CFAbsoluteTime start = start_of(calendar, TqDay, TIME(when));
    TqParts parts = clock_parts(hour, minute, second);
    CFAbsoluteTime found = next_match(calendar, start - 0.5, &parts, options & ~(NSCalendarOptions)NSCalendarSearchBackwards);
    return found == found && TqLocal(calendar, found).day == TqLocal(calendar, start).day ? date(found) : nil;
}
- (BOOL)date:(NSDate *)when matchesComponents:(NSDateComponents *)components {
    TqParts wanted, parts;
    read_parts(components, &wanted);
    TqDateParts(SELF, TIME(when), TqAllUnits, &parts);
    for (int unit = TqEra; unit < TqUnitEnd; unit++)
        if (wanted.set & TQ_BIT(unit) && wanted.value[unit] != parts.value[unit])
            return NO;
    return !wanted.leap_set || wanted.leap == parts.leap;
}
@end

@implementation TqConcreteCalendar
- (void)dealloc {
    TqCalendar *calendar = (TqCalendar *)self;
    CFRelease(calendar->locale);
    CFRelease(calendar->zone);
    TqDaysClose(calendar);
    TqDestroy(self);
    return;
    [super dealloc]; /* not reached: TqDestroy has ended the object */
}
@end

@implementation TqCurrentCalendar
TQ_NEVER_COUNTED
@end

@implementation TqCalendarPlaceholder
- (instancetype)initWithCalendarIdentifier:(NSCalendarIdentifier)identifier { return (id)create((CFStringRef)identifier, NULL, NULL); }
TQ_NEVER_COUNTED
@end
