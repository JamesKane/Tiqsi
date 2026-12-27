/* SPDX-License-Identifier: BSD-2-Clause */
/* NSTimer, which is CFRunLoopTimer (docs/lld/run-loop.md §4). */
#import <Foundation/NSInvocation.h>
#import <Foundation/NSRunLoop.h>
#import <Foundation/NSString.h>
#import <Foundation/NSTimer.h>

#include <objc/message.h>
#include <stdlib.h>

#include "TqRunLoop.h"
#include "TqRuntime.h"
#include "TqUncounted.h"

@interface TqTimer : NSTimer
@end
@interface TqTimerPlaceholder : NSTimer
@end

static inline CFRunLoopTimerRef cf(NSTimer *timer) { return (CFRunLoopTimerRef)(void *)timer; }

CFRunLoopTimerRef TqTimerCreate(CFAllocatorRef allocator, CFAbsoluteTime date, CFTimeInterval interval, CFIndex order,
                                CFRunLoopTimerCallBack callout, const CFRunLoopTimerContext *context) {
    CFRunLoopTimerRef timer = TqCreate(allocator, [TqTimer class], TqTypeRunLoopTimer, sizeof *timer);
    if (!timer)
        return NULL;
    timer->item.order = order;
    timer->item.valid = true;
    timer->date = date;
    timer->due = TqDueAt(date);
    timer->interval = interval > 0 ? interval : 0;
    timer->callout = callout;
    TqContextTake(&timer->context, context);
    return timer;
}

/* What a timer of a target holds. */
@interface TqTimerTarget : NSObject {
@public
    id target;
    SEL selector;
    id info;
}
@end
@implementation TqTimerTarget
- (void)dealloc {
    [target release];
    [info release];
    [super dealloc];
}
@end

static const void *retain_info(const void *info) { return [(id)info retain]; }
static void release_info(const void *info) { [(id)info release]; }
static void call_target(CFRunLoopTimerRef timer, void *info) {
    TqTimerTarget *held = [[(id)info retain] autorelease]; /* the call may invalidate the timer */
    TQ_SEND(void, id)(held->target, held->selector, (id)timer);
}
static const void *copy_block(const void *block) { return [(id)block copy]; }
static void call_block(CFRunLoopTimerRef timer, void *info) {
    void (^block)(NSTimer *) = [[(id)info retain] autorelease];
    block((NSTimer *)(void *)timer);
}

static NSTimer *make(NSDate *date, NSTimeInterval interval, BOOL repeats, CFRunLoopTimerCallBack callout, id info, bool block) {
    CFRunLoopTimerContext context = {0, info, block ? copy_block : retain_info, release_info, NULL};
    double kept = !repeats ? 0 : interval < 0.0001 ? 0.0001 : interval;
    double when = date ? [date timeIntervalSinceReferenceDate] : CFAbsoluteTimeGetCurrent() + (interval < 0.0001 ? 0.0001 : interval);
    return (NSTimer *)(void *)TqTimerCreate(NULL, when, kept, 0, callout, &context);
}
static NSTimer *make_for_target(NSDate *date, NSTimeInterval interval, id target, SEL selector, id info, BOOL repeats) {
    TqTimerTarget *held = [[TqTimerTarget alloc] init];
    held->target = [target retain];
    held->selector = selector;
    held->info = [info retain];
    NSTimer *timer = make(date, interval, repeats, call_target, held, false);
    [held release];
    return timer;
}
static NSTimer *scheduled(NSTimer *timer) {
    CFRunLoopAddTimer(CFRunLoopGetCurrent(), cf(timer), kCFRunLoopDefaultMode);
    return [timer autorelease];
}

TQ_DECLARE_CLASS(TqTimerPlaceholder);
static const TqInstance placeholder = {TQ_CLASS_ADDRESS(TqTimerPlaceholder), TqTypeRunLoopTimer};

