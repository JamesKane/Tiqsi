/* SPDX-License-Identifier: BSD-2-Clause */
/* Dates to components and back, adding, differences, ranges and ordinals, for any calendar (docs/lld/calendars.md). */
#include "TqCalendar.h"

#include <math.h>
#include <string.h>

static const double era_length = 0x1p42; /* seconds of an era without an end, as on a Mac */

static int64_t bounded(int64_t value, int64_t most) { return value > most ? most : value < -most ? -most : value; }
static bool has(const TqParts *parts, TqUnit unit) { return parts->set & TQ_BIT(unit); }
static void put(TqParts *parts, uint32_t units, TqUnit unit, int64_t value) {
    if (units & TQ_BIT(unit)) {
        parts->value[unit] = value;
        parts->set |= TQ_BIT(unit);
    }
}

/* ---- The clock (§3) */

TqLocalTime TqLocal(const TqCalendar *calendar, CFAbsoluteTime time) {
    if (!(fabs(time) < 0x1p52)) /* also what is not a number */
        time = time > 0 ? 0x1p52 : time < 0 ? -0x1p52 : 0;
    double whole = floor(time), offset = CFTimeZoneGetSecondsFromGMT(calendar->zone, time);
    int64_t seconds = (int64_t)(whole + offset);
    TqLocalTime local = {.day = TqFloor(seconds, TqDayLength), .fraction = time - whole, .offset = offset};
    local.seconds = (int)(seconds - (int64_t)local.day * TqDayLength);
    return local;
}

CFAbsoluteTime TqAbsolute(const TqCalendar *calendar, long day, int64_t seconds) {
    double clock = (double)day * TqDayLength + (double)seconds;
#define OFFSET(TIME) CFTimeZoneGetSecondsFromGMT(calendar->zone, TIME)
    double before = OFFSET(clock - TqDayLength), after = OFFSET(clock + TqDayLength);
    if (before == after || OFFSET(clock - before) == before || OFFSET(clock - after) != after)
        return clock - before;
    return clock - after;
#undef OFFSET
}

/* ---- Weeks (§5) */

long TqWeekStart(const TqCalendar *calendar, long day) { return day - (TqWeekdayOf(day) - calendar->first_weekday + 7) % 7; }
/* The start of week 1 of a period that begins on the day. */
static long week_one(const TqCalendar *calendar, long start) {
    long week = TqWeekStart(calendar, start);
    return week + 7 - start >= calendar->least_days ? week : week + 7;
}
long TqWeekOne(TqCalendar *calendar, int extended) { return week_one(calendar, TqYearStart(calendar, extended)); }

/* The week of the year without a turn to the next year's week 1. */
static int plain_week(TqCalendar *calendar, const TqDataDay *day) {
    return (int)TqFloor(day->day - week_one(calendar, day->day - day->day_of_year + 1), 7) + 1;
}
TqWeekOf TqWeekOfYearAt(TqCalendar *calendar, const TqDataDay *day) {
    int year = day->extended;
    long one = week_one(calendar, day->day - day->day_of_year + 1), next = one;
    if (day->day < one)
        one = TqWeekOne(calendar, --year);
    else if (day->day >= one + 50 * 7 && day->day >= (next = TqWeekOne(calendar, year + 1)))
        one = next, year++;
    return (TqWeekOf){year, (int)((day->day - one) / 7) + 1};
}
/* By the date, so that October 1582 has the weeks of a whole month. */
int TqWeekOfMonthAt(const TqCalendar *calendar, const TqDataDay *day) {
    int before = ((TqWeekdayOf(day->day) - calendar->first_weekday - day->date + 1) % 7 + 7) % 7; /* days of its first week that it has not */
    return (day->date + before - 1) / 7 + (7 - before >= calendar->least_days);
}

/* ---- A date to components */

