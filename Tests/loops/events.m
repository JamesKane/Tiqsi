/* SPDX-License-Identifier: BSD-2-Clause */
/* Descriptors and the main queue on a loop (docs/lld/run-loop.md §7, docs/lld/wait-set.md). */
#import <Foundation/Foundation.h>

#include "trace.h"

#include <pthread.h>
#include <stdlib.h>
#include <sys/socket.h>
#include <unistd.h>

#define MODE CFSTR("TqtEvents")
static CFRunLoopRunResult turn(void) { return CFRunLoopRunInMode(MODE, 0.01, true); }

static void on_ready(CFFileDescriptorRef f, CFOptionFlags types, void *info) {
    (void)f, (void)info;
    say(types == 1 ? "r" : types == 2 ? "w" : types == 3 ? "b" : "?");
}

TEST(descriptor_on_a_loop, "CFFileDescriptorCreateRunLoopSource") {
    int ends[2];
    REQUIRE(pipe(ends) == 0);
    trace[0] = 0;
    CFFileDescriptorRef f = CFFileDescriptorCreate(NULL, ends[0], true, on_ready, NULL);
    CFRunLoopSourceRef source = CFFileDescriptorCreateRunLoopSource(NULL, f, 0);
    CFRunLoopAddSource(CFRunLoopGetCurrent(), source, MODE);
    CFFileDescriptorEnableCallBacks(f, kCFFileDescriptorReadCallBack);
    EXPECT_INT(turn(), kCFRunLoopRunTimedOut);
    REQUIRE(write(ends[1], "x", 1) == 1);
    EXPECT_INT(turn(), kCFRunLoopRunHandledSource);
    EXPECT_CSTR(trace, "r");
    EXPECT_INT(turn(), kCFRunLoopRunTimedOut); /* once for each time it is enabled */
    CFFileDescriptorEnableCallBacks(f, kCFFileDescriptorReadCallBack);
    EXPECT_INT(turn(), kCFRunLoopRunHandledSource); /* it was not read */
    EXPECT_CSTR(trace, "rr");
    CFFileDescriptorInvalidate(f);
    EXPECT(!CFFileDescriptorIsValid(f) && !CFRunLoopSourceIsValid(source));
    EXPECT(!CFRunLoopContainsSource(CFRunLoopGetCurrent(), source, MODE));
    EXPECT_INT(CFFileDescriptorGetNativeDescriptor(f), -1);
    EXPECT(write(ends[0], "x", 1) < 0); /* it is closed */
    CFRelease(source), CFRelease(f);
    close(ends[1]);
}

TEST(descriptor_both_ways, "CFFileDescriptorEnableCallBacks") {
    int ends[2];
    REQUIRE(socketpair(AF_UNIX, SOCK_STREAM, 0, ends) == 0);
    trace[0] = 0;
    CFFileDescriptorRef f = CFFileDescriptorCreate(NULL, ends[0], false, on_ready, NULL);
    CFRunLoopSourceRef source = CFFileDescriptorCreateRunLoopSource(NULL, f, 0);
    CFRunLoopAddSource(CFRunLoopGetCurrent(), source, MODE);
    CFFileDescriptorEnableCallBacks(f, kCFFileDescriptorWriteCallBack);
    EXPECT_INT(turn(), kCFRunLoopRunHandledSource);
    CFFileDescriptorEnableCallBacks(f, kCFFileDescriptorReadCallBack);
    close(ends[1]); /* the end can be read */
    EXPECT_INT(turn(), kCFRunLoopRunHandledSource);
    EXPECT_CSTR(trace, "wr");
    CFFileDescriptorInvalidate(f);
    CFRelease(source), CFRelease(f);
    close(ends[0]);
}

static void *enables_later(void *f) {
    usleep(3000);
    CFFileDescriptorEnableCallBacks(f, kCFFileDescriptorReadCallBack);
    return NULL;
}
TEST(descriptor_during_a_wait, "CFFileDescriptorEnableCallBacks") {
    int ends[2];
    REQUIRE(pipe(ends) == 0 && write(ends[1], "x", 1) == 1);
    trace[0] = 0;
    CFFileDescriptorRef f = CFFileDescriptorCreate(NULL, ends[0], true, on_ready, NULL);
    CFRunLoopSourceRef source = CFFileDescriptorCreateRunLoopSource(NULL, f, 0);
    CFRunLoopAddSource(CFRunLoopGetCurrent(), source, MODE);
    pthread_t thread;
    pthread_create(&thread, NULL, enables_later, f);
    EXPECT_INT(CFRunLoopRunInMode(MODE, 0.5, true), kCFRunLoopRunHandledSource);
    pthread_join(thread, NULL);
    EXPECT_CSTR(trace, "r");
    CFFileDescriptorInvalidate(f);
    CFRelease(source), CFRelease(f);
    close(ends[1]);
}

