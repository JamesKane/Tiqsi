/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/calendars.md §2 to §9 */
#include "../Fixtures/says.h"

#include <stdlib.h>

static NSCalendar *calendar(NSString *identifier, NSString *zone) {
    NSCalendar *made = [NSCalendar calendarWithIdentifier:identifier];
    made.timeZone = [NSTimeZone timeZoneWithName:zone];
    made.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    return made;
}
static NSCalendar *gregorian(NSString *zone) { return calendar(NSCalendarIdentifierGregorian, zone); }

/* "y2024 m2 d29": a letter for each unit, as shown() writes them. */
static const struct {
    char letter;
    NSCalendarUnit unit;
} units[] = {
    {'E', NSCalendarUnitEra}, {'y', NSCalendarUnitYear}, {'m', NSCalendarUnitMonth}, {'d', NSCalendarUnitDay}, {'h', NSCalendarUnitHour},
    {'n', NSCalendarUnitMinute}, {'s', NSCalendarUnitSecond}, {'w', NSCalendarUnitWeekday}, {'o', NSCalendarUnitWeekdayOrdinal},
    {'q', NSCalendarUnitQuarter}, {'W', NSCalendarUnitWeekOfMonth}, {'V', NSCalendarUnitWeekOfYear}, {'Y', NSCalendarUnitYearForWeekOfYear},
};
static NSDateComponents *parts(const char *text) {
    NSDateComponents *made = [[NSDateComponents new] autorelease];
    for (; *text; text++)
        for (size_t i = 0; i < sizeof units / sizeof *units; i++)
            if (*text == units[i].letter)
                [made setValue:strtol(text + 1, NULL, 10) forComponent:units[i].unit];
    return made;
}
static NSString *shown(NSDateComponents *parts) {
    NSMutableString *text = [NSMutableString string];
    for (size_t i = 0; i < sizeof units / sizeof *units; i++) {
        NSInteger value = [parts valueForComponent:units[i].unit];
        if (value != NSDateComponentUndefined)
            [text appendFormat:@"%s%c%ld", text.length ? " " : "", units[i].letter, (long)value];
    }
    return parts.isLeapMonth ? [text stringByAppendingString:@" leap"] : text;
}
#define Clock (NSCalendarUnitEra | NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay | NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond)
#define Days (NSCalendarUnitEra | NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay)
#define Weeks (NSCalendarUnitWeekday | NSCalendarUnitWeekdayOrdinal | NSCalendarUnitWeekOfMonth | NSCalendarUnitWeekOfYear | NSCalendarUnitYearForWeekOfYear)
static NSDate *date(NSCalendar *in, const char *text) { return [in dateFromComponents:parts(text)]; }
static NSString *on(NSCalendar *in, NSCalendarUnit which, NSDate *date) { return date ? shown([in components:which fromDate:date]) : @"nil"; }
static NSString *range(NSRange range) {
    return range.location == NSNotFound ? @"none" : TEXT(@"%lu+%lu", (unsigned long)range.location, (unsigned long)range.length);
}

