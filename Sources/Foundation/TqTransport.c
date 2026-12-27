/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/transport.md. The one file that names curl. */
#include "TqTransport.h"

#define CURL_DISABLE_TYPECHECK
#include <curl/curl.h>
#undef curl_easy_setopt
#undef curl_easy_getinfo
#undef curl_multi_setopt
#include <errno.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <time.h>

#include "TqInternal.h"

/* A Mach-O Foundation opens the library at the first transfer: that of a Mac loads frameworks that load Foundation (docs/lld/transport.md §1). */
#ifdef TQ_CURL_PATH
#include <dlfcn.h>
#define EACH_FUNCTION(DO) DO(easy_cleanup) DO(easy_getinfo) DO(easy_init) DO(easy_pause) DO(easy_setopt) DO(global_init) DO(multi_add_handle) DO(multi_info_read) DO(multi_init) DO(multi_perform) DO(multi_poll) DO(multi_remove_handle) DO(multi_setopt) DO(multi_wakeup) DO(slist_append) DO(slist_free_all) DO(version_info) DO(ws_recv) DO(ws_send)
#define FIELD(NAME) __typeof__(curl_##NAME) *NAME;
static struct { EACH_FUNCTION(FIELD) } library;
static bool open_library(void) {
    void *file = dlopen(TQ_CURL_PATH, RTLD_LAZY | RTLD_LOCAL);
    bool all = file;
#define FIND(NAME) all = all && (library.NAME = (__typeof__(library.NAME))dlsym(file, "curl_" #NAME));
    EACH_FUNCTION(FIND)
    return all;
}
#define curl_easy_cleanup library.easy_cleanup
#define curl_easy_getinfo library.easy_getinfo
#define curl_easy_init library.easy_init
#define curl_easy_pause library.easy_pause
#define curl_easy_setopt library.easy_setopt
#define curl_global_init library.global_init
#define curl_multi_add_handle library.multi_add_handle
#define curl_multi_info_read library.multi_info_read
#define curl_multi_init library.multi_init
#define curl_multi_perform library.multi_perform
#define curl_multi_poll library.multi_poll
#define curl_multi_remove_handle library.multi_remove_handle
#define curl_multi_setopt library.multi_setopt
#define curl_multi_wakeup library.multi_wakeup
#define curl_slist_append library.slist_append
#define curl_slist_free_all library.slist_free_all
#define curl_version_info library.version_info
#define curl_ws_recv library.ws_recv
#define curl_ws_send library.ws_send
#else
static bool open_library(void) { return true; }
#endif

/* The codes of NSURLErrorDomain. */
enum {
    Unknown = -1, BadURL = -1000, TimedOut = -1001, Unsupported = -1002, NoHost = -1003, NotConnected = -1004, Lost = -1005, NoNetwork = -1009,
    BadAnswer = -1011, BadCoding = -1016, NotSecure = -1200, Expired = -1201, Untrusted = -1202, TooEarly = -1204
};
enum { Drained = 65536, KeptForRewind = 65536 };

typedef struct Frame {
    struct Frame *next;
    unsigned kind;
    size_t length, sent;
    uint8_t bytes[];
} Frame;

struct TqTransfer {
    TqTransfer *next; /* of all, or of those that wait */
    CURL *easy;
    struct curl_slist *fields;
    TqTransferEvents events;
    void *owner; /* NULL once it has let go */
    char *place; /* the scheme and host, by which transfers are counted */
    uint64_t session;
    int limit;
    TqTrustRule trust;
    bool websocket;
    double timeout, last; /* the last sign of life */
    double deadline;      /* of one that is read to its end for nobody */
    size_t drained;

    char *head;
    size_t head_length;
    bool told;                       /* the head */
    bool held, paused, send_paused;  /* until the owner proceeds, by the owner, for want of a body */
    bool added, finished;
    int result; /* if it finished while held */

    uint8_t *out; /* the body's next bytes */
    size_t out_length, out_at, out_room;
    bool out_last, out_dropped; /* some that were sent are no longer here */
    int64_t taken, sent;

