<!-- SPDX-License-Identifier: BSD-2-Clause -->

# The oracle

Status: requirement

Apple's sources are not consulted ([provenance](provenance.md)), so what is right is learned from a Mac. This
document says how.

## 1. The rule

**A Mac is the oracle. Every statement about Foundation's behaviour is a test that passes on Apple's
Foundation.** A test is written first against Apple's, and is admitted only when it passes there. Then it is the
requirement for ours.

**One subject has no oracle: the interface for kits** ([binary interface §6](binary-interface.md)), which is ours alone and
which no Mac has. Its tests run in `macho` and `elf`. No other subject may do so.

So the work is done on a Mac: it is the one system where all three configurations of §2 run side by side.

## 2. Three configurations

One test source is built three times:

| Configuration | Libraries under test | Runtime | Where | What it shows |
|---|---|---|---|---|
| `oracle` | Apple's Foundation and CoreFoundation, with Apple's SDK headers | Apple's | A Mac | That the test is right |
| `macho` | Tiqsi's Mach-O build, with Tiqsi's headers | Apple's `libobjc` and `libSystem` | A Mac | That ours behaves as Apple's on the Apple ABI |
| `elf` | Tiqsi's ELF build, with Tiqsi's headers | `libobjc2` | FreeBSD; Linux as a development host | That ours behaves the same natively |

1. **A test uses only public API** that both sets of headers declare. It includes no private header of ours, so
   it cannot pass by knowing how ours is made.
2. **A `macho` process holds no Foundation or CoreFoundation of Apple's.** It links Tiqsi's libraries by their own
   paths, `libobjc` and `libSystem`, and nothing that loads Apple's frameworks. A test fails if an image of
   Apple's CoreFoundation is in its process.
3. **The `macho` configuration is the Mach-O build of [binary interface §1](binary-interface.md),** run before
   the personality has a runtime of its own. What passes there has run on an Apple-ABI runtime.
4. **Green means green in all three.** A test that cannot run in one configuration says why in its source, by
   one of the reasons of §5.

## 3. What a test is

- **The harness is ours and needs only C.** It cannot use XCTest, which stands on Foundation, nor anything of the
  library under test to report a result.
- **A test states one behaviour** and names the documented method or function it is about.
- **A test runs in a fraction of a second,** without a network, and writes only below `$TMPDIR`.
- **Where Apple's documentation and the oracle disagree, the oracle is right.** The test's comment says what the
  documentation claims.
- **A behaviour the documentation leaves open** (the order of a dictionary's keys, the text of a `description`,
  a hash value) is tested only when a surveyed program depends on it. The test names the program.

## 4. Releases

- **The target is the last release of macOS 15,** on x86-64 and arm64.
- **Every `oracle` run records the release and instruction set of its Mac.** A test admitted on a newer release
  is marked so until it has passed on macOS 15.
- **Where releases differ, macOS 15 is right.** The test carries the difference as a condition on the oracle's
  release, and ours behaves as 15.
- An x86-64 test runs on an Apple-silicon Mac under Rosetta. That is an oracle for Foundation's behaviour and
  not for the processor's.

## 5. Reasons a test is left out of a configuration

| Reason | Example |
|---|---|
| The platform seam differs by design ([binary interface §8](binary-interface.md)) | The folder of preferences |
| The compiler lays out no such constant in that build | Constant arrays on `libobjc2` |
| The service does not exist there | Distributed notifications without a session |

No other reason is accepted. "Not yet built" is a failing test, not a test left out.

## 6. Fixtures

Bytes that Apple's Foundation wrote are test data: binary and XML property lists, keyed archives, JSON, strings
files, the bytes of a string in each encoding. A fixture is made by a program in the repository that runs in the
`oracle` configuration, from input of our own, and is stored with the release that wrote it. Ours must read
every fixture, and write bytes that Apple's reads back as equal. Where a surveyed program needs the bytes
themselves to match, the test says so.

Nothing of Apple's is stored: no file from a Mac's system folders, no nib of an application, no header.

## 7. Probes

A probe is a small program that asks the oracle one question whose answer no document gives, and prints it. Its
answer becomes a test or a fixture. A probe that was not turned into one is deleted, and its output is not kept
as a document. What a probe may look at is in [provenance §4](provenance.md).

## 8. Open items

1. **The `macho` configuration runs** on macOS 27, on arm64 and on x86-64 under Rosetta, and holds no image of Apple's
   CoreFoundation. What the tests do not yet use is shown by a trial with a few classes of our own, which covers exceptions, weak references, threads,
   libdispatch's global queues, the C locale and time functions, `getpwuid` and `getaddrinfo`. Another part of
   `libSystem` may still load CoreFoundation on demand, and other system libraries do: the system's `libcurl` links
   it. The check of §2 item 2 runs in every test for that reason.
2. **No Mac with macOS 15 is named** for either instruction set. The survey behind [surface](surface.md) ran on
   macOS 27 on Apple silicon. Until one is, tests are admitted on the newer release and marked (§4).
3. **Continuous checking on a Mac.** Which machine runs the `oracle` and `macho` configurations for every change
   is not decided.
4. **Whole programs as an oracle.** A surveyed game that starts on Tiqsi's Mach-O build on a Mac, in place of
   Apple's frameworks, would test far more than the tests do. It needs every framework the game links to be
   Tiqsi's or absent, which no surveyed program allows today.
