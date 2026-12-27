/* SPDX-License-Identifier: BSD-2-Clause */
/* TZif, by RFC 9636, and the rule in POSIX's form at its end (docs/lld/calendars.md §1). */
#include "TqZone.h"

#include <stdlib.h>
#include <string.h>

enum { HeaderSize = 44, Day = 86400, MostOffset = 26 * 3600, MostRuleTime = 167 * 3600, EventsAround = 8 };

typedef struct {
    int32_t offset;
    bool daylight;
} Type;

/* When in a year a rule changes the clock. */
typedef struct {
    char kind;                /* 'M' month, week, weekday; 'J' a day from 1 without 29 February; 'D' a day from 0 */
    int month, week, weekday; /* the day is in month for the other two */
    int32_t time;             /* seconds after midnight, by the clock before the change */
} Change;

struct TqZoneRules {
    size_t count;
    int64_t *times;
    uint8_t *kinds;
    int type_count;
    Type types[256];
    bool has_rule, rule_saves;
    Type standard, daylight;
    Change begin, end; /* of daylight saving */
};

static uint32_t big32(const uint8_t *b) { return (uint32_t)b[0] << 24 | (uint32_t)b[1] << 16 | (uint32_t)b[2] << 8 | b[3]; }
static int64_t big64(const uint8_t *b) { return (int64_t)((uint64_t)big32(b) << 32 | big32(b + 4)); }

/* ---- The last line: EST5EDT,M3.2.0,M11.1.0 */

typedef struct { const char *at, *end; } Text;

static bool take(Text *text, char c) { return text->at < text->end && *text->at == c && text->at++; }

static bool number(Text *text, int most, int *value) {
    const char *start = text->at;
    for (*value = 0; text->at < text->end && *text->at >= '0' && *text->at <= '9'; text->at++) {
        *value = *value * 10 + (*text->at - '0');
        if (*value > most)
            return false;
    }
    return text->at > start;
}

static bool name(Text *text) {
    const char *start = text->at;
    if (take(text, '<')) {
        while (text->at < text->end && *text->at != '>')
            text->at++;
        return take(text, '>');
    }
    while (text->at < text->end && ((*text->at | 32) >= 'a' && (*text->at | 32) <= 'z'))
        text->at++;
    return text->at - start >= 3;
}

static bool clock_time(Text *text, int32_t *seconds) {
    bool negative = take(text, '-');
    if (!negative)
        take(text, '+');
    int hours, minutes = 0, rest = 0;
    if (!number(text, 167, &hours) || (take(text, ':') && (!number(text, 59, &minutes) || (take(text, ':') && !number(text, 59, &rest)))))
        return false;
    *seconds = hours * 3600 + minutes * 60 + rest;
    if (negative)
        *seconds = -*seconds;
    return true;
}

static bool change(Text *text, Change *result) {
    if (!take(text, ','))
        return false;
    if (take(text, 'M')) {
        result->kind = 'M';
        if (!number(text, 12, &result->month) || !take(text, '.') || !number(text, 5, &result->week) || !take(text, '.') ||
            !number(text, 6, &result->weekday) || !result->month || !result->week)
            return false;
    } else {
        result->kind = take(text, 'J') ? 'J' : 'D';
        if (!number(text, 365, &result->month) || (result->kind == 'J' && !result->month))
            return false;
    }
    result->time = 2 * 3600;
    return !take(text, '/') || clock_time(text, &result->time);
}

/* An offset here is counted to the west. */
static bool parse_rule(TqZoneRules *rules, Text text) {
    int32_t west;
    if (!name(&text) || !clock_time(&text, &west) || abs(west) > MostOffset)
        return false;
    rules->standard = (Type){-west, false};
    if (text.at < text.end) {
        if (!name(&text))
            return false;
        rules->daylight = (Type){-west + 3600, true};
        if (text.at < text.end && *text.at != ',') {
            if (!clock_time(&text, &west) || abs(west) > MostOffset)
                return false;
            rules->daylight.offset = -west;
        }
        if (!change(&text, &rules->begin) || !change(&text, &rules->end) || text.at != text.end)
            return false;
        rules->rule_saves = true;
    }
    return rules->has_rule = true;
}

