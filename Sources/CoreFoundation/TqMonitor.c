/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/wait-set.md §5 */
#include "TqMonitor.h"

#include <stdlib.h>
#include <unistd.h>

#ifndef __APPLE__ /* a thread of our own waits */
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <signal.h>
#ifdef __linux__
#include <sys/syscall.h>
#else
#include <sys/event.h>
#endif

struct TqMonitor {
    TqMonitor *next;
    uint64_t name; /* no other has had it */
    int descriptor;
    bool ours; /* the descriptor is */
    short events;
    bool suspended, cancelled, busy;
    dispatch_queue_t queue;
    void *context;
    void (*ready)(void *), (*over)(void *);
};

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER; /* for all below, and for the flags */
static TqMonitor *all;
static uint64_t names;
static int bell[2] = {-1, -1};

static void ring(void) { (void)!write(bell[1], "", 1); }

static void end(void *context) {
    TqMonitor *monitor = context;
    monitor->over(monitor->context);
    if (monitor->ours)
        close(monitor->descriptor);
    dispatch_release(monitor->queue);
    free(monitor);
}
static void call(void *context) {
    TqMonitor *monitor = context;
    pthread_mutex_lock(&lock);
    bool cancelled = monitor->cancelled;
    pthread_mutex_unlock(&lock);
    if (!cancelled)
        monitor->ready(monitor->context);
    pthread_mutex_lock(&lock);
    monitor->busy = false;
    cancelled = monitor->cancelled;
    if (!cancelled)
        ring();
    pthread_mutex_unlock(&lock);
    if (cancelled)
        end(monitor);
}

static void *wait_for_all(void *unused) {
    (void)unused;
    struct pollfd *asked = NULL;
    uint64_t *asked_names = NULL;
    size_t room = 0;
    for (;;) {
        size_t count = 1;
        pthread_mutex_lock(&lock);
        for (TqMonitor *each = all; each; each = each->next)
            count++;
        if (count > room) {
            room = count * 2 + 16;
            asked = realloc(asked, room * sizeof *asked);
            asked_names = realloc(asked_names, room * sizeof *asked_names);
        }
        asked[0] = (struct pollfd){.fd = bell[0], .events = POLLIN};
        count = 1;
        for (TqMonitor *each = all; each; each = each->next)
            if (!each->suspended && !each->busy) {
                asked[count] = (struct pollfd){.fd = each->descriptor, .events = each->events};
                asked_names[count++] = each->name;
            }
        pthread_mutex_unlock(&lock);
        if (poll(asked, (nfds_t)count, -1) <= 0)
            continue;
        char rings[64];
        if (asked[0].revents)
            (void)!read(bell[0], rings, sizeof rings);
        pthread_mutex_lock(&lock);
        for (size_t i = 1; i < count; i++)
            for (TqMonitor *each = asked[i].revents ? all : NULL; each; each = each->next)
                if (each->name == asked_names[i]) { /* it is still there */
                    if (!each->suspended) {
                        each->busy = true;
                        dispatch_async_f(each->queue, each, call);
                    }
                    break;
                }
        pthread_mutex_unlock(&lock);
    }
    return NULL;
}
static void begin(void) {
    if (pipe2(bell, O_CLOEXEC | O_NONBLOCK))
        TqFail("the system has no descriptor to watch others with");
    pthread_t thread;
    sigset_t every, before;
    sigfillset(&every);
    pthread_sigmask(SIG_SETMASK, &every, &before);
    if (pthread_create(&thread, NULL, wait_for_all, NULL))
        TqFail("the system has no thread to watch descriptors with");
    pthread_sigmask(SIG_SETMASK, &before, NULL);
    pthread_detach(thread);
}

/* A descriptor that can be read when the process has ended, or -1. */
static int of_process(int number) {
#ifdef __linux__
    return (int)syscall(SYS_pidfd_open, number, 0);
#else /* a kqueue is itself a descriptor */
    struct kevent event;
    EV_SET(&event, (uintptr_t)number, EVFILT_PROC, EV_ADD, NOTE_EXIT, 0, NULL);
    int queue = kqueue();
    if (queue >= 0 && kevent(queue, &event, 1, NULL, 0, NULL)) {
        close(queue);
        return -1;
    }
    return queue;
#endif
}

