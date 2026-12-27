<!-- SPDX-License-Identifier: BSD-2-Clause -->

# URLs, files, property lists, bundles, preferences, archives

Status: partly built

Serves tier 1's process and places, and tier 3's archives ([surface §4](../requirements/surface.md)).

## 1. Layers

```
 NSUserDefaults      NSBundle, CFBundle      NSKeyedArchiver
      │                    │                       │
 CFPreferences             │                       │
      └──────── property lists, strings files ─────┘
                           │
      NSFileManager, NSFileHandle, NSData's files
                           │
              CFURL, paths, the platform seam
```

A layer uses the ones below it, through their internal functions.

## 2. URLs and paths

- `CFURL` holds the string it was made from, its base, and the ranges of its parts. It is parsed once, and nothing
  is rewritten until a caller asks for a resolved or standardised URL.
- **The parser is one,** and `NSURLComponents` uses it.
- A path is bytes to the system and a string to the program. The conversion is in one place, in the seam.
- Resource values (`NSURLIsDirectoryKey` and its kind) come from one table, which maps a key to a function.

## 3. Property lists

1. **Three readers, one writer each for XML and binary,** and no other parser of these formats in the libraries.
   The old text form is read, and written only by `description`.
2. **They are parsed as bytes, and the input is not trusted.** Every offset, count and reference is checked before
   use, depth is limited, and a cycle in a binary list is an error.
3. The binary writer makes one object of equal values, as Apple's does.
4. Dates and numbers keep their type and their full value from file to file.
5. Strings files are the text form without the outer braces.
6. **JSON has a parser of its own.** The two share no code but number reading.

## 4. Bundles

- A bundle is a folder with one of a few layouts. The seam says where the executable is: `Contents/FreeBSD` or
  `Contents/MacOS`.
- `NSBundle` and `CFBundle` are two objects over one record, held in one table by path.
- **Localisation is one function:** from the languages of the user and those of the bundle to an ordered list. All
  resource lookup uses it.
- Code is loaded by `dlopen`. The bundle of a class comes from the image that defines it, except for re-exported
  classes ([libraries §2](libraries.md)).
- Resources of ours are found as the resources of any bundle.

## 5. Preferences

- **The file is the truth:** `<domain>.plist`, in the folder that the seam gives. No daemon is needed.
- A write replaces the file whole, by a rename. Between reading and writing the file is locked and read again, so
  that two processes that change two keys lose neither.
- A process sees another's change when it synchronises, or when the file's date shows it.
- `NSUserDefaults` is the search list: arguments, the application, the global domain, what was registered.
- The format is the one that Otorongo's programs use ([surface §6](../requirements/surface.md)), so both see the same
  files.

## 6. Keyed archives

A keyed archive is a binary property list with references. The archiver makes the tree and §3 writes it.

- **Decoding assumes a hostile file.** A class is looked up only by the rules of the unarchiver in use, and with
  secure coding a class outside the allowed set is an error.
- Every public class that Apple's documentation calls `NSCoding` encodes under the keys that Apple's archives
  show. The keys are learned from archives of our own objects that the oracle wrote.
- `NSCoding` is added to classes as categories. No class's layout depends on it.

## 7. Low-level designs

| LLD | Milestone | Why it needs one |
|---|---|---|
| `urls` | M6 | Resolving, escaping, and file URLs, where the standard and the oracle differ |
| `property-lists` | M6 | The binary form's checks; which objects are made one; when bytes must match Apple's |
| `bundles` | M6 | Layouts, the order of languages, caches, the main bundle of a bare executable |
| `files` | M6 | What is never replaced or followed, who closes a descriptor, the trash, the folders of each system |
| `preferences` | M6 | Locking, the noticing of changes, domains by host |
| `keyed-archives` | M11 | The keys of each class, replacing of classes, secure coding; nibs are read by it |

JSON needs none.

## 8. Open items

1. Archives without keys (`NSArchiver`, `NSUnarchiver`) are not built: no surveyed program names them.

## 9. JSON

`NSJSONSerialization.m` reads and writes UTF-8 bytes. UTF-16 and UTF-32 are told by their mark, or by where the zeros are in the first four bytes, and
are converted first.

- **What a Mac accepts is accepted:** a comma before a closing bracket, and of two equal keys the first. With `NSJSONReadingJSON5Allowed`, JSON5.
- A whole number is `long long`, above that `unsigned long long`, and above that a `double`. A Mac keeps the last exactly, as an
  `NSDecimalNumber`, which is not built.
- Arrays and dictionaries lie at most 512 deep within one another.
- An error has code 3840, the index of the byte, and the line and column in its text, as on a Mac.
- `NSJSONReadingMutableLeaves` does nothing, as on a Mac.
- Real numbers are written with 17 digits, which read back to the same number.
- Sorted keys are in the order of `compare:` without case, with numbers by their value.