void TqDateParts(TqCalendar *calendar, CFAbsoluteTime time, uint32_t units, TqParts *parts) {
    *parts = (TqParts){.set = 0};
    TqLocalTime local = TqLocal(calendar, time);
    put(parts, units, TqHour, local.seconds / 3600);
    put(parts, units, TqMinute, local.seconds / 60 % 60);
    put(parts, units, TqSecond, local.seconds % 60);
    put(parts, units, TqNanosecond, (int64_t)(local.fraction * 1e9));
    put(parts, units, TqWeekday, TqWeekdayOf(local.day));
    if (!(units & (TQ_BIT(TqEra) | TQ_BIT(TqYear) | TQ_BIT(TqMonth) | TQ_BIT(TqDay) | TQ_BIT(TqWeek) | TQ_BIT(TqWeekdayOrdinal) | TQ_BIT(TqQuarter) |
                   TQ_BIT(TqWeekOfMonth) | TQ_BIT(TqWeekOfYear) | TQ_BIT(TqYearOfWeeks) | TQ_BIT(TqDayOfYear))))
        return;
    TqDataDay day;
    TqDayGet(calendar, local.day, &day);
    put(parts, units, TqEra, day.era);
    put(parts, units, TqYear, day.year);
    put(parts, units, TqMonth, day.month);
    put(parts, units, TqDay, day.date);
    put(parts, units, TqWeekdayOrdinal, (day.date - 1) / 7 + 1);
    put(parts, units, TqQuarter, TqKindHasQuarters(calendar->kind) ? (day.month - 1) / 3 + 1 : 0);
    put(parts, units, TqWeekOfMonth, TqWeekOfMonthAt(calendar, &day));
    put(parts, units, TqDayOfYear, day.day_of_year);
    if (units & TQ_BIT(TqMonth))
        parts->leap = day.leap, parts->leap_set = true;
    if (units & (TQ_BIT(TqWeek) | TQ_BIT(TqWeekOfYear) | TQ_BIT(TqYearOfWeeks))) {
        TqWeekOf week = TqWeekOfYearAt(calendar, &day);
        put(parts, units, TqWeek, week.week);
        put(parts, units, TqWeekOfYear, week.week);
        put(parts, units, TqYearOfWeeks, week.year + TqWeekYearShift(calendar));
    }
}

/* ---- Components to a date (§4) */

static int64_t value(const TqParts *parts, TqUnit unit, int64_t otherwise) {
    return has(parts, unit) ? bounded(parts->value[unit], 1 << 30) : otherwise;
}
static long weekday_after(const TqCalendar *calendar, long week, int64_t weekday) {
    return week + (long)(((weekday - calendar->first_weekday) % 7 + 7) % 7);
}

static long compose_day(TqCalendar *calendar, const TqParts *parts) {
    TqDataDay day = {.month = (int)value(parts, TqMonth, 1), .date = 1, .leap = parts->leap_set && parts->leap};
    day.year = (int)bounded(value(parts, TqYear, 1), 5000000);
    day.era = (int)value(parts, TqEra, -1);
    if (day.era < 0 || (calendar->kind < 2 && day.era > 1))
        day.era = TqPresentEra(calendar);
    if (has(parts, TqDay)) {
        day.date = (int)value(parts, TqDay, 1);
        return TqDayMake(calendar, &day);
    }
    bool weekday = has(parts, TqWeekday);
    int64_t wanted = value(parts, TqWeekday, calendar->first_weekday);
    long month = TqDayMake(calendar, &day);
    if (has(parts, TqYearOfWeeks) || (has(parts, TqWeekOfYear) && weekday)) {
        TqDataDay first;
        TqDayGet(calendar, month, &first);
        int year = has(parts, TqYearOfWeeks) ? (int)bounded(value(parts, TqYearOfWeeks, 1), 5000000) - TqWeekYearShift(calendar) : first.extended;
        return weekday_after(calendar, TqWeekOne(calendar, year) + 7 * (long)(value(parts, TqWeekOfYear, 1) - 1), wanted);
    }
    if (has(parts, TqWeekOfMonth) && weekday)
        return weekday_after(calendar, week_one(calendar, month) + 7 * (long)(value(parts, TqWeekOfMonth, 1) - 1), wanted);
    if (has(parts, TqWeekdayOrdinal) && weekday) {
        long ordinal = (long)value(parts, TqWeekdayOrdinal, 1);
        long first = month + (long)(((wanted - TqWeekdayOf(month)) % 7 + 7) % 7);
        if (ordinal >= 0)
            return first + 7 * (ordinal - 1);
        long next = TqMonthNext(calendar, month);
        return first + 7 * ((next - 1 - first) / 7 + ordinal + 1);
    }
    if (has(parts, TqDayOfYear)) {
        day.month = 1, day.leap = false;
        return TqDayMake(calendar, &day) + (long)value(parts, TqDayOfYear, 1) - 1;
    }
    if (weekday && !has(parts, TqYear) && !has(parts, TqMonth)) /* the first such day of all, as on a Mac */
        return month + (long)(((wanted - TqWeekdayOf(month)) % 7 + 7) % 7);
    return month;
}