TEST(to_a_date, "-[NSCalendar dateFromComponents:]") {
    NSCalendar *g = gregorian(@"GMT");
    static const char *const rows[] = {"y2024 m2 d29 h13 n5 s9", "y2023 m2 d29", "y2024", "y2024 m3", "y2024 m14 d1", "y2024 m0 d0", "y1582 m10 d4", "y1582 m10 d15",
        "y1582 m10 d10", "y1 m1 d1", "E0 y1 m1 d1", "E0 y44 m3 d15", "h25", "y2024 m5 d1 h-1", "Y2024 V1 w2", "Y2020 V53 w1", "y2024 m5 w2 o2",
        "y2024 m5 w2 o-1", "y2024 m5 w6 W3", "w3", "y2024 w3"};
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++) {
        tq_note("%s", rows[i]);
        static const char *const rows_say[] = {"E1 y2024 m2 d29 h13 n5 s9", "E1 y2023 m3 d1 h0 n0 s0", "E1 y2024 m1 d1 h0 n0 s0", "E1 y2024 m3 d1 h0 n0 s0", "E1 y2025 m2 d1 h0 n0 s0", "E1 y2023 m11 d30 h0 n0 s0", "E1 y1582 m10 d4 h0 n0 s0", "E1 y1582 m10 d15 h0 n0 s0", "E1 y1582 m10 d20 h0 n0 s0", "E1 y1 m1 d1 h0 n0 s0", "E0 y1 m1 d1 h0 n0 s0", "E0 y44 m3 d15 h0 n0 s0", "E1 y1 m1 d2 h1 n0 s0", "E1 y2024 m4 d30 h23 n0 s0", "E1 y2024 m1 d1 h0 n0 s0", "E1 y2020 m12 d27 h0 n0 s0", "E1 y2024 m5 d13 h0 n0 s0", "E1 y2024 m5 d27 h0 n0 s0", "E1 y2024 m5 d17 h0 n0 s0", "E1 y1 m1 d4 h0 n0 s0", "E1 y2024 m1 d1 h0 n0 s0"};
        SAYS(rows_say[i], on(g, Clock, date(g, rows[i])));
    }
}

TEST(clocks_that_change, "-[NSCalendar dateFromComponents:]") {
    NSCalendar *g = gregorian(@"America/New_York");
    SAYS("731746740.000", date(g, "y2024 m3 d10 h1 n59"));
    SAYS("731748600.000", date(g, "y2024 m3 d10 h2 n30"));
    SAYS("731748600.000", date(g, "y2024 m3 d10 h3 n30"));
    SAYS("752304600.000", date(g, "y2024 m11 d3 h1 n30"));
    SAYS("752310000.000", date(g, "y2024 m11 d3 h2 n0"));
    SAYS("E1 y2024 m3 d10 h3 n30 s0", on(g, Clock, [g dateByAddingUnit:NSCalendarUnitDay value:1 toDate:date(g, "y2024 m3 d9 h2 n30") options:0]));
    SAYS("E1 y2024 m3 d10 h3 n30 s0", on(g, Clock, [g dateByAddingUnit:NSCalendarUnitHour value:24 toDate:date(g, "y2024 m3 d9 h2 n30") options:0]));
    SAYS("E1 y2024 m11 d3 h1 n30 s0", on(g, Clock, [g dateByAddingUnit:NSCalendarUnitHour value:1 toDate:date(g, "y2024 m11 d3 h1 n30") options:0]));
    SAYS("731739600.000", [g startOfDayForDate:date(g, "y2024 m3 d10 h15")]);
    NSCalendar *s = gregorian(@"America/Sao_Paulo");
    SAYS("E1 y2018 m11 d4 h1 n0 s0", on(s, Clock, [s startOfDayForDate:date(s, "y2018 m11 d4 h15")]));
}

TEST(from_a_date, "-[NSCalendar components:fromDate:]") {
    NSCalendar *g = gregorian(@"GMT"), *iso = calendar(NSCalendarIdentifierISO8601, @"GMT");
    static const char *const days[] = {"y2024 m12 d29", "y2024 m12 d30", "y2025 m1 d1", "y2021 m1 d3", "y2020 m12 d31", "y2023 m1 d1", "y2024 m2 d29"};
    for (size_t i = 0; i < 7; i++) {
        tq_note("%s", days[i]);
        static const char *const gregorian_say[] = {"w1 o5 W5 V1 Y2025", "w2 o5 W5 V1 Y2025", "w4 o1 W1 V1 Y2025", "w1 o1 W2 V2 Y2021", "w5 o5 W5 V1 Y2021", "w1 o1 W1 V1 Y2023", "w5 o5 W5 V9 Y2024"};
        SAYS(gregorian_say[i], on(g, Weeks, date(g, days[i])));
        static const char *const iso_say[] = {"w1 o5 W4 V52 Y2024", "w2 o5 W5 V1 Y2025", "w4 o1 W1 V1 Y2025", "w1 o1 W0 V53 Y2020", "w5 o5 W5 V53 Y2020", "w1 o1 W0 V52 Y2022", "w5 o5 W5 V9 Y2024"};
        SAYS(iso_say[i], on(iso, Weeks, date(iso, days[i])));
    }
    SAYS("E1 y2000 m12 d31 h23 n59 s59", on(g, Clock, [NSDate dateWithTimeIntervalSinceReferenceDate:-0.25]));
    SAYS("250000000", TEXT(@"%ld", (long)[g component:NSCalendarUnitNanosecond fromDate:[NSDate dateWithTimeIntervalSinceReferenceDate:0.25]]));
    SAYS("E1 y1970 m1 d1 h5 n30 s0", on(gregorian(@"Asia/Kolkata"), Clock, [NSDate dateWithTimeIntervalSince1970:0]));
    SAYS("E0 y1 m12 d31", on(g, Days, date(g, "E0 y1 m12 d31")));
}

