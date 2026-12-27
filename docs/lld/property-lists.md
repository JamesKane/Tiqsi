<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Property lists

Status: built

The three forms of [storage §3](../designs/storage.md). The files are `TqPropertyList.h`, `TqListRead.m` (which form, XML and the old
text), `TqListBinary.m`, `TqListWrite.m` and `CFPropertyList.m` in `Sources/CoreFoundation/`, and `NSPropertyList.m` in
`Sources/Foundation/`.

## 1. Which form

1. Bytes that begin with `bplist0` are binary. Damaged ones are then tried as text, since a string may begin so.
2. All other bytes are turned into UTF-8 first: by a byte-order mark, else by the `encoding` of an XML declaration, else as UTF-8.
3. Text whose first character other than white space is `<` is XML, unless it is old text's data: hexadecimal digits up to a `>`.
4. The rest is old text. White space and comments alone are an empty dictionary; no bytes at all are an error.

Every error is of Cocoa's domain, 3840, with a description for programmers in our words.

## 2. Limits

**A list is not trusted.** Containers nest 512 deep at most in every reader and writer; a program's own cycle meets the same limit. In
the binary form every offset, count and reference is checked against the length of the table and the data before it is used, without
arithmetic that can overflow. An object of the table is made once and shared, so a short file cannot make a great tree; where the
caller asks for mutable containers they are made for each reference, and more than 2^24 of them are an error. A container that is met
while it is being made is a cycle, an error.

## 3. XML

A reader of the elements that the format has, not of XML: declarations, comments and document types are skipped, attributes are
ignored, and what follows `</plist>` is not read. Entities are the five of XML and numbers. A `CDATA` section may stand in a string.

| Element | As on a Mac |
|---|---|
| `integer` | Decimal or `0x`, with a sign, from the least of 64 bits with a sign to the greatest without. No white space |
| `real` | Also `nan`, `inf`, `infinity` with a sign |
| `date` | `YYYY-MM-DDThh:mm:ssZ`, all digits. A month 13 is January |
| `data` | Base64; other characters are skipped. An empty element `<data/>` is an error |
| `dict` with the one key `CF$UID` and an integer | A reference of a keyed archive |

A key that comes twice has the last value.

## 4. Old text

Strings without quotation marks have letters, digits and `_ $ / : . -`. Quoted ones take either mark, with C's escapes, octal
numbers in NeXTSTEP's encoding, and `\U` with up to four digits. Everything that is not a container or data is a string. **A file with no braces is a
dictionary if its first string is followed by `=` or `;`,** which is the form of strings files. A key with no value has itself as its
value. The comments are C's and C++'s.

## 5. Writing

- XML is written with tabs, keys in the order of their characters' numbers, data in lines of 76 columns with the tabs counted, reals with the shortest
  of 17 digits' form that `%.17g` gives.
- Binary: objects are numbered from the top, each container before what it holds, a dictionary's keys before its values. **Equal strings, numbers,
  dates and data are one object, if they are of one type; containers are not.** (A Mac does so only for the same object, and small
  values it keeps in a pointer: its files may be longer, and mean the same.) Keys are in the same order as in XML. Integers take 1, 2, 4 or
  8 bytes, a negative one 8, one past the greatest with a sign 16; a real 4 or 8, and one that is no number or infinite 8. Offsets and references take the fewest bytes.
- Old text is not written: the function gives nil.
- What a list may not hold is an error 3851 which names the type.

## 6. Tests

`Tests/lists`: a table for each reader, exact bytes for each writer, damaged binary lists of every kind, lists that go round through each form.
A list of many keys is compared by value, since the order of keys in Apple's binary lists is that of its hash table.
