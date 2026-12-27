/* SPDX-License-Identifier: BSD-2-Clause */
/* Message ports over Unix sockets (docs/lld/local-ports.md). */
#import <Foundation/NSObject.h>
#import <Foundation/NSString.h>

#include <CoreFoundation/CFMessagePort.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

#include "TqFolders.h"
#include "TqMonitor.h"
#include "TqRunLoop.h"
#include "TqRuntime.h"

/* ---- §3: a connection, which either end reads and writes in the same way */

enum { HeaderSize = 24, MostData = 256 << 20, MostWaiting = 128 };
enum { KindName = 1, KindRequest, KindReply };

typedef struct {
    int kind;
    bool wanted; /* a reply is */
    uint32_t which;
    SInt32 number;
} Head;

typedef struct {
    atomic_int uses; /* its port, the monitor that reads it, a request, or who writes the rest */
    int descriptor;
    id port; /* weak */
    TqMonitor *monitor;
    pthread_mutex_t lock;
    pthread_cond_t free;
    bool writing, ended, paused;
    int waiting; /* requests that the program has not got yet */
    /* What was read and is no whole frame. For the port's queue alone. */
    uint8_t *in;
    size_t length, room;
    bool named;
} Link;

typedef struct Request {
    struct Request *next;
    Link *link;
    Head head;
    CFDataRef data;
} Request;

typedef struct Wait {
    struct Wait *next;
    uint32_t which;
    bool done;
    CFDataRef reply;
    CFRunLoopSourceRef source;
} Wait;

/* A name that this process owns (§2). */
typedef struct {
    int descriptor, owner;
    char *path, *owner_path;
    id port; /* weak */
    TqMonitor *monitor;
} Listener;

struct __CFMessagePort {
    TqInstance base;
    pthread_mutex_t lock;
    bool remote, valid;
    CFStringRef name;
    CFMessagePortInvalidationCallBack ended;
    dispatch_queue_t queue; /* the library's, for all that comes in */
    /* Local */
    CFMessagePortCallBack callout;
    CFMessagePortContext context;
    Listener *listener;
    TqList links;
    Request *first, **last;
    CFRunLoopSourceRef source; /* not retained: the source holds this object */
    dispatch_queue_t program;
    /* Remote */
    Link *link;
    Wait *waits;
    uint32_t which;
};

static CFMessagePortRef held(id *place) { return (CFMessagePortRef)(void *)objc_loadWeakRetained(place); }

static void link_release(Link *link) {
    if (atomic_fetch_sub(&link->uses, 1) != 1)
        return;
    close(link->descriptor);
    objc_storeWeak(&link->port, nil);
    pthread_mutex_destroy(&link->lock);
    pthread_cond_destroy(&link->free);
    free(link->in);
    free(link);
}
static Link *link_retain(Link *link) {
    atomic_fetch_add(&link->uses, 1);
    return link;
}
/* No more is read or written. */
static void link_end(Link *link) {
    pthread_mutex_lock(&link->lock);
    bool was = link->ended;
    link->ended = true;
    pthread_cond_broadcast(&link->free);
    pthread_mutex_unlock(&link->lock);
    if (was)
        return;
    shutdown(link->descriptor, SHUT_RDWR);
    TqMonitorCancel(link->monitor); /* its last function gives up its use of the link */
}
/* So many requests wait for the program that this sender has to. */
static void link_count(Link *link, int by) {
    pthread_mutex_lock(&link->lock);
    link->waiting += by;
    bool pause = !link->ended && !link->paused && link->waiting >= MostWaiting, resume = !link->ended && link->paused && link->waiting < MostWaiting / 2;
    if (pause || resume)
        link->paused = pause;
    /* Within the lock, so that these come in the order of the flag. */
    if (pause)
        TqMonitorSuspend(link->monitor);
    if (resume)
        TqMonitorResume(link->monitor);
    pthread_mutex_unlock(&link->lock);
}

