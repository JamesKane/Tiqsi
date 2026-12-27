/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/operations.md. */
#include "../Fixtures/story.h"

#include <dispatch/dispatch.h>
#include <objc/runtime.h>
#include <pthread.h>
#include <unistd.h>

/* An operation that ends when it is told to, and reports its state itself. */
@interface TqtSlow : NSOperation {
    BOOL _runs, _done;
}
- (void)finish;
@end
@implementation TqtSlow
- (BOOL)isAsynchronous { return YES; }
- (BOOL)isExecuting { return _runs; }
- (BOOL)isFinished { return _done; }
- (void)start {
    [self willChangeValueForKey:@"isExecuting"];
    _runs = YES;
    [self didChangeValueForKey:@"isExecuting"];
}
- (void)finish {
    [self willChangeValueForKey:@"isExecuting"];
    [self willChangeValueForKey:@"isFinished"];
    _runs = NO;
    _done = YES;
    [self didChangeValueForKey:@"isExecuting"];
    [self didChangeValueForKey:@"isFinished"];
}
@end
@interface TqtTarget : NSObject
@end
@implementation TqtTarget
- (id)work:(id)argument {
    say(@"work %@", argument);
    return @"result";
}
- (void)nothing { say(@"nothing"); }
- (void)raises { [NSException raise:@"Tqt" format:@"reason"]; }
@end

static NSString *state(NSOperation *operation) {
    return [NSString stringWithFormat:@"ready %d runs %d done %d cancelled %d", [operation isReady], [operation isExecuting], [operation isFinished], [operation isCancelled]];
}
static NSOperationQueue *one_at_a_time(void) {
    NSOperationQueue *queue = [[[NSOperationQueue alloc] init] autorelease];
    [queue setMaxConcurrentOperationCount:1];
    return queue;
}

TEST(started_by_hand, "-[NSOperation start]") {
    NSBlockOperation *operation = [NSBlockOperation blockOperationWithBlock:^{ say(@"runs"); }];
    say(@"%@", state(operation));
    [operation start];
    say(@"%@", state(operation));
    TRY([operation start]);
    operation = [NSBlockOperation blockOperationWithBlock:^{ say(@"never"); }];
    [operation cancel];
    say(@"%@", state(operation));
    [operation start];
    say(@"%@", state(operation));
    NSOperation *plain = [[[NSOperation alloc] init] autorelease];
    say(@"%ld %ld %@ %d %d", (long)[plain queuePriority], (long)[plain qualityOfService], [plain name], [plain isAsynchronous], [plain isConcurrent]);
    [plain setQueuePriority:7];
    say(@"%ld", (long)[plain queuePriority]);
    [plain setQueuePriority:-100];
    say(@"%ld", (long)[plain queuePriority]);
    SAYS("ready 1 runs 0 done 0 cancelled 0\nruns\nready 1 runs 0 done 1 cancelled 0\nready 1 runs 0 done 0 cancelled 1\nready 1 runs 0 done 1 cancelled 1\n0 -1 (null) 0 0\n4\n-8", told());
}

TEST(dependencies_decide_readiness, "-[NSOperation addDependency:]") {
    NSBlockOperation *first = [NSBlockOperation blockOperationWithBlock:^{ say(@"first"); }], *second = [NSBlockOperation blockOperationWithBlock:^{ say(@"second"); }];
    [second addDependency:first];
    say(@"%@ / %lu", state(second), (unsigned long)[[second dependencies] count]);
    TRY([second start]);
    [first start];
    say(@"%@", state(second));
    [second start];
    second = [NSBlockOperation blockOperationWithBlock:^{}];
    first = [NSBlockOperation blockOperationWithBlock:^{}];
    [second addDependency:first];
    [second removeDependency:first];
    say(@"%@ / %lu", state(second), (unsigned long)[[second dependencies] count]);
    [second addDependency:first];
    [first cancel];
    say(@"%@", state(second));
    [second cancel];
    say(@"%@", state(second));
    SAYS("ready 0 runs 0 done 0 cancelled 0 / 1\nNSInvalidArgumentException: *** -[NSBlockOperation start]: receiver is not yet ready to execute\nfirst\nready 1 runs 0 done 0 cancelled 0\nsecond\nready 1 runs 0 done 0 cancelled 0 / 0\nready 0 runs 0 done 0 cancelled 0\nready 1 runs 0 done 0 cancelled 1", told());
}

