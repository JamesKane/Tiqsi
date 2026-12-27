# Tiqsi: notes for agents

Foundation and CoreFoundation in Objective-C and C, one source built twice: ELF on `libobjc2` for FreeBSD, and
Mach-O on an Apple-ABI runtime for unmodified macOS programs. **Built: the frame, the harness,
constant strings, the object model, strings and data, collections, errors, notices, attributed strings, threads, the run loop, streams, files,
property lists, bundles, preferences, locales and calendars, key-value coding and observing, invocations and forwarding, undo, operations, processes, predicates, regular expressions, JSON, message ports, URL loading, keyed archives, formatters and units, and every other surveyed symbol by name; the `Status:` line of each document says what else.** Read [docs/README.md](docs/README.md) (the index and the rules for
documents), then [docs/requirements/overview.md](docs/requirements/overview.md). The order of the work is
[docs/roadmap.md](docs/roadmap.md).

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
- Never use `class_copyMethodList` and the like on Apple's classes, in a probe or anywhere else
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
  plans outside `docs/roadmap.md`, progress notes, dated sections, reviews or run records. When code changes,
  change its document in the same commit; cite documents from code as `docs/<dir>/<file>.md §N`, and never renumber a section.
- A low-level design goes in `docs/lld/` when its milestone starts, before the code it governs, and not earlier
  ([roadmap §1](docs/roadmap.md)).
- Work on `main`. Commit or push only when asked.

## The one command

`tools/dev test` builds, tests and checks all that this system can. `tools/dev install FOLDER` installs. `tools/dev admit` records what a new test does on
Apple's Foundation, before it counts. `tools/dev freebsd tools/dev test` needs `TQ_CI_HOST`; `tools/dev
freebsd-vm tools/dev test` runs in an aarch64 machine on the Mac; `tools/dev linux tools/dev
test` runs in a container on the Mac.

## What comes next

M12 ([roadmap §2](docs/roadmap.md)): its high-level design first ([roadmap §4](docs/roadmap.md)), then the low-level designs `session-notices` and
`apple-events`, then its code. A milestone that builds a class takes its
lines out of `tools/by-name/table.tsv` ([by-name §6](docs/lld/by-name.md)). A file of another project is read only if [docs/requirements/sources.tsv](docs/requirements/sources.tsv) gives it a
licence that [provenance §5](docs/requirements/provenance.md) accepts.
