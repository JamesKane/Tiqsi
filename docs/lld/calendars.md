<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Time zones and calendars

Status: built

`NSTimeZone`, `CFTimeZone`, `NSCalendar`, `CFCalendar` and `NSDateComponents` ([text §6](../designs/text.md)). Written, not adapted.

## 1. Time zones

- A zone is a file of the system's zone database, read once and kept by name. Its form is TZif (RFC 9636), versions 1 to 4, parsed as bytes and checked
  against its length. **After the last transition of the file its last line decides,** a rule in POSIX's form (`EST5EDT,M3.2.0,M11.1.0`): new files have
  no other word on the future.
- **A name is checked before it becomes a path:** letters, digits, `/ _ + -`, no empty part and no dot. The case must be the file's, also on a file system that ignores it.
- Before the first transition the first type holds, which is the local mean time.
- `GMT+hh:mm`, `GMT-h`, `UTC+h` and a number of seconds are zones without a file, at most 18 hours. The name is rounded to the minute and the offset is not.
- ICU's names of three letters (`PST`) name a zone, which keeps that name. `timeZoneWithAbbreviation:` has another table, and gives the zone
  of the place. They differ: `BST` is Dhaka's by name and London's by abbreviation.
- **The data given with a name are not used**, as on a Mac: the name decides.
- Names in a language come from the seam. An abbreviation is ICU's for the current locale, so a zone without one there is `GMT+2`.

| Question | Answer |
|---|---|
| `systemTimeZone` | `TZ` if it names a zone; else the target of `/etc/localtime`; else the name in `/var/db/zoneinfo` or `/etc/timezone`; else GMT. Kept until `resetSystemTimeZone` |
| `defaultTimeZone` | What was set, or the system's |
| `localTimeZone` | An object that asks for the system's each time. **It does not follow `setDefaultTimeZone:`** |

## 2. Two layers of a calendar

Every calendar differs only in how days form months and years. So there is a small interface for that, and everything else is
written once above it:

| | Gregorian, ISO 8601, Buddhist, Japanese, Republic of China | All others |
|---|---|---|
| A day number to era, year, month, leap month, day, day of the year | Arithmetic of ours, Julian before 15 October 1582 | The seam's calendar, in GMT |
| Year, month and day to a day number | The same | The same |
| Moving by months | The same | The same |

The day number is the count of days from 1 January 2001. The years of each calendar are also numbered in one line without eras; that
number is what weeks and additions use. **Eras of Japan are a table of five; before Meiji the seam answers.**

Above it: a local time is a day number and the seconds since midnight. Weeks, quarters, ordinals, ranges, additions, differences and matches
know nothing of the kind of calendar.

An ICU calendar is not safe for threads, so each of ours has its own with a lock.

## 3. From local time to a point in time

| Local time | Result |
|---|---|
| Does not exist (clocks go forward) | Later by the gap: 2:30 becomes 3:30 |
| Exists twice (clocks go back) | The first |

## 4. Components to a date

What is not set is the least: 1 January of year 1, midnight. Values out of range carry over (`month=13`, `day=0`). Which components decide the day,
the first row that fits:

| Set | Day |
|---|---|
| `day` | Year, month, day; the rest is ignored |
| `yearForWeekOfYear`, or `weekOfYear` with `weekday` | That week, and that weekday or the first of the week |
| `month` with `weekOfMonth` and `weekday` | That week of the month |
| `month` with `weekday` and `weekdayOrdinal` | That weekday of the month; `-1` is the last |
| `dayOfYear` | That day of the year |
| Else | The first of the month |

`weekday` with no year and no month is the first such day from 1 January of year 1. With a year alone, or a week without a weekday, it is ignored. So is a quarter. An era that the calendar has not is the present one.

## 5. A date to components, and weeks

Week 1 is the first with `minimumDaysInFirstWeek` days in the year, from `firstWeekday`; both come from the locale unless they are set. Days before week 1 are in week 0 of a month, and in the last week of the
year before for `weekOfYear`. The days that October 1582 lacks are not counted in the day of the year, but are in the week of the month.

