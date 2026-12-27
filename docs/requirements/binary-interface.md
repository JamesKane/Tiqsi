<!-- SPDX-License-Identifier: BSD-2-Clause -->

# The binary interface

Status: requirement

What the two builds are, what each must export, which layouts are fixed from outside, and what the libraries
offer the kits beside them.

## 1. Two builds of one source

| | ELF | Mach-O |
|---|---|---|
| For | Programs written for Otorongo and FreeBSD | Unmodified macOS programs, which were compiled for Apple's interface |
| Runtime | `libobjc2`, from FreeBSD's ports | The personality's `libobjc`; on a Mac, Apple's ([oracle §2](oracle.md)) |
| Blocks | The blocks runtime `libobjc2` is built with | `libSystem` |
| C library | FreeBSD's `libc`; glibc on a Linux development host | `libSystem` |
| Instruction sets | amd64, aarch64 | x86-64, arm64 |

**The source assumes neither.** A difference between the builds is in one header, and no other file names a
runtime or an object format.

## 2. The libraries

| | ELF | Mach-O |
|---|---|---|
| CoreFoundation | A shared library with a versioned name | `CoreFoundation.framework`, with the install name and compatibility version that Apple's has |
| Foundation | A shared library with a versioned name, which needs CoreFoundation | `Foundation.framework`, the same |

The install names and versions of the Mach-O build are the ones in the load commands of the surveyed programs.
Programs name them, so they are not ours to choose.

## 3. Where a symbol is exported

A Mach-O program binds each symbol to the library it was linked from. So **the Mach-O build exports every symbol
from the library that the programs import it from** ([surface §1](surface.md), the lists in `imports/`):

- The bridged classes are CoreFoundation's: `NSArray`, `NSDictionary`, `NSSet`, `NSOrderedSet`, `NSData`,
  `NSDate`, `NSURL`, `NSLocale`, `NSTimeZone`, `NSCalendar`, `NSNull`, their mutable forms, and with them
  `NSException`, `NSInvocation`, `NSRunLoop`, `NSTimer`, `NSUserDefaults`, `NSInputStream`, `NSConstantArray` and
  `NSConstantDictionary`. Their code is Objective-C, in the library that is otherwise C.
- `NSString`, `NSNumber`, `NSValue`, `NSError` and the rest are exported from Foundation. Those that are bridged are
  defined in CoreFoundation and re-exported ([libraries §2](../designs/libraries.md)).
- `NSObject` is imported from `libobjc` by every program, and from CoreFoundation by two of the older games. In
  the personality it is reachable under both names.
- `___CFConstantStringClassReference` and the exception type of `NSException` are CoreFoundation's.

The ELF build has no such binding. It defines each class in the same library as the Mach-O build does, so that one
source serves both.

## 4. Layouts the compiler fixes

Each build's compiler lays out constant objects in the program's own data, with a reference to a class that the
libraries supply:

| Constant | ELF, on `libobjc2` | Mach-O |
|---|---|---|
| Strings | The constant string class of the runtime's interface; an ASCII string of up to eight characters is packed into the pointer itself, with a class that is registered with the runtime. `CFSTR()` uses CoreFoundation's layout, as on Mach-O | `___CFConstantStringClassReference`, with CoreFoundation's string layout |
| Integer, float and double numbers | Not laid out by the compiler | `NSConstantIntegerNumber`, `NSConstantFloatNumber`, `NSConstantDoubleNumber` |
| Arrays and dictionaries | Not laid out by the compiler | `NSConstantArray`, `NSConstantDictionary` |

The libraries supply the class for each layout in each build. Such an object is never freed and never changed,
is equal to an ordinary object of the same value, and passes every CoreFoundation function. **These classes are
part of the binary interface and never change shape.**

## 5. Toll-free bridging

`NSString` and `CFStringRef` are one object, and so are the other bridged pairs: arrays, dictionaries, sets,
data, dates, numbers, URLs, locales, time zones, calendars, character sets, attributed strings, run-loop timers,
streams and errors. So:

1. **Every CoreFoundation object begins as an Objective-C object does,** and answers `retain`, `release`, `hash`,
   `isEqual:` and `description`.
2. **A CoreFoundation function accepts an instance of a program's own subclass** of the bridged class, and reaches
   it by its methods.
3. **A method of the bridged class works on an object that CoreFoundation made.**
4. `CFRetain` and `retain` keep one count, and so do `CFRelease` and `release`.
5. The two libraries are designed and versioned as one.

## 6. The interface for other kits

`CoreGraphics`, `CoreText` and other kits define CoreFoundation types of their own: programs call `CFRetain`,
`CFRelease` and `CFEqual` on a `CGImageRef`, keep a `CGColorRef` in an `NSArray`, and pass a `CTFontRef` where an
`NSFont` is expected. So CoreFoundation has **a C interface, for kits and not for programs, that**

