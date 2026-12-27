<!-- SPDX-License-Identifier: BSD-2-Clause -->

# The build, the harness and the checks

Status: partly built

The comparison with the last release is not built.

How one source tree becomes two libraries in two builds, and how one test source runs against three. Serves
[build and test](../requirements/build-and-test.md) and [oracle](../requirements/oracle.md).

## 1. The tree

| Folder | Holds |
|---|---|
| `Sources/CoreFoundation/` | C, and the Objective-C classes that are CoreFoundation's ([libraries §2](libraries.md)) |
| `Sources/Foundation/` | Objective-C |
| `Sources/Platform/` | The seam over ICU ([locale-seam §1](../lld/locale-seam.md)) |
| `Sources/apache/`, `Sources/apsl/` | Adapted files, each kind in its own folder ([provenance §1](../requirements/provenance.md)) |
| `Headers/CoreFoundation/`, `Headers/Foundation/` | The public headers |
| `Headers/Kit/` | The interface for kits |
| `Tests/` | One folder for each subject; `Tests/Harness/`; `Tests/Fixtures/` with the programs that make them |
| `cmake/` | The install and its templates |
| `tools/` | The one command, the runner, and the checks; `tools/ci/` makes the FreeBSD jail and the Linux container |

## 2. The build

1. **CMake describes the build and Ninja runs it.** `tools/dev` is the one command: `tools/dev test` configures,
   builds, tests and checks everything this system can, and its exit status is the result.
2. **A configuration is a build directory:** `build/oracle-arm64`, `build/macho-x86_64`, `build/elf-amd64` and so
   on. No build directory serves two.
3. **In the build directory the Mach-O libraries are found by path.** Under the names that programs have in their load
   commands `dyld` would give Apple's own, so those names are set at the install.
4. **The Mach-O build targets macOS 15** whatever the Mac runs, so the compiler emits what it emits for the
   surveyed programs' system.
5. **The Mach-O libraries need no Mac to build.** Only `libobjc`'s and `libSystem`'s headers and stubs come from
   outside, by a path that is a setting: a Mac's SDK here, AbyssBSD's own there.
6. **`tools/dev freebsd <command>`** copies the tree to the FreeBSD jail and runs the command there. The host's
   name is a setting outside the repository.
7. **`tools/dev linux <command>`** does the same in a Linux container on the Mac, for a quick answer from the ELF
   build on aarch64. It does not stand in for FreeBSD.
8. **`tools/dev freebsd-vm <command>`** does the same in the FreeBSD aarch64 machine of `tools/ci/freebsd-vm.sh`, and starts
   it if it does not run.

## 3. The Mach-O link

Three needs of the binary interface are met by the linker alone, with no code and no runtime structure. A trial on
a Mac shows each on arm64 and x86-64. (The ELF link has one, for `CFSTR()`: [constants §3](../lld/constants.md).)

| Need | How |
|---|---|
| `___CFConstantStringClassReference` is a class | A linker alias of our constant string class's own symbol |
| `NSString` is found in Foundation and defined below it | Foundation re-exports CoreFoundation whole ([libraries §2](libraries.md)) |
| `NSObject` is found in CoreFoundation, and a program that names Foundation alone gets the runtime | Both re-export `libobjc` whole |

Apple's libraries re-export the same ones, as their load commands say.

## 4. The harness

1. **It is C, and reports through file descriptors.** It uses nothing of the library under test.
2. **One executable for each subject,** holding many cases. A case that crashes is reported as failed, and the
   runner starts the executable again at the case after it.
3. **A case states what it expects in C values.** A comparison of two objects is made by the case, through the
   method it is testing.
4. **A case that is left out of a configuration** says so in its declaration, with one of the three reasons of
   [oracle §5](../requirements/oracle.md). The runner knows no other reason.
5. **The runner fails a case that takes a second.**
6. **Each `macho` executable looks through its images after every case,** and fails the case if one is Apple's
   CoreFoundation or Foundation. So a library added later that loads them is found at once.

## 5. Admission

`Tests/admitted.tsv` has a line for each case and instruction set: the oldest release of macOS that it has passed
on in the `oracle` configuration. `tools/dev admit` writes it from a run. A case with no line fails in the other
configurations. A case whose release is newer than 15 is counted at the end of every run, so the debt is visible.

## 6. The checks

| Check | Compares |
|---|---|
| Exports | The symbols of each library with those that `tools/exports/claims.tsv` claims, from `imports/` or as public, each from its library; and with the list of the last release |
| Headers | Each public header compiled alone as C and as Objective-C. The tests, compiled against both sets of headers, check the declarations |
| Licences | The SPDX line of every file; the folder it is in; for an adapted file, its line in `LICENSES.md` |
| Links | The libraries that each of ours loads, with `LICENSES.md` |
| By name | The sources that `tools/by-name/table.tsv` makes, with those in the repository |
| Install | What is installed: no path of the tree in it, and programs that are built and run against it alone (§9) |

**A public symbol may be exported though no surveyed program imports it:** what is documented is used by some program that
the survey does not have. Its state in `claims.tsv` is `public`.

A milestone claims its symbols in `claims.tsv` as it builds them, each as built, by name or public, with the library that
programs import it from and the one that defines it. `tools/exports/claim` writes the lines from a Mach-O build. A symbol that is exported and neither claimed nor private to the
project is an error too.

## 7. Low-level designs

| LLD | Milestone | Why it needs one |
|---|---|---|
| `harness` | M1 | Every later test is written against its interface: the declaration of a case, the report's lines, restarting after a crash, how fixtures are found |

The build description and the checks need none: §2 and §6 are enough to write them from.

## 8. Open items

1. Which machine runs every change on a Mac is open ([oracle §8](../requirements/oracle.md)). Until it is settled,
   whoever makes the change runs `tools/dev test`.

## 9. The install

`cmake/install.cmake` says what is installed, and `tools/dev install FOLDER` does it. The contents are those of
[build and test §4](../requirements/build-and-test.md).

| | ELF | Mach-O |
|---|---|---|
| The build | The one that was tested | `build/macho-install`, for both instruction sets, with `libicucore` in place of ICU's own libraries, and the system's `libcurl` in place of a built one |
| Names | `libTiqsiFoundation.so.0`. Each library looks for the other beside itself | The paths, versions and compatibility versions that programs have in their load commands |
| For builds | `tiqsi-foundation.pc`, `tiqsi-corefoundation.pc`, a module map of CoreFoundation's C interface | A module map in each framework, and a text stub that `tapi` reads from the installed library |

- The libraries are stripped of what a debugger reads, which has the paths of the tree in it.
- **`tools/check-install` installs below the build directory** and builds a program in C and one in Objective-C there, with modules and without. On a Mac it runs them with
  `DYLD_FRAMEWORK_PATH`, since the names are those of Apple's own.
- Foundation has no strings or tables of its own that a file would hold.
