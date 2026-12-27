<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Tiqsi: milestones

Status: requirement

The order in which Tiqsi is built, what ends each milestone, and which designs each one needs. What is built is
said by the `Status:` line of each design, not here.

## 1. Rules

1. **A milestone ends when its exit holds,** in all three configurations ([oracle §2](requirements/oracle.md)) and
   on both instruction sets where a machine exists for them. Its exit is something that runs, not a list of
   written code.
2. **A high-level design (HLD) exists before the work it governs.** It is in `designs/`. It fixes what other parts
   rely on: divisions, invariants, seams. It leaves the inside of a part open, and its section "Low-level designs"
   names each part that needs one.
3. **A low-level design (LLD) is written when its milestone starts, and not before.** It is in `lld/`, under the
   name given here. By then the milestones below it are built, so it describes real interfaces. It comes before
   the code it governs, and says for each source file whether it is adapted, and from where, or written
   ([provenance §5](requirements/provenance.md)).
4. **What needs an LLD:** a layout or format that cannot change later; an algorithm with several workable forms;
   code that two milestones build on; code for one instruction set or one system. What has none of these goes from
   the public documentation and its tests straight to code.
5. **A test and the code that passes it arrive in one commit,** the test admitted on the oracle first.
6. **An LLD that shows its HLD to be wrong changes the HLD** in the same commit.

## 2. The milestones

| | Milestone | Needs | HLD | LLDs, written when it starts |
|---|---|---|---|---|
| M1 | Three configurations | | [build and harness](designs/build-and-harness.md), [libraries](designs/libraries.md) | `harness`, `constants` |
| M2 | The object model | M1 | [libraries](designs/libraries.md) | `instances`, `nsobject`, `exceptions`, `kit-interface` |
| M3 | Strings and data | M2 | [text](designs/text.md) | `string-storage`, `encodings`, `unicode-tables`, `format-strings` |
| M4 | Collections, errors, notices | M3 | [libraries §7](designs/libraries.md), [run loop §8](designs/run-loop.md) | `hash-tables`, `attributed-runs` |
| M5 | Threads and the run loop | M4 | [run loop](designs/run-loop.md) | `run-loop`, `wait-set`, `streams` |
| M6 | Files, property lists, bundles, preferences | M4 | [storage](designs/storage.md) | `urls`, `property-lists`, `bundles`, `preferences` |
| M7 | Locales and calendars; tier 1 complete | M5, M6 | [text §5](designs/text.md), [libraries §8](designs/libraries.md) | `locale-seam`, `calendars`, `by-name` |
| M8 | Keys, observing, forwarding | M5 | [dynamic](designs/dynamic.md) | `key-value`, `forwarding` |
| M9 | Tier 2 without the network | M7, M8 | [run loop §6, §7](designs/run-loop.md) | `operations`, `processes`, `predicates`, `local-ports` |
| M10 | URL loading; tier 2 complete | M9 | [URL loading](designs/url-loading.md) | `url-session`, `transport` |
| M11 | Archives and formatters | M7, M8 | [storage §6](designs/storage.md), [text §6](designs/text.md) | `keyed-archives`, `formatters` |
| M12 | Session services | M5, M6 | Not written (§4) | `session-notices`, `apple-events` |

M5 and M6 do not need each other, except for streams on files, which the later of the two adds. Nor do M7 and M8
need each other, nor M10, M11 and M12. Each such group may be built side by side.

**The order departs from the tiers of [surface §4](requirements/surface.md) in two places:**

- **Key-value coding and observing (tier 3) come before tier 2.** `NSPredicate` reads its values by key path, and
  `NSOperationQueue` learns from observed keys that a program's own `NSOperation` has finished.
- **The classes that exist by name (tier 4) come with tier 1.** A program does not start without a class it
  links, even one it never calls. Without them no surveyed program starts, however much of tier 1 works.

## 3. Contents and exits

### 3.1 M1: Three configurations

The build, the harness, the checks, a FreeBSD host, and the thinnest slice through all of it: `NSObject`, a string
class with constant strings, `CFRetain`, `CFRelease`, `CFGetTypeID`, `CFStringGetLength`. Beside it, the two lists
the later milestones are ordered by: the selectors the surveyed programs name
([surface §7](requirements/surface.md)), and the check of each source file by its licence header
([provenance §5](requirements/provenance.md)).

