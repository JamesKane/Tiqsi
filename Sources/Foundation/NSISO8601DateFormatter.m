/* SPDX-License-Identifier: BSD-2-Clause */
/* Dates of ISO 8601, by hand (docs/lld/formatters.md §5). */
#import <Foundation/Foundation.h>

#include <math.h>
#include <stdio.h>

#include "TqArchive.h"

enum {
    Parts = NSISO8601DateFormatWithYear | NSISO8601DateFormatWithMonth | NSISO8601DateFormatWithWeekOfYear | NSISO8601DateFormatWithDay |
            NSISO8601DateFormatWithTime | NSISO8601DateFormatWithTimeZone,
    DateParts = NSISO8601DateFormatWithYear | NSISO8601DateFormatWithMonth | NSISO8601DateFormatWithWeekOfYear | NSISO8601DateFormatWithDay,
    Known = 0xFFF & ~(1 << 3),
};
/* A date of the internet has no week, also if it is asked for. */
static NSUInteger without_week(NSUInteger options) {
    return (options & NSISO8601DateFormatWithInternetDateTime) == NSISO8601DateFormatWithInternetDateTime ? options & ~NSISO8601DateFormatWithWeekOfYear : options;
}
/* One option alone is no format. */
static bool is_format(NSUInteger options) { return (options & Parts) && (options & (options - 1)); }

/* Days since 1 January 1970, from March on, so that a leap day is the last of its year. */
static long day_of(long year, long month, long date) {
    year += (month - 1) / 12 - ((month - 1) % 12 < 0);
    month = ((month - 1) % 12 + 12) % 12 + 1;
    year -= month <= 2;
    long era = (year >= 0 ? year : year - 399) / 400, of_era = year - era * 400;
    long of_year = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + date - 1;
    return era * 146097 + of_era * 365 + of_era / 4 - of_era / 100 + of_year - 719468;
}
static void date_of(long day, long *year, long *month, long *date) {
    day += 719468;
    long era = (day >= 0 ? day : day - 146096) / 146097, of_era = day - era * 146097;
    long years = (of_era - of_era / 1460 + of_era / 36524 - of_era / 146096) / 365;
    long of_year = of_era - (365 * years + years / 4 - years / 100), shifted = (5 * of_year + 2) / 153;
    *date = of_year - (153 * shifted + 2) / 5 + 1;
    *month = shifted < 10 ? shifted + 3 : shifted - 9;
    *year = years + era * 400 + (*month <= 2);
}
/* 0 is Monday. */
static long weekday_of(long day) { return ((day + 3) % 7 + 7) % 7; }
/* The Monday of the first week, which is the one with 4 January. */
static long weeks_start(long year) {
    long fourth = day_of(year, 1, 4);
    return fourth - weekday_of(fourth);
}

