<!-- SPDX-License-Identifier: BSD-2-Clause -->

# The wait set

Status: built

What a run loop waits in. Details [run loop §2](../designs/run-loop.md). The interface is `TqWaitSet.h`, and the file
`TqWaitSet.c`, in `Sources/CoreFoundation/`. It knows nothing of loops.

## 1. Interface

| Function | Does |
|---|---|
| `TqWaitSetOpen`, `TqWaitSetClose` | Makes and ends one |
| `TqWaitSetDescriptor(set, fd, old, new)` | Says what of a descriptor is waited for: reading, writing, both or nothing |
| `TqWaitSetPort(set, port, in)` | The same for a Mach port. Mach-O only |
| `TqWaitSetRing(set)` | Ends a wait, from any thread |
| `TqWaitSetWait(set, nanoseconds)` | One event: time, bell, a descriptor with what it is ready for, or a port |

- Everything but the wait may be called while another thread waits.
- **An event is a state and not an edge:** what is not read is reported again. One event is given for each call, and the system takes
  the ready ones in turn.
- An error or the end of a stream makes a descriptor ready for whatever is waited for.
- A signal does not end a wait. The rest of the time is waited.

## 2. On each system

| | FreeBSD and Mach-O | Linux |
|---|---|---|
| Set | `kqueue`; reading and writing are two filters | `epoll`, one entry for a descriptor |
| Bell | `EVFILT_USER`, cleared when it is reported | An `eventfd`, which is read |
| Port | `EVFILT_MACHPORT` | None |
| Time | A `timespec` | `epoll_pwait2` where the kernel has it, else milliseconds, rounded up |

A set has a descriptor of the process, closed on `exec`. After a `fork` without `exec` a loop cannot be used, as on a Mac.

## 3. The main queue

libdispatch gives CoreFoundation a handle to wait on and a function to call. They are exported and are in none of its public
headers; ours are declared in `TqMainQueue.c`, from its published source.

| | Handle | Before the function is called |
|---|---|---|
| Mach-O | A port | Its message is received, and given to the function |
| Linux | An `eventfd` | It is read |
| FreeBSD, newer libdispatch | An `eventfd` | It is read |
| FreeBSD, libdispatch 6.1 | A pipe. The function answers the writing end, since it cuts off the half of its value that has the reading one; the other end is found with `fcntl(F_KINFO)` | It is read until it is empty |

The loop has the handle in the wait set of a mode only while the queue may be served there ([run-loop §3](run-loop.md)), or it
would be reported without end.

## 4. Tests

Through the loop, in `Tests/loops/`: a descriptor ready to read, to write and at its end; two sources on one descriptor; a change
from another thread during a wait. The wait set has no public face, so nothing states it alone.