/* ---- The file */

typedef struct { size_t times, types, letters, leaps, standards, universals; } Counts;

static bool read_counts(const uint8_t *bytes, size_t length, Counts *counts) {
    if (length < HeaderSize || memcmp(bytes, "TZif", 4))
        return false;
    *counts = (Counts){.universals = big32(bytes + 20), .standards = big32(bytes + 24), .leaps = big32(bytes + 28),
                       .times = big32(bytes + 32), .types = big32(bytes + 36), .letters = big32(bytes + 40)};
    return true;
}
static size_t size_of(const Counts *c, size_t width) {
    return c->times * (width + 1) + c->types * 6 + c->letters + c->leaps * (width + 4) + c->standards + c->universals;
}

static bool fill(TqZoneRules *rules, const uint8_t *bytes, const Counts *counts, size_t width) {
    if (counts->types < 1 || counts->types > 256)
        return false;
    rules->count = counts->times;
    rules->type_count = (int)counts->types;
    if (rules->count) {
        rules->times = malloc(rules->count * sizeof *rules->times);
        rules->kinds = malloc(rules->count);
        if (!rules->times || !rules->kinds)
            return false;
    }
    const uint8_t *kinds = bytes + counts->times * width, *types = kinds + counts->times;
    for (size_t i = 0; i < rules->count; i++) {
        rules->times[i] = width == 8 ? big64(bytes + i * 8) : (int32_t)big32(bytes + i * 4);
        rules->kinds[i] = kinds[i];
        if (kinds[i] >= counts->types || (i && rules->times[i] <= rules->times[i - 1]))
            return false;
    }
    for (int i = 0; i < rules->type_count; i++) {
        rules->types[i] = (Type){(int32_t)big32(types + 6 * i), types[6 * i + 4] != 0};
        if (rules->types[i].offset > MostOffset || rules->types[i].offset < -MostOffset)
            return false;
    }
    return true;
}

TqZoneRules *TqZoneParse(const uint8_t *bytes, size_t length) {
    Counts counts;
    if (!read_counts(bytes, length, &counts) || size_of(&counts, 4) > length - HeaderSize)
        return NULL;
    size_t width = 4;
    if (bytes[4] >= '2') { /* the same again, with times of 64 bits */
        size_t first = HeaderSize + size_of(&counts, 4);
        bytes += first;
        length -= first;
        width = 8;
        if (!read_counts(bytes, length, &counts) || size_of(&counts, 8) > length - HeaderSize)
            return NULL;
    }
    bytes += HeaderSize;
    length -= HeaderSize;
    TqZoneRules *rules = calloc(1, sizeof *rules);
    if (!rules)
        return NULL;
    bool good = fill(rules, bytes, &counts, width);
    if (good && width == 8) {
        const char *line = (const char *)bytes + size_of(&counts, 8), *all = (const char *)bytes + length;
        const char *end = line < all && *line == '\n' ? memchr(line + 1, '\n', (size_t)(all - line - 1)) : NULL;
        good = end && (end == line + 1 || parse_rule(rules, (Text){line + 1, end}));
    }
    if (good)
        return rules;
    TqZoneRulesEnd(rules);
    return NULL;
}

void TqZoneRulesEnd(TqZoneRules *rules) {
    if (!rules)
        return;
    free(rules->times);
    free(rules->kinds);
    free(rules);
}

/* ---- By the rule */

static int64_t floor_by(int64_t a, int64_t b) { return a / b - (a % b < 0); }
static bool is_leap(int64_t year) { return year % 4 == 0 && (year % 100 != 0 || year % 400 == 0); }
/* Days from 1970 to 1 January of the year. */
static int64_t year_start(int64_t year) {
    int64_t y = year - 1;
    return 365 * (year - 1970) + (floor_by(y, 4) - 492) - (floor_by(y, 100) - 19) + (floor_by(y, 400) - 4);
}

