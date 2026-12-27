<!-- SPDX-License-Identifier: BSD-2-Clause -->

# What programs ask of Foundation and CoreFoundation

Status: requirement

The surface Tiqsi must have, and the order in which it is needed, counted from what unmodified macOS programs
import.

## 1. The survey

Fourteen macOS programs: eight games, a browser built on Chromium, and five applications (an editor that draws
itself, a large portable tool, one made with SwiftUI, one with Electron, and a commercial application made for
the Mac). Seven of the games have x86-64 code; the browser, the applications and five of the games have arm64
code, one of them only in a few libraries.

The lists are in [`imports/`](imports/): `foundation.tsv`, `corefoundation.tsv` and `objc-runtime.tsv`, one line
for each symbol, with the number of programs that import it on each instruction set and their names.
`tools/imports/extract.py` makes them from the survey's tables.

`selectors.tsv` lists the selectors of Foundation that the programs name in their Objective-C sections, with the
classes that declare each. `tools/imports/selectors.py` makes it from the applications, which it reads and does not
run. It covers twelve of the fourteen: `baldurs-gate-3` and `cyberpunk` are not
installed on the Mac it was made on, and the survey's own tables have no selectors.

**Every figure is a minimum.** An import list names classes, functions and constants, and no symbol that a program
looks up while it runs. A selector is named without the class it is sent to, and a program may define a method of the
same name itself: so a line of `selectors.tsv` says that a method may be needed, for each class that declares it. A
selector that a program makes from a string, as those not written in Objective-C or Swift may, is not in it.

## 2. The counts

| Surface | Count | The largest part |
|---|---|---|
| Classes imported from Foundation | 82 | `NSString` and `NSNotificationCenter` in all fourteen; `NSNumber`, `NSFileManager`, `NSProcessInfo`, `NSBundle`, `NSThread` in eleven or more |
| Classes imported from CoreFoundation | 25 | `NSArray`, `NSDictionary`; `NSData`, `NSURL`, `NSDate` and the mutable collections in twelve or more; `NSUserDefaults` in ten |
| Functions and constants of Foundation | 93 | `NSLog`, the search-path and home-directory functions, the rectangle functions, the error and URL resource keys |
| C symbols of CoreFoundation | 335 | `CFString` (38), `CFRunLoop` (27), `CFBundle` (18), `CFDictionary` and `CFArray` (14 each), `CFNotificationCenter`, `CFMessagePort`, `CFPreferences` |
| Entry points of the Objective-C runtime | 98 | Message sends, reference counting with weak references, exceptions, properties, associated objects, class creation |
| Selectors that Foundation declares and a program names | 1,345 of 4,042 | `NSString` declares 107 of them, `NSArray` 52, `NSNumber` 38, `NSDictionary` 37, `NSBundle` 29 |
| Symbols of Foundation's Swift interface | 241 | One program. Not required ([overview §3](overview.md)) |

Where a class is imported from decides where the Mach-O build exports it
([binary interface §3](binary-interface.md)).

## 3. What programs do with it

1. **They subclass eleven classes:** `NSObject`, `NSThread`, `NSOperation`, `NSFormatter`, `NSURLProtocol`,
   `NSUndoManager`, `NSValueTransformer`, `NSKeyedUnarchiver`, `NSBundle`, `NSScriptCommand`, `NSInputStream`.
   The metaclass symbols in `foundation.tsv` show nine of them. A subclass of a class cluster
   (`NSInputStream`) must work as Apple documents: it overrides the primitive methods and inherits the rest.
2. **They use the runtime on Foundation's classes:** they create classes while running, exchange method
   implementations, attach associated objects, add categories, catch `NSException` and observe keys.
3. **They pass the same object to both libraries.** Every surveyed program uses the bridged pairs
   ([binary interface §5](binary-interface.md)).
4. **Every arm64 program has constant strings,** four have constant integer numbers, and constant arrays,
   dictionaries, doubles and floats occur ([binary interface §4](binary-interface.md)).
5. **A program links a class it never calls.** It does not start without the class. That is the reason for §5.
6. **Three behaviours bind the run loop.** A program may never return from the notice that its launch has
   finished, and run its whole life inside it. A program may run its own loop in `main` and take events itself.
   And libdispatch's main queue drains on the main run loop. `CFRunLoop` is the one run loop of a process, and
   `NSRunLoop` is its face.

## 4. The order

Each tier is what the tier before it lacks. The number after a class is how many of the fourteen import it.

### 4.1 Tier 1: what every program needs

| Group | Classes |
|---|---|
| The root and the glue | `NSObject` (14), `NSAutoreleasePool` (8), `NSException`, `NSError` (8), `NSAssertionHandler` (5), `NSNull`, `NSValue` (5), `NSNumber` (13) |
| Strings | `NSString` (14), `NSMutableString` (5), `NSCharacterSet` (5), `NSAttributedString` (10), `NSMutableAttributedString` (6) |
| Collections | `NSArray`, `NSMutableArray`, `NSDictionary`, `NSMutableDictionary`, `NSSet`, `NSMutableSet`, `NSOrderedSet`, `NSMutableOrderedSet`, `NSIndexSet`, `NSMutableIndexSet`, `NSIndexPath`, `NSMapTable` |
| Constants the compiler lays out | `NSConstantArray`, `NSConstantDictionary`, `NSConstantIntegerNumber` (4), `NSConstantDoubleNumber` (2), `NSConstantFloatNumber`, and the constant string class |
| Data, dates, places | `NSData`, `NSMutableData`, `NSDate`, `NSURL`, `NSLocale`, `NSTimeZone`, `NSCalendar` |
| The process | `NSProcessInfo` (12), `NSBundle` (12), `NSFileManager` (13), `NSFileHandle` (2), `NSUserDefaults`, `NSPropertyListSerialization` (5) |
| Threads and the loop | `NSThread` (11), `NSLock`, `NSCondition` (2), `NSRunLoop`, `NSTimer`, `NSInputStream` |
| Notices | `NSNotificationCenter` (14), `NSNotification` (4) |