static int64_t large(const TqParts *parts, TqUnit unit) { return has(parts, unit) ? bounded(parts->value[unit], 1LL << 40) : 0; }

CFAbsoluteTime TqDateMake(TqCalendar *calendar, const TqParts *parts) {
    int64_t seconds = large(parts, TqHour) * 3600 + large(parts, TqMinute) * 60 + large(parts, TqSecond);
    double fraction = has(parts, TqNanosecond) ? (double)parts->value[TqNanosecond] / 1e9 : 0;
    return TqAbsolute(calendar, compose_day(calendar, parts), seconds) + fraction;
}

/* ---- Adding (§6) */

/* The value moved by some, within length values from first on. */
static int64_t turned(int64_t now, int64_t by, int64_t first, int64_t length) {
    return first + ((now - first + by % length) % length + length) % length;
}

static long add_week_years(TqCalendar *calendar, long day, long years) {
    TqDataDay now;
    TqDayGet(calendar, day, &now);
    TqWeekOf week = TqWeekOfYearAt(calendar, &now);
    int year = week.year + (int)bounded(years, 5000000);
    long one = TqWeekOne(calendar, year), last = (TqWeekOne(calendar, year + 1) - one) / 7;
    return one + 7 * ((week.week < last ? week.week : last) - 1) + (day - TqWeekStart(calendar, day));
}

static long turn_months(TqCalendar *calendar, long day, long months) {
    TqDataDay now;
    TqDayGet(calendar, day, &now);
    long starts[16], start = TqYearStart(calendar, now.extended), end = TqYearStart(calendar, now.extended + 1);
    int count = 0, index = 0;
    for (; start < end && count < 16; start = TqMonthNext(calendar, start), count++) {
        starts[count] = start;
        if (start <= day)
            index = count;
    }
    return TqDayAddMonths(calendar, day, (long)turned(index, months, 0, count) - index);
}

/* A day that stays in the span from start to end when it moves by steps of some days. */
static long turn_days(long day, int64_t steps, long step, long start, long end) {
    long first = start + (day - start) % step, count = (end - 1 - first) / step + 1;
    return first + step * (long)turned((day - first) / step, steps, 0, count);
}