    Frame *frames, **frames_end;
    bool open;            /* a WebSocket's handshake is done */
    uint8_t goodbye[125]; /* the frame of closing that arrives */
    size_t goodbye_length;
    bool closed;          /* ours of closing has gone */
};

typedef struct Command {
    struct Command *next;
    enum { Start, Proceed, Pause, Resume, Give, Send, Abandon } kind;
    TqTransfer *transfer;
    bool last;
    Frame *frame;
    size_t length;
    uint8_t bytes[];
} Command;

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t over = PTHREAD_COND_INITIALIZER;
static Command *commands, **commands_end = &commands;
static bool stopping, stopped;
static CURLM *multi;

/* What follows belongs to the thread. */
static TqTransfer *running, *waiting;
static char *many[32]; /* the hosts that take many requests over one connection */
static int many_count;

static double now(void) {
    struct timespec time;
    clock_gettime(CLOCK_MONOTONIC, &time);
    return (double)time.tv_sec + (double)time.tv_nsec / 1e9;
}

/* ---- What curl calls */

static size_t on_head(char *bytes, size_t one, size_t length, void *context) {
    (void)one;
    TqTransfer *t = context;
    t->last = now();
    if (t->told) /* what follows a body in pieces */
        return length;
    if (length >= 5 && !memcmp(bytes, "HTTP/", 5))
        t->head_length = 0;
    char *head = realloc(t->head, t->head_length + length + 1);
    if (!head || t->head_length > 1 << 20)
        return 0;
    t->head = head;
    memcpy(t->head + t->head_length, bytes, length);
    t->head[t->head_length += length] = 0;
    if (bytes[0] != '\r' && bytes[0] != '\n')
        return length;
    long status = 0, version = 0;
    curl_easy_getinfo(t->easy, CURLINFO_RESPONSE_CODE, &status);
    if (status < 200 && !(t->websocket && status == 101)) {
        t->head_length = 0;
        return length;
    }
    if (t->websocket && status != 101) { /* refused, which curl will say too */
        const char *first = strchr(t->head, '\n');
        if (t->owner && first)
            t->events.head(t->owner, (int)status, "HTTP/1.1", first + 1, strlen(first + 1));
        return length;
    }
    t->told = true;
    t->held = !t->websocket;
    if (t->websocket)
        t->timeout = 0; /* it may be silent as long as it likes */
    curl_easy_getinfo(t->easy, CURLINFO_HTTP_VERSION, &version);
    if (version >= CURL_HTTP_VERSION_2_0) {
        bool known = false;
        for (int i = 0; i < many_count; i++)
            known |= !strcmp(many[i], t->place);
        if (!known && many_count < (int)(sizeof many / sizeof *many))
            many[many_count++] = strdup(t->place);
    }
    const char *names[] = {[CURL_HTTP_VERSION_1_0] = "HTTP/1.0", [CURL_HTTP_VERSION_1_1] = "HTTP/1.1", [CURL_HTTP_VERSION_2_0] = "HTTP/2", [30] = "HTTP/3"};
    const char *first = strchr(t->head, '\n');
    first = first ? first + 1 : t->head;
    if (t->owner)
        t->events.head(t->owner, (int)status, version >= 0 && version <= 30 && names[version] ? names[version] : "HTTP/1.1", first, strlen(first));
    return length;
}
static size_t on_body(char *bytes, size_t one, size_t length, void *context) {
    (void)one;
    TqTransfer *t = context;
    if (!t->owner) {
        t->drained += length;
        return t->drained > Drained ? CURL_WRITEFUNC_ERROR : length;
    }
    if (t->held || t->paused)
        return CURL_WRITEFUNC_PAUSE;
    t->last = now();
    if (length)
        t->events.body(t->owner, bytes, length);
    return length;
}
static size_t on_read(char *to, size_t one, size_t room, void *context) {
    TqTransfer *t = context;
    room *= one;
    size_t have = t->out_length - t->out_at;
    if (!have) {
        if (t->out_last || !t->owner)
            return 0;
        t->send_paused = true;
        t->events.wants(t->owner);
        return CURL_READFUNC_PAUSE;
    }
    if (have > room)
        have = room;
    memcpy(to, t->out + t->out_at, have);
    t->out_at += have;
    t->last = now();
    if ((t->taken += (int64_t)have) > t->sent) { /* and not when it is taken a second time */
        t->sent = t->taken;
        if (t->owner)
            t->events.sent(t->owner, t->sent);
    }
    return have;
}
/* For a connection that turned out to be closed: the body from its start again, if it is all here still. */
static int on_seek(void *context, curl_off_t offset, int origin) {
    TqTransfer *t = context;
    if (origin != SEEK_SET || offset || t->out_dropped)
        return CURL_SEEKFUNC_CANTSEEK;
    t->out_at = 0;
    t->taken = 0;
    return CURL_SEEKFUNC_OK;
}

