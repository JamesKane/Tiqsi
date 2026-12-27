/* SPDX-License-Identifier: BSD-2-Clause */
/* The main queue of libdispatch, as a thing to wait for (docs/lld/wait-set.md §3). The three functions are
   exported by libdispatch for a CoreFoundation, and are in its published source and no public header. */
#include <errno.h>
#include <poll.h>
#include <unistd.h>
#ifdef __FreeBSD__
#include <fcntl.h>
#include <pthread.h>
#include <sys/types.h>
#include <sys/user.h>
#endif

#include "TqInternal.h"
#include "TqWaitSet.h"

extern void _dispatch_main_queue_callback_4CF(void *message);

#ifdef __APPLE__

extern mach_port_t _dispatch_get_main_queue_port_4CF(void);

void TqMainQueueWatch(TqWaitSet *set, bool in) { TqWaitSetPort(set, _dispatch_get_main_queue_port_4CF(), in); }
bool TqMainQueueIs(const TqEvent *event) { return event->kind == TqEventPort && event->port == _dispatch_get_main_queue_port_4CF(); }

bool TqMainQueueServe(void (*serve)(void (*)(void *), void *)) {
    union {
        mach_msg_header_t header;
        char bytes[1024];
    } message;
    kern_return_t result = mach_msg(&message.header, MACH_RCV_MSG | MACH_RCV_TIMEOUT, 0, sizeof message,
                                    _dispatch_get_main_queue_port_4CF(), 0, MACH_PORT_NULL);
    if (result != MACH_MSG_SUCCESS)
        return false;
    serve(_dispatch_main_queue_callback_4CF, &message);
    return true;
}

#else

extern uint64_t _dispatch_get_main_queue_handle_4CF(void); /* an int, or two of them; where it is an int, the rest is noise */

#ifdef __FreeBSD__

/* A pipe, of which libdispatch gives the end that it writes to: the function is declared to return an int, and the
   reading end was in the upper half. The system says which descriptor is the other end. */
static int handle = -1;
static void find_handle(void) {
    int writes = (int)_dispatch_get_main_queue_handle_4CF();
    struct kinfo_file mine = {.kf_structsize = (int)sizeof(struct kinfo_file)}, each;
    if (fcntl(writes, F_KINFO, &mine) || mine.kf_type != KF_TYPE_PIPE) {
        handle = writes; /* an eventfd */
        return;
    }
    for (int fd = 0; fd < getdtablesize(); fd++) {
        each = (struct kinfo_file){.kf_structsize = (int)sizeof(struct kinfo_file)};
        if (fd != writes && !fcntl(fd, F_KINFO, &each) && each.kf_type == KF_TYPE_PIPE &&
            each.kf_un.kf_pipe.kf_pipe_addr == mine.kf_un.kf_pipe.kf_pipe_peer) {
            handle = fd;
            return;
        }
    }
    TqFail("the handle of libdispatch's main queue is not known");
}
static int main_handle(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, find_handle);
    return handle;
}

#else

static int main_handle(void) { return (int)_dispatch_get_main_queue_handle_4CF(); }

#endif

void TqMainQueueWatch(TqWaitSet *set, bool in) { TqWaitSetDescriptor(set, main_handle(), in ? 0 : TqWaitRead, in ? TqWaitRead : 0); }
bool TqMainQueueIs(const TqEvent *event) { return event->kind == TqEventDescriptor && event->descriptor == main_handle(); }

bool TqMainQueueServe(void (*serve)(void (*)(void *), void *)) {
    struct pollfd asked = {.fd = main_handle(), .events = POLLIN};
    if (poll(&asked, 1, 0) <= 0)
        return false;
    /* It does not block. An eventfd gives a number, and a pipe a byte for each time. */
    char rung[512];
    ssize_t count;
    do
        count = read(asked.fd, rung, sizeof rung);
    while (count == sizeof rung || (count < 0 && errno == EINTR));
    serve(_dispatch_main_queue_callback_4CF, NULL);
    return true;
}

#endif
