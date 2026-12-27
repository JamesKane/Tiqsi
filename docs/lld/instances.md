<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Instances

Status: partly built

What an object of CoreFoundation is in memory, how it is made and ended, and how a function knows it. Details
[libraries §3, §4](../designs/libraries.md). Built in M2, with the allocators, `NSNull`, `NSValue` and `NSNumber` as
its first users: `TqInstance.c`, `CFAllocator.c`, `CFNumber.c`, `NSNumber.m`, `NSValue.m`, `CFNull.c`. Not built: the
functions that §5 says so of.

**All of it is written.** `CFRuntime.c` of either CoreFoundation keeps counts and types in the instance, which
[libraries §3](../designs/libraries.md) does not.

## 1. Layout

```c
typedef struct {
    void *isa;
    uint64_t info;      /* bits 0-15 the type, 16 "has an allocator of its own", 32-63 the type's own flags */
} TqInstance;           /* each concrete type's structure begins with this */
```

- **A concrete class declares no field.** Its methods and the C functions read one C structure, as the constant classes do
  ([constants §2](constants.md)). The memory comes from the runtime as extra bytes of the instance.
- That works only while no superclass has a field but the class pointer. So **`NSObject`, `NSString`, `NSNumber` and every
  abstract class of a cluster declare none, for ever.** A program's subclass has its fields after the class pointer.
- The type in `info` serves the kits' types ([kit-interface §3](kit-interface.md)). For a type of ours the class is what
  says it.

## 2. Is it one of ours?

```c
#define TqIs(object, NAME) ((const void *)object_getClass((id)(object)) == TQ_CLASS_ADDRESS(NAME))
```

`TQ_CLASS_ADDRESS` is the address of the class's symbol, declared for C in `TqRuntime.h`: `_OBJC_CLASS_$_NAME` or
`._OBJC_CLASS_NAME`. So the test is one call and one comparison with a constant. It sends no message, and can be used
before the class has been sent one. Both runtimes use a compiled class where it lies: a
trial shows it on a Mac and on FreeBSD for both instruction sets, also for an object that is locked and has associations.

- A type with several concrete classes (a string has six) tests the likeliest first.
- `object_getClass` is the only way that the class is read. It knows packed pointers in both runtimes, and the bits that
  Apple's keeps beside the class.
- An object whose class was replaced, by observing or by a program, fails the test. Its functions then send messages, and
  the methods of the concrete class, which it inherits, read the same structure. So nothing breaks, and it is slower.

A file that has a class's own `@implementation` cannot name its symbol so, and compares with `[NAME class]`. The functions
that read a structure are therefore in C files.

## 3. Making

`void *TqCreate(CFAllocatorRef allocator, Class class, CFTypeID type, size_t size)` gives zeroed memory of `size` bytes,
`TqInstance` included, with a count of one.

| Allocator | Mach-O | ELF |
|---|---|---|
| `NULL`, and the four of ours | `class_createInstance` with extra bytes | The same |
| One that a program made | **From that allocator:** 16 bytes before the object that hold the allocator, then `objc_constructInstance` | `class_createInstance`; the allocator is an associated object of the instance |

- **The builds differ because the runtimes do.** On a Mac an object lies in the memory of its allocator, 16 bytes in.
  `objc_constructInstance` and `objc_destructInstance` are public there, and a trial shows counting, weak references and
  the end of an object so placed. `libobjc2` has no such functions and keeps the count
  before the object, which is its own affair.
- In both, **what an object holds** (characters, elements) comes from the allocator.
- The object retains its allocator, and releases it after its own memory is gone.
- A test that counts the calls of an allocator is left out of `elf` as `SEAM`.
- If the allocator gives `NULL`, so does the function that asked.

`kCFAllocatorNull` allocates nothing and frees nothing. `kCFAllocatorMalloc` and `kCFAllocatorMallocZone` are `malloc`, as is
`kCFAllocatorSystemDefault`. `kCFAllocatorDefault` is `NULL`.

## 4. Ending

The runtime sends `dealloc` when the count is gone. Each concrete class has it, and it does two things: it lets go of what
the structure holds, and calls `TqDestroy(self)`. That is `object_dispose`, or for a program's allocator on Mach-O
`objc_destructInstance` and then the allocator's own function.

