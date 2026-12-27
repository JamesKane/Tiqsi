<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Unicode's properties

Status: built

The tables of what no locale changes, and the rules that read them. Details [text §5](../designs/text.md). Built in
M3.

**Written, and generated.** The tables are made from the Unicode Character Database, whose licence (Unicode-3.0)
allows it. The tables of swift-corelibs-foundation have no notice and are not used
([provenance §5](../requirements/provenance.md)).

## 1. The version

**Unicode 17.0.** The oracle at hand has it: over all code points, the case mappings of macOS 27 are exactly those of
these files, and its character sets and decompositions are but for the scripts named in §5. macOS 15 is older than
Unicode 17.0.

- A newer version adds characters and changes almost none. **So a test uses characters that Unicode 15.1 has,** and
  holds for both.
- The version is one constant of the tool. A change of it is a commit of its own, with the generated files.

## 2. The files

`tools/unicode/make-tables DIRECTORY` reads the files of the database from a directory and writes
`Sources/unicode/TqUnicodeData.c`, which is in the repository. So no build needs the database or Python. The
tool holds the SHA-256 of each input, and refuses others.

| Input | For |
|---|---|
| `UnicodeData.txt` | Category, combining class, case mappings of one character, decompositions, decimal digits |
| `SpecialCasing.txt`, `CaseFolding.txt` | Mappings to several characters |
| `CompositionExclusions.txt` | Composition |
| `GraphemeBreakProperty.txt`, `DerivedCoreProperties.txt`, `emoji-data.txt` | Clusters |

## 3. The form

- **One record for each combination of properties that occurs,** 385 in this version: category, combining class, the
  differences to upper, lower and title case, the kinds for clusters, a digit's value, and whether a decomposition
  follows. A lookup is two steps, by the block of 128 code points and by the place in it. It takes no lock and starts
  nothing.
- That takes about 100 KiB, and the decompositions about 80 KiB more, all constant data.
- Decompositions are stored in full, so that none is looked up twice. Hangul is computed.
- Composition is a sorted list of pairs, found by a binary search.
- Mappings to several characters are in a short list by code point.

## 4. Mapping and normalising

| Operation | Rule |
|---|---|
| Upper, lower case | The full mappings: `ß` becomes `SS`. `Σ` at the end of a word becomes `ς` |
| Capitalised | Title case for a letter that begins a word, and lower case for the rest. **A word goes on only through cased letters, marks, apostrophes (`'`, `U+2019`) and `U+00AD`:** `o'neil` becomes `O'neil`, `a.b` `A.B`, `3rd` `3Rd` |
| Normal forms | Unicode's four, for canonical and compatibility mappings |
| Folding case | `CaseFolding.txt`, its full foldings, **but no character above `U+FFFF`, none of `U+1C80` to `U+1C88`,** and the Greek letters with a iota below only by their one-character folding |
| Folding width | Wide and narrow forms to their ordinary ones, but the space `U+3000`, `U+FFE3` and the narrow Hangul |
| Ignoring marks | The marks (`M`) of the kind `Extend`, after decomposing: all of `Mn` and `Me`, and few of `Mc`. `ø` has no decomposition, and stays |

The exceptions are a Mac's. Whether they are meant is not known, and programs compare by them.

## 5. Character sets

| Set | Is |
|---|---|
| `controlCharacterSet` | `Cc`, `Cf` |
| `whitespaceCharacterSet` | `Zs`, tab, **`U+200B`** |
| `whitespaceAndNewlineCharacterSet` | Those, `Zl`, `Zp`, `U+000A` to `U+000D`, `U+0085` |
| `newlineCharacterSet` | `U+000A` to `U+000D`, `U+0085`, `U+2028`, `U+2029` |
| `decimalDigitCharacterSet` | `Nd` |
| `letterCharacterSet` | `L`, `M` |
| `alphanumericCharacterSet` | `L`, `M`, `N` |
| `lowercaseLetter`, `uppercaseLetter`, `capitalizedLetter` | `Ll`; `Lu` and `Lt`; `Lt` |
| `nonBaseCharacterSet`, `punctuationCharacterSet`, `symbolCharacterSet` | `M`; `P`; `S` |
| `decomposableCharacterSet` | Those with a canonical decomposition, and Hangul |
| `illegalCharacterSet` | Those that are not assigned |

**These are a Mac's for every code point but some:** it has the letters of Tangut (`U+17000` to `U+18D1E`) and Todhri
(`U+105C0` to `U+105F3`) and most variation selectors above `U+E0100` as illegal, and unassigned code points of the
planes 4 to 13 as legal. Ours follow Unicode there, and no test states either.

A set made of properties is a function of the record. A set of a program's is a bitmap for each plane that it uses.

## 6. Clusters

A composed character sequence is an extended grapheme cluster by Unicode's rules (UAX 29), with five differences, all
of them a Mac's:

1. **A control character is an ordinary one:** a mark after a line feed joins it, and `CR LF` is two clusters.
2. **`U+200C` joins only an emoji before it,** though Unicode counts it with the marks.
3. **A prepended mark such as `U+06DD` stands alone,** but before an emoji.
4. **A virama (combining class 9) joins the letter after it to the letter before it,** of whatever script, but not a
   letter of Hangul. Unicode joins only consonants of some scripts.
5. **Every spacing mark (`Mc`) joins,** also the few that Unicode leaves out, such as `U+102C`.

A model of these rules gives a Mac's answer for all 766 cases of Unicode's test file.

Emoji sequences, flags, Hangul and Indic conjuncts are joined as Unicode says.
`rangeOfComposedCharacterSequenceAtIndex:` and enumeration by sequences use the one function. It looks back to a place
that is certainly a bound, and so a long string costs no more than a short one.

`CFStringGetRangeOfCharacterClusterAtIndex` is in no public header, and one surveyed program imports it. Its
declaration is in swift-corelibs-foundation's `CFPriv.h` (Apache-2.0). It takes a kind of cluster: 2 is the composed
sequence above, 1 leaves out the spacing marks (`Mc`), and 3 and 4 are for the cursor and the delete key.

## 7. Tests

- **Unicode's own test files are the fixtures,** `NormalizationTest.txt` and `GraphemeBreakTest.txt`, in
  `Tests/Fixtures/unicode/` with their notice. They are Unicode's and not made by a program of ours. A case runs over
  all lines but those that a Mac answers otherwise. These lines are listed in a file beside them, which
  `tools/dev fixtures` makes on the oracle: 46 of 20,034 for NFC, 53 for NFKC, 2 each for NFD and NFKD, and 116 of 766
  for clusters.
- Every character of Unicode 15.1 in each set of §5, and its three case mappings, against a fixture of ranges that the
  oracle made.
- Each row of §4 with its exceptions.

On a Mac both files together take 0.14 s.

## 8. Open items

1. **For the 46 lines of NFC,** in scripts that Unicode 16 added and in two older cases, ours follows Unicode and a
   Mac does not. If a program depends on one it is changed.
