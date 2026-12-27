/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/operations.md §1, §2 */
#include <pthread.h>
#include <stdlib.h>

#include "TqOperation.h"
#include "TqRuntime.h"

NSExceptionName const NSInvocationOperationVoidResultException = @"NSInvocationOperationVoidResultException";
NSExceptionName const NSInvocationOperationCancelledException = @"NSInvocationOperationCancelledException";

/* One dependency: in the list of the one that waits, and in that of the one it waits for. */
typedef struct Edge {
    struct Edge *next, *next_waiter;
    NSOperation *on; /* retained */
    id waiter;       /* weak */
    bool over;       /* it has counted down */
} Edge;

/* All edges, of all operations. Nothing is called out under it. */
static pthread_mutex_t edges = PTHREAD_MUTEX_INITIALIZER;

typedef struct {
    pthread_mutex_t lock;
    pthread_cond_t done;
    bool cancelled, executing, finished; /* as this class keeps them */
    bool ended;                          /* the end has been seen, wherever it is kept */
    NSInteger priority;
    NSQualityOfService service;
    double thread_priority;
    NSString *name;
    id completion;
    NSOperationQueue *queue;
    void *entry; /* the queue's */
    Edge *needs, *waiters; /* under edges */
    size_t unfinished;     /* under edges */
} State;
#define OWN ((State *)_tq_state)

static bool is_key(NSString *key, NSString *name) { return [key isEqualToString:name]; }

@implementation NSOperation

+ (instancetype)allocWithZone:(NSZone *)zone {
    NSOperation *made = [super allocWithZone:zone];
    State *own = calloc(1, sizeof *own); /* here, since a subclass may ask before its init has called ours */
    pthread_mutex_init(&own->lock, NULL);
    pthread_cond_init(&own->done, NULL);
    own->service = NSQualityOfServiceDefault;
    own->thread_priority = 0.5;
    if (made)
        made->_tq_state = own;
    return made;
}

- (void)dealloc {
    if (OWN) {
        pthread_mutex_lock(&edges);
        Edge *needs = OWN->needs, *waiters = OWN->waiters;
        for (Edge *each = needs; each; each = each->next) {
            State *other = each->on->_tq_state;
            for (Edge **place = &other->waiters; *place; place = &(*place)->next_waiter)
                if (*place == each) {
                    *place = each->next_waiter;
                    break;
                }
        }
        pthread_mutex_unlock(&edges);
        (void)waiters; /* there are none: each would hold this operation */
        while (needs) {
            Edge *next = needs->next;
            objc_destroyWeak(&needs->waiter);
            [needs->on release];
            free(needs);
            needs = next;
        }
        [OWN->name release];
        [OWN->completion release];
        [OWN->queue release];
        pthread_cond_destroy(&OWN->done);
        pthread_mutex_destroy(&OWN->lock);
        free(OWN);
    }
    [super dealloc];
}

/* ---- §1 */

+ (NSSet *)keyPathsForValuesAffectingValueForKey:(NSString *)key {
    static NSString *const pairs[][2] = {{@"isFinished", @"finished"}, {@"isExecuting", @"executing"}, {@"isReady", @"ready"}, {@"isCancelled", @"cancelled"}};
    for (int i = 0; i < 4; i++)
        for (int j = 0; j < 2; j++)
            if (is_key(key, pairs[i][j]))
                return [NSSet setWithObject:pairs[i][!j]];
    return [super keyPathsForValuesAffectingValueForKey:key];
}
+ (BOOL)automaticallyNotifiesObserversForKey:(NSString *)key {
    for (NSString *mine in @[@"completionBlock", @"queuePriority", @"name", @"qualityOfService", @"threadPriority"])
        if (is_key(key, mine))
            return YES;
    return [super automaticallyNotifiesObserversForKey:key];
}

static NSOperationQueue *queue_of(NSOperation *self) {
    State *own = self->_tq_state;
    pthread_mutex_lock(&own->lock);
    NSOperationQueue *queue = [own->queue retain];
    pthread_mutex_unlock(&own->lock);
    return [queue autorelease];
}
static void may_be_ready(NSOperation *self) { [queue_of(self) tq_noticed:self finished:NO]; }

