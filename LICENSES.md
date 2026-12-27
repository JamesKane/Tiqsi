# Licences of what Tiqsi uses

Tiqsi's own code is BSD-2-Clause ([LICENSE](LICENSE), [docs/requirements/provenance.md](docs/requirements/provenance.md)).
Every dependency is listed here **before** it is added.

In use:

| Dependency | Licence | For | How |
|---|---|---|---|
| libobjc2 (Objective-C runtime and blocks runtime), with robin-map at build time | MIT | the ELF build | dynamic link |
| libdispatch (swift-corelibs-libdispatch), with the blocks runtime that it brings | Apache-2.0; MIT for the blocks runtime | the main queue on the run loop ([wait-set §3](docs/lld/wait-set.md)), the ELF build | dynamic link |
| Apple's `libobjc` and `libSystem`, as installed on a Mac | proprietary system libraries | the Mach-O build's tests on a Mac ([oracle §2](docs/requirements/oracle.md)) | dynamic link; never shipped |
| Apple's Foundation and CoreFoundation, as installed on a Mac | proprietary system libraries | the oracle configuration of the tests only | dynamic link; never shipped, never linked with Tiqsi's libraries |
| Clang, `lld`, `compiler-rt`, `libunwind` | Apache-2.0 with LLVM Exception | all builds | toolchain |
| `libc++`, with `libc++abi` or `libcxxrt` | Apache-2.0 with LLVM Exception; BSD-2-Clause and MIT for `libcxxrt` | the tests of exceptions in C++, and `libobjc2`'s own need | dynamic link in the test executables |
| CMake, Ninja | BSD-3-Clause, Apache-2.0 | all builds ([build-and-test §3](docs/requirements/build-and-test.md)) | build tools; never shipped |
| QEMU, as installed on a developer's Mac | GPL-2.0 | runs the FreeBSD aarch64 test machine ([build-and-test §1](docs/requirements/build-and-test.md)) | a separate program that nothing is built from, linked with or shipped with; its sources are not consulted |
| The Unicode Character Database 17.0, and its test files | Unicode License v3 | the tables of characters' properties ([unicode-tables §2](docs/lld/unicode-tables.md)), and fixtures of the tests | `Sources/unicode/TqUnicodeData.c` is generated from it, and carries its notice |
| `Sources/apache/CFLocaleIdentifier.c`, from swift-corelibs-foundation's file of that name | Apache-2.0 with the Swift Runtime Library Exception | the names of locales and their canonical forms ([locale-seam §2](docs/lld/locale-seam.md)) | compiled in; the file keeps its notice and says what is changed |
| ICU 76 | Unicode License v3 | collation, locales, calendars, formatters, regular expressions ([text §5](docs/designs/text.md)) | dynamic link: the system's package natively, `libicucore` for macOS programs, as the install links it. On a Mac the tests use one that `tools/ci/icu-mac.sh` builds |
| libffi | MIT | calls and forwarded messages ([forwarding §1](docs/lld/forwarding.md)) | dynamic link: the system's package natively, and for macOS programs the `libffi` that macOS has in its public SDK, which the personality supplies |
| libcurl | curl licence (MIT-style) | the transport of `NSURLSession` ([transport](docs/lld/transport.md)) | dynamic link: the system's package natively; for macOS programs the `libcurl` that macOS has in its public SDK, which the personality supplies, opened when it is first used. On a Mac the tests use one that `tools/ci/curl-mac.sh` builds |
| OpenSSL 3 | Apache-2.0 | TLS in the tests' own server; behind the libcurl of the tests on a Mac | dynamic link in the test executables: the system's natively, and on a Mac one that `tools/ci/curl-mac.sh` builds. Our libraries do not name it |

Candidates, each with what is still to settle:

| Candidate | Licence | For | Decision |
|---|---|---|---|
| The C CoreFoundation inside swift-corelibs-foundation, as a source | Apache-2.0 | parts of CoreFoundation | a check file by file ([provenance §5](docs/requirements/provenance.md)); each file used is listed here by path |
| Apple's published CoreFoundation, as a source | APSL-2.0 | parts of CoreFoundation that swift-corelibs-foundation lacks | a check file by file ([provenance §5](docs/requirements/provenance.md)); each file used is listed here by path and stays APSL |
| Cocotron's Foundation, as a source | MIT | parts of Foundation | a check file by file ([provenance §5](docs/requirements/provenance.md)); each file used is listed here by path |

Rejected: the GPL in every version that is not the LGPL, and other licences that bind the work they are combined
with. Not used: an LGPL library linked statically or vendored; GNUstep's sources as a reference for our own code;
Apple's SDK headers as a source for our own.