static void put32(uint8_t *to, uint32_t value) {
    for (int i = 0; i < 4; i++)
        to[i] = (uint8_t)(value >> 8 * i);
}
static uint32_t get32(const uint8_t *from) { return from[0] | (uint32_t)from[1] << 8 | (uint32_t)from[2] << 16 | (uint32_t)from[3] << 24; }

/* What was written: all, or as much as could be at once. -1 if the other end is gone. */
static ssize_t write_some(int descriptor, const uint8_t *bytes, size_t length) {
#ifdef SO_NOSIGPIPE
    int flags = 0; /* the socket has the option */
#else
    int flags = MSG_NOSIGNAL;
#endif
    size_t done = 0;
    while (done < length) {
        ssize_t count = send(descriptor, bytes + done, length - done, flags);
        if (count < 0 && errno == EINTR)
            continue;
        if (count < 0 && (errno == EAGAIN || errno == EWOULDBLOCK || errno == ENOBUFS))
            break;
        if (count < 0)
            return -1;
        done += (size_t)count;
    }
    return (ssize_t)done;
}
typedef struct {
    Link *link;
    size_t length, done;
    uint8_t bytes[];
} Rest;
static void written(Link *link) {
    pthread_mutex_lock(&link->lock);
    link->writing = false;
    pthread_cond_signal(&link->free);
    pthread_mutex_unlock(&link->lock);
}
static void write_rest(void *context) {
    Rest *rest = context;
    Link *link = rest->link;
    while (rest->done < rest->length) {
        struct pollfd asked = {.fd = link->descriptor, .events = POLLOUT};
        poll(&asked, 1, -1);
        ssize_t count = write_some(link->descriptor, rest->bytes + rest->done, rest->length - rest->done);
        if (count < 0) {
            link_end(link);
            break;
        }
        rest->done += (size_t)count;
    }
    written(link);
    link_release(link);
    free(rest);
}

static struct timespec after(CFTimeInterval seconds) {
    struct timespec now;
    clock_gettime(CLOCK_REALTIME, &now);
    seconds = seconds > 1e9 ? 1e9 : seconds > 0 ? seconds : 0;
    now.tv_sec += (time_t)seconds;
    now.tv_nsec += (long)((seconds - (double)(time_t)seconds) * 1e9);
    if (now.tv_nsec >= 1000000000)
        now.tv_nsec -= 1000000000, now.tv_sec++;
    return now;
}
/* A frame that was begun is written to its end, whatever the time: only the wait for the one before it is limited. */
static SInt32 link_send(Link *link, Head head, CFDataRef data, CFTimeInterval timeout) {
    struct timespec until = after(timeout);
    pthread_mutex_lock(&link->lock);
    int error = 0;
    while (link->writing && !link->ended && !error)
        error = pthread_cond_timedwait(&link->free, &link->lock, &until);
    bool ended = link->ended, busy = link->writing;
    if (!ended && !busy)
        link->writing = true;
    pthread_mutex_unlock(&link->lock);
    if (ended || busy)
        return ended ? kCFMessagePortTransportError : kCFMessagePortSendTimeout;

    size_t size = data ? (size_t)CFDataGetLength(data) : 0, length = HeaderSize + size;
    Rest *rest = length <= MostData + (size_t)HeaderSize ? malloc(sizeof *rest + length) : NULL;
    if (!rest) {
        written(link);
        return kCFMessagePortTransportError;
    }
    *rest = (Rest){.link = link, .length = length};
    memcpy(rest->bytes, "TqP1", 4);
    rest->bytes[4] = (uint8_t)head.kind, rest->bytes[5] = head.wanted, rest->bytes[6] = rest->bytes[7] = 0;
    put32(rest->bytes + 8, head.which);
    put32(rest->bytes + 12, (uint32_t)head.number);
    put32(rest->bytes + 16, (uint32_t)size);
    put32(rest->bytes + 20, 0);
    if (size)
        CFDataGetBytes(data, CFRangeMake(0, (CFIndex)size), rest->bytes + HeaderSize);
    ssize_t count = write_some(link->descriptor, rest->bytes, length);
    if (count >= 0 && (size_t)count < length) {
        rest->done = (size_t)count;
        link_retain(link);
        dispatch_async_f(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), rest, write_rest);
        return kCFMessagePortSuccess;
    }
    free(rest);
    written(link);
    return count < 0 ? kCFMessagePortTransportError : kCFMessagePortSuccess;
}

