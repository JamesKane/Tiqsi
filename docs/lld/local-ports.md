<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Message ports

Status: built

`CFMessagePort` and `CFMachPort`. Details [run loop §7](../designs/run-loop.md). Written, not adapted: `CFMessagePort.m` and `CFMachPort.m` in
`Sources/CoreFoundation/`.

## 1. One transport

**A message port is a Unix socket in both builds.** Both of its ends use this library, so nothing outside sees what lies between them, one
code is tested on every system, and a native program and a program of a Mac can reach each other. It needs no registry of names: no
service has to run.

`CFMachPort` is a Mach port and exists where the kernel has them. Natively `CFMachPortCreate` answers `NULL`, so nothing can be made from one.

## 2. Finding a name

- The folder is `tiqsi-ports` in `$XDG_RUNTIME_DIR`, or in the person's temporary folder with their number at its end. It is made with mode 0700. **One
  that is not a folder, belongs to somebody else or is open to others is not used,** and then no port can be made.
- A name is any string, and a socket's path may have little more than 100 bytes. So the file's name is the 128 bits of FNV-1a over the name in UTF-8, in
  hexadecimal. The name itself is sent when a connection begins, and a wrong one ends it.
- Beside the socket is a file that the owner locks with `flock`. **Who has the lock owns the name.** A socket without an owner is a remainder of a
  process that died, and is replaced.
- Making a local port of a name that this process has gives the same port. If another process has it, `NULL`.
- Making a remote port connects. With no listener the answer is `NULL`. There is one remote object for each name in a process while it is held.

## 3. The bytes

Little-endian. A frame is a header of 24 bytes and its data:

| At | Size | |
|---|---|---|
| 0 | 4 | `TqP1` |
| 4 | 1 | Kind: 1 name, 2 request, 3 reply |
| 5 | 1 | 1 if a reply is wanted |
| 6 | 2 | 0 |
| 8 | 4 | Which request, chosen by the sender |
| 12 | 4 | The program's own number of the message |
| 16 | 8 | Length of the data, at most 256 MiB |

A header that is not so, or a request before the name, ends the connection.

## 4. The local end

- One dispatch queue for each port accepts, reads and puts whole requests in a list. It never calls the program.
- **The callback is called by a run loop source,** or on the program's queue if it has set one. It gets one request at a time, in the order
  of arrival, and no lock is held.
- The reply is written from there. A sender that does not read is given one second, and then dropped.
- A callback always gets data, and a sender always gets a reply, both empty if there was none, as on a Mac.
- A sender with 128 requests that wait for the program is not read from until half of them are done.
- Only a port without a name can be given one later.
- Invalidating closes the listener and all connections, removes the socket, lets go of the lock, invalidates the source, and calls the program's
  callback and then the release of its context.

## 5. The remote end

- `CFMessagePortSendRequest` writes the request, and if a reply is wanted runs the thread's loop in the given mode until it is there. So a process
  can send to itself. A `NULL` mode with no reply wanted returns at once.
- A thread of the library reads replies and hands each to who waits for it by its number. A reply that nobody waits for any more is dropped.
- The other end's closing makes the port invalid: `kCFMessagePortIsInvalid`, or `kCFMessagePortBecameInvalidError` for one that waits.

**A frame that was begun is written to its end, whatever the time,** by a thread if the socket is full: half a frame would spoil the connection. So the
time to send limits the wait for the frame before.

| Not in time | Answer |
|---|---|
| Written | `kCFMessagePortSendTimeout` |
| Replied | `kCFMessagePortReceiveTimeout` |

## 6. Tests

`Tests/ports/`: in one process, between threads, and with a child that is the test itself. A stale socket, a wrong header and a folder with
other rights are given by bytes, in the subject `kit`.
