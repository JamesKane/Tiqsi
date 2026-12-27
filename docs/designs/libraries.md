<!-- SPDX-License-Identifier: BSD-2-Clause -->

# The two libraries and the object model

Status: partly built

What is defined where, what every object looks like, and how a C function and an Objective-C method reach one
object. Built: the division of §2 for `NSObject` and `NSString`, the two ways of §4 for the length and the characters of a
string, and the string classes of §5. Serves [binary interface §3 to §7](../requirements/binary-interface.md). Every other design stands on it.

## 1. The shape

```
 programs, AppKit
 ─────────────────────────────────────────────
 Foundation        classes above the bridge     re-exports what programs import from it
 ─────────────────────────────────────────────
 CoreFoundation    every bridged class          the kit interface
                   the CF functions
                   Platform (the seam)
 ─────────────────────────────────────────────
 runtime, libdispatch, C library, ICU
```

## 2. Where a class is defined

**The CoreFoundation library defines every class that a CoreFoundation type is bridged to,** and the superclasses
and mutable forms of those. That includes `NSString`, `NSNumber`, `NSValue`, `NSError`, `NSCharacterSet` and
`NSAttributedString`, which programs import from Foundation. **Foundation re-exports those.**

- The reason: a string that `CFStringCreate…` makes is an instance of a subclass of `NSString`. Were `NSString`
  Foundation's, CoreFoundation would need Foundation to link, which [overview §4](../requirements/overview.md)
  rule 4 forbids.
- A Mach-O program that binds `NSString` to Foundation finds it there by the re-export
  ([build §3](build-and-harness.md)). An ELF program does not record the library.
- **It must not show.** `+[NSBundle bundleForClass:]` answers Foundation's bundle for a re-exported class, as it
  does on a Mac.

The two libraries share private functions. They are one version, are installed together, and refuse to load with
another version of each other.

## 3. An instance

1. **An instance begins with its class pointer, and nothing else is promised.** The constant objects of the
   compiler have no room for a word of ours: an `NSConstantArray` has its count there, a constant double its
   value.
2. **So an object's type comes from its class,** never from its contents. Each concrete class of ours knows its
   `CFTypeID`.
3. Instances that CoreFoundation creates carry one word of their own after the class pointer, for flags of the
   type. Only the methods and functions of that concrete class read it.
4. **The runtime keeps the reference count,** in both builds. `CFRetain` is the runtime's retain and `CFRelease`
   its release, so there is one count and weak references work. Constant objects ignore both.
5. A type's finaliser runs from its class's `dealloc`.
6. **An allocator that a program made** supplies what an object holds, such as a string's characters. Whether it
   supplies the object itself depends on the runtime ([instances §3](../lld/instances.md)).

## 4. How a function reaches an object

A CoreFoundation function on a bridged type asks one question: **is the object's class one of our concrete classes
for that type?**

- **Yes:** it works on the storage directly.
- **No:** it sends the message that the function stands for. This serves a program's own subclass, the compiler's
  constant objects where they have a layout of their own, and an instance whose class was replaced while running,
  by observing or by the program.

Two invariants keep this from recursing:

1. **A method of a concrete class works on the storage through an internal function,** never through the public
   CoreFoundation function.
2. **A method of an abstract class is built on the primitive methods only.**

The class is read by the runtime's public function, because on both runtimes a pointer may be no address: the
runtime's own small objects (§5) are among the arguments.

## 5. Constant objects

| Constant | ELF | Mach-O |
|---|---|---|
| Strings | A structure of the compiler's with flags, length, size, hash and a pointer. **ASCII strings of up to eight characters, the empty one included, are not structures: the compiler packs them into the pointer.** `CFSTR()` compiles to the Mach-O form here too | The class pointer, flags, the characters, the length |
| Integers, floats, doubles | Made while running | One class for each |
| Arrays, dictionaries | Made while running | A count and pointers to the elements |

So **the ELF build has a string class for packed pointers from the first day.** It is registered with `libobjc2`
before any program code sends a message. Neither build makes packed objects of its own for speed
([binary interface §10](../requirements/binary-interface.md)).

