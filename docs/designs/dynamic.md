<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Key-value coding, observing and forwarding

Status: designed, not built

The parts of Foundation that work on a program's own classes through the runtime. Serves tier 3's key-value coding
and observing, `NSInvocation` and `NSUndoManager`, and is what `NSPredicate`, `NSSortDescriptor` and `NSOperation`
stand on ([surface §4](../requirements/surface.md)).

## 1. The rule

**Only public functions of the runtime are used,** in both builds. What the two runtimes offer differently, which is
the forwarding hook alone, is behind the runtime header ([binary interface §1](../requirements/binary-interface.md)).

## 2. Key-value coding

- A key is resolved for a class once, to an *accessor*: a method and the type it takes, or a field, in the order that
  Apple documents. The result is kept for the class and key.
- **What is kept is the selector and not the implementation,** so that a method that a program exchanges later is the
  one called.
- Scalars and the common structures are boxed and unboxed by one function, from the type encoding. `NSInvocation`
  uses the same one.
- Collections answer the collection operators by overriding `valueForKeyPath:`.

## 3. Observing

1. **An observed object is given a subclass of its class, made while running,** which overrides the setters of the
   observed keys and answers `class` with the original.
2. An overriding setter announces the change, calls the original implementation, and announces again.
3. **The implementation is looked up at the call, in the original class,** so exchanging it before or after
   observing begins gives the same result.
4. A change that a program announces itself, by `willChangeValueForKey:`, takes the same path.
5. Observers are held in a table beside the object, not in it: `NSObject` has no field for them.
6. **CoreFoundation's functions still work on an observed object** of a bridged class: its class is no longer one of
   ours, so they send messages ([libraries §4](libraries.md)).

## 4. Invocations and forwarding

- **Calling** is libffi's work: from a method signature it prepares a call, on each instruction set and in each
  calling convention.
- **Catching** an unknown message differs:

| | ELF, `libobjc2` | Mach-O |
|---|---|---|
| The hook | A function that is given the receiver and the selector, and returns an implementation | One function that is jumped to with the message's registers as they were |
| What we supply | An implementation made by libffi for the signature | An entry in assembly for each instruction set, which saves the registers into the invocation |

- Above the hook both are one path: `forwardingTargetForSelector:`, `methodSignatureForSelector:`,
  `forwardInvocation:`, `doesNotRecognizeSelector:`.
- **Why libffi:** our own would be four pieces of assembly with the rules for structures of each convention, which
  are where mistakes hide. The dependency is small, MIT, in FreeBSD's ports, and on a Mac it loads only `libSystem`.

## 5. The undo manager

`NSUndoManager` records invocations. `prepareWithInvocationTarget:` answers a proxy that catches the next message by
§4. A group closes at the end of a pass of the run loop, by an observer of it ([run loop](run-loop.md)). Otorongo's
tests of `OtoUndo` describe it, where the oracle agrees.

## 6. Low-level designs

| LLD | Milestone | Why it needs one |
|---|---|---|
| `key-value` | M8 | Making and keeping the subclasses, dependent keys, removal while a change is announced, a class that two libraries observe, a program that replaces an object's class itself |
| `forwarding` | M8 | Assembly for two instruction sets, results returned in memory, the life of prepared calls |
| `predicates` | M9 | The grammar of a predicate's format, and comparing values of different types; it reads by §2 |

`NSSortDescriptor`, `NSValueTransformer` and `NSUndoManager` need none.

## 7. Open items

1. **libffi is the owner's to confirm** ([roadmap §5](../roadmap.md)). In the personality it must be in the runtime
   bundle.
2. An implementation that libffi makes for the ELF hook needs memory that is written and then run. Which of
   libffi's ways FreeBSD permits is for `forwarding`.