With them, of CoreFoundation: the base (`CFRetain`, `CFRelease`, `CFEqual`, `CFHash`, `CFGetTypeID`, allocators),
`CFString`, `CFArray`, `CFDictionary`, `CFSet`, `CFData`, `CFNumber`, `CFBoolean`, `CFDate`, `CFLocale`,
`CFTimeZone`, `CFCalendar`, `CFError`, `CFBundle`, `CFRunLoop` with its timers, sources and observers,
`CFPreferences`, `CFPropertyList`, `CFCharacterSet`, `CFAttributedString`, `CFNotificationCenter`,
`CFReadStream`, `CFUUID` and `CFURL`.

### 4.2 Tier 2: what a large game adds

`NSURLSession` (4), `NSURLSessionConfiguration` (4), `NSURLRequest` (3), `NSMutableURLRequest` (5),
`NSHTTPURLResponse` (4), `NSURLConnection` (2), `NSURLComponents`, `NSURLQueryItem` (2), `NSURLCredential`,
`NSURLProtocol`, `NSURLSessionWebSocketMessage`, `NSHost`, `NSTask` (6), `NSPipe` (4), `NSOperationQueue` (6),
`NSOperation`, `NSProgress`, `NSJSONSerialization` (4), `NSPredicate` (6), `NSScanner` (4), `NSUUID` (5),
`NSRegularExpression`.

With them, of CoreFoundation: `CFMessagePort`, `CFMachPort`, `CFUserNotification`, `CFPlugIn`.

### 4.3 Tier 3: what applications add

`NSKeyedArchiver` (4), `NSKeyedUnarchiver` (4), which nibs are stored in; key-value coding and observing, which
are methods and so not in the lists; `NSFormatter`, `NSNumberFormatter` (5), `NSDateFormatter` (3),
`NSByteCountFormatter` (2), `NSISO8601DateFormatter`, `NSMeasurementFormatter`, `NSUnitDuration`;
`NSSortDescriptor` (4); `NSInvocation`; `NSValueTransformer`; `NSUndoManager`; `NSAffineTransform` (3);
`NSAppleEventManager` (4), `NSAppleEventDescriptor` (2); `NSDistributedNotificationCenter` (4).

`NSLayoutConstraint` (4) is imported from Foundation and belongs to Auto Layout, which is AppKit's and not
designed there. It exists by name until it is.

### 4.4 Tier 4: what exists by name

`NSMetadataQuery` (3), `NSUserNotification` (2), `NSUserNotificationCenter` (2), `NSUserNotificationAction`,
`NSNetService`, `NSNetServiceBrowser`, `NSAppleScript`, `NSScriptCommand` (2), `NSScriptClassDescription` (2),
`NSUniqueIDSpecifier` (2), `NSXPCConnection`, `NSXPCInterface`, `NSUserActivity`, `NSItemProvider`,
`NSFileCoordinator`, `NSFileAccessIntent`, and the keys of iCloud.

## 5. Classes that exist by name

A class of tier 4, and any class of a later tier before it is built, exists with its name, its superclass and
the methods the programs call. Each answers as Apple's does on a Mac where the service behind it is missing or
signed out: `nil`, an `NSError` of Apple's domain and code, or a query that finds nothing. Where Apple's has no
such answer, the call fails and names itself once. A subclass of such a class (`NSScriptCommand`) can be
allocated and its overrides called.

## 6. What moves in from Otorongo

Otorongo's Swift kits hold parts that are Foundation's on a Mac. Tiqsi has them, with the behaviour Otorongo's
tests describe where the oracle agrees:

| In Otorongo today | In Tiqsi |
|---|---|
| `OtoUndo` (`UndoManager`) | `NSUndoManager` |
| `OtoAttributes`, a workaround for attribute values | Not needed: `NSAttributedString` holds any object |
| `DistributedNotificationCenter` in AppKit, over `notifyd` | `NSDistributedNotificationCenter`, over the same service ([binary interface §8](binary-interface.md)) |
| Preferences as `<domain>.plist` through `UserDefaults` | `CFPreferences` and `NSUserDefaults`, the same files |
| `FileManager.trashItem`, absent there | `NSFileManager`'s, by the rule the Finder uses |

## 7. Open items

1. **The order inside a class** is the primitive methods first, then those in `selectors.tsv` by the number of
   programs, then the rest. The selectors of `baldurs-gate-3` and `cyberpunk` are not listed (§1).
2. **Unicode.** Case mapping, normalisation, comparison, collation, locales, calendars, number and date formats
   and regular expressions need Unicode's data. Tables of our own, made from the Unicode Character Database, serve
   what no locale changes; ICU, linked dynamically, serves the rest ([text §5](../designs/text.md)). The programs also
   import 164 symbols of `libicucore` themselves, which is the personality's to supply.
3. **`NSURLSession`'s transport:** libcurl as a dynamic library ([transport](../lld/transport.md)), and the owner's to confirm. One surveyed
   game links the system's `libcurl` itself.
4. **The run-time lookups** (`NSClassFromString`, `dlsym`) of the surveyed programs are not listed. A trace on a
   Mac lists them.
5. **Apple events** are a part of the personality's Mach side. What `NSAppleEventManager` does natively is not
   decided; the notice that a launch has finished arrives through one on a Mac.