/* Those that waited for this one count down, and say so if they were waiting for nothing else. */
static void count_down(NSOperation *self) {
    State *own = self->_tq_state;
    for (;;) {
        NSOperation *waiter = nil;
        bool ready = false;
        pthread_mutex_lock(&edges);
        for (Edge *each = own->waiters; each && !waiter; each = each->next_waiter) {
            if (each->over)
                continue;
            each->over = true;
            if ((waiter = objc_loadWeakRetained(&each->waiter)))
                ready = ((State *)waiter->_tq_state)->unfinished == 1;
            if (waiter && !ready)
                ((State *)waiter->_tq_state)->unfinished--;
        }
        pthread_mutex_unlock(&edges);
        if (!waiter)
            return;
        if (ready) {
            [waiter willChangeValueForKey:@"isReady"];
            pthread_mutex_lock(&edges);
            ((State *)waiter->_tq_state)->unfinished--;
            pthread_mutex_unlock(&edges);
            [waiter didChangeValueForKey:@"isReady"];
        }
        [waiter release];
    }
}

static void see_end(NSOperation *self) {
    State *own = self->_tq_state;
    pthread_mutex_lock(&own->lock);
    bool ended = own->ended;
    own->ended = true;
    void (^completion)(void) = ended ? nil : own->completion;
    if (!ended)
        own->completion = nil;
    pthread_mutex_unlock(&own->lock);
    if (ended)
        return;
    [[self retain] autorelease];
    count_down(self);
    [queue_of(self) tq_noticed:self finished:YES];
    pthread_mutex_lock(&own->lock);
    pthread_cond_broadcast(&own->done);
    pthread_mutex_unlock(&own->lock);
    if (completion) {
        dispatch_async(TqGlobalQueue(own->service), completion);
        [completion release];
    }
}

- (void)didChangeValueForKey:(NSString *)key {
    [super didChangeValueForKey:key];
    if (is_key(key, @"isFinished") || is_key(key, @"finished")) {
        if ([self isFinished])
            see_end(self);
    } else if (is_key(key, @"isReady") || is_key(key, @"ready"))
        may_be_ready(self);
}

/* ---- §2 */

- (void)start {
    @autoreleasepool {
        bool ready = [self isReady], cancelled = [self isCancelled], executes = [self isExecuting];
        pthread_mutex_lock(&OWN->lock);
        if (OWN->finished) {
            pthread_mutex_unlock(&OWN->lock);
            return;
        }
        pthread_mutex_unlock(&OWN->lock);
        if (executes)
            TqRaise(TqInvalidArgument, "*** -[%s start]: receiver is already executing", class_getName([self class]));
        if (!ready)
            TqRaise(TqInvalidArgument, "*** -[%s start]: receiver is not yet ready to execute", class_getName([self class]));
        if (!cancelled) {
            [self willChangeValueForKey:@"isExecuting"];
            pthread_mutex_lock(&OWN->lock);
            bool twice = OWN->executing;
            OWN->executing = true;
            pthread_mutex_unlock(&OWN->lock);
            [self didChangeValueForKey:@"isExecuting"];
            if (twice)
                TqRaise(TqInvalidArgument, "*** -[%s start]: receiver is already executing", class_getName([self class]));
            [self main];
            [self willChangeValueForKey:@"isExecuting"];
        }
        [self willChangeValueForKey:@"isFinished"];
        pthread_mutex_lock(&OWN->lock);
        OWN->executing = false;
        OWN->finished = true;
        pthread_mutex_unlock(&OWN->lock);
        if (!cancelled)
            [self didChangeValueForKey:@"isExecuting"];
        [self didChangeValueForKey:@"isFinished"];
    }
}
- (void)main {}

#define READ(FIELD)                                                                                 \
    pthread_mutex_lock(&OWN->lock);                                                                 \
    __typeof__(OWN->FIELD) value = OWN->FIELD;                                                      \
    pthread_mutex_unlock(&OWN->lock);                                                               \
    return value
- (BOOL)isCancelled { READ(cancelled); }
- (BOOL)isExecuting { READ(executing); }
- (BOOL)isFinished { READ(finished); }
- (BOOL)isAsynchronous { return NO; }
- (BOOL)isConcurrent { return [self isAsynchronous]; }
- (BOOL)isReady {
    if ([self isCancelled])
        return YES;
    pthread_mutex_lock(&edges);
    bool ready = !OWN->unfinished;
    pthread_mutex_unlock(&edges);
    return ready;
}

- (void)cancel {
    if ([self isFinished])
        return;
    [self willChangeValueForKey:@"isReady"];
    [self willChangeValueForKey:@"isCancelled"];
    pthread_mutex_lock(&OWN->lock);
    OWN->cancelled = true;
    pthread_mutex_unlock(&OWN->lock);
    [self didChangeValueForKey:@"isCancelled"];
    [self didChangeValueForKey:@"isReady"];
}

