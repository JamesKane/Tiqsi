<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Locales, and the seam over ICU

Status: built

`NSLocale`, `CFLocale`, comparing and changing strings by a locale's rules, words and sentences, transforms
([text §5, §6](../designs/text.md)). Of swift-corelibs-foundation one file is adapted, `CFLocaleIdentifier.c`, for its tables of names
(`Sources/apache/`). The rest is written.

## 1. The seam

`Sources/Platform/TqICU.c` includes ICU's headers, and `Sources/CoreFoundation/TqLocaleData.h` is what others see of it. Only one other file
includes them, that of the formatters ([formatters §1](formatters.md)). For both:

- **Texts go in as UTF-16 with a length, and come out as a `CFString` that the caller releases, or `NULL`** if ICU has no answer. Identifiers
  are C strings of ASCII.
- Opened things (a collator, a breaker, a calendar, a transform) are pointers to types without a definition. Each has an open, a close, and
  is used by one thread at a time; who keeps one, keeps a lock with it.
- An error of ICU never passes the seam. It becomes `NULL` or the answer for the root locale.
- **ICU's names carry its version** (`ucol_open_76`) in a system's package, and not in `libicucore`. Its headers do either, so
  the build decides and the source does not say. `TQ_ICU_CORE` is the setting for `libicucore`.

A library that is opened late would let a program without locales start faster. It is linked instead: `libicui18n` maps its data and reads
none of it until it is asked.

## 2. Identifiers

- `NSLocale` canonicalizes what it is given: old names (`English`), replaced codes (`iw`, `no`), case, and a script that the region implies
  (`zh_Hant_TW` is `zh_TW`). **A hyphen stays a hyphen:** `fr-CA` and `fr_CA` are two identifiers, and so two unequal locales.
- `canonicalLanguageIdentifierFromString:` gives hyphens, and no region that the language implies (`zh_TW` is `zh-Hant`).
- Keywords follow `@`, in the order of the alphabet. A Unicode extension (`-u-co-phonebk`) is read into the same components.
- An identifier longer than 156 characters is kept as it is.

## 3. The locale

One object for each identifier, kept in a table for as long as the process runs, since programs ask for few. It never changes, and holds what was asked
once: the numbers' symbols, the collator, the sets.

| Question | Answer |
|---|---|
| `currentLocale` | The preference `AppleLocale`; else the first of `LC_ALL`, `LC_CTYPE`, `LANG` that is set and is not `C`; else the first preferred language with its likely region |
| `autoupdatingCurrentLocale` | An object that asks `currentLocale` each time, and is equal to it |
| `systemLocale` | The empty identifier: root's data, but measures as in the United States |
| `NSLocaleCalendar` | A calendar of the kind that `@calendar=` names, or that the region prefers |
| `NSLocaleCollationIdentifier` | `standard` if none is named |
| `NSLocaleCountryCode` and other parts that the identifier has not | `nil`; nothing is assumed in an answer |

`displayNameForKey:value:` is `nil` if ICU would give back the code itself.

## 4. Comparing by a locale

**A collator alone is not the Mac's order.** `compare:options:range:locale:` first compares without a locale, by
[string-storage §5](string-storage.md). If that finds no difference, the strings are equal, whatever the collator says. Otherwise the whole
strings go to the collator, in steps:

1. Primary differences, with digits by value if asked. Punctuation counts.
2. If none: secondary ones unless marks are ignored, and a level for case unless case is.
3. If none: the strings are equal, unless an order is forced. Then the third level decides, and then the code points.

So `ア` equals `あ` in every locale, and `a` comes before `A`. An option of `NSLiteralSearch` forces the last step as well.

| Method | Options |
|---|---|
| `localizedCompare:` | None |
| `localizedCaseInsensitiveCompare:` | Case ignored |
| `localizedStandardCompare:` | Digits by value, forced order |

A collator belongs to its locale, with a lock. A thread that finds it taken opens one of its own for the call.

