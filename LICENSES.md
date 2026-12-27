# Licences of what Tiqsi uses

Tiqsi's own code is BSD-2-Clause ([LICENSE](LICENSE), [docs/requirements/provenance.md](docs/requirements/provenance.md)).
Every dependency is listed here **before** it is added.

In use:

| Dependency | Licence | For | How |
|---|---|---|---|
| libobjc2 (Objective-C runtime and blocks runtime), with robin-map at build time | MIT | the ELF build | dynamic link |
| Apple's `libobjc` and `libSystem`, as installed on a Mac | proprietary system libraries | the Mach-O build's tests on a Mac ([oracle §2](docs/requirements/oracle.md)) | dynamic link; never shipped |
| Apple's Foundation and CoreFoundation, as installed on a Mac | proprietary system libraries | the oracle configuration of the tests only | dynamic link; never shipped, never linked with Tiqsi's libraries |
| Clang, `lld`, `compiler-rt`, `libunwind` | Apache-2.0 with LLVM Exception | all builds | toolchain |
| `libc++`, with `libc++abi` or `libcxxrt` | Apache-2.0 with LLVM Exception; BSD-2-Clause and MIT for `libcxxrt` | the tests of exceptions in C++, and `libobjc2`'s own need | dynamic link in the test executables |
| CMake, Ninja | BSD-3-Clause, Apache-2.0 | all builds ([build-and-test §3](docs/requirements/build-and-test.md)) | build tools; never shipped |
| QEMU, as installed on a developer's Mac | GPL-2.0 | runs the FreeBSD aarch64 test machine ([build-and-test §1](docs/requirements/build-and-test.md)) | a separate program that nothing is built from, linked with or shipped with; its sources are not consulted |

Candidates, each with what is still to settle:

| Candidate | Licence | For | Decision |
|---|---|---|---|
| libdispatch (swift-corelibs-libdispatch) | Apache-2.0 | the main queue on the run loop, operation queues, the ELF build | none: listed when added |
| ICU | Unicode License v3 | collation, locales, calendars, formatters, regular expressions | [surface §7](docs/requirements/surface.md) |
| libffi | MIT | `NSInvocation` and message forwarding | [binary-interface §9](docs/requirements/binary-interface.md) |
| libcurl | curl licence (MIT-style) | `NSURLSession` | [surface §7](docs/requirements/surface.md) |
| The C CoreFoundation inside swift-corelibs-foundation, as a source | Apache-2.0 | parts of CoreFoundation | a check file by file ([provenance §5](docs/requirements/provenance.md)); each file used is listed here by path |
| Apple's published CoreFoundation, as a source | APSL-2.0 | parts of CoreFoundation that swift-corelibs-foundation lacks | a check file by file ([provenance §5](docs/requirements/provenance.md)); each file used is listed here by path and stays APSL |
| Cocotron's Foundation, as a source | MIT | parts of Foundation | a check file by file ([provenance §5](docs/requirements/provenance.md)); each file used is listed here by path |

Rejected: the GPL in every version that is not the LGPL, and other licences that bind the work they are combined
with. Not used: an LGPL library linked statically or vendored; GNUstep's sources as a reference for our own code;
Apple's SDK headers as a source for our own.
