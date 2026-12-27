# Tiqsi: notes for agents

Foundation and CoreFoundation in Objective-C and C, one source built twice: ELF on `libobjc2` for FreeBSD, and
Mach-O on an Apple-ABI runtime for unmodified macOS programs. **Nothing is built yet: the repository holds
requirements.** Read [docs/README.md](docs/README.md) (the index and the rules for documents), then
[docs/requirements/overview.md](docs/requirements/overview.md).

**The work is done on a Mac**, because a Mac is the oracle: every test is first shown to pass on Apple's
Foundation ([docs/requirements/oracle.md](docs/requirements/oracle.md)).

## Related trees (read-only from here)

Nothing in this repository may depend on a file outside it.

- Otorongo (`https://github.com/JamesKane/Otorongo`): the desktop whose AppKit stands on Tiqsi. Its
  `docs/designs/objective-c.md` and `docs/designs/macos-personality.md` are where this project comes from.
- AbyssBSD (`https://github.com/JamesKane/AbyssBSD`): its macOS personality (`docs/designs/darwin.md` there)
  ships Tiqsi's Mach-O build. The Apple-ABI runtime, `dyld` and `libSystem` are its work, not ours.

## Rules

- Our own code is BSD-2-Clause with SPDX headers; the copyright holder is "the Tiqsi authors". **The only
  licences rejected are the GPL (every version that is not the LGPL) and others that bind the combined work.**
  BSD, MIT, ISC, Apache-2.0, MPL and APSL-2.0 sources may be used with their notices kept; an LGPL library
  only by dynamic linking. An APSL or MPL file stays under its licence, in a directory of its kind, and is
  never mixed with text of ours.
- **Never consult GPL code (Darling especially) or GNUstep's sources.** **Never disassemble, decompile or step
  through Apple's libraries**: what Apple published as source may be read, its binaries may not be taken apart. What may be observed on a Mac is
  in [docs/requirements/provenance.md §4](docs/requirements/provenance.md). Do not copy Apple's SDK headers: ours
  are written from the public documentation.
- swift-corelibs-foundation's CoreFoundation (Apache-2.0), Apple's published CoreFoundation (APSL-2.0) and
  Cocotron (MIT) are allowed as sources. Check each file's header before using it: one with no notice is not
  used ([provenance §5](docs/requirements/provenance.md)).
- Do not use `class_copyMethodList` and the like on Apple's classes in a probe until the owner decides
  ([provenance §6](docs/requirements/provenance.md)).
- Every dependency is listed in [LICENSES.md](LICENSES.md) before it is added.
- A test is admitted only when it passes in the `oracle` configuration. It uses public API only. "Not yet built"
  is a failing test, not a skipped one.
- Green means green in all three configurations: `oracle` and `macho` on a Mac, `elf` on FreeBSD.
- Tests run in fractions of a second. No test may take a second or more; no stress or race tests.
- Parse wire and file formats as bytes.
- No silent stubs: a class that is not implemented is absent, or answers as Apple's does where the service is
  missing.
- amd64 and aarch64 only.
- Temporary files go below `build/` or `$TMPDIR`, never a literal `/tmp`.
- **Documents describe what is required, designed or built, in the present tense, with no history**: no phase
  plans, progress notes, dated sections, reviews or run records. When code changes, change its document in the
  same commit; cite documents from code as `docs/<dir>/<file>.md §N`, and never renumber a section.
- Work on `main`. Commit or push only when asked.

## First things to try

Each is an open item, in the document named:

1. Whether a process on a Mac runs with Apple's `libobjc` and `libSystem` and without Apple's CoreFoundation
   ([oracle §8](docs/requirements/oracle.md)). The `macho` configuration depends on it.
2. The build tool ([build and test §6](docs/requirements/build-and-test.md)).
3. The check, file by file, of swift-corelibs-foundation's CoreFoundation and of Apple's
   ([provenance §5](docs/requirements/provenance.md)).
