<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Operations and progress

Status: built

`NSOperation`, its two subclasses, `NSOperationQueue` and `NSProgress`. Details [run loop §6](../designs/run-loop.md). Written, not
adapted: `NSOperation.m`, `NSOperationQueue.m` and `NSProgress.m` in `Sources/Foundation/`.

## 1. How a change of state is known

A program's subclass keeps its state itself, and says that it changed by `willChangeValueForKey:` and `didChangeValueForKey:`.

- **`NSOperation` overrides `didChangeValueForKey:`**, and acts on the keys `isFinished`, `isReady` and `isExecuting`, each also without its
  `is`. Nothing is observed, so an operation keeps its class. It then asks the getter, which may be the program's.
- It follows that a subclass that only sets a property, with nobody observing it, is never seen to finish. This is so on a Mac.
- Each key with `is` depends on the one without, and the other way round.

## 2. An operation

| Part | Rule |
|---|---|
| Lock | One for each operation, and none is held while calling out |
| Ready | It is cancelled, or no dependency is unfinished. **The unfinished are counted,** so that a barrier over many operations costs one step for each |
| Dependencies | Retained by the dependent. The other end holds the dependent weakly. Both ends are under one lock for all operations |
| `start` | Raises if it is not ready or executes; does nothing if it is finished; finishes at once, without `main`, if it is cancelled |
| An exception in `main` | Leaves `start`, and the operation executes for ever, as on a Mac |
| Finished | Happens once: dependents count down, the queue lets go, those who wait are woken, and then the completion block is called on a global queue and released |
| Cancelling | Sets a mark. It is announced each time until the operation is finished |

A dependency is counted from the time it is added: the edge is entered first and the other's `isFinished` asked afterwards, so that an end
between the two is not missed. An edge counts down once.

## 3. A queue

A queue is a list of entries in the order of their adding, under one lock, and a queue of libdispatch that has the threads: a concurrent one of
its own, the main one, or the program's.

An entry is given to libdispatch when all of this holds:

1. The queue is not suspended, and fewer than the maximum run.
2. The operation has said that it is ready. That is asked without the lock when it is added and on each announcement, and kept as a mark
   with a count of the announcements.
3. No barrier stands before it. A barrier itself goes when it is the first.
4. None of a higher priority qualifies. Among equals the first added goes.

- **Before `start` readiness is asked again.** If it is gone, and no announcement came meanwhile, the entry waits again.
- An entry retains its operation and its queue, so a queue that nobody holds finishes its work.
- An entry leaves the list when its operation is finished, not when `start` returns.
- The main queue runs one at a time in the main run loop, and ignores being suspended.
- `currentQueue` is known from the thread while `start` runs; on the main thread it is the main queue otherwise.
- `operationCount` and `operations` are announced at each adding and leaving.
- The queue's `progress` counts finished operations once the program has given it a total.

`addObserverForName:object:queue:usingBlock:` of `NSNotificationCenter` adds an operation to the queue and waits for it. CoreFoundation, which
has the center, sends it messages by name.

## 4. Progress

One lock for all trees. A value is changed and all that follows from it computed under the lock; announcements are made around it without the
lock, from the leaf to the root.

- The fraction of a node is what it has completed and, for each child, the child's fraction of its portion, over the total.
- A total of 0 with nothing completed, or a negative number, is indeterminate.
- **A child that finishes is let go,** and its portion becomes completed units of the parent.
- `becomeCurrentWithPendingUnitCount:` is known from the thread. The first progress made with `progressWithTotalUnitCount:` meanwhile takes
  the units; if none does, they are completed when it resigns.
- Cancelling, pausing and resuming go down to the children, and each handler is called on a global queue. One that is set
  too late is called at once.
- `publish` and the subscribers do nothing: no service carries progress between processes.

## 5. Tests

`Tests/operations/` and `Tests/progress/`. Order is tested with a maximum of 1. No test relies on how long something takes.
