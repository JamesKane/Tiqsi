/* SPDX-License-Identifier: BSD-2-Clause */
/* How each calendar counts days, and nothing else (docs/lld/calendars.md §2). */
#include "TqCalendar.h"

#include <string.h>

enum { Gregorian, ISO, Buddhist, RepublicOfChina, Japanese, Other };
enum { Reform = -152750, FirstNamedEra = 232 }; /* 15 October 1582; Meiji */

static const char *const names[] = {"gregorian", "iso8601", "buddhist", "roc", "japanese", "chinese", "coptic", "ethiopic", "ethiopic-amete-alem",
                                    "hebrew", "indian", "islamic", "islamic-civil", "persian", "islamic-tbla", "islamic-umalqura"};
static const struct { int year, month, date; } eras[] = {{1868, 9, 8}, {1912, 7, 30}, {1926, 12, 25}, {1989, 1, 8}, {2019, 5, 1}};
enum { EraCount = sizeof eras / sizeof *eras };

int TqCalendarKind(CFStringRef name, CFStringRef *identifier) {
    const CFStringRef constants[] = {kCFGregorianCalendar, kCFISO8601Calendar, kCFBuddhistCalendar, kCFRepublicOfChinaCalendar,
        kCFJapaneseCalendar, kCFChineseCalendar, CFSTR("coptic"), CFSTR("ethiopic"), CFSTR("ethiopic-amete-alem"), kCFHebrewCalendar,
        kCFIndianCalendar, kCFIslamicCalendar, kCFIslamicCivilCalendar, kCFPersianCalendar, kCFIslamicTabularCalendar, kCFIslamicUmmAlQuraCalendar};
    for (size_t i = 0; name && i < sizeof constants / sizeof *constants; i++)
        if (CFEqual(name, constants[i])) {
            *identifier = constants[i];
            return (int)i;
        }
    return -1;
}

int TqWeekYearShift(const TqCalendar *calendar) {
    const char *name = names[calendar->kind];
    return !strcmp(name, "chinese") ? -2637 : !strcmp(name, "ethiopic-amete-alem") ? 5500 : 0;
}

bool TqKindHasQuarters(int kind) { return kind == Gregorian || kind == ISO; }

/* Japan's needs data as well, for the eras before Meiji. */
bool TqDaysOpen(TqCalendar *calendar) {
    pthread_mutex_init(&calendar->lock, NULL);
    if (calendar->kind >= Japanese)
        calendar->data = TqDataCalendarMake(names[calendar->kind]);
    return calendar->kind < Japanese || calendar->data;
}
void TqDaysClose(TqCalendar *calendar) {
    TqDataCalendarClose(calendar->data);
    pthread_mutex_destroy(&calendar->lock);
}

/* ---- The Gregorian calendar, and the Julian one before it */

static long civil_day(long year, long month, long date, bool julian) {
    long a = month <= 2, y = year + 4800 - a, m = month + 12 * a - 3;
    long day = date + (153 * m + 2) / 5 + 365 * y + TqFloor(y, 4) - 2451911 - 32083;
    if (!julian)
        day += -TqFloor(y, 100) + TqFloor(y, 400) + 38;
    return day;
}
static long make_civil(long year, long month, long date) {
    year += TqFloor(month - 1, 12);
    month -= 12 * TqFloor(month - 1, 12);
    long day = civil_day(year, month, date, false);
    return day < Reform ? civil_day(year, month, date, true) : day;
}
static void get_civil(long day, TqDataDay *result) {
    bool julian = day < Reform;
    long century = 0, c = day + 2451911 + (julian ? 32082 : 32044);
    if (!julian) {
        long a = c;
        century = TqFloor(4 * a + 3, 146097);
        c = a - TqFloor(146097 * century, 4);
    }
    long d = TqFloor(4 * c + 3, 1461), e = c - TqFloor(1461 * d, 4), m = (5 * e + 2) / 153;
    result->date = (int)(e - (153 * m + 2) / 5 + 1);
    result->month = (int)(m + 3 - 12 * (m / 10));
    result->extended = (int)(100 * century + d - 4800 + m / 10);
    result->day = day;
    result->day_of_year = (int)(day - make_civil(result->extended, 1, 1)) + 1;
    result->leap = false;
}
static int civil_length(long year, int month) { /* the last date, also in October 1582 */
    static const uint8_t lengths[] = {31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31};
    bool leap = year % 4 == 0 && (year <= 1582 || year % 100 != 0 || year % 400 == 0);
    return lengths[month - 1] + (month == 2 && leap);
}

/* ---- All */

static long era_start(int index) { return make_civil(eras[index].year, eras[index].month, eras[index].date); }
#define LOCKED(CALENDAR, STATEMENT)                                                                 \
    do {                                                                                            \
        pthread_mutex_lock(&(CALENDAR)->lock);                                                      \
        STATEMENT;                                                                                  \
        pthread_mutex_unlock(&(CALENDAR)->lock);                                                    \
    } while (0)