- (void)addDependency:(NSOperation *)operation {
    if (!operation || operation == self)
        TqRaise(TqInvalidArgument, "*** -[%s addDependency:]: an operation cannot depend on %s", class_getName([self class]), operation ? "itself" : "nil");
    Edge *made = calloc(1, sizeof *made);
    objc_initWeak(&made->waiter, self);
    made->on = [operation retain];
    [self willChangeValueForKey:@"dependencies"];
    [self willChangeValueForKey:@"isReady"];
    State *other = operation->_tq_state;
    pthread_mutex_lock(&edges);
    Edge **place = &OWN->needs;
    while (*place && (*place)->on != operation)
        place = &(*place)->next;
    bool new = !*place;
    if (new) {
        *place = made;
        made->next_waiter = other->waiters, other->waiters = made;
        OWN->unfinished++;
    }
    pthread_mutex_unlock(&edges);
    if (!new) {
        objc_destroyWeak(&made->waiter);
        [made->on release];
        free(made);
    } else if ([operation isFinished]) {
        pthread_mutex_lock(&edges);
        if (!made->over)
            made->over = true, OWN->unfinished--;
        pthread_mutex_unlock(&edges);
    }
    [self didChangeValueForKey:@"isReady"];
    [self didChangeValueForKey:@"dependencies"];
}
- (void)removeDependency:(NSOperation *)operation {
    [self willChangeValueForKey:@"dependencies"];
    [self willChangeValueForKey:@"isReady"];
    Edge *found = NULL;
    pthread_mutex_lock(&edges);
    for (Edge **place = &OWN->needs; *place; place = &(*place)->next)
        if ((*place)->on == operation) {
            found = *place;
            *place = found->next;
            break;
        }
    if (found) {
        State *other = operation->_tq_state;
        for (Edge **place = &other->waiters; *place; place = &(*place)->next_waiter)
            if (*place == found) {
                *place = found->next_waiter;
                break;
            }
        if (!found->over)
            OWN->unfinished--;
    }
    pthread_mutex_unlock(&edges);
    if (found) {
        objc_destroyWeak(&found->waiter);
        [found->on autorelease];
        free(found);
    }
    [self didChangeValueForKey:@"isReady"];
    [self didChangeValueForKey:@"dependencies"];
}
- (NSArray *)dependencies {
    NSMutableArray *all = [NSMutableArray array];
    pthread_mutex_lock(&edges);
    for (Edge *each = OWN->needs; each; each = each->next)
        [all addObject:each->on];
    pthread_mutex_unlock(&edges);
    return all;
}

- (NSOperationQueuePriority)queuePriority { READ(priority); }
- (void)setQueuePriority:(NSOperationQueuePriority)priority {
    pthread_mutex_lock(&OWN->lock);
    OWN->priority = priority >= 8 ? 8 : priority >= 4 ? 4 : priority > -4 ? 0 : priority > -8 ? -4 : -8;
    pthread_mutex_unlock(&OWN->lock);
    [queue_of(self) tq_priorityOf:self];
}
- (NSQualityOfService)qualityOfService { READ(service); }
- (void)setQualityOfService:(NSQualityOfService)service {
    pthread_mutex_lock(&OWN->lock);
    OWN->service = service;
    pthread_mutex_unlock(&OWN->lock);
}
- (double)threadPriority { READ(thread_priority); }
- (void)setThreadPriority:(double)priority {
    pthread_mutex_lock(&OWN->lock);
    OWN->thread_priority = priority;
    pthread_mutex_unlock(&OWN->lock);
}

static id read_object(State *own, id *place) {
    pthread_mutex_lock(&own->lock);
    id value = [*place retain];
    pthread_mutex_unlock(&own->lock);
    return [value autorelease];
}
static void write_copy(State *own, id *place, id value) {
    value = [value copy];
    pthread_mutex_lock(&own->lock);
    id old = *place;
    *place = value;
    pthread_mutex_unlock(&own->lock);
    [old release];
}
- (NSString *)name { return read_object(OWN, &OWN->name); }
- (void)setName:(NSString *)name { write_copy(OWN, &OWN->name, name); }
- (void (^)(void))completionBlock { return read_object(OWN, &OWN->completion); }
- (void)setCompletionBlock:(void (^)(void))block { write_copy(OWN, &OWN->completion, block); }

- (void)waitUntilFinished {
    if ([self isFinished])
        return;
    pthread_mutex_lock(&OWN->lock);
    while (!OWN->ended)
        pthread_cond_wait(&OWN->done, &OWN->lock);
    pthread_mutex_unlock(&OWN->lock);
}

