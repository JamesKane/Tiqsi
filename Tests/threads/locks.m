/* SPDX-License-Identifier: BSD-2-Clause */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>
#include <pthread.h>
#include <unistd.h>

static NSDate *soon(void) { return [NSDate dateWithTimeIntervalSinceNow:0.003]; }

static void *run(void *block) {
    @autoreleasepool {
        ((void (^)(void))block)();
    }
    return NULL;
}
/* On a thread of its own, to its end. */
static void elsewhere(void (^block)(void)) {
    pthread_t thread;
    pthread_create(&thread, NULL, run, (void *)block);
    pthread_join(thread, NULL);
}

TEST(plain_lock, "-[NSLock lockBeforeDate:]") {
    NSLock *lock = [[[NSLock alloc] init] autorelease];
    EXPECT([lock tryLock]);
    EXPECT(![lock tryLock]); /* not by its holder either */
    EXPECT(![lock lockBeforeDate:soon()]);
    elsewhere(^{
        EXPECT(![lock tryLock]);
        EXPECT(![lock lockBeforeDate:[NSDate distantPast]]);
    });
    [lock unlock];
    elsewhere(^{
        EXPECT([lock lockBeforeDate:soon()]);
        [lock unlock];
    });
    EXPECT_PTR([lock name], NULL);
    [lock setName:@"one"];
    EXPECT_CSTR([[lock name] UTF8String], "one");
    EXPECT([[lock description] hasSuffix:@"{name = 'one'}"]);
    [lock unlock]; /* a line in the log */
    EXPECT([lock tryLock]);
    [lock unlock];
}

TEST(recursive_lock, "-[NSRecursiveLock lock]") {
    NSRecursiveLock *lock = [[[NSRecursiveLock alloc] init] autorelease];
    [lock lock];
    [lock lock];
    EXPECT([lock tryLock]);
    [lock unlock];
    [lock unlock];
    elsewhere(^{ EXPECT(![lock tryLock]); });
    [lock unlock];
    elsewhere(^{
        EXPECT([lock tryLock]);
        [lock unlock];
    });
}

TEST(condition_lock, "-[NSConditionLock lockWhenCondition:]") {
    NSConditionLock *lock = [[[NSConditionLock alloc] initWithCondition:3] autorelease];
    EXPECT(![lock tryLockWhenCondition:4]);
    EXPECT([lock tryLockWhenCondition:3]);
    EXPECT(![lock tryLock]);
    [lock unlockWithCondition:9];
    EXPECT_INT([lock condition], 9);
    EXPECT(![lock lockWhenCondition:1 beforeDate:soon()]);
    [lock lock];
    [lock unlock];
    EXPECT_INT([lock condition], 9);
    pthread_t thread;
    pthread_create(&thread, NULL, run, (void *)^{
        usleep(2000);
        [lock lock];
        [lock unlockWithCondition:1];
    });
    [lock lockWhenCondition:1];
    EXPECT_INT([lock condition], 1);
    [lock unlockWithCondition:0];
    pthread_join(thread, NULL);
}

TEST(condition, "-[NSCondition waitUntilDate:]") {
    NSCondition *condition = [[[NSCondition alloc] init] autorelease];
    __block bool ready = false;
    [condition lock];
    EXPECT(![condition waitUntilDate:soon()]);
    pthread_t thread;
    pthread_create(&thread, NULL, run, (void *)^{
        [condition lock];
        ready = true;
        [condition broadcast];
        [condition unlock];
    });
    while (!ready)
        [condition wait];
    [condition unlock];
    pthread_join(thread, NULL);
    EXPECT(ready);
}
