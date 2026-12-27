<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Tables and lists

Status: built

The storage under every collection. Details [libraries §7](../designs/libraries.md). The files are `TqHold.m` (holds,
lists, sorting) and `TqTable.m` in `Sources/CoreFoundation/`.

**All of it is written.** `CFBasicHash.c` of either CoreFoundation serves the same callers, with an order that depends on
the hash and a mode for each of them; §3 is simpler.

## 1. How an element is held

A collection has one `TqHold` for its elements, and a dictionary one more for its keys:

It says how memory is held, how two are compared, and has the program's functions if there are any. There is one constant hold
for objects, one for copies and one for nothing; a hold with functions is made, counted and shared by the copies of its collection.

| Kind | Taking and letting go | Equality and hash | Used by |
|---|---|---|---|
| `Objects` | The runtime's retain and release | `isEqual:`, `hash` | Foundation's collections, and `kCFType…CallBacks` |
| `Copies` | `copyWithZone:`, release | The same | The keys of an `NSMutableDictionary`, `kCFCopyStringDictionaryKeyCallBacks` |
| `Callbacks` | The program's functions, each of which may be `NULL` | The program's; the pointer itself if `NULL` | A CoreFoundation collection with others |
| `Raw` | Nothing | The pointer | A CoreFoundation collection with none |
| `Weak` | A weak reference of the runtime | `isEqual:`, `hash`, or the pointer | `NSMapTable`, `NSHashTable` |

- `kCFTypeArrayCallBacks` and its kind are recognised by the functions in them, not by their address. So a program's own copy
  of the structure is as fast.
- The structure of callbacks is copied when the collection is made. The program may let go of its own.
- **To the program every collection is an Objective-C one,** also with raw elements: `objectAtIndex:` answers the pointer.

## 2. A list

`TqList` is what an array and an ordered set hold: one block, in which the elements lie together at any place.

- **Room is left at both ends,** so adding and removing at the front costs what it does at the end. Programs use an array
  as a queue.
- An insertion or a removal in the middle moves the shorter side.
- When it is full it grows by half and at least to 8, with the free room where the element goes. It gives memory back when
  less than a quarter is in use.
- An immutable array has its elements in its own instance, with no list.

## 3. A table

**The entries lie in the order in which they were added,** in dense arrays: hashes (32 bits each), keys, and for a dictionary
values or for a counted set counts. Beside them is an index of 32-bit places in those arrays, a power of two in size.

- **Up to 8 entries there is no index.** A lookup goes through the hashes.
- With more, the index is at most three quarters full. A lookup begins at the high bits of the hash multiplied by
  2^64/φ and goes on place by place. So a hash with little in it, such as that of a small number, spreads.
- The hash 0 marks an entry that is gone. An object whose hash is 0 in these 32 bits is held with 1.
- A removal closes the gap in the index (the later entries of the same run move back) and leaves the dead entry in the arrays.
  They are packed when the table grows, or when more than half of them are dead.
- An immutable dictionary or set has the same table, made in its full size.

What follows for programs:

1. **Enumeration is in the order of adding,** in every configuration but the oracle, where it is the order of Apple's
   hash. No test may state an order that a program cannot rely on: it sorts first.
2. Fast enumeration gives pointers into the keys themselves if none is dead, and copies otherwise.
3. Of equal keys given to an initialiser **the first wins, with its value,** in an immutable dictionary, and the last in a mutable one, as on a Mac. Setting a value for a key that is there replaces
   the value, and in a CoreFoundation dictionary the key too, as on a Mac.

A lookup compares the 32 bits first, then the pointers, then calls the equality. Its arguments are the key asked for and
then the one held.

**Calling out.** Hashing, comparing and letting go are code of the program.

- The hash is taken before the table is touched.
- What is let go is let go after the table is whole again. So a `dealloc` may use the same collection.
- An `isEqual:` that changes the table it is called from is a mistake that is not looked for.
- An exception from `hash`, `isEqual:` or `copyWithZone:` leaves the table as it was.

## 4. Weak references

A place in the arrays is then a weak reference of the runtime, and is moved, read and cleared by its functions. An entry
whose object is gone answers no lookup and no enumeration, and is let go when the table is next packed. **`count` counts it
until then,** as on a Mac, where it is documented that the count may be too high.

