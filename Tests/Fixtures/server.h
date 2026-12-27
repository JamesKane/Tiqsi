/* SPDX-License-Identifier: BSD-2-Clause */
/* A server of HTTP and WebSocket in the test's own process, on the loopback interface (docs/designs/url-loading.md §4).

   What it answers is said by the path:
     /hello                 200, text, "hello"               /status/N      the status N, with a body
     /echo                  the method, some headers and the body, in lines
     /to/N/PATH             the status N and a Location of /PATH
     /basic, /digest        401 until the user is "user" with "pass"
     /chunked, /gzip        "hello" in that way              /big           300000 bytes
     /slow                  "begin", and then nothing        /never         nothing at all
     /drop                  the connection ends              /short         less than was promised
     /cookie                two cookies are set              /file          bytes that can be asked for in ranges, with an ETag
     /cached                may be kept for an hour          /ws            a WebSocket that echoes
     /ws-close              a WebSocket that says goodbye with 4001 and "bye" */
#ifndef TQ_SERVER_H
#define TQ_SERVER_H

#include <netinet/in.h>
#include <netinet/tcp.h>
#include <pthread.h>
#include <signal.h>
#include <stdarg.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/socket.h>
#include <unistd.h>

/* A connection: plain, or with TLS by the functions that server-tls.h sets. */
typedef struct {
    int socket;
    void *tls;
} Peer;
static void *(*server_accepts)(int socket); /* NULL without TLS */
static ssize_t (*server_reads)(void *tls, void *bytes, size_t length);
static ssize_t (*server_writes)(void *tls, const void *bytes, size_t length);
static void (*server_ends)(void *tls);

static int server_port, server_connections;
static char server_log[65536]; /* the requests, one a line */
static pthread_mutex_t server_lock = PTHREAD_MUTEX_INITIALIZER;

static ssize_t peer_read(Peer *peer, void *bytes, size_t length) { return peer->tls ? server_reads(peer->tls, bytes, length) : recv(peer->socket, bytes, length, 0); }
static bool peer_write(Peer *peer, const void *bytes, size_t length) {
#ifdef MSG_NOSIGNAL
    int flags = MSG_NOSIGNAL;
#else
    int flags = 0;
#endif
    for (size_t done = 0; done < length;) {
        ssize_t count = peer->tls ? server_writes(peer->tls, (const char *)bytes + done, length - done) : send(peer->socket, (const char *)bytes + done, length - done, flags);
        if (count <= 0)
            return false;
        done += (size_t)count;
    }
    return true;
}
static bool say_to(Peer *peer, const char *format, ...) {
    char text[4096];
    va_list arguments;
    va_start(arguments, format);
    int length = vsnprintf(text, sizeof text, format, arguments);
    va_end(arguments);
    return peer_write(peer, text, (size_t)length);
}
static void server_notes(const char *line) {
    pthread_mutex_lock(&server_lock);
    size_t length = strlen(server_log);
    snprintf(server_log + length, sizeof server_log - length, "%s%s", length ? "\n" : "", line);
    pthread_mutex_unlock(&server_lock);
}
/* The requests since the last time. Free it. */
static char *server_heard(void) {
    pthread_mutex_lock(&server_lock);
    char *all = strdup(server_log);
    *server_log = 0;
    pthread_mutex_unlock(&server_lock);
    return all;
}

typedef struct {
    char method[16], path[1024], head[16384];
    char *body;
    size_t length;
} Request;

/* The value of a header, or "". */
static const char *header_of(const Request *request, const char *name) {
    static __thread char value[4][2048];
    static __thread int turn;
    char *to = value[turn++ & 3];
    *to = 0;
    size_t length = strlen(name);
    for (const char *line = strstr(request->head, "\r\n"); line && line[2]; line = strstr(line + 2, "\r\n"))
        if (!strncasecmp(line + 2, name, length) && line[2 + length] == ':') {
            const char *from = line + 3 + length;
            from += strspn(from, " ");
            snprintf(to, sizeof *value, "%.*s", (int)strcspn(from, "\r"), from);
        }
    return to;
}