1. registers a type, with its name and its functions for finalising, comparing, hashing and describing;
2. allocates an instance of it that begins as §5 requires, with room for the kit's own fields;
3. optionally names an Objective-C class as the type's face, so that a kit's class and its CoreFoundation type
   are one object, as `NSFont` and `CTFontRef` are.

The interface is callable from C and from Swift through a C header, with no Objective-C at the call site: Swift
on FreeBSD cannot call Objective-C. It is versioned with the libraries and held to §7.

## 7. Stability

1. **A program built against one release runs on every later one.** No exported symbol is removed or changes
   meaning, and no public structure, enumeration value or constant string changes.
2. **A class may gain fields and methods.** Both runtimes place a subclass's fields after the superclass's at
   load time, so no public class declares its fields in a header.
3. **A class that programs subclass keeps its primitive methods.** What a later release adds is built on them and
   does not require a new override.
4. An ELF library's version name changes only when rule 1 is broken, which is not allowed after the first
   release.

## 8. The platform seam

What differs between systems is behind one interface inside the libraries, and never in a class:

| Subject | Natively | In the personality |
|---|---|---|
| What the run loop waits on | `kqueue` on FreeBSD, `epoll` on Linux | Mach ports and `kqueue` |
| `CFMachPort` | Absent: none can be made | Mach ports |
| `CFUserNotification` | Absent: no service shows alerts, and none can be made | The same |
| Folders (`NSSearchPathForDirectoriesInDomains`, the home directory) | The XDG folders, as Otorongo lays them out | `~/Library` and the folders of a Mac |
| Preferences | `<domain>.plist` in the XDG configuration home | `~/Library/Preferences` |
| Bundles | The executable in `Contents/FreeBSD` | The executable in `Contents/MacOS` |
| Distributed notifications, Apple events | Otorongo's services over Unix sockets, when a session has them | The personality's bootstrap server |
| Processes, threads, the clock, the host's name | The system's own calls | `libSystem` |

A session service is optional: without it the class works inside the process and reaches no other.

## 9. Language features the libraries must carry

- **Automatic reference counting and manual counting,** in one process: a program built either way uses the
  libraries.
- **Exceptions.** `NSException` is thrown and caught through frames of C and C++ with each build's own unwinding.
- **Blocks,** as arguments and as stored values.
- **Message forwarding and `NSInvocation`,** which need a call built from a method's type encoding.
- **Fast enumeration, subscripting, literals and boxed expressions,** by the methods each compiler emits.
- **`@synchronized`, weak references, associated objects,** from the runtime.

## 10. Open items

1. **Nothing has run.** The evidence is a framework of three classes on `libobjc2`, subclassed by a program, with
   a later release of the framework under the same program binary, on Linux and FreeBSD amd64;
   and trials of a few classes: our constant strings in both builds, on a Mac, on FreeBSD for amd64 and aarch64, and on Linux
   aarch64; exceptions through C and C++ on the same systems ([exceptions §1](../lld/exceptions.md)); and on FreeBSD amd64
   blocks and `@synchronized`.
2. **`NSObject`.** On a Mac the runtime defines it and CoreFoundation adds to it by a category. `libobjc2` leaves
   it to Foundation. Which build defines how much of it is in [nsobject §1](../lld/nsobject.md). How the
   personality makes it reachable under both library names (§3) is not designed.
3. **Two CoreFoundations in one native process.** Otorongo's Swift kits import the toolchain's Foundation, which
   carries a CoreFoundation of its own. Whether its symbols collide with ours is not checked. If they do, those
   kits stop importing the toolchain's Foundation, which §6 asks of `CoreGraphics` and the text engine anyway.
4. **A Swift object behind a CoreFoundation instance** (§6): held by reference and released in the finaliser,
   laid out to begin as a CoreFoundation object, or stored in C. None is tried. The choice is Otorongo's; the
   interface must allow the first and the third.
5. **`NSInvocation`** calls and is called through libffi ([forwarding §1](../lld/forwarding.md)). A Mach-O program finds it as
   `/usr/lib/libffi.dylib`, which the personality has to supply. So it is with `/usr/lib/libcurl.4.dylib`, 8.14 or newer
   with WebSockets, which `NSURLSession` opens ([transport §1](../lld/transport.md)).
6. **Tagged pointers** for small numbers, dates and strings are Apple's optimisation, not a part of the compiled
   interface of a Mach-O program. In the ELF build the compiler makes them for short constant strings (§4), and
   there they are required. Beyond that they are not required; whether they are worth having is not measured.
7. **Service transports** (§8): Foundation in C and Objective-C must speak Otorongo's service protocol itself,
   since Otorongo's client library is Swift. The protocol's description is Otorongo's `docs/desktop/services.md`.