**Exit.** One command on a Mac, and the same command on FreeBSD, builds and tests everything that system can. One
test source that takes the length of `@"hola"` and of a longer constant string passes in `oracle`, `macho` and
`elf`. The `macho` test shows that no image of Apple's CoreFoundation is loaded. A wrong export, header or licence
line fails the command.

### 3.2 M2: The object model

CoreFoundation's base and allocators, type registration, both libraries' share of `NSObject`, `NSAutoreleasePool`,
`NSException`, `NSNull`, `NSValue`, `NSNumber` with `CFNumber` and `CFBoolean`, the constant numbers, and the
interface for kits.

**Exit.** A kit written in C registers a type, and its instance is retained by `retain` and released by
`CFRelease`. A program's subclass of `NSNumber` is accepted by `CFNumberGetValue`. An `NSException` crosses frames
of C and of C++ on FreeBSD and on a Mac. From here Otorongo can try `CoreGraphics` on the kit interface.

### 3.3 M3: Strings and data

`NSString`, `NSMutableString` and `CFString` with encodings, comparison, searching and formats; `NSCharacterSet`;
`NSData`; `NSDate` and `CFDate` as points in time; `NSUUID` and `CFUUID`; `NSLog`.

**Exit.** Every `CFString`, `CFData`, `CFDate`, `CFCharacterSet` and `CFUUID` symbol of `imports/` is exported and
tested, except those that return a collection (M4) or need a locale's data (M7, and `CFDateFormatter` in M11). A program's `NSString` subclass with only `length` and `characterAtIndex:` passes the same tests as our own strings.
Unicode's published normalisation and segmentation tests pass.

### 3.4 M4: Collections, errors, notices

Arrays, dictionaries, sets, ordered sets, index sets, index paths, `NSMapTable`; the constant array and
dictionary; fast enumeration, sorting, descriptions; `NSError` and `CFError`; attributed strings;
`NSAssertionHandler`; `NSNotificationCenter` and the local `CFNotificationCenter`.

**Exit.** Every class and symbol of these groups in `imports/` is exported and tested. CoreFoundation's
collections work with callbacks of the program's own and with none. A program's subclass of each cluster passes
the cluster's tests.

### 3.5 M5: Threads and the run loop

`NSThread` and the locks; `CFRunLoop` and `NSRunLoop` with timers, sources and observers; the main queue;
`performSelector:` on a thread and after a delay; `CFReadStream` and `NSInputStream` over memory and bound pairs.

**Exit.** The three behaviours of [surface §3](requirements/surface.md) item 6 are tests: a run loop run from inside
a notification that never returns, a loop of the program's own in `main`, and `dispatch_async` to the main queue
arriving in both.

### 3.6 M6: Files, property lists, bundles, preferences

`NSURL` and `CFURL`; streams on files; property lists in three forms; strings files; `NSFileManager`, `NSFileHandle`;
`NSBundle` and `CFBundle`; `NSUserDefaults` and `CFPreferences`; `NSProcessInfo`; the search paths.

**Exit.** Ours reads every property-list fixture that Apple's wrote, and Apple's reads ours as equal. A bundle
with localised resources and a loadable plug-in answers alike in all three configurations. A preference written by
one process is read by the next.

### 3.7 M7: Locales and calendars; tier 1 complete

`NSLocale`, `NSTimeZone`, `NSCalendar`, collation and locale-aware comparison; what tier 1 still lacks; and every
later class and function by name.

**Exit.** **Every symbol of `foundation.tsv` and `corefoundation.tsv`, except those of the Swift interface, is
exported from the library that the programs import it from,** built or by name. The install of
[build and test §4](requirements/build-and-test.md) works on both systems. This is the first release, and
[binary interface §7](requirements/binary-interface.md) holds from it on.

### 3.8 M8: Keys, observing, forwarding

Key-value coding and observing, `NSSortDescriptor`, `NSValueTransformer`, `NSMethodSignature`, `NSInvocation`,
message forwarding, `NSUndoManager`.

**Exit.** A property observed on a program's own class reports its changes, also when the program has exchanged the
setter's implementation. An invocation with structures and floating-point arguments calls correctly on both
instruction sets in both builds. Otorongo's tests of `OtoUndo` pass against `NSUndoManager` where the oracle
agrees. With M7, this is the Foundation that Otorongo's AppKit starts on.

### 3.9 M9: Tier 2 without the network

