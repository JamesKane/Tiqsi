<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Encodings

Status: built

Converting between units and bytes. Details [text §3](../designs/text.md). Built in M3.

**All of it is written.** The converters of `CFStringEncodingConverter.c` are more general than seven encodings need.
Every rule here is observed on a Mac.

## 1. The converter

```c
typedef struct {
    CFStringEncoding encoding;
    uint8_t most_bytes;      /* for one unit */
    /* Both stop before what does not fit or cannot be converted, and say which. */
    TqConversion (*encode)(const UniChar *units, CFIndex count, uint8_t loss, uint8_t *bytes, CFIndex size);
    TqConversion (*decode)(const uint8_t *bytes, CFIndex size, UniChar *units, CFIndex count);
} TqEncoding;

typedef struct {
    CFIndex read, written;
    enum { TqConverted, TqNoRoom, TqNotConvertible } end;
} TqConversion;
```

- With `bytes` or `units` a null pointer it counts and writes nothing. So sizes come from the same code as the text.
- **It never divides a pair of surrogates or a sequence of bytes.** `read` stops before it.
- A string that is not ours is converted 64 units at a time, by the reader of [string-storage §4](string-storage.md).
  If a block ends between the halves of a pair, the next begins with the first half.
- One table by number holds the seven encodings, with UTF-16 and UTF-32 in three orders each. `NSString`'s numbers and
  CoreFoundation's are mapped by a second table. M7 adds the encodings of the seam behind the same structure.

## 2. The encodings

| Encoding | To units | From units |
|---|---|---|
| UTF-8 | Fails for an overlong form, a surrogate, a value above `U+10FFFF` and an end inside a sequence | **Fails for half a pair, also when loss is allowed** |
| UTF-16 | Half a pair is taken as it is. An odd last byte is ignored, and one byte alone fails | Everything converts |
| UTF-32 | Fails for a surrogate and above `U+10FFFF`. Up to three last bytes are ignored | Fails for half a pair, or gives the loss character |
| ASCII | **A byte above 127 becomes the character of that number** | Above 127 fails |
| Latin 1 | Everything converts | Above 255 fails |
| Windows 1252 | The five bytes without a character fail: `81`, `8D`, `8F`, `90`, `9D` | By table |
| Mac Roman | Everything converts, `F0` to `U+F8FF` | By table |

- **To Latin 1 and Mac Roman, a letter and its mark in two characters are converted as one:** `e` and `U+0301` give
  `E9`. The pair is composed by [unicode-tables §4](unicode-tables.md) first.
- `0` as an `NSStringEncoding` is taken for ASCII. An unknown number gives `nil`.
- `UTF8String` answers `NULL` for a string with half a pair, though `canBeConvertedToEncoding:` says yes to UTF-8 for
  every string.

## 3. Byte-order marks

| Decoding | Without a mark | With one |
|---|---|---|
| `NSData` and bytes by `NSString`, as UTF-8 | | Removed |
| The same, as UTF-16 or UTF-32 with no order named | **Big-endian** | Obeyed and removed |
| The same, with an order named | That order | Kept, as `U+FEFF` |
| `CFStringCreateWithBytes`, `isExternalRepresentation` true | As above | As above |
| The same, false | The machine's order | Kept in UTF-16; removed in UTF-8 |

| Encoding | Mark |
|---|---|
| `dataUsingEncoding:` and an external representation, UTF-16 and UTF-32 with no order named | Written, in the machine's order, for the empty string too |
| With an order named, and UTF-8 | None |
| `CFStringGetBytes` | Only if external representation is asked for, and never in UTF-8 |
| `getCString:`, `getBytes:`, `cStringUsingEncoding:` | None |

## 4. Loss

`dataUsingEncoding:allowLossyConversion:YES` writes for a character that has no byte:

- **In ASCII, by a table of 600 characters:** `é` gives `e`, `Æ` `AE`, `½` `1/2`, `©` `(C)`, `…` `...`, `U+00A0` a
  space and `U+2028` a line feed. `§` and a few others give nothing. `U+0080` to `U+009F` give `00` to `1F`. All else
  gives `?`, once for a pair of surrogates. Dashes, curved quotation marks, `€` and ligatures are not in the table.
- **In every other encoding `?`,** and twice for a pair.
- A mark after a letter is a character of its own: `e` and `U+0301` give `e?` in ASCII.

The table is a fixture first, made by a program that asks the oracle for each character ([harness §6](harness.md)),
and our file is written from it.

`CFStringGetBytes` with a loss byte writes that byte, twice for a pair, and does not use the table. With 0 it stops at
the character.

## 5. Sizes

| Function | Answer for `n` units |
|---|---|
| `CFStringGetMaximumSizeForEncoding`, `maximumLengthOfBytesUsingEncoding:` | `3n` for UTF-8, `2n` for UTF-16, `4n` for UTF-32, `n` for the rest |
| `lengthOfBytesUsingEncoding:` | The exact size, and 0 if it cannot be converted |

`CFStringGetBytes` and `getBytes:` with no room at all count, as they do with no buffer.

`getCString:maxLength:encoding:` counts the closing zero, and answers false when it does not fit. `CFStringGetBytes`
answers the units it has converted.

## 6. The encodings that a system has

| Question | Answer |
|---|---|
| `CFStringGetSystemEncoding`, `defaultCStringEncoding` | **Mac Roman,** as on a Mac in English. `%s` in a format uses it ([format-strings §4](format-strings.md)) |
| `fastestEncoding` | ASCII or UTF-16, by the form |
| `smallestEncoding` | ASCII, Mac Roman if every character is in it, or UTF-16 |
| `fileSystemRepresentation` | UTF-8 of the decomposed form on Mach-O, in which U+2000 to U+2FFF, U+F900 to U+FAFF and U+2F800 to U+2FAFF stay as they are. **An empty string, half a pair and a character 0 have none:** `fileSystemRepresentation` raises, and `getFileSystemRepresentation:maxLength:` answers `NO`. On ELF UTF-8 of the string as it is: a part of the seam of [binary interface §8](../requirements/binary-interface.md) |

`CFStringGetCStringPtr` gives the bytes of an ASCII string for each encoding that extends ASCII, and `NULL` for
UTF-16.

## 7. Tests

In `Tests/strings/`: each row of §2 and §3 with its bytes; each converter with every size of output from none to
enough, for a string with characters of one to four bytes; all 256 bytes of each table and back; the fixture of §4; a
string longer than the reader's block with a pair across its edge.

## 8. Open items

1. **Mac Roman as the system's encoding on FreeBSD** makes `%s` of UTF-8 text unreadable there, as it does on a Mac.
   It is what the oracle says. Another answer would be a difference between the builds that no test could hold.

## 9. Names and NextStep's encoding

`CFStringConvertEncodingToIANACharSetName` and its reverse use one table of names, compared without regard to case; the first name of an
encoding is the one given back. NextStep's Latin encoding (0B01) has a table of its own upper half, because old property lists are in it.