Searching knows no locale but for case in Turkish: `rangeOfString:options:range:locale:` without case tells `i` from `ı` there.

## 5. Changing by a locale

Upper case, lower case and capitals depend on a locale in Turkish, Azeri, Lithuanian, Greek (accents go in upper case) and Dutch (`IJs`). For these the seam does it, for all others the tables
of [unicode-tables §4](unicode-tables.md), which cost no call.

## 6. Numbers in a format

With a locale, `%d`, `%u`, `%f`, `%e`, `%g` and `%@` of a number are the C library's text, rewritten
([format-strings §5](format-strings.md)):

- its digits, decimal separator, minus and plus signs, and the sign of infinity are the locale's, and `e` is its exponent (`E`);
- the integer part gets separators in groups of three, or of three and then two, if it has as many digits as the locale asks for: `1234` stays so in Spanish;
- width counts the characters after that. **A width filled with zeros is filled before the grouping** (`000.001.234`), and a width with a
  precision is filled with spaces;
- `%x`, `%o`, `%p`, `%c` and `%s` do not change.

`stringWithFormat:` has no locale. `localizedStringWithFormat:` has the current one. A dictionary as the locale is accepted and changes nothing.

## 7. Words and sentences

`NSStringEnumerationByWords` gives the pieces that ICU says are words, with the text up to the next as the enclosing range;
`BySentences` each sentence with its spaces. `CFStringTokenizer` stands on the same breaker, with its own units and types. The language of a text
(`CFStringTokenizerCopyBestStringLanguage`) is guessed from its script alone: `zh-Hans` for ideographs alone, and `NULL` for a script that many
languages use, such as Latin.

## 8. Transforms

`CFStringTransform` and `stringByApplyingTransform:reverse:` pass the name to ICU; the constants stand for ICU's names in a table. An unknown name is `false` or `nil`.

- Stripping diacritics keeps the voicing marks of kana, and stripping combining marks takes them too. The reverse of either changes nothing.
- `ToXMLHex` and `ToUnicodeName` leave printable ASCII as it is. Their reverse reads every form.

Hyphenation has no data here: no locale has it available, and there is never a place.

## 9. Tests

`Tests/locales`: identifiers in a table; parts, symbols and names that do not change with the data; comparing in steps, with every option, in
English, Swedish, German phone books and Spanish; changing case; numbers in formats; words and sentences; transforms.

**No test holds a text that the version of the data decides.** The Mac's data differs from ICU's own in places, such as the Swiss separator.

## 10. Open items

1. The person's own separators and measures (`AppleICUNumberSymbols`, `AppleMetricUnits`) are not read.
2. These answers differ from the Mac's, because Apple's data does: the separators of Swiss locales, the quotation marks of Arabic and Hebrew, some
   currencies' symbols, the form of some names of locales, the number of regions, and words of ideographs (`你好` is one word here).
3. **In Chinese, a letter with a tone mark comes before the plain one here, and after it on a Mac** (`é`, `e`). The orders of pinyin that both
   have are of different releases of the data.
4. With an order forced and case ignored, Swedish and German phone books place a few letters otherwise than a Mac, whose answers there contradict each other.

## 11. Regular expressions

`NSRegularExpression`, `NSRegularExpressionSearch` in `NSString`, and the operators `MATCHES` and `LIKE` of [predicates](predicates.md) share
`TqPattern.c`, which stands on ICU's.

- A pattern is compiled once and never changes. Each use works on a clone, so that threads need no lock.
- The last eight patterns that were given as strings are kept.
- Ranges are in UTF-16, which is ICU's own unit, so none is converted.
- A template is read by us: `$` and digits are a group, as many digits as there are groups for, and a backslash takes the next character as it is.
- A faulty pattern is error 2048 of `NSCocoaErrorDomain`, with the pattern under `NSInvalidValue`.
- **`NSDataDetector` is absent:** what it finds is Apple's data.

Tests: `Tests/patterns/`.
