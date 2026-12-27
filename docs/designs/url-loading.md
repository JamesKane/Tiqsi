<!-- SPDX-License-Identifier: BSD-2-Clause -->

# URL loading

Status: built

Serves tier 2's `NSURLSession` and its companions ([surface §4.2](../requirements/surface.md)).

## 1. Three layers

| Layer | Does | Stands on |
|---|---|---|
| **Session** | Tasks and their states, delegates, completion handlers, configuration, redirects and authentication as the program sees them | `NSOperationQueue` for the delegate's calls |
| **Protocol** | `NSURLProtocol`: finds the class that takes a request, and gives it a client to answer to | The loop of a thread of its own, or a queue |
| **Transport** | Bytes: HTTP, TLS, WebSocket, proxies | libcurl |

**Every request goes through the middle layer,** and our own HTTP is one `NSURLProtocol` class among those that a
program registers. So a program's protocol class needs no special case. WebSocket tasks go to the transport directly.

`NSURLConnection` is a face of a session with one task.

## 2. What the layers promise

1. A task's state changes on one serial queue of its session. The delegate is called on the queue that the program
   named, in order, and never inside a lock.
2. After a task is cancelled its delegate hears of the end once, and of nothing after it.
3. **An error is Apple's:** `NSURLErrorDomain`, Apple's code, the failing URL. One table maps the transport's
   errors.
4. What a program sets and the transport cannot do is refused by the rule of [overview §4](../requirements/overview.md),
   not ignored.

## 3. The transport

- **libcurl, as a dynamic library,** through its interface for many transfers, driven by one thread for each process.
  Our own would need HTTP/1.1, HTTP/2, proxies and a TLS library all the same.
- **curl's names appear in the transport alone.** Its interface is ours, so another transport can take its place.
- **On a Mac the `macho` tests link a libcurl that we built.** The system's loads Apple's CoreFoundation, which a
  `macho` process may not hold ([oracle §2](../requirements/oracle.md)).
- Certificates are checked against the system's store: FreeBSD's natively, and the personality's there. A
  challenge that a delegate answers overrides the check for that connection.
- Cookies and caches are ours, not curl's, because programs reach them through `NSHTTPCookieStorage` and
  `NSURLCache`.

## 4. Tests

The server is in the test's own process, on the loopback interface, at a port that the system chooses. It is written
in C with the harness. No test uses another network. The certificates of the TLS tests are made by a program in the
repository.

## 5. Low-level designs

| LLD | Milestone | Why it needs one |
|---|---|---|
| `url-session` | M10 | The states of a task, the order of delegate calls, authentication, resuming a download, background sessions (which exist by name) |
| `transport` | M10 | The thread and its wake-up, back pressure, upload streams, WebSocket frames, the mapping of errors |

Requests, responses, credentials and `NSURLComponents` need none.

## 6. Open items

1. **libcurl is the owner's to confirm** ([roadmap §5](../roadmap.md)). `TqTransport.c` alone would change.
2. The TLS library behind curl is the one it was built with. A delegate is shown the server's certificates as an object of ours ([url-session §5](../lld/url-session.md)). On a Mac it is one of `Security`,
   which is the personality's ([overview §3](../requirements/overview.md)): its `SecTrust` has to stand on ours.
3. A client's certificate cannot be given: `NSURLAuthenticationMethodClientCertificate` makes no challenge.
4. Cookies, kept answers and credentials last as long as the process, and there is no list of public suffixes, so a server may set a cookie for a whole registry's domain.
