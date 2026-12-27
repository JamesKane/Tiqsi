/* SPDX-License-Identifier: BSD-2-Clause */
/* Work on a queue when a descriptor is ready or a process has ended (docs/lld/wait-set.md §5). */
#ifndef TQ_MONITOR_H
#define TQ_MONITOR_H

#include <dispatch/dispatch.h>

#include "TqInternal.h"

typedef enum { TqMonitorRead, TqMonitorWrite, TqMonitorExit } TqMonitorKind;
typedef struct TqMonitor TqMonitor;

/* It is suspended at first. ready is called on the queue as long as the thing is so, never twice at a time. over is called there once,
   after TqMonitorCancel() and the last ready: only then may the descriptor be closed. NULL if the system has no way to watch the process. */
TQ_SHARED TqMonitor *TqMonitorCreate(TqMonitorKind kind, int number, dispatch_queue_t queue, void *context, void (*ready)(void *context),
                                     void (*over)(void *context));
TQ_SHARED void TqMonitorResume(TqMonitor *monitor);
TQ_SHARED void TqMonitorSuspend(TqMonitor *monitor);
/* The last call for it, suspended or not. */
TQ_SHARED void TqMonitorCancel(TqMonitor *monitor);

#endif
