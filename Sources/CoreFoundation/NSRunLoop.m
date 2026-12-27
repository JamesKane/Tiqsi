/* SPDX-License-Identifier: BSD-2-Clause */
/* NSRunLoop, and what is performed on a loop's thread or later (docs/lld/run-loop.md §1, §6). */
#import <Foundation/NSArray.h>
#import <Foundation/NSException.h>
#import <Foundation/NSRunLoop.h>
#import <Foundation/NSString.h>
#import <Foundation/NSTimer.h>

#include <objc/message.h>
#include <stdlib.h>

#include "TqRunLoop.h"
#include "TqRuntime.h"

const NSRunLoopMode NSDefaultRunLoopMode = @"kCFRunLoopDefaultMode";
const NSRunLoopMode NSRunLoopCommonModes = @"kCFRunLoopCommonModes";

@implementation NSRunLoop
+ (NSRunLoop *)currentRunLoop { return (NSRunLoop *)CFRunLoopGetCurrent(); }
+ (NSRunLoop *)mainRunLoop { return (NSRunLoop *)CFRunLoopGetMain(); }
- (CFRunLoopRef)getCFRunLoop { return (CFRunLoopRef)(void *)self; }
- (NSRunLoopMode)currentMode { return [(NSString *)CFRunLoopCopyCurrentMode([self getCFRunLoop]) autorelease]; }
- (void)addTimer:(NSTimer *)timer forMode:(NSRunLoopMode)mode {
    CFRunLoopAddTimer([self getCFRunLoop], (CFRunLoopTimerRef)timer, (CFStringRef)mode);
}

static double until(NSDate *date) { return date ? [date timeIntervalSinceReferenceDate] - CFAbsoluteTimeGetCurrent() : 0; }

- (NSDate *)limitDateForMode:(NSRunLoopMode)mode {
    if (CFRunLoopRunInMode((CFStringRef)mode, 0, false) == kCFRunLoopRunFinished)
        return nil;
    CFAbsoluteTime next = CFRunLoopGetNextTimerFireDate([self getCFRunLoop], (CFStringRef)mode);
    return next == 0 ? [NSDate distantFuture] : [NSDate dateWithTimeIntervalSinceReferenceDate:next];
}
- (void)acceptInputForMode:(NSRunLoopMode)mode beforeDate:(NSDate *)date { CFRunLoopRunInMode((CFStringRef)mode, until(date), true); }
- (BOOL)runMode:(NSRunLoopMode)mode beforeDate:(NSDate *)date {
    return CFRunLoopRunInMode((CFStringRef)mode, until(date), true) != kCFRunLoopRunFinished;
}
- (void)runUntilDate:(NSDate *)date {
    while ([self runMode:NSDefaultRunLoopMode beforeDate:date] && until(date) > 0)
        ;
}
- (void)run { [self runUntilDate:[NSDate distantFuture]]; }
- (void)performInModes:(NSArray *)modes block:(void (^)(void))block {
    CFRunLoopPerformBlock([self getCFRunLoop], (CFTypeRef)modes, block);
    CFRunLoopWakeUp([self getCFRunLoop]);
}
- (void)performBlock:(void (^)(void))block { [self performInModes:@[NSDefaultRunLoopMode] block:block]; }
@end

/* ---- The list of performs */

typedef struct {
    pthread_mutex_t lock;
    pthread_cond_t changed;
    int holders;
    enum { TqGoesOn, TqDone, TqNever } state;
} TqReceipt;

@interface TqPerform : NSObject {
@public
    id target, argument;
    SEL selector;
    NSUInteger order;
    NSArray *modes;
    TqReceipt *receipt; /* if someone waits */
}
@end

static void answer(TqReceipt *receipt, int state) {
    pthread_mutex_lock(&receipt->lock);
    if (receipt->state == TqGoesOn)
        receipt->state = state;
    pthread_cond_broadcast(&receipt->changed);
    pthread_mutex_unlock(&receipt->lock);
}
static void drop(TqReceipt *receipt) {
    if (__atomic_sub_fetch(&receipt->holders, 1, __ATOMIC_ACQ_REL))
        return;
    pthread_mutex_destroy(&receipt->lock);
    pthread_cond_destroy(&receipt->changed);
    free(receipt);
}

@implementation TqPerform
- (void)dealloc {
    if (receipt) {
        answer(receipt, TqNever);
        drop(receipt);
    }
    [target release];
    [argument release];
    [modes release];
    [super dealloc];
}
@end

static void finished(TqPerform **each) {
    if ((*each)->receipt)
        answer((*each)->receipt, TqDone);
    [*each release];
}
static void call_perform(TqPerform *taken) {
    __attribute__((cleanup(finished))) TqPerform *each = taken;
    TQ_SEND(void, id)(each->target, each->selector, each->argument);
}

