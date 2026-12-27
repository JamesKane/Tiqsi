<!-- SPDX-License-Identifier: BSD-2-Clause -->

# How a string is stored

Status: built

The concrete string classes that are made while running, and what every string function does with any string. Details
[text §1, §2](../designs/text.md). Built in M3, with `NSString`, `NSMutableString` and `CFString`.

**All of it is written.** `CFString.c` of either CoreFoundation keeps its form in a word of the instance and its
characters in Latin 1 or in units, which [text §2](../designs/text.md) does not.

## 1. The classes

| Class | Holds | Made by |
|---|---|---|
| `TqString` | ASCII bytes or units **inside the object** | Every constructor that copies |
| `TqOuterString` | A pointer to ASCII bytes or units, and what frees them | The "no copy" constructors; a substring never |
| `TqMutableString` | A pointer, a length and a capacity | `NSMutableString`, `CFStringCreateMutable` |

They stand beside the compiler's classes ([constants §1](constants.md)) and take the place of `TqMadeString`. All have
the superclass `TqConcreteString`, but `TqMutableString`, whose superclass must be `NSMutableString`: it has the same
methods by the same functions.

- **`TqStringGetCharacters` knows every one of them** and is the only function that reads their structures.
- The bytes of a `TqString` end with a zero that is not counted. So `UTF8String` and `CFStringGetCStringPtr` give them
  out.
- The structures begin with `TqInstance` ([instances §1](instances.md)). `TqString` keeps its hash in the upper half
  of `info`, by the rule of [constants §6](constants.md) item 4.
- **There are no ropes,** and a substring is a copy. A substring that kept its parent alive would keep a large text
  for a word.
- `alloc` gives a placeholder, as `NSNumber`'s does ([instances §6](instances.md)): one for `NSString`, one for
  `NSMutableString`. The empty string is one object.

## 2. Which form

A constructor looks through what it is given once. If every character is below 128 it stores bytes, and else units.
**Latin 1 is stored in units.** On a Mac too, `CFStringGetCStringPtr` of a Latin 1 string answers `NULL`, and
`CFStringGetCharactersPtr` of it does not.

A "no copy" constructor keeps the caller's memory only if it is already in one of the two forms: ASCII bytes, or units
in the machine's order and at an even address. In every other case it converts, and calls the deallocator at once.

## 3. A mutable string

- It holds bytes until a character above 127 enters, and units from then on.
- Its capacity grows by half, and at least to what is asked for, from 16 characters. It does not shrink before
  `setString:` to the empty string.
- Every change is one operation, **replace a range by units or bytes**: append, insert, delete and `setString:` are
  cases of it. A replacement that is the string itself, or lies in its memory, is copied first.
- `copy` gives a `TqString`. `mutableCopy` of any string gives a `TqMutableString`.
- `CFStringAppend` and the others on a program's own subclass send `replaceCharactersInRange:withString:`.

## 4. A string that is not ours

Each function that reads begins with a reader over any string:

```c
typedef struct {
    TqCharacters direct;      /* one of ours: no copy */
    CFTypeRef string;
    CFIndex length, start;    /* what the buffer holds */
    UniChar buffer[64];
} TqReader;
UniChar TqRead(TqReader *reader, CFIndex index);
```

`TqRead` is inline, and calls out only when the index leaves the buffer: then it sends `getCharacters:range:`. **So
each algorithm is written once,** and a program's subclass with the two primitive methods passes the same tests. Two
readers may stand on one string.

A message may raise. The reader holds no memory and no lock, so nothing is to be given back
([exceptions §5](exceptions.md)).

## 5. Equality and hash

- `isEqual:`, `isEqualToString:` and `CFEqual` compare units, and nothing else: `é` in one character is not equal to
  `é` in two. `compare:` calls the same two equal (§6).
- One hash function over units serves all classes: the length, and the first, middle and last 32 units. It is ours,
  and its values are not a Mac's. It has 32 bits, as the field of `NSConstantString` has, and 0 is given out as 1.

## 6. Comparing and searching

The rule differs by function on a Mac, and ours follow it:

| Function | Without options |
|---|---|
| `compare:`, `rangeOfString:`, `containsString:`, `componentsSeparatedByString:`, `stringByReplacing…` | **Equivalent sequences are equal,** and a match does not divide a letter from its marks (below) |
| `hasPrefix:`, `hasSuffix:`, `CFStringHasPrefix`, `CFStringHasSuffix` | Unit by unit; on a program's own class the two methods are an anchored `rangeOfString:` |
| `CFStringCompare`, `CFStringFind…` | Unit by unit, unless `kCFCompareNonliteral` is given |

