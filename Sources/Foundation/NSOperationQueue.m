/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/operations.md §3 */
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>

#include "TqOperation.h"
#include "TqRuntime.h"

typedef struct Entry {
    struct Entry *next, *previous;
    NSOperation *operation; /* retained */
    unsigned long number;   /* rises */
    unsigned long notices;  /* how often it has said something */
    NSInteger priority;     /* as the operation last said */
    bool ready, given, barrier;
} Entry;

typedef struct {
    pthread_mutex_t lock;
    pthread_cond_t left;
    Entry *first, *last;
    Entry *waiting; /* none before it waits to be given */
    size_t count, running;
    unsigned long numbers;
    NSInteger most;
    NSQualityOfService service;
    bool suspended, is_main;
    NSString *name;
    dispatch_queue_t made, given; /* ours, or the program's */
    NSProgress *progress;
} State;
#define OWN ((State *)_tq_state)

static pthread_key_t current;
static pthread_once_t once = PTHREAD_ONCE_INIT;
static NSOperationQueue *main_queue;
static void begin(void) {
    pthread_key_create(&current, NULL);
    main_queue = [[NSOperationQueue alloc] init];
    State *own = main_queue->_tq_state;
    own->is_main = true;
    own->most = 1;
    own->name = @"NSOperationQueue Main Queue";
}

NSOperationQueue *TqSetCurrentQueue(NSOperationQueue *queue) {
    pthread_once(&once, begin);
    NSOperationQueue *was = pthread_getspecific(current);
    pthread_setspecific(current, queue);
    return was;
}
dispatch_queue_t TqGlobalQueue(NSQualityOfService service) {
    return dispatch_get_global_queue(service == NSQualityOfServiceUserInteractive || service == NSQualityOfServiceUserInitiated ? DISPATCH_QUEUE_PRIORITY_HIGH
                                     : service == NSQualityOfServiceUtility                                                     ? DISPATCH_QUEUE_PRIORITY_LOW
                                     : service == NSQualityOfServiceBackground ? DISPATCH_QUEUE_PRIORITY_BACKGROUND
                                                                              : DISPATCH_QUEUE_PRIORITY_DEFAULT,
                                     0);
}

@implementation NSOperationQueue

+ (NSOperationQueue *)mainQueue {
    pthread_once(&once, begin);
    return main_queue;
}
+ (NSOperationQueue *)currentQueue {
    pthread_once(&once, begin);
    NSOperationQueue *queue = pthread_getspecific(current);
    return queue ? [[queue retain] autorelease] : [NSThread isMainThread] ? main_queue : nil;
}
+ (BOOL)automaticallyNotifiesObserversForKey:(NSString *)key {
    if ([key isEqualToString:@"operations"] || [key isEqualToString:@"operationCount"])
        return NO;
    return [super automaticallyNotifiesObserversForKey:key];
}

- (instancetype)init {
    if ((self = [super init])) {
        State *own = calloc(1, sizeof *own);
        pthread_mutex_init(&own->lock, NULL);
        pthread_cond_init(&own->left, NULL);
        own->most = NSOperationQueueDefaultMaxConcurrentOperationCount;
        own->service = NSQualityOfServiceDefault;
        _tq_state = own;
    }
    return self;
}
- (void)dealloc { /* it is empty: each entry holds it */
    if (OWN) {
        if (OWN->made)
            dispatch_release(OWN->made);
        if (OWN->given)
            dispatch_release(OWN->given);
        [OWN->name release];
        [OWN->progress release];
        pthread_cond_destroy(&OWN->left);
        pthread_mutex_destroy(&OWN->lock);
        free(OWN);
    }
    [super dealloc];
}

/* ---- Giving operations to libdispatch */

/* Under the lock. */
static dispatch_queue_t threads(NSOperationQueue *self, State *own) {
    if (own->is_main)
        return dispatch_get_main_queue();
    if (own->given)
        return own->given;
    if (!own->made) {
        char label[64];
        snprintf(label, sizeof label, "NSOperationQueue %p", (void *)self);
        own->made = dispatch_queue_create(label, DISPATCH_QUEUE_CONCURRENT);
        dispatch_set_target_queue(own->made, TqGlobalQueue(own->service));
    }
    return own->made;
}

static void run(NSOperationQueue *self, Entry *entry);

/* Gives all that may go. */
static void pump(NSOperationQueue *self) {
    State *own = self->_tq_state;
    pthread_mutex_lock(&own->lock);
    while ((!own->suspended || own->is_main) && (own->most < 0 || own->running < (size_t)own->most)) {
        while (own->waiting && own->waiting->given && !own->waiting->barrier)
            own->waiting = own->waiting->next;
        Entry *best = NULL;
        for (Entry *each = own->waiting; each; each = each->next) {
            if (each->barrier && each != own->first)
                break;
            if (each->ready && !each->given) {
                if (!best || each->priority > best->priority)
                    best = each;
                if (own->most < 0 || best->priority == NSOperationQueuePriorityVeryHigh)
                    break; /* without a maximum all go, one after the other */
            }
            if (each->barrier)
                break;
        }
        if (!best)
            break;
        best->given = true;
        own->running++;
        dispatch_async(threads(self, own), ^{ run(self, best); });
    }
    pthread_mutex_unlock(&own->lock);
}

