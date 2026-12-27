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
- Do not append progress notes, dated sections, plans of work, reviews or records of runs.
- A decision is written as a rule with its reason, in the document of the thing it governs.
- An open item goes in the last section of the document it belongs to.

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
  runtime, one line for each symbol ([surface §1](requirements/surface.md)). Made by `tools/imports/extract.py`.

## Designs

None yet. A design goes in `designs/`, and says which requirement each of its rules serves.
