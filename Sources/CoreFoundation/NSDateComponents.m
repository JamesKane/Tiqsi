/* SPDX-License-Identifier: BSD-2-Clause */
/* NSDateComponents: numbers by the bit of their unit (docs/lld/calendars.md §9). */
#import <Foundation/NSCalendar.h>
#import <Foundation/NSString.h>
#import <Foundation/NSTimeZone.h>

#include <string.h>

#include "TqCalendar.h"

static TqUnit unit_of(NSCalendarUnit mask) {
    uint32_t known = (uint32_t)mask & (TqAllUnits | TQ_BIT(TqWeek));
    TqUnit unit = known && !(known & (known - 1)) ? (TqUnit)__builtin_ctz(known) : 0;
    return unit == TqWeek ? TqWeekOfYear : unit;
}

@implementation NSDateComponents
- (instancetype)init {
    self = [super init];
    if (self)
        for (int unit = 0; unit < TqUnitEnd; unit++)
            _tq_values[unit] = NSDateComponentUndefined;
    return self;
}
- (void)dealloc {
    [_tq_calendar release];
    [_tq_zone release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone {
    NSDateComponents *copy = [[[self class] allocWithZone:zone] init];
    memcpy(copy->_tq_values, _tq_values, sizeof _tq_values);
    copy->_tq_calendar = [_tq_calendar copy];
    copy->_tq_zone = [_tq_zone copy];
    copy->_tq_leap = _tq_leap;
    copy->_tq_leap_set = _tq_leap_set;
    return copy;
}
- (BOOL)isEqual:(id)object {
    if (self == object)
        return YES;
    if (![object isKindOfClass:[NSDateComponents class]])
        return NO;
    const NSDateComponents *other = object;
    return !memcmp(_tq_values, other->_tq_values, sizeof _tq_values) && _tq_leap == other->_tq_leap
        && (_tq_calendar == other->_tq_calendar || [_tq_calendar isEqual:other->_tq_calendar])
        && (_tq_zone == other->_tq_zone || [_tq_zone isEqual:other->_tq_zone]);
}
- (NSUInteger)hash {
    NSUInteger hash = _tq_leap;
    for (int unit = TqEra; unit < TqUnitEnd; unit++)
        if (_tq_values[unit] != NSDateComponentUndefined)
            hash = hash * 31 + (NSUInteger)_tq_values[unit] + (NSUInteger)unit;
    return hash;
}

- (NSCalendar *)calendar { return _tq_calendar; }
- (void)setCalendar:(NSCalendar *)calendar {
    NSCalendar *copy = [calendar copy];
    [_tq_calendar release];
    _tq_calendar = copy;
}
- (NSTimeZone *)timeZone { return _tq_zone; }
- (void)setTimeZone:(NSTimeZone *)zone {
    NSTimeZone *copy = [zone copy];
    [_tq_zone release];
    _tq_zone = copy;
}

#define FIELD(GET, SET, UNIT)                                                                       \
    - (NSInteger)GET { return _tq_values[UNIT]; }                                                   \
    - (void)SET(NSInteger)value { _tq_values[UNIT] = value; }
FIELD(era, setEra:, TqEra)
FIELD(year, setYear:, TqYear)
FIELD(month, setMonth:, TqMonth)
FIELD(day, setDay:, TqDay)
FIELD(hour, setHour:, TqHour)
FIELD(minute, setMinute:, TqMinute)
FIELD(second, setSecond:, TqSecond)
FIELD(nanosecond, setNanosecond:, TqNanosecond)
FIELD(weekday, setWeekday:, TqWeekday)
FIELD(weekdayOrdinal, setWeekdayOrdinal:, TqWeekdayOrdinal)
FIELD(quarter, setQuarter:, TqQuarter)
FIELD(weekOfMonth, setWeekOfMonth:, TqWeekOfMonth)
FIELD(weekOfYear, setWeekOfYear:, TqWeekOfYear)
FIELD(yearForWeekOfYear, setYearForWeekOfYear:, TqYearOfWeeks)
FIELD(dayOfYear, setDayOfYear:, TqDayOfYear)
FIELD(week, setWeek:, TqWeekOfYear)
- (BOOL)isLeapMonth { return _tq_leap; }
- (void)setLeapMonth:(BOOL)leap { _tq_leap = leap, _tq_leap_set = YES; }
- (void)setValue:(NSInteger)value forComponent:(NSCalendarUnit)unit {
    if (unit_of(unit))
        _tq_values[unit_of(unit)] = value;
}
- (NSInteger)valueForComponent:(NSCalendarUnit)unit { return unit_of(unit) ? _tq_values[unit_of(unit)] : NSDateComponentUndefined; }

- (NSDate *)date { return [_tq_calendar dateFromComponents:self]; }
- (BOOL)isValidDate { return _tq_calendar && [self isValidDateInCalendar:_tq_calendar]; }
/* The date that they make has them all again. */
- (BOOL)isValidDateInCalendar:(NSCalendar *)calendar {
    NSCalendar *there = calendar;
    if (_tq_zone) {
        there = [[calendar copy] autorelease];
        [there setTimeZone:_tq_zone];
    }
    NSDate *date = [there dateFromComponents:self];
    return date && [there date:date matchesComponents:self];
}

- (NSString *)description {
    static const struct { TqUnit unit; const char *name; } names[] = {
        {TqEra, "Era"}, {TqYear, "Calendar Year"}, {TqDayOfYear, "Day of Year"}, {TqMonth, "Month"}, {TqDay, "Day"}, {TqHour, "Hour"},
        {TqMinute, "Minute"}, {TqSecond, "Second"}, {TqNanosecond, "Nanosecond"}, {TqQuarter, "Quarter"}, {TqYearOfWeeks, "Year for Week of Year"},
        {TqWeekOfYear, "Week of Year"}, {TqWeekOfMonth, "Week of Month"}, {TqWeekday, "Weekday"}, {TqWeekdayOrdinal, "Weekday Ordinal"}};
    NSMutableString *text = [NSMutableString stringWithFormat:@"<%s: %p> {", object_getClassName(self), (void *)self];
    if (_tq_calendar)
        [text appendFormat:@"\n    Calendar: %@", _tq_calendar];
    if (_tq_zone)
        [text appendFormat:@"\n    TimeZone: %@", _tq_zone];
    for (size_t i = 0; i < sizeof names / sizeof *names; i++) {
        if (_tq_values[names[i].unit] == NSDateComponentUndefined)
            continue;
        [text appendFormat:@"\n    %s: %ld", names[i].name, (long)_tq_values[names[i].unit]];
        if (names[i].unit == TqMonth && _tq_leap_set)
            [text appendFormat:@"\n    Leap Month: %d", _tq_leap];
    }
    return text;
}
@end
