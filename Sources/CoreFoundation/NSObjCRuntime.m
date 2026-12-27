/* SPDX-License-Identifier: BSD-2-Clause */
#import <Foundation/NSRange.h>
#import <Foundation/NSString.h>

#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#ifdef __FreeBSD__
#include <pthread_np.h>
#endif
#ifdef __linux__
#include <errno.h>
#include <sys/syscall.h>
#define getprogname() program_invocation_short_name
#endif

#include "TqInternal.h"
#include "TqRuntime.h"

NSString *NSStringFromSelector(SEL selector) { return selector ? [NSString stringWithUTF8String:sel_getName(selector)] : nil; }
NSString *NSStringFromClass(Class class) { return class ? [NSString stringWithUTF8String:class_getName(class)] : nil; }
NSString *NSStringFromProtocol(Protocol *protocol) {
    return protocol ? [NSString stringWithUTF8String:protocol_getName(protocol)] : nil;
}
SEL NSSelectorFromString(NSString *name) { return name ? sel_registerName([name UTF8String]) : NULL; }
Class NSClassFromString(NSString *name) { return name ? objc_getClass([name UTF8String]) : Nil; }
Protocol *NSProtocolFromString(NSString *name) { return name ? objc_getProtocol([name UTF8String]) : nil; }

/* ---- NSRange */

NSRange NSUnionRange(NSRange a, NSRange b) {
    NSUInteger start = a.location < b.location ? a.location : b.location;
    NSUInteger end = NSMaxRange(a) > NSMaxRange(b) ? NSMaxRange(a) : NSMaxRange(b);
    return NSMakeRange(start, end - start);
}

NSRange NSIntersectionRange(NSRange a, NSRange b) {
    NSUInteger start = a.location > b.location ? a.location : b.location;
    NSUInteger end = NSMaxRange(a) < NSMaxRange(b) ? NSMaxRange(a) : NSMaxRange(b);
    return start < end ? NSMakeRange(start, end - start) : NSMakeRange(0, 0);
}

NSString *NSStringFromRange(NSRange range) {
    return [NSString stringWithFormat:@"{%lu, %lu}", range.location, range.length];
}

/* The first two rows of digits. */
NSRange NSRangeFromString(NSString *text) {
    NSUInteger numbers[2] = {0, 0};
    const char *at = [text UTF8String];
    for (int i = 0; at && i < 2; i++) {
        at += strcspn(at, "0123456789");
        char *end;
        numbers[i] = *at ? strtoul(at, &end, 10) : 0;
        at = *at ? end : at;
    }
    return NSMakeRange(numbers[0], numbers[1]);
}

/* ---- NSLog (docs/lld/format-strings.md §7) */

static unsigned long long thread_number(void) {
#if defined(__APPLE__)
    uint64_t number;
    pthread_threadid_np(NULL, &number);
    return number;
#elif defined(__FreeBSD__)
    return (unsigned long long)pthread_getthreadid_np();
#else
    return (unsigned long long)syscall(SYS_gettid);
#endif
}

void NSLogv(NSString *format, va_list arguments) {
    @autoreleasepool {
        NSString *text = [[[NSString alloc] initWithFormat:format arguments:arguments] autorelease];
        const char *bytes = [text UTF8String];
        size_t length = bytes ? strlen(bytes) : 0;
        if (!length)
            return;
        struct timespec now;
        struct tm local;
        clock_gettime(CLOCK_REALTIME, &now);
        localtime_r(&now.tv_sec, &local);
        char head[256];
        size_t head_length = strftime(head, sizeof head, "%Y-%m-%d %H:%M:%S", &local);
        head_length += (size_t)snprintf(head + head_length, sizeof head - head_length, ".%03ld %.128s[%d:%llu] ",
                                        now.tv_nsec / 1000000, getprogname(), (int)getpid(), thread_number());
        char *line = malloc(head_length + length + 1);
        if (!line)
            return;
        memcpy(line, head, head_length);
        memcpy(line + head_length, bytes, length);
        size_t all = head_length + length;
        if (line[all - 1] != '\n')
            line[all++] = '\n';
        for (size_t done = 0; done < all;) {
            ssize_t written = write(STDERR_FILENO, line + done, all - done);
            if (written <= 0)
                break;
            done += (size_t)written;
        }
        free(line);
    }
}

void NSLog(NSString *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    NSLogv(format, arguments);
    va_end(arguments);
}
