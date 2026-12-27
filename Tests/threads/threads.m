/* SPDX-License-Identifier: BSD-2-Clause */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>
#include <pthread.h>
#include <unistd.h>

#define NAME_OF(...) ([[(NSException *)CAUGHT(__VA_ARGS__) name] UTF8String])

static void until_finished(NSThread *thread) {
    for (int i = 0; i < 5000 && ![thread isFinished]; i++)
        usleep(100);
}

static int gone;
@interface TqtWork : NSObject {
@public
    NSThread *ran_on;
    id argument;
    bool main;
}
@end
@implementation TqtWork
- (void)work:(id)given {
    ran_on = [NSThread currentThread];
    argument = given;
    main = [NSThread isMainThread];
}
- (void)leaves:(id)unused {
    (void)unused;
    TqtWork *kept = [[[TqtWork alloc] init] autorelease];
    [[[NSThread currentThread] threadDictionary] setObject:kept forKey:@"kept"];
    [NSThread exit];
}
- (void)dealloc {
    gone++;
    [super dealloc];
}
@end

TEST(thread_of_a_target, "-[NSThread initWithTarget:selector:object:]") {
    TqtWork *work = [[[TqtWork alloc] init] autorelease];
    NSThread *thread = [[[NSThread alloc] initWithTarget:work selector:@selector(work:) object:@"given"] autorelease];
    EXPECT(![thread isExecuting] && ![thread isFinished] && ![thread isCancelled]);
    EXPECT_UINT([thread stackSize], 512 * 1024);
    EXPECT_REAL([thread threadPriority], 0.5, 0);
    EXPECT_PTR([thread name], NULL);
    [thread setName:@"tqt"];
    EXPECT_CSTR([[thread name] UTF8String], "tqt");
    [thread start];
    until_finished(thread);
    EXPECT([thread isFinished] && ![thread isExecuting]);
    EXPECT_PTR(work->ran_on, thread);
    EXPECT_CSTR([work->argument UTF8String], "given");
    EXPECT(!work->main);
    EXPECT([NSThread isMultiThreaded]);
    EXPECT_CSTR(NAME_OF([thread start]), "NSInvalidArgumentException");
    EXPECT_CSTR(NAME_OF([thread setStackSize:100001]), "NSInvalidArgumentException");
}

TEST(main_thread, "+[NSThread mainThread]") {
    NSThread *thread = [NSThread mainThread];
    EXPECT_PTR(thread, [NSThread currentThread]);
    EXPECT([thread isMainThread] && [NSThread isMainThread] && [thread isExecuting]);
    [[thread threadDictionary] setObject:@1 forKey:@"key"];
    EXPECT([[[[NSThread currentThread] threadDictionary] objectForKey:@"key"] isEqual:@1]);
    EXPECT([[NSThread callStackSymbols] count] > 1);
    EXPECT_UINT([[NSThread callStackSymbols] count], [[NSThread callStackReturnAddresses] count]);
}

TEST(cancelled_thread, "-[NSThread cancel]") {
    __block int calls = 0;
    NSThread *thread = [[[NSThread alloc] initWithBlock:^{ calls++; }] autorelease];
    [thread cancel];
    EXPECT([thread isCancelled]);
    [thread start];
    until_finished(thread);
    EXPECT_INT(calls, 0);
    EXPECT([thread isFinished]);
}

@interface TqtThread : NSThread {
@public
    int calls;
}
@end
@implementation TqtThread
- (void)main { calls++; }
@end
TEST(subclass_of_thread, "-[NSThread main]") {
    TqtThread *thread = [[[TqtThread alloc] init] autorelease];
    [thread start];
    until_finished(thread);
    EXPECT_INT(thread->calls, 1);
}

TEST(end_of_a_thread, "+[NSThread exit]") {
    __block int told = 0;
    __block bool right = false;
    gone = 0;
    TqtWork *work = [[TqtWork alloc] init];
    NSThread *thread = [[NSThread alloc] initWithTarget:work selector:@selector(leaves:) object:nil];
    [work release];
    id observer = [[NSNotificationCenter defaultCenter] addObserverForName:NSThreadWillExitNotification object:thread queue:nil
                                                                usingBlock:^(NSNotification *note) {
                                                                    told++;
                                                                    right = [note object] == [NSThread currentThread];
                                                                }];
    [thread start];
    until_finished(thread);
    usleep(2000);
    [[NSNotificationCenter defaultCenter] removeObserver:observer];
    EXPECT_INT(told, 1);
    EXPECT(right);
    EXPECT_INT(gone, 2); /* the target, and what the dictionary held */
    [thread release];
}

static NSThread *seen[2];
static void *foreign(void *unused) {
    (void)unused;
    @autoreleasepool {
        seen[0] = [NSThread currentThread];
        seen[1] = [NSThread currentThread];
        EXPECT(![NSThread isMainThread] && ![seen[0] isMainThread]);
        EXPECT([seen[0] isExecuting]);
        EXPECT([NSRunLoop currentRunLoop] != [NSRunLoop mainRunLoop]);
    }
    return NULL;
}
TEST(thread_of_the_system, "+[NSThread currentThread]") {
    pthread_t thread;
    pthread_create(&thread, NULL, foreign, NULL);
    pthread_join(thread, NULL);
    EXPECT_PTR(seen[0], seen[1]);
    EXPECT(seen[0] != [NSThread mainThread]);
}

TEST(sleeping, "+[NSThread sleepForTimeInterval:]") {
    NSDate *start = [NSDate date];
    [NSThread sleepForTimeInterval:0.004];
    [NSThread sleepUntilDate:[start dateByAddingTimeInterval:0.008]];
    [NSThread sleepForTimeInterval:-1];
    [NSThread sleepUntilDate:[NSDate distantPast]];
    double past = -[start timeIntervalSinceNow];
    EXPECT(past >= 0.0079 && past < 0.5);
}

@interface TqtHandler : NSAssertionHandler
@end
@implementation TqtHandler
@end
TEST(handler_of_a_thread, "+[NSAssertionHandler currentHandler]") {
    NSMutableDictionary *dictionary = [[NSThread currentThread] threadDictionary];
    NSAssertionHandler *usual = [NSAssertionHandler currentHandler];
    EXPECT_PTR([NSAssertionHandler currentHandler], usual);
    TqtHandler *mine = [[[TqtHandler alloc] init] autorelease];
    [dictionary setObject:mine forKey:NSAssertionHandlerKey];
    EXPECT_PTR([NSAssertionHandler currentHandler], mine);
    [dictionary removeObjectForKey:NSAssertionHandlerKey];
    EXPECT([NSAssertionHandler currentHandler] != mine);
}
