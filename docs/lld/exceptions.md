<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Exceptions

Status: built

`NSException`, its way through code of three languages, and what our own code does when one passes. Details
[libraries §6](../designs/libraries.md); serves [binary interface §9](../requirements/binary-interface.md).

## 1. What holds without work of ours

`@throw`, `@catch` and the unwinding are the compiler's and the runtime's. A trial with a class of our own gives the same
answers on a Mac, on FreeBSD for amd64 and aarch64 with the `libobjc2` of its ports, and on Linux aarch64:

- An exception passes frames of C and of C++, and runs their clean-up and destructors.
- C++ catches it by `catch (...)`, throws it on, and in Objective-C++ catches it by its class.
- A C++ exception passes `@finally` and a typed `@catch`, and is caught by `@catch (...)`. `@catch (id)` does not catch it.

`_OBJC_EHTYPE_$_NSException`, which eleven programs import, is made by the compiler for an interface with the attribute
`objc_exception`. It is exported from CoreFoundation.

## 2. `libobjc2` after `@finally`

**On `libobjc2` a C++ exception that Objective-C code catches or passes by `@finally` ends the process, if an Objective-C
exception has passed a `@finally` in the same thread before.** The runtime keeps an entry for the first in its list of caught
exceptions, and calls `abort` when it meets a foreign exception with that list not empty. The same happens while a handler of
an Objective-C exception is running. Trials show both on FreeBSD for each instruction set. A Mac does neither.

**The entry is also used after it is freed, with no C++ in the program:** when an exception that passed a `@finally` is
caught inside the handler of another. `objc_end_catch` leaves the entry in the list, `objc_begin_catch` then links it to
itself, and the list keeps it when it is freed. The address sanitizer shows it; without it the program may seem to work.

1. **Our own code uses no `@finally` and no `@throw;`.** Clean-up is by `__attribute__((cleanup))`, which leaves nothing in that
   list, or by `@catch (id e)` and `@throw e`. A trial shows that neither leads to the defect.
2. A program that uses `@finally` and catches C++ exceptions in a `.m` file meets the first defect. In a `.mm` file the C++
   runtime does the catching, and it is not met.
3. The repair is `libobjc2`'s: `objc_end_catch` takes the entry off the list when the last handler of an exception that is
   thrown on is left, and `objc_begin_catch` gives a C++ exception to the C++ runtime while only Objective-C ones are caught.
   With both, every trial passes, and `libobjc2`'s own tests too.
4. The test of it, `objects.cpp_exception_after_finally`, is admitted when `libobjc2` is repaired. Until then this section is
   the record. No configuration may leave a test out for a defect ([oracle §5](../requirements/oracle.md)).

## 3. `NSException`

- It holds a name, a reason, user information, and the return addresses of the stack at the throw. The addresses are taken by
  `raise`, by the unwinder, and by a preprocessor of the runtime for an `@throw`, where the runtime has one (Mach-O,
  `objc_setExceptionPreprocessor`).
- `raise` is `@throw self`. Code of ours raises by `TqRaise`, whose text is ASCII and formatted by the C library.
- `callStackSymbols` has a line for each address: its number, itself, and the name of the function with the distance from its
  start, if the system knows one. Both lists are `nil` before the throw.
- A program's subclass is thrown as itself. Any object can be thrown.

The names of the standard exceptions are constant strings whose text is their name.

## 4. One that nothing catches

1. The runtime calls its uncaught handler, which is ours: `objc_setUncaughtExceptionHandler`, in both runtimes.
2. It writes `*** Terminating app due to uncaught exception 'NAME', reason: 'REASON'` and the stack to standard error, then
   calls the function that the program gave to `NSSetUncaughtExceptionHandler`, and then the process ends by `abort`. **That
   order is the Mac's:** the message comes before the program's handler.
3. For an object that is no `NSException` it writes the object's class.
4. **On Linux for aarch64 GCC's unwinder does not serve:** `_Unwind_RaiseException` gives back an undefined value at the end
   of the stack, so `libobjc2` does not call the handler. The Linux container uses LLVM's unwinder and C++ library, as
   FreeBSD does.

Tests of this run in a child process ([harness §2.2](harness.md)).

## 5. Rules for our code

1. **Every C file is compiled with `-fexceptions`,** so that frames of ours are passed and `cleanup` runs.
2. **A function that calls out to a program holds no lock.** Where that cannot be, the lock is released by `cleanup`.
3. A structure is consistent before each call out: a collection that asks a program's `isEqual:` has not half moved its
   elements.
4. A constructor that raises gives back what it has made, by `cleanup`.
5. No exception may leave `dealloc`, or a function that libdispatch or a thread calls first.

## 6. Tests

In `Tests/exceptions/`, with a C, a C++ and an Objective-C++ file beside the cases: each line of §1; an `NSException` with its
name, reason and information after each; the uncaught message and handler; `+raise:format:`. The build takes `.cc` and
`.mm` files in a test's folder for this, and nothing else of the project is C++. A case itself is C or Objective-C.

## 7. Open items

1. The defects of §2 are in `libobjc2`'s newest source. Its issue 320 describes the first.