TqMonitor *TqMonitorCreate(TqMonitorKind kind, int number, dispatch_queue_t queue, void *context, void (*ready)(void *), void (*over)(void *)) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, begin);
    TqMonitor *made = calloc(1, sizeof *made);
    *made = (TqMonitor){.descriptor = number, .events = kind == TqMonitorWrite ? POLLOUT : POLLIN, .suspended = true, .queue = queue, .context = context,
                        .ready = ready, .over = over};
    if (kind == TqMonitorExit) {
        made->ours = true;
        made->descriptor = of_process(number);
        if (made->descriptor < 0) {
            free(made);
            return NULL;
        }
    }
    dispatch_retain(queue);
    pthread_mutex_lock(&lock);
    made->name = ++names;
    made->next = all;
    all = made;
    pthread_mutex_unlock(&lock);
    return made;
}
static void suspend(TqMonitor *monitor, bool suspended) {
    pthread_mutex_lock(&lock);
    monitor->suspended = suspended;
    ring();
    pthread_mutex_unlock(&lock);
}
void TqMonitorResume(TqMonitor *monitor) { suspend(monitor, false); }
void TqMonitorSuspend(TqMonitor *monitor) { suspend(monitor, true); }
void TqMonitorCancel(TqMonitor *monitor) {
    pthread_mutex_lock(&lock);
    for (TqMonitor **each = &all; *each; each = &(*each)->next)
        if (*each == monitor) {
            *each = monitor->next;
            break;
        }
    monitor->cancelled = true;
    if (!monitor->busy)
        dispatch_async_f(monitor->queue, monitor, end);
    ring();
    pthread_mutex_unlock(&lock);
}

#else /* a source of libdispatch does all this */

struct TqMonitor {
    dispatch_source_t source;
    bool suspended;
    void *context;
    void (*ready)(void *), (*over)(void *);
};

static void call(void *context) { ((TqMonitor *)context)->ready(((TqMonitor *)context)->context); }
static void end(void *context) {
    TqMonitor *monitor = context;
    monitor->over(monitor->context);
    free(monitor);
}
TqMonitor *TqMonitorCreate(TqMonitorKind kind, int number, dispatch_queue_t queue, void *context, void (*ready)(void *), void (*over)(void *)) {
    dispatch_source_type_t type = kind == TqMonitorExit ? DISPATCH_SOURCE_TYPE_PROC : kind == TqMonitorWrite ? DISPATCH_SOURCE_TYPE_WRITE : DISPATCH_SOURCE_TYPE_READ;
    unsigned long mask = kind == TqMonitorExit ? DISPATCH_PROC_EXIT : 0;
    TqMonitor *made = calloc(1, sizeof *made);
    *made = (TqMonitor){.suspended = true, .context = context, .ready = ready, .over = over};
    made->source = dispatch_source_create(type, (uintptr_t)number, mask, queue);
    dispatch_set_context(made->source, made);
    dispatch_source_set_event_handler_f(made->source, call);
    dispatch_source_set_cancel_handler_f(made->source, end);
    return made;
}
void TqMonitorResume(TqMonitor *monitor) {
    dispatch_source_t source = monitor->source;
    dispatch_retain(source); /* another thread may cancel it as soon as it runs */
    monitor->suspended = false;
    dispatch_resume(source);
    dispatch_release(source);
}
void TqMonitorSuspend(TqMonitor *monitor) {
    monitor->suspended = true;
    dispatch_suspend(monitor->source);
}
void TqMonitorCancel(TqMonitor *monitor) {
    dispatch_source_t source = monitor->source;
    bool suspended = monitor->suspended;
    dispatch_source_cancel(source);
    if (suspended)
        dispatch_resume(source);
    dispatch_release(source);
}
#endif