static bool take(CFMessagePortRef port, Link *link, Head head, const uint8_t *bytes, size_t length);

static void lost(CFMessagePortRef port, Link *link) {
    link_end(link);
    if (port->remote) {
        CFMessagePortInvalidate(port);
        return;
    }
    pthread_mutex_lock(&port->lock);
    bool had = TqListRemove(&port->links, link);
    pthread_mutex_unlock(&port->lock);
    if (had)
        link_release(link);
}
static void readable(void *context) {
    Link *link = context;
    CFMessagePortRef port = held(&link->port);
    if (!port) {
        link_end(link);
        return;
    }
    if (link->room - link->length < 16384)
        link->in = realloc(link->in, link->room = link->room * 2 + 32768);
    ssize_t count = recv(link->descriptor, link->in + link->length, link->room - link->length, 0);
    bool good = count > 0 || (count < 0 && (errno == EAGAIN || errno == EINTR));
    if (count > 0)
        link->length += (size_t)count;
    size_t done = 0;
    while (good && link->length - done >= HeaderSize) {
        const uint8_t *at = link->in + done;
        size_t size = get32(at + 16);
        good = !memcmp(at, "TqP1", 4) && at[4] >= KindName && at[4] <= KindReply && at[5] <= 1 && !at[6] && !at[7] && !get32(at + 20) && size <= MostData;
        if (!good || link->length - done - HeaderSize < size)
            break;
        good = take(port, link, (Head){at[4], at[5], get32(at + 8), (SInt32)get32(at + 12)}, at + HeaderSize, size);
        done += HeaderSize + size;
    }
    link->length -= done;
    memmove(link->in, link->in + done, link->length);
    if (!link->length && link->room > 1 << 20) { /* a large one is over */
        free(link->in);
        link->in = NULL;
        link->room = 0;
    }
    if (!good)
        lost(port, link);
    CFRelease(port);
}
static void unread(void *context) { link_release(context); }

static void prepare_socket(int descriptor) {
    fcntl(descriptor, F_SETFD, FD_CLOEXEC);
    fcntl(descriptor, F_SETFL, fcntl(descriptor, F_GETFL) | O_NONBLOCK);
#ifdef SO_NOSIGPIPE
    setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &(int){1}, sizeof(int));
#endif
}
/* It has two uses: the caller's, and its monitor's. */
static Link *link_make(CFMessagePortRef port, int descriptor) {
    prepare_socket(descriptor);
    Link *link = calloc(1, sizeof *link);
    atomic_init(&link->uses, 2);
    link->descriptor = descriptor;
    objc_storeWeak(&link->port, (id)(void *)port);
    pthread_mutex_init(&link->lock, NULL);
    pthread_cond_init(&link->free, NULL);
    link->monitor = TqMonitorCreate(TqMonitorRead, descriptor, port->queue, link, readable, unread);
    return link;
}

/* ---- §2: names */