/* Reads one request. What follows it stays in the buffer. */
static bool read_request(Peer *peer, char *buffer, size_t room, size_t *have, Request *request) {
    char *end;
    memset(request, 0, sizeof *request);
    while (!(end = memmem(buffer, *have, "\r\n\r\n", 4))) {
        ssize_t count = *have < room ? peer_read(peer, buffer + *have, room - *have) : 0;
        if (count <= 0)
            return false;
        *have += (size_t)count;
    }
    size_t head = (size_t)(end - buffer) + 4;
    if (head >= sizeof request->head)
        return false;
    memcpy(request->head, buffer, head);
    sscanf(request->head, "%15s %1023s", request->method, request->path);
    memmove(buffer, buffer + head, *have -= head);
#define MORE(NEED)                                                                                  \
    while (*have < (NEED)) {                                                                        \
        ssize_t count = peer_read(peer, buffer + *have, room - *have);                              \
        if (count <= 0)                                                                             \
            return false;                                                                           \
        *have += (size_t)count;                                                                     \
    }
    if (!strcasecmp(header_of(request, "Expect"), "100-continue") && !say_to(peer, "HTTP/1.1 100 Continue\r\n\r\n"))
        return false;
    size_t left = strtoul(header_of(request, "Content-Length"), NULL, 10);
    bool chunked = !strcasecmp(header_of(request, "Transfer-Encoding"), "chunked");
    for (;;) {
        if (chunked) {
            char *line;
            while (!(line = memmem(buffer, *have, "\r\n", 2))) {
                size_t before = *have;
                MORE(before + 1)
            }
            left = strtoul(buffer, NULL, 16) + 2;
            size_t skip = (size_t)(line - buffer) + 2;
            memmove(buffer, buffer + skip, *have -= skip);
        }
        request->body = realloc(request->body, request->length + left + 1);
        size_t whole = left;
        while (left) {
            MORE(1)
            size_t part = *have < left ? *have : left;
            memcpy(request->body + request->length, buffer, part);
            request->length += part;
            left -= part;
            memmove(buffer, buffer + part, *have -= part);
        }
        if (chunked)
            request->length -= 2;
        if (!chunked || whole == 2)
            break;
    }
    request->body[request->length] = 0;
    return true;
}

/* ---- SHA-1 and base 64, which the opening of a WebSocket needs */

