<!-- SPDX-License-Identifier: BSD-2-Clause -->

# The transport

Status: built

HTTP and WebSocket over libcurl. Details [URL loading §3](../designs/url-loading.md). Written, not adapted: `TqTransport.c` and its header in
`Sources/Foundation/`. **It is the only file that includes `curl.h`.** It is C, knows no object, and knows nothing of redirects, credentials,
cookies and caches, which are the session's.

## 1. The thread

One thread for each process, started at the first transfer, drives one `CURLM` for all sessions, so that they share its connections.

- **A handle of curl's is touched by this thread alone.** Every call of our interface puts a command on a list under a lock, and wakes
  `curl_multi_poll`. The events are told on this thread, and what they call must not wait.
- An event is never told inside a call of ours, and none after `TqTransferEnd` has returned an owner's hold on the transfer.
- At `exit` the thread is told to stop and is waited for, up to a second: libraries behind curl take themselves down then, and a thread still in them would crash.
- libcurl older than 8.14 ends the process with a message at the first use, since §5 needs it. FreeBSD's package `curl` and macOS 15's are new enough.
- **A Mach-O Foundation opens the library at the first transfer** (`dlopen`, by its path) and does not link it: a Mac's `libcurl` loads frameworks that load Foundation. The ELF build links it.

## 2. A transfer

`TqTransferStart` takes a structure: the URL, the method, the lines of the head, how long the body is, the timeout, the proxy, the rules for
TLS, the session's number and its limit of connections for one host.

| Event | When |
|---|---|
| `head` | The final head has been read: the status and its lines. Heads of 1xx, and of a proxy's `CONNECT`, are not told |
| `body` | Bytes, with their coding of gzip or deflate undone |
| `sent` | How much of the body has gone out |
| `wants` | The body's next bytes are awaited |
| `frame` | A WebSocket's (§5) |
| `ended` | Once and last, with a code of `NSURLErrorDomain` or 0, and the certificates if they were asked for |

- **After `head` the transfer stands still** until `TqTransferProceed`: the session may ask a delegate first.
- `TqTransferPause` stops reading, for a delegate that is slower than the network, and for a suspended task. curl then reads no more, and TCP slows the sender.
- `TqTransferAbandon` ends the owner's interest. If the rest of the answer is under 64 KiB it is read and dropped, for at most a second, so that the
  connection can be used again after a redirect or a 401. Else the transfer is removed at once.
- A connection that was kept and turns out to be closed is replaced once by curl, unseen.
- The timeout is ours, not curl's: the time without any byte in either direction, which stands still while the transfer is paused.
- Of one session at most so many transfers run to one host at a time, and the others wait in order. A host that has answered in HTTP/2 has no limit.

## 3. A body that goes out

The owner gives bytes with `TqTransferGive`, and the transfer holds up to 64 KiB. Its read function takes from there, and if there is nothing it pauses
sending and tells `wants`. So a program's stream that blocks holds up a queue of the session's and never the thread.

A length that is known is sent as `Content-Length`; else HTTP/1.1 sends in chunks. `Expect: 100-continue` is not used, as on a Mac.

## 4. Certificates

Three rules, one for each transfer:

| Rule | Does |
|---|---|
| By the system | curl's own check, against the store it was built for |
| Ask | Connects without a check, reads the certificates (`CURLOPT_CERTINFO`), sends nothing, and ends |
| This key | No check but one: the server's public key must have the given SHA-256 (`CURLOPT_PINNEDPUBLICKEY`) |

**A delegate that wants to judge a server sees its certificates before a byte of the request is sent.** The session starts a transfer of the second
kind, shows the certificates, and then starts the request by the first rule, or by the third if the delegate accepted them. So what is
accepted is what was shown, although it is another connection. The answer is remembered for the host by the session.

The key is taken from the certificate by a reader of DER of ours that knows only the fields on the way.

## 5. WebSocket

curl does the handshake alone (`CURLOPT_CONNECT_ONLY` of 2), and the handle stays with the thread, which waits for its socket beside curl's own. Frames are then taken by `curl_ws_recv`, which tells of an empty one too, as
the function for the body does not in curl 8.14; **that is the version of macOS**. A frame to be sent waits in a list, and goes out by `curl_ws_send` in the thread's loop; if the socket is full the loop waits for it to be writable.

curl answers a ping. The transport sends a frame of closing back, once, and nothing after one. The parts of a message, and what an end means, are the session's. A WebSocket that is open has no timeout.

## 6. Errors

| curl | `NSURLErrorDomain` |
|---|---|
| Unsupported protocol | -1002 |
| Malformed URL | -1000 |
| Host or proxy not found | -1003 |
| Not connected | -1004; -1009 if the system says that there is no way there |
| Nothing received, sending or receiving failed, too little received | -1005 |
| Our timeout | -1001 |
| TLS not agreed | -1200 |
| Certificate | -1202; -1201 if it has expired, -1204 if it is not valid yet |
| Coding of the body | -1016 |
| Not HTTP; a WebSocket refused | -1011 |
| Others | -1 |

## 7. Tests

By the session's tests ([url-session §9](url-session.md)), which reach each event and each rule. On FreeBSD the server's store is the system's; no test needs a certificate that
anybody vouches for.

## 8. Open items

1. A proxy that asks for a name gets the one of the session's dictionary, and there is no challenge for it.
2. HTTP/3 is used if the libcurl can, and never asked for.