`quarter` is 0 in calendars that have no Gregorian months, and in the Buddhist, Japanese and Republican too, as on a Mac.

## 6. Adding and subtracting

Components are added from the largest to the smallest. Years and months keep the day, or take the last of a shorter month. Units of days and larger
keep the local time; hours and smaller are exact seconds. A quarter and an era add nothing. With `NSCalendarWrapComponents` a unit turns within the next
larger one, which does not change.

A difference takes, from the largest unit, as many as fit without passing the end, by adding. So the same rules hold: from 31 March to 29 February is one month.

## 7. Ranges and ordinals

`rangeOfUnit:inUnit:forDate:` and `ordinalityOfUnit:inUnit:forDate:` follow the oracle's table for every pair, and answer `NSNotFound` where it does. Some of the
oracle's values are upper bounds that no year reaches (day in a year of weeks: 397). They are formulas of the length of the year, taken over as they are.

`rangeOfUnit:startDate:interval:forDate:` gives the start and the length in seconds, so a day of a change of clocks has 82800 or 90000.

## 8. Matching

`enumerateDatesStartingAfterDate:` and `nextDateAfterDate:` look in periods. **The period is one unit larger than the largest component that is set:** a day is looked for
month by month, an hour day by day, a weekday week by week. In each period one candidate is made:

- components that are not set are 0 or 1 if they are smaller than the smallest that is set, and the period's own if larger;
- a component that contradicts the others (Friday the 13th) makes the period have none;
- an ordinal or a week that the month lacks makes the period have none. **Only a day, a day of the year or a time that is missing has a substitute**;
- a month with a weekday means the first such weekday of that month, once a year;
- **a candidate that does not exist** (31 April, 2:30 in a gap) gives by option:

| Option | Result |
|---|---|
| `NSCalendarMatchStrictly` | None, go on |
| `NSCalendarMatchNextTime` | The next moment that exists: 1 May 0:00, 3:00 |
| `NSCalendarMatchNextTimePreservingSmallerUnits` | The same day, with the smaller units as asked or as in the start: 3:30 |
| `NSCalendarMatchPreviousTimePreservingSmallerUnits` | The unit before, with the smaller units |

- a time that exists twice is the first, or with `NSCalendarMatchLast` the second.

A candidate that is not beyond the start is passed over. A search ends after 6000 periods.
The block is told whether the match was exact.

With none of the first four options a search does as with `NSCalendarMatchNextTime`. Of several the first in the table's order holds.

## 9. The classes

`NSCalendar` is `CFCalendar`. It can be changed, so `copy` makes another. Its zone is the default one when it is made. `currentCalendar` is a new object each time;
`autoupdatingCurrentCalendar` asks again. A calendar made by identifier has the empty locale, so weeks begin on Sunday.

`NSDateComponents` is an ordinary object of 64-bit fields, with `NSDateComponentUndefined` for what is not set.

`NSCalendarDayChangedNotification` and `NSSystemTimeZoneDidChangeNotification`: the second is posted by `resetSystemTimeZone` when the zone changed. The first is not posted, since
nothing watches the day.

`-[NSDate initWithString:]` reads the form of `description`. It is here because values out of range carry over, as in §4.

## 10. Tests

`Tests/dates`: zones by name, offset and abbreviation, transitions in the file and after it; every row of §4; adding and subtracting over ends of months and changes of clocks;
1582; weeks at both ends of a year in both rules; every pair of §7 at one date; each option of §8; other calendars at dates that are published. Kit tests give the TZif parser damaged files.

## 11. Open items

1. A FreeBSD whose `/etc/localtime` is a copy, and that has no `/var/db/zoneinfo`, counts as GMT.
2. The Chinese calendar of ICU 76 has some new moons near midnight on the day after a Mac's: the new year of 2027 is one.
3. Not taken over from the oracle: the month's ordinal in an era is one less on 1 January, a week-year before year 1 has other bounds, the Chinese quarter leaves
   out a leap month, and a search for a year that is past gives an unrelated date where ours gives `nil`.
4. `era` as a range of time has the oracle's odd bounds (from 3 January of year 1, 2^42 seconds).