static int64_t change_day(const Change *rule, int64_t year) {
    int64_t start = year_start(year);
    if (rule->kind == 'D')
        return start + rule->month;
    if (rule->kind == 'J')
        return start + rule->month - 1 + (is_leap(year) && rule->month >= 60);
    static const int before[] = {0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334, 365};
    int length = before[rule->month] - before[rule->month - 1] + (rule->month == 2 && is_leap(year));
    start += before[rule->month - 1] + (rule->month > 2 && is_leap(year));
    int weekday = (int)(((start + 4) % 7 + 7) % 7); /* 1 January 1970 was a Thursday */
    int day = (rule->weekday - weekday + 7) % 7 + 7 * (rule->week - 1);
    while (day >= length)
        day -= 7;
    return start + day;
}

typedef struct { int64_t time; Type to; } Event;

/* The changes of the years around a time, in order. */
static int events(const TqZoneRules *rules, int64_t time, Event list[EventsAround]) {
    int64_t year = 1970 + floor_by(floor_by(time, Day) * 400, 146097);
    int count = 0;
    for (int64_t y = year - 1; y <= year + 2; y++) {
        const Event two[] = {{change_day(&rules->begin, y) * Day + rules->begin.time - rules->standard.offset, rules->daylight},
                             {change_day(&rules->end, y) * Day + rules->end.time - rules->daylight.offset, rules->standard}};
        for (int k = 0; k < 2; k++) {
            int at = count++;
            for (; at > 0 && list[at - 1].time > two[k].time; at--)
                list[at] = list[at - 1];
            list[at] = two[k];
        }
    }
    return count;
}

/* ---- Answers */

/* The transitions at or before a time. */
static size_t passed(const TqZoneRules *rules, int64_t time) {
    size_t low = 0, high = rules->count;
    while (low < high) {
        size_t middle = (low + high) / 2;
        if (rules->times[middle] <= time)
            low = middle + 1;
        else
            high = middle;
    }
    return low;
}

/* The saving in daylight time: over the standard time that was last, or that comes next. */
static int32_t saving(const TqZoneRules *rules, size_t index, int32_t offset) {
    for (size_t i = index; i-- > 0; )
        if (!rules->types[rules->kinds[i]].daylight)
            return offset - rules->types[rules->kinds[i]].offset;
    for (size_t i = index; i < rules->count; i++)
        if (!rules->types[rules->kinds[i]].daylight)
            return offset - rules->types[rules->kinds[i]].offset;
    return 3600;
}

/* A time beyond what a calendar can reach, so that no sum overflows. */
static int64_t within(int64_t time) { return time > INT64_MAX / 1024 ? INT64_MAX / 1024 : time < INT64_MIN / 1024 ? INT64_MIN / 1024 : time; }

TqZoneMoment TqZoneAt(const TqZoneRules *rules, int64_t time) {
    time = within(time);
    size_t index = passed(rules, time);
    if (index == rules->count && rules->has_rule) {
        Type type = rules->standard;
        if (rules->rule_saves) {
            Event list[EventsAround];
            for (int i = 0, count = events(rules, time, list); i < count && list[i].time <= time; i++)
                type = list[i].to;
        }
        return (TqZoneMoment){type.offset, type.daylight ? type.offset - rules->standard.offset : 0, type.daylight};
    }
    Type type = rules->types[index ? rules->kinds[index - 1] : 0];
    return (TqZoneMoment){type.offset, type.daylight ? saving(rules, index, type.offset) : 0, type.daylight};
}

bool TqZoneNext(const TqZoneRules *rules, int64_t after, int64_t *next) {
    after = within(after);
    TqZoneMoment now = TqZoneAt(rules, after);
    for (size_t i = passed(rules, after); i < rules->count; i++) {
        TqZoneMoment then = TqZoneAt(rules, rules->times[i]);
        if (then.offset != now.offset || then.daylight != now.daylight) { /* else only its name changes */
            *next = rules->times[i];
            return true;
        }
    }
    if (!rules->has_rule || !rules->rule_saves)
        return false;
    if (rules->count && after < rules->times[rules->count - 1])
        after = rules->times[rules->count - 1];
    Event list[EventsAround];
    for (int i = 0, count = events(rules, after, list); i < count; i++)
        if (list[i].time > after && (list[i].to.offset != now.offset || list[i].to.daylight != now.daylight)) {
            *next = list[i].time;
            return true;
        }
    return false;
}