## 6. `NSObject` and exceptions

- **ELF: CoreFoundation defines `NSObject`,** and marks it so that `libobjc2` counts references without sending a
  message.
- **Mach-O: `libobjc` defines it.** CoreFoundation adds by a category what the runtime's lacks, and replaces by it
  only the methods whose answers differ from Foundation's on a Mac.
- **CoreFoundation sets the hooks that `libobjc2` leaves to Foundation,** before any code of a program runs
  ([constants §6](../lld/constants.md)).
- One source file holds the methods common to both builds. What one build adds is in the runtime header of
  [binary interface §1](../requirements/binary-interface.md).
- **`NSException` is thrown by the language,** `@throw`, in both builds, and C code of ours that calls out to a
  program is compiled so that an exception may pass through it. A function that holds a lock while calling out
  releases it when one does.

## 7. Class clusters and collections

1. **A cluster is an abstract public class, its primitive methods, and concrete classes of ours that are private.**
   Everything that is not primitive is written once, on the primitives. A concrete class overrides it only for
   speed, and passes the same tests.
2. **The primitives are the ones Apple documents.** They never change
   ([binary interface §7](../requirements/binary-interface.md)).
3. `alloc` on the abstract class gives a placeholder, and `init…` replaces it. On a program's subclass both are
   the ordinary methods.
4. **One hash table serves** dictionaries, sets, ordered sets, `NSMapTable` and their CoreFoundation forms: it
   takes callbacks for retain, release, equality and hash. Objects are the case where the callbacks send messages.
5. The names of our private classes are our own.
6. **Bridged classes count references by hand;** the classes of `Sources/Foundation/` use automatic counting. The
   first group implements what automatic counting calls.
7. An immutable object may be read by many threads and a mutable one by one at a time, as Apple documents.

## 8. Classes that exist by name

They are described by a table, not written: the class, its superclass, and for each method its answer when the
service is missing (`nil`, an error of a domain and code, an empty result, or a failure that names itself once). A
tool writes the source from the table. A class leaves the table when it is built. **The table is where
[surface §5](../requirements/surface.md) can be read off,** and `claims.tsv` is checked against it.

## 9. The interface for kits

- A kit describes a type in a C structure that carries its own version: a name, a finaliser, equality, hash,
  description, the size of its fields, and optionally the **name** of the Objective-C class that is its face.
- Registration makes a concrete class of ours for the type, so §3 and §4 hold for a kit's objects with no further
  rule.
- **The face is given by name, not by class,** because the kit that has the type loads before the kit that has the
  class: `CTFontRef` is below AppKit and `NSFont` is in it.
- The header has no Objective-C in it.

## 10. Low-level designs

| LLD | Milestone | Why it needs one |
|---|---|---|
| `constants` | M1 | Layouts fixed for ever, one for each compiler, and the moment at which their classes become usable |
| `instances` | M2 | The word of §3, the test of §4 at the speed of a comparison, objects of a program's allocator, the end of an object's life |
| `nsobject` | M2 | Which methods each build defines, and what is replaced on the Mach-O side |
| `exceptions` | M2 | Unwinding differs by build and by instruction set; the uncaught handler |
| `kit-interface` | M2 | Public, and versioned from the first release; when a face is looked up, and what happens before it exists |
| `hash-tables` | M4 | Used by every collection; order, growth, changes during enumeration |
| `attributed-runs` | M4 | How attribute runs are held and merged; AppKit's text stands on it |
| `by-name` | M7 | The table's form and its tool |

`NSNull`, `NSValue`, `NSNumber`, arrays, index sets and index paths need none.

## 11. Open items

1. **Swift objects behind instances** are Otorongo's to choose
   ([binary interface §10](../requirements/binary-interface.md)). §9 allows a reference held in the fields and
   storage in C.
2. **`libobjc2` has no public function that builds an object in memory it did not allocate,** and it keeps the
   count before the object. So a program's allocator supplies what an object holds there, and not the object
   ([instances §3](../lld/instances.md)). Two surveyed programs create allocators.
