/* SPDX-License-Identifier: BSD-2-Clause */
/* The steps of a pass, in order (docs/lld/run-loop.md §3). */
#include "trace.h"

#include <pthread.h>
#include <unistd.h>

static CFRunLoopRunResult run(CFStringRef mode, double seconds) { return CFRunLoopRunInMode(mode, seconds, false); }
#define MODE CFSTR("TqtMode")

TEST(empty_mode, "CFRunLoopRunInMode") {
    watch(MODE);
    EXPECT_INT(run(MODE, 1), kCFRunLoopRunFinished);
    EXPECT_CSTR(trace, "");
    EXPECT_INT(run(CFSTR("TqtNeverNamed"), 1), kCFRunLoopRunFinished);
}

TEST(no_time, "CFRunLoopRunInMode") {
    CFRunLoopSourceRef source = saying("S", 0);
    CFRunLoopAddSource(CFRunLoopGetCurrent(), source, MODE);
    watch(MODE);
    EXPECT_INT(run(MODE, 0), kCFRunLoopRunTimedOut);
    EXPECT_CSTR(trace, "EtsX");
    trace[0] = 0;
    EXPECT_INT(run(MODE, -1), kCFRunLoopRunTimedOut);
    EXPECT_CSTR(trace, "EtsX");
    trace[0] = 0;
    EXPECT_INT(run(MODE, 0.005), kCFRunLoopRunTimedOut);
    EXPECT_CSTR(settled(), "EtswaX");
    CFRunLoopSourceInvalidate(source);
    EXPECT(!CFRunLoopContainsSource(CFRunLoopGetCurrent(), source, MODE));
    CFRelease(source);
}

TEST(signalled_sources, "CFRunLoopSourceSignal") {
    CFRunLoopSourceRef late = saying("L", 5), first = saying("F", -1), quiet = saying("Q", 0);
    CFRunLoopRef loop = CFRunLoopGetCurrent();
    CFRunLoopAddSource(loop, late, MODE);
    CFRunLoopAddSource(loop, quiet, MODE);
    CFRunLoopAddSource(loop, first, MODE);
    watch(MODE);
    CFRunLoopSourceSignal(late);
    CFRunLoopSourceSignal(first);
    EXPECT_INT(run(MODE, 0), kCFRunLoopRunTimedOut);
    EXPECT_CSTR(trace, "EtsFLX");
    trace[0] = 0;
    CFRunLoopSourceSignal(late);
    CFRunLoopSourceSignal(first);
    /* One, and then it answers. */
    EXPECT_INT(CFRunLoopRunInMode(MODE, 1, true), kCFRunLoopRunHandledSource);
    EXPECT_CSTR(trace, "EtsFX");
    trace[0] = 0;
    EXPECT_INT(CFRunLoopRunInMode(MODE, 1, true), kCFRunLoopRunHandledSource);
    EXPECT_CSTR(trace, "EtsLX");
    trace[0] = 0;
    /* With one handled it does not sleep in that pass. */
    CFRunLoopSourceSignal(late);
    EXPECT_INT(run(MODE, 0.005), kCFRunLoopRunTimedOut);
    EXPECT_CSTR(settled(), "EtsLtswaX");
    CFRunLoopRemoveSource(loop, late, MODE);
    CFRunLoopRemoveSource(loop, first, MODE);
    CFRunLoopRemoveSource(loop, quiet, MODE);
    CFRelease(late), CFRelease(first), CFRelease(quiet);
}

TEST(timers_in_a_pass, "CFRunLoopTimerCreateWithHandler") {
    CFRunLoopRef loop = CFRunLoopGetCurrent();
    CFRunLoopTimerRef timer = timer_after(0.003, 0, 0, ^(CFRunLoopTimerRef each) {
        say(CFRunLoopTimerIsValid(each) ? "T" : "!");
    });
    CFRunLoopAddTimer(loop, timer, MODE);
    watch(MODE);
    EXPECT_INT(run(MODE, 1), kCFRunLoopRunFinished);
    EXPECT_CSTR(settled(), "EtswaTX");
    EXPECT(!CFRunLoopTimerIsValid(timer));
    CFRelease(timer);
    /* A timer is not a source that was handled. */
    timer = timer_after(0.001, 0, 0, ^(CFRunLoopTimerRef each) { (void)each, say("T"); });
    CFRunLoopSourceRef keeps = saying("S", 0);
    CFRunLoopAddSource(loop, keeps, MODE);
    CFRunLoopAddTimer(loop, timer, MODE);
    trace[0] = 0;
    EXPECT_INT(CFRunLoopRunInMode(MODE, 0.01, true), kCFRunLoopRunTimedOut);
    EXPECT_CSTR(settled(), "EtswaTtswaX");
    CFRunLoopSourceInvalidate(keeps);
    CFRelease(keeps), CFRelease(timer);
}