TEST(queue_order, "NSOperationQueue") {
    NSOperationQueue *queue = one_at_a_time();
    say(@"%d %ld %lu", [queue isSuspended], (long)[queue maxConcurrentOperationCount], (unsigned long)[queue operationCount]);
    [queue setSuspended:YES];
    const long priorities[] = {0, -8, 8, 4, 0};
    for (int i = 0; i < 5; i++) {
        NSBlockOperation *operation = [NSBlockOperation blockOperationWithBlock:^{ say(@"%d", i); }];
        [operation setQueuePriority:priorities[i]];
        [queue addOperation:operation];
    }
    say(@"waiting %lu", (unsigned long)[queue operationCount]);
    [queue setSuspended:NO];
    [queue waitUntilAllOperationsAreFinished];
    say(@"left %lu", (unsigned long)[queue operationCount]);
    SAYS("0 1 0\nwaiting 5\n2\n3\n0\n4\n1\nleft 0", told());
}

TEST(queue_runs_after_dependency_in_another, "-[NSOperationQueue addOperations:waitUntilFinished:]") {
    NSOperationQueue *a = one_at_a_time(), *b = one_at_a_time();
    NSBlockOperation *late = [NSBlockOperation blockOperationWithBlock:^{ say(@"late on %d", [NSOperationQueue currentQueue] == a); }];
    NSBlockOperation *early = [NSBlockOperation blockOperationWithBlock:^{ say(@"early on %d", [NSOperationQueue currentQueue] == b); }];
    [late addDependency:early];
    [a addOperation:late];
    [b addOperations:@[early] waitUntilFinished:YES];
    [late waitUntilFinished];
    TRY([a addOperation:late]);
    say(@"%@", state(late));
    SAYS("early on 1\nlate on 1\nready 1 runs 0 done 1 cancelled 0", [[[told() componentsSeparatedByString:@"NSInvalidArgumentException: "] objectAtIndex:0] stringByAppendingString:state(late)]);
}

TEST(subclass_reports_its_state, "-[NSObject didChangeValueForKey:]") {
    NSOperationQueue *queue = one_at_a_time();
    TqtSlow *slow = [[[TqtSlow alloc] init] autorelease];
    [queue addOperation:slow];
    [queue addOperationWithBlock:^{ say(@"next"); }];
    for (int i = 0; i < 5000 && ![slow isExecuting]; i++)
        usleep(100);
    say(@"%@ / %lu", state(slow), (unsigned long)[queue operationCount]);
    [slow finish];
    [queue waitUntilAllOperationsAreFinished];
    say(@"%@ / %lu", state(slow), (unsigned long)[queue operationCount]);
    SAYS("ready 1 runs 1 done 0 cancelled 0 / 2\nnext\nready 1 runs 0 done 1 cancelled 0 / 0", told());
}

TEST(cancelled_in_a_queue, "-[NSOperationQueue cancelAllOperations]") {
    NSOperationQueue *queue = one_at_a_time();
    [queue setSuspended:YES];
    NSBlockOperation *operation = [NSBlockOperation blockOperationWithBlock:^{ say(@"never"); }];
    dispatch_semaphore_t told_end = dispatch_semaphore_create(0);
    [operation setCompletionBlock:^{ dispatch_semaphore_signal(told_end); }];
    [queue addOperation:operation];
    [queue cancelAllOperations];
    say(@"%@", state(operation));
    [queue setSuspended:NO];
    [queue waitUntilAllOperationsAreFinished];
    say(@"%@ completion %d", state(operation), !dispatch_semaphore_wait(told_end, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC)));
    SAYS("ready 1 runs 0 done 0 cancelled 1\nready 1 runs 0 done 1 cancelled 1 completion 1", told());
}