TEST(adding, "-[NSCalendar dateByAddingComponents:toDate:options:]") {
    NSCalendar *g = gregorian(@"GMT");
#define ADD(FROM, WHAT) on(g, Clock, [g dateByAddingComponents:parts(WHAT) toDate:date(g, FROM) options:0])
    SAYS("E1 y2024 m2 d29 h0 n0 s0", ADD("y2024 m1 d31", "m1"));
    SAYS("E1 y2024 m3 d1 h0 n0 s0", ADD("y2024 m1 d31", "m1 d1"));
    SAYS("E1 y2024 m2 d29 h0 n0 s0", ADD("y2024 m3 d31", "m-1"));
    SAYS("E1 y2025 m2 d28 h0 n0 s0", ADD("y2024 m2 d29", "y1"));
    SAYS("E1 y2028 m2 d29 h0 n0 s0", ADD("y2024 m2 d29", "y4"));
    SAYS("E1 y2025 m1 d1 h1 n5 s0", ADD("y2024 m12 d31 h23", "h2 n5"));
    SAYS("E1 y1582 m10 d15 h0 n0 s0", ADD("y1582 m10 d4", "d1"));
    SAYS("E0 y1 m12 d31 h0 n0 s0", ADD("y1 m1 d1", "d-1"));
    SAYS("E1 y2024 m2 d14 h0 n0 s0", ADD("y2024 m1 d31", "V2"));
    SAYS("E1 y2024 m5 d15 h0 n0 s0", ADD("y2024 m5 d15", "q1"));
    SAYS("E1 y2024 m1 d5 h0 n0 s0", on(g, Clock, [g dateByAddingUnit:NSCalendarUnitMonth value:1 toDate:date(g, "y2024 m12 d5") options:NSCalendarWrapComponents]));
    SAYS("E1 y2024 m12 d5 h3 n10 s0", on(g, Clock, [g dateByAddingUnit:NSCalendarUnitMinute value:70 toDate:date(g, "y2024 m12 d5 h3") options:NSCalendarWrapComponents]));
}

TEST(differences, "-[NSCalendar components:fromDate:toDate:options:]") {
    NSCalendar *g = gregorian(@"GMT");
#define SPAN(UNITS, FROM, TO) shown([g components:UNITS fromDate:date(g, FROM) toDate:date(g, TO) options:0])
    SAYS("m-1 d0", SPAN(NSCalendarUnitMonth | NSCalendarUnitDay, "y2024 m3 d31", "y2024 m2 d29"));
    SAYS("m1 d1", SPAN(NSCalendarUnitMonth | NSCalendarUnitDay, "y2024 m1 d31", "y2024 m3 d1"));
    SAYS("y23 m12 d0", SPAN(NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay, "y2000 m2 d29", "y2024 m2 d28"));
    SAYS("d1", SPAN(NSCalendarUnitDay, "y1582 m10 d4", "y1582 m10 d15"));
    SAYS("d-1 h-19", SPAN(NSCalendarUnitDay | NSCalendarUnitHour, "y2024 m1 d1", "y2023 m12 d30 h5"));
    SAYS("d3 V2", SPAN(NSCalendarUnitWeekOfYear | NSCalendarUnitDay, "y2024 m1 d1", "y2024 m1 d18"));
    SAYS("s86400", SPAN(NSCalendarUnitSecond, "y2024 m1 d1", "y2024 m1 d2"));
    NSCalendar *n = gregorian(@"America/New_York");
    SAYS("d1 h0", shown([n components:NSCalendarUnitDay | NSCalendarUnitHour fromDate:date(n, "y2024 m3 d9 h12") toDate:date(n, "y2024 m3 d10 h12") options:0]));
    SAYS("h23", shown([n components:NSCalendarUnitHour fromDate:date(n, "y2024 m3 d9 h12") toDate:date(n, "y2024 m3 d10 h12") options:0]));
}