- (BOOL)tq_enterable {
    if ([self isFinished] || [self isExecuting])
        return NO;
    return queue_of(self) == nil;
}
- (BOOL)tq_enter:(NSOperationQueue *)queue {
    pthread_mutex_lock(&OWN->lock);
    bool may = !OWN->queue;
    if (may)
        OWN->queue = [queue retain];
    pthread_mutex_unlock(&OWN->lock);
    return may;
}
- (void *)tq_entry { return OWN->entry; }
- (void)setTq_entry:(void *)entry { OWN->entry = entry; }
- (void)tq_leave {
    pthread_mutex_lock(&OWN->lock);
    NSOperationQueue *queue = OWN->queue;
    OWN->queue = nil;
    pthread_mutex_unlock(&OWN->lock);
    [queue autorelease];
}
@end

/* ---- The two subclasses */

@implementation NSBlockOperation
+ (instancetype)blockOperationWithBlock:(void (^)(void))block {
    if (!block)
        TqRaise(TqInvalidArgument, "*** -[NSBlockOperation initWithBlock:]: block is nil");
    NSBlockOperation *made = [[[self alloc] init] autorelease];
    [made addExecutionBlock:block];
    return made;
}
- (void)addExecutionBlock:(void (^)(void))block {
    if (!block)
        TqRaise(TqInvalidArgument, "*** -[%s addExecutionBlock:]: block is nil", class_getName([self class]));
    if ([self isExecuting] || [self isFinished])
        TqRaise(TqInvalidArgument, "*** -[%s addExecutionBlock:]: blocks cannot be added after the operation has started executing or finished",
                class_getName([self class]));
    block = [block copy];
    @synchronized(self) {
        if (!_tq_blocks)
            _tq_blocks = [[NSMutableArray alloc] init];
        [(NSMutableArray *)_tq_blocks addObject:block];
    }
    [block release];
}
- (NSArray *)executionBlocks {
    @synchronized(self) {
        return _tq_blocks ? [[_tq_blocks copy] autorelease] : @[];
    }
}
/* The first runs here, and the others meanwhile. */
- (void)main {
    NSArray *blocks = [self executionBlocks];
    NSUInteger count = [blocks count];
    if (count > 1)
        dispatch_apply(count, TqGlobalQueue([self qualityOfService]), ^(size_t i) {
            @autoreleasepool {
                ((void (^)(void))[blocks objectAtIndex:i])();
            }
        });
    else if (count)
        ((void (^)(void))[blocks objectAtIndex:0])();
}
- (void)dealloc {
    [_tq_blocks release];
    [super dealloc];
}
@end

@implementation NSInvocationOperation
- (instancetype)initWithTarget:(id)target selector:(SEL)selector object:(id)argument {
    NSMethodSignature *signature = [target methodSignatureForSelector:selector];
    if (!signature) {
        [self release];
        return nil;
    }
    NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:signature];
    [invocation setTarget:target];
    [invocation setSelector:selector];
    if ([signature numberOfArguments] > 2)
        [invocation setArgument:&argument atIndex:2];
    return [self initWithInvocation:invocation];
}
- (instancetype)initWithInvocation:(NSInvocation *)invocation {
    if (!invocation)
        TqRaise(TqInvalidArgument, "*** -[%s initWithInvocation:]: invocation is nil", class_getName([self class]));
    if ((self = [super init])) {
        _tq_invocation = [invocation retain];
        [invocation retainArguments];
    }
    return self;
}
- (void)dealloc {
    [_tq_invocation release];
    [_tq_result release];
    [_tq_raised release];
    [super dealloc];
}
- (NSInvocation *)invocation { return _tq_invocation; }
- (void)main {
    @try {
        [_tq_invocation invoke];
        const char *type = [[_tq_invocation methodSignature] methodReturnType];
        type += strspn(type, "rnNoORV");
        NSUInteger length = [[_tq_invocation methodSignature] methodReturnLength];
        if (*type == '@') {
            [_tq_invocation getReturnValue:&_tq_result];
            [_tq_result retain];
        } else if (length) {
            void *bytes = calloc(1, length + 16);
            [_tq_invocation getReturnValue:bytes];
            _tq_result = [[NSValue alloc] initWithBytes:bytes objCType:type];
            free(bytes);
        }
    } @catch (NSException *raised) {
        _tq_raised = [raised retain];
    }
}
- (id)result {
    if (![self isFinished])
        return nil;
    if ([self isCancelled])
        [NSException raise:NSInvocationOperationCancelledException format:@"*** -[%s result]: operation was cancelled", class_getName([self class])];
    if (_tq_raised)
        [_tq_raised raise];
    if (![[_tq_invocation methodSignature] methodReturnLength])
        [NSException raise:NSInvocationOperationVoidResultException format:@"*** -[%s result]: operation had void result", class_getName([self class])];
    return [[_tq_result retain] autorelease];
}
@end