/* The names are strings of ours, so to compare them under the lock calls nothing of the program's. */
static bool is_for(TqPerform *each, const TqMode *mode) {
    for (CFIndex i = 0; i < CFArrayGetCount((CFArrayRef)each->modes); i++) {
        CFStringRef name = CFArrayGetValueAtIndex((CFArrayRef)each->modes, i);
        if (CFEqual(name, mode->name) || (mode->common && CFEqual(name, kCFRunLoopCommonModes)))
            return true;
    }
    return false;
}

/* All that are there now for the mode. If one throws, the rest are called next time. */
static void perform_all(void *info) {
    CFRunLoopRef loop = info;
    TqLoopsLock();
    size_t left = loop->performs.count;
    TqLoopsUnlock();
    while (left--) {
        TqPerform *each = nil;
        TqLoopsLock();
        const TqMode *mode = loop->run ? loop->run->mode : NULL;
        bool more = false;
        for (size_t i = 0; mode && i < loop->performs.count; i++) {
            TqPerform *next = loop->performs.items[i];
            if (!is_for(next, mode))
                continue;
            if (each) {
                more = true;
                break;
            }
            each = next;
        }
        if (each)
            TqListRemove(&loop->performs, each);
        CFRunLoopSourceRef source = more ? (CFRunLoopSourceRef)(uintptr_t)CFRetain(loop->performer) : NULL;
        TqLoopsUnlock();
        if (source) {
            CFRunLoopSourceSignal(source);
            CFRelease(source);
        }
        if (!each)
            return;
        call_perform(each);
    }
}

static CFRunLoopSourceRef performer_of(CFRunLoopRef loop) {
    TqLoopsLock();
    CFRunLoopSourceRef source = loop->performer;
    TqLoopsUnlock();
    if (source)
        return source;
    CFRunLoopSourceContext context = {.info = loop, .perform = perform_all}; /* the loop holds the source */
    source = CFRunLoopSourceCreate(NULL, 0, &context);
    TqLoopsLock();
    if (!loop->performer) {
        loop->performer = source;
        source = NULL;
    }
    CFRunLoopSourceRef result = loop->performer;
    TqLoopsUnlock();
    if (source)
        CFRelease(source);
    return result;
}

void TqRunLoopPerform(CFRunLoopRef loop, id target, SEL selector, id argument, unsigned long order, CFArrayRef modes, bool wait) {
    TqPerform *each = [[TqPerform alloc] init];
    each->target = [target retain];
    each->argument = [argument retain];
    each->selector = selector;
    each->order = order;
    NSMutableArray *names = [[NSMutableArray alloc] init];
    for (CFIndex i = 0; i < CFArrayGetCount(modes); i++) {
        CFStringRef name = CFStringCreateCopy(NULL, CFArrayGetValueAtIndex(modes, i));
        [names addObject:(id)name];
        CFRelease(name);
    }
    each->modes = names;
    TqReceipt *receipt = NULL;
    if (wait) {
        if (!(receipt = calloc(1, sizeof *receipt)))
            TqFail("no memory for a perform");
        pthread_mutex_init(&receipt->lock, NULL);
        pthread_cond_init(&receipt->changed, NULL);
        receipt->holders = 2;
        each->receipt = receipt;
    }
    CFRunLoopSourceRef source = performer_of(loop);
    for (NSString *name in names)
        CFRunLoopAddSource(loop, source, (CFStringRef)name);

    TqLoopsLock();
    bool ended = loop->ended;
    size_t place = loop->performs.count;
    while (place && ((TqPerform *)loop->performs.items[place - 1])->order > order)
        place--;
    if (!ended)
        TqListInsert(&loop->performs, place, each);
    TqLoopsUnlock();
    if (ended)
        [each release];
    CFRunLoopSourceSignal(source);
    CFRunLoopWakeUp(loop);
    if (!receipt)
        return;
    pthread_mutex_lock(&receipt->lock);
    while (receipt->state == TqGoesOn)
        pthread_cond_wait(&receipt->changed, &receipt->lock);
    bool never = receipt->state == TqNever;
    pthread_mutex_unlock(&receipt->lock);
    drop(receipt);
    if (never)
        TqRaise((CFStringRef)NSDestinationInvalidException, "*** -[%s performSelector:onThread:withObject:waitUntilDone:modes:]: "
                "target thread exited while waiting for the perform", object_getClassName(target));
}