static NSString *text_of(NSDate *date, NSTimeZone *zone, NSUInteger options) {
    if (!date || !is_format(options))
        return date ? @"" : nil;
    options = without_week(options);
    NSTimeInterval time = [date timeIntervalSinceReferenceDate];
    if (!(fabs(time) < 1e14))
        return nil;
    long shift = [zone secondsFromGMTForDate:date];
    double thousandths = floor((time + NSTimeIntervalSince1970) * 1000 + 1e-3) + shift * 1000.0;
    long day = (long)floor(thousandths / 86400000), rest = (long)(thousandths - day * 86400000.0), year, month, date_number;
    date_of(day, &year, &month, &date_number);
    char text[160];
    size_t length = 0;
#define PUT(...) length += (size_t)snprintf(text + length, sizeof text - length, __VA_ARGS__)
    const char *dash = options & NSISO8601DateFormatWithDashSeparatorInDate ? "-" : "", *colon = options & NSISO8601DateFormatWithColonSeparatorInTime ? ":" : "";
    bool weeks = options & NSISO8601DateFormatWithWeekOfYear;
    long week_year = year;
    if (day < weeks_start(week_year))
        week_year--;
    else if (day >= weeks_start(week_year + 1))
        week_year++;
    if (options & NSISO8601DateFormatWithYear)
        PUT("%04ld", weeks ? week_year : year);
    if (options & NSISO8601DateFormatWithMonth)
        PUT("%s%02ld", length ? dash : "", month);
    if (weeks)
        PUT("%sW%02ld", length ? dash : "", (day - weeks_start(week_year)) / 7 + 1);
    if (options & NSISO8601DateFormatWithDay) {
        PUT("%s", length ? dash : "");
        if (weeks)
            PUT("%02ld", weekday_of(day) + 1);
        else if (options & NSISO8601DateFormatWithMonth)
            PUT("%02ld", date_number);
        else
            PUT("%03ld", day - day_of(year, 1, 1) + 1);
    }
    if (options & NSISO8601DateFormatWithTime) {
        if (length)
            PUT("%c", options & NSISO8601DateFormatWithSpaceBetweenDateAndTime ? ' ' : 'T');
        PUT("%02ld%s%02ld%s%02ld", rest / 3600000, colon, rest / 60000 % 60, colon, rest / 1000 % 60);
        if (options & NSISO8601DateFormatWithFractionalSeconds)
            PUT(".%03ld", rest % 1000);
    }
    if (options & NSISO8601DateFormatWithTimeZone) {
        long minutes = labs(shift) / 60;
        const char *between = options & NSISO8601DateFormatWithColonSeparatorInTimeZone ? ":" : "";
        if (!shift)
            PUT("Z");
        else
            PUT("%c%02ld%s%02ld", shift < 0 ? '-' : '+', minutes / 60, between, minutes % 60);
        if (labs(shift) % 60)
            PUT("%s%02ld", between, labs(shift) % 60);
    }
    return [NSString stringWithUTF8String:text];
}

typedef struct {
    const char *at;
} Reader;
/* At most so many digits, at least one. */
static bool number(Reader *reader, int most, long *value) {
    int count = 0;
    for (*value = 0; count < most && *reader->at >= '0' && *reader->at <= '9'; count++)
        *value = *value * 10 + *reader->at++ - '0';
    return count > 0;
}
static bool sign(Reader *reader, char character) { return *reader->at == character && reader->at++; }

static NSDate *date_from(const char *text, NSTimeZone *zone, NSUInteger options) {
    if (!text || !is_format(options))
        return nil;
    options = without_week(options);
    Reader reader = {text};
    bool dash = options & NSISO8601DateFormatWithDashSeparatorInDate, colon = options & NSISO8601DateFormatWithColonSeparatorInTime, any = false;
    bool weeks = options & NSISO8601DateFormatWithWeekOfYear, months = options & NSISO8601DateFormatWithMonth;
    long year = 2000, month = 1, week = 1, date = 1, hour = 0, minute = 0, second = 0, shift = 0;
#define NEXT (!any || !dash || sign(&reader, '-'))
    if (options & NSISO8601DateFormatWithYear) {
        if (!number(&reader, dash ? 9 : 4, &year))
            return nil;
        any = true;
    }
    if (months) {
        if (!NEXT || !number(&reader, 2, &month))
            return nil;
        any = true;
    }
    if (weeks) {
        if (!NEXT || !sign(&reader, 'W') || !number(&reader, 2, &week))
            return nil;
        any = true;
    }
    if (options & NSISO8601DateFormatWithDay) {
        if (!NEXT || !number(&reader, weeks || months ? 2 : 3, &date))
            return nil;
        any = true;
    }
    double fraction = 0;
    if (options & NSISO8601DateFormatWithTime) {
        if (any && !sign(&reader, options & NSISO8601DateFormatWithSpaceBetweenDateAndTime ? ' ' : 'T'))
            return nil;
        if (!number(&reader, 2, &hour) || (colon && !sign(&reader, ':')) || !number(&reader, 2, &minute) || (colon && !sign(&reader, ':')) ||
            !number(&reader, 2, &second))
            return nil;
        if (options & NSISO8601DateFormatWithFractionalSeconds) {
            if (!sign(&reader, '.') || *reader.at < '0' || *reader.at > '9')
                return nil;
            /* Thousandths; the others are passed over. */
            int thousandths = 0;
            for (int place = 100; *reader.at >= '0' && *reader.at <= '9'; reader.at++, place /= 10)
                thousandths += (*reader.at - '0') * place;
            fraction = thousandths / 1000.0;
        }
    }
    bool given = false;
    if (options & NSISO8601DateFormatWithTimeZone) {
        long hours, minutes = 0;
        bool west = *reader.at == '-';
        if (!sign(&reader, 'Z')) {
            if ((*reader.at != '+' && !west) || !*reader.at++ || !number(&reader, 2, &hours))
                return nil;
            sign(&reader, ':');
            number(&reader, 2, &minutes);
            shift = (hours * 60 + minutes) * (west ? -60 : 60);
        }
        given = true;
    }
    long day = weeks ? weeks_start(year) + (week - 1) * 7 + (options & NSISO8601DateFormatWithDay ? date - 1 : 0)
             : day_of(year, months ? month : 1, date);
    double time = day * 86400.0 + hour * 3600 + minute * 60 + second - NSTimeIntervalSince1970;
    if (!given) {
        /* The clocks of the zone: what holds an hour or so later may be another shift, so it is asked twice. */
        shift = [zone secondsFromGMTForDate:[NSDate dateWithTimeIntervalSinceReferenceDate:time]];
        shift = [zone secondsFromGMTForDate:[NSDate dateWithTimeIntervalSinceReferenceDate:time - shift]];
    }
    return [NSDate dateWithTimeIntervalSinceReferenceDate:time - shift + fraction];
}