/* ---- Transfers */

static void set_up(TqTransfer *t) {
    CURL *easy = t->easy;
    curl_easy_setopt(easy, CURLOPT_PRIVATE, t);
    curl_easy_setopt(easy, CURLOPT_NOSIGNAL, 1L);
    curl_easy_setopt(easy, CURLOPT_HTTPHEADER, t->fields);
    curl_easy_setopt(easy, CURLOPT_HEADERFUNCTION, on_head);
    curl_easy_setopt(easy, CURLOPT_HEADERDATA, t);
    curl_easy_setopt(easy, CURLOPT_WRITEFUNCTION, on_body);
    curl_easy_setopt(easy, CURLOPT_WRITEDATA, t);
    curl_easy_setopt(easy, CURLOPT_READFUNCTION, on_read);
    curl_easy_setopt(easy, CURLOPT_READDATA, t);
    curl_easy_setopt(easy, CURLOPT_SEEKFUNCTION, on_seek);
    curl_easy_setopt(easy, CURLOPT_SEEKDATA, t);
    curl_easy_setopt(easy, CURLOPT_SUPPRESS_CONNECT_HEADERS, 1L);
    curl_easy_setopt(easy, CURLOPT_PATH_AS_IS, 1L);
    curl_easy_setopt(easy, CURLOPT_CONNECTTIMEOUT, 0x7fffffL / 1000);
}
static bool configure(TqTransfer *t, const TqTransferRequest *request) {
    CURL *easy = t->easy;
    set_up(t);
    if (curl_easy_setopt(easy, CURLOPT_URL, request->url) != CURLE_OK ||
        curl_easy_setopt(easy, CURLOPT_PROTOCOLS_STR, request->websocket ? "ws,wss" : "http,https") != CURLE_OK)
        return false;
    if (request->websocket) /* the handshake alone: the frames are then taken one by one */
        curl_easy_setopt(easy, CURLOPT_CONNECT_ONLY, 2L);
    if (request->trust == TqTrustAsked) {
        curl_easy_setopt(easy, CURLOPT_CONNECT_ONLY, 1L);
        curl_easy_setopt(easy, CURLOPT_CERTINFO, 1L);
    } else if (!strcmp(request->method, "HEAD"))
        curl_easy_setopt(easy, CURLOPT_NOBODY, 1L);
    else if (request->length != TqNoBody) {
        curl_easy_setopt(easy, CURLOPT_UPLOAD, 1L);
        curl_easy_setopt(easy, CURLOPT_INFILESIZE_LARGE, (curl_off_t)request->length);
        curl_easy_setopt(easy, CURLOPT_CUSTOMREQUEST, request->method);
    } else if (strcmp(request->method, "GET"))
        curl_easy_setopt(easy, CURLOPT_CUSTOMREQUEST, request->method);
    if (request->trust != TqTrustOfSystem) {
        curl_easy_setopt(easy, CURLOPT_SSL_VERIFYPEER, 0L);
        curl_easy_setopt(easy, CURLOPT_SSL_VERIFYHOST, 0L);
    }
    if (request->trust == TqTrustOfKey) {
        static const char digits[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        char pin[64] = "sha256//", *to = pin + 8;
        for (int i = 0; i < 32; i += 3) {
            uint32_t v = (uint32_t)request->key[i] << 16 | (i + 1 < 32 ? (uint32_t)request->key[i + 1] << 8 : 0) | (i + 2 < 32 ? request->key[i + 2] : 0);
            *to++ = digits[v >> 18], *to++ = digits[v >> 12 & 63], *to++ = i + 1 < 32 ? digits[v >> 6 & 63] : '=', *to++ = i + 2 < 32 ? digits[v & 63] : '=';
        }
        *to = 0;
        if (curl_easy_setopt(easy, CURLOPT_PINNEDPUBLICKEY, pin) != CURLE_OK)
            return false;
    }
    static const long least[] = {CURL_SSLVERSION_TLSv1_0, CURL_SSLVERSION_TLSv1_1, CURL_SSLVERSION_TLSv1_2, CURL_SSLVERSION_TLSv1_3};
    static const long most[] = {CURL_SSLVERSION_MAX_TLSv1_0, CURL_SSLVERSION_MAX_TLSv1_1, CURL_SSLVERSION_MAX_TLSv1_2, CURL_SSLVERSION_MAX_TLSv1_3};
    long versions = request->least_tls >= 0x301 && request->least_tls <= 0x304 ? least[request->least_tls - 0x301] : CURL_SSLVERSION_DEFAULT;
    if (request->most_tls >= 0x301 && request->most_tls <= 0x304)
        versions |= most[request->most_tls - 0x301];
    curl_easy_setopt(easy, CURLOPT_SSLVERSION, versions);
    if (request->proxy)
        curl_easy_setopt(easy, CURLOPT_PROXY, request->proxy);
    if (request->proxy_user)
        curl_easy_setopt(easy, CURLOPT_PROXYUSERPWD, request->proxy_user);
    /* Undoes gzip and deflate, whoever asked for them. */
    bool codes = false;
    for (int i = 0; i < request->field_count; i++)
        codes |= !strncasecmp(request->fields[i], "Accept-Encoding:", 16) && !strstr(request->fields[i], "identity");
    curl_easy_setopt(easy, CURLOPT_HTTP_CONTENT_DECODING, codes ? 1L : 0L);
    if (codes)
        curl_easy_setopt(easy, CURLOPT_ACCEPT_ENCODING, "gzip, deflate");
    return true;
}

static void free_transfer(TqTransfer *t) {
    if (t->easy)
        curl_easy_cleanup(t->easy);
    curl_slist_free_all(t->fields);
    while (t->frames) {
        Frame *frame = t->frames;
        t->frames = frame->next;
        free(frame);
    }
    free(t->place);
    free(t->head);
    free(t->out);
    free(t);
}
static void unlink_from(TqTransfer **list, TqTransfer *t) {
    for (; *list; list = &(*list)->next)
        if (*list == t) {
            *list = t->next;
            t->next = NULL;
            return;
        }
}
/* Takes it from curl. It is freed when the owner has let go. */
static void finish(TqTransfer *t) {
    if (t->added)
        curl_multi_remove_handle(multi, t->easy);
    t->added = false;
    t->finished = true;
    unlink_from(&running, t);
    unlink_from(&waiting, t);
}

static int code_of(TqTransfer *t, CURLcode code) {
    long number = 0;
    switch (code) {
        case CURLE_OK: return 0;
        case CURLE_UNSUPPORTED_PROTOCOL: return Unsupported;
        case CURLE_URL_MALFORMAT: return BadURL;
        case CURLE_COULDNT_RESOLVE_PROXY:
        case CURLE_COULDNT_RESOLVE_HOST: return NoHost;
        case CURLE_COULDNT_CONNECT:
            curl_easy_getinfo(t->easy, CURLINFO_OS_ERRNO, &number);
            return number == ENETUNREACH || number == ENETDOWN ? NoNetwork : NotConnected;
        case CURLE_OPERATION_TIMEDOUT: return TimedOut;
        case CURLE_GOT_NOTHING:
        case CURLE_SEND_ERROR:
        case CURLE_RECV_ERROR:
        case CURLE_PARTIAL_FILE:
        case CURLE_HTTP2:
        case CURLE_HTTP2_STREAM: return Lost;
        case CURLE_SSL_CONNECT_ERROR:
        case CURLE_SSL_CIPHER: return NotSecure;
        case CURLE_PEER_FAILED_VERIFICATION: {
            /* X509_V_ERR_CERT_NOT_YET_VALID and _HAS_EXPIRED. Another library than OpenSSL has no such numbers. */
            curl_easy_getinfo(t->easy, CURLINFO_SSL_VERIFYRESULT, &number);
            return number == 9 ? TooEarly : number == 10 ? Expired : Untrusted;
        }
        case CURLE_SSL_PINNEDPUBKEYNOTMATCH: return Untrusted;
        case CURLE_BAD_CONTENT_ENCODING: return BadCoding;
        case CURLE_WEIRD_SERVER_REPLY:
        case CURLE_HTTP_RETURNED_ERROR: return BadAnswer;
        default: return Unknown;
    }
}

/* The certificates that curl read, which it gives as PEM. */
static int certificates_of(TqTransfer *t, TqCertificate **certificates) {
    struct curl_certinfo *info = NULL;
    *certificates = NULL;
    if (curl_easy_getinfo(t->easy, CURLINFO_CERTINFO, &info) != CURLE_OK || !info || info->num_of_certs < 1)
        return 0;
    TqCertificate *list = calloc((size_t)info->num_of_certs, sizeof *list);
    int count = 0;
    for (int i = 0; i < info->num_of_certs; i++)
        for (struct curl_slist *line = info->certinfo[i]; line; line = line->next) {
            const char *begin = strncmp(line->data, "Cert:", 5) ? NULL : strstr(line->data, "-----BEGIN CERTIFICATE-----");
            const char *end = begin ? strstr(begin, "-----END") : NULL;
            if (!end)
                continue;
            begin += 27;
            uint8_t *bytes = malloc((size_t)(end - begin) + 1);
            size_t length = 0;
            uint32_t bits = 0;
            int have = 0;
            for (; begin < end; begin++) {
                char c = *begin;
                int value = c >= 'A' && c <= 'Z' ? c - 'A' : c >= 'a' && c <= 'z' ? c - 'a' + 26 : c >= '0' && c <= '9' ? c - '0' + 52 : c == '+' ? 62 : c == '/' ? 63 : -1;
                if (value < 0)
                    continue;
                bits = bits << 6 | (uint32_t)value;
                if ((have += 6) >= 8)
                    bytes[length++] = (uint8_t)(bits >> (have -= 8));
            }
            list[count++] = (TqCertificate){bytes, length};
        }
    *certificates = list;
    return count;
}

static void tell_end(TqTransfer *t, int code) {
    TqCertificate *certificates = NULL;
    int count = t->trust == TqTrustAsked && t->easy ? certificates_of(t, &certificates) : 0;
    finish(t);
    t->held = false;
    if (t->owner)
        t->events.ended(t->owner, code, certificates, count);
    for (int i = 0; i < count; i++)
        free((void *)certificates[i].bytes);
    free(certificates);
    if (!t->owner)
        free_transfer(t);
}

static void begin(TqTransfer *t) {
    t->last = now();
    t->next = running;
    running = t;
    t->added = curl_multi_add_handle(multi, t->easy) == CURLM_OK;
    if (!t->added)
        tell_end(t, Unknown);
}
static bool has_room(const TqTransfer *t) {
    if (!t->limit)
        return true;
    for (int i = 0; i < many_count; i++)
        if (!strcmp(many[i], t->place))
            return true;
    int count = 0;
    for (const TqTransfer *other = running; other; other = other->next)
        count += other->session == t->session && !other->websocket && other->owner && !strcmp(other->place, t->place);
    return count < t->limit;
}
static void begin_waiting(void) {
    for (TqTransfer **at = &waiting; *at;) {
        TqTransfer *t = *at;
        if (!has_room(t)) {
            at = &t->next;
            continue;
        }
        *at = t->next;
        begin(t);
    }
}

static void go_on(TqTransfer *t) {
    if (!t->added)
        return;
    t->last = now();
    bool receiving = !(t->held || t->paused);
    if (receiving || !t->send_paused)
        curl_easy_pause(t->easy, (receiving ? 0 : CURLPAUSE_RECV) | (t->send_paused ? CURLPAUSE_SEND : 0));
}
static Frame *frame_of(unsigned kind, const void *bytes, size_t length) {
    Frame *frame = calloc(1, sizeof *frame + length);
    frame->kind = kind;
    frame->length = length;
    if (length)
        memcpy(frame->bytes, bytes, length);
    return frame;
}
static void add_frame(TqTransfer *t, Frame *frame) {
    *t->frames_end = frame;
    t->frames_end = &frame->next;
}
static void send_frames(TqTransfer *t) {
    while (t->frames && t->open && t->added) {
        Frame *frame = t->frames;
        size_t sent = 0;
        CURLcode code = curl_ws_send(t->easy, frame->bytes + frame->sent, frame->length - frame->sent, &sent, 0, frame->kind);
        frame->sent += sent;
        if (code == CURLE_AGAIN || (code == CURLE_OK && frame->sent < frame->length))
            return;
        if (code == CURLE_OK)
            t->last = now();
        /* One that failed shows in what is received. */
        t->frames = frame->next;
        if (!t->frames)
            t->frames_end = &t->frames;
        free(frame);
    }
}

/* All that has come. False if the transfer has ended by it. */
static bool take_frames(TqTransfer *t) {
    static char bytes[65536];
    while (t->open && t->owner && !t->paused) {
        const struct curl_ws_frame *frame = NULL;
        size_t length = 0;
        CURLcode code = curl_ws_recv(t->easy, bytes, sizeof bytes, &length, &frame);
        if (code == CURLE_AGAIN)
            break;
        if (code != CURLE_OK || !frame) {
            tell_end(t, code == CURLE_OK ? Lost : code_of(t, code));
            return false;
        }
        t->last = now();
        if (frame->flags & CURLWS_CLOSE) { /* it goes back as it is, once */
            size_t part = length < sizeof t->goodbye - t->goodbye_length ? length : sizeof t->goodbye - t->goodbye_length;
            memcpy(t->goodbye + t->goodbye_length, bytes, part);
            t->goodbye_length += part;
            if (!frame->bytesleft && !t->closed) {
                add_frame(t, frame_of(TqFrameClose, t->goodbye, t->goodbye_length));
                t->closed = true;
            }
        }
        t->events.frame(t->owner, (unsigned)frame->flags, bytes, length, frame->bytesleft);
    }
    return true;
}

static void run(Command *command) {
    TqTransfer *t = command->transfer;
    switch (command->kind) {
        case Start:
            if (!t->easy)
                tell_end(t, t->result);
            else if (has_room(t))
                begin(t);
            else {
                TqTransfer **end = &waiting;
                while (*end)
                    end = &(*end)->next;
                *end = t;
            }
            break;
        case Proceed:
            t->held = false;
            if (t->finished)
                tell_end(t, t->result);
            else
                go_on(t);
            break;
        case Pause:
            t->paused = true;
            break;
        case Resume:
            t->paused = false;
            go_on(t);
            break;
        case Give:
            if (t->out_at == t->out_length && t->out_at + command->length > KeptForRewind) {
                t->out_dropped |= t->out_at > 0;
                t->out_at = t->out_length = 0;
            }
            if (t->out_length + command->length > t->out_room) {
                t->out_room = t->out_length + command->length;
                t->out = realloc(t->out, t->out_room);
            }
            if (command->length)
                memcpy(t->out + t->out_length, command->bytes, command->length);
            t->out_length += command->length;
            t->out_last = command->last;
            if (t->send_paused) {
                t->send_paused = false;
                go_on(t);
            }
            break;
        case Send:
            if (t->closed) { /* nothing goes after that */
                free(command->frame);
                break;
            }
            t->closed = command->frame->kind == TqFrameClose;
            add_frame(t, command->frame);
            send_frames(t);
            break;
        case Abandon: {
            void *owner = t->owner;
            t->owner = NULL;
            t->events.gone(owner);
            if (t->finished || !t->added) {
                finish(t);
                free_transfer(t);
                break;
            }
            curl_off_t length = -1, have = 0;
            curl_easy_getinfo(t->easy, CURLINFO_CONTENT_LENGTH_DOWNLOAD_T, &length);
            curl_easy_getinfo(t->easy, CURLINFO_SIZE_DOWNLOAD_T, &have);
            if (t->websocket || !t->told || t->send_paused || length - have > Drained) {
                finish(t);
                free_transfer(t);
                break;
            }
            t->deadline = now() + 1;
            t->held = t->paused = false;
            go_on(t);
        }
    }
}

static void *thread_main(void *unused) {
    (void)unused;
    sigset_t all;
    sigfillset(&all);
    pthread_sigmask(SIG_SETMASK, &all, NULL);
    for (;;) {
        pthread_mutex_lock(&lock);
        Command *list = commands;
        bool stop = stopping;
        commands = NULL;
        commands_end = &commands;
        pthread_mutex_unlock(&lock);
        if (stop)
            break;
        while (list) {
            Command *command = list;
            list = command->next;
            run(command);
            free(command);
        }
        begin_waiting();

        int active;
        curl_multi_perform(multi, &active);
        int left;
        for (CURLMsg *message; (message = curl_multi_info_read(multi, &left));) {
            if (message->msg != CURLMSG_DONE)
                continue;
            CURL *easy = message->easy_handle;
            CURLcode result = message->data.result;
            TqTransfer *t;
            curl_easy_getinfo(easy, CURLINFO_PRIVATE, &t);
            int code = code_of(t, result);
            if (t->websocket && !code) {
                if (t->told && t->owner) { /* open: it stays, and its frames are taken below */
                    t->open = true;
                    continue;
                }
                code = BadAnswer;
            }
            if (t->held && t->owner) {
                t->result = code;
                finish(t);
            } else
                tell_end(t, code);
        }

        double time = now(), wait = 3600;
        static struct curl_waitfd *sockets; /* of the WebSockets, which curl does not watch */
        static unsigned socket_room;
        unsigned socket_count = 0;
        for (TqTransfer *t = running, *next; t; t = next) {
            next = t->next;
            if (!take_frames(t))
                continue;
            send_frames(t);
            if (t->open) {
                if (socket_count == socket_room)
                    sockets = realloc(sockets, (socket_room = 2 * socket_room + 8) * sizeof *sockets);
                curl_socket_t descriptor = CURL_SOCKET_BAD;
                curl_easy_getinfo(t->easy, CURLINFO_ACTIVESOCKET, &descriptor);
                if (descriptor != CURL_SOCKET_BAD)
                    sockets[socket_count++] = (struct curl_waitfd){.fd = descriptor, .events = (t->paused ? 0 : CURL_WAIT_POLLIN) | (t->frames ? CURL_WAIT_POLLOUT : 0)};
            }
            if (t->held || t->paused)
                t->last = time;
            double end = !t->owner ? t->deadline : t->timeout > 0 ? t->last + t->timeout : time + 3600;
            if (end <= time)
                tell_end(t, TimedOut);
            else if (end - time < wait)
                wait = end - time;
        }
        begin_waiting();
        pthread_mutex_lock(&lock);
        bool more = commands != NULL || stopping;
        pthread_mutex_unlock(&lock);
        if (!more)
            curl_multi_poll(multi, sockets, socket_count, (int)(wait * 1000) + 1, NULL);
    }
    pthread_mutex_lock(&lock);
    stopped = true;
    pthread_cond_broadcast(&over);
    pthread_mutex_unlock(&lock);
    return NULL;
}

/* At exit, before the libraries behind curl are taken down. */
static void stop(void) {
    struct timespec until;
    clock_gettime(CLOCK_REALTIME, &until);
    until.tv_sec++;
    pthread_mutex_lock(&lock);
    stopping = true;
    curl_multi_wakeup(multi);
    while (!stopped && !pthread_cond_timedwait(&over, &lock, &until)) {}
    pthread_mutex_unlock(&lock);
}
static void start_thread(void) {
    pthread_t thread;
    pthread_attr_t attributes;
    if (!open_library() || curl_global_init(CURL_GLOBAL_DEFAULT) || curl_version_info(CURLVERSION_NOW)->version_num < 0x080e00 || !(multi = curl_multi_init())) {
        multi = NULL;
        return;
    }
    curl_multi_setopt(multi, CURLMOPT_PIPELINING, CURLPIPE_MULTIPLEX);
    pthread_attr_init(&attributes);
    pthread_attr_setdetachstate(&attributes, PTHREAD_CREATE_DETACHED);
    if (pthread_create(&thread, &attributes, thread_main, NULL))
        TqFail("no thread can be started for the network");
    pthread_attr_destroy(&attributes);
    atexit(stop);
}

/* ---- From any thread */

static void enqueue(Command *command) {
    command->next = NULL;
    pthread_mutex_lock(&lock);
    *commands_end = command;
    commands_end = &command->next;
    pthread_mutex_unlock(&lock);
    curl_multi_wakeup(multi);
}
static Command *command_of(int kind, TqTransfer *transfer, size_t length) {
    Command *command = calloc(1, sizeof *command + length);
    command->kind = kind;
    command->transfer = transfer;
    command->length = length;
    return command;
}

TqTransfer *TqTransferStart(const TqTransferRequest *request, const TqTransferEvents *events, void *owner) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, start_thread);
    if (!multi)
        TqFail("URL loading needs libcurl 8.14 or newer");
    TqTransfer *t = calloc(1, sizeof *t);
    t->events = *events;
    t->owner = owner;
    t->session = request->session;
    t->limit = request->websocket ? 0 : request->limit;
    t->trust = request->trust;
    t->websocket = request->websocket;
    t->timeout = request->timeout;
    t->frames_end = &t->frames;
    const char *host = strstr(request->url, "//");
    t->place = strndup(request->url, host ? (size_t)(host - request->url) + 2 + strcspn(host + 2, "/?#") : strlen(request->url));
    for (int i = 0; i < request->field_count; i++)
        t->fields = curl_slist_append(t->fields, request->fields[i]);
    t->fields = curl_slist_append(t->fields, "Expect:");
    t->easy = curl_easy_init();
    if (!t->easy || !configure(t, request)) {
        if (t->easy)
            curl_easy_cleanup(t->easy);
        t->easy = NULL;
        t->result = request->websocket ? Unsupported : BadURL;
    }
    enqueue(command_of(Start, t, 0));
    return t;
}
void TqTransferProceed(TqTransfer *transfer) { enqueue(command_of(Proceed, transfer, 0)); }
void TqTransferPause(TqTransfer *transfer, bool paused) { enqueue(command_of(paused ? Pause : Resume, transfer, 0)); }
void TqTransferGive(TqTransfer *transfer, const void *bytes, size_t length, bool last) {
    Command *command = command_of(Give, transfer, length);
    if (length)
        memcpy(command->bytes, bytes, length);
    command->last = last;
    enqueue(command);
}
void TqTransferSendFrame(TqTransfer *transfer, unsigned kind, const void *bytes, size_t length) {
    Command *command = command_of(Send, transfer, 0);
    command->frame = frame_of(kind, bytes, length);
    enqueue(command);
}
void TqTransferAbandon(TqTransfer *transfer) { enqueue(command_of(Abandon, transfer, 0)); }
