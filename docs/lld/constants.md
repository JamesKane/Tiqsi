<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Constant objects

Status: partly built

The objects that a compiler lays out in a program's data, and the classes behind them. Details
[libraries §5](../designs/libraries.md); serves [binary interface §4](../requirements/binary-interface.md).
The strings are built (`Sources/CoreFoundation/TqConstantStrings.m`). Not built: the numbers (M2), the array and the
dictionary (M4), and the hash of a string (M3).

**All of it is written, none adapted.** The layouts are what the compiler emits for source of our own.

## 1. The classes

| Class | Builds | Made by |
|---|---|---|
| `TqCFConstantString` | both | `CFSTR()` in both builds, and `@""` on Mach-O |
| `NSConstantString` | ELF | `@""` that is not packed |
| `TqPackedString` | ELF | `@""` of up to eight ASCII characters |
| `NSConstantIntegerNumber`, `NSConstantFloatNumber`, `NSConstantDoubleNumber` | both | `@1`, `@'c'`, `@1.5f`, `@2.5` on Mach-O |
| `NSConstantArray`, `NSConstantDictionary` | both | `@[…]`, `@{…}` of constants on Mach-O |

- **On ELF there are three forms of constant string.** `CFSTR()` compiles there to CoreFoundation's layout, also in
  an Objective-C file, and `@""` to the runtime's. So C code of a kit and Objective-C code of a program bring
  different classes, and one test covers both.
- The numbers and containers are compiled in both builds, though only one compiler emits them: CoreFoundation has
  static objects of these classes itself (§5), and one source needs no condition.
- The names `NSConstant…` are the compilers' and not ours to choose.
- The three string classes have one private superclass, `TqConstantString`, with all their methods.

## 2. The layouts

On 64-bit systems. Each is declared as a C structure in `Sources/CoreFoundation/TqConstants.h`. **The classes
declare no fields.** A method casts `self` to the structure, so no offset depends on what a runtime does with a
superclass's fields.

| Class | Fields after the class pointer |
|---|---|
| `TqCFConstantString` | `uint32 flags`; padding; `const void *characters`; `int64 length` |
| `NSConstantString` | `uint32 flags`; `uint32 length`; `uint32 size`; `uint32 hash`; `const void *characters` |
| `NSConstantIntegerNumber` | `const char *type` (an encoding, one letter); `int64 value` |
| `NSConstantFloatNumber` | `float value` |
| `NSConstantDoubleNumber` | `double value` |
| `NSConstantArray` | `uint64 count`; `const id *objects` |
| `NSConstantDictionary` | `uint64 options`; `uint64 count`; `const id *keys`; `const id *objects` |

- `length` is in characters of the stored form, without the terminator. `size` is in bytes.
- **CoreFoundation's flags:** `0x07C8` for ASCII bytes, `0x07D0` for UTF-16 units. The one bit that is read is
  `0x10`: set means units.
- **The runtime's flags:** the low two bits are the form, 0 for ASCII and 2 for UTF-16. The compiler emits no other,
  and another is a failure that names itself.
- A string with a character above 127, or with a zero character among others, is in units on Mach-O.
- `hash` is written by us (§6).
- An unsigned integer constant has its value in the same 64 bits. `type` says how to read them.

### 2.1 The packed string

The pointer itself, from its lowest bit: three bits with the value 4; five bits with the length; then the
characters of seven bits each, **the first in the highest bits**:

```
character(i) = (pointer >> (57 - 7 * i)) & 0x7F
length       = (pointer >> 3) & 0x1F
```

The empty string is the pointer 4.

## 3. How a class gets its symbol

| Build | The compiler refers to | Supplied by |
|---|---|---|
| Mach-O | `___CFConstantStringClassReference` | The linker's `-alias` of the class symbol of `TqCFConstantString` |
| ELF | `__CFConstantStringClassReference` | The linker's `--defsym`, to the same class |
| ELF | `._OBJC_CLASS_NSConstantString` | The class of that name |
| ELF | the tag 4 | `objc_registerSmallObjectClass_np(cls, 4)` |
| Mach-O | `_OBJC_CLASS_$_NSConstantArray` and the rest | The classes of those names |

No structure of a runtime is copied or written. A trial shows each row, on Mach-O for both instruction sets, and on
ELF for amd64 on FreeBSD with the `libobjc2` of its ports, and for aarch64 on Linux.

## 4. When they are usable

A program may send a message to a constant from `+load` or from a constructor, before `main`.

1. **Mach-O:** the class is there as soon as CoreFoundation's image is loaded, which is before any code of a program
   that links it.
2. **ELF:** `TqPackedString` registers itself in its own `+load`. The runtime calls that while it loads
   CoreFoundation's classes, which is before the constructors of any library or program that links CoreFoundation.