TEST(ranges, "-[NSCalendar rangeOfUnit:inUnit:forDate:]") {
    NSCalendar *g = gregorian(@"GMT");
    NSDate *day = date(g, "y2024 m2 d29 h13");
#define IN(SMALL, LARGE) range([g rangeOfUnit:NSCalendarUnit##SMALL inUnit:NSCalendarUnit##LARGE forDate:day])
#define NTH(SMALL, LARGE) TEXT(@"%ld", (long)[g ordinalityOfUnit:NSCalendarUnit##SMALL inUnit:NSCalendarUnit##LARGE forDate:day])
    SAYS("1+29", IN(Day, Month));
    SAYS("1+366", IN(Day, Year));
    SAYS("1+12", IN(Month, Year));
    SAYS("0+24", IN(Hour, Day));
    SAYS("1+5", IN(WeekOfMonth, Month));
    SAYS("1+53", IN(WeekOfYear, Year));
    SAYS("none", IN(Month, Day));
    SAYS("1+7", IN(Weekday, WeekOfYear));
    SAYS("29", NTH(Day, Month));
    SAYS("60", NTH(Day, Year));
    SAYS("14", NTH(Hour, Day));
    SAYS("9", NTH(WeekOfYear, Year));
    SAYS("5", NTH(Day, WeekOfYear));
    SAYS("9223372036854775807", NTH(Month, Day));
    SAYS("1+28", range([g minimumRangeOfUnit:NSCalendarUnitDay]));
    SAYS("1+31", range([g maximumRangeOfUnit:NSCalendarUnitDay]));
    SAYS("1+53", range([g maximumRangeOfUnit:NSCalendarUnitWeekOfYear]));
    NSDate *start = nil;
    NSTimeInterval length = 0;
    EXPECT([g rangeOfUnit:NSCalendarUnitMonth startDate:&start interval:&length forDate:day]);
    SAYS("E1 y2024 m2 d1 h0 n0 s0", on(g, Clock, start));
    EXPECT_REAL(length, 29 * 86400.0, 0);
    EXPECT([g rangeOfUnit:NSCalendarUnitWeekOfYear startDate:&start interval:&length forDate:day]);
    SAYS("E1 y2024 m2 d25 h0 n0 s0", on(g, Clock, start));
    EXPECT([g rangeOfWeekendStartDate:&start interval:&length containingDate:date(g, "y2024 m3 d3")]);
    SAYS("E1 y2024 m3 d2 h0 n0 s0", on(g, Clock, start));
    EXPECT(!([g rangeOfWeekendStartDate:&start interval:&length containingDate:day]));
}