static int open_socket(void) {
    int descriptor = socket(AF_UNIX, SOCK_STREAM, 0);
    if (descriptor >= 0)
        fcntl(descriptor, F_SETFD, FD_CLOEXEC);
    return descriptor;
}
/* The path of the socket for a name, or NULL if there is no folder that is this person's alone. Free it. */
static char *path_for(CFStringRef name) {
    char folder[1024];
    const char *runtime = getenv("XDG_RUNTIME_DIR");
    if (runtime && *runtime == '/')
        snprintf(folder, sizeof folder, "%s/tiqsi-ports", runtime);
    else {
        CFStringRef temporary = TqTemporaryFolderCopy();
        char text[900] = "";
        if (temporary)
            CFStringGetFileSystemRepresentation(temporary, text, sizeof text);
        if (temporary)
            CFRelease(temporary);
        snprintf(folder, sizeof folder, "%s%stiqsi-ports-%u", text, *text && text[strlen(text) - 1] == '/' ? "" : "/", (unsigned)geteuid());
    }
    struct stat about;
    mkdir(folder, 0700);
    if (lstat(folder, &about) || !S_ISDIR(about.st_mode) || about.st_uid != geteuid() || about.st_mode & 077)
        return NULL;
    /* FNV-1a of 128 bits */
    unsigned __int128 hash = (unsigned __int128)0x6c62272e07bb0142 << 64 | 0x62b821756295c58d, prime = (unsigned __int128)1 << 88 | 0x13b;
    CFDataRef text = CFStringCreateExternalRepresentation(NULL, name, kCFStringEncodingUTF8, '?');
    for (CFIndex i = 0; i < CFDataGetLength(text); i++)
        hash = (hash ^ CFDataGetBytePtr(text)[i]) * prime;
    CFRelease(text);
    char *path = NULL;
    if (asprintf(&path, "%s/%016llx%016llx", folder, (unsigned long long)(hash >> 64), (unsigned long long)hash) < 0)
        return NULL;
    if (strlen(path) < sizeof ((struct sockaddr_un *)0)->sun_path)
        return path;
    free(path);
    return NULL;
}
static struct sockaddr_un address_of(const char *path) {
    struct sockaddr_un address = {.sun_family = AF_UNIX};
    strncpy(address.sun_path, path, sizeof address.sun_path - 1);
    return address;
}

/* The descriptor whose lock owns the name, or -1 if somebody has it. */
static int own(const char *path) {
    for (;;) {
        int owner = open(path, O_RDWR | O_CREAT | O_CLOEXEC | O_NOFOLLOW, 0600);
        struct stat mine, there;
        if (owner < 0)
            return -1;
        if (flock(owner, LOCK_EX | LOCK_NB)) {
            close(owner);
            return -1;
        }
        /* The last owner removes the file, perhaps after this one opened it. */
        if (!fstat(owner, &mine) && !stat(path, &there) && mine.st_ino == there.st_ino && mine.st_dev == there.st_dev)
            return owner;
        close(owner);
    }
}

static void accepts(void *context) {
    Listener *listener = context;
    int descriptor = accept(listener->descriptor, NULL, NULL);
    if (descriptor < 0)
        return;
    CFMessagePortRef port = held(&listener->port);
    if (!port) {
        close(descriptor);
        return;
    }
    Link *link = link_make(port, descriptor);
    pthread_mutex_lock(&port->lock);
    bool valid = port->valid;
    if (valid) {
        TqListInsert(&port->links, port->links.count, link);
        TqMonitorResume(link->monitor);
    }
    pthread_mutex_unlock(&port->lock);
    if (!valid) {
        link_end(link);
        link_release(link);
    }
    CFRelease(port);
}
static void not_listening(void *context) {
    Listener *listener = context;
    close(listener->descriptor);
    close(listener->owner);
    objc_storeWeak(&listener->port, nil);
    free(listener->path);
    free(listener->owner_path);
    free(listener);
}
static void listener_end(Listener *listener) {
    unlink(listener->path);
    unlink(listener->owner_path);
    TqMonitorCancel(listener->monitor);
}
static Listener *listener_make(CFMessagePortRef port, CFStringRef name) {
    char *path = path_for(name), *owner_path = NULL;
    if (!path || asprintf(&owner_path, "%s.lock", path) < 0) {
        free(path);
        return NULL;
    }
    struct sockaddr_un address = address_of(path);
    int owner = own(owner_path), descriptor = owner >= 0 ? open_socket() : -1;
    if (owner >= 0)
        unlink(path);
    if (descriptor < 0 || bind(descriptor, (struct sockaddr *)&address, sizeof address) || listen(descriptor, 64)) {
        if (descriptor >= 0)
            close(descriptor);
        if (owner >= 0)
            close(owner);
        free(path);
        free(owner_path);
        return NULL;
    }
    prepare_socket(descriptor);
    Listener *made = calloc(1, sizeof *made);
    *made = (Listener){.descriptor = descriptor, .owner = owner, .path = path, .owner_path = owner_path};
    objc_storeWeak(&made->port, (id)(void *)port);
    made->monitor = TqMonitorCreate(TqMonitorRead, descriptor, port->queue, made, accepts, not_listening);
    TqMonitorResume(made->monitor);
    return made;
}

