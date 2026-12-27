/* SPDX-License-Identifier: BSD-2-Clause */
/* What operations and their queues know of each other (docs/lld/operations.md). */
#ifndef TQ_OPERATION_H
#define TQ_OPERATION_H

#import <Foundation/Foundation.h>
#include <stdbool.h>

#include "TqInternal.h"

@interface NSOperation (Tq)
/* False if it is finished, executes, or is in a queue already. The queue is held until tq_leave. */
- (BOOL)tq_enter:(NSOperationQueue *)queue;
- (BOOL)tq_enterable;
- (void)tq_leave;
/* Its place in the queue, which reads and writes it under its own lock. */
@property void *tq_entry;
@end

@interface NSOperationQueue (Tq)
/* The operation says that it may be ready, or that it is finished. */
- (void)tq_noticed:(NSOperation *)operation finished:(BOOL)finished;
- (void)tq_priorityOf:(NSOperation *)operation;
@end

/* Makes the queue current in this thread, and answers the one that was. */
NSOperationQueue *TqSetCurrentQueue(NSOperationQueue *queue);
dispatch_queue_t TqGlobalQueue(NSQualityOfService service);

#endif