TEST(matching, "-[NSCalendar nextDateAfterDate:matchingComponents:options:]") {
    NSCalendar *g = gregorian(@"GMT"), *n = gregorian(@"America/New_York");
#define NEXT(IN, FROM, WHAT, OPTIONS) on(IN, Clock, [IN nextDateAfterDate:date(IN, FROM) matchingComponents:parts(WHAT) options:OPTIONS])
    SAYS("E1 y2024 m1 d11 h12 n0 s0", NEXT(g, "y2024 m1 d10 h12", "h12", NSCalendarMatchNextTime));
    SAYS("E1 y2024 m1 d9 h12 n0 s0", NEXT(g, "y2024 m1 d10 h12", "h12", NSCalendarMatchNextTime | NSCalendarSearchBackwards));
    SAYS("E1 y2024 m1 d10 h12 n30 s0", NEXT(g, "y2024 m1 d10 h12", "h12 n30", NSCalendarMatchNextTime));
    SAYS("E1 y2024 m1 d31 h0 n0 s0", NEXT(g, "y2024 m1 d10", "d31", NSCalendarMatchNextTime));
    SAYS("E1 y2024 m3 d1 h0 n0 s0", NEXT(g, "y2024 m2 d1", "d31", NSCalendarMatchNextTime));
    SAYS("E1 y2024 m3 d31 h0 n0 s0", NEXT(g, "y2024 m2 d1", "d31", NSCalendarMatchStrictly));
    SAYS("E1 y2024 m2 d29 h0 n0 s0", NEXT(g, "y2024 m2 d1", "d31", NSCalendarMatchPreviousTimePreservingSmallerUnits));
    SAYS("E1 y2028 m2 d29 h0 n0 s0", NEXT(g, "y2024 m3 d1", "m2 d29", NSCalendarMatchStrictly));
    SAYS("E1 y2024 m1 d15 h9 n0 s0", NEXT(g, "y2024 m1 d10", "w2 h9", NSCalendarMatchNextTime));
    SAYS("E1 y2024 m1 d19 h0 n0 s0", NEXT(g, "y2024 m1 d10", "w6 o3", NSCalendarMatchNextTime));
    SAYS("E1 y2024 m3 d10 h3 n0 s0", NEXT(n, "y2024 m3 d10", "h2 n30", NSCalendarMatchNextTime));
    SAYS("E1 y2024 m3 d11 h2 n30 s0", NEXT(n, "y2024 m3 d10", "h2 n30", NSCalendarMatchStrictly));
    SAYS("E1 y2024 m3 d10 h3 n30 s0", NEXT(n, "y2024 m3 d10", "h2 n30", NSCalendarMatchNextTimePreservingSmallerUnits));
    SAYS("E1 y2024 m3 d10 h1 n30 s0", NEXT(n, "y2024 m3 d10", "h2 n30", NSCalendarMatchPreviousTimePreservingSmallerUnits));
    SAYS("752304600.000", [n nextDateAfterDate:date(n, "y2024 m11 d3") matchingComponents:parts("h1 n30") options:NSCalendarMatchNextTime]);
    SAYS("752308200.000", [n nextDateAfterDate:date(n, "y2024 m11 d3") matchingComponents:parts("h1 n30") options:NSCalendarMatchNextTime | NSCalendarMatchLast]);
    __block int calls = 0;
    NSMutableArray *found = [NSMutableArray array];
    [g enumerateDatesStartingAfterDate:date(g, "y2024 m1 d1") matchingComponents:parts("d13 w6") options:NSCalendarMatchStrictly
                            usingBlock:^(NSDate *each, BOOL exact, BOOL *stop) {
                                (void)exact;
                                [found addObject:each ? on(g, Days, each) : @"nil"];
                                *stop = ++calls == 3;
                            }];
    SAYS("E1 y2024 m9 d13|E1 y2024 m12 d13|E1 y2025 m6 d13", found);
}