/* The ports of this process by their names. */
typedef struct {
    id port; /* weak */
    CFMessagePortRef address;
    CFStringRef name;
    bool remote;
} Entry;
static pthread_mutex_t making = PTHREAD_MUTEX_INITIALIZER; /* while one is looked for or made */
static pthread_mutex_t table_lock = PTHREAD_MUTEX_INITIALIZER;
static TqList table;

static CFMessagePortRef find(CFStringRef name, bool remote) {
    CFMessagePortRef found = NULL;
    pthread_mutex_lock(&table_lock);
    for (size_t i = 0; i < table.count && !found; i++) {
        Entry *each = table.items[i];
        if (each->remote == remote && CFEqual(each->name, name))
            found = held(&each->port);
    }
    pthread_mutex_unlock(&table_lock);
    return found;
}
static void enter(CFMessagePortRef port) {
    Entry *entry = calloc(1, sizeof *entry);
    entry->address = port;
    entry->name = CFRetain(port->name);
    entry->remote = port->remote;
    objc_storeWeak(&entry->port, (id)(void *)port);
    pthread_mutex_lock(&table_lock);
    TqListInsert(&table, table.count, entry);
    pthread_mutex_unlock(&table_lock);
}
static void leave(CFMessagePortRef port) {
    Entry *entry = NULL;
    pthread_mutex_lock(&table_lock);
    for (size_t i = 0; i < table.count && !entry; i++)
        if (((Entry *)table.items[i])->address == port)
            entry = table.items[i];
    if (entry)
        TqListRemove(&table, entry);
    pthread_mutex_unlock(&table_lock);
    if (!entry)
        return;
    objc_storeWeak(&entry->port, nil);
    CFRelease(entry->name);
    free(entry);
}

/* ---- The object */

@interface TqMessagePort : NSObject
@end
@implementation TqMessagePort
- (CFTypeID)tq_typeID { return TqTypeMessagePort; }
- (NSString *)description {
    CFMessagePortRef me = (CFMessagePortRef)(void *)self;
    return [NSString stringWithFormat:@"<CFMessagePort %p [%p]>{valid = %@, remote = %@, name = %@}", (void *)self, (const void *)CFGetAllocator((CFTypeRef)self),
                                      CFMessagePortIsValid(me) ? @"Yes" : @"No", me->remote ? @"Yes" : @"No", (id)me->name];
}
- (void)dealloc {
    CFMessagePortRef me = (CFMessagePortRef)(void *)self;
    CFMessagePortInvalidate(me);
    if (me->name)
        CFRelease(me->name);
    if (me->program)
        dispatch_release(me->program);
    dispatch_release(me->queue);
    pthread_mutex_destroy(&me->lock);
    TqDestroy(self);
    return;
    [super dealloc]; /* not reached: TqDestroy has ended the object */
}
@end

CFTypeID CFMessagePortGetTypeID(void) { return TqTypeMessagePort; }

static CFMessagePortRef make(CFAllocatorRef allocator, CFStringRef name, bool remote) {
    CFMessagePortRef made = TqCreate(allocator, [TqMessagePort class], TqTypeMessagePort, sizeof *made);
    if (!made)
        return NULL;
    pthread_mutex_init(&made->lock, NULL);
    made->remote = remote;
    made->valid = true;
    made->name = name ? CFStringCreateCopy(NULL, name) : NULL;
    made->last = &made->first;
    made->queue = dispatch_queue_create("tiqsi.message-port", NULL);
    return made;
}
/* Gone before anybody had it. */
static void unmake(CFMessagePortRef port) {
    port->context.info = NULL;
    CFRelease(port);
}

