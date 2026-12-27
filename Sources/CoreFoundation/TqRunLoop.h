/* SPDX-License-Identifier: BSD-2-Clause */
/* What the files of the run loop share (docs/lld/run-loop.md). */
#ifndef TQ_RUN_LOOP_H
#define TQ_RUN_LOOP_H

#include <CoreFoundation/CFFileDescriptor.h>
#include <CoreFoundation/CFRunLoop.h>
#include <pthread.h>

#include "TqInternal.h"
#include "TqWaitSet.h"

/* Pointers in an order. */
typedef struct {
    void **items;
    size_t count, room;
} TqList;
void TqListInsert(TqList *list, size_t index, void *item);
bool TqListRemove(TqList *list, const void *item);
bool TqListHas(const TqList *list, const void *item);

/* All loops, modes and items (docs/lld/run-loop.md §2). */
void TqLoopsLock(void);
void TqLoopsUnlock(void);

typedef struct {
    CFStringRef name;
    bool common;
    TqList sources, observers, timers; /* each is retained */
    TqWaitSet set;
    bool has_set, watches_main;
} TqMode;

typedef struct TqRun {
    struct TqRun *previous;
    struct __CFRunLoop *loop;
    TqMode *mode;
    bool stopped;
} TqRun;

struct __CFRunLoop {
    TqInstance base;
    TqList modes;
    TqList common; /* what was added to the common modes; retained */
    struct TqLaterBlock *blocks;
    TqRun *run;
    TqMode *waiting; /* while it waits */
    bool sleeps;     /* and has time to */
    bool rung;       /* to be woken when it waits next */
    bool ended;      /* with its thread */
    TqList performs; /* TqPerform, by order (§6) */
    CFRunLoopSourceRef performer;
};

/* How a source, an observer and a timer begin. The type says which it is. */
typedef struct {
    TqInstance base;
    CFIndex order;
    bool valid;
    bool called; /* it is being called */
    TqList loops; /* not retained */
} TqItem;

typedef struct {
    CFIndex version;
    void *info;
    const void *(*retain)(const void *info);
    void (*release)(const void *info);
    CFStringRef (*copyDescription)(const void *info);
} TqContext;
void TqContextTake(TqContext *mine, const void *given);
void TqContextEnd(TqContext *context);

struct __CFRunLoopTimer {
    TqItem item;
    TqContext context;
    CFRunLoopTimerCallBack callout;
    CFAbsoluteTime date; /* what it answers */
    uint64_t due;        /* of TqNow() */
    unsigned long moved; /* how often its date was set */
    CFTimeInterval interval, tolerance;
};
CFRunLoopTimerRef TqTimerCreate(CFAllocatorRef allocator, CFAbsoluteTime date, CFTimeInterval interval, CFIndex order,
                                CFRunLoopTimerCallBack callout, const CFRunLoopTimerContext *context);
/* A date as a time of TqNow(). */
uint64_t TqDueAt(CFAbsoluteTime date);
/* Calls it now, whatever its date. */
void TqTimerCall(CFRunLoopTimerRef timer);

/* A source for a descriptor, which is called with what the descriptor is ready for. It is waited for only by
   what interest says. */
CFRunLoopSourceRef TqSourceCreateForDescriptor(CFAllocatorRef allocator, CFIndex order, int descriptor, const CFRunLoopSourceContext *context,
                                               void (*ready)(void *info, unsigned ready));
void TqSourceSetInterest(CFRunLoopSourceRef source, unsigned interest);
/* Signals it, and wakes every loop that has it. */
void TqSourceRing(CFRunLoopSourceRef source);

/* ---- For NSThread, in the Foundation library */

/* The loop of a thread that has not started; the thread takes it as its own. */
TQ_SHARED CFRunLoopRef TqRunLoopCreate(void);
TQ_SHARED void TqRunLoopSetCurrent(CFRunLoopRef loop);
TQ_SHARED bool TqIsMainThread(void);

/* Performs on the loop's thread, in modes, which is an array of names (docs/lld/run-loop.md §6). */
TQ_SHARED void TqRunLoopPerform(CFRunLoopRef loop, id target, SEL selector, id argument, unsigned long order, CFArrayRef modes, bool wait);
void TqRunLoopEndPerforms(CFRunLoopRef loop);

#endif