TEST(questions, "-[NSCalendar isDate:equalToDate:toUnitGranularity:]") {
    NSCalendar *g = gregorian(@"GMT");
    NSDate *a = date(g, "y2024 m2 d29 h13"), *b = date(g, "y2024 m2 d1");
    EXPECT([g isDate:a equalToDate:b toUnitGranularity:NSCalendarUnitMonth] && ![g isDate:a equalToDate:b toUnitGranularity:NSCalendarUnitDay]);
    EXPECT_INT([g compareDate:a toDate:b toUnitGranularity:NSCalendarUnitDay], NSOrderedDescending);
    EXPECT(![g isDate:a inSameDayAsDate:b] && [g isDateInWeekend:date(g, "y2024 m3 d2")] && ![g isDateInWeekend:a]);
    EXPECT([g date:a matchesComponents:parts("d29 h13")] && !([g date:a matchesComponents:parts("d28")]));
    EXPECT([g isDateInToday:[NSDate date]] && [g isDateInYesterday:[NSDate dateWithTimeIntervalSinceNow:-86400]]);
    NSInteger era, year, month, day;
    [g getEra:&era year:&year month:&month day:&day fromDate:a];
    EXPECT(era == 1 && year == 2024 && month == 2 && day == 29);
}

TEST(names_of_months, "-[NSCalendar monthSymbols]") {
    NSCalendar *g = gregorian(@"GMT");
    g.locale = [NSLocale localeWithLocaleIdentifier:@"en_US"];
    SAYS("January|February|March|April|May|June|July|August|September|October|November|December", g.monthSymbols);
    SAYS("Sun|Mon|Tue|Wed|Thu|Fri|Sat", g.shortWeekdaySymbols);
    SAYS("S|M|T|W|T|F|S", g.veryShortWeekdaySymbols);
    SAYS("AM PM BC/AD", TEXT(@"%@ %@ %@", g.AMSymbol, g.PMSymbol, [g.eraSymbols componentsJoinedByString:@"/"]));
    g.locale = [NSLocale localeWithLocaleIdentifier:@"fr_FR"];
    SAYS("janvier|février|mars|avril|mai|juin|juillet|août|septembre|octobre|novembre|décembre", g.monthSymbols);
    g.locale = [NSLocale localeWithLocaleIdentifier:@"ru_RU"];
    SAYS("января", [g.monthSymbols objectAtIndex:0]);
    SAYS("январь", [g.standaloneMonthSymbols objectAtIndex:0]);
}

TEST(first_weekday, "-[NSCalendar firstWeekday]") {
    static const char *const places[] = {"en_US", "de_DE", "ar_EG", "en_US_POSIX"};
    for (size_t i = 0; i < 4; i++) {
        NSCalendar *g = gregorian(@"GMT");
        g.locale = [NSLocale localeWithLocaleIdentifier:@(places[i])];
        tq_note("%s", places[i]);
        static const char *const places_say[] = {"1 1", "2 4", "7 1", "1 1"};
        SAYS(places_say[i], TEXT(@"%lu %lu", (unsigned long)g.firstWeekday, (unsigned long)g.minimumDaysInFirstWeek));
    }
}

TEST(other_calendars, "+[NSCalendar calendarWithIdentifier:]") {
    NSDate *day = date(gregorian(@"GMT"), "y2024 m2 d29");
    NSArray *all = @[
        NSCalendarIdentifierBuddhist, NSCalendarIdentifierChinese, NSCalendarIdentifierCoptic, NSCalendarIdentifierEthiopicAmeteMihret,
        NSCalendarIdentifierEthiopicAmeteAlem, NSCalendarIdentifierHebrew, NSCalendarIdentifierIndian, NSCalendarIdentifierIslamicCivil,
        NSCalendarIdentifierIslamicTabular, NSCalendarIdentifierIslamicUmmAlQura, NSCalendarIdentifierJapanese, NSCalendarIdentifierPersian,
        NSCalendarIdentifierRepublicOfChina
    ];
    int i = 0;
    for (NSString *identifier in all) {
        NSCalendar *other = calendar(identifier, @"GMT");
        tq_note("%s", identifier.UTF8String);
        static const char *const calendars_say[] = {"E0 y2567 m2 d29", "E78 y41 m1 d20", "E1 y1740 m6 d21", "E1 y2016 m6 d21", "E0 y7516 m6 d21", "E0 y5784 m6 d20", "E0 y1945 m12 d10", "E0 y1445 m8 d19", "E0 y1445 m8 d20", "E0 y1445 m8 d19", "E236 y6 m2 d29", "E0 y1402 m12 d10", "E1 y113 m2 d29"};
        SAYS(calendars_say[i], on(other, Days, day));
        EXPECT([[other dateFromComponents:[other components:Clock fromDate:day]] isEqual:day]);
        i++;
    }
    NSCalendar *chinese = calendar(NSCalendarIdentifierChinese, @"Asia/Shanghai"), *hebrew = calendar(NSCalendarIdentifierHebrew, @"GMT");
    SAYS("E78 y40 m2 d11 leap", on(chinese, Days, date(gregorian(@"Asia/Shanghai"), "y2023 m4 d1")));
    SAYS("1+13", range([hebrew rangeOfUnit:NSCalendarUnitMonth inUnit:NSCalendarUnitYear forDate:day]));
    SAYS("E234 y64 m1 d7", on(calendar(NSCalendarIdentifierJapanese, @"GMT"), Days, date(gregorian(@"GMT"), "y1989 m1 d7")));
    SAYS("nil", [NSCalendar calendarWithIdentifier:@"nothing"]);
}

