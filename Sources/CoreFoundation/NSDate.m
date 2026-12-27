/* SPDX-License-Identifier: BSD-2-Clause */
/* NSDate and CFDate as points in time. What a calendar says of them comes with the calendars. */
#include <CoreFoundation/CFDate.h>
#include <CoreFoundation/CFTimeZone.h>
#import <Foundation/NSDate.h>
#import <Foundation/NSString.h>

#include <math.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

#include "TqInternal.h"
#include "TqLocale.h"
#include "TqRuntime.h"
#include "TqUncounted.h"

const CFTimeInterval kCFAbsoluteTimeIntervalSince1970 = 978307200.0;
const CFTimeInterval kCFAbsoluteTimeIntervalSince1904 = 3061152000.0;

typedef struct {
    TqInstance base;
    CFAbsoluteTime time;
} TqDateLayout;

TQ_DECLARE_CLASS(TqDate);
TQ_DECLARE_CLASS(TqDatePlaceholder);
static const TqInstance placeholder = {TQ_CLASS_ADDRESS(TqDatePlaceholder), TqTypeDate};
static const TqDateLayout future = {{TQ_CLASS_ADDRESS(TqDate), TqTypeDate}, 63113904000.0};
static const TqDateLayout past = {{TQ_CLASS_ADDRESS(TqDate), TqTypeDate}, -63114076800.0};

CFAbsoluteTime CFAbsoluteTimeGetCurrent(void) {
    struct timespec now;
    clock_gettime(CLOCK_REALTIME, &now);
    return (double)now.tv_sec - kCFAbsoluteTimeIntervalSince1970 + (double)now.tv_nsec * 1e-9;
}

CFTypeID CFDateGetTypeID(void) { return TqTypeDate; }

CFDateRef CFDateCreate(CFAllocatorRef allocator, CFAbsoluteTime time) {
    TqDateLayout *date = TqCreate(allocator, TQ_CLASS_ADDRESS(TqDate), TqTypeDate, sizeof *date);
    if (date)
        date->time = time;
    return (CFDateRef)date;
}

CFAbsoluteTime CFDateGetAbsoluteTime(CFDateRef date) {
    return TQ_IS(date, TqDate) ? ((const TqDateLayout *)(const void *)date)->time
                               : [(NSDate *)date timeIntervalSinceReferenceDate];
}

CFTimeInterval CFDateGetTimeIntervalSinceDate(CFDateRef date, CFDateRef other) {
    return CFDateGetAbsoluteTime(date) - CFDateGetAbsoluteTime(other);
}

CFComparisonResult CFDateCompare(CFDateRef date, CFDateRef other, void *context) {
    (void)context;
    double a = CFDateGetAbsoluteTime(date), b = CFDateGetAbsoluteTime(other);
    return (a > b) - (a < b);
}

@implementation NSDate

+ (instancetype)allocWithZone:(NSZone *)zone {
    return self == [NSDate class] ? (id)&placeholder : [super allocWithZone:zone];
}

- (instancetype)init { return [super init]; }
- (CFTypeID)tq_typeID { return TqTypeDate; }

/* The two primitive methods are a subclass's to give. */
- (NSTimeInterval)timeIntervalSinceReferenceDate {
    TqRaise(TqInvalidArgument, "*** -timeIntervalSinceReferenceDate only defined for abstract class.  "
            "Define -[%s timeIntervalSinceReferenceDate]!", object_getClassName(self));
}
- (instancetype)initWithTimeIntervalSinceReferenceDate:(NSTimeInterval)time {
    if (object_getClass(self) == (Class)TQ_CLASS_ADDRESS(TqDatePlaceholder))
        return (id)CFDateCreate(NULL, time);
    TqRaise(TqInvalidArgument, "*** initialization method -%s cannot be sent to an abstract object of class %s: "
            "Create a concrete instance!", sel_getName(_cmd), object_getClassName(self));
}

- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}

