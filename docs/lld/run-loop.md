<!-- SPDX-License-Identifier: BSD-2-Clause -->

# The run loop

Status: built

`CFRunLoop`, `NSRunLoop`, `NSTimer`, and what is performed on a thread. Details [run loop §2, §3](../designs/run-loop.md). What a
loop waits in is [wait-set](wait-set.md). The files are `CFRunLoop.m`, `TqRunLoop.h`, `NSRunLoop.m`, `NSTimer.m` and
`CFFileDescriptor.c` in `Sources/CoreFoundation/`; the order of a pass is observed on a Mac and stated by tests.

## 1. Objects

| Object | Holds |
|---|---|
| The loop, `TqRunLoop` | Its modes, the items added to the common modes, blocks, performs (§6), the run that is going on |
| A mode | A name, whether it is common, its sources, observers and timers, and its wait set, made at the first wait |
| A source, an observer, a timer | A context with the program's functions, an order, whether it is valid, the loops that it is in |

- **A loop is an `NSRunLoop`.** `NSRunLoop` is an abstract class and `TqRunLoop` the one subclass, so `getCFRunLoop` answers the
  receiver. A timer is an `NSTimer` in the same way.
- A mode is made when something is added to it, and lives as long as its loop.
- The name of the common modes is no mode. What is added under it goes into each mode that is common, and into the list from which
  a mode that becomes common later is filled.
- A source may be in many loops; an observer and a timer in one, and adding it to a second does nothing.

## 2. One lock

**All loops, modes and items are under one lock of the process.** A source and its loops point at each other, so a lock for each
would need an order that the public functions do not give. It is held for list work alone: never while something of the program is
called, never while an object of the program can be released, and never while a loop waits.

- A name is copied before the lock is taken, so that comparing it calls nothing of the program's.
- What is taken out of a list is released after the lock is given back.
- What will be called is first collected and retained, then called one by one, and each is asked again, under the lock, whether it is
  still valid and still in the mode.

## 3. A run and a pass

`CFRunLoopRunInMode` answers `Finished` at once, with no observer called, if the mode is empty: no source, no timer, no block
waiting for it, and it is not a common mode of the main loop, which the main queue keeps alive. Else it calls the observers of
entry, makes passes, and calls those of exit. A pass:

1. Observers: before timers; before sources.
2. Blocks.
3. Sources of version 0 that are signalled, by order. A run that ends after one source calls one. If any was called, blocks again.
4. The main queue, if it is ready and was not served in the last pass; then on to step 8.
5. If a source was called in step 3, or the run has no time, step 6 looks and does not wait, and its observers are not called.
6. Observers: before waiting. **Wait** until the first timer, the end of the run, a wake-up or an event. Observers: after waiting.
7. By what ended the wait: the timers that are due; or the main queue; or the source of version 1 or the descriptor.
8. Blocks.
9. The run ends, by the first of these that holds: a source was handled and the caller wants to know; the time is over; it was
   stopped; the mode is empty.

- **A stop is for the run that is going on, the innermost.** Without a run it does nothing. So does a wake-up.
- A wake-up that comes between the start of a pass and its wait ends that wait at once. One that comes after the wait is
  forgotten, since the next pass looks at everything.
- **The main queue counts as a source,** is served on the main thread in the common modes only, and not again by a run that is made
  from inside one of its blocks.
- **Each call of the program has an autorelease pool of its own.**
- The state of a run is in a frame on the stack: whether it was stopped, and the run it is nested in. It is taken off by a clean-up,
  so an exception may leave the loop from any callback.

## 4. Timers

- A timer has the date that it answers and a time of the monotonic clock, taken from the date when the date is set. Setting the
  system's clock moves no timer. A date in the past gives the time of now.
- Those that are due are called by time; among equals a Mac's order varies, and ours is that of adding. The `order` of a timer is kept
  and has no effect, as on a Mac.
- One that does not repeat is invalid after its call, also if the call set another date. One that repeats and was not moved by its
  call is next due at the first multiple of the interval, from the time at which it was due, that lies in the future.
- A timer that is being called is not due for a run inside its call.
- The loop waits until the least sum of time and tolerance. The tolerance of a repeating timer is at most half its interval.
- An interval of `NSTimer` below 0.0001 is 0.0001. That of one that does not repeat is answered as 0.
- When a timer is due and an event is ready in each pass, they take turns.

## 5. Which thread

The loop of a thread is in thread-local storage and ends with the thread: its items are taken out of it, and what waits for a
perform is told. The main loop is a static pointer, so any thread may ask for it. `NSThread` makes the loop of a thread before it
starts, so that something can be performed on it from outside.

## 6. Performs

| Call | Is |
|---|---|
| `performSelector:withObject:afterDelay:inModes:` | A timer of the thread's loop. A cancel looks through the loop's timers for an equal target, selector and argument |
| `performSelector:onThread:…`, `performSelector:target:argument:order:modes:` | An entry of the loop's list of performs |

A loop has one source for the whole list, in each mode that an entry names, and signals it for a new entry. It calls all entries of
the mode, by order and then by age. With `waitUntilDone` the caller waits on a condition; on its own thread the call is made at
once. If the thread ends first, the caller gets an exception.

## 7. Descriptors

`CFFileDescriptor` has one source, which has a descriptor and the callbacks that are enabled. Enabling one tells the wait set of
each mode that the source is in. A callback is disabled before it is made.

## 8. Tests

In `Tests/loops/`: a line of letters for the activities and calls of each case of §3, compared whole; each rule of §4; common
modes; a wake-up from another thread; performs on a thread, waited for or not; exceptions through a loop; the main queue in a loop of
the program's own, in `CFRunLoopRun`, and in a run inside a callback that does not return.