CFMessagePortRef CFMessagePortCreateLocal(CFAllocatorRef allocator, CFStringRef name, CFMessagePortCallBack callout, CFMessagePortContext *context, Boolean *kept) {
    if (kept)
        *kept = true;
    pthread_mutex_lock(&making);
    CFMessagePortRef made = name ? find(name, false) : NULL;
    if (!made && (made = make(allocator, name, false))) {
        made->callout = callout;
        if (name && !(made->listener = listener_make(made, name))) {
            unmake(made);
            made = NULL;
        } else {
            TqContextTake((TqContext *)&made->context, context);
            if (name)
                enter(made);
            if (kept)
                *kept = false;
        }
    }
    pthread_mutex_unlock(&making);
    return made;
}
CFMessagePortRef CFMessagePortCreateRemote(CFAllocatorRef allocator, CFStringRef name) {
    if (!name)
        return NULL;
    pthread_mutex_lock(&making);
    CFMessagePortRef made = find(name, true);
    char *path = made ? NULL : path_for(name);
    if (path) {
        struct sockaddr_un address = address_of(path);
        int descriptor = open_socket();
        if (descriptor >= 0 && !connect(descriptor, (struct sockaddr *)&address, sizeof address) && (made = make(allocator, name, true))) {
            made->link = link_make(made, descriptor);
            CFDataRef text = CFStringCreateExternalRepresentation(NULL, name, kCFStringEncodingUTF8, '?');
            link_send(made->link, (Head){.kind = KindName}, text, 0);
            CFRelease(text);
            enter(made);
            TqMonitorResume(made->link->monitor);
        } else if (descriptor >= 0)
            close(descriptor);
        free(path);
    }
    pthread_mutex_unlock(&making);
    return made;
}

Boolean CFMessagePortIsRemote(CFMessagePortRef port) { return port->remote; }
Boolean CFMessagePortIsValid(CFMessagePortRef port) {
    pthread_mutex_lock(&port->lock);
    bool valid = port->valid;
    pthread_mutex_unlock(&port->lock);
    return valid;
}
CFStringRef CFMessagePortGetName(CFMessagePortRef port) { return port->name; }
Boolean CFMessagePortSetName(CFMessagePortRef port, CFStringRef name) {
    bool named = false;
    if (!name || port->remote)
        return false;
    pthread_mutex_lock(&making);
    if (!port->name && CFMessagePortIsValid(port) && (port->listener = listener_make(port, name))) {
        port->name = CFStringCreateCopy(NULL, name);
        enter(port);
        named = true;
    }
    pthread_mutex_unlock(&making);
    return named;
}
void CFMessagePortGetContext(CFMessagePortRef port, CFMessagePortContext *context) { *context = port->context; }
CFMessagePortInvalidationCallBack CFMessagePortGetInvalidationCallBack(CFMessagePortRef port) { return port->ended; }
void CFMessagePortSetInvalidationCallBack(CFMessagePortRef port, CFMessagePortInvalidationCallBack callout) {
    pthread_mutex_lock(&port->lock);
    bool valid = port->valid;
    if (valid)
        port->ended = callout;
    pthread_mutex_unlock(&port->lock);
    if (!valid && callout)
        callout(port, port->context.info);
}

static void request_free(Request *request) {
    link_count(request->link, -1);
    link_release(request->link);
    CFRelease(request->data);
    free(request);
}