- (instancetype)initWithTimeIntervalSinceNow:(NSTimeInterval)time {
    return [self initWithTimeIntervalSinceReferenceDate:CFAbsoluteTimeGetCurrent() + time];
}
- (instancetype)initWithTimeIntervalSince1970:(NSTimeInterval)time {
    return [self initWithTimeIntervalSinceReferenceDate:time - kCFAbsoluteTimeIntervalSince1970];
}
- (instancetype)initWithTimeInterval:(NSTimeInterval)time sinceDate:(NSDate *)date {
    return [self initWithTimeIntervalSinceReferenceDate:[date timeIntervalSinceReferenceDate] + time];
}
+ (instancetype)date { return [[[self alloc] init] autorelease]; }
+ (NSDate *)now { return [self date]; }
+ (instancetype)dateWithTimeIntervalSinceNow:(NSTimeInterval)time {
    return [[[self alloc] initWithTimeIntervalSinceNow:time] autorelease];
}
+ (instancetype)dateWithTimeIntervalSinceReferenceDate:(NSTimeInterval)time {
    return [[[self alloc] initWithTimeIntervalSinceReferenceDate:time] autorelease];
}
+ (instancetype)dateWithTimeIntervalSince1970:(NSTimeInterval)time {
    return [[[self alloc] initWithTimeIntervalSince1970:time] autorelease];
}
+ (instancetype)dateWithTimeInterval:(NSTimeInterval)time sinceDate:(NSDate *)date {
    return [[[self alloc] initWithTimeInterval:time sinceDate:date] autorelease];
}
+ (NSDate *)distantFuture { return (NSDate *)&future; }
+ (NSDate *)distantPast { return (NSDate *)&past; }
+ (NSTimeInterval)timeIntervalSinceReferenceDate { return CFAbsoluteTimeGetCurrent(); }

- (NSTimeInterval)timeIntervalSinceDate:(NSDate *)other {
    return [self timeIntervalSinceReferenceDate] - [other timeIntervalSinceReferenceDate];
}
- (NSTimeInterval)timeIntervalSinceNow { return [self timeIntervalSinceReferenceDate] - CFAbsoluteTimeGetCurrent(); }
- (NSTimeInterval)timeIntervalSince1970 { return [self timeIntervalSinceReferenceDate] + kCFAbsoluteTimeIntervalSince1970; }
- (instancetype)dateByAddingTimeInterval:(NSTimeInterval)time {
    return [NSDate dateWithTimeIntervalSinceReferenceDate:[self timeIntervalSinceReferenceDate] + time];
}
- (id)addTimeInterval:(NSTimeInterval)time { return [self dateByAddingTimeInterval:time]; }

- (NSDate *)earlierDate:(NSDate *)other {
    return !other || [self timeIntervalSinceReferenceDate] <= [other timeIntervalSinceReferenceDate] ? self : other;
}
- (NSDate *)laterDate:(NSDate *)other {
    return !other || [self timeIntervalSinceReferenceDate] >= [other timeIntervalSinceReferenceDate] ? self : other;
}
- (NSComparisonResult)compare:(NSDate *)other {
    double a = [self timeIntervalSinceReferenceDate], b = [other timeIntervalSinceReferenceDate];
    return (NSComparisonResult)((a > b) - (a < b));
}
- (BOOL)isEqualToDate:(NSDate *)other {
    return other && [self timeIntervalSinceReferenceDate] == [other timeIntervalSinceReferenceDate];
}
- (BOOL)isEqual:(id)object {
    return self == object || ([object isKindOfClass:[NSDate class]] && [self isEqualToDate:object]);
}
- (NSUInteger)hash {
    double time = [self timeIntervalSinceReferenceDate];
    return fabs(time) < 0x1p62 ? (NSUInteger)(NSInteger)floor(time) : 0;
}