3. **`TqPackedString`'s is the only `+load` in the two libraries.** Another could run before it and meet a packed
   string whose class is not there.
4. If the registration is refused, another library has taken the tag. The process ends with a message that says so:
   every short string in it would be of another class.

**Without `libobjc2` 2.0's interface there are no such constants,** so the ELF build names `gnustep-2.2` as the
runtime for its own code, and its users must name 2.0 or later.

## 5. The symbols for empty and shared objects

The Mach-O compiler refers to objects of ours by name, from inside constant containers. Surveyed programs import
them too:

| Symbol | Is |
|---|---|
| `___NSArray0__struct`, `___NSDictionary0__struct` | The empty array and dictionary themselves, static objects of the constant classes |
| `___NSArray0__`, `___NSDictionary0__` | Pointers to them, for code of older compilers |
| `___kCFBooleanTrue`, `___kCFBooleanFalse` | The two booleans themselves (M2) |

`@[]` gives the same object as `[NSArray array]`, which is this one.

## 6. Behaviour

1. **`retain`, `release` and `autorelease` do nothing** and are overridden in each constant class. On `libobjc2` this
   is also what keeps the runtime from counting in the word before a static object. A weak reference to a constant
   works and is never cleared. **For that, CoreFoundation gives `libobjc2` its hook `_objc_weak_load`:** the runtime
   calls it to read a weak reference to an object of any class that overrides the counting, a program's own too, and
   it is a null pointer until Foundation sets it. It is set in the `+load` of §4.
2. `retainCount` answers the largest number of its type, except for strings on Mach-O, where Apple's answers
   `1152921504606846975`. No test of ours states either, as nothing is known to depend on it
   ([oracle §3](../requirements/oracle.md)).
3. `copy` gives the object itself. `mutableCopy` gives an ordinary mutable object.
4. **Equality and hash are those of an ordinary object of the same value.** So all the string forms use one hash
   function over units, whose definition is `string-storage`'s. `NSConstantString` keeps the result in its `hash`
   field: 0 means not computed, and two threads that compute it store the same value. The other forms have no room
   and compute it each time.
5. `alloc` on a constant class fails and names itself. They have no instances but the compiler's and ours.
6. **To CoreFoundation's functions the three string classes are concrete classes of the string type**
   ([libraries §4](../designs/libraries.md)). One internal function gives, for an instance of any of them, its length
   and a pointer to its bytes or units. For a packed string it unpacks the characters into a buffer of the caller,
   which may be of nine bytes at most.
7. So `CFStringGetCStringPtr` of a packed string answers `NULL`, as its documentation allows for any string.
   `UTF8String` gives a buffer that lives as long as the autorelease pool.

### 6.1 The dictionary

- `options` bit 0 says that every key is a string and that the keys are sorted. The compiler emits a constant
  dictionary in no other case, and lays the keys and objects out in parallel.
- **The compiler sorts the keys by code point, and Apple's lookup searches them by UTF-16 unit.** Ours does the same,
  step for step: a binary search between `low` and `high` (which starts at the count and is not itself looked at),
  whose middle is `low + (high - low) / 2`.
- The two orders differ for characters above `U+FFFF` against `U+E000` to `U+FFFF`. So in a dictionary that has both
  kinds, **a key can be there when enumerated and not be found when asked for,** on a Mac and in ours. Which one
  depends on the number of keys: `@{@"\U0001F600": @1, @"\uFF5E": @2}` does not find the second, and with `@"a"` and
  `@"b"` added it does not find the first. An ordinary dictionary finds all of them.
- `isEqualToDictionary:` with an ordinary dictionary of the same pairs is false in that case, as on a Mac.
- Keys may repeat, if the source repeats them. `count` counts all of them, as Apple's does. The one that the search
  meets first answers.
- A key that is no string is not found.
- An instance whose bit 0 is clear is searched one by one.

## 7. Tests

M1, in `Tests/constants/`, for each of: empty, one, eight and nine ASCII characters, one character above 127, one above
`U+FFFF`, a zero character inside:

- `length`, `CFStringGetLength` and `CFGetTypeID` of `@""` and of `CFSTR()`;
- the same from `+load` and from a constructor;
- a thousand releases, then a use; a weak reference that still answers, and one to an object of a program's class that
  overrides the counting.

M2: `objCType`, value and equality of each number, and equality with a number made while running. M4: enumeration,
lookup and nesting of the containers, with a mutable string as the key; and the keys that §6.1 says are found and
not found.

The number and container tests run in `elf` too, where the same source makes ordinary objects.

## 8. Open items

1. The lookup of §6.1 is observed on macOS 27 and not on macOS 14. If 14 finds these keys, ours does
   ([oracle §4](../requirements/oracle.md)).
2. FreeBSD on aarch64 has no machine to try it on ([build and test §6](../requirements/build-and-test.md)).