void CFMessagePortInvalidate(CFMessagePortRef port) {
    pthread_mutex_lock(&port->lock);
    if (!port->valid) {
        pthread_mutex_unlock(&port->lock);
        return;
    }
    port->valid = false;
    CFRunLoopSourceRef source = port->source;
    if (source)
        CFRetain(source);
    port->source = NULL;
    Listener *listener = port->listener;
    port->listener = NULL;
    TqList links = port->links;
    port->links = (TqList){0};
    Link *link = port->link;
    port->link = NULL;
    Request *requests = port->first;
    port->first = NULL;
    port->last = &port->first;
    for (Wait *each = port->waits; each; each = each->next)
        TqSourceRing(each->source);
    pthread_mutex_unlock(&port->lock);

    leave(port);
    if (listener)
        listener_end(listener);
    for (Request *next; requests; requests = next) {
        next = requests->next;
        request_free(requests);
    }
    if (link)
        TqListInsert(&links, 0, link);
    for (size_t i = 0; i < links.count; i++) {
        link_end(links.items[i]);
        link_release(links.items[i]);
    }
    free(links.items);
    if (source) {
        CFRunLoopSourceInvalidate(source);
        CFRelease(source);
    }
    if (port->ended)
        port->ended(port, port->context.info);
    void *info = port->context.info;
    port->context.info = NULL;
    if (info && port->context.release)
        port->context.release(info);
    /* A remote port of this process does not have to wait for its end of the socket. */
    CFMessagePortRef other = !port->remote && port->name ? find(port->name, true) : NULL;
    if (other) {
        CFMessagePortInvalidate(other);
        CFRelease(other);
    }
}

/* ---- §4: the local end */

static void perform(void *context) {
    CFMessagePortRef port = context;
    pthread_mutex_lock(&port->lock);
    Request *request = port->first;
    if (request && !(port->first = request->next))
        port->last = &port->first;
    if (port->first && port->source)
        TqSourceRing(port->source); /* for the next */
    pthread_mutex_unlock(&port->lock);
    if (!request)
        return;
    CFRetain(port);
    void *info = port->context.info;
    if (info && port->context.retain)
        info = (void *)(uintptr_t)port->context.retain(info);
    CFDataRef reply = port->callout ? port->callout(port, request->head.number, request->data, info) : NULL;
    if (request->head.wanted &&
        link_send(request->link, (Head){.kind = KindReply, .which = request->head.which, .number = request->head.number}, reply, 1) != kCFMessagePortSuccess)
        link_end(request->link);
    if (reply)
        CFRelease(reply);
    if (info && port->context.release)
        port->context.release(info);
    request_free(request);
    CFRelease(port);
}
static void perform_queued(void *context) {
    perform(context);
    CFRelease(context);
}

static bool take(CFMessagePortRef port, Link *link, Head head, const uint8_t *bytes, size_t length) {
    CFDataRef data = CFDataCreate(NULL, bytes, (CFIndex)length);
    if (port->remote) {
        pthread_mutex_lock(&port->lock);
        for (Wait *each = port->waits; each && head.kind == KindReply; each = each->next)
            if (each->which == head.which && !each->done) {
                each->done = true;
                each->reply = CFRetain(data);
                TqSourceRing(each->source);
            }
        pthread_mutex_unlock(&port->lock);
        CFRelease(data);
        return head.kind == KindReply;
    }
    if (head.kind == KindName) {
        CFDataRef name = CFStringCreateExternalRepresentation(NULL, port->name, kCFStringEncodingUTF8, '?');
        bool right = !link->named && CFEqual(name, data);
        link->named = right;
        CFRelease(name);
        CFRelease(data);
        return right;
    }
    if (head.kind != KindRequest || !link->named) {
        CFRelease(data);
        return false;
    }
    Request *request = calloc(1, sizeof *request);
    *request = (Request){.link = link_retain(link), .head = head, .data = data};
    link_count(link, 1);
    pthread_mutex_lock(&port->lock);
    bool valid = port->valid;
    dispatch_queue_t program = port->program;
    if (valid) {
        *port->last = request;
        port->last = &request->next;
        if (program)
            dispatch_async_f(program, (void *)(uintptr_t)CFRetain(port), perform_queued);
        else if (port->source)
            TqSourceRing(port->source);
    }
    pthread_mutex_unlock(&port->lock);
    if (!valid)
        request_free(request);
    return true;
}