TEST(stopped, "CFRunLoopStop") {
    CFRunLoopRef loop = CFRunLoopGetCurrent();
    CFRunLoopSourceRef keeps = saying("S", 0);
    CFRunLoopAddSource(loop, keeps, MODE);
    watch(MODE);
    CFRunLoopPerformBlock(loop, MODE, ^{ say("B"), CFRunLoopStop(loop); });
    EXPECT_INT(run(MODE, 1), kCFRunLoopRunStopped);
    EXPECT_CSTR(settled(), "EtsBwaX");
    /* A stop while it does not run is for no run. */
    trace[0] = 0;
    CFRunLoopStop(loop);
    EXPECT_INT(run(MODE, 0.002), kCFRunLoopRunTimedOut);
    EXPECT_CSTR(settled(), "EtswaX");
    CFRunLoopSourceInvalidate(keeps);
    CFRelease(keeps);
}

TEST(blocks, "CFRunLoopPerformBlock") {
    CFRunLoopRef loop = CFRunLoopGetCurrent();
    CFRunLoopSourceRef keeps = saying("S", 0);
    CFRunLoopAddSource(loop, keeps, MODE);
    watch(MODE);
    CFRunLoopPerformBlock(loop, MODE, ^{
        say("1");
        CFRunLoopPerformBlock(loop, MODE, ^{ say("3"); });
    });
    CFRunLoopPerformBlock(loop, CFSTR("TqtOther"), ^{ say("o"); });
    CFTypeRef both[] = {CFSTR("TqtOther"), MODE};
    CFArrayRef modes = CFArrayCreate(NULL, both, 2, &kCFTypeArrayCallBacks);
    CFRunLoopPerformBlock(loop, modes, ^{ say("2"); });
    CFRelease(modes);
    EXPECT_INT(run(MODE, 0), kCFRunLoopRunTimedOut);
    EXPECT_CSTR(trace, "Ets123X");
    /* A block keeps its mode from being empty. */
    trace[0] = 0;
    EXPECT_INT(run(CFSTR("TqtOther"), 0), kCFRunLoopRunTimedOut);
    EXPECT_CSTR(trace, "o");
    CFRunLoopSourceInvalidate(keeps);
    CFRelease(keeps);
}

TEST(nested, "CFRunLoopRunInMode") {
    CFRunLoopRef loop = CFRunLoopGetCurrent();
    CFRunLoopSourceRef keeps = saying("S", 0);
    CFRunLoopAddSource(loop, keeps, MODE);
    CFRunLoopAddSource(loop, keeps, CFSTR("TqtInner"));
    watch(MODE);
    CFRunLoopPerformBlock(loop, MODE, ^{
        say("(");
        CFStringRef mode = CFRunLoopCopyCurrentMode(loop);
        EXPECT(CFEqual(mode, MODE));
        CFRelease(mode);
        CFRunLoopPerformBlock(loop, CFSTR("TqtInner"), ^{
            CFStringRef inner = CFRunLoopCopyCurrentMode(loop);
            EXPECT(CFEqual(inner, CFSTR("TqtInner")));
            CFRelease(inner);
            CFRunLoopStop(loop); /* the inner one alone */
        });
        EXPECT_INT(run(CFSTR("TqtInner"), 1), kCFRunLoopRunStopped);
        EXPECT_INT(run(MODE, 0), kCFRunLoopRunTimedOut);
        say(")");
    });
    EXPECT_INT(run(MODE, 0), kCFRunLoopRunTimedOut);
    EXPECT_CSTR(trace, "Ets(EtsX)X");
    EXPECT_PTR(CFRunLoopCopyCurrentMode(loop), NULL);
    CFRunLoopSourceInvalidate(keeps);
    CFRelease(keeps);
}