static void run(NSOperationQueue *self, Entry *entry) {
    State *own = self->_tq_state;
    @autoreleasepool {
        NSOperation *operation = entry->operation; /* the entry goes when the operation is finished */
        [[operation retain] autorelease];
        [[self retain] autorelease];
        for (;;) {
            pthread_mutex_lock(&own->lock);
            unsigned long notices = entry->notices;
            pthread_mutex_unlock(&own->lock);
            if ([operation isReady])
                break;
            pthread_mutex_lock(&own->lock);
            bool back = entry->notices == notices;
            if (back)
                entry->ready = entry->given = false, own->running--, own->waiting = own->first;
            pthread_mutex_unlock(&own->lock);
            if (back) {
                pump(self);
                return;
            }
        }
        NSOperationQueue *was = TqSetCurrentQueue(self);
        [operation start];
        TqSetCurrentQueue(was);
    }
}

- (void)tq_noticed:(NSOperation *)operation finished:(BOOL)finished {
    [[self retain] autorelease];
    if (!finished) {
        BOOL ready = [operation isReady];
        pthread_mutex_lock(&OWN->lock);
        Entry *entry = [operation tq_entry];
        if (entry) {
            entry->notices++;
            if (ready)
                entry->ready = true;
        }
        pthread_mutex_unlock(&OWN->lock);
        if (ready)
            pump(self);
        return;
    }
    [self willChangeValueForKey:@"operations"];
    [self willChangeValueForKey:@"operationCount"];
    pthread_mutex_lock(&OWN->lock);
    Entry *found = [operation tq_entry];
    if (found) {
        [operation setTq_entry:NULL];
        *(found->previous ? &found->previous->next : &OWN->first) = found->next;
        *(found->next ? &found->next->previous : &OWN->last) = found->previous;
        if (OWN->waiting == found)
            OWN->waiting = found->next;
        OWN->count--;
        if (found->given)
            OWN->running--;
    }
    NSProgress *progress = [OWN->progress retain];
    pthread_mutex_unlock(&OWN->lock);
    [self didChangeValueForKey:@"operationCount"];
    [self didChangeValueForKey:@"operations"];
    if (found) {
        if ([progress totalUnitCount] > 0)
            [progress setCompletedUnitCount:[progress completedUnitCount] + 1];
        [operation tq_leave];
        [found->operation autorelease];
        free(found);
    }
    [progress release];
    pthread_mutex_lock(&OWN->lock);
    pthread_cond_broadcast(&OWN->left);
    pthread_mutex_unlock(&OWN->lock);
    pump(self);
}

- (void)tq_priorityOf:(NSOperation *)operation {
    NSInteger priority = [operation queuePriority];
    pthread_mutex_lock(&OWN->lock);
    Entry *entry = [operation tq_entry];
    if (entry)
        entry->priority = priority;
    pthread_mutex_unlock(&OWN->lock);
}

/* ---- Adding */

- (void)tq_add:(NSArray *)operations barrier:(BOOL)barrier {
    [self willChangeValueForKey:@"operations"];
    [self willChangeValueForKey:@"operationCount"];
    for (NSOperation *operation in operations) {
        Entry *made = calloc(1, sizeof *made);
        made->operation = [operation retain];
        made->priority = [operation queuePriority];
        made->barrier = barrier;
        pthread_mutex_lock(&OWN->lock);
        made->number = ++OWN->numbers;
        made->previous = OWN->last;
        *(OWN->last ? &OWN->last->next : &OWN->first) = made;
        OWN->last = made;
        if (!OWN->waiting)
            OWN->waiting = made;
        OWN->count++;
        [operation setTq_entry:made];
        pthread_mutex_unlock(&OWN->lock);
    }
    [self didChangeValueForKey:@"operationCount"];
    [self didChangeValueForKey:@"operations"];
    for (NSOperation *operation in operations)
        [self tq_noticed:operation finished:NO];
}
- (void)addOperation:(NSOperation *)operation {
    if (!operation)
        return;
    if ([operation isFinished])
        TqRaise(TqInvalidArgument, "*** -[%s addOperation:]: operation is finished and cannot be enqueued", class_getName([self class]));
    if ([operation isExecuting])
        TqRaise(TqInvalidArgument, "*** -[%s addOperation:]: operation is executing and cannot be enqueued", class_getName([self class]));
    if (![operation tq_enter:self])
        TqRaise(TqInvalidArgument, "*** -[%s addOperation:]: operation is already enqueued on a queue", class_getName([self class]));
    [self tq_add:@[operation] barrier:NO];
}
- (void)addOperations:(NSArray *)operations waitUntilFinished:(BOOL)wait {
    NSUInteger bad = 0, count = [operations count];
    if (!count)
        return;
    NSMutableArray *entered = [NSMutableArray array];
    for (NSOperation *each in operations)
        if (![each tq_enterable] || ![each tq_enter:self])
            bad++;
        else
            [entered addObject:each];
    if (bad) {
        [entered makeObjectsPerformSelector:@selector(tq_leave)];
        TqRaise(TqInvalidArgument,
                "*** -[%s addOperations:waitUntilFinished:]: %lu (of %lu) operation%s finished, executing, or already in a queue, and cannot be enqueued",
                class_getName([self class]), (unsigned long)bad, (unsigned long)count, bad == 1 ? " is" : "s are");
    }
    operations = [[operations copy] autorelease];
    [self tq_add:operations barrier:NO];
    if (wait)
        for (NSOperation *each in operations)
            [each waitUntilFinished];
}
- (void)addOperationWithBlock:(void (^)(void))block { [self addOperation:[NSBlockOperation blockOperationWithBlock:block]]; }
- (void)addBarrierBlock:(void (^)(void))block {
    NSBlockOperation *made = [NSBlockOperation blockOperationWithBlock:block];
    [made tq_enter:self];
    [self tq_add:@[made] barrier:YES];
}

