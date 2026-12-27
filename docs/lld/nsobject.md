<!-- SPDX-License-Identifier: BSD-2-Clause -->

# NSObject and the autorelease pool

Status: built

Which build defines how much of `NSObject`. Details [libraries §6](../designs/libraries.md); answers
[binary interface §10](../requirements/binary-interface.md) item 2. In `NSObject.m` and
`Sources/Foundation/NSAutoreleasePool.m`.

## 1. The division

| Methods | ELF | Mach-O |
|---|---|---|
| Making, counting, class, equality, `performSelector:` and its two forms, `methodForSelector:`, conforming | Ours, in the class | The runtime's |
| `doesNotRecognizeSelector:` | Ours | **Ours, in a category:** the runtime's ends the process, and Foundation's raises `NSInvalidArgumentException` |
| `description`, `debugDescription` | Ours | Ours, in the same category |
| `forwardingTargetForSelector:` | Ours | The method is the runtime's. **Calling it and sending the message on is ours** ([forwarding §3](forwarding.md)) |
| `methodSignatureForSelector:`, `forwardInvocation:` | Ours | Ours, in the category `TqForwarding` |
| What Foundation adds: `className`, key-value coding, delayed performs and the rest | Categories in the file of their subject, the same in both | The same |

- **A method that is ours in both builds is in a category,** compiled twice. What only ELF has is in
  the class's `@implementation`, under `TQ_DEFINES_NSOBJECT`.
- On Mach-O the category replaces methods of a class in another image. The runtime applies it when CoreFoundation is loaded,
  before any code of a program. Only `doesNotRecognizeSelector:`, `description`, `debugDescription`,
  `methodSignatureForSelector:` and `forwardInvocation:` may be replaced so, with their class methods.
- The public header declares for ELF what `<objc/NSObject.h>` declares on a Mac, method for method. A method enters it when
  it is built.

`allocWithZone:`, `copyWithZone:` and `zone` take or give a zone and ignore it. `+alloc` calls `+allocWithZone:`, because
surveyed programs override the latter.

## 2. Counting on `libobjc2`

- `_ARCCompliantRetainRelease` marks the class, so the runtime counts without messages where a class does not override the
  counting. It checks that for each class.
- **`_objc_weak_load` is set** ([constants §6](constants.md)): it answers the object while its `retainCount` is above zero.
- Apple's runtime asks a class that counts for itself `retainWeakReference`, and `libobjc2` does not. The hook asks it for us.
- **A class's own `autorelease` is not called:** the compiler makes `objc_autorelease` of the message, and `libobjc2` puts the
  object into the pool without asking its class, where Apple's asks. The pool's release does call the class's own `release`.

## 3. A message that no one answers

`class_getMethodImplementation` and a message send end in the runtime's forwarding hook, which is ours in both builds:

| Build | Set by |
|---|---|
| ELF | `__objc_msg_forward2`, and `objc_proxy_lookup` for `forwardingTargetForSelector:` |
| Mach-O | `objc_setForwardHandler`, with one entry in assembly for each place of the arguments |

What happens then is in [forwarding §3](forwarding.md). It ends in `doesNotRecognizeSelector:` if nobody takes the message.
Both raise an exception that the caller catches. The reason is Apple's text:
`-[NSObject length]: unrecognized selector sent to instance 0x…`, and with `+` and `class` for a class.

## 4. The autorelease pool

`NSAutoreleasePool` is a face of `objc_autoreleasePoolPush` and `objc_autoreleasePoolPop`, which `@autoreleasepool` uses too.
So the two nest in each other in any order.

- An instance holds the token of its push. `drain` and `release` pop it and end the instance; `retain` of a pool
  raises, and so does `autorelease` on Mach-O (§2).
- `+addObject:` and `-addObject:` are `objc_autorelease`: they add to the innermost pool.
- **On ELF it has the method `_ARCCompatibleAutoreleasePool`.** Without it `libobjc2` takes a class of this name for the owner
  of all pools, and sends it messages for each object.
- An object that is autoreleased with no pool is freed when its thread ends. Apple's prints nothing, and so do we.

## 5. The hooks, together

`TqSetRuntimeHooks` sets, once, before a program's code: `_objc_weak_load`, the forwarding hook, the handler of
[exceptions §4](exceptions.md), what a change during enumeration raises ([hash-tables §5](hash-tables.md)), and the methods of
blocks (§7). On ELF it is called from the one `+load` ([constants §4](constants.md)), and on Mach-O from a
constructor of CoreFoundation.

A program may set the same hooks after us, and then answers for them.

## 6. Tests

In `Tests/objects/`: each method of the root class, on an instance and on the class; an unknown message to both, caught by
name; a class that overrides the counting, and `retainWeakReference`; pools nested in both ways; `+allocWithZone:` overridden.

## 7. Blocks

A block is an object, and a program keeps it in an array, copies it and autoreleases it. The runtime has the classes.

- On ELF they are made subclasses of `NSObject` by `objc_create_block_classes_as_subclasses_of`, and the base class gets `copy`,
  `copyWithZone:`, `retain` and `release`, which are the functions of the blocks runtime. One on the stack is not counted.
- On Mach-O the four classes are there and lack only `copy` and `copyWithZone:`. Each gets them if it has none.
- On ELF `objc_enumerationMutation` is a weak function of the runtime's that ends the process. CoreFoundation exports one that
  raises. The program finds it if CoreFoundation is before the runtime in its list of libraries, which is the order that a
  linker gets from `-lTiqsiFoundation -lTiqsiCoreFoundation -lobjc`.