TEST(observers, "CFRunLoopObserverCreate") {
    CFRunLoopRef loop = CFRunLoopGetCurrent();
    CFRunLoopSourceRef keeps = saying("S", 0);
    CFRunLoopAddSource(loop, keeps, MODE);
    watch(CFSTR("TqtOther"));
    CFRunLoopObserverRef all[4];
    CFIndex orders[] = {2, 0, 1, 0};
    for (int i = 0; i < 4; i++) {
        all[i] = CFRunLoopObserverCreateWithHandler(NULL, kCFRunLoopEntry | kCFRunLoopExit, i != 2, orders[i],
                                                    ^(CFRunLoopObserverRef each, CFRunLoopActivity activity) {
                                                        char text[8];
                                                        snprintf(text, sizeof text, "%s%d%s ", letter(activity), i,
                                                                 CFRunLoopObserverIsValid(each) ? "" : "!");
                                                        say(text);
                                                    });
        CFRunLoopAddObserver(loop, all[i], MODE);
    }
    EXPECT_INT(run(MODE, 0), kCFRunLoopRunTimedOut);
    EXPECT_CSTR(trace, "E1 E3 E2 E0 X1 X3 X0 ");
    EXPECT(!CFRunLoopObserverIsValid(all[2]));
    EXPECT(!CFRunLoopContainsObserver(loop, all[2], MODE));
    EXPECT(CFRunLoopContainsObserver(loop, all[1], MODE));
    EXPECT(CFRunLoopObserverDoesRepeat(all[0]) && !CFRunLoopObserverDoesRepeat(all[2]));
    EXPECT_INT(CFRunLoopObserverGetOrder(all[0]), 2);
    EXPECT_UINT(CFRunLoopObserverGetActivities(all[0]), kCFRunLoopEntry | kCFRunLoopExit);
    for (int i = 0; i < 4; i++) {
        CFRunLoopObserverInvalidate(all[i]);
        CFRelease(all[i]);
    }
    CFRunLoopSourceInvalidate(keeps);
    CFRelease(keeps);
}

/* One that an earlier callback of the same step removes is not called. */
static void end_the_other(void *pair) {
    say("e");
    CFRunLoopSourceInvalidate(((CFRunLoopSourceRef *)pair)[1]);
}
TEST(removed_meanwhile, "CFRunLoopSourceInvalidate") {
    static CFRunLoopSourceRef pair[2];
    CFRunLoopRef loop = CFRunLoopGetCurrent();
    pair[1] = saying("no", 1);
    CFRunLoopSourceContext context = {.info = pair, .perform = end_the_other};
    pair[0] = CFRunLoopSourceCreate(NULL, 0, &context);
    CFRunLoopSourceRef keeps = saying("S", 0);
    watch(CFSTR("TqtOther"));
    CFRunLoopAddSource(loop, keeps, MODE);
    CFRunLoopAddSource(loop, pair[1], MODE);
    CFRunLoopAddSource(loop, pair[0], MODE);
    CFRunLoopSourceSignal(pair[1]);
    CFRunLoopSourceSignal(pair[0]);
    EXPECT_INT(run(MODE, 0), kCFRunLoopRunTimedOut);
    EXPECT_CSTR(trace, "e");
    CFRunLoopSourceInvalidate(pair[0]);
    CFRunLoopSourceInvalidate(keeps);
    CFRelease(pair[0]), CFRelease(keeps), CFRelease(pair[1]);
}