static long add_days(TqCalendar *calendar, long day, const TqParts *parts, bool wrap) {
#define STEPS(UNIT) ((long)bounded(parts->value[UNIT], 1LL << 40))
    if (has(parts, TqYear))
        day = TqDayAddYears(calendar, day, STEPS(TqYear));
    if (has(parts, TqYearOfWeeks))
        day = add_week_years(calendar, day, STEPS(TqYearOfWeeks));
    if (has(parts, TqMonth))
        day = wrap ? turn_months(calendar, day, STEPS(TqMonth)) : TqDayAddMonths(calendar, day, STEPS(TqMonth));
    static const TqUnit weeks[] = {TqWeek, TqWeekOfYear, TqWeekOfMonth, TqWeekdayOrdinal}, days[] = {TqDay, TqWeekday, TqDayOfYear};
    for (int i = 0; i < 4; i++) {
        if (!has(parts, weeks[i]))
            continue;
        if (!wrap) {
            day += 7 * STEPS(weeks[i]);
        } else if (weeks[i] == TqWeekOfMonth || weeks[i] == TqWeekdayOrdinal) {
            day = turn_days(day, STEPS(weeks[i]), 7, TqMonthStart(calendar, day), TqMonthNext(calendar, day));
        } else {
            TqDataDay now;
            TqDayGet(calendar, day, &now);
            TqWeekOf week = TqWeekOfYearAt(calendar, &now);
            day = turn_days(day, STEPS(weeks[i]), 7, TqWeekOne(calendar, week.year), TqWeekOne(calendar, week.year + 1));
        }
    }
    for (int i = 0; i < 3; i++) {
        if (!has(parts, days[i]))
            continue;
        if (!wrap) {
            day += STEPS(days[i]);
        } else if (days[i] == TqDay) {
            day = turn_days(day, STEPS(TqDay), 1, TqMonthStart(calendar, day), TqMonthNext(calendar, day));
        } else if (days[i] == TqWeekday) {
            day = turn_days(day, STEPS(TqWeekday), 1, TqWeekStart(calendar, day), TqWeekStart(calendar, day) + 7);
        } else {
            TqDataDay now;
            TqDayGet(calendar, day, &now);
            day = turn_days(day, STEPS(TqDayOfYear), 1, TqYearStart(calendar, now.extended), TqYearStart(calendar, now.extended + 1));
        }
    }
    return day;
}

CFAbsoluteTime TqAdd(TqCalendar *calendar, CFAbsoluteTime time, const TqParts *parts, bool wrap) {
    TqLocalTime local = TqLocal(calendar, time);
    long day = add_days(calendar, local.day, parts, wrap);
    if (day != local.day)
        time = TqAbsolute(calendar, day, local.seconds) + local.fraction;
    if (!wrap) {
        double seconds = (double)(large(parts, TqHour) * 3600 + large(parts, TqMinute) * 60 + large(parts, TqSecond));
        return time + seconds + (has(parts, TqNanosecond) ? (double)parts->value[TqNanosecond] / 1e9 : 0);
    }
    int hour = local.seconds / 3600, minute = local.seconds / 60 % 60, second = local.seconds % 60;
    hour = (int)turned(hour, large(parts, TqHour), 0, 24);
    minute = (int)turned(minute, large(parts, TqMinute), 0, 60);
    second = (int)turned(second, large(parts, TqSecond), 0, 60);
    int seconds = hour * 3600 + minute * 60 + second;
    if (seconds != local.seconds)
        time = TqAbsolute(calendar, day, seconds) + local.fraction;
    if (has(parts, TqNanosecond))
        time = time - local.fraction + (double)turned((int64_t)(local.fraction * 1e9), parts->value[TqNanosecond], 0, 1000000000) / 1e9;
    return time;
}

/* ---- Differences */

static CFAbsoluteTime added(TqCalendar *calendar, CFAbsoluteTime time, TqUnit unit, int64_t count) {
    TqParts parts = {.set = TQ_BIT(unit)};
    parts.value[unit] = count;
    return TqAdd(calendar, time, &parts, false);
}

