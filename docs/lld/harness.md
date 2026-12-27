<!-- SPDX-License-Identifier: BSD-2-Clause -->

# The test harness

Status: partly built

What a test looks like, what a test executable says to its runner, and what the runner does. Details
[build and harness §4, §5](../designs/build-and-harness.md); serves [oracle](../requirements/oracle.md). All of it is
written.

## 1. The parts

| Part | Language | Is |
|---|---|---|
| `Tests/Harness/tq.h`, `tq.c` | C; the header adds `CAUGHT` and the pool of §2 in a `.m` file | What a test includes, and what each test executable links |
| `tools/run-tests` | Python 3, its standard library alone | The runner |
| `tools/dev` | POSIX shell | Builds, then calls the runner for each configuration ([build §2](../designs/build-and-harness.md)) |

`tq.c` uses the C library, and on a Mac `dyld`'s public functions. It includes no header of either library under test.

## 2. A case

```objc
#include "../Harness/tq.h"
#import <Foundation/Foundation.h>

TEST(length_counts_units, "-[NSString length]") {
    EXPECT_INT([@"hola" length], 4);
    EXPECT_INT([@"\U0001F600" length], 2);
}

TEST(constant_array_nested, "-[NSArray objectAtIndex:]", LEFT_OUT(TQ_ELF, NOT_LAID_OUT)) {
    ...
}
```

- The first argument is the case's name, and the second the method or function it is about. The executable's
  name, which is its folder in `Tests/`, stands before the case's: `strings.length_counts_units`. **This name is the
  case's identity** in reports and in `admitted.tsv`.
- `TEST` defines a function and a constructor that puts the case on a list. Cases run in the order of their file's
  name and their line.
- **`LEFT_OUT(configuration, reason)`** takes one of `SEAM`, `NOT_LAID_OUT` and `NO_SERVICE`, the three reasons of
  [oracle §5](../requirements/oracle.md). They are values of an enumeration, so a fourth does not compile. The case is
  compiled in every configuration, and reported as left out.
- In a `.m` file the body runs in an `@autoreleasepool`, so the runtime's own function and not a class of ours opens it.

### 2.1 What a case may state

| Macro | Compares |
|---|---|
| `EXPECT(condition)` | Truth |
| `EXPECT_INT(a, b)`, `EXPECT_UINT`, `EXPECT_PTR` | Values, and prints both |
| `EXPECT_REAL(a, b, tolerance)` | `double`; a tolerance of 0 asks for equality |
| `EXPECT_BYTES(a, na, b, nb)` | Memory; prints the first difference |
| `EXPECT_CSTR(a, b)` | C strings; either may be `NULL` |
| `REQUIRE(condition)` | Truth, and leaves the case if it is false |
| `CAUGHT(statement)` (Objective-C) | Is the object that the statement throws, or `nil` |

- An `EXPECT` that fails lets the case go on.
- **None takes an object to compare.** `EXPECT([a isEqual:b])` says which method decides. `CAUGHT` uses `@try` and
  `@catch (id)`, which are the runtime's, and hands the object to the case.
- `tq_note(format, …)` adds a line that is shown if the case fails.

### 2.2 What a case may ask

| Function | Answers |
|---|---|
| `tq_behaves_as()` | The major release of macOS whose behaviour is expected: the Mac's own in `oracle`, 15 in `macho` and `elf`. A difference between releases ([oracle §4](../requirements/oracle.md)) is a condition on it |
| `tq_scratch()` | A folder below `$TMPDIR` for this case alone, made when first asked for. The runner removes it |
| `tq_fixture(name, &length)` | The bytes of a file in `Tests/Fixtures/` |
| `tq_child(name, arguments, …)` | Starts this executable again to run a `CHILD(name)` function, and gives its process and pipes, for behaviour between processes |

`tq_child` uses `posix_spawn`: the child of a plain `fork` may not use Objective-C on a Mac.

## 3. What an executable says

It is called as `strings [--after case] [case …]`, or with `--list`. It writes lines to the descriptor that `TQ_REPORT`
names, and to standard output without one, so it can be run by hand. The fields are separated by tabs; a tab, a
newline and a backslash in a text are escaped with a backslash.

| Line | Fields |
|---|---|
| `begin` | case |
| `fail` | case, file and line, text |
| `note` | case, text |
| `end` | case, `pass`, `fail` or `left-out`, microseconds, the reason if left out |
| `done` | the number of cases |