/* ---- What it is */

- (NSArray *)operations {
    NSMutableArray *all = [NSMutableArray array];
    pthread_mutex_lock(&OWN->lock);
    for (Entry *each = OWN->first; each; each = each->next)
        [all addObject:each->operation];
    pthread_mutex_unlock(&OWN->lock);
    return all;
}
- (NSUInteger)operationCount {
    pthread_mutex_lock(&OWN->lock);
    NSUInteger count = OWN->count;
    pthread_mutex_unlock(&OWN->lock);
    return count;
}
- (void)cancelAllOperations { [[self operations] makeObjectsPerformSelector:@selector(cancel)]; }
- (void)waitUntilAllOperationsAreFinished {
    pthread_mutex_lock(&OWN->lock);
    unsigned long last = OWN->numbers;
    while (OWN->first && OWN->first->number <= last)
        pthread_cond_wait(&OWN->left, &OWN->lock);
    pthread_mutex_unlock(&OWN->lock);
}

- (NSInteger)maxConcurrentOperationCount { return OWN->most; }
- (void)setMaxConcurrentOperationCount:(NSInteger)count {
    if (count < 0 && count != NSOperationQueueDefaultMaxConcurrentOperationCount)
        TqRaise(TqInvalidArgument, "*** -[%s setMaxConcurrentOperationCount:]: count (%ld) cannot be negative", class_getName([self class]), (long)count);
    if (OWN->is_main)
        return;
    pthread_mutex_lock(&OWN->lock);
    OWN->most = count;
    pthread_mutex_unlock(&OWN->lock);
    pump(self);
}
- (BOOL)isSuspended { return OWN->suspended; }
- (void)setSuspended:(BOOL)suspended {
    if (OWN->is_main)
        return;
    pthread_mutex_lock(&OWN->lock);
    OWN->suspended = suspended;
    pthread_mutex_unlock(&OWN->lock);
    if (!suspended)
        pump(self);
}
- (NSString *)name {
    pthread_mutex_lock(&OWN->lock);
    NSString *name = [OWN->name retain];
    pthread_mutex_unlock(&OWN->lock);
    return name ? [name autorelease] : [NSString stringWithFormat:@"NSOperationQueue %p", (void *)self];
}
- (void)setName:(NSString *)name {
    if (OWN->is_main)
        return;
    name = [name copy];
    pthread_mutex_lock(&OWN->lock);
    NSString *old = OWN->name;
    OWN->name = name;
    pthread_mutex_unlock(&OWN->lock);
    [old release];
}
- (NSQualityOfService)qualityOfService { return OWN->service; }
- (void)setQualityOfService:(NSQualityOfService)service {
    if (OWN->is_main)
        return;
    pthread_mutex_lock(&OWN->lock);
    OWN->service = service;
    if (OWN->made)
        dispatch_set_target_queue(OWN->made, TqGlobalQueue(service));
    pthread_mutex_unlock(&OWN->lock);
}
- (dispatch_queue_t)underlyingQueue { return OWN->is_main ? dispatch_get_main_queue() : OWN->given; }
- (void)setUnderlyingQueue:(dispatch_queue_t)queue {
    if (OWN->is_main)
        return;
    if (queue)
        dispatch_retain(queue);
    pthread_mutex_lock(&OWN->lock);
    bool empty = !OWN->count;
    dispatch_queue_t old = empty ? OWN->given : queue;
    if (empty)
        OWN->given = queue;
    pthread_mutex_unlock(&OWN->lock);
    if (old)
        dispatch_release(old);
    if (!empty)
        TqRaise(TqInvalidArgument, "*** -[%s setUnderlyingQueue:]: operation queue must be empty in order to change underlying dispatch queue",
                class_getName([self class]));
}
- (NSProgress *)progress {
    NSProgress *made = [NSProgress discreteProgressWithTotalUnitCount:0];
    pthread_mutex_lock(&OWN->lock);
    if (!OWN->progress)
        OWN->progress = [made retain];
    made = [[OWN->progress retain] autorelease];
    pthread_mutex_unlock(&OWN->lock);
    return made;
}
- (NSString *)description { return [NSString stringWithFormat:@"%@{name = '%@'}", [super description], [self name]]; }

@end
