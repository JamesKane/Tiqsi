<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Tiqsi

Foundation and CoreFoundation in Objective-C and C, from one source that is built twice: as ELF libraries on
`libobjc2` for FreeBSD programs, and as Mach-O libraries on an Apple-ABI runtime for unmodified macOS programs.
*Tiqsi* is Quechua for foundation.

Built are the object model, strings, data, collections, the run loop, files, preferences, locales, key-value coding and
observing, invocations, undo, operations, processes, predicates, regular expressions, JSON, message ports, URL loading, keyed archives and formatters. What else programs import exists by name ([docs/roadmap.md](docs/roadmap.md) has the order).
`tools/dev test` builds and tests what the system it runs on can. The documents:

| Document | Contents |
|---|---|
| [docs/README.md](docs/README.md) | The index and the rules for documents |
| [docs/roadmap.md](docs/roadmap.md) | The milestones, what ends each, and the designs each needs |
| [docs/requirements/overview.md](docs/requirements/overview.md) | What Tiqsi is, who uses it, its scope and the rules that bind every part |
| [docs/requirements/surface.md](docs/requirements/surface.md) | What programs ask of Foundation, CoreFoundation and the runtime, counted |
| [docs/requirements/binary-interface.md](docs/requirements/binary-interface.md) | The two builds, their libraries and symbols, bridging, the interface for other kits |
| [docs/requirements/oracle.md](docs/requirements/oracle.md) | A Mac as the oracle: the three configurations every test runs in |
| [docs/requirements/provenance.md](docs/requirements/provenance.md) | The licence, and what may and may not be consulted |
| [docs/requirements/build-and-test.md](docs/requirements/build-and-test.md) | Systems, toolchains, the build, tests, what is installed |

Tiqsi is used by [Otorongo](https://github.com/JamesKane/Otorongo), a Jaguar-style desktop for FreeBSD, and by
the macOS personality of [AbyssBSD](https://github.com/JamesKane/AbyssBSD). It depends on neither.

BSD-2-Clause ([LICENSE](LICENSE)). What it depends on is in [LICENSES.md](LICENSES.md).
