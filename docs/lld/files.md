<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Files

Status: built

The files that data, strings, arrays and dictionaries read and write; `NSFileManager`, `NSFileHandle`, `NSPipe`, `NSProcessInfo`; the
trash and the search paths. Serves [surface §3](../requirements/surface.md). In `Sources/CoreFoundation/`: `TqFiles.m`, `TqFileErrors.m`,
`TqSearchPaths.c`, `TqSystem.c`; in `Sources/Foundation/`: `NSFileManager.m`, `NSFileHandle.m`, `NSProcessInfo.m`, `TqTrash.c`.

## 1. A file read or written whole

`TqFileCopyData` reads until the end, whatever length the system says. `TqFileWrite` writes in one of three ways:

| Way | What it does |
|---|---|
| In place | Truncates the file, and follows a link |
| Atomic | Writes a new file beside it and renames it over the old one, whose mode it takes. A link is replaced, not followed |
| New | Fails if the file exists |

Errors are Cocoa's, made from `errno` by one table ([urls §6](urls.md)), with the path, the URL and the POSIX error.

## 2. Strings in files

- The encoding of a file that does not say it is found in this order: its mark of UTF-16, UTF-32 or UTF-8; the extended attribute
  `com.apple.TextEncoding`; UTF-8 if the bytes are that. Otherwise it is error 264.
- Writing leaves the attribute: the IANA name, `;`, CoreFoundation's number. A volume without attributes is no failure.
- Reading as ASCII takes the bytes above 7F as Latin 1, as on a Mac. The old methods without an encoding fall back to Mac Roman.
- An array or a dictionary is an XML property list; the wrong kind of list is error 259, or nil from the older methods.

## 3. NSFileManager

- Copy, link, move and remove go through one tree each. **Each item is asked about before its contents,** by the delegate's method for
  URLs if it has it, else by that for paths. After an error the delegate says whether to go on.
- A copy keeps the mode, the dates and the extended attributes, and makes links as links. **What is in the way is never replaced:** it is error
  516. A folder that is copied into itself is error 514 before anything is made.
- A move is a rename; to another volume it is a copy, and then the source is removed. A copy that fails is removed.
- A plain file is replaced by `replaceItemAtURL:…` so that the old or the new is always there. Another kind is renamed away first.
- An enumerator keeps one open folder for each level and does not follow links. A loop takes one item at a time from it, since
  `level`, `fileAttributes` and `skipDescendants` are about the last.
- An attribute that the system does not have, or that cannot be set, is passed over. The names of a missing user or group are too.
- The date of creation can be set on a Mac; on FreeBSD only to one before that of modification; not on Linux.
- There is no cloud: no item is in it, and asking for one is error 3328.

## 4. NSFileHandle

- A descriptor is closed when the last user lets go: the handle, or a monitor ([wait-set §5](wait-set.md)) that watches it for `readabilityHandler` or
  `writeabilityHandler`. So a number is never watched after another file has it.
- A watch does not keep its handle.
- `availableData` reads a plain file to its end, and otherwise once.
- The older methods raise `NSFileHandleOperationException`; the others give an error. A closed handle is `EBADF`.
- Reading in the background waits in `poll` on a thread of the system's, and posts the notification on the loop that asked, in its modes.

## 5. The trash

| System | Where | A name that is taken |
|---|---|---|
| Mac | `~/.Trash` | *name* 2, *name* 3, before the extension |
| Others | The home's trash of the freedesktop specification, `$XDG_DATA_HOME/Trash`; for a file of another volume `.Trash-<uid>` at its top, if that is the person's own folder and no link; else a copy goes to the home's | The same |

The note `info/<name>.trashinfo` is made first and claims the name; it is removed if the move fails. The home folder and what holds it are
refused. The specification's shared `.Trash/<uid>` is not used.

## 6. Search paths

On a Mac the folders of a Mac, without the `Cryptexes` that macOS adds to those of the system. On other systems:

| Kind | The person's | This machine's | The system's |
|---|---|---|---|
| Applications | `~/Applications` | `/usr/local/Applications` | `/System/Applications` |
| Library, application support | `$XDG_DATA_HOME` | `/usr/local/share` | `/usr/share` |
| Caches | `$XDG_CACHE_HOME` | `/var/cache` | |
| Saved by itself | `$XDG_STATE_HOME/Autosave Information` | | |
| Documents, desktop, downloads, movies, music, pictures, public | What `user-dirs.dirs` says, else the name in the home folder | | |
| Users | | `/home` | |
| Trash | `$XDG_DATA_HOME/Trash/files` | | |

A kind that has no folder gives an empty list.

## 7. NSProcessInfo

The arguments are those that the process was started with, from the system. The version of a Mac is that of its
`SystemVersion.plist`, and of other systems the number at the start of `uname`'s release. Activities and the counts of
sudden and automatic termination have no effect, since nothing here ends a process or puts the machine to sleep.

## 8. Tests

`Tests/files`: each method for its result, its error's code and what it leaves on the disk; the delegate's calls; handles, pipes and the
notifications. `Tests/streams` has streams on files. The trash is not tested on the oracle, since that would use the person's own.
