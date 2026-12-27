<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Tiqsi: what it is and what binds it

Status: requirement

Tiqsi is Foundation and CoreFoundation, written in Objective-C and C. Of it, constant strings and their
length are built, in both builds.

## 1. The rule

**One source is built twice:** as ELF libraries on `libobjc2` for native programs of FreeBSD, and as Mach-O
libraries on an Apple-ABI runtime for unmodified macOS programs. A program that was compiled for a Mac finds in
the Mach-O build the classes, functions, constants and behaviour it finds on a Mac, as far as
[the surface](surface.md) reaches.

The reasons it is Objective-C and C, each from what unmodified macOS programs do ([surface](surface.md)):

1. **Programs subclass Foundation's classes** (eleven of them in the survey), add categories to them, exchange
   their method implementations and observe their keys. Only classes of the Objective-C runtime allow that.
2. **Programs hold objects whose layout the compiler fixed:** constant strings, numbers, arrays and dictionaries
   in the program's own data, with a class reference that Foundation supplies
   ([binary interface §4](binary-interface.md)).
3. **`NSString` and `CFStringRef` are one object,** and so are the other bridged pairs
   ([binary interface §5](binary-interface.md)). So the two libraries are one design.
4. **Swift cannot define them.** Swift exports a `String` member to Objective-C only through a Foundation that
   already bridges it to `NSString`, and on FreeBSD Swift has no Objective-C interoperation at all.

## 2. Who uses it

| User | Build | What it needs |
|---|---|---|
| Otorongo, a Jaguar-style desktop for FreeBSD | ELF | The Foundation under its AppKit in Objective-C, and under every program written for it. Its `CoreGraphics` and text engine register their types with CoreFoundation ([binary interface §6](binary-interface.md)). |
| The macOS personality of AbyssBSD | Mach-O | `Foundation.framework` and `CoreFoundation.framework` in its runtime bundle, for games first and applications after. Its target is macOS 14. |
| A program written for Otorongo | ELF, and Apple's own on a Mac | One Objective-C source that builds against Tiqsi on FreeBSD and against Apple's SDK on a Mac. |
| Other BSDs | ELF | The same libraries; nothing in them is FreeBSD's alone except behind the platform seam ([binary interface §8](binary-interface.md)). |

Tiqsi depends on none of them. **Nothing in this repository may depend on a file outside it.** Its users take it
as installed libraries and headers ([build and test §4](build-and-test.md)), or as a git submodule.

## 3. Scope

In scope:

- `CoreFoundation` in C and `Foundation` in Objective-C, as one design with one version.
- Their public headers, written by us ([provenance §3](provenance.md)).
- The classes of the layouts each compiler fixes, in each build.
- A C interface by which another kit registers a CoreFoundation type.
- The conformance tests, which run against Apple's Foundation on a Mac and against ours
  ([oracle](oracle.md)).

Not in scope:

| Excluded | Whose it is |
|---|---|
| AppKit, `CoreGraphics`, `CoreText`, the text engine | Otorongo's. |
| The Objective-C runtime: `libobjc2` natively, the Apple-ABI `libobjc` in the personality | FreeBSD's ports; the personality's. |
| `dyld`, `libSystem`, Mach IPC, `libdispatch` | The personality's. Natively `libdispatch` is a dependency. |
| Foundation's Swift interface (241 symbols, which only the one SwiftUI program of the survey imports) | Not required. |
| Core Data, `CFNetwork` as a library of its own, `Security`, `CoreServices` | The personality's, when it needs them. |
| Apple's cloud and account services | Present by name only ([surface §5](surface.md)). |

## 4. Rules that bind every part

1. **Behaviour is Apple's, as observed.** Where Apple's documentation and a Mac disagree, the Mac is right, and
   the test that shows it is the record ([oracle §3](oracle.md)). The target is the last release of macOS 15.
2. **No silent stubs.** A class or function that is not implemented is absent, or exists by name and fails in the
   way Apple's does where the service is missing, and says so once. Nothing reports a success that did not
   happen.
3. **The source assumes neither runtime.** It uses the language and the runtime's public functions, and no
   structure of either runtime. What only one build has is behind one header.
4. **CoreFoundation never depends upward** on Foundation's Objective-C code at link time.
5. **The binary interface never breaks** once a release has shipped ([binary interface §7](binary-interface.md)).
6. **BSD-2-Clause for our own code, from public documentation and observed behaviour.** Only the GPL and
   licences that bind the combined work are rejected. GPL code and GNUstep's sources are not consulted
   ([provenance](provenance.md)).
7. **amd64 and aarch64 only.** Nothing is specific to one without a reason stated beside it.
8. **Every dependency is listed in `LICENSES.md` before it is added,** and linked dynamically.
9. **Wire and file formats are parsed as bytes**: property lists, keyed archives, JSON, strings files.
10. **Tests run in fractions of a second.** No test takes a second or more; no stress or race tests. A property
    such as thread safety is argued in a comment beside the code.
11. **Green means green in all three configurations** ([oracle §2](oracle.md)).

## 5. Languages

| Part | Language |
|---|---|
| `CoreFoundation` | C |
| `Foundation` | Objective-C |
| Tests | Objective-C and C, against the public API only |
| Tools | POSIX shell and Python 3 |

Objective-C++ and Swift are not used. A program in either may use the libraries: Objective-C++ in both builds,
Swift in the Mach-O build, where it has Objective-C interoperation.

## 6. Size

Estimated from the surface, not from any other implementation:

| Part | Source lines | Test lines |
|---|---|---|
| What every program needs ([surface §4](surface.md), tier 1) | 60,000 to 80,000 | 30,000 |
| What a large game adds (tier 2) | 20,000 to 30,000 | 10,000 |
| What applications add (tier 3) | 25,000 to 35,000 | 12,000 |
| What exists by name (tier 4) | 3,000 to 5,000 | small |

The C CoreFoundation of swift-corelibs-foundation and Apple's published CoreFoundation are allowed as sources
([provenance §5](provenance.md)). Where their files pass the check, about half of tier 1 is adapted and not
written. Foundation's Objective-C code has no such source.

## 7. Open items

1. **The name** of the project and of its installed libraries is the owner's to confirm.
2. **Whether Tiqsi holds AppKit's Objective-C source too.** It does not: AppKit draws through Otorongo's kits and
   is checked against Otorongo's reference screens. A program that needs only a window and events (the
   personality's game tier) still needs that AppKit from Otorongo.
3. **How Otorongo and AbyssBSD take it:** a submodule in each, or a port and package that both install.
