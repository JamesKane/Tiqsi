<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Runs of attributes

Status: built

How `NSAttributedString` holds its attributes. Details [text](../designs/text.md); `CFAttributedString` is the same object.
AppKit's text storage is a subclass that holds one of ours and forwards the four primitives to it.

**All of it is written.**

## 1. The storage

```c
typedef struct { CFIndex end; NSDictionary *attributes; } TqRun;    /* it begins where the one before ends */
```

- An attributed string holds a string, and a list of runs that covers it without gaps. An empty string has no run.
- **`end` and not `length` is held,** so the run of a place is found by a binary search. A change of the text moves
  the ends after it, which is one addition each.
- The mutable string remembers the run it last answered. Going through a text from its start is then not a search at
  each step.
- A run holds an immutable copy of its dictionary. No attributes are the empty dictionary, never `nil`.
- The string of an immutable one is a copy. A mutable one holds a mutable string of ours, and `string` answers **the same live
  string, which changes with it,** as on a Mac.

## 2. What a change does to the runs

| Change | Runs |
|---|---|
| Characters replaced by others | The new ones have the attributes of the first one replaced |
| Characters inserted | Those of the character before, or at the start those of the first character |
| Into an empty string | None |
| Characters deleted | The runs that meet are joined if their attributes are equal |
| `setAttributes:range:` | One run for the range, not joined to its neighbours |
| `addAttribute:value:range:`, `addAttributes:range:` | Each run in the range is changed by itself. One whose attributes stay equal is not split |
| `removeAttribute:range:` | The same, but each run is set again and so split, also where the attribute was not there |
| `replaceCharactersInRange:withAttributedString:`, `insert…`, `append…` | The runs of the given string, not joined |

- **So `attributesAtIndex:effectiveRange:` may answer less than the longest range,** as its documentation allows. The two methods
  with `longestEffectiveRange:` compare neighbours, for one attribute or for all, within the range given.
- Changing in place would keep a dictionary that another run holds: each change makes new dictionaries, and neighbours that
  held one dictionary before and get the same change hold one after.

## 3. The primitives

| Class | Primitives |
|---|---|
| `NSAttributedString` | `string`, `attributesAtIndex:effectiveRange:` |
| `NSMutableAttributedString` | Also `replaceCharactersInRange:withString:`, `setAttributes:range:` |

Everything else is written on these four, and a program sees which are called. What a Mac calls, ours does:

| Method | Calls |
|---|---|
| `appendAttributedString:`, `insert…`, `replaceCharactersInRange:withAttributedString:`, `setAttributedString:` | One replacement for the text, then `setAttributes:range:` for each run |
| `addAttribute…`, `removeAttribute…` | `setAttributes:range:` for each run in the range |
| `deleteCharactersInRange:` | One replacement by the empty string |

`beginEditing` and `endEditing` do nothing here; a subclass gives them a meaning. `addAttribute…` and `removeAttribute…` call
neither.

**`mutableString` is an object of a class of ours** that holds the attributed string and sends it
`replaceCharactersInRange:withString:`. So a change through it moves the attributes, in a subclass too.

## 4. Wrong arguments

A range beyond the end raises `NSRangeException`; a `nil` value or string raises `NSInvalidArgumentException`. `nil` as the
attributes of `setAttributes:range:` is none. `attributesAtIndex:` at the length answers an
empty dictionary if the string is immutable, as on a Mac, and raises if it is mutable.

## 5. Equality, description

Two are equal if the strings are and the attributes are at each place, however they are split. The hash is that of the string.
`description` is each run's text, then its dictionary's description, then a line end.

## 6. Tests

In `Tests/attributed/`: each row of §2, the text and the attributes of each character after it; each row of §3 through a subclass that
notes its calls; both longest ranges; a thousand random changes against a plain list of one dictionary for each character.

## 7. Open items

1. AppKit's glyph layout asks for attributes in both directions. Whether one remembered run is enough is measured with it.
