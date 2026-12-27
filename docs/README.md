<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Tiqsi documentation

These documents say what Tiqsi must do, what it is designed to do, and what it does. They are written in the
present tense and carry no history: git has it.

## Rules for documents

- Each starts with a `Status:` line: `requirement`, `designed, not built`, `partly built`, `built` or `reference`.
  A requirement says what must hold and why, and not how. In a partly built document, a section about something
  that does not exist yet says "Not built" in its first sentence.
- The code is the truth about what is built, and the oracle about what is right ([oracle](requirements/oracle.md)).
  A document that disagrees with either is wrong: change it in the same commit.
- Sections are numbered, because source code cites them as `docs/<dir>/<file>.md §N`. Do not renumber; add at the
  end, or as a subsection at the end of a section.
- Do not append progress notes, dated sections, plans of work, reviews or records of runs. **The one plan of work is
  [roadmap.md](roadmap.md):** the milestones, their exits and the designs each needs, with no dates and no progress.
- A high-level design is in `designs/`, and flags what needs a low-level design. A low-level design is in `lld/`, and
  is written when its milestone starts, not before ([roadmap §1](roadmap.md)).
- A decision is written as a rule with its reason, in the document of the thing it governs.
- An open item goes in the last section of the document it belongs to.

## The milestones

[roadmap.md](roadmap.md): the order of the work, what ends each milestone, the decisions that wait for the owner, and
the risks.

## Requirements

| Document | Contents |
|---|---|
| [requirements/overview.md](requirements/overview.md) | What Tiqsi is, who uses it, scope, the rules that bind every part, size |
| [requirements/surface.md](requirements/surface.md) | What programs ask of Foundation, CoreFoundation and the runtime; the order it gives |
| [requirements/binary-interface.md](requirements/binary-interface.md) | Two builds, libraries and symbols, layouts the compiler fixes, bridging, the kit interface, the platform seam |
| [requirements/oracle.md](requirements/oracle.md) | A Mac as the oracle: three configurations, what a test is, fixtures, probes |
| [requirements/provenance.md](requirements/provenance.md) | Licence, what may be consulted, what may be observed on a Mac |
| [requirements/build-and-test.md](requirements/build-and-test.md) | Systems, toolchains, one build description, tests, the installed layout |

## Data

- `requirements/imports/`: what the surveyed programs import from Foundation, CoreFoundation and the Objective-C
  runtime, one line for each symbol, and the selectors of Foundation that they name
  ([surface §1](requirements/surface.md)). Made by the tools in `tools/imports/`.
- `requirements/sources.tsv`: the licence that each file of the sources we may use names in its header
  ([provenance §5](requirements/provenance.md)). Made by `tools/check-sources`.

## Designs

Each says which requirements it serves, and ends with the low-level designs it calls for.

| Document | Contents |
|---|---|
| [designs/build-and-harness.md](designs/build-and-harness.md) | The tree, the build, the Mach-O link, the test harness, admission of tests, the checks |
| [designs/libraries.md](designs/libraries.md) | What each library defines, the object model, bridging, constants, class clusters, classes by name, the kit interface |
| [designs/text.md](designs/text.md) | String storage, encodings, formats, Unicode's data, the seam over ICU |
| [designs/run-loop.md](designs/run-loop.md) | The loop and the wait set, the main queue, operations, processes, threads, notices |
| [designs/storage.md](designs/storage.md) | URLs, property lists, bundles, preferences, keyed archives |
| [designs/dynamic.md](designs/dynamic.md) | Key-value coding, observing, invocations and forwarding, undo |
| [designs/url-loading.md](designs/url-loading.md) | Sessions, protocols, the transport |

## Low-level designs

