<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Formatters, units and transforms

Status: built

`NSFormatter`, `NSNumberFormatter`, `NSDateFormatter` with `CFDateFormatter`, `NSISO8601DateFormatter`, `NSByteCountFormatter`, `NSUnit` and what
is below it, `NSMeasurement`, `NSMeasurementFormatter`, `NSAffineTransform`. All is written. What they put into archives is in
[keyed-archives §6](keyed-archives.md).

## 1. The seam

`Sources/Platform/TqICUFormats.c` is the second file that includes a header of ICU, and `Sources/CoreFoundation/TqFormatData.h` is what others see of
it, by the rules of [locale-seam §1](locale-seam.md). A number format, a date format: each is opened for a locale and a style, asked, changed
and closed. Styles are numbered as `NSNumberFormatterStyle` and `NSDateFormatterStyle` number them.

**The names, patterns and symbols are those of the ICU that is linked**, so two systems may differ in a space or in an abbreviation. English is the one
exception: a date of medium length and a time are joined as long ones are (`May 28, 2020 at 4:01 AM`), and so are the fields of a template,
because a Mac does it.

## 2. What was set, and the format under it

`NSNumberFormatter` and `CFDateFormatter` hold **a record of what was set and a format of ICU that is made from it when it is needed**. A setter
changes the record and drops the format. Making it is: open for the locale and the style, then put in what was set, in the order in which it was.

- So a setting outlives a later change of the style or the locale, and of two settings that contradict each other the later one holds.
- A getter answers from the record, and else from the format.
- One lock for each formatter, held for a call. A formatter may be used by several threads.
- A copy has a record of its own. Two formatters are equal only if they are one.

## 3. `NSNumberFormatter`

| Question | Answer |
|---|---|
| Integers | Exact, up to 64 bits, signed or not. Others are doubles |
| Infinity | `positiveInfinitySymbol` or `negativeInfinitySymbol`, as they are |
| Zero, `nil` | `zeroSymbol`, `nilSymbol`, if they were set; `stringFromNumber:nil` is `nil` |
| `format` | Three parts: positive, the text of zero, negative. `setFormat:` takes one, two (positive; negative) or three |
| `multiplier` | Any number. ICU's own is a whole one, so another is multiplied before |
| Style 5, 6 and 9 | Rules, not a pattern: what was not set is `nil` or 0 |
| `generatesDecimalNumbers` | Kept, without effect: there is no `NSDecimalNumber` |
| Behaviour 10.0 | Kept, and treated as 10.4 |

**Reading:** the symbols first, then ICU, strictly unless `lenient`. The whole text must be read, but for spaces around it. A number without a fraction
is a `long long`, also after a percentage or a multiplier, but for a zero there. `minimum`, `maximum` and `allowsFloats` refuse here and
only here. `getObjectValue:forString:range:error:` reads from the start of the range and says how far it came. An empty text is `nil`, without an
error. The error is `NSFormattingError` (2048) with the text under `NSInvalidValue`. What ICU reads as infinity or no number is refused: only the symbols say so.

## 4. `CFDateFormatter` and `NSDateFormatter`

`NSDateFormatter` holds a `CFDateFormatter` and has no state else. That is a type of its own with these properties: every `kCFDateFormatter…` key.

- **The pattern** is that of the styles until one is set, and again after a style is set. Styles of 0 both give an empty text.
- **The calendar** gives the kind (`@calendar=`), the first weekday and the days of the first week. The locale's is used until one is set.
- **Reading:** the whole text must be read. What it does not say is taken from `defaultDate`, or from 1 January 2000, 00:00 in the zone. Two digits
  of a year are in the hundred years from `twoDigitStartDate` on, by default 1950. Not lenient means that 30 February is refused; a slash for a
  hyphen, one digit for two and a long name for a short one are read. ICU reads other digits and names; other marks than the pattern's are put right
  before a second try.
- **Relative dates** use the locale's word for a day if it has one, in styles only, never in a pattern.
- `dateFormatFromTemplate:options:locale:` is ICU's generator.
- Times are cut to milliseconds.

## 5. `NSISO8601DateFormatter`

By hand, without ICU: the format does not depend on a locale. The days are counted in Gregory's calendar for all time.

- Order: year, month, week (`W22`), day, then `T` or a space, the time, the fraction in three digits, the zone.
- The day is that of the week with a week, of the month with a month, else of the year in three digits. The year is that of the week if there is a
  week.
