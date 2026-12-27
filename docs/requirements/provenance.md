<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Licence and provenance

Status: requirement

Tiqsi is useful only while every line of it can be shown to be ours or under a licence that §1 accepts. These
rules bind every change.

## 1. The licence

- Tiqsi's code is **BSD-2-Clause**. The copyright holder is "the Tiqsi authors" (`LICENSE`).
- Every source file (`*.c`, `*.h`, `*.m`, `*.sh`, `*.py`, the build's own files) carries an
  `SPDX-License-Identifier:` line in its first three lines.
- **The only licences rejected are the GPL, in every version that is not the LGPL, and other licences that
  bind the work they are combined with** (the AGPL, the SSPL and their kind). A licence that reaches only its
  own files or its own library is accepted: BSD, MIT, ISC, Apache-2.0, the MPL, the APSL-2.0, and the LGPL for
  a library that is linked dynamically.
- A file derived from a source under another accepted licence carries that licence's SPDX identifier and keeps
  the original copyright notice, with the Tiqsi authors after it. Files under Apache-2.0, and files under the
  APSL, are each in a directory of their own kind, and their notices travel with every binary.
- **A file under the APSL or the MPL stays under it.** Whoever changes such a file publishes the changed file
  under the same licence. So no text of ours is put into one, and no text of one into a file of ours.
- `LICENSES.md` is the dependency register. Every dependency is listed there before it is added, with its
  licence, what uses it and how it is linked. Dependencies are linked dynamically.

## 2. What may be consulted

| Source | Rule |
|---|---|
| GPL code, Darling in particular | **Never consulted.** |
| GNUstep's sources (LGPL) | Not consulted for our own code: a file taken from them would put the LGPL on the whole library, which is not linked to itself dynamically. |
| Apple's APSL-2.0 sources: CoreFoundation, objc4 and the like | Allowed, to read and to use, after §5. A file that is used stays under the APSL. |
| Apple's public documentation | Allowed. It is the reference for names and declared behaviour. |
| The shape of the public API as published: the names of classes, methods, functions and constants, their types and values | Allowed. An interface is a set of facts. |
| The behaviour of Apple's libraries, observed through their public API on a Mac | Allowed, within §4. It is the oracle ([oracle](oracle.md)). |
| Published standards and formats: Unicode, the IETF's documents, JSON | Allowed. |
| Code under BSD, MIT, ISC or Apache-2.0: Cocotron, and the C CoreFoundation inside swift-corelibs-foundation, among it | Allowed, with attribution as in §1, after §5. |
| Otorongo's Swift kits and their tests | Allowed. They are the description of what moves in ([surface §6](surface.md)). |

An LGPL library may be linked dynamically and is never vendored. Tiqsi links none.

## 3. Headers

**Tiqsi's headers are our own files,** written from the public documentation. Apple's SDK headers are not copied,
in whole or in part, and no comment of theirs is taken.

The tests are compiled against Apple's SDK in the `oracle` configuration, on a Mac ([oracle §2](oracle.md)). That
uses the SDK as its licence allows, on Apple hardware, and puts nothing of it in the repository. That one test
source compiles against both sets of headers is the check that ours declare the same interface.

## 4. What may be observed on a Mac

| Observation | Rule |
|---|---|
| What a public method or function returns, raises, writes or logs for input of our own | Allowed. |
| The bytes Apple's Foundation writes for our own data (property lists, archives) | Allowed, and kept as fixtures ([oracle §6](oracle.md)). |
| What an unmodified third-party program imports, links, and which selectors its own sections name | Allowed. It is how the survey was made. |
| The load commands of Apple's libraries: install names and versions | Allowed. Programs carry the same facts. |
| Disassembly or decompilation of Apple's libraries, by a person or a tool | **Never.** |
| A debugger stepped through Apple's code, to learn how it works | **Never.** A backtrace that names Apple's functions, seen while debugging a test, is not used as a source. |
| The files of a Mac's system folders, and Apple's resources | Not copied. |

## 5. Sources by licence

Three bodies of code shorten the work. Their licences are accepted (§1), and each file is still checked by its
own header before it is used:

| Source | Licence | The check |
|---|---|---|
| The C CoreFoundation inside swift-corelibs-foundation | Apache-2.0 with Runtime Library Exception | The file's header names Apache-2.0. A file that carries an APSL notice is filed as APSL; one with no notice is not used. |
| Apple's published CoreFoundation | APSL-2.0 | The file's header names the APSL, version 2.0. A file under another of Apple's licences, or with none, is not used. |
| Cocotron's Foundation | MIT | The file's header names MIT. A file with no notice, or with another, is not used. |

**The check is made:** [`sources.tsv`](sources.tsv) has each file with what its header names, from `tools/check-sources`.

| Source | At | May be used | May not |
|---|---|---|---|
| `swift-corelibs`: `Sources/CoreFoundation` of swift-corelibs-foundation | `a8b50edda6d7` | 173 files, 106,000 lines, Apache-2.0 | 20 files with no licence in their header, `CFArray.h`, `CFBundle.h` and **every generated Unicode table** among them; `uuid.c` and `uuid.h` have a notice of the BSD kind, which is read before they are used |
| `apple-cf`: `CF` of apple-oss-distributions | `dc54c6bb1c1e` | 152 files, 105,000 lines, APSL-2.0 | 2 files of no use here |
| `cocotron-foundation`: `Foundation` of Cocotron | `9cda7d719428` | 646 files, 72,000 lines, MIT | 84 files with no notice, 29 of them for strings and their encodings |

So the tables of Unicode's properties are made by us from Unicode's own files ([text §5](../designs/text.md)). Cocotron's
CoreFoundation has almost no notices, and is not a source. `CFMachPort`, `CFMessagePort` and `CFUserNotification` are
only in Apple's. A file of a later commit is checked again.

Where one file exists under both Apache-2.0 and the APSL, the Apache-2.0 one is taken: it asks less of those who
ship it.

**A file is read for our code only after its header is checked.** A file that is used keeps its licence and
notice and is listed in `LICENSES.md` by path. What is taken is still held to the oracle: a test admitted on a
Mac decides, not the source it came from.

## 6. Open items

1. **Foundation has no published source.** Apple publishes CoreFoundation and the runtime, and not Foundation's
   Objective-C code. So Foundation is written from the documentation and the oracle whatever §5 allows.
2. **Introspection of Apple's classes at run time** (`class_copyMethodList` on a public class, the name of the
   private class behind a class cluster) shows private names without disassembly. **It is forbidden.** Which
   primitive methods a subclass sees called is answered by a subclass that logs its own calls, through public API alone.
3. **Symbol lists of Apple's own libraries** (the names they export, as `nm` prints them) are facts of the
   interface, and more than the public headers declare. Whether they may be used to choose names is not decided.
   The lists of what programs import need no such decision.