void TqDifference(TqCalendar *calendar, CFAbsoluteTime from, CFAbsoluteTime to, uint32_t units, TqParts *parts) {
    static const struct { TqUnit unit; double seconds; } order[] = {
        {TqYear, 365.2425 * TqDayLength}, {TqYearOfWeeks, 365.2425 * TqDayLength}, {TqMonth, 30.436875 * TqDayLength}, {TqWeek, 7 * TqDayLength},
        {TqWeekOfYear, 7 * TqDayLength}, {TqWeekOfMonth, 7 * TqDayLength}, {TqWeekdayOrdinal, 7 * TqDayLength}, {TqDay, TqDayLength},
        {TqWeekday, TqDayLength}, {TqDayOfYear, TqDayLength}, {TqHour, 3600}, {TqMinute, 60}, {TqSecond, 1}};
    *parts = (TqParts){.set = 0};
    put(parts, units, TqEra, 0);
    put(parts, units, TqQuarter, 0);
    from = bounded((int64_t)from, 1LL << 52) + (from - trunc(from));
    to = bounded((int64_t)to, 1LL << 52) + (to - trunc(to));
    int sign = to < from ? -1 : 1;
    for (size_t i = 0; i < sizeof order / sizeof *order; i++) {
        TqUnit unit = order[i].unit;
        if (!(units & TQ_BIT(unit)))
            continue;
        int64_t count = (int64_t)trunc((to - from) / order[i].seconds);
        if (order[i].seconds >= TqDayLength) { /* a guess, since they differ in length */
#define PASSES(COUNT) ((added(calendar, from, unit, COUNT) - to) * sign > 0)
            while (count * sign > 0 && PASSES(count))
                count -= sign;
            while (!PASSES(count + sign))
                count += sign;
#undef PASSES
        }
        from = added(calendar, from, unit, count);
        put(parts, units, unit, count);
    }
    put(parts, units, TqNanosecond, (int64_t)trunc((to - from) * 1e9));
}

/* ---- Ranges and ordinals (§7): the oracle's table, unit by unit */

typedef struct {
    TqLocalTime local;
    TqDataDay day;
    TqWeekOf week;
    long year, year_end, quarter, quarter_end, month, month_end;
} Around;

static void look_around(TqCalendar *calendar, CFAbsoluteTime time, Around *around) {
    around->local = TqLocal(calendar, time);
    long day = around->local.day;
    TqDayGet(calendar, day, &around->day);
    around->week = TqWeekOfYearAt(calendar, &around->day);
    around->year = day - around->day.day_of_year + 1;
    around->year_end = TqYearStart(calendar, around->day.extended + 1);
    around->month = TqMonthStart(calendar, day);
    around->month_end = TqMonthNext(calendar, day);
    int quarter = (around->day.month - 1) / 3;
    quarter = quarter > 3 ? 3 : quarter;
    around->quarter = around->year;
    around->quarter_end = around->year_end;
#define MONTH(NUMBER) TqDayMake(calendar, &(TqDataDay){.era = -1, .extended = around->day.extended, .month = NUMBER, .date = 1})
    if (quarter > 0)
        around->quarter = MONTH(quarter * 3 + 1);
    if (quarter < 3)
        around->quarter_end = MONTH(quarter * 3 + 4);
#undef MONTH
}

/* What a span has of the month's last dates: October 1582 counts as 31. And its weeks, and its fifth weekdays. */
typedef struct { long days, weeks, ordinals; } Sums;
static Sums sums(TqCalendar *calendar, long start, long end) {
    Sums result = {0};
    while (start < end) {
        long next = TqMonthNext(calendar, start);
        TqDataDay last;
        TqDayGet(calendar, next - 1, &last);
        result.days += last.date;
        result.weeks += TqWeekOfMonthAt(calendar, &last);
        result.ordinals += (last.date + 6) / 7;
        start = next;
    }
    return result;
}

static int rank(TqUnit unit) { /* of size; units of one rank are not in each other */
    static const int8_t ranks[] = {[TqEra] = 9, [TqYear] = 8, [TqYearOfWeeks] = 8, [TqQuarter] = 7, [TqMonth] = 6, [TqWeek] = 5, [TqWeekOfYear] = 5,
                                   [TqWeekOfMonth] = 5, [TqWeekdayOrdinal] = 0, [TqDay] = 4, [TqWeekday] = 4, [TqDayOfYear] = 4, [TqHour] = 3,
                                   [TqMinute] = 2, [TqSecond] = 1, [TqNanosecond] = 0};
    return ranks[unit];
}