TEST(common_modes, "CFRunLoopAddCommonMode") {
    CFRunLoopRef loop = CFRunLoopGetCurrent();
    CFRunLoopSourceRef source = saying("S", 0);
    CFStringRef mode = CFSTR("TqtCommon");
    CFRunLoopAddSource(loop, source, kCFRunLoopCommonModes);
    EXPECT(CFRunLoopContainsSource(loop, source, kCFRunLoopDefaultMode));
    EXPECT(CFRunLoopContainsSource(loop, source, kCFRunLoopCommonModes));
    EXPECT(!CFRunLoopContainsSource(loop, source, mode));
    CFRunLoopAddCommonMode(loop, mode);
    EXPECT(CFRunLoopContainsSource(loop, source, mode));
    CFRunLoopSourceRef later = saying("L", 1);
    CFRunLoopAddSource(loop, later, kCFRunLoopCommonModes);
    trace[0] = 0;
    CFRunLoopSourceSignal(later);
    CFRunLoopSourceSignal(source);
    EXPECT_INT(run(mode, 0), kCFRunLoopRunTimedOut);
    EXPECT_CSTR(trace, "SL");
    /* The name of the common modes is no mode to run. */
    EXPECT_INT(run(kCFRunLoopCommonModes, 0), kCFRunLoopRunFinished);
    CFArrayRef modes = CFRunLoopCopyAllModes(loop);
    CFRange all = {0, CFArrayGetCount(modes)};
    EXPECT(CFArrayContainsValue(modes, all, mode) && CFArrayContainsValue(modes, all, kCFRunLoopDefaultMode));
    EXPECT(!CFArrayContainsValue(modes, all, kCFRunLoopCommonModes));
    CFRelease(modes);
    CFRunLoopRemoveSource(loop, source, kCFRunLoopCommonModes);
    EXPECT(!CFRunLoopContainsSource(loop, source, mode));
    CFRunLoopSourceInvalidate(later);
    EXPECT(!CFRunLoopContainsSource(loop, later, mode));
    CFRelease(source), CFRelease(later);
}

static CFRunLoopRef other;
static void *wakes(void *source) {
    usleep(3000);
    if (source)
        CFRunLoopSourceSignal(source);
    CFRunLoopWakeUp(other);
    return NULL;
}
TEST(woken, "CFRunLoopWakeUp") {
    other = CFRunLoopGetCurrent();
    CFRunLoopSourceRef source = saying("S", 0);
    CFRunLoopAddSource(other, source, MODE);
    watch(MODE);
    pthread_t thread;
    pthread_create(&thread, NULL, wakes, source);
    EXPECT_INT(CFRunLoopRunInMode(MODE, 1, true), kCFRunLoopRunHandledSource);
    pthread_join(thread, NULL);
    EXPECT_CSTR(settled(), "EtswatsSX");
    /* Woken for nothing, it goes on. */
    trace[0] = 0;
    pthread_create(&thread, NULL, wakes, NULL);
    EXPECT_INT(CFRunLoopRunInMode(MODE, 0.01, true), kCFRunLoopRunTimedOut);
    pthread_join(thread, NULL);
    EXPECT(strncmp(trace, "Etswatswa", 9) == 0);
    CFRunLoopSourceInvalidate(source);
    CFRelease(source);
}

static char scheduled[64];
static void on_schedule(void *info, CFRunLoopRef loop, CFStringRef mode) {
    (void)info;
    EXPECT_PTR(loop, CFRunLoopGetCurrent());
    strcat(scheduled, CFEqual(mode, MODE) ? "+" : "p");
}
static void on_cancel(void *info, CFRunLoopRef loop, CFStringRef mode) { (void)info, (void)loop, (void)mode, strcat(scheduled, "-"); }
TEST(schedule_and_cancel, "CFRunLoopSourceCreate") {
    CFRunLoopRef loop = CFRunLoopGetCurrent();
    CFRunLoopSourceContext context = {.schedule = on_schedule, .cancel = on_cancel}, read = {.version = 0};
    CFRunLoopSourceRef source = CFRunLoopSourceCreate(NULL, 7, &context);
    EXPECT_INT(CFRunLoopSourceGetOrder(source), 7);
    CFRunLoopSourceGetContext(source, &read);
    EXPECT(read.schedule == on_schedule);
    CFRunLoopAddSource(loop, source, MODE);
    CFRunLoopAddSource(loop, source, MODE);
    CFRunLoopAddSource(loop, source, kCFRunLoopDefaultMode);
    EXPECT_CSTR(scheduled, "+p");
    CFRunLoopRemoveSource(loop, source, MODE);
    EXPECT_CSTR(scheduled, "+p-");
    CFRunLoopSourceInvalidate(source);
    EXPECT_CSTR(scheduled, "+p--");
    EXPECT(!CFRunLoopSourceIsValid(source));
    CFRunLoopAddSource(loop, source, MODE);
    EXPECT(!CFRunLoopContainsSource(loop, source, MODE));
    CFRelease(source);
}
