/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/wait-set.md §2 */
#include "TqWaitSet.h"

#include <errno.h>
#include <fcntl.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

uint64_t TqNow(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return (uint64_t)now.tv_sec * 1000000000 + (uint64_t)now.tv_nsec;
}

static struct timespec span(uint64_t nanoseconds) {
    return (struct timespec){(time_t)(nanoseconds / 1000000000), (long)(nanoseconds % 1000000000)};
}

#ifdef __linux__

#include <sys/epoll.h>
#include <sys/eventfd.h>
#include <sys/syscall.h>

bool TqWaitSetOpen(TqWaitSet *set) {
    set->queue = epoll_create1(EPOLL_CLOEXEC);
    set->bell = eventfd(0, EFD_CLOEXEC | EFD_NONBLOCK);
    if (set->queue < 0 || set->bell < 0) {
        TqWaitSetClose(set);
        return false;
    }
    TqWaitSetDescriptor(set, set->bell, 0, TqWaitRead);
    return true;
}
void TqWaitSetClose(TqWaitSet *set) {
    if (set->queue >= 0)
        close(set->queue);
    if (set->bell >= 0)
        close(set->bell);
}

void TqWaitSetDescriptor(TqWaitSet *set, int descriptor, unsigned old, unsigned new) {
    struct epoll_event event = {.data.fd = descriptor,
                                .events = (new & TqWaitRead ? EPOLLIN : 0) | (new & TqWaitWrite ? EPOLLOUT : 0)};
    if (old != new)
        epoll_ctl(set->queue, !old ? EPOLL_CTL_ADD : !new ? EPOLL_CTL_DEL : EPOLL_CTL_MOD, descriptor, &event);
}

void TqWaitSetRing(TqWaitSet *set) {
    uint64_t one = 1;
    while (write(set->bell, &one, sizeof one) < 0 && errno == EINTR)
        ;
}

static int wait_one(int queue, struct epoll_event *event, uint64_t left) {
#ifdef SYS_epoll_pwait2
    static bool lacks;
    if (!lacks) {
        struct timespec time = span(left);
        int count = (int)syscall(SYS_epoll_pwait2, queue, event, 1, left == TQ_FOREVER ? NULL : &time, NULL, 0);
        if (count >= 0 || errno != ENOSYS)
            return count;
        lacks = true;
    }
#endif
    uint64_t milliseconds = left / 1000000 + (left % 1000000 != 0);
    return epoll_wait(queue, event, 1, left == TQ_FOREVER ? -1 : milliseconds > 1000000000 ? 1000000000 : (int)milliseconds);
}

static bool next(TqWaitSet *set, uint64_t left, TqEvent *result) {
    struct epoll_event event;
    int count = wait_one(set->queue, &event, left);
    if (count < 0)
        return false;
    if (count == 0) {
        result->kind = TqEventTime;
    } else if (event.data.fd == set->bell) {
        uint64_t rung;
        while (read(set->bell, &rung, sizeof rung) < 0 && errno == EINTR)
            ;
        result->kind = TqEventBell;
    } else {
        result->kind = TqEventDescriptor;
        result->descriptor = event.data.fd;
        bool over = event.events & (EPOLLERR | EPOLLHUP);
        result->ready = (over || event.events & EPOLLIN ? TqWaitRead : 0) | (over || event.events & EPOLLOUT ? TqWaitWrite : 0);
    }
    return true;
}

#else

#include <sys/types.h>
#include <sys/event.h>
#include <sys/time.h>

static void change(TqWaitSet *set, uintptr_t what, int filter, int flags, unsigned fflags) {
    struct kevent event;
    EV_SET(&event, what, (short)filter, (unsigned short)flags, fflags, 0, NULL);
    while (kevent(set->queue, &event, 1, NULL, 0, NULL) < 0 && errno == EINTR)
        ;
}

bool TqWaitSetOpen(TqWaitSet *set) {
    set->bell = -1;
    set->queue = kqueue();
    if (set->queue < 0)
        return false;
    fcntl(set->queue, F_SETFD, FD_CLOEXEC);
    change(set, 0, EVFILT_USER, EV_ADD | EV_CLEAR, 0);
    return true;
}
void TqWaitSetClose(TqWaitSet *set) { close(set->queue); }

void TqWaitSetDescriptor(TqWaitSet *set, int descriptor, unsigned old, unsigned new) {
    if ((old ^ new) & TqWaitRead)
        change(set, (uintptr_t)descriptor, EVFILT_READ, new & TqWaitRead ? EV_ADD : EV_DELETE, 0);
    if ((old ^ new) & TqWaitWrite)
        change(set, (uintptr_t)descriptor, EVFILT_WRITE, new & TqWaitWrite ? EV_ADD : EV_DELETE, 0);
}
#ifdef __APPLE__
void TqWaitSetPort(TqWaitSet *set, mach_port_t port, bool in) { change(set, port, EVFILT_MACHPORT, in ? EV_ADD : EV_DELETE, 0); }
#endif

void TqWaitSetRing(TqWaitSet *set) { change(set, 0, EVFILT_USER, 0, NOTE_TRIGGER); }

static bool next(TqWaitSet *set, uint64_t left, TqEvent *result) {
    struct kevent event;
    /* A longer time than this is an error to the system. */
    struct timespec time = span(left > 86400000000000 ? 86400000000000 : left);
    int count = kevent(set->queue, NULL, 0, &event, 1, left == TQ_FOREVER ? NULL : &time);
    if (count < 0)
        return false;
    if (count == 0) {
        result->kind = TqEventTime;
    } else if (event.filter == EVFILT_USER) {
        result->kind = TqEventBell;
#ifdef __APPLE__
    } else if (event.filter == EVFILT_MACHPORT) {
        result->kind = TqEventPort;
        result->port = (uint32_t)event.ident;
#endif
    } else {
        result->kind = TqEventDescriptor;
        result->descriptor = (int)event.ident;
        result->ready = event.filter == EVFILT_READ ? TqWaitRead : TqWaitWrite;
    }
    return true;
}

#endif

TqEvent TqWaitSetWait(TqWaitSet *set, uint64_t nanoseconds) {
    TqEvent event = {.kind = TqEventTime, .descriptor = -1};
    uint64_t now = TqNow(), end = nanoseconds > TQ_FOREVER - now ? TQ_FOREVER : now + nanoseconds;
    for (;;) {
        uint64_t left = end == TQ_FOREVER ? TQ_FOREVER : end > now ? end - now : 0;
        bool answered = next(set, left, &event);
        if (answered && event.kind != TqEventTime)
            return event;
        now = TqNow();
        if (now >= end)
            return event;
        if (!answered && errno != EINTR)
            return event;
    }
}
