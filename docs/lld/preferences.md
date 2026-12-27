<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Preferences

Status: built

`CFPreferences` and `NSUserDefaults` ([storage §5](../designs/storage.md)). Written, not adapted. `Sources/CoreFoundation/CFPreferences.m`
has the domains and the search; `NSUserDefaults.m` beside it has the conversions and the class, which programs take from CoreFoundation.

## 1. Domains and files

A domain is a program's name, a user and a host. Its file is `<name>.plist` in one of these folders:

| User | Host | Folder |
|---|---|---|
| Current | Any | The preferences folder of the seam: `~/Library/Preferences`, natively `$XDG_CONFIG_HOME` or `~/.config` |
| Any | Any | `/Library/Preferences`, natively `/usr/local/etc/xdg` |
| Either | Current | `ByHost` in the folder above, and the file is `<name>.<UUID of the host>.plist` |

- `kCFPreferencesAnyApplication`, which `NSGlobalDomain` means too, is `.GlobalPreferences`.
- `kCFPreferencesCurrentApplication` is the main bundle's identifier, or the name of the process.
- **A name that begins with a slash is the path of the file,** without its extension, as on a Mac. The tests use it to stay out of the
  person's own folder.

## 2. A domain in memory

One table under one lock maps the path of a file to what it held, its date, size and number, and **the changes that are not written
yet: a dictionary with a marker for each key that was removed.** A question is answered from the changes, and then from the file.

- The file's date is asked for when the domain is used, at most ten times in a second. If it changed, the file is read again. The
  changes stay on top.
- A file that cannot be read as a dictionary counts as empty, and the next write replaces it.
- Values are copied deeply when they are set, so what is returned never changes.

## 3. Writing

A change is written after a tenth of a second by a queue of `libdispatch`, by `synchronize`, or when the process exits; many changes make one write.

1. The folder is made if it is missing, with mode 0700, and **locked with `flock`**. The file itself cannot carry the lock, since it is replaced.
2. The file is read again if its date has changed, and the changes are applied to it.
3. The result is written beside it as a binary list, and renamed over it. A new file has mode 0600.

If a write fails, the changes are kept and `synchronize` returns NO. A domain that has become empty is a file with no keys, as on a Mac.

## 4. The search list

A key is looked for in this order:

1. The arguments
2. The program, current user, current host
3. The program, current user, any host
4. Suites that were added, in their order, each as 2 and 3
5. Any application, current user, current host; then any host
6. The program, any user, current host; then any host
7. Any application, any user, current host; then any host
8. What was registered

An argument `-name value` sets a key. One whose value begins with `-`, or is missing, sets none. A value that begins with one of `( { < "` is a property list,
and dropped if it is damaged; every other is a string.

An object with a suite's name has that suite in the place of the program. `standardUserDefaults` is the program itself. Every object shares the
arguments and what was registered.

## 5. Conversions

| Asked for | From a string |
|---|---|
| Integer | The whole text must be a number; else 0 |
| Real | The number that it begins with; else 0 |
| Boolean | `YES`, `true` or `1` in any case; else NO |
| URL | A path, whose `~` is the home folder |

A number is converted, and a string is made of one. `CFPreferencesGetApp…Value` also says whether the text was a value of the kind.
A URL of a file is stored as its path. **Another is stored as a keyed archive of one `NSURL`,** which the two readers of both systems understand; it is made and read here
without the archiver.

## 6. Notices

`NSUserDefaultsDidChangeNotification` is posted by each call that sets or removes, also if the value is the same. A change by another process
posts nothing.

## 7. Tests

`Tests/preferences`, on domains that are paths in the test's own folder: the values, the search list, two objects on one file, and a second
process that reads what the first one wrote.

## 8. Open items

1. Managed preferences are not read, so no value is forced.
2. An observer of a key ([key-value §5](key-value.md)) is told of changes by the same `NSUserDefaults` only.