@implementation NSTimer
@dynamic fireDate, tolerance, timeInterval, valid, userInfo;
+ (instancetype)allocWithZone:(NSZone *)zone {
    return self == [NSTimer class] ? (id)&placeholder : [super allocWithZone:zone];
}
- (CFTypeID)tq_typeID { return TqTypeRunLoopTimer; }
+ (NSTimer *)timerWithTimeInterval:(NSTimeInterval)interval invocation:(NSInvocation *)invocation repeats:(BOOL)repeats {
    [invocation retainArguments];
    return [self timerWithTimeInterval:interval target:invocation selector:@selector(invoke) userInfo:nil repeats:repeats];
}
+ (NSTimer *)scheduledTimerWithTimeInterval:(NSTimeInterval)interval invocation:(NSInvocation *)invocation repeats:(BOOL)repeats {
    [invocation retainArguments];
    return [self scheduledTimerWithTimeInterval:interval target:invocation selector:@selector(invoke) userInfo:nil repeats:repeats];
}
+ (NSTimer *)timerWithTimeInterval:(NSTimeInterval)interval target:(id)target selector:(SEL)selector userInfo:(id)info repeats:(BOOL)repeats {
    return [make_for_target(nil, interval, target, selector, info, repeats) autorelease];
}
+ (NSTimer *)scheduledTimerWithTimeInterval:(NSTimeInterval)interval target:(id)target selector:(SEL)selector userInfo:(id)info repeats:(BOOL)repeats {
    return scheduled(make_for_target(nil, interval, target, selector, info, repeats));
}
+ (NSTimer *)timerWithTimeInterval:(NSTimeInterval)interval repeats:(BOOL)repeats block:(void (^)(NSTimer *))block {
    return [make(nil, interval, repeats, call_block, (id)block, true) autorelease];
}
+ (NSTimer *)scheduledTimerWithTimeInterval:(NSTimeInterval)interval repeats:(BOOL)repeats block:(void (^)(NSTimer *))block {
    return scheduled(make(nil, interval, repeats, call_block, (id)block, true));
}
#define ABSTRACT                                                                                    \
    TqRaise(TqInvalidArgument, "*** initialization method -%s cannot be sent to an abstract object of class %s: " \
            "Create a concrete instance!", sel_getName(_cmd), object_getClassName(self))
- (instancetype)init { ABSTRACT; }
- (instancetype)initWithFireDate:(NSDate *)date interval:(NSTimeInterval)interval target:(id)target selector:(SEL)selector
                        userInfo:(id)info repeats:(BOOL)repeats {
    (void)date, (void)interval, (void)target, (void)selector, (void)info, (void)repeats;
    ABSTRACT;
}
- (instancetype)initWithFireDate:(NSDate *)date interval:(NSTimeInterval)interval repeats:(BOOL)repeats block:(void (^)(NSTimer *))block {
    (void)date, (void)interval, (void)repeats, (void)block;
    ABSTRACT;
}
- (void)fire { }
- (void)invalidate { }
@end

@implementation TqTimerPlaceholder
TQ_NEVER_COUNTED
- (instancetype)initWithFireDate:(NSDate *)date interval:(NSTimeInterval)interval target:(id)target selector:(SEL)selector
                        userInfo:(id)info repeats:(BOOL)repeats {
    return (id)make_for_target(date, interval, target, selector, info, repeats);
}
- (instancetype)initWithFireDate:(NSDate *)date interval:(NSTimeInterval)interval repeats:(BOOL)repeats block:(void (^)(NSTimer *))block {
    return (id)make(date, interval, repeats, call_block, (id)block, true);
}
@end

@implementation TqTimer
- (void)dealloc {
    TqContextEnd(&cf(self)->context);
    free(cf(self)->item.loops.items);
    TqDestroy(self);
    return;
    [super dealloc]; /* not reached: TqDestroy has ended the object */
}
/* Its next date stays, if it repeats. */
- (void)fire {
    CFRunLoopTimerRef me = cf(self);
    if (!CFRunLoopTimerIsValid(me))
        return;
    [[self retain] autorelease];
    me->callout(me, me->context.info);
    if (me->interval <= 0)
        CFRunLoopTimerInvalidate(me);
}
- (void)invalidate { CFRunLoopTimerInvalidate(cf(self)); }
- (BOOL)isValid { return CFRunLoopTimerIsValid(cf(self)); }
- (NSDate *)fireDate { return [NSDate dateWithTimeIntervalSinceReferenceDate:CFRunLoopTimerGetNextFireDate(cf(self))]; }
- (void)setFireDate:(NSDate *)date { CFRunLoopTimerSetNextFireDate(cf(self), [date timeIntervalSinceReferenceDate]); }
- (NSTimeInterval)timeInterval { return cf(self)->interval; }
- (NSTimeInterval)tolerance { return cf(self)->tolerance; }
- (void)setTolerance:(NSTimeInterval)tolerance { CFRunLoopTimerSetTolerance(cf(self), tolerance); }
- (id)userInfo {
    TqLoopsLock();
    TqTimerTarget *held = cf(self)->callout == call_target ? (TqTimerTarget *)cf(self)->context.info : nil;
    id info = [held ? held->info : nil retain];
    TqLoopsUnlock();
    return [info autorelease];
}
- (NSString *)description { return [NSString stringWithFormat:@"<NSTimer: %p>", (void *)self]; }
@end