/* The day of the Gregorian calendar, and before 15 October 1582 of the Julian one, as on a Mac. */
- (NSString *)description {
    double time = floor([self timeIntervalSinceReferenceDate]);
    if (!(fabs(time) < 4e15))
        return @"";
    long long seconds = (long long)time, days = seconds / 86400, rest = seconds % 86400;
    if (rest < 0) {
        rest += 86400;
        days--;
    }
    long long number = days + 2451911; /* the Julian day number of 1 January 2001 */
    long long c = number + 32082;      /* days since 1 March 4801 BC, by the Julian calendar */
    long long century = 0;
    if (number >= 2299161) {
        long long a = number + 32044;
        century = (4 * a + 3) / 146097;
        c = a - 146097 * century / 4;
    }
    long long d = (4 * c + 3) / 1461;
    if (4 * c + 3 < 0 && (4 * c + 3) % 1461)
        d--;
    long long e = c - (1461 * d - (((1461 * d) % 4) + 4) % 4) / 4, m = (5 * e + 2) / 153;
    long long day = e - (153 * m + 2) / 5 + 1, month = m + 3 - 12 * (m / 10), year = 100 * century + d - 4800 + m / 10;
    return [NSString stringWithFormat:year < 0 ? @"%05lld-%02lld-%02lld %02lld:%02lld:%02lld +0000"
                                               : @"%04lld-%02lld-%02lld %02lld:%02lld:%02lld +0000",
                                      year, month, day, rest / 3600, rest / 60 % 60, rest % 60];
}
- (NSString *)descriptionWithLocale:(id)locale {
    if (!locale)
        return [self description];
    TqLocale *in = TqLocaleOf(locale);
    CFTimeZoneRef zone = CFTimeZoneCopyDefault();
    char name[128];
    CFStringRef text = CFStringGetCString(CFTimeZoneGetName(zone), name, sizeof name, kCFStringEncodingASCII)
                           ? TqDataCopyFullDate(TqLocaleName(in ? in : TqLocaleCurrent()), name, [self timeIntervalSinceReferenceDate]) : NULL;
    CFRelease(zone);
    return text ? [(NSString *)text autorelease] : [self description];
}

@end

/* Values out of range carry over, and what follows is not read, as on a Mac. */
static bool read_date(NSString *text, CFAbsoluteTime *time) {
    const char *given = [text UTF8String];
    int year, month, day, hour, minute, second, end = 0;
    char sign, digits[5];
    if (!given || *given < '0' || *given > '9' ||
        sscanf(given, "%9d-%9d-%9d %9d:%9d:%9d %c%n", &year, &month, &day, &hour, &minute, &second, &sign, &end) != 7 ||
        (sign != '+' && sign != '-') || sscanf(given + end, "%4[0-9]", digits) != 1 || strlen(digits) != 4)
        return false;
    int offset = ((digits[0] - '0') * 10 + digits[1] - '0') * 3600 + ((digits[2] - '0') * 10 + digits[3] - '0') * 60;
    CFCalendarRef calendar = CFCalendarCreateWithIdentifier(NULL, kCFGregorianCalendar);
    CFTimeZoneRef zone = CFTimeZoneCreateWithTimeIntervalFromGMT(NULL, 0);
    CFCalendarSetTimeZone(calendar, zone);
    bool made = CFCalendarComposeAbsoluteTime(calendar, time, "yMdHms", year, month, day, hour, minute, second);
    *time -= sign == '-' ? -offset : offset;
    CFRelease(zone);
    CFRelease(calendar);
    return made;
}

@implementation NSDate (NSCalendarDateExtras)
- (id)initWithString:(NSString *)text {
    CFAbsoluteTime time = 0;
    if (read_date(text, &time))
        return [self initWithTimeIntervalSinceReferenceDate:time];
    [self release];
    return nil;
}
+ (id)dateWithString:(NSString *)text { return [[[self alloc] initWithString:text] autorelease]; }
@end

@interface TqDatePlaceholder : NSDate
@end
@implementation TqDatePlaceholder
- (instancetype)init { return (id)CFDateCreate(NULL, CFAbsoluteTimeGetCurrent()); }
TQ_NEVER_COUNTED
@end

@interface TqDate : NSDate
@end
@implementation TqDate
- (NSTimeInterval)timeIntervalSinceReferenceDate { return ((TqDateLayout *)(void *)self)->time; }
#define IS_STATIC ((void *)self == (void *)&future || (void *)self == (void *)&past)
- (instancetype)retain { return IS_STATIC ? self : [super retain]; }
- (oneway void)release {
    if (!IS_STATIC)
        [super release];
}
- (instancetype)autorelease { return IS_STATIC ? self : [super autorelease]; }
- (void)dealloc {
    TqDestroy(self);
    return;
    [super dealloc]; /* not reached: TqDestroy has ended the object */
}
@end