| Document | Contents |
|---|---|
| [lld/harness.md](lld/harness.md) | A test case, the lines a test executable reports, the runner, admission, fixtures |
| [lld/constants.md](lld/constants.md) | The compiler's constant objects: layouts, symbols, when they are usable, behaviour |
| [lld/instances.md](lld/instances.md) | An object in memory, knowing its class, making and ending it, allocators, numbers |
| [lld/nsobject.md](lld/nsobject.md) | Which build defines what of `NSObject`, unknown messages, the autorelease pool, the runtime's hooks |
| [lld/exceptions.md](lld/exceptions.md) | `NSException`, its way through C and C++, the uncaught handler, rules for our code |
| [lld/kit-interface.md](lld/kit-interface.md) | The C interface by which other kits define CoreFoundation types |
| [lld/string-storage.md](lld/string-storage.md) | The string classes made while running, equality, comparing and searching, wrong arguments |
| [lld/encodings.md](lld/encodings.md) | The seven encodings, byte-order marks, loss, sizes |
| [lld/unicode-tables.md](lld/unicode-tables.md) | The tables of characters' properties, the tool that makes them, case, normal forms, character sets, clusters |
| [lld/format-strings.md](lld/format-strings.md) | The format engine, descriptions, `NSLog` |
| [lld/hash-tables.md](lld/hash-tables.md) | How a collection holds its elements, the list, the table, weak references, enumeration, sorting, descriptions |
| [lld/attributed-runs.md](lld/attributed-runs.md) | The runs of an attributed string and what each change does to them |
| [lld/errors-and-notices.md](lld/errors-and-notices.md) | `NSError`, notification centers, assertions |
| [lld/run-loop.md](lld/run-loop.md) | Loops, modes, the order of a pass, timers, performs, descriptors |
| [lld/wait-set.md](lld/wait-set.md) | What a loop waits in on each system, and the main queue's handle |
| [lld/streams.md](lld/streams.md) | The states and events of a stream, memory, bound pairs, files, a program's own stream |
| [lld/urls.md](lld/urls.md) | A URL's text and parts, repairs, resolving, file URLs, resource values, bookmarks |
| [lld/property-lists.md](lld/property-lists.md) | The three readers and their checks, the two writers, mutability |
| [lld/files.md](lld/files.md) | Whole files, strings in files, `NSFileManager`, `NSFileHandle`, the trash, the search paths, `NSProcessInfo` |
| [lld/bundles.md](lld/bundles.md) | The record of a bundle, layouts, the choice of languages, resources, loading code, plug-ins |
| [lld/preferences.md](lld/preferences.md) | Domains and their files, writing without loss, the search list, conversions |
| [lld/locale-seam.md](lld/locale-seam.md) | What the seam over ICU offers, locales, comparing in steps, numbers in formats, words, transforms |
| [lld/calendars.md](lld/calendars.md) | Zone files, the two layers of a calendar, components, arithmetic, ranges, matching |
| [lld/forwarding.md](lld/forwarding.md) | Calls made and caught by a method's type encoding, `NSInvocation`, messages that no method answers, `NSProxy` |
| [lld/key-value.md](lld/key-value.md) | How a class has a key, paths, collections as properties, the class made for observing, the order of a change |
| [lld/operations.md](lld/operations.md) | How an operation's state is known, when a queue lets one run, progress and its tree |
| [lld/processes.md](lld/processes.md) | What a child inherits, and how its end is known |
| [lld/predicates.md](lld/predicates.md) | The grammar of formats, printing them, comparing, expressions |
| [lld/local-ports.md](lld/local-ports.md) | Message ports as Unix sockets: names, bytes, both ends |
| [lld/url-session.md](lld/url-session.md) | Tasks and loads, the order of a delegate's calls, redirects, challenges, downloads |
| [lld/transport.md](lld/transport.md) | libcurl behind an interface of ours: its thread, bodies, certificates, WebSocket frames, errors |
| [lld/keyed-archives.md](lld/keyed-archives.md) | The file, which class is named, a file that lies, secure coding, the keys of each class |
| [lld/formatters.md](lld/formatters.md) | Numbers and dates as texts and back, ISO 8601, byte counts, units and measurements, transforms |
| [lld/by-name.md](lld/by-name.md) | The table of what exists by name, its answers, how a class leaves it |