`NSOperation`, `NSOperationQueue`, `NSProgress`, `NSTask`, `NSPipe`, `NSJSONSerialization`, `NSPredicate`,
`NSScanner`, `NSRegularExpression`, `NSHost`, `CFMessagePort`, `CFMachPort`, `CFUserNotification`, `CFPlugIn`.

**Exit.** Each class of [surface §4.2](requirements/surface.md) outside the URL group is built and no longer by
name, or the platform seam says it is absent there.

### 3.10 M10: URL loading

`NSURLSession` with data, download, upload and WebSocket tasks; requests, responses, credentials, `NSURLProtocol`,
`NSURLConnection`, `NSURLComponents`.

**Exit.** Against a server inside the test on the loopback interface: redirects, authentication, cancelling, a
download to a file, a WebSocket exchange and a refused certificate behave as Apple's. A program's `NSURLProtocol`
answers a request with no socket opened.

### 3.11 M11: Archives and formatters

`NSKeyedArchiver`, `NSKeyedUnarchiver` and `NSCoding` throughout; `NSNumberFormatter`, `NSDateFormatter`
with `CFDateFormatter`, `NSISO8601DateFormatter`, `NSByteCountFormatter`, `NSMeasurementFormatter` and its units; `NSAffineTransform`.

**Exit.** Archives that Apple's wrote are read, and ours are read by Apple's, with classes of the test's own among
their objects. The formatters pass their tests in the locales that the tests name.

### 3.12 M12: Session services

`NSDistributedNotificationCenter`, `NSAppleEventManager`, `NSAppleEventDescriptor`, and the parts of tier 4 that a
service then stands behind.

**Exit.** Two processes exchange a distributed notification through Otorongo's `notifyd` on FreeBSD. Without a
session the same classes work inside the process.

## 4. The design that is not written

**Session services** (M12) have no HLD, because two things it stands on are not settled: what
`NSAppleEventManager` does natively ([surface §7](requirements/surface.md)), and the personality's bootstrap
server. M12 starts with that HLD. Nothing before M12 depends on it.

## 5. Decisions for the owner

Each has a recommendation, which the designs assume. A different answer changes the design named.

| Decision | Before | Recommendation | Why |
|---|---|---|---|
| Introspection of Apple's classes ([provenance §6](requirements/provenance.md)) | M3 | Keep it forbidden | A subclass that logs its own calls shows which primitives are called, through public API alone |
| Public functions that no surveyed program imports ([instances §8](lld/instances.md)) | M3 | Export them, each marked as such in `claims.tsv` | A kit in C needs `CFAllocatorAllocate` and `CFGetAllocator`, and a native program `NSInvalidArgumentException` |
| Unicode's data ([surface §7](requirements/surface.md)) | M3 | Tables of our own for what no locale changes; ICU, linked dynamically, for the rest | [text §5](designs/text.md) |
| A Mac with macOS 15 for each instruction set ([oracle §8](requirements/oracle.md)) | M7 | Find them before the first release | Tests admitted on a newer release stay marked until then, and a release fixes behaviour |
| The project's and the libraries' names ([overview §7](requirements/overview.md)) | M7 | Keep Tiqsi | An ELF library's name cannot change after a release |
| Calls for `NSInvocation` ([binary interface §10](requirements/binary-interface.md)) | M8 | libffi | [dynamic §4](designs/dynamic.md) |
| The transport of `NSURLSession` ([surface §7](requirements/surface.md)) | M10 | libcurl, linked dynamically | [URL loading §3](designs/url-loading.md) |

## 6. Risks, by the milestone that settles them

| Risk | Settled in | If it fails |
|---|---|---|
| Something in `libSystem` loads Apple's CoreFoundation into a `macho` process ([oracle §8](requirements/oracle.md)) | M1 for the base, and again wherever a library is added | That library is replaced by a build of our own |
| `libobjc2` ends the process at a C++ exception after a `@finally`, or in a handler ([exceptions §2](lld/exceptions.md)) | M2 | A fix to `libobjc2`, offered upstream |
| Two CoreFoundations in one native process with Swift's ([binary interface §10](requirements/binary-interface.md)) | M2 | Otorongo's Swift kits stop importing the toolchain's Foundation |
| `libdispatch`'s main-queue interface on FreeBSD | M5 | A block that wakes the loop, queued by us, takes its place |
| Observing and exchanged method implementations on one class | M8 | None is known; this is why `key-value` has an LLD |
| Unicode data of another version than macOS 15's | M7, M11 | Tests name the difference, and state structure and not text |