static const void *hold(const void *port) { return CFRetain(port); }
static void let_go(const void *info) {
    CFMessagePortRef port = (CFMessagePortRef)(uintptr_t)info;
    pthread_mutex_lock(&port->lock);
    port->source = NULL;
    pthread_mutex_unlock(&port->lock);
    CFRelease(port);
}
CFRunLoopSourceRef CFMessagePortCreateRunLoopSource(CFAllocatorRef allocator, CFMessagePortRef port, CFIndex order) {
    pthread_mutex_lock(&port->lock);
    CFRunLoopSourceRef source = port->source;
    bool can = port->valid && !port->remote && !port->program;
    if (source)
        CFRetain(source);
    pthread_mutex_unlock(&port->lock);
    if (source || !can)
        return source;
    CFRunLoopSourceContext context = {.info = port, .retain = hold, .release = let_go, .perform = perform};
    source = CFRunLoopSourceCreate(allocator, order, &context);
    pthread_mutex_lock(&port->lock);
    port->source = source;
    if (port->first)
        TqSourceRing(source);
    pthread_mutex_unlock(&port->lock);
    return source;
}
void CFMessagePortSetDispatchQueue(CFMessagePortRef port, dispatch_queue_t queue) {
    if (port->remote)
        return;
    if (queue)
        dispatch_retain(queue);
    pthread_mutex_lock(&port->lock);
    dispatch_queue_t old = port->program;
    port->program = queue;
    for (Request *each = port->first; queue && each; each = each->next)
        dispatch_async_f(queue, (void *)(uintptr_t)CFRetain(port), perform_queued);
    pthread_mutex_unlock(&port->lock);
    if (old)
        dispatch_release(old);
}

/* ---- §5: the remote end */

static void nothing(void *info) { (void)info; }
SInt32 CFMessagePortSendRequest(CFMessagePortRef port, SInt32 number, CFDataRef data, CFTimeInterval send_timeout, CFTimeInterval reply_timeout, CFStringRef mode,
                                CFDataRef *reply) {
    if (reply)
        *reply = NULL;
    if (!port->remote)
        return kCFMessagePortIsInvalid;
    Wait wait = {0};
    if (mode) {
        CFRunLoopSourceContext context = {.perform = nothing};
        wait.source = CFRunLoopSourceCreate(NULL, 0, &context);
        CFRunLoopAddSource(CFRunLoopGetCurrent(), wait.source, mode);
    }
    pthread_mutex_lock(&port->lock);
    Link *link = port->valid ? link_retain(port->link) : NULL;
    wait.which = ++port->which;
    if (link && mode) {
        wait.next = port->waits;
        port->waits = &wait;
    }
    pthread_mutex_unlock(&port->lock);

    SInt32 result = kCFMessagePortIsInvalid;
    if (link) {
        CFRetain(port);
        result = link_send(link, (Head){.kind = KindRequest, .wanted = mode != NULL, .which = wait.which, .number = number}, data, send_timeout);
        link_release(link);
        if (mode) {
            CFTimeInterval left = reply_timeout > 1e9 ? 1e9 : reply_timeout;
            uint64_t until = TqNow() + (left > 0 ? (uint64_t)(left * 1e9) : 0);
            bool valid = true;
            for (bool more = result == kCFMessagePortSuccess; more;) {
                uint64_t now = TqNow();
                CFRunLoopRunInMode(mode, now < until ? (double)(until - now) / 1e9 : 0, true);
                pthread_mutex_lock(&port->lock);
                valid = port->valid;
                more = !wait.done && valid && TqNow() < until;
                pthread_mutex_unlock(&port->lock);
            }
            pthread_mutex_lock(&port->lock);
            for (Wait **each = &port->waits; *each; each = &(*each)->next)
                if (*each == &wait) {
                    *each = wait.next;
                    break;
                }
            pthread_mutex_unlock(&port->lock);
            if (result == kCFMessagePortSuccess && !wait.done)
                result = valid ? kCFMessagePortReceiveTimeout : kCFMessagePortBecameInvalidError;
            if (reply && result == kCFMessagePortSuccess)
                *reply = wait.reply;
            else if (wait.reply)
                CFRelease(wait.reply);
        }
        if (result == kCFMessagePortTransportError)
            CFMessagePortInvalidate(port);
        CFRelease(port);
    }
    if (wait.source) {
        CFRunLoopSourceInvalidate(wait.source);
        CFRelease(wait.source);
    }
    return result;
}