CFRange TqLimits(TqCalendar *calendar, TqUnit unit, bool greatest) {
    static const int years[2] = {140742, 144683};
    bool gregorian = !calendar->data;
    CFRange none = {kCFNotFound, kCFNotFound};
#define LIMIT(FIELD) TqDataFieldLimit(calendar->data, FIELD, greatest ? TqLimitMost : TqLimitLeastMost)
#define FROM(FIELD) TqDataFieldLimit(calendar->data, FIELD, TqLimitLeast)
    switch (unit) {
    case TqEra:
        if (gregorian)
            return CFRangeMake(0, TqPresentEra(calendar) + 1);
        return CFRangeMake(FROM(TqFieldEra), LIMIT(TqFieldEra) - FROM(TqFieldEra) + 1);
    case TqYear:
        if (gregorian)
            return CFRangeMake(1, years[greatest]);
        return CFRangeMake(FROM(TqFieldYear), LIMIT(TqFieldYear) - FROM(TqFieldYear) + 1);
    case TqYearOfWeeks: return gregorian ? CFRangeMake(1, years[greatest]) : none;
    case TqQuarter: return CFRangeMake(1, 4);
    case TqMonth: return CFRangeMake(1, gregorian ? 12 : LIMIT(TqFieldMonth) + 1);
    case TqDay: return CFRangeMake(1, gregorian ? (greatest ? 31 : 28) : LIMIT(TqFieldDate));
    case TqWeek: case TqWeekOfYear: return CFRangeMake(1, gregorian ? (greatest ? 53 : 52) : LIMIT(TqFieldWeekOfYear));
    case TqWeekOfMonth: return CFRangeMake(1, greatest ? 6 : 4);
    case TqWeekdayOrdinal: return CFRangeMake(1, greatest ? 5 : 4);
    case TqDayOfYear: return CFRangeMake(1, greatest ? 366 : 365);
    case TqWeekday: return CFRangeMake(1, 7);
    case TqHour: return CFRangeMake(0, 24);
    case TqMinute: case TqSecond: return CFRangeMake(0, 60);
    case TqNanosecond: return CFRangeMake(0, 1000000000);
    default: return none;
    }
#undef LIMIT
#undef FROM
}

