<!-- SPDX-License-Identifier: BSD-2-Clause -->

# Sessions, tasks and protocols

Status: built

Details [URL loading §1 and §2](../designs/url-loading.md). Written, not adapted, in `Sources/Foundation/`: `NSURLSession.m` (sessions,
configurations, tasks), `TqLoad.m` (what loads a task), `TqHTTPProtocol.m`, `TqWebSocket.m`, `NSURLProtocol.m` with the protocols for `data:`, `file:` and `about:`,
`NSURLConnection.m`; and the values: `NSURLRequest.m`, `NSURLResponse.m`, `NSURLComponents.m`, `NSURLCredential.m`, `NSHTTPCookie.m`, `NSURLCache.m`.

## 1. Who does what

A **task** is what the program sees: requests, counts, state. A **load** (`TqLoad`) is one run of a protocol for it, and is that protocol's client. A redirect ends
one load and starts another, perhaps with another protocol. A 401 stays within the load.

- Everything of a load happens on the session's one serial queue. A protocol's calls to its client may come from any thread, and are passed on to that queue in order.
- What comes from a load that is no longer the task's is dropped. So nothing needs to be called back when one ends.
- **A delegate is called by an operation on its queue,** and the load does not wait there. What needs an answer has a block, which goes back to the serial queue; until then the
  load stands still.
- The task's own lock guards what a program may read or set from any thread.

A task lives until it has completed, since its session lists it. A session holds its delegate until it is invalidated and its last task is over.

## 2. States

`Suspended` at first, `Running` by `resume`, `Canceling` by `cancel`, `Completed` once the end is settled, which is before the delegate hears of it. Cancelling
a task that was never resumed completes it too. `suspend` is not counted: one `resume` undoes several.

A session whose configuration waits for connectivity does not end a task with -1009: it tells the delegate once and tries again every two seconds, until the time for the resource is over.

## 3. The order of calls

For one load: `needNewBodyStream`, `didSendBodyData`, a redirect or a challenge, `didReceiveResponse`, `didReceiveData`, `willCacheResponse`, `didCompleteWithError`.

- Data that arrives while the delegate is busy is joined, so that one call has all of it. Above 512 KiB the transfer is paused until the delegate has taken it.
- A task with a completion handler tells its delegate of redirects and challenges only. The handler gets the data, or an error and no data.
- A delegate of the task's own is asked first, and the session's for what the first has no method for.
- **After the end, nothing.** An operation that has not run when a task is cancelled still runs, before the end.

## 4. Redirects

301, 302, 303, 307 and 308 with a `Location`. The new request is the old one with the new URL, without `Authorization` and `Cookie`:

| Status | Method |
|---|---|
| 303 | `GET`, but `HEAD` stays |
| 301, 302 | `POST` becomes `GET`, others stay |
| 307, 308 | Stays |

A method that stays keeps its body, which the new request has as a stream; a stream that was read is asked for again. A `nil` from the
delegate makes the redirect itself the answer. After 20 the error is -1007.

## 5. Challenges

1. A 401 with `Basic` or `Digest` makes a challenge. Digest is preferred; MD5 and SHA-256 are known, with `qop=auth` or none.
2. The configuration's storage proposes a credential for the protection space.
3. The delegate is asked, or if it has no method the proposed credential is used once. *Perform default handling* is the same.
4. With a credential the request is sent again, and a stream asked for again. Without one the 401 is the answer. *Cancel* ends with -999.
5. A credential that is for longer than the task goes into the storage.

A scheme that we do not know (NTLM, Negotiate) makes no challenge: the program has the 401.

For a server's certificate the method of the session is asked, else the task's ([transport §4](transport.md)), and nobody if neither has one. The trust is an object of ours, from which
`TqServerTrustCopyCertificates` of the [kits' interface](kit-interface.md) gives the certificates in DER. *Security*, where there is one, stands on that.

## 6. Bodies, cookies, the cache

- A body from data or a file has a length. A program's stream is read on a queue of the load's.
- A body on `GET` is error -1103. A `POST` without a type is `application/x-www-form-urlencoded`, and a file sent by another method `application/octet-stream`.
- Cookies are the storage's of the configuration, unless the request has its own or refuses them. They live as long as the process.
- The cache is in memory. An answer is kept that was complete, came by `GET`, is under a twentieth of the capacity and does not forbid it; it is used while it is fresh, and asked about by its
  `ETag` or date after that. The policies of a request are those of its documentation.

## 7. Downloads

The body goes to a file of its own in the temporary folder. The file is removed when the delegate's method or the handler returns, unless it was moved.

What a cancelled download needs to go on is a property list of ours with the request, the file, how much it has, and the `ETag` or date. It is given only if there is one of these and the server takes ranges. The new
request has `Range` and `If-Range`; a 200 starts over. **Data that Apple's wrote is not read, and raises,** as other data does.

## 8. WebSocket tasks

A task of its own beside the loads, on the transport directly. Messages wait in a list for a handler, or handlers for a message. Closing sends a frame and awaits the other side's; the end is then without
an error. After any end the handlers that wait get `ENOTCONN` of `NSPOSIXErrorDomain`. A message above `maximumMessageSize` ends the task with `EMSGSIZE`.

## 9. Tests

`Tests/loading/` with the server of `Tests/Fixtures/server.h`, `Tests/secure/` with that server's TLS, and `Tests/requests/` for the values, which need no server. The digests and the reader of DER are in `Tests/kit/`, without an oracle.

## 10. Where it differs from a Mac

- Data and files, not requests, are how a background session works here: its tasks run in the process, and end with it.
- The settings for mobile data, expensive and constrained networks, service types, discretionary work and paths over several networks are kept and change nothing.
- An error for a WebSocket names its URL with `ws`, and Apple's with `http`.
- A redirect, a challenge and the choice of a response are asked while the task's state is `Running`. Apple's shows `Suspended` there.
- `NSURLSessionStreamTask`, metrics, `ftp:` and resuming an upload are absent.
- Credentials that are to be permanent are kept as long as the process.
- Apple's repeats a request without a credential after a challenge that was given none. Ours does not.
- After a redirect `currentRequest` of a connection is the new one.