- The zone is `Z` for GMT, else `+0530`, or `+05:30` with `NSISO8601DateFormatWithColonSeparatorInTimeZone`.
- `NSISO8601DateFormatWithInternetDateTime` leaves out a week that is asked for besides.
- One option alone is no format: the text is empty and nothing is read. Bits that have no name raise `NSInternalInconsistencyException`.
- Reading wants the same parts. A number may have fewer digits if a separator follows. What is behind the last part is not looked at. 30 February is
  1 March.

## 6. `NSByteCountFormatter`

- Steps of 1000 for `File` and `Decimal`, of 1024 for `Memory` and `Binary`; the names are `KB`, `MB` and so on in both. On a Mac they are in English in
  a program without other languages, and here always. The number is in the current locale.
- The size is rounded half up. Decimals: none for bytes and KB, one for MB, two from GB on; without `adaptive`, three digits that count. Zeros at the end are left out
  unless `zeroPadsFractionDigits`.
- The unit is the first in which the rounded number is below a step: 999,499 is `999 KB`, 999,500 is `1 MB`. With `allowedUnits` it is the largest
  allowed one that is not larger, else the smallest allowed.

## 7. Units

One table, `Sources/Foundation/TqUnits.h`: class, selector, symbol, factor, constant, the number that archives have, CLDR's name. The factors are
those that Apple documents, rounded as there (an arc minute is 0.016667 degrees). Each class method looks its row up, and one object for each row
is made when it is first asked for and kept.

- Units are equal if class, symbol and converter are. Converting between classes raises.
- A sum of two measurements with the same unit keeps it, else is in the base unit.
- `NSUnitConverter` alone changes nothing. Fuel efficiency has a converter that divides, `NSUnitConverterReciprocal`, which is private; its name is in
  archives, so it is Apple's.

`NSMeasurementFormatter`: the options choose the unit, ICU writes it with its number, and then the number is replaced by what `numberFormatter`
makes of it.

| Options | Unit |
|---|---|
| `ProvidedUnit` | The one given; with `NaturalScale` too, one of the scale of its own system: feet become miles, metres kilometres |
| None | That of the region: miles or kilometres, pounds or kilograms, gallons or litres and so on; a unit that CLDR does not name becomes the base unit |
| `NaturalScale` | From a list of steps for the kind and the region, or for units of the empire and others where a region does not matter (areas). Below its first step, and for amounts below zero, the smallest. A thousandth of a unit is still in the smaller one, 1000 of it in the larger |
| `TemperatureWithoutUnit` | `20°`, or `20 degrees` in the long style; not converted |

A unit that has no name in CLDR is written as its symbol after a space. Where Apple gives `nil` for it (electric charge), so does ours not: the symbol is
written.

## 8. `NSAffineTransform`

Six doubles, points as rows. The methods that translate, scale and rotate act before what is there. `invert` raises `NSGenericException` if there is
no inverse. It draws nothing: `set` and `concat` are AppKit's.

In an archive it is `NSTransformStruct`, bytes of 32-bit numbers with the greatest first: absent for the transform that changes nothing; a byte 1 and the move;
a byte 2 and the two scales; the scales and the move, 16 bytes; or all six, 24 bytes. The shortest that holds it is written, and another length is an error.

## 9. What is not built

`CFNumberFormatter`, `NSDecimalNumber`, `NSDateComponentsFormatter`, `NSDateIntervalFormatter`, `NSLengthFormatter`, `NSMassFormatter`, `NSEnergyFormatter`,
`NSPersonNameComponentsFormatter`, `NSListFormatter`, `NSRelativeDateTimeFormatter`: no surveyed program names them.

## 10. Differences

1. A getter of digits gives what holds, where Apple's may give what was set and does not hold.
2. A text of spaces after a number does not make a double of a whole number.
3. Money in words (style 9) and spelled numbers are read as far as ICU reads them.
4. Apple's spelling of units comes from its own edition of CLDR.
5. The `numberFormatter` of a measurement formatter holds what is set in it at any time. A Mac may not look again after the first text.
6. A date in which a mark is doubled or another than the pattern's is read in a few cases that a Mac refuses.

## 11. Tests

`Tests/formatters/formatters.m`, in the locales `en_US`, `en_GB`, `de_DE`, `ja_JP` and `ar_EG`, each with a locale and a
zone that are set. Texts in which editions of CLDR differ are not in them.