CFRange TqRangeIn(TqCalendar *calendar, TqUnit smaller, TqUnit larger, CFAbsoluteTime time) {
    const CFRange none = {kCFNotFound, kCFNotFound};
    if (larger == TqWeek)
        larger = TqWeekOfYear;
    if (smaller == TqHour || smaller == TqMinute || smaller == TqSecond || smaller == TqNanosecond)
        return larger != TqWeekdayOrdinal && rank(larger) > rank(smaller) ? TqLimits(calendar, smaller, true) : none;
    if (smaller == TqWeekday)
        return rank(larger) >= 5 || larger == TqDayOfYear ? CFRangeMake(1, 7) : none;
    if (rank(larger) < 5 || smaller == TqEra || smaller == TqYearOfWeeks)
        return none;
    if (larger == TqEra)
        return smaller == TqDayOfYear ? none : TqLimits(calendar, smaller, true);
    Around a;
    look_around(calendar, time, &a);
    long start = larger == TqYear ? a.year : larger == TqQuarter ? a.quarter : a.month;
    long end = larger == TqYear ? a.year_end : larger == TqQuarter ? a.quarter_end : a.month_end;
    bool in_months = larger == TqYear || larger == TqQuarter || larger == TqMonth;
    switch (smaller) {
    case TqQuarter: return larger == TqYear ? CFRangeMake(1, 4) : none;
    case TqMonth:
        if (larger == TqYear)
            return TqLimits(calendar, TqMonth, true);
        return larger == TqQuarter ? CFRangeMake((a.day.month - 1) / 3 * 3 + 1, 3) : none;
    case TqWeek: case TqWeekOfYear: {
        if (larger == TqYearOfWeeks) {
            long one = TqWeekOne(calendar, a.week.year);
            return CFRangeMake(1, (TqWeekOne(calendar, a.week.year + 1) - one) / 7);
        }
        if (!in_months)
            return none;
        TqDataDay first, last;
        TqDayGet(calendar, start, &first);
        TqDayGet(calendar, end - 1, &last);
        int from = plain_week(calendar, &first), to = plain_week(calendar, &last);
        return CFRangeMake(from, to - from + 1);
    }
    case TqWeekOfMonth: return in_months ? CFRangeMake(1, sums(calendar, start, end).weeks) : none;
    case TqWeekdayOrdinal:
        if (in_months)
            return CFRangeMake(1, larger == TqMonth ? 5 : sums(calendar, start, end).ordinals);
        /* fall through: a year of weeks may have a month more */
    case TqDay:
        if (larger == TqYearOfWeeks) {
            Sums year = sums(calendar, TqYearStart(calendar, a.week.year), TqYearStart(calendar, a.week.year + 1));
            return CFRangeMake(1, smaller == TqDay ? year.days + 31 : year.ordinals + 5);
        }
        if (in_months)
            return CFRangeMake(1, sums(calendar, start, end).days);
        if (larger == TqWeekOfMonth && smaller == TqDay) {
            long week = TqWeekStart(calendar, a.local.day), from = week > a.month ? week : a.month, to = week + 7 < a.month_end ? week + 7 : a.month_end;
            TqDataDay first;
            TqDayGet(calendar, from, &first);
            return CFRangeMake(first.date, to - from);
        }
        return none;
    case TqDayOfYear: return larger == TqYear ? CFRangeMake(1, sums(calendar, start, end).days) : none;
    default: return none;
    }
}