TEST(barrier, "-[NSOperationQueue addBarrierBlock:]") {
    NSOperationQueue *queue = [[[NSOperationQueue alloc] init] autorelease];
    __block int before = 0, seen = -1, after = 0;
    int *count = &before;
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    for (int i = 0; i < 4; i++)
        [queue addOperationWithBlock:^{ pthread_mutex_lock(&lock), before++, pthread_mutex_unlock(&lock); }];
    [queue addBarrierBlock:^{ seen = before; }];
    [queue addOperationWithBlock:^{ after = seen; }];
    [queue waitUntilAllOperationsAreFinished];
    (void)count;
    EXPECT_INT(seen, 4);
    EXPECT_INT(after, 4);
}

TEST(invocation_operation, "NSInvocationOperation") {
    TqtTarget *target = [[[TqtTarget alloc] init] autorelease];
    NSInvocationOperation *operation = [[[NSInvocationOperation alloc] initWithTarget:target selector:@selector(work:) object:@"x"] autorelease];
    say(@"%@", [operation result]);
    [operation start];
    say(@"%@", [operation result]);
    operation = [[[NSInvocationOperation alloc] initWithTarget:target selector:@selector(nothing) object:nil] autorelease];
    [operation start];
    TRY([operation result]);
    operation = [[[NSInvocationOperation alloc] initWithTarget:target selector:@selector(raises) object:nil] autorelease];
    TRY([operation start]);
    say(@"%@", state(operation));
    TRY([operation result]);
    operation = [[[NSInvocationOperation alloc] initWithTarget:target selector:@selector(nothing) object:nil] autorelease];
    [operation cancel];
    [operation start];
    TRY([operation result]);
    SAYS("(null)\nwork x\nresult\nnothing\nNSInvocationOperationVoidResultException: *** -[NSInvocationOperation result]: operation had void result\nready 1 runs 0 done 1 cancelled 0\nTqt: reason\nNSInvocationOperationCancelledException: *** -[NSInvocationOperation result]: operation was cancelled", told());
}

TEST(several_blocks, "-[NSBlockOperation addExecutionBlock:]") {
    __block int runs = 0;
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    void (^block)(void) = ^{ pthread_mutex_lock(&lock), runs++, pthread_mutex_unlock(&lock); };
    NSBlockOperation *operation = [[[NSBlockOperation alloc] init] autorelease];
    for (int i = 0; i < 5; i++)
        [operation addExecutionBlock:block];
    EXPECT_UINT([[operation executionBlocks] count], 5);
    [operation start];
    EXPECT_INT(runs, 5);
    EXPECT(CAUGHT([operation addExecutionBlock:block]) != nil);
}

TEST(main_queue, "+[NSOperationQueue mainQueue]") {
    NSOperationQueue *queue = [NSOperationQueue mainQueue];
    say(@"%ld %d %@", (long)[queue maxConcurrentOperationCount], queue == [NSOperationQueue mainQueue], [queue name]);
    [queue addOperationWithBlock:^{ say(@"main %d %d", [NSThread isMainThread], [NSOperationQueue currentQueue] == queue); }];
    say(@"later");
    for (int i = 0; i < 100 && [queue operationCount]; i++)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, true);
    SAYS("1 1 NSOperationQueue Main Queue\nlater\nmain 1 1", told());
}

TEST(notice_on_a_queue, "-[NSNotificationCenter addObserverForName:object:queue:usingBlock:]") {
    NSOperationQueue *queue = one_at_a_time();
    NSNotificationCenter *center = [[[NSNotificationCenter alloc] init] autorelease];
    __block bool there = false;
    id token = [center addObserverForName:@"tqt" object:nil queue:queue usingBlock:^(NSNotification *notice) {
        (void)notice;
        there = [NSOperationQueue currentQueue] == queue;
    }];
    [center postNotificationName:@"tqt" object:nil];
    EXPECT(there);
    [center removeObserver:token];
}