void TqDayGet(TqCalendar *calendar, long day, TqDataDay *result) {
    if (calendar->kind >= Other) {
        LOCKED(calendar, TqDataDayFrom(calendar->data, day, result));
        return;
    }
    get_civil(day, result);
    int year = result->extended;
    switch (calendar->kind) {
    case Buddhist: result->era = 0, result->year = year + 543; break;
    case RepublicOfChina: result->era = year > 1911, result->year = year > 1911 ? year - 1911 : 1912 - year; break;
    case Japanese:
        for (int i = EraCount; i-- > 0; )
            if (day >= era_start(i)) {
                result->era = FirstNamedEra + i, result->year = year - eras[i].year + 1;
                return;
            }
        TqDataDay old;
        LOCKED(calendar, TqDataDayFrom(calendar->data, day, &old));
        result->era = old.era, result->year = old.year;
        break;
    default: result->era = year > 0, result->year = year > 0 ? year : 1 - year;
    }
}

int TqPresentEra(TqCalendar *calendar) {
    TqDataDay now;
    if (calendar->kind <= ISO || calendar->kind == RepublicOfChina)
        return 1;
    TqDayGet(calendar, TqFloor((long)CFAbsoluteTimeGetCurrent(), TqDayLength), &now);
    return now.era;
}

static long bounded(long value, long most) { return value > most ? most : value < -most ? -most : value; }

long TqDayMake(TqCalendar *calendar, const TqDataDay *parts) {
    long day, year = parts->era < 0 ? parts->extended : parts->year;
    if (calendar->kind >= Other) {
        LOCKED(calendar, day = TqDataDayOf(calendar->data, parts));
        return day;
    }
    if (parts->era >= 0)
        switch (calendar->kind) {
        case Buddhist: year -= 543; break;
        case RepublicOfChina: year = parts->era ? year + 1911 : 1912 - year; break;
        case Japanese:
            if (parts->era < FirstNamedEra) {
                LOCKED(calendar, day = TqDataDayOf(calendar->data, parts));
                return day;
            }
            year += eras[parts->era - FirstNamedEra < EraCount ? parts->era - FirstNamedEra : EraCount - 1].year - 1;
            break;
        default: year = parts->era ? year : 1 - year;
        }
    return make_civil(year, parts->month, parts->date);
}

long TqDayAddMonths(TqCalendar *calendar, long day, long months) {
    if (calendar->kind >= Other) {
        LOCKED(calendar, day = TqDataAddMonths(calendar->data, day, bounded(months, 60000000)));
        return day;
    }
    TqDataDay now;
    get_civil(day, &now);
    long month = now.month - 1 + bounded(months, 60000000), year = now.extended + TqFloor(month, 12);
    month -= 12 * TqFloor(month, 12);
    int length = civil_length(year, (int)month + 1);
    return make_civil(year, month + 1, now.date < length ? now.date : length);
}
long TqDayAddYears(TqCalendar *calendar, long day, long years) {
    years = bounded(years, 5000000);
    if (calendar->kind < Other)
        return TqDayAddMonths(calendar, day, 12 * years);
    LOCKED(calendar, day = TqDataAddYears(calendar->data, day, years));
    return day;
}

long TqMonthStart(TqCalendar *calendar, long day) {
    TqDataDay now;
    TqDayGet(calendar, day, &now);
    return calendar->kind < Other ? make_civil(now.extended, now.month, 1) : day - now.date + 1;
}
long TqMonthNext(TqCalendar *calendar, long day) { return TqDayAddMonths(calendar, TqMonthStart(calendar, day), 1); }
long TqYearStart(TqCalendar *calendar, int extended) {
    return calendar->kind < Other ? make_civil(extended, 1, 1)
                                  : TqDayMake(calendar, &(TqDataDay){.era = -1, .extended = extended, .month = 1, .date = 1});
}

/* Ours has its odd beginning from a Mac: 3 January of year 1, which is 1 January by today's rule. */
CFRange TqEraDays(TqCalendar *calendar, const TqDataDay *day) {
    int index = day->era - FirstNamedEra;
    if (calendar->kind == Japanese && index >= 0)
        return CFRangeMake(era_start(index), index + 1 < EraCount ? era_start(index + 1) - era_start(index) : 0);
    if (calendar->data && strcmp(names[calendar->kind], "chinese") == 0) {
        long start = TqYearStart(calendar, day->extended - day->year + 1);
        return CFRangeMake(start, TqYearStart(calendar, day->extended - day->year + 61) - start);
    }
    return CFRangeMake(calendar->kind < Other ? civil_day(1, 1, 1, false) : TqYearStart(calendar, 1), 0);
}
