<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Systems, the build and the tests

Status: requirement

Where Tiqsi is built and run, what the build must be able to do, and what is installed.

## 1. Systems

| System | Role | Builds | Test configurations ([oracle §2](oracle.md)) |
|---|---|---|---|
| A Mac | **The development system and the oracle** | Mach-O, for x86-64 and arm64 | `oracle`, `macho` |
| FreeBSD 15 | The reference for the ELF build, and what ships | ELF, for amd64 and aarch64 | `elf` |
| Linux | A development host | ELF | `elf` |
| AbyssBSD | Runs FreeBSD's ELF binaries unchanged, and the Mach-O build inside its personality | Built by AbyssBSD's own tools | The personality's own |

- **Green means green on a Mac and on FreeBSD.** Linux is a convenience and is kept green too.
- What only one system has is behind the platform seam ([binary interface §8](binary-interface.md)).
- **FreeBSD on amd64 is checked in a jail of Tiqsi's own,** on the build host that Otorongo uses, reached over SSH. A
  jail of our own keeps the two projects' packages apart. The host's name is not in the repository.
- **FreeBSD on aarch64 is checked in a virtual machine on an Apple-silicon Mac,** which `tools/ci/freebsd-vm.sh` makes from
  FreeBSD's own image and which answers on the loopback interface alone.

## 2. Toolchains

- **Clang, on every system.** On a Mac it is the one Xcode's command line tools install. On FreeBSD and Linux it
  is the system's or the ports', with `libobjc2` and its runtime interface selected.
- **C11 and Objective-C 2,** with automatic reference counting where a file's header says so.
- No compiler extension that only one of the three toolchains has, outside the one header of
  [binary interface §1](binary-interface.md).
- Warnings are errors in our own code.
- The ELF build needs no Mac, and the Mach-O build's tests need one. Building Mach-O libraries off a Mac, as
  AbyssBSD does for its bundle, must stay possible: the build names no tool that only a Mac has, except to run
  the `oracle` configuration.

## 3. The build

**CMake describes the build and Ninja runs it,** because they build Objective-C on all three systems and make
frameworks on a Mac. BSD `make` is not on a Mac, and a Swift package has no Objective-C runtime to target off one.
One description builds everything, on each system:

1. **Both libraries, in the build that system makes,** with CoreFoundation first and never the other way round.
2. **The tests, once for each configuration** the system can run, from one source.
3. **A check of the exports:** every symbol in [`imports/`](imports/) that a built tier claims is exported from
   the right library ([binary interface §3](binary-interface.md)), and no symbol disappears between releases.
4. **A check of the headers:** each compiles alone, as C and as Objective-C, and the test source compiles against
   Apple's SDK and against ours.
5. **A check of licences:** the SPDX line in every file.
6. **An install** into a prefix (§4).

A build writes only below its build directory. One command builds and tests everything the system can, and its
exit status is the result.

## 4. What is installed

| | ELF | Mach-O |
|---|---|---|
| Libraries | Two shared libraries with versioned names, in the library folder of the prefix | `CoreFoundation.framework` and `Foundation.framework` |
| Headers | `CoreFoundation/` and `Foundation/`, so that `#import <Foundation/Foundation.h>` is the same line in every program | Inside each framework |
| For builds | `pkg-config` files, and a module map so that Swift code can import CoreFoundation's C interface | A text stub of each framework's exports, for linking without the library |
| Resources | Foundation's own strings and tables, found through `NSBundle` and never by a path into the build directory | Inside each framework |

- **Nothing is linked statically into a program.** The libraries are shared, because two copies of a class in
  one process are two classes.
- An installed library names no path into the build directory or the toolchain.
- FreeBSD's port and package are made from the install; AbyssBSD's bundle takes the frameworks.

## 5. Tests and temporary files

- Every test runs in a fraction of a second; none takes a second ([overview §4](overview.md)).
- Tests and tools write below `$TMPDIR`, and builds below `build/`. Nothing names `/tmp`.
- A benchmark is not a test. It is run by its own command, and its figures are not committed as documents.

## 6. Open items

1. **How AbyssBSD's build takes the source** for its Mach-O bundle: by this build with a cross toolchain, or by
   compiling the file lists with its own tools.
