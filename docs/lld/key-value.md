<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Key-value coding and observing

Status: built, except §8

Details [dynamic §2, §3](../designs/dynamic.md). Coding is in `NSKeyValueCoding.m` and `TqKeyValueProxies.m`, observing in
`NSKeyValueObserving.m`, all in Foundation.

## 1. What a key is for a class

| Reading, in this order | Writing, in this order |
|---|---|
| A method `get<Key>`, `<key>`, `is<Key>`, `_get<Key>`, `_<key>` | A method `set<Key>:`, `_set<Key>:`, `setIs<Key>:` |
| An array by `countOf<Key>` with `objectIn<Key>AtIndex:` or `<key>AtIndexes:` | |
| A set by `countOf<Key>`, `enumeratorOf<Key>` and `memberOf<Key>:` | |
| If `accessInstanceVariablesDirectly`: a field `_<key>`, `_is<Key>`, `<key>`, `is<Key>` | The same fields |
| `valueForUndefinedKey:` | `setValue:forUndefinedKey:` |

- **What is found is kept, for the class and the key:** the selector or the field, never the implementation. What is not found is
  not kept, since a program may add it.
- A method counts only if it takes no other arguments and its type is an object, a class, a number, a structure or nothing. One
  that returns a C string, a selector, a pointer or a `long double` is passed over, as on a Mac.
- Numbers become `NSNumber` and structures `NSValue`. The other way a number is asked by the message of its type (`intValue`,
  `charValue`), so a string serves too.
- `nil` for a number or a structure calls `setNilValueForKey:`.
- A field that holds an object retains it, except a weak or an unretained one.
- **A field of bits is not a key on Mach-O, and on ELF it is read and written as the whole word:** `libobjc2` describes it as an
  `unsigned int` like any other.
- A `BOOL` or a `char` becomes a number of the type that the system's compiler gives it, which has a sign on a Mac and may have
  none elsewhere.

## 2. Paths and operators

`valueForKeyPath:` takes the part before the first dot, and asks the value for the rest. Collections override it for `@`:

- `@count`, `@sum`, `@avg`, `@min`, `@max` for each collection; `@unionOfObjects`, `@distinctUnionOfObjects` and those of arrays
  and sets where a Mac has them. The rest of the path is asked of each element.
- **Sums are of `double`.** Apple's are of `NSDecimalNumber`, which is not built, so ours have up to 17 digits and not 38, and a
  string that is no number counts as 0 and not as `NaN`.
- A dictionary answers its own key, and what begins with `@` is asked of the dictionary itself.

`mutableArrayValueForKey:` and its like answer a collection that changes the property by the first of these that the object has:
the methods for one element or several, the setter, the field. It reads by `valueForKey:` each time. It announces its changes
also if it was made before the observer was added, where Apple's does not.

## 3. Observing: what there is

- An **observance** is one call of `addObserver:forKeyPath:options:context:`: the observer, which is not retained, the path with its
  first key, the options, the context.
- **A table beside the objects,** under one lock, has the list of each observed object. No lock is held while a method of a program
  runs: a change copies the list first, and an observance removed meanwhile is not told.
- If the path has more keys, the observance has another on the value of its first key, for the rest, which reports to it.
  It is taken off before the first key changes and put on the new value after.
- **Dependent keys** (`keyPathsForValuesAffectingValueForKey:`) are found when the observance is made: keys of the same object are
  kept as a set, each with its own dependents; a path gets an observance of its own, which reports to this one.

## 4. The class made while running

`NSKVONotifying_NAME` is a subclass of the object's class, made once for each class and never disposed of. If the name is taken,
another library has made it, and ours gets a number after it: that class is then between ours and the program's, or below ours.

| Method | What it does |
|---|---|
| `class` | The original class, if the object's class is this one |
| `dealloc` | Removes what the table has for the object, then the original |
| The setter of an observed key, and its methods that change a collection by elements | Announces, **calls the implementation that the original class has at that moment**, announces |
| `setObject:forKey:`, `removeObjectForKey:` | The same with the key given, for a mutable dictionary |

- The methods are made by [forwarding §1](forwarding.md)'s `TqCallCatch`, so one handler serves every type of argument.
- They are added when a key is first observed, for the keys that `automaticallyNotifiesObserversForKey:` allows.
- **An object that is never freed** (a constant, a packed pointer) **keeps its class,** which may be in memory that cannot be
  written. Only changes that a program announces are then seen.
- With its last observer gone the object gets its class back. If its class is no longer ours, because a program has changed it,
  it is left as it is.
- On `libobjc2` associated objects lie in a hidden class of the object. After 2.3, `object_setClass` puts our class below it.
  **In 2.3 and before it drops the hidden class, and the associated objects with it.** Which it is, is tried once. There an object
  that has a hidden class gets our methods into that, by `object_replaceMethod_np`, and keeps its class; and one that gets a
  hidden class while observed keeps ours afterwards. Neither tells anything without an observer.
- A made class is sent a message before an object gets it, so that `+initialize` has run. `objc_getProperty` of `libobjc2` retains
  the value under a lock, and an `+initialize` that begins there can wait for that same lock for ever.

## 5. A change

1. `willChangeValueForKey:` finds the observances of that key, in the order that they were made. For each it takes the old value if
   it is asked for, and tells an observer that wants it *before*. It puts all this on a list of the thread.
2. `didChangeValueForKey:` takes the newest entry of that object and key, and tells the observers **in the reverse order.** With no
   entry it does nothing.
3. A change nested in another of the same key is told by itself, so a setter that announces inside an announcing one tells twice.
4. If the original setter raises, its entry is dropped, and nobody is told.

The dictionary of a change is made for each observer: the kind, `new` and `old` by its options with `NSNull` for `nil`, the
indexes, the mark of a notice before. A change of elements has the elements as `new` and `old`; for a set, only those that really
come or go. For a dependent key it is a change of the whole value.

`setValue:forKey:` announces too when it writes a field, unless the class forbids it for the key. So do the proxies of §2, which
call the original implementations between one pair of announcements.

- `NSUserDefaults` announces by itself, and only a value that differs from the one there.
- Removing takes the last observance that fits. One that is not there raises `NSRangeException`.
- An array or a set refuses observers, and has `addObserver:toObjectsAtIndexes:forKeyPath:options:context:`. After a dot, a path
  that begins with an operator is allowed, and nothing in it is observed.
- An object that ends while observed ends quietly.

## 6. The run-time cost of not observing

A flag says whether anything was ever observed. Until then `willChangeValueForKey:` returns at once. No method of an unobserved
object is changed.

## 7. Tests

`Tests/keys/` for coding and `Tests/observing/`, with the change dictionaries as lines of text, exchanged implementations before
and after, removal while a change is told, associated objects, a `CFDictionary` function on an observed dictionary, defaults.
A class made by a program below the observed one is not tested: Apple's Foundation crashes there.

## 8. Open items

1. `NSKeyValueSharedObservers`, new in macOS 14, is not built. No surveyed program imports its class.
2. A class disposed of with `objc_disposeClassPair` leaves its keys in the table of §1. Nothing in the survey does this.
3. Defaults changed by another process, by another `NSUserDefaults` or by `CFPreferences` are not reported
   ([preferences](preferences.md)).
