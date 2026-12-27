/* SPDX-License-Identifier: BSD-2-Clause */
/* The dates that match components (docs/lld/calendars.md §8). */
#include "TqCalendar.h"

#include <math.h>

enum { MostMisses = 6000 }; /* periods without a match, after which there is none: 400 years of months, and some */

typedef struct {
    TqCalendar *calendar;
    const TqParts *parts;
    CFOptionFlags options;
    TqLocalTime start;
    int64_t seconds; /* since midnight, as asked: what is not is 0 */
} Search;

static bool has(const Search *search, TqUnit unit) { return search->parts->set & TQ_BIT(unit); }
static long wanted(const Search *search, TqUnit unit) {
    int64_t value = search->parts->value[unit];
    return value > 1 << 30 ? 1 << 30 : value < -(1 << 30) ? -(1 << 30) : (long)value;
}

/* The period in which each candidate is looked for. */
static TqUnit period_of(const Search *search) {
    if (has(search, TqDay) || has(search, TqWeekdayOrdinal) || has(search, TqWeekOfMonth))
        return TqMonth;
    if (has(search, TqWeekOfYear) || has(search, TqWeek) || has(search, TqYearOfWeeks))
        return TqYearOfWeeks;
    if (has(search, TqDayOfYear) || has(search, TqYear) || has(search, TqEra))
        return has(search, TqMonth) ? TqMonth : TqYear;
    if (has(search, TqMonth) || has(search, TqQuarter))
        return TqMonth;
    if (has(search, TqWeekday))
        return TqWeekOfYear;
    return has(search, TqHour) ? TqDay : has(search, TqMinute) ? TqHour : has(search, TqSecond) ? TqMinute : TqSecond;
}

/* The first day of the period with the day, and of the next. */
static void days_of(const Search *search, TqUnit period, long day, long *start, long *end) {
    TqCalendar *calendar = search->calendar;
    TqDataDay now;
    switch (period) {
    case TqMonth: *start = TqMonthStart(calendar, day), *end = TqMonthNext(calendar, day); break;
    case TqYear:
        TqDayGet(calendar, day, &now);
        *start = day - now.day_of_year + 1, *end = TqYearStart(calendar, now.extended + 1);
        break;
    case TqYearOfWeeks: {
        TqDayGet(calendar, day, &now);
        int year = TqWeekOfYearAt(calendar, &now).year;
        *start = TqWeekOne(calendar, year), *end = TqWeekOne(calendar, year + 1);
        break;
    }
    case TqWeekOfYear: *start = TqWeekStart(calendar, day), *end = *start + 7; break;
    default: *start = day, *end = day + 1;
    }
}

typedef enum { Found, Missing, Passed } Day; /* Missing: the period has no such day, and an option may find another */

static Day day_in(const Search *search, TqUnit period, long start, long end, long *day) {
    TqCalendar *calendar = search->calendar;
    bool weekday = has(search, TqWeekday);
    long name = weekday ? wanted(search, TqWeekday) : calendar->first_weekday, first = start + ((name - TqWeekdayOf(start)) % 7 + 7) % 7;
    TqDataDay now;
    TqDayGet(calendar, start, &now);
    if (period != TqYearOfWeeks) {
        if ((has(search, TqEra) && now.era != wanted(search, TqEra) && period != TqYear) || (has(search, TqYear) && now.year != wanted(search, TqYear)))
            return Passed;
    }
    if (period == TqMonth && ((has(search, TqMonth) && (now.month != wanted(search, TqMonth) || now.leap != (search->parts->leap_set && search->parts->leap))) ||
                              (has(search, TqQuarter) && (now.month - 1) / 3 + 1 != wanted(search, TqQuarter))))
        return Passed;
    *day = start;
    bool other_exists = false; /* a day that is missing has one in its place */
    if (has(search, TqDay)) {
        TqDataDay last;
        TqDayGet(calendar, end - 1, &last);
        long date = wanted(search, TqDay);
        other_exists = true;
        if (date < 1)
            return Passed;
        *day = date > last.date ? end : TqDayMake(calendar, &(TqDataDay){.era = -1, .extended = now.extended, .month = now.month, .date = (int)date, .leap = now.leap});
    } else if (has(search, TqWeekdayOrdinal)) {
        long ordinal = wanted(search, TqWeekdayOrdinal), from = weekday ? first : start;
        *day = ordinal >= 0 ? from + 7 * (ordinal - 1) : from + 7 * ((end - 1 - from) / 7 + ordinal + 1);
    } else if (has(search, TqWeekOfMonth)) {
        long week = TqWeekStart(calendar, start);
        week += week + 7 - start >= calendar->least_days ? 0 : 7;
        *day = week + 7 * (wanted(search, TqWeekOfMonth) - 1) + (weekday ? ((name - calendar->first_weekday) % 7 + 7) % 7 : 0);
    } else if (period == TqYearOfWeeks) {
        TqWeekOf week = TqWeekOfYearAt(calendar, &now);
        if (has(search, TqYearOfWeeks) && week.year + TqWeekYearShift(calendar) != wanted(search, TqYearOfWeeks))
            return Passed;
        long number = has(search, TqWeekOfYear) ? wanted(search, TqWeekOfYear) : has(search, TqWeek) ? wanted(search, TqWeek) : 1;
        *day = start + 7 * (number - 1) + (weekday ? ((name - calendar->first_weekday) % 7 + 7) % 7 : 0);
    } else if (has(search, TqDayOfYear)) {
        *day = start + wanted(search, TqDayOfYear) - 1;
        other_exists = true;
    } else if (weekday) {
        *day = first;
    }
    if (*day < start)
        return Passed;
    if (*day >= end) {
        *day = end;
        return other_exists ? Missing : Passed;
    }
    return !weekday || TqWeekdayOf(*day) == ((name - 1) % 7 + 7) % 7 + 1 ? Found : Passed;
}

