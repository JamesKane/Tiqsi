<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Processes

Status: built

`NSTask`, in `Sources/Foundation/NSTask.m`. Details [run loop §7](../designs/run-loop.md). Written, not adapted.

## 1. What a child gets

`posix_spawn`, with file actions and attributes:

| | |
|---|---|
| Descriptors | 0, 1 and 2 as set: a handle's, or the child's end of a pipe. **No other.** On a Mac `POSIX_SPAWN_CLOEXEC_DEFAULT` closes the rest, on FreeBSD and Linux an action that closes from 3 on |
| A null object | The null device |
| Signals | The default for all, and none blocked |
| Group | Of its own, with the child's number |
| Folder | `currentDirectoryPath`, by an action; the parent's own does not change |
| Environment | As set, or the parent's |

- Descriptors that are themselves 0, 1 or 2 are first duplicated above 2, so that the order of the actions does not matter.
- **After the start the parent closes its copy of the child's end of each pipe,** or a reader would never see the end.
- The file is checked before: a missing one or one that is not executable is `NSFileNoSuchFileError` with its path; other errors are the
  system's. `launch` raises for the first, with Apple's text.

## 2. Its end

- A monitor of one process ([wait-set §5](wait-set.md)) tells of the end. **The child stays a zombie until our own `waitpid` for its
  number,** so its number cannot be reused before, and an end that comes before the monitor is made is still found: the monitor is made, and
  then the child is asked once.
- If the system cannot watch the process, a thread waits for it.
- The first of monitor, first question and `waitUntilExit` that gets the status records it under the task's lock. The others see it there.
- If a program has reaped the child itself, or ignores `SIGCHLD`, `waitpid` fails and the task ends with status 0.
- No handler of a signal is installed.

At the end, in this order: the status is kept and `isRunning` is `NO`; the termination handler is called on a global queue and let go; or, if there
was none, `NSTaskDidTerminateNotification` is posted on the thread that launched, in its run loop's common modes.

**A task with a handler posts no notice.** A task that runs retains itself.

## 3. Waiting and signals

- `waitUntilExit` runs the thread's loop in the default mode until the task is over, so timers and notices go on.
- `terminate` and `interrupt` send `SIGTERM` and `SIGINT` to the child alone. After its end they do nothing.
- `suspend` and `resume` count. The first and the last send `SIGSTOP` and `SIGCONT`.
- **A task that was not launched gets no signal, and `suspend` answers `NO`.** On a Mac it signals the process 0, which is the
  caller's own group.

## 4. Tests

`Tests/tasks/`, with `/bin/sh` and `/bin/sleep`, which every system has.