- **It does not call `super`:** no superclass has anything to end, and `NSObject`'s would free the memory a second time.
- Weak references are cleared by the runtime before `dealloc` on `libobjc2`, and in `TqDestroy` on Apple's. In both,
  nothing reads a weak reference to an object that is ending.
- What an object holds is released after its structure has been read for the last time, since a release may run code of a
  program.

Static objects of ours (`kCFBooleanTrue`, `kCFNull`) are structures in the library's data. Their classes have no other
instances, and override the counting to do nothing, as the constant classes do. A type that has made objects too needs a
class of its own for its static ones.

## 5. The functions of every type

| Function | Does |
|---|---|
| `CFRetain`, `CFRelease`, `CFAutorelease` | The runtime's function |
| `CFGetRetainCount` | `retainCount`. Not built (§8) |
| `CFGetTypeID` | Sends `tq_typeID`: an abstract class answers its type, so a program's subclass of `NSNumber` is a number; any other object answers 1, as on a Mac |
| `CFEqual` | True for one object; else `isEqual:` of the first |
| `CFHash` | `hash` |
| `CFGetAllocator` | §3; the default for an object that is no instance of ours. Not built (§8) |
| `CFMakeCollectable` | Gives back its argument |
| `CFCopyDescription` | `description`. Not built (M3) |

`NULL` ends the process with a message, except in `CFMakeCollectable`. `CFTypeID`s are given in the order of an enumeration,
and to the kits after it. No program can depend on a number, since Apple's are not published.

## 6. Numbers, the first users

- `alloc` of `NSNumber` and of `NSValue` gives one static object, whose init methods answer a number or a value in its place.
  On a program's subclass it is the ordinary `alloc`, and those init methods raise, as on a Mac.
- `TqNumber` holds a type and eight bytes. The class of a boolean is `TqBoolean`, a subclass of `NSNumber` whose CoreFoundation
  type is another.
- **A number remembers the type it answers, which is not always the one it was made from:** on a Mac an `unsigned char` is
  kept as `s`, an `unsigned short` as `i`, an `unsigned int` as `q`, and an `unsigned long` as `q` too; only an `unsigned long long`
  or `unsigned long` that does not fit in the signed range as `Q`. The tests take the table from the oracle.
- **The compiler's constants keep the type of the literal:** `@1u` answers `I` and `@1ul` answers `Q` on a Mac. On ELF the
  same source calls `numberWithUnsignedInt:`, and answers `q`. The difference is the compiler's, and a test of it is left out
  of `elf` ([oracle §5](../requirements/oracle.md)).
- **The type `c` is a signed one, also where the C compiler's `char` is not** (aarch64 on ELF): `numberWithChar:` reads its
  argument so. A character literal there calls `numberWithUnsignedChar:`, and answers `s`.
- A real number that no integer type holds becomes what the processor makes of it, as on a Mac, where the two instruction
  sets differ. No test states it.
- An integer and a real number are compared as real numbers. One that is not a number is equal to itself, below zero and
  all above it, and above all below zero.
- `CFNumberGetValue` answers false when a made number loses its value in the type, but true for an integer in any integer
  type. For the compiler's constants and a program's own numbers it always answers true. All three are a Mac's answers.
- **A program's subclass of `NSNumber` is read by `objCType` and `getValue:`,** which Apple documents as its primitives.
- Small numbers are not packed into pointers ([binary interface §10](../requirements/binary-interface.md)).
- `NSValue` holds a copy of the type's encoding and of the bytes, in the instance.

## 7. Tests

In `Tests/objects/`: count, weak reference and end of each kind; `CFGetTypeID` of an instance, a program's subclass and a
plain object; `CFNumberGetValue` of a program's subclass; `CFEqual` between a constant, a made and a program's number; an
allocator's calls; `objCType` for each constructor.

## 8. Open items

1. **Public functions that no surveyed program imports are not exported:** `CFGetRetainCount`, `CFGetAllocator`,
   `CFAllocatorAllocate`, `CFNumberCompare`, and of the names of exceptions `NSInvalidArgumentException` and
   `NSRangeException`. The export check refuses them ([build §6](../designs/build-and-harness.md)). A kit or a program written
   for Otorongo may need them, and whether they are then claimed is the owner's to decide ([roadmap §5](../roadmap.md)).
