/* SPDX-License-Identifier: BSD-2-Clause */
/* What a run loop waits in (docs/lld/wait-set.md). */
#ifndef TQ_WAIT_SET_H
#define TQ_WAIT_SET_H

#include <stdbool.h>
#include <stdint.h>
#ifdef __APPLE__
#include <mach/mach.h>
#endif

typedef struct {
    int queue; /* a kqueue or an epoll */
    int bell;  /* an eventfd, on Linux */
} TqWaitSet;

enum { TqWaitRead = 1, TqWaitWrite = 2 };

typedef enum { TqEventTime, TqEventBell, TqEventDescriptor, TqEventPort } TqEventKind;
typedef struct {
    TqEventKind kind;
    int descriptor;
    unsigned ready;
    uint32_t port;
} TqEvent;

#define TQ_FOREVER UINT64_MAX

bool TqWaitSetOpen(TqWaitSet *set);
void TqWaitSetClose(TqWaitSet *set);
void TqWaitSetDescriptor(TqWaitSet *set, int descriptor, unsigned old, unsigned new);
#ifdef __APPLE__
void TqWaitSetPort(TqWaitSet *set, mach_port_t port, bool in);
#endif
void TqWaitSetRing(TqWaitSet *set);
TqEvent TqWaitSetWait(TqWaitSet *set, uint64_t nanoseconds);

/* Nanoseconds of the monotonic clock. */
uint64_t TqNow(void);

/* libdispatch's main queue (docs/lld/wait-set.md §3). */
void TqMainQueueWatch(TqWaitSet *set, bool in);
bool TqMainQueueIs(const TqEvent *event);
/* Whether it was ready. If so it has been served. */
bool TqMainQueueServe(void (*serve)(void (*function)(void *), void *argument));

#endif