## 5. Changes during enumeration

Each mutable collection counts its changes, and fast enumeration watches the count. Every change counts, also a new value for
a key that is there and a replaced element of an array, as on a Mac. The failure is `NSGenericException`, "Collection … was
mutated while being enumerated", from `objc_enumerationMutation`.

- For an immutable collection it watches a constant.
- An `NSEnumerator` holds its collection and a place in it. It does not watch.
- `enumerateObjectsUsingBlock:` does not watch either: an array is asked for its count at each step, and a dictionary or a
  set goes through a copy of its keys.
- **`NSMutableOrderedSet` does not raise on a Mac** in the one case that was looked at. Ours raises: the promise of
  `NSFastEnumeration` is that it does.

## 6. The classes

| Public class | Ours, immutable and mutable | Holds |
|---|---|---|
| `NSArray`, `CFArray` | `TqArray`, `TqMutableArray` | The elements in the instance; a list |
| `NSDictionary`, `CFDictionary` | `TqDictionary`, `TqMutableDictionary` | A table with values |
| `NSSet`, `CFSet` | `TqSet`, `TqMutableSet` | A table |
| `NSCountedSet`, `CFBag` | `NSCountedSet` itself, `TqBag` | A table with counts |
| `NSOrderedSet` | `TqOrderedSet`, `TqMutableOrderedSet` | A list, and a table of the same objects |
| `NSMapTable`, `NSHashTable` | Themselves | A table |

- The empty array and dictionary are the static objects of [constants §5](constants.md), and `[NSSet set]` is one object
  too.
- **`copy` of an immutable one of ours is itself.** A copy of a mutable one is made at once: sharing until a change is not
  worth its cost here.
- `isEqual:` of two arrays or dictionaries compares counts, then elements by the first one's hold. A CoreFoundation collection
  with callbacks is equal to one of objects if its own equality says so of each element.
- The hash of an array, a dictionary, a set or an ordered set is its count.
- **Where one of two sets is counted, the counts count:** it is a subset only if it has nothing more often, and equal only if both have
  everything as often. A plain set has each once.
- What takes or gives an `NSIndexSet` is a category in Foundation, where that class is.
- A program's subclass has only the primitives, and everything else is written on them
  ([libraries §7](../designs/libraries.md)).

## 7. Sorting

One merge sort, over pointers, with a comparison that is a function, a selector or a block. It keeps equal elements in their
order, with `NSSortStable` or without. `NSSortConcurrent` and `NSEnumerationConcurrent` are read and change nothing. The
room it uses is freed when the comparison raises, and a mutable array is unchanged then.

## 8. Descriptions

`description` of an array and a dictionary is the old property-list form.

| Part | Form |
|---|---|
| An array at depth `n` | `(`, the elements at depth `n + 1`, one to a line, with `,` between; `)`. A nested one begins with four spaces for each depth, after those of its line |
| A dictionary | `{`, `key = value;` one to a line, `}`. **The keys are sorted** by their descriptions |
| A string of ASCII letters and digits | As it is. Any other, and the empty one, in quotation marks, with `\"`, `\\`, `\n`, `\t` and the like, and `\Uxxxx` for each unit above 127 |
| `NSData` | Its description, with no quotation marks |
| Any other object | Its `description`, written as a string is |
| A set, an ordered set | `{(`, the elements as in an array, `)}`. Inside another collection it counts as "any other object" |
| A counted set | `descriptionWithLocale:`, which formats use, is `<NSCountedSet: 0x…> (a [2], b [1])`; `description` is that of a set |
| `descriptionInStringsFileFormat` | `"key" = value;` for each, with keys and texts always in quotation marks |

`CFCopyDescription` gives that for collections of objects, and for others `<CFArray 0x… [0x…]>{…}` with what the callbacks say.

## 9. Tests

In `Tests/collections/`: every case for each cluster runs over a made instance, a mutable one, one from CoreFoundation, a
constant and a program's subclass with the primitives alone. The table with callbacks that count and with none; keys whose
hashes are all equal, are 0, and differ only in the high bits; growth from none to thousands with removals between, against a
plain list as the reference; an object whose `dealloc` changes the collection that held it; weak keys and values that go.

## 10. Open items

1. The texts of exceptions name our classes where Apple's name theirs. The tests state the exception's name.