static void check(NSUInteger options) {
    if (options & ~(NSUInteger)Known)
        TqRaise((CFStringRef)NSInternalInconsistencyException, "the options 0x%lx of a date of ISO 8601 have one that is not known", (unsigned long)options);
}

@implementation NSISO8601DateFormatter

- (instancetype)init {
    if ((self = [super init])) {
        _tq_zone = [[NSTimeZone timeZoneWithName:@"GMT"] retain];
        _tq_options = NSISO8601DateFormatWithInternetDateTime;
    }
    return self;
}
- (void)dealloc {
    [_tq_zone release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone {
    NSISO8601DateFormatter *copy = [super copyWithZone:zone];
    [copy setTimeZone:_tq_zone];
    copy->_tq_options = _tq_options;
    return copy;
}
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    [coder encodeInteger:(NSInteger)_tq_options forKey:@"NS.formatOptions"];
    [coder encodeObject:_tq_zone forKey:@"NS.timeZone"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    if (!(self = [self init]))
        return nil;
    NSTimeZone *zone = TqDecode(coder, [NSTimeZone class], @"NS.timeZone");
    if (zone)
        [self setTimeZone:zone];
    _tq_options = (NSUInteger)[coder decodeIntegerForKey:@"NS.formatOptions"] & Known;
    return self;
}

- (NSTimeZone *)timeZone { return _tq_zone; }
- (void)setTimeZone:(NSTimeZone *)zone {
    zone = zone ? [zone copy] : [[NSTimeZone timeZoneWithName:@"GMT"] retain];
    [_tq_zone release];
    _tq_zone = zone;
}
- (NSISO8601DateFormatOptions)formatOptions { return _tq_options; }
- (void)setFormatOptions:(NSISO8601DateFormatOptions)options {
    check(options);
    _tq_options = options;
}

- (NSString *)stringFromDate:(NSDate *)date { return text_of(date, _tq_zone, _tq_options); }
- (NSDate *)dateFromString:(NSString *)string { return date_from([string UTF8String], _tq_zone, _tq_options); }
+ (NSString *)stringFromDate:(NSDate *)date timeZone:(NSTimeZone *)zone formatOptions:(NSISO8601DateFormatOptions)options {
    check(options);
    return text_of(date, zone, options);
}
- (NSString *)stringForObjectValue:(id)object { return [object isKindOfClass:[NSDate class]] ? [self stringFromDate:object] : nil; }
- (BOOL)getObjectValue:(id *)object forString:(NSString *)string errorDescription:(NSString **)error {
    NSDate *date = [self dateFromString:string];
    if (date && object)
        *object = date;
    if (!date && error)
        *error = [NSString stringWithFormat:@"\u201C%@\u201D is no date in the form that is expected.", string];
    return date != nil;
}

@end