TEST(main_queue, "dispatch_async") {
    CFRunLoopSourceRef keeps = saying("S", 0);
    CFRunLoopAddSource(CFRunLoopGetCurrent(), keeps, MODE);
    trace[0] = 0;
    dispatch_async(dispatch_get_main_queue(), ^{
        say("1");
        dispatch_async(dispatch_get_main_queue(), ^{ say("2"); });
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.003, false);
        say(")");
    });
    EXPECT_INT(turn(), kCFRunLoopRunTimedOut); /* this mode is not a common one */
    EXPECT_CSTR(trace, "");
    EXPECT_INT(CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.5, true), kCFRunLoopRunHandledSource);
    EXPECT_CSTR(trace, "1)"); /* and it is not served from inside itself */
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.5, true);
    EXPECT_CSTR(trace, "1)2");
    CFRunLoopSourceInvalidate(keeps);
    CFRelease(keeps);
}

/* An exception leaves the loop as it was. */
TEST(exception_through_a_loop, "CFRunLoopRunInMode") {
    CFRunLoopRef loop = CFRunLoopGetCurrent();
    CFRunLoopSourceRef keeps = saying("S", 0);
    CFRunLoopAddSource(loop, keeps, MODE);
    trace[0] = 0;
    CFRunLoopPerformBlock(loop, MODE, ^{ [NSException raise:@"TqtName" format:@"why"]; });
    CFRunLoopPerformBlock(loop, MODE, ^{ say("after"); });
    EXPECT([[CAUGHT(CFRunLoopRunInMode(MODE, 0, false)) name] isEqualToString:@"TqtName"]);
    EXPECT_PTR(CFRunLoopCopyCurrentMode(loop), NULL);
    CFRunLoopTimerRef timer = timer_after(0, 0.001, 0, ^(CFRunLoopTimerRef each) {
        (void)each;
        [NSException raise:@"TqtTimer" format:@"why"];
    });
    CFRunLoopAddTimer(loop, timer, MODE);
    EXPECT([[CAUGHT(CFRunLoopRunInMode(MODE, 0.02, false)) name] isEqualToString:@"TqtTimer"]);
    CFRunLoopTimerInvalidate(timer);
    CFRunLoopSourceSignal(keeps);
    trace[0] = 0;
    EXPECT_INT(CFRunLoopRunInMode(MODE, 0, true), kCFRunLoopRunHandledSource);
    EXPECT_CSTR(trace, "S");
    CFRunLoopSourceInvalidate(keeps);
    CFRelease(keeps), CFRelease(timer);
}

/* The three of docs/requirements/surface.md §3 item 6, each in a process of its own. */
static void answers_soon(void) {
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        usleep(2000);
        dispatch_async(dispatch_get_main_queue(), ^{
            printf("%s", [NSThread isMainThread] ? "queue" : "wrong thread");
            fflush(stdout);
            exit(0);
        });
    });
}
CHILD(never_returns) {
    (void)argc, (void)argv;
    @autoreleasepool {
        [[NSNotificationCenter defaultCenter] addObserverForName:@"TqtLaunched" object:nil queue:nil usingBlock:^(NSNotification *note) {
            (void)note;
            answers_soon();
            for (;;)
                [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate distantFuture]];
        }];
        [NSTimer scheduledTimerWithTimeInterval:0.001 repeats:NO block:^(NSTimer *each) {
            (void)each;
            [[NSNotificationCenter defaultCenter] postNotificationName:@"TqtLaunched" object:nil];
        }];
        CFRunLoopRun();
    }
    return 1;
}
CHILD(own_loop) {
    (void)argc, (void)argv;
    @autoreleasepool {
        answers_soon();
        for (int i = 0; i < 400; i++)
            CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.002, true);
    }
    return 1;
}
CHILD(plain_run) {
    (void)argc, (void)argv;
    answers_soon();
    CFRunLoopRun();
    return 1;
}
TEST(whole_programs, "CFRunLoopRun") {
    static const char *const names[] = {"never_returns", "own_loop", "plain_run"};
    for (int i = 0; i < 3; i++) {
        char text[32] = "";
        tq_process child = tq_child(names[i], NULL);
        size_t length = 0;
        for (ssize_t count; (count = read(child.output, text + length, sizeof text - 1 - length)) > 0;)
            length += (size_t)count;
        EXPECT_INT(tq_finish(&child), 0);
        tq_note("%s", names[i]);
        EXPECT_CSTR(text, "queue");
    }
}