- **Each line is one `write`, made before the next statement of the test runs.** So the line before a crash is always
  there.
- The descriptor is closed on `exec`, so that a process which a test starts does not hold the runner.
- What the test itself prints, `NSLog`'s lines among it, stays on standard output and error. The runner keeps it and
  shows it with a failure.

**In the `macho` configuration, after each case,** `tq.c` looks through the images of the process. If one is
`CoreFoundation` or `Foundation` below `/System/Library/Frameworks`, the case that has just run fails, and the text
names the image. So the call that loaded it is known, and not only that it happened.

## 4. What the runner does

1. It starts each executable once for its configuration and architecture, as many side by side as there are
   processors. An x86-64 one on Apple silicon runs under Rosetta.
2. **An executable that ends without `done` has crashed.** The case that had begun and not ended is failed, with the
   signal. The runner starts the executable again with `--after` that case. If none had begun, or the crash comes
   after the last case ended, the executable itself is a failure, and is not started again.
3. **A case that takes a second or more fails.** An executable that says nothing for ten seconds is killed (its first line
   has ten seconds whatever the setting, since a system may first translate a new executable), and is
   treated as in 2.
4. Each executable has an environment of the runner's making: `PATH`, `TMPDIR`, a `HOME` of its own, `TZ=UTC`,
   `LC_ALL=C`, and the settings of this document. Nothing of the caller's passes through.
5. It prints the failures, and one line for each configuration with the number of passed, failed, left-out and
   unadmitted cases. Its exit status is 0 only if none failed and none is unadmitted.
6. `tools/run-tests … strings.length_counts_units` runs one case and shows its output.

**A case that is admitted and does not run is a failure,** so no configuration lacks a case that another has. An
executable that does not link, because a symbol is not built, is reported as one failure for the executable.

## 5. Admission

`Tests/admitted.tsv` has three fields, sorted: the case, the instruction set, and the oldest major release of macOS on
which it passed.

- `tools/dev admit` runs `oracle`, and for each case that passes adds a line or lowers its release. It takes out the
  lines of cases that no longer exist.
- **In `macho` and `elf`, a case with no line for its instruction set is unadmitted,** and fails the run. An `elf` run
  on amd64 reads the lines of `x86_64`.
- `tools/dev test` on a Mac runs `oracle` first. A case that was changed after its admission, and is now wrong, fails
  there.
- **The subject `kit` is not built in `oracle`** and needs no admission ([oracle §1](../requirements/oracle.md)). Its folder has a
  file `no-oracle`, and the runner accepts one in no other folder.
- Every run ends with the number of cases whose release is above 15.

## 6. Fixtures

Not built, except `tq_fixture`. `Tests/Fixtures/<subject>/` holds the files, and `Tests/Fixtures/make/<subject>.m` the program that made them. It is
built in `oracle` only. `tools/dev fixtures <subject>` runs it, and writes beside the files a `made-by.tsv` with each
file's name and the release and instruction set of the Mac. No test run writes there.

## 7. How a test is built

| Configuration | Headers | Links |
|---|---|---|
| `oracle` | The SDK's | Apple's two frameworks |
| `macho` | Ours, and the SDK's plain ones for `libobjc` and `libSystem` | Our two libraries by their paths in the build directory, `libobjc`, `libSystem` |
| `elf` | Ours | Our two libraries, `libobjc2` |

**A header that ours lack is an error in `macho`, and is not taken from the SDK:** the compiler is told not to search
the SDK's frameworks (`-nostdlibinc`), and is given its `usr/include` alone.

`TQ_CONFIGURATION` is defined as `TQ_ORACLE`, `TQ_MACHO` or `TQ_ELF`, and `TQ_SUBJECT` as the executable's name. A test
uses the first only through `LEFT_OUT`.

## 8. The harness's own tests

`tools/test-harness` builds one executable with cases that pass, fail, crash, hang, take too long, start a child and are
left out, runs the runner on it, and compares what the runner prints. On a Mac one more case loads Apple's CoreFoundation
by `dlopen` and must fail in `macho`. Its limits on time are shorter than those of §4. It is part of `tools/dev test`, and is the one place where a failing case is right.

## 9. Open items

1. Whether Apple's Foundation can be given a home folder for a test, so that tests of preferences touch nothing of the
   person's, is for `preferences` (M6). `HOME` alone may not do it.