/* The smaller units as asked, or as they are in the start. */
static int64_t kept(const Search *search) {
    const TqParts *parts = search->parts;
    int now = search->start.seconds;
    return (has(search, TqHour) ? parts->value[TqHour] : now / 3600) * 3600 + (has(search, TqMinute) ? parts->value[TqMinute] : now / 60 % 60) * 60 +
           (has(search, TqSecond) ? parts->value[TqSecond] : now % 60);
}

/* A moment of a day by the clock. False if there is none. */
static bool moment(const Search *search, long day, int64_t seconds, CFAbsoluteTime *time, bool *exact) {
    TqCalendar *calendar = search->calendar;
    *time = TqAbsolute(calendar, day, seconds);
    TqLocalTime shown = TqLocal(calendar, *time);
    CFAbsoluteTime change = CFTimeZoneGetNextDaylightSavingTimeTransition(calendar->zone, *time - TqDayLength);
    if (shown.day != day || shown.seconds != seconds) { /* the clock went forward over it */
        *exact = false;
        if (search->options & TqMatchStrictly)
            return false;
        if (search->options & TqPreviousTime)
            *time -= CFTimeZoneGetSecondsFromGMT(calendar->zone, *time) - CFTimeZoneGetSecondsFromGMT(calendar->zone, *time - TqDayLength);
        else if (!(search->options & TqNextTimeKeeping) && change <= *time)
            *time = change;
    } else if (search->options & TqLast) {
        CFAbsoluteTime later = *time + shown.offset - CFTimeZoneGetSecondsFromGMT(calendar->zone, *time + TqDayLength);
        TqLocalTime again = TqLocal(calendar, later);
        if (later > *time && again.day == day && again.seconds == seconds)
            *time = later;
    }
    return true;
}

static bool match_in_days(const Search *search, TqUnit period, long start, long end, CFAbsoluteTime *time, bool *exact) {
    long day;
    *exact = true;
    switch (day_in(search, period, start, end, &day)) {
    case Passed: return false;
    case Found: return moment(search, day, search->seconds, time, exact);
    default: break;
    }
    bool ignored;
    *exact = false;
    if (search->options & TqMatchStrictly)
        return false;
    if (search->options & TqPreviousTime)
        return moment(search, day - 1, kept(search), time, &ignored);
    return moment(search, day, search->options & TqNextTimeKeeping ? kept(search) : 0, time, &ignored);
}

void TqMatch(TqCalendar *calendar, CFAbsoluteTime start, const TqParts *parts, CFOptionFlags options,
             bool (*take)(CFAbsoluteTime, bool, void *), void *info) {
    Search search = {calendar, parts, options, TqLocal(calendar, start), 0};
    if (!parts->set || (has(&search, TqHour) && (uint64_t)parts->value[TqHour] > 23) || (has(&search, TqMinute) && (uint64_t)parts->value[TqMinute] > 59) ||
        (has(&search, TqSecond) && (uint64_t)parts->value[TqSecond] > 59))
        return;
    search.seconds = (has(&search, TqHour) ? parts->value[TqHour] * 3600 : 0) + (has(&search, TqMinute) ? parts->value[TqMinute] * 60 : 0) +
                     (has(&search, TqSecond) ? parts->value[TqSecond] : 0);
    double fraction = has(&search, TqNanosecond) ? (double)parts->value[TqNanosecond] / 1e9 : 0;
    TqUnit period = period_of(&search);
    bool backwards = options & TqMatchBackwards;
    double last = start;
    if (period == TqHour || period == TqMinute || period == TqSecond) { /* each hour has its minutes, whatever the clock does */
        double length = period == TqHour ? 3600 : period == TqMinute ? 60 : 1;
        double time = start - search.start.fraction - fmod(search.start.seconds, length) + (double)search.seconds + fraction;
        if (backwards ? time >= start : time <= start)
            time += backwards ? -length : length;
        while (take(time, true, info))
            time += backwards ? -length : length;
        return;
    }
    long from, to;
    days_of(&search, period, search.start.day, &from, &to);
    /* A match that is not exact may lie in the period after its own. */
    if (!backwards)
        days_of(&search, period, from - 1, &from, &to);
    for (int misses = 0; misses < MostMisses; misses++) {
        CFAbsoluteTime time;
        bool exact;
        if (match_in_days(&search, period, from, to, &time, &exact)) {
            time += fraction;
            if (backwards ? time < last : time > last) {
                if (!take(time, exact, info))
                    return;
                last = time;
                misses = 0;
            }
        }
        days_of(&search, period, backwards ? from - 1 : to, &from, &to);
    }
}
