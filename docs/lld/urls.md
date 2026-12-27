<!-- SPDX-License-Identifier: BSD-2-Clause -->

# URLs

Status: built

`NSURL`, which is `CFURL`. Serves [surface §3](../requirements/surface.md) and stands under every file method. The files are
`TqURL.h`, `TqURLText.c` (the text alone, in C), `CFURL.m`, `NSURL.m` and `TqURLValues.m`, in `Sources/CoreFoundation/`.

## 1. What a URL holds

`NSURL` is a concrete class with one field, a pointer to `TqURL`: the text, which is always ASCII; where its parts are; the base,
which is always absolute; and the values that the program put there. A program's subclass has the same field, so the functions work on
it too. Nothing but the values changes after it is made.

## 2. Parts

The text is split at its delimiters and never decoded for it.

| Part | Rule |
|---|---|
| Scheme | A letter, then letters, digits, `+ - .`, up to the first colon. A colon in the first place is an empty scheme. Text with a colon that has no valid scheme before it is a path |
| Opaque | What follows a scheme and does not begin with `/`. It has no path, host or query |
| Authority | After `//`, up to `/ ? #`. The user ends at the last `@`, the password begins at the first colon, a host in brackets ends at `]` |
| Path | Up to `?` or `#`. It is absent if it is empty and the authority is too |
| Query, fragment | After the first `?` before a `#`; after the first `#` |

`path`, `host` and `user` are decoded, and nil if the bytes are not UTF-8; a path ends at a zero. `CFURLCopyPassword` decodes too,
`-[NSURL password]` does not. The others are given as they stand. `path` loses one slash at its end, unless it is the root.

## 3. Which text is a URL

Two rules, as on a Mac:

- **`CFURLCreateWithString`** takes only text whose characters may stand in a URL, whose percent signs begin an escape, and which has
  one `#`. It escapes brackets outside the host.
- **`URLWithString:`** repairs: in each part it escapes what may not stand there, and a percent sign that begins no escape. It gives nil
  for a port that is no number, a host with a character that no host has, and a scheme with one that no scheme has. A host outside ASCII is written by UTS 46 and in Punycode, which the seam over ICU does ([locale-seam §1](locale-seam.md)). **A host that this gives a character no host has (`℀` becomes `a/c`) is no URL**, though a Mac makes one: read again, it would be another host. With
  `encodingInvalidCharacters:NO` text that needs a repair gives nil.

## 4. Resolving

By RFC 1808, which the oracle follows, and not RFC 3986:

- An empty path takes the base's path, and its query if the text has none.
- A path that begins with a slash is taken as it is, with its points.
- Another path replaces the last part of the base's; then `.` and `..` are taken out. **A `..` with nothing before it stays.**
- Under an opaque base the text follows the base's scheme.

`standardizedURL` takes the points out of the URL's own path and also drops a `..` with nothing before it. It keeps the base.

## 5. Files

- `fileURLWithPath:` asks the disk whether the path is a folder, and then the URL ends with a slash. A relative path has the working
  folder as its base. The bytes are those of the file-system representation, so on a Mac they are decomposed.
- A path escapes what a URL's path may not have, and `;`. A relative path with a colon in its first name begins with `./`, since the text
  alone must say what it is; a Mac leaves it out and remembers.
- `URLByAppendingPathComponent:` asks the disk too, if the URL is a file's.
- `fileReferenceURL` gives the URL of the path, since no system but Apple's opens a file by its number; `isFileReferenceURL` is always NO.

## 6. Resource values

One table maps a key to a function that is given the path and the result of one `lstat`. **Nothing is remembered between calls,** so
`removeAllCachedResourceValues` drops only what the program set with `setTemporaryResourceValue:forKey:`.

- A key that is not in the table succeeds with nil, as on a Mac. So do the keys whose service is missing: iCloud, labels and tags, icons,
  types of content.
- A file that is not there is an error 260 with the POSIX error under it. A URL that is no file's has no values and no error.
- Setting a value that cannot be set succeeds and does nothing, as on a Mac. These can be set: the name, the dates of creation, change and access, hidden, locked,
  and excluded from backup, which is an extended attribute under the name that a Mac uses.
- A package is a folder with one of a short list of extensions.

## 7. Bookmarks

A bookmark is a binary property list of ours: a version, the path, the path from the relative URL if one is given, the file's number
and its volume's. Resolving tries the path, then the relative one; it is stale if the number has changed. A file that was moved is not
found. **Apple's own bookmarks are not read:** the error is 259, as for a damaged one. The security scope does nothing: starting
succeeds.

## 8. Tests

`Tests/urls`: the parts of a table of URLs, RFC 1808's table of relative ones, repairs, editing, files, values, bookmarks.

## 9. Open items

1. `standardizedURL` of a text that begins with `//` or `/..` differs from macOS 27's, which drops the authority.
