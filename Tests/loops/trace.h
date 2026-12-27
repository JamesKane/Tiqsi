/* SPDX-License-Identifier: BSD-2-Clause */
/* What a loop did, as one line: a letter for each activity, and what the callbacks add. */
#ifndef TRACE_H
#define TRACE_H

#include <CoreFoundation/CoreFoundation.h>
#include <CoreFoundation/CFFileDescriptor.h>
#include <dispatch/dispatch.h>
#include <stdio.h>
#include <string.h>

#include "../Harness/tq.h"

static char trace[1024];

static __attribute__((unused)) void say(const char *what) { strncat(trace, what, sizeof trace - strlen(trace) - 1); }

/* E entry, t before timers, s before sources, w before waiting, a after it, X exit. */
static __attribute__((unused)) const char *letter(CFRunLoopActivity activity) {
    switch (activity) {
        case kCFRunLoopEntry: return "E";
        case kCFRunLoopBeforeTimers: return "t";
        case kCFRunLoopBeforeSources: return "s";
        case kCFRunLoopBeforeWaiting: return "w";
        case kCFRunLoopAfterWaiting: return "a";
        case kCFRunLoopExit: return "X";
        default: return "?";
    }
}

/* A Mac's loop may wake for nothing. So the passes that only wait, "tswa", count as one if one follows another. */
static __attribute__((unused)) const char *settled(void) {
    for (char *twice; (twice = strstr(trace, "tswatswa"));)
        memmove(twice, twice + 4, strlen(twice + 4) + 1);
    return trace;
}

/* One observer at a time. */
static __attribute__((unused)) void watch(CFStringRef mode) {
    static CFRunLoopObserverRef observer;
    if (observer) {
        CFRunLoopObserverInvalidate(observer);
        CFRelease(observer);
    }
    trace[0] = 0;
    observer = CFRunLoopObserverCreateWithHandler(
        NULL, kCFRunLoopAllActivities, true, 0,
        ^(CFRunLoopObserverRef each, CFRunLoopActivity activity) { (void)each, say(letter(activity)); });
    CFRunLoopAddObserver(CFRunLoopGetCurrent(), observer, mode);
}

static __attribute__((unused)) CFRunLoopTimerRef timer_after(double seconds, double interval, CFIndex order, void (^block)(CFRunLoopTimerRef)) {
    return CFRunLoopTimerCreateWithHandler(NULL, CFAbsoluteTimeGetCurrent() + seconds, interval, 0, order, block);
}

/* The info of a source is what it says. */
static __attribute__((unused)) void say_info(void *info) { say(info); }
static __attribute__((unused)) CFRunLoopSourceRef saying(const char *what, CFIndex order) {
    CFRunLoopSourceContext context = {0, (void *)(uintptr_t)what, NULL, NULL, NULL, NULL, NULL, NULL, NULL, say_info};
    return CFRunLoopSourceCreate(NULL, order, &context);
}
#endif