TEST(components_alone, "-[NSDateComponents isValidDateInCalendar:]") {
    NSCalendar *g = gregorian(@"GMT");
    EXPECT([parts("y2024 m2 d29") isValidDateInCalendar:g] && ![parts("y2023 m2 d29") isValidDateInCalendar:g]);
    NSDateComponents *a = parts("y2024 m2"), *b = [[a copy] autorelease];
    EXPECT([a isEqual:b] && a.hash == b.hash && a.day == NSDateComponentUndefined && a.date == nil);
    b.calendar = g;
    SAYS("E1 y2024 m2 d1 h0 n0 s0", on(g, Clock, b.date));
    EXPECT(![a isEqual:b]);
    b.day = 40;
    EXPECT(!b.validDate);
}

TEST(plain_c, "CFCalendarComposeAbsoluteTime") {
    CFCalendarRef c = CFCalendarCreateWithIdentifier(NULL, kCFGregorianCalendar);
    CFTimeZoneRef zone = CFTimeZoneCreateWithTimeIntervalFromGMT(NULL, 0);
    CFCalendarSetTimeZone(c, zone);
    CFAbsoluteTime time = 0;
    int y = 0, m = 0, d = 0, h = 0;
    EXPECT(CFCalendarComposeAbsoluteTime(c, &time, "yMdHms", 2024, 2, 29, 1, 2, 3));
    SAYS("730861323.000000", TEXT(@"%f", time));
    EXPECT(CFCalendarDecomposeAbsoluteTime(c, time, "yMdH", &y, &m, &d, &h));
    EXPECT(y == 2024 && m == 2 && d == 29 && h == 1);
    EXPECT(CFCalendarAddComponents(c, &time, 0, "yM", 1, 1));
    SAYS("764816523.000000", TEXT(@"%f", time));
    EXPECT(CFCalendarGetComponentDifference(c, 0, time, 0, "yMd", &y, &m, &d));
    SAYS("24 2 27", TEXT(@"%d %d %d", y, m, d));
    CFRelease(zone);
    CFRelease(c);
}

#pragma clang diagnostic ignored "-Wdeprecated-declarations"
TEST(a_date_from_text, "-[NSDate initWithString:]") {
    static const char *const rows[][2] = {
        {"2001-01-01 00:00:00 +0000", "0.000"}, {"2024-02-29 13:05:09 -0530", "730924509.000"}, {"2024-02-29", "nil"}, {"x", "nil"},
        {"2024-2-9 3:4:5 +0100", "729137045.000"}, {"2024-02-29 13:05:09", "nil"}, {" 2024-02-29 13:05:09 +0000", "nil"},
        {"2024-02-29 13:05:09 +0000 x", "730904709.000"},
    };
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++) {
        tq_note("%s", rows[i][0]);
        SAYS(rows[i][1], [[[NSDate alloc] initWithString:@(rows[i][0])] autorelease]);
    }
}
