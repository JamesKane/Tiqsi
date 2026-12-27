<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Streams

Status: built

`CFReadStream` and `CFWriteStream`, which are `NSInputStream` and `NSOutputStream`. Serves
[surface §3](../requirements/surface.md). The files are `TqStream.h`, `CFStream.m`, `TqMemoryStreams.c`, `TqFileStreams.c` and `NSStream.m`, in
`Sources/CoreFoundation/`.

## 1. A stream and what is behind it

`TqStream` is one structure for both directions: a status, an error, a client, where it is scheduled, and a table of functions for
what is behind it:

| Function | Answers |
|---|---|
| `open`, `close`, `end` | Whether it could be opened; nothing; nothing |
| `read`, `write` | How many bytes; 0 at the end; less than 0 for an error. It may wait |
| `ready` | Whether a read or a write would not wait. The end and an error are ready |
| `over` | Whether nothing is left to be read |
| `peek` | The bytes themselves, without a copy, if they are in memory |
| `copy_property`, `set_property` | A value; whether it was taken |

There is one table each for bytes in memory, a buffer of the program's, a growing memory, and the two ends of a bound pair. Files
are another (§8).

## 2. Status

| From | By | To |
|---|---|---|
| Not open | Open | Open, or error |
| Open | A read that takes the last bytes of a memory, or a read of 0 | At end |
| Open | A write of 0 bytes, as on a Mac | At end |
| Open | An error | Error |
| Any but not open | Close | Closed, for good: it is not opened again |

Reading or writing gives -1 unless the stream is open; at the end a read gives 0. A write past a buffer of the program's writes
nothing and is `ENOMEM`.

**The end of a bound pair is seen in two steps,** as on a Mac: the read answers 0, and the status changes when the event is told, or
at once if there is no client.

## 3. Events

A client is a function or a delegate, and the events that it wants. An event is a bit that is pending; it is told once, on a loop
where the stream is scheduled or on its queue.

- Opening makes *opened* pending, and *bytes* or *room* if the stream is ready.
- After *bytes* was told, it is pending again only when the program has read or, on a pair, the other end has written, and there is
  something to read. The same holds for *room* and writing. **So a program that does not read is told once.**
- The end and an error are pending once.
- A stream has one source of version 0, which it adds where it is scheduled, signals, and whose loops it wakes. The call tells the
  pending events in the order opened, bytes, room, error, end; each is asked for again before it is told, since the call before may
  have closed the stream. The stream is held during the call.

## 4. A bound pair

A ring of bytes with a lock and a condition, held by both ends. A write waits while it is full, and a read while it is empty. When the
writer is closed, the reader gets what is left and then the end. When the reader is closed, a write answers -1.

## 5. A program's own stream

A program's subclass of `NSInputStream` or `NSOutputStream` overrides the primitives: `open`, `close`, `read:maxLength:` or
`write:maxLength:`, `hasBytesAvailable` or `hasSpaceAvailable`, `streamStatus`, `streamError`, and those of the delegate and the loop.
The functions of CoreFoundation send it these messages. An initialiser of `NSInputStream` on such a class does nothing but
`init`; on the class itself it gives a stream of ours in its place.

A client of CoreFoundation is given to such a stream only if the class has `_setCFClientFlags:callback:context:`,
`_scheduleInCFRunLoop:forMode:` and `_unscheduleFromCFRunLoop:forMode:`, which programs write for a Mac though Apple does not
document them. Without them `CFReadStreamSetClient` answers false.

## 6. Tests

In `Tests/streams/`: each row of §2 and §3 as a line of letters, on both faces; a pair in one thread and in two; a program's
subclass behind the functions.

## 7. Open items

1. Streams on sockets are not built. No surveyed program asks for them.

## 8. Files

A stream on a file keeps its path and opens the file when the stream is opened, so a missing file is an error of `open` and not of
making the stream. A writer truncates the file, or appends if `AppendToFile` was set before. A plain file is always ready; a named
pipe is asked with `poll`. The end is seen by a read that gives 0.

`FileCurrentOffset` is where the next byte is read or written, and may be set. A stream that appends has none.
