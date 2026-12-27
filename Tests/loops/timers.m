/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/run-loop.md §4 */
#import <Foundation/Foundation.h>

#include "trace.h"

#include <math.h>
#include <unistd.h>

#define MODE CFSTR("TqtTimers")
static double from_now(CFAbsoluteTime date) { return date - CFAbsoluteTimeGetCurrent(); }

TEST(order_of_timers, "CFRunLoopTimerCreateWithHandler") {
    trace[0] = 0;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    static const char *const names[] = {"a", "b", "c", "d"};
    double after[] = {0.003, 0.0015, 0.002, 0.001};
    for (int i = 0; i < 4; i++) {
        CFRunLoopTimerRef timer = CFRunLoopTimerCreateWithHandler(NULL, now + after[i], 0, 0, 9 - i, ^(CFRunLoopTimerRef each) {
            (void)each, say(names[i]);
        });
        CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, MODE);
        EXPECT_INT(CFRunLoopTimerGetOrder(timer), 9 - i);
        CFRelease(timer);
    }
    EXPECT_REAL(CFRunLoopGetNextTimerFireDate(CFRunLoopGetCurrent(), MODE), now + 0.001, 0.0001);
    usleep(4000);
    EXPECT_INT(CFRunLoopRunInMode(MODE, 1, false), kCFRunLoopRunFinished);
    EXPECT_CSTR(trace, "dbca");
}

TEST(repeating_timer, "CFRunLoopTimerSetNextFireDate") {
    __block int calls = 0;
    CFRunLoopTimerRef timer = timer_after(-1, 100, 0, ^(CFRunLoopTimerRef each) {
        if (++calls < 3)
            CFRunLoopTimerSetNextFireDate(each, CFAbsoluteTimeGetCurrent() - 1);
    });
    CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, MODE);
    EXPECT(CFRunLoopTimerDoesRepeat(timer));
    EXPECT_REAL(CFRunLoopTimerGetInterval(timer), 100, 0);
    EXPECT_INT(CFRunLoopRunInMode(MODE, 0.02, false), kCFRunLoopRunTimedOut);
    EXPECT_INT(calls, 3);
    EXPECT_REAL(from_now(CFRunLoopTimerGetNextFireDate(timer)), 100, 1);
    CFRunLoopTimerSetTolerance(timer, 1000);
    EXPECT_REAL(CFRunLoopTimerGetTolerance(timer), 50, 0);
    CFRunLoopTimerInvalidate(timer);
    EXPECT_REAL(CFRunLoopTimerGetNextFireDate(timer), 0, 0);
    CFRelease(timer);
}

TEST(timer_missed_its_dates, "CFRunLoopTimerCreate") {
    __block int calls = 0;
    CFRunLoopTimerRef timer = timer_after(0.001, 0.02, 0, ^(CFRunLoopTimerRef each) {
        (void)each;
        if (++calls == 1)
            usleep(50000); /* over two dates */
    });
    CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, MODE);
    CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
    CFRunLoopRunInMode(MODE, 0.03, false);
    EXPECT_INT(calls, 1);
    /* A multiple of the interval, from its first date. */
    double steps = (CFRunLoopTimerGetNextFireDate(timer) - start - 0.001) / 0.02;
    EXPECT(steps > 2.5);
    EXPECT_REAL(steps, round(steps), 0.05);
    CFRunLoopTimerInvalidate(timer);
    CFRelease(timer);
}

/* Without a repeat a new date does not save it, and a run inside its call does not call it again. */
TEST(timer_in_its_call, "CFRunLoopTimerIsValid") {
    __block int calls = 0;
    CFRunLoopTimerRef once = timer_after(-1, 0, 0, ^(CFRunLoopTimerRef each) {
        calls++;
        CFRunLoopTimerSetNextFireDate(each, CFAbsoluteTimeGetCurrent());
    });
    CFRunLoopAddTimer(CFRunLoopGetCurrent(), once, MODE);
    EXPECT_INT(CFRunLoopRunInMode(MODE, 0.02, false), kCFRunLoopRunFinished);
    EXPECT_INT(calls, 1);
    EXPECT(!CFRunLoopTimerIsValid(once));
    CFRelease(once);
    calls = 0;
    __block int inside = 0;
    CFRunLoopTimerRef timer = timer_after(0.001, 0.001, 0, ^(CFRunLoopTimerRef each) {
        if (++calls > 1)
            return;
        CFRunLoopRunInMode(MODE, 0.01, false);
        inside = calls;
        CFRunLoopTimerInvalidate(each);
    });
    CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, MODE);
    CFRunLoopRunInMode(MODE, 0.02, false);
    EXPECT_INT(inside, 1);
    CFRelease(timer);
}

