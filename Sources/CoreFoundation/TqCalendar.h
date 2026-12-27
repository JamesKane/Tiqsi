/* SPDX-License-Identifier: BSD-2-Clause */
/* What the files of the calendar share (docs/lld/calendars.md §2). */
#ifndef TQ_CALENDAR_H
#define TQ_CALENDAR_H

#include <CoreFoundation/CFCalendar.h>
#include <pthread.h>

#include "TqInternal.h"
#include "TqLocaleData.h"

/* Each is the number of its bit in CFCalendarUnit and NSCalendarUnit. */
typedef enum {
    TqEra = 1, TqYear, TqMonth, TqDay, TqHour, TqMinute, TqSecond, TqWeek, TqWeekday, TqWeekdayOrdinal, TqQuarter, TqWeekOfMonth,
    TqWeekOfYear, TqYearOfWeeks, TqNanosecond, TqDayOfYear, TqUnitEnd
} TqUnit;
#define TQ_BIT(UNIT) (1u << (UNIT))
enum { TqDayLength = 86400, TqAllUnits = (TQ_BIT(TqUnitEnd) - 2) & ~TQ_BIT(TqWeek) };

typedef struct {
    int64_t value[TqUnitEnd];
    uint32_t set; /* of TQ_BIT */
    bool leap, leap_set;
} TqParts;

typedef struct {
    TqInstance base;
    int kind;
    CFStringRef identifier; /* a constant */
    TqDataCalendarOpen *data; /* NULL for the family of the Gregorian calendar */
    pthread_mutex_t lock;     /* of data */
    CFLocaleRef locale;
    CFTimeZoneRef zone;
    int first_weekday, least_days;
    bool first_is_set, least_is_set;
} TqCalendar;

/* ---- Days (TqCalendarDays.c). A day is counted from 1 January 2001. */

/* The kind, or -1. The identifier may be NULL. */
int TqCalendarKind(CFStringRef name, CFStringRef *identifier);
bool TqKindHasQuarters(int kind);
/* False if the kind has no data. */
bool TqDaysOpen(TqCalendar *calendar);
void TqDaysClose(TqCalendar *calendar);
void TqDayGet(TqCalendar *calendar, long day, TqDataDay *result);
/* From era, year, month, leap and date, which may be out of range; from extended if era is -1. */
long TqDayMake(TqCalendar *calendar, const TqDataDay *parts);
long TqDayAddMonths(TqCalendar *calendar, long day, long months);
long TqDayAddYears(TqCalendar *calendar, long day, long years);
int TqPresentEra(TqCalendar *calendar);
/* The first of the month, or of the year, that has the day; and of the next. */
long TqMonthStart(TqCalendar *calendar, long day);
long TqMonthNext(TqCalendar *calendar, long day);
long TqYearStart(TqCalendar *calendar, int extended);
CFRange TqEraDays(TqCalendar *calendar, const TqDataDay *day); /* the length is 0 if it has no end */

/* What is added to an extended year for the year of a week, as on a Mac. */
int TqWeekYearShift(const TqCalendar *calendar);

static inline long TqFloor(long a, long b) { return a / b - (a % b < 0); }
static inline int TqWeekdayOf(long day) { return (int)(day + 1 - 7 * TqFloor(day + 1, 7)) + 1; }

/* ---- Time (TqCalendar.c) */

typedef struct {
    long day;
    int seconds;     /* since midnight, by the clock */
    double fraction; /* of a second */
    double offset;   /* of the zone */
} TqLocalTime;
TqLocalTime TqLocal(const TqCalendar *calendar, CFAbsoluteTime time);
/* The times of a day and seconds: if the clock never shows it, later by the gap; if twice, the first. */
CFAbsoluteTime TqAbsolute(const TqCalendar *calendar, long day, int64_t seconds);

typedef struct {
    int year; /* extended */
    int week;
} TqWeekOf;
long TqWeekOne(TqCalendar *calendar, int extended);
long TqWeekStart(const TqCalendar *calendar, long day);
TqWeekOf TqWeekOfYearAt(TqCalendar *calendar, const TqDataDay *day);
int TqWeekOfMonthAt(const TqCalendar *calendar, const TqDataDay *day);

void TqDateParts(TqCalendar *calendar, CFAbsoluteTime time, uint32_t units, TqParts *parts);
CFAbsoluteTime TqDateMake(TqCalendar *calendar, const TqParts *parts);
CFAbsoluteTime TqAdd(TqCalendar *calendar, CFAbsoluteTime time, const TqParts *parts, bool wrap);
void TqDifference(TqCalendar *calendar, CFAbsoluteTime from, CFAbsoluteTime to, uint32_t units, TqParts *parts);

/* Not found: a location of kCFNotFound, and 0 for an ordinal. */
CFRange TqRangeIn(TqCalendar *calendar, TqUnit smaller, TqUnit larger, CFAbsoluteTime time);
int64_t TqOrdinalIn(TqCalendar *calendar, TqUnit smaller, TqUnit larger, CFAbsoluteTime time);
bool TqTimeRange(TqCalendar *calendar, TqUnit unit, CFAbsoluteTime time, CFAbsoluteTime *start, CFTimeInterval *length);
CFRange TqLimits(TqCalendar *calendar, TqUnit unit, bool greatest);

/* ---- Matching (TqCalendarMatch.c) */

enum { TqMatchStrictly = 1 << 1, TqMatchBackwards = 1 << 2, TqPreviousTime = 1 << 8, TqNextTimeKeeping = 1 << 9, TqNextTime = 1 << 10, TqLast = 1 << 13 };
/* Calls take with each match after the start, until it answers false or there is none. */
void TqMatch(TqCalendar *calendar, CFAbsoluteTime start, const TqParts *parts, CFOptionFlags options,
             bool (*take)(CFAbsoluteTime time, bool exact, void *info), void *info);

/* The calendar behind an NSCalendar (NSCalendar.m). */
TqCalendar *TqCalendarOf(CFTypeRef calendar);

#endif
