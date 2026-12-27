<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Signatures, invocations and forwarding

Status: built

How a call is made from a method's type encoding, how a message that no method answers becomes an object, and `NSProxy`.
Details [dynamic §4](../designs/dynamic.md); completes [nsobject §3](nsobject.md).

## 1. One seam over libffi

`Sources/CoreFoundation/TqCall.c` is the one file that includes libffi's header. `TqCall.h` is what others see:

| Function | What it does |
|---|---|
| `TqCallShapeFor(types)` | The *shape* of a call: the encodings of the result and of each argument, their sizes, and what libffi has prepared. `NULL` and the place of the fault if an encoding cannot be read |
| `TqCallMake(shape, function, result, arguments)` | Calls the function |
| `TqCallCatch(shape, handler, context)` | A function to be called with that shape. It calls the handler with the place of the result and of each argument |

- **A shape is kept for ever, by its types without the offsets,** in one table under a lock. Methods have few different ones. So a
  signature is a pointer to a shape, equal signatures are one object, as on a Mac, and nothing can outlive what it needs.
- What `TqCallCatch` gives is kept for ever too. Its users keep one for each shape, or for each method overridden.
- A result shorter than a register is written and read through a whole register, as libffi wants.

| Encoding | To libffi |
|---|---|
| `l`, `L` | 32 bits: the encoding means that, and a 64-bit compiler writes `q` for `long` |
| `@ # : * ^`, `@?` | A pointer |
| `{…}`, `[…]` in it | A structure with each member, arrays written out |
| `(…)` in a structure | Members of the union's size: of `float` or `double` if all its members are, else integers |
| `(…)` alone, a bit field, `A`, `j` | `NSInvalidArgumentException` when the signature is made, as on a Mac |
| `t`, `T`, a structure with no members or with bit fields | A signature, and an exception at the call |

A signature does not say that a method takes a variable list of arguments. On arm64 macOS those lie elsewhere, so such a method
cannot be called or forwarded, by Apple's or by ours.

## 2. `NSMethodSignature` and `NSInvocation`

Both are classes of CoreFoundation, as on a Mac, since programs import them from there.

- `methodSignatureForSelector:` reads the encoding of the method in the object's class. If a class has none it answers `nil`.
- An invocation holds the values of its arguments and of its result, each in a place of its size, in one piece of memory.
- **It holds objects without counting them until `retainArguments`.** From then on it retains objects, copies blocks and C strings,
  those set later too, and releases what they replace.
- `invoke` with no target does nothing and keeps the result that was there. A null selector raises.
- Indexes run from -1, the result, to the last argument. Others raise `NSInvalidArgumentException` with Apple's text.
- `frameLength` is 224 and the size of what goes on the stack.

## 3. A message that no method answers

1. The runtime's hook gives the receiver and the selector.
2. `forwardingTargetForSelector:`: if it answers another object, **the message is sent to that with its registers untouched.**
3. `methodSignatureForSelector:`: with none, `doesNotRecognizeSelector:` raises.
4. The message goes on, registers untouched, to the function that `TqCallCatch` made for the shape. That makes an invocation,
   sends `forwardInvocation:`, and returns the invocation's result, which is zero if nobody set it.

**So no code of ours takes registers apart:** libffi does, in step 4, and steps 1 to 3 need them only kept.

| | ELF | Mach-O |
|---|---|---|
| Step 2 | `objc_proxy_lookup`, which answers the other receiver | `TqForward.S` |
| Steps 3, 4 | `__objc_msg_forward2`, which answers the function | `TqForward.S` |

`Sources/CoreFoundation/TqForward.S` is the assembly for Mach-O: it saves the registers that arguments are in, calls
`TqForwardTo(receiver, selector, &other, structure)`, puts them back with the receiver that it was given, and jumps to the answer. It has one
entry for each instruction set and, on x86-64, a second for a method that returns a structure in memory, whose receiver is the
second argument. arm64 has the place of the structure in a register of its own, which is saved too. An exception passes it by
the frame that it describes to the unwinder.

- `NSObject`'s own `forwardInvocation:` calls `doesNotRecognizeSelector:`, and its `forwardingTargetForSelector:` answers `nil`.
- A class as the receiver takes the same path, with the class methods.
- With no receiver, `class_getMethodImplementation` on ELF gets a function that raises when it is called.

## 4. `NSProxy`

A root class of CoreFoundation. It has making, counting, `class`, `self`, `isProxy`, `hash`, `isEqual:` and `description`.
**All other methods of the protocol `NSObject` are not there**, so they take the path of §3: `isKindOfClass:` and
`respondsToSelector:` are the target's answers. Its own `methodSignatureForSelector:` and `forwardInvocation:` raise.

On ELF it counts as `NSObject` does ([nsobject §2](nsobject.md)).

## 5. Tests

In `Tests/calls/`: signatures by a table of encodings; calls and forwarded messages with each kind of argument and result, more
arguments than there are registers, structures of each class of the calling conventions; exceptions through both; counting; a
proxy.

## 6. Open items

1. On a system that forbids memory that is written and then run, libffi must have its fixed trampolines. FreeBSD permits it by
   default, for each program.
