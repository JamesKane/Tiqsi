<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Strings, Unicode and locales

Status: partly built

How text is held, where the knowledge of Unicode comes from, and how locale-dependent services are kept behind one
seam. Serves tier 1's strings, locales and calendars, and tier 3's formatters
([surface §4](../requirements/surface.md)).

## 1. What a string is

A string is a sequence of UTF-16 units, because its interface is: `length`, `characterAtIndex:`, `NSRange`. How it
is held is private.

## 2. Storage

1. **Two forms: ASCII in bytes, everything else in UTF-16 units.** Bytes above 127 are never held as bytes. So the
   byte form is valid in UTF-8 and in every other encoding that extends ASCII, and `CFStringGetCStringPtr` and
   `UTF8String` can give it out without converting.
2. A mutable string moves from the first form to the second when it must, and never back.
3. Characters lie inside the object, or outside it with a deallocator, for the "no copy" constructors.
4. The compiler's constant strings are concrete classes beside these ([libraries §5](libraries.md)).
5. **Inner loops take a buffer of units,** filled from any string by `getCharacters:range:`. So an algorithm is
   written once and serves a program's subclass too.

## 3. Encodings

A converter is a pair of functions and a table, found by the encoding's number. UTF-8, UTF-16, UTF-32, ASCII, Latin 1,
Windows 1252 and Mac Roman are ours. The other encodings go through the seam of §5. What cannot be converted fails
or is replaced as the caller asked.

## 4. Formats

`stringWithFormat:`, `NSLog`, `CFStringCreateWithFormat`, `NSPredicate`'s formats and exception reasons use **one
format engine**. It reads the format as units, takes positional arguments, `%@`, and the C conversions, and knows
no locale unless given one.

## 5. Unicode's data

Two layers, divided by one question: does the answer depend on a locale?

| Layer | Holds | Source |
|---|---|---|
| **Properties** | Character sets, case mapping, normalisation, grapheme clusters, comparison without a locale | Tables of ours, made from the Unicode Character Database by a tool in the repository |
| **Locales** | Collation, locale names and conventions, calendars, number and date formats, regular expressions, transforms, the rarer encodings | ICU, linked dynamically |

- **Why not ICU for all:** M3 to M6 then need nothing but a C library, comparing two strings costs no call into
  another library, and a file name's normalisation cannot change with an ICU update.
- **Why not our own for all:** locale data is large, changes every half year, and is maintained elsewhere.
- **ICU is used in `Sources/Platform/` alone,** behind an interface of ours. Its types appear in no other file. In
  the personality it is the `libicucore` there, whose functions have no version in their names; the seam hides that
  too.
- **On a Mac the `macho` tests use an ICU that we built,** for both instruction sets. Apple's is not a public
  interface.
- Conventional answers that need no data (the root locale, UTC, the Gregorian calendar's arithmetic) are ours, so
  that dates and property lists work without ICU.

## 6. Locale services

`NSLocale`, `NSTimeZone`, `NSCalendar` and the formatters are thin: they hold the settings, and the seam does the
work.

- Time zones are read from the system's zone files, and only their display names from ICU.
- **A test of locale-dependent text states what does not depend on the data's version,** or names the version.
  Apple's data and ours are not the same release of Unicode's.

## 7. Low-level designs

| LLD | Milestone | Why it needs one |
|---|---|---|
| `string-storage` | M3 | The concrete classes, their word of flags, growth, ropes or none, the hash (which must agree across forms and with constant strings) |
| `encodings` | M3 | Loss, partial input and byte-order marks, as the oracle does them |
| `unicode-tables` | M3 | The tables' form and size, the tool, Unicode's version |
| `format-strings` | M3 | Arguments by position, in both calling conventions; the exact text of floating-point numbers |
| `locale-seam` | M7 | The interface over ICU, which formatters, regular expressions and collation then share |
| `calendars` | M7 | Matching and enumerating dates across a zone's changes |
| `formatters` | M11 | Which settings map to ICU's and which are ours, parsing, leniency |

`NSCharacterSet`, `NSData`, `NSUUID` and `NSScanner` need none.

## 8. Open items

1. The CoreFoundation of swift-corelibs-foundation has files for most of this under Apache-2.0, though not its tables of
   Unicode's data ([provenance §5](../requirements/provenance.md)). Each LLD says which are adapted.

## 9. The scanner

`NSScanner` reads a string from a place that moves only when something was read. A number ends where no more of it can follow, one out of range is the
nearest there is, and the digits of every script count. The decimal separator is the locale's, and grouping is not read. `scanDecimal:` is absent, since
`NSDecimal` is.