static void sha1(const uint8_t *bytes, size_t length, uint8_t out[20]) {
    uint32_t h[5] = {0x67452301, 0xEFCDAB89, 0x98BADCFE, 0x10325476, 0xC3D2E1F0};
    uint8_t text[192] = {0};
    size_t blocks = (length + 9 + 63) / 64;
    memcpy(text, bytes, length);
    text[length] = 0x80;
    for (int i = 0; i < 8; i++)
        text[blocks * 64 - 1 - (size_t)i] = (uint8_t)((uint64_t)length * 8 >> 8 * i);
#define ROL(x, n) ((x) << (n) | (x) >> (32 - (n)))
    for (size_t b = 0; b < blocks; b++) {
        uint32_t w[80], a = h[0], c = h[1], d = h[2], e = h[3], f = h[4];
        for (int i = 0; i < 16; i++)
            w[i] = (uint32_t)text[b * 64 + i * 4] << 24 | (uint32_t)text[b * 64 + i * 4 + 1] << 16 | (uint32_t)text[b * 64 + i * 4 + 2] << 8 | text[b * 64 + i * 4 + 3];
        for (int i = 16; i < 80; i++)
            w[i] = ROL(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1);
        for (int i = 0; i < 80; i++) {
            uint32_t g = i < 20 ? ((c & d) | (~c & e)) + 0x5A827999 : i < 40 ? (c ^ d ^ e) + 0x6ED9EBA1 : i < 60 ? ((c & d) | (c & e) | (d & e)) + 0x8F1BBCDC : (c ^ d ^ e) + 0xCA62C1D6;
            uint32_t t = ROL(a, 5) + g + f + w[i];
            f = e, e = d, d = ROL(c, 30), c = a, a = t;
        }
        h[0] += a, h[1] += c, h[2] += d, h[3] += e, h[4] += f;
    }
    for (int i = 0; i < 20; i++)
        out[i] = (uint8_t)(h[i / 4] >> (24 - i % 4 * 8));
}
static void base64(const uint8_t *bytes, size_t length, char *to) {
    static const char digits[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    for (size_t i = 0; i < length; i += 3) {
        uint32_t v = (uint32_t)bytes[i] << 16 | (i + 1 < length ? (uint32_t)bytes[i + 1] << 8 : 0) | (i + 2 < length ? bytes[i + 2] : 0);
        *to++ = digits[v >> 18];
        *to++ = digits[v >> 12 & 63];
        *to++ = i + 1 < length ? digits[v >> 6 & 63] : '=';
        *to++ = i + 2 < length ? digits[v & 63] : '=';
    }
    *to = 0;
}

static bool read_exactly(Peer *peer, char *buffer, size_t *have, void *to, size_t length) {
    for (size_t done = 0; done < length;) {
        if (*have) {
            size_t part = *have < length - done ? *have : length - done;
            memcpy((char *)to + done, buffer, part);
            memmove(buffer, buffer + part, *have -= part);
            done += part;
            continue;
        }
        ssize_t count = peer_read(peer, (char *)to + done, length - done);
        if (count <= 0)
            return false;
        done += (size_t)count;
    }
    return true;
}
static bool frame(Peer *peer, int kind, const void *bytes, size_t length) {
    uint8_t head[10] = {(uint8_t)(0x80 | kind)};
    size_t size = 2;
    if (length < 126)
        head[1] = (uint8_t)length;
    else if (length < 65536)
        head[1] = 126, head[2] = (uint8_t)(length >> 8), head[3] = (uint8_t)length, size = 4;
    else {
        head[1] = 127, size = 10;
        for (int i = 0; i < 8; i++)
            head[2 + i] = (uint8_t)((uint64_t)length >> (56 - 8 * i));
    }
    return peer_write(peer, head, size) && peer_write(peer, bytes, length);
}
static void serve_websocket(Peer *peer, const Request *request, char *buffer, size_t *have) {
    char key[128], accept[32];
    uint8_t digest[20];
    snprintf(key, sizeof key, "%s258EAFA5-E914-47DA-95CA-C5AB0DC85B11", header_of(request, "Sec-WebSocket-Key"));
    sha1((uint8_t *)key, strlen(key), digest);
    base64(digest, 20, accept);
    const char *protocol = header_of(request, "Sec-WebSocket-Protocol");
    say_to(peer, "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: %s\r\n%s%.*s%s\r\n", accept,
           *protocol ? "Sec-WebSocket-Protocol: " : "", (int)strcspn(protocol, ","), protocol, *protocol ? "\r\n" : "");
    if (!strcmp(request->path, "/ws-close"))
        frame(peer, 8, "\x0F\xA1" "bye", 5);
    for (uint8_t head[2]; read_exactly(peer, buffer, have, head, 2);) {
        uint8_t size[8], mask[4];
        uint64_t length = head[1] & 127;
        int more = length == 126 ? 2 : length == 127 ? 8 : 0;
        if (more && !read_exactly(peer, buffer, have, size, (size_t)more))
            break;
        for (int i = 0; i < more; i++)
            length = (i ? length : 0) << 8 | size[i];
        if (!(head[1] & 128) || !read_exactly(peer, buffer, have, mask, 4))
            break;
        uint8_t *bytes = malloc(length + 1);
        if (!read_exactly(peer, buffer, have, bytes, length)) {
            free(bytes);
            break;
        }
        for (uint64_t i = 0; i < length; i++)
            bytes[i] ^= mask[i & 3];
        bytes[length] = 0;
        int kind = head[0] & 15;
        char line[300];
        if (kind == 8)
            snprintf(line, sizeof line, "ws close %d %.200s", length >= 2 ? bytes[0] << 8 | bytes[1] : 0, length > 2 ? (char *)bytes + 2 : "");
        else
            snprintf(line, sizeof line, "ws %d %llu", kind, (unsigned long long)length);
        server_notes(line);
        if (kind == 8 && strcmp(request->path, "/ws-close"))
            frame(peer, 8, bytes, length);
        else if (kind == 9)
            frame(peer, 10, bytes, length);
        else if (kind < 3)
            frame(peer, kind, bytes, length);
        free(bytes);
        if (kind == 8)
            break;
    }
}

/* ---- Answers */

static bool answer(Peer *peer, int status, const char *headers, const void *body, size_t length) {
    const char *reason = status == 200 ? "OK" : status == 404 ? "Not Found" : status == 401 ? "Unauthorized" : "Some";
    return say_to(peer, "HTTP/1.1 %d %s\r\nServer: tqt\r\n%sContent-Length: %zu\r\n\r\n", status, reason, headers, length) && (!length || peer_write(peer, body, length));
}
#define TEXT "Content-Type: text/plain; charset=utf-8\r\n"

static bool reply(Peer *peer, const Request *request) {
    const char *path = request->path;
    static const uint8_t zipped[] = {0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 3, 0xcb, 0x48, 0xcd, 0xc9, 0xc9, 7, 0, 0x86, 0xa6, 0x10, 0x36, 5, 0, 0, 0};
    bool head = !strcmp(request->method, "HEAD");
    if (!strncmp(path, "/hello", 6))
        return head ? say_to(peer, "HTTP/1.1 200 OK\r\n" TEXT "Content-Length: 5\r\n\r\n") : answer(peer, 200, TEXT "X-Two: a\r\nX-Two: b\r\n", "hello", 5);
    if (!strncmp(path, "/echo", 5)) {
        static const char *const told[] = {"Content-Type", "Content-Length", "Transfer-Encoding", "Authorization", "Cookie", "Referer", "Accept", "Range", "If-Range", "X-Own"};
        char text[8192];
        size_t length = (size_t)snprintf(text, sizeof text, "%s %s\n", request->method, path);
        for (size_t i = 0; i < sizeof told / sizeof *told; i++)
            if (*header_of(request, told[i]))
                length += (size_t)snprintf(text + length, sizeof text - length, "%s: %s\n", told[i], header_of(request, told[i]));
        length += (size_t)snprintf(text + length, sizeof text - length, "%zu %.100s", request->length, request->length ? request->body : "");
        return answer(peer, 200, TEXT, text, length);
    }
    if (!strncmp(path, "/to/", 4)) {
        char headers[1200];
        const char *place = strchr(path + 4, '/');
        snprintf(headers, sizeof headers, TEXT "Location: %s\r\n", place ? place : "/");
        return answer(peer, atoi(path + 4), headers, "moved", 5);
    }
    if (!strncmp(path, "/status/", 8))
        return answer(peer, atoi(path + 8), TEXT, atoi(path + 8) == 204 || atoi(path + 8) == 304 ? "" : "body", atoi(path + 8) == 204 || atoi(path + 8) == 304 ? 0 : 4);
    if (!strcmp(path, "/basic"))
        return !strcmp(header_of(request, "Authorization"), "Basic dXNlcjpwYXNz") ? answer(peer, 200, TEXT, "let in", 6)
                                                                                 : answer(peer, 401, TEXT "WWW-Authenticate: Basic realm=\"here\"\r\n", "who?", 4);
    if (!strcmp(path, "/digest")) {
        const char *given = header_of(request, "Authorization");
        bool good = !strncmp(given, "Digest ", 7) && strstr(given, "username=\"user\"") && strstr(given, "nonce=\"abc\"") && strstr(given, "response=\"");
        return good ? answer(peer, 200, TEXT, "let in", 6)
                    : answer(peer, 401, TEXT "WWW-Authenticate: Digest realm=\"there\", nonce=\"abc\", qop=\"auth\", algorithm=MD5\r\n", "who?", 4);
    }
    if (!strcmp(path, "/chunked"))
        return say_to(peer, "HTTP/1.1 200 OK\r\n" TEXT "Transfer-Encoding: chunked\r\n\r\n2\r\nhe\r\n3\r\nllo\r\n0\r\n\r\n");
    if (!strcmp(path, "/gzip"))
        return answer(peer, 200, TEXT "Content-Encoding: gzip\r\n", zipped, sizeof zipped);
    if (!strcmp(path, "/big") || !strcmp(path, "/file")) {
        size_t length = path[1] == 'b' ? 300000 : 100000, from = 0;
        char *bytes = malloc(length), headers[256] = "Content-Type: application/octet-stream\r\nETag: \"one\"\r\nAccept-Ranges: bytes\r\n";
        for (size_t i = 0; i < length; i++)
            bytes[i] = (char)('a' + i % 26);
        int status = 200;
        if (sscanf(header_of(request, "Range"), "bytes=%zu-", &from) == 1 && from < length) {
            status = 206;
            snprintf(headers + strlen(headers), 100, "Content-Range: bytes %zu-%zu/%zu\r\n", from, length - 1, length);
        } else
            from = 0;
        bool good = answer(peer, status, headers, bytes + from, length - from);
        free(bytes);
        return good;
    }
    if (!strcmp(path, "/part")) { /* half of /file, and then it waits for the other end */
        char bytes[40000], rest;
        memset(bytes, 'a', sizeof bytes);
        for (size_t i = 0; i < sizeof bytes; i++)
            bytes[i] = (char)('a' + i % 26);
        unsigned long from = 0;
        if (sscanf(header_of(request, "Range"), "bytes=%lu-", &from) == 1) {
            say_to(peer, "HTTP/1.1 206 Some\r\nETag: \"one\"\r\nContent-Range: bytes %lu-39999/40000\r\nContent-Length: %lu\r\n\r\n", from, 40000 - from);
            return peer_write(peer, bytes + from, 40000 - from);
        }
        say_to(peer, "HTTP/1.1 200 OK\r\nETag: \"one\"\r\nLast-Modified: Thu, 01 Jan 2026 00:00:00 GMT\r\nAccept-Ranges: bytes\r\nContent-Type: application/octet-stream\r\nContent-Length: 40000\r\n\r\n");
        peer_write(peer, bytes, 20000);
        peer_read(peer, &rest, 1);
        return false;
    }
    if (!strcmp(path, "/slow") || !strcmp(path, "/never")) {
        char rest;
        if (path[1] == 's')
            say_to(peer, "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Length: 1000\r\n\r\nbegin");
        peer_read(peer, &rest, 1);
        return false;
    }
    if (!strcmp(path, "/drop"))
        return false;
    if (!strcmp(path, "/short"))
        return say_to(peer, "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nContent-Length: 100\r\n\r\nbegin"), false;
    if (!strcmp(path, "/cookie"))
        return answer(peer, 200, TEXT "Set-Cookie: a=1; Path=/\r\nSet-Cookie: b=2; Path=/echo; HttpOnly\r\n", "set", 3);
    if (!strcmp(path, "/cached"))
        return answer(peer, 200, TEXT "Cache-Control: max-age=3600\r\nETag: \"c\"\r\n", "kept", 4);
    return answer(peer, 404, TEXT, "nothing", 7);
}

static void *serve(void *context) {
    Peer peer = {(int)(intptr_t)context, NULL};
    size_t room = 1 << 16, have = 0;
    char *buffer = malloc(room);
    Request *request = malloc(sizeof *request);
    memset(request, 0, sizeof *request);
    if (server_accepts && !(peer.tls = server_accepts(peer.socket)))
        goto over;
    while (read_request(&peer, buffer, room, &have, request)) {
        char line[1100];
        snprintf(line, sizeof line, "%s %s", request->method, request->path);
        server_notes(line);
        bool more = false;
        if (!strncmp(request->path, "/ws", 3))
            serve_websocket(&peer, request, buffer, &have);
        else
            more = reply(&peer, request);
        free(request->body);
        request->body = NULL;
        if (!more)
            break;
    }
over:
    free(request->body);
    if (peer.tls)
        server_ends(peer.tls);
    close(peer.socket);
    free(request);
    free(buffer);
    return NULL;
}
static void *accept_all(void *context) {
    for (int listener = (int)(intptr_t)context;;) {
        int descriptor = accept(listener, NULL, NULL), on = 1;
        pthread_t thread;
        if (descriptor < 0)
            continue;
#ifdef SO_NOSIGPIPE
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, sizeof on);
#endif
        setsockopt(descriptor, IPPROTO_TCP, TCP_NODELAY, &on, sizeof on);
        __atomic_fetch_add(&server_connections, 1, __ATOMIC_RELAXED);
        pthread_create(&thread, NULL, serve, (void *)(intptr_t)descriptor);
        pthread_detach(thread);
    }
    return NULL;
}
/* Starts it once, at a port that the system chooses. */
static int serve_here(void) {
    if (server_port)
        return server_port;
    struct sockaddr_in address = {.sin_family = AF_INET, .sin_addr.s_addr = htonl(INADDR_LOOPBACK)};
    socklen_t size = sizeof address;
    int listener = socket(AF_INET, SOCK_STREAM, 0);
    pthread_t thread;
    signal(SIGPIPE, SIG_IGN);
    if (bind(listener, (struct sockaddr *)&address, sizeof address) || listen(listener, 64) || getsockname(listener, (struct sockaddr *)&address, &size))
        return 0;
    server_port = ntohs(address.sin_port);
    pthread_create(&thread, NULL, accept_all, (void *)(intptr_t)listener);
    pthread_detach(thread);
    return server_port;
}

#endif