int64_t TqOrdinalIn(TqCalendar *calendar, TqUnit smaller, TqUnit larger, CFAbsoluteTime time) {
    if (larger == TqWeek)
        larger = TqWeekOfYear;
    if (smaller == TqWeek)
        smaller = TqWeekOfYear;
    Around a;
    look_around(calendar, time, &a);
    const TqDataDay *day = &a.day;
    long week_index = a.local.day - TqWeekStart(calendar, a.local.day);
    long start; /* the day on which the larger unit begins */
    switch (larger) {
    case TqEra: start = TqEraDays(calendar, day).location; break;
    case TqYear: start = a.year; break;
    case TqQuarter: start = a.quarter; break;
    case TqMonth: start = a.month; break;
    case TqYearOfWeeks: start = TqWeekOne(calendar, a.week.year); break;
    case TqWeekOfYear: case TqWeekOfMonth: start = a.local.day - week_index; break;
    default: start = a.local.day;
    }
    long days = a.local.day - start;
    int64_t seconds = a.local.seconds;
    switch (smaller) {
    case TqYear: return larger == TqEra ? day->year : 0;
    case TqYearOfWeeks: return larger == TqEra ? a.week.year + TqWeekYearShift(calendar) : 0;
    case TqQuarter: return larger == TqYear ? (day->month - 1) / 3 + 1 : larger == TqEra ? (day->year - 1) * 4L + (day->month - 1) / 3 + 1 : 0;
    case TqMonth:
        return larger == TqYear ? day->month : larger == TqQuarter ? (day->month - 1) % 3 + 1 : larger == TqEra ? (day->year - 1) * 12L + day->month : 0;
    case TqWeekOfYear:
        if (larger == TqYearOfWeeks)
            return a.week.week;
        if (larger == TqYear)
            return plain_week(calendar, day);
        /* fall through */
    case TqWeekOfMonth:
        if (larger == TqMonth)
            return smaller == TqWeekOfMonth ? TqWeekOfMonthAt(calendar, day) : 0;
        return larger == TqEra || larger == TqQuarter ? (TqWeekStart(calendar, a.local.day) - TqWeekStart(calendar, start)) / 7 + 1 : 0;
    case TqDay:
        return larger == TqMonth ? day->date : rank(larger) >= 5 ? days + 1 : 0;
    case TqDayOfYear: return larger == TqYear || larger == TqQuarter || larger == TqYearOfWeeks ? days + 1 : 0;
    case TqWeekday:
        if (larger == TqWeekOfYear || larger == TqWeekOfMonth)
            return week_index + 1;
        /* fall through */
    case TqWeekdayOrdinal:
        if (larger == TqMonth)
            return (day->date - 1) / 7 + 1;
        if (larger == TqEra) /* at midnight one less, as on a Mac */
            return days / 7 + (seconds > 0 || a.local.fraction > 0);
        return larger == TqYear || larger == TqQuarter || larger == TqYearOfWeeks ? days / 7 + 1 : 0;
    default: break;
    }
    if (larger == TqWeekdayOrdinal || rank(larger) <= rank(smaller) || smaller == TqEra)
        return 0;
    int64_t nanoseconds = (int64_t)(a.local.fraction * 1e9);
    if (larger == TqYearOfWeeks) /* the days alone count, as on a Mac */
        seconds = 0;
    if (larger == TqHour)
        seconds %= 3600;
    else if (larger == TqMinute)
        seconds %= 60;
    else if (larger == TqSecond)
        seconds = 0;
    else
        seconds += (int64_t)days * TqDayLength;
    switch (smaller) {
    case TqHour: return seconds / 3600 + 1;
    case TqMinute: return seconds / 60 + 1;
    case TqSecond: return seconds + 1;
    default: return larger == TqEra ? 0 : seconds * 1000000000 + nanoseconds + 1;
    }
}

bool TqTimeRange(TqCalendar *calendar, TqUnit unit, CFAbsoluteTime time, CFAbsoluteTime *start, CFTimeInterval *length) {
    TqLocalTime local = TqLocal(calendar, time);
    double whole = time - local.fraction;
    switch (unit) {
    case TqHour: *length = 3600, *start = whole - local.seconds % 3600; return true;
    case TqMinute: *length = 60, *start = whole - local.seconds % 60; return true;
    case TqSecond: *length = 1, *start = whole; return true;
    case TqNanosecond: *length = 1e-9, *start = whole + floor(local.fraction * 1e9) / 1e9; return true;
    default: break;
    }
    Around a;
    look_around(calendar, time, &a);
    long from = local.day, to;
    switch (unit) {
    case TqEra: {
        CFRange era = TqEraDays(calendar, &a.day);
        *start = TqAbsolute(calendar, era.location, 0);
        if (!calendar->data) /* the same in every zone, as on a Mac */
            *start = (double)era.location * TqDayLength;
        *length = era.length ? TqAbsolute(calendar, era.location + era.length, 0) - *start : era_length;
        if (time < *start)
            *start -= era_length;
        return true;
    }
    case TqYear: from = a.year, to = a.year_end; break;
    case TqQuarter: from = a.quarter, to = a.quarter_end; break;
    case TqMonth: from = a.month, to = a.month_end; break;
    case TqYearOfWeeks: from = TqWeekOne(calendar, a.week.year), to = TqWeekOne(calendar, a.week.year + 1); break;
    case TqWeek: case TqWeekOfYear: case TqWeekOfMonth: from = TqWeekStart(calendar, from), to = from + 7; break;
    case TqDay: case TqWeekday: case TqWeekdayOrdinal: case TqDayOfYear: to = from + 1; break;
    default: return false;
    }
    *start = TqAbsolute(calendar, from, 0);
    *length = TqAbsolute(calendar, to, 0) - *start;
    return true;
}