static void take_performs(CFRunLoopRef loop, bool (^wanted)(TqPerform *)) {
    /* Equality is the program's, so it is asked without the lock. */
    NSMutableArray *all = [NSMutableArray array];
    TqLoopsLock();
    for (size_t i = 0; i < loop->performs.count; i++)
        [all addObject:(id)loop->performs.items[i]];
    TqLoopsUnlock();
    for (TqPerform *each in all) {
        if (!wanted(each))
            continue;
        TqLoopsLock();
        bool taken = TqListRemove(&loop->performs, each);
        TqLoopsUnlock();
        if (taken)
            [each release];
    }
}
void TqRunLoopEndPerforms(CFRunLoopRef loop) {
    for (;;) {
        TqLoopsLock();
        TqPerform *each = loop->performs.count ? loop->performs.items[0] : nil;
        if (each)
            TqListRemove(&loop->performs, each);
        CFRunLoopSourceRef source = each ? NULL : loop->performer;
        if (!each) {
            loop->performer = NULL;
            free(loop->performs.items);
            loop->performs = (TqList){0};
        }
        TqLoopsUnlock();
        [each release];
        if (!each) {
            if (source)
                CFRelease(source);
            return;
        }
    }
}

@implementation NSRunLoop (NSOrderedPerform)
- (void)performSelector:(SEL)selector target:(id)target argument:(id)argument order:(NSUInteger)order modes:(NSArray *)modes {
    TqRunLoopPerform([self getCFRunLoop], target, selector, argument, order, (CFArrayRef)modes, false);
}
- (void)cancelPerformSelector:(SEL)selector target:(id)target argument:(id)argument {
    take_performs([self getCFRunLoop], ^bool(TqPerform *each) {
        return each->target == target && sel_isEqual(each->selector, selector) && (each->argument == argument || [each->argument isEqual:argument]);
    });
}
- (void)cancelPerformSelectorsWithTarget:(id)target {
    take_performs([self getCFRunLoop], ^bool(TqPerform *each) { return each->target == target; });
}
@end

/* ---- After a delay */

static const void *retain_info(const void *info) { return [(id)info retain]; }
static void release_info(const void *info) { [(id)info release]; }
static void perform_later(CFRunLoopTimerRef timer, void *info) {
    (void)timer;
    TqPerform *each = [[(id)info retain] autorelease];
    TQ_SEND(void, id)(each->target, each->selector, each->argument);
}

static void cancel(id target, bool (^wanted)(TqPerform *)) {
    CFRunLoopRef loop = CFRunLoopGetCurrent();
    NSMutableArray *timers = [NSMutableArray array];
    TqLoopsLock();
    for (size_t i = 0; i < loop->modes.count; i++) {
        const TqMode *mode = loop->modes.items[i];
        for (size_t j = 0; j < mode->timers.count; j++) {
            CFRunLoopTimerRef timer = mode->timers.items[j];
            if (timer->callout == perform_later && timer->item.valid && ((TqPerform *)timer->context.info)->target == target)
                [timers addObject:(id)timer];
        }
    }
    TqLoopsUnlock();
    for (NSTimer *each in timers) {
        CFRunLoopTimerRef timer = (CFRunLoopTimerRef)each;
        TqLoopsLock();
        TqPerform *info = [(id)timer->context.info retain];
        TqLoopsUnlock();
        if (info && wanted(info))
            CFRunLoopTimerInvalidate(timer);
        [info release];
    }
}

@implementation NSObject (NSDelayedPerforming)
- (void)performSelector:(SEL)selector withObject:(id)argument afterDelay:(NSTimeInterval)delay inModes:(NSArray *)modes {
    if (![modes count])
        return;
    TqPerform *each = [[TqPerform alloc] init];
    each->target = [self retain];
    each->argument = [argument retain];
    each->selector = selector;
    CFRunLoopTimerContext context = {0, each, retain_info, release_info, NULL};
    CFRunLoopTimerRef timer = TqTimerCreate(NULL, CFAbsoluteTimeGetCurrent() + (delay > 0 ? delay : 0), 0, 0, perform_later, &context);
    [each release];
    for (NSString *name in modes)
        CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, (CFStringRef)name);
    CFRelease(timer);
}
- (void)performSelector:(SEL)selector withObject:(id)argument afterDelay:(NSTimeInterval)delay {
    [self performSelector:selector withObject:argument afterDelay:delay inModes:@[NSDefaultRunLoopMode]];
}
+ (void)cancelPreviousPerformRequestsWithTarget:(id)target selector:(SEL)selector object:(id)argument {
    [[target retain] autorelease]; /* the timer may hold the last reference */
    cancel(target, ^bool(TqPerform *each) {
        return sel_isEqual(each->selector, selector) && (each->argument == argument || [each->argument isEqual:argument]);
    });
}
+ (void)cancelPreviousPerformRequestsWithTarget:(id)target {
    [[target retain] autorelease];
    cancel(target, ^bool(TqPerform *each) { return each->target == target; });
}
@end