- So `rangeOfString:@"e"` finds nothing in `é` written as two characters, and `hasPrefix:@"e"` is true of it.
  `NSLiteralSearch` makes the first find it.
- **What a match may not divide,** if the search is not literal: the character after it is not a mark or a modifier
  that extends (the kind `Extend` of [unicode-tables §3](unicode-tables.md)), nor the rest of a Hangul syllable; and
  it does not begin with a letter after a virama. It may begin with a mark, and end before `U+200D`, between two
  flags' letters or inside `CR LF`: these are not the bounds of a cluster. It may not end inside what one character
  folds or decomposes to: `s` is not in `ß`, and `ss` is.
- With `NSDiacriticInsensitiveSearch` the marks after a match belong to it: `cafe` finds all five units of `cafe` and
  `U+0301`.
- **Not literal means by code points of the decomposed form;** literal means by units. The two order characters above
  `U+FFFF` differently against `U+E000` to `U+FFFF`, and tests state both.
- Comparing is one loop over two streams of code points. Each stream decomposes and orders the marks if not literal,
  folds case, removes marks and folds width as asked, by [unicode-tables §3](unicode-tables.md). Two ASCII strings
  take a loop of their own.
- `NSNumericSearch` compares runs of ASCII digits by value, with leading zeros ignored. `NSForcedOrderingSearch`
  breaks a tie by a literal comparison.
- **Nothing equals the empty string by being ignorable:** `U+200D` and `U+0301` alone compare above it.
- **The empty string is found nowhere:** `rangeOfString:@""` answers `NSNotFound`, and `hasPrefix:@""` and
  `containsString:@""` are false.
- A comparison with a locale uses these rules until M7.

## 7. Wrong arguments

| Case | Raises |
|---|---|
| `substringFromIndex:`, `substringToIndex:` out of range | `NSRangeException` |
| `characterAtIndex:`, `getCharacters:range:`, `substringWithRange:`, and every change of a mutable string, out of range | `NSRangeException` |
| A `nil` string to append, find, or begin with | `NSInvalidArgumentException` |
| `compare:nil` | Nothing: `NSOrderedDescending` |
| `isEqualToString:nil` | Nothing: false |
| Changing a string that is not mutable | `NSInvalidArgumentException` from the methods, and nothing from `CFStringAppend`, which does not change it |

The second row is what Apple documents, and what is taken for macOS 15. **macOS 27 raises `NSInvalidArgumentException`
there,** so the tests state that these raise, and not the name. All else is observed on macOS 27.

## 8. Numbers in strings

`intValue`, `integerValue` and `longLongValue` skip white space, take a sign and digits, and stop at the first other
character. They answer the nearest limit where the value does not fit, and 0 for no digits. **Decimal digits of every
script count.** `doubleValue` reads a decimal number with an exponent: `inf`, `nan` and hexadecimal give 0.
`boolValue` skips white space, a sign and zeros, and is true for `Y`, `y`, `T`, `t` and `1` to `9`.

## 9. Tests

In `Tests/strings/`. A list of string makers (each class of §1, the constants, and a program's subclass with two
methods) runs every case of §5, §6 and §8. So a form that behaves in its own way fails.

## 10. Open items

1. The second row of §7 is to be seen on a Mac with macOS 15 ([roadmap §5](../roadmap.md)).
2. Whether a mutable string of a million characters that is changed in its middle needs more than one block of memory.
   It is measured with AppKit's text, not before.

## 11. Paths

The path methods of `NSString` are in Foundation, and the bytes of a path in CoreFoundation
([encodings §6](encodings.md)).

1. **Every answer is tidy:** one slash between parts and none at the end. Only `/` alone keeps its slash.
2. An extension follows the last point of the last part. There is none if the point is first or last in the part, or if
   a space comes after it.
3. `stringByAppendingPathExtension:` answers `nil`, and logs, for an extension with a slash or a space and for the paths
   `/` and none. It raises for `nil`.
4. A path that begins with `~` counts as absolute.
5. **`stringByStandardizingPath` removes parts that are a point.** In a path from the root it also takes back `..`: by
   the file system if the whole path exists, and by the text if not. It does not follow links otherwise. In a relative
   path `..` stays. `/.` stays as it is.
6. **`stringByResolvingSymlinksInPath` follows every link if the whole path exists,** and otherwise does as rule 5. A
   relative path is resolved only if it is itself a link to a path from the root.
7. On Mach-O both remove `/private` from the front if the rest still exists.
8. The home folder is `CFFIXED_USER_HOME`, or that of the list of users. On ELF `HOME` comes between the two. The
   temporary folder is that of the system on Mach-O, and `TMPDIR` on ELF. `TqFolders.c` holds this part of the seam.
