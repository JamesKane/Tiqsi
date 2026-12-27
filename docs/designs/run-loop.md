<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Threads, the run loop and what waits on it

Status: designed, not built

Serves tier 1's threads and loop, and tier 2's operations and processes ([surface §3, §4](../requirements/surface.md)).

## 1. The rule

**`CFRunLoop` is the one run loop, and there is one for each thread.** `NSRunLoop`, `NSTimer`, delayed performs,
streams and ports are faces or clients of it. Nothing else in the libraries blocks a thread to wait for events.

## 2. Two parts

| Part | Knows | Does not know |
|---|---|---|
| **The loop:** modes, sources, timers, observers, the order of a pass | What to call, and when | What the system waits on |
| **The wait set:** add and remove a thing to wait for, wait until a deadline, wake from another thread | `kqueue`, `epoll` or Mach ports | Modes, callbacks |

The loop is one file for all systems. The wait set is in the platform seam
([binary interface §8](../requirements/binary-interface.md)):

| | FreeBSD | Linux | Mach-O |
|---|---|---|---|
| Waits in | `kqueue` | `epoll` | `kqueue`, with Mach port sets in it |
| Is woken by | A user event | `eventfd` | A Mach port |
| Can wait for | Descriptors | Descriptors | Mach ports and descriptors |

**Timers are the loop's.** The wait set is given only the nearest deadline, so a timer's order and tolerance are the
same on every system.

## 3. What holds during a pass

1. **The loop may be entered again from any callback, to any depth.** A program that never returns from the notice
   of its launch is this case. So no state of a pass is kept outside its own frame, except what a nested pass must
   see.
2. **No lock is held while calling out.**
3. A source, timer or observer that is removed during a pass is not called afterwards in that pass, and one that is
   added is seen by the next.
4. The order of observers, sources, timers and the main queue in a pass is Apple's, recorded by tests.
5. **An exception may leave the loop through a callback,** and the loop can be run again after it.

## 4. The main queue

libdispatch's main queue drains on the main thread's loop in the common modes. libdispatch offers CoreFoundation an
interface for this: a thing to wait on (a port on a Mac, a descriptor on FreeBSD and Linux) and a function to call
when it is ready. The wait set treats it as one more source. The
loop does not drain the queue again from inside a block of the queue.

## 5. Descriptors, for kits

`CFFileDescriptor` is public on a Mac, and is the way a kit puts a descriptor on the loop. No surveyed program
imports it. It is built all the same, because Otorongo's AppKit waits on its Wayland connection and on service
sockets.

## 6. Operations

- An operation queue is a scheduler over libdispatch: it decides which operation is ready, and libdispatch has the
  threads.
- **An operation's state is known by observing its keys,** because a program's subclass of `NSOperation` reports
  its own state so. This is why M8 comes first.
- The main operation queue runs on the main queue, and so on the main loop.

## 7. Processes and ports

- **`NSTask` starts a process with `posix_spawn`** and learns of its end from the system's event for one process,
  through libdispatch. It installs no handler of `SIGCHLD` and never waits for "any child", because the program
  may have children of its own.
- `CFMachPort` exists in the Mach-O build only.
- `CFMessagePort` is a Mach port there. Natively it is a Unix socket in the session's runtime folder, and works
  between processes that use Tiqsi.

## 8. Threads and notices

- `NSThread` is a `pthread`. The `NSThread` of a thread that something else created is made when it is first asked
  for.
- `NSLock`, `NSCondition` and `NSRecursiveLock` are the system's own, with Apple's behaviour on misuse.
- **`NSNotificationCenter` and the local `CFNotificationCenter` are one table.** Observers are called outside its
  lock, on the posting thread, in the order they were added.

## 9. Low-level designs

| LLD | Milestone | Why it needs one |
|---|---|---|
| `run-loop` | M5 | The steps of a pass, nested passes, common modes, waking, the locks; the largest group of CoreFoundation's imports |
| `wait-set` | M5 | One interface over three systems, and the main queue's handle on each |
| `streams` | M5 | The states of a stream, scheduling it on a loop, a program's subclass of `NSInputStream` behind `CFReadStream` |
| `operations` | M9 | Readiness, dependencies, cancelling and priorities, driven by observed keys |
| `processes` | M9 | What a child inherits, and the race between its end and its being watched |
| `local-ports` | M9 | The message's bytes and the finding of a name, natively |

Threads, locks, timers and the notification centre need none.

## 10. Open items

1. libdispatch's interface for the loop is private to it, though exported. It is read from its published source;
   that it works on FreeBSD's port is not tried.
2. Whether `CFMessagePort` natively finds names through Otorongo's `bootstrapd` or by a path of its own is for
   `local-ports`.
