<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Errors, notices, assertions

Status: built

Details [libraries §7](../designs/libraries.md) and [run loop §8](../designs/run-loop.md). The files are `NSError.m`,
`NSNotification.m` in `Sources/CoreFoundation/` and `NSAssertionHandler.m` in `Sources/Foundation/`. All of it is written.

## 1. `NSError` and `CFError`

One class, which a program may subclass: a domain, a code and a dictionary. A `CFError` is an `NSError`, whatever allocator it is
asked from. `nil` as the domain raises.

- A value is looked for in the dictionary, then asked of the domain's provider
  (`setUserInfoValueProviderForDomain:provider:`), then taken from what the library knows of the domain. The provider is
  called outside the lock.
- `localizedDescription` is the first of these that there is:

  | There is | Text |
  |---|---|
  | `NSLocalizedDescription` | It |
  | `NSLocalizedFailure` | It, and the reason after it if there is one |
  | A sentence of the library for a code of `NSCocoaErrorDomain` | It |
  | A reason | "The operation couldn’t be completed. " and the reason |
  | Nothing | "The operation couldn’t be completed. (*domain* error *code*.)", or with " - *what*" for `NSDescription` |

- `description` is `Error Domain=… Code=… "what" UserInfo={…}`. *What* is the first of `NSDebugDescription`, `NSDescription`,
  `NSLocalizedDescription`, the reason, the library's sentence, the system's text, and `(null)`. An underlying error comes first
  in the braces, with its address.
- **For `NSPOSIXErrorDomain` the reason is the C library's text for the number,** and for `NSMachErrorDomain`, on Mach-O alone,
  Mach's. An `OSStatus` has no text: Apple's names of them are in no source that we may use.
- **The sentences of `NSCocoaErrorDomain` are ours and not Apple's,** which are a resource of its system
  ([provenance §4](../requirements/provenance.md)). They exist for the codes that the libraries themselves give. No test states
  one: a test states that there is a sentence and that it names the file.

## 2. `NSNotificationCenter` and `CFNotificationCenter`

A center is a CoreFoundation object: a lock, an array of observers for each name, and one of those for every name. The default
`NSNotificationCenter` has the local `CFNotificationCenter` inside it, so a post by either reaches the observers of both.

- **Observers are called in the order in which they were added,** over both arrays, by a number that each has.
- A post collects the observers under the lock and calls them outside it. One that is removed meanwhile is not called; one that
  is added meanwhile is not called for this post.
- An observer with a selector is held as a weak reference, so it need not be removed. The pointer is kept beside it, only to
  compare with, since a weak reference answers nothing in `dealloc`. Some of those that are gone are let go with each new observer
  of the same name.
- The object of a registration is compared as a pointer and not held. For a function of CoreFoundation it need not be an object.
- The `NSNotification` is made when the first observer needs one, so a post between functions makes none.
- The same registration made twice is called twice, and one removal takes both away.
- `addObserverForName:object:queue:usingBlock:` answers the registration itself.

## 3. `NSAssertionHandler`

It writes the place to the log, and raises `NSInternalInconsistencyException` with the formatted text as the reason.
Each thread has its own, in its dictionary under `NSAssertionHandlerKey`, where a program may put another.

## 4. Tests

In `Tests/notices/`: each row of the table in §1, a provider, both faces of an error; order, removal and adding while posting,
an observer that is gone, a post by each face.

## 5. Open items

1. The queue of an observer's block needs `NSOperationQueue` (M9).
2. The Darwin and the distributed center reach other processes, and are not here.