TEST(timer_in_two_modes, "CFRunLoopAddTimer") {
    CFRunLoopRef loop = CFRunLoopGetCurrent();
    CFRunLoopTimerRef timer = timer_after(5, 0, 0, ^(CFRunLoopTimerRef each) { (void)each; });
    CFRunLoopAddTimer(loop, timer, MODE);
    CFRunLoopAddTimer(loop, timer, CFSTR("TqtSecond"));
    EXPECT(CFRunLoopContainsTimer(loop, timer, CFSTR("TqtSecond")));
    CFRunLoopRemoveTimer(loop, timer, MODE);
    EXPECT(CFRunLoopTimerIsValid(timer) && !CFRunLoopContainsTimer(loop, timer, MODE));
    CFRunLoopTimerInvalidate(timer);
    EXPECT(!CFRunLoopContainsTimer(loop, timer, CFSTR("TqtSecond")));
    CFRelease(timer);
}

static int held;
static const void *hold(const void *info) { return held++, info; }
static void let_go(const void *info) { (void)info, held--; }
static void nothing(CFRunLoopTimerRef timer, void *info) { (void)timer, (void)info; }
TEST(context_of_a_timer, "CFRunLoopTimerGetContext") {
    CFRunLoopTimerContext context = {0, &held, hold, let_go, NULL}, read = {.version = 7};
    CFRunLoopTimerRef timer = CFRunLoopTimerCreate(NULL, 0, 0, 0, 0, nothing, &context);
    EXPECT_INT(held, 1);
    CFRunLoopTimerGetContext(timer, &read);
    EXPECT_INT(read.version, 0);
    EXPECT_PTR(read.info, &held);
    CFRunLoopTimerInvalidate(timer);
    EXPECT_INT(held, 0);
    CFRelease(timer);
    EXPECT_INT(held, 0);
}

@interface TqtTarget : NSObject {
@public
    int calls;
    id seen;
}
@end
static int gone;
@implementation TqtTarget
- (void)called:(NSTimer *)timer {
    calls++;
    seen = [timer userInfo];
}
- (void)dealloc {
    gone++;
    [super dealloc];
}
@end

TEST(target_of_a_timer, "+[NSTimer timerWithTimeInterval:target:selector:userInfo:repeats:]") {
    gone = 0;
    TqtTarget *target = [[TqtTarget alloc] init];
    NSString *info = @"info";
    @autoreleasepool {
        NSTimer *timer = [NSTimer timerWithTimeInterval:0 target:target selector:@selector(called:) userInfo:info repeats:YES];
        EXPECT_REAL([timer timeInterval], 0.0001, 1e-9);
        EXPECT_UINT(CFGetTypeID((CFTypeRef)timer), CFRunLoopTimerGetTypeID());
        [timer fire];
        EXPECT_INT(target->calls, 1);
        EXPECT_PTR(target->seen, info);
        EXPECT([timer isValid]);
        TqtTarget *same = target;
        [target release];
        EXPECT_INT(gone, 0); /* the timer holds it until it is invalid */
        (void)same;
        [timer invalidate];
        EXPECT(![timer isValid]);
        [timer fire];
    }
    EXPECT_INT(gone, 1);
    NSTimer *once = [NSTimer timerWithTimeInterval:5 repeats:NO block:^(NSTimer *each) { (void)each; }];
    EXPECT_REAL([once timeInterval], 0, 0);
    EXPECT_REAL([[once fireDate] timeIntervalSinceNow], 5, 0.5);
    [once setTolerance:1];
    EXPECT_REAL([once tolerance], 1, 0);
    [once fire];
    EXPECT(![once isValid]);
    NSTimer *often = [NSTimer timerWithTimeInterval:5 repeats:YES block:^(NSTimer *each) { (void)each; }];
    [often fire];
    EXPECT([often isValid]);
    EXPECT_REAL([[often fireDate] timeIntervalSinceNow], 5, 0.5);
    [often setFireDate:[NSDate dateWithTimeIntervalSinceNow:9]];
    EXPECT_REAL([[often fireDate] timeIntervalSinceNow], 9, 0.5);
    [often invalidate];
}

TEST(scheduled_timer, "+[NSTimer scheduledTimerWithTimeInterval:repeats:block:]") {
    __block int calls = 0;
    NSRunLoop *loop = [NSRunLoop currentRunLoop];
    NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:0.001 repeats:YES block:^(NSTimer *each) {
        if (++calls == 3)
            [each invalidate];
    }];
    EXPECT(CFRunLoopContainsTimer([loop getCFRunLoop], (CFRunLoopTimerRef)timer, kCFRunLoopDefaultMode));
    [loop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.03]];
    EXPECT_INT(calls, 3);
    NSTimer *made = [[NSTimer alloc] initWithFireDate:[NSDate dateWithTimeIntervalSinceNow:0.001] interval:0 repeats:NO
                                                block:^(NSTimer *each) { (void)each, calls = 10; }];
    [loop addTimer:made forMode:NSDefaultRunLoopMode];
    [loop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    EXPECT_INT(calls, 10);
    [made release];
}
