/* SPDX-License-Identifier: BSD-2-Clause */
/* NSThread (docs/designs/run-loop.md §8, docs/lld/run-loop.md §5). */
#import <Foundation/NSArray.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSException.h>
#import <Foundation/NSRunLoop.h>
#import <Foundation/NSString.h>
#import <Foundation/NSThread.h>
#import <Foundation/NSValue.h>

#include <dlfcn.h>
#include <errno.h>
#include <math.h>
#include <objc/message.h>
#include <pthread.h>
#include <sched.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <unwind.h>
#ifdef __FreeBSD__
#include <pthread_np.h>
#endif
#ifdef __APPLE__
#include <pthread/qos.h>
#endif

#include "TqRunLoop.h"
#include "TqRuntime.h"

NSNotificationName const NSWillBecomeMultiThreadedNotification = @"NSWillBecomeMultiThreadedNotification";
NSNotificationName const NSDidBecomeSingleThreadedNotification = @"NSDidBecomeSingleThreadedNotification";
NSNotificationName const NSThreadWillExitNotification = @"NSThreadWillExitNotification";

typedef struct {
    pthread_mutex_t lock;
    enum { TqNew, TqStarted, TqRuns, TqFinished } stage;
    bool cancelled, is_main;
    unsigned long number;
    size_t stack_size;
    double priority;
    NSQualityOfService quality;
    NSString *name;
    NSMutableDictionary *dictionary;
    CFRunLoopRef loop;
    id target, argument;
    SEL selector;
    void (^block)(void);
} TqThread;

static pthread_key_t current;
static NSThread *main_thread;
static unsigned long numbers;
static bool many; /* a thread was started */

#define STATE(THREAD) ((TqThread *)(THREAD)->_state)

@interface NSThread (Tq)
- (void)tq_end;
@end
static void thread_ended(void *thread);

static void thread_ended(void *thread) {
    NSThread *me = thread;
    pthread_setspecific(current, me); /* for what is released with it */
    void *pool = objc_autoreleasePoolPush();
    [me tq_end];
    objc_autoreleasePoolPop(pool);
    pthread_setspecific(current, NULL);
    [me release];
}
/* The numbers are the scheduler's: 0.5 is its default, 0 and 1 its ends. */
static bool set_priority(double priority) {
    struct sched_param parameters;
    int policy;
    if (priority < 0 || priority > 1 || isnan(priority) || pthread_getschedparam(pthread_self(), &policy, &parameters))
        return false;
    int least = sched_get_priority_min(policy), most = sched_get_priority_max(policy);
    parameters.sched_priority = least + (int)lround(priority * (most - least));
    return pthread_setschedparam(pthread_self(), policy, &parameters) == 0;
}
static double get_priority(void) {
    struct sched_param parameters;
    int policy;
    if (pthread_getschedparam(pthread_self(), &policy, &parameters))
        return 0.5;
    int least = sched_get_priority_min(policy), most = sched_get_priority_max(policy);
    return most == least ? 0.5 : (double)(parameters.sched_priority - least) / (most - least);
}

static void set_system_name(NSString *name) {
    const char *text = [name UTF8String];
#if defined(__APPLE__)
    pthread_setname_np(text ? text : "");
#elif defined(__FreeBSD__)
    pthread_set_name_np(pthread_self(), text ? text : "");
#else
    char cut[16];
    snprintf(cut, sizeof cut, "%s", text ? text : "");
    pthread_setname_np(pthread_self(), cut);
#endif
}

typedef struct {
    void *addresses[128];
    int count, skip;
} TqStack;
static _Unwind_Reason_Code take_frame(struct _Unwind_Context *context, void *into) {
    TqStack *stack = into;
    if (stack->skip) {
        stack->skip--;
        return _URC_NO_REASON;
    }
    void *address = (void *)_Unwind_GetIP(context);
    if (!address || stack->count == 128)
        return _URC_END_OF_STACK;
    stack->addresses[stack->count++] = address;
    return _URC_NO_REASON;
}

@implementation NSThread
@dynamic name, stackSize, threadPriority, qualityOfService;

static void begin(void) {
    pthread_key_create(&current, thread_ended);
    main_thread = [[NSThread alloc] init];
    STATE(main_thread)->is_main = true;
}
static void need_current(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, begin);
}
+ (NSThread *)mainThread {
    need_current();
    return main_thread;
}
+ (NSThread *)currentThread {
    need_current();
    NSThread *me = pthread_getspecific(current);
    if (me)
        return me;
    if (TqIsMainThread())
        return main_thread;
    me = [[NSThread alloc] init];
    STATE(me)->stage = TqRuns;
    STATE(me)->loop = (CFRunLoopRef)(uintptr_t)CFRetain(CFRunLoopGetCurrent());
    pthread_setspecific(current, me);
    return me;
}
+ (BOOL)isMainThread { return TqIsMainThread(); }
- (BOOL)isMainThread { return STATE(self)->is_main; }
+ (BOOL)isMultiThreaded { return __atomic_load_n(&many, __ATOMIC_ACQUIRE); }

- (instancetype)init {
    if (!(self = [super init]))
        return nil;
    TqThread *state = calloc(1, sizeof *state);
    if (!state)
        TqFail("no memory for a thread");
    _state = state;
    pthread_mutex_init(&state->lock, NULL);
    state->number = __atomic_add_fetch(&numbers, 1, __ATOMIC_RELAXED);
    state->stack_size = 512 * 1024;
    state->priority = 0.5;
    state->quality = NSQualityOfServiceDefault;
    return self;
}
- (instancetype)initWithTarget:(id)target selector:(SEL)selector object:(id)argument {
    if ((self = [self init])) {
        STATE(self)->target = [target retain];
        STATE(self)->selector = selector;
        STATE(self)->argument = [argument retain];
    }
    return self;
}
- (instancetype)initWithBlock:(void (^)(void))block {
    if ((self = [self init]))
        STATE(self)->block = [block copy];
    return self;
}
- (void)dealloc {
    TqThread *state = STATE(self);
    if (state) {
        [state->name release];
        [state->dictionary release];
        [state->target release];
        [state->argument release];
        [state->block release];
        if (state->loop)
            CFRelease(state->loop);
        pthread_mutex_destroy(&state->lock);
        free(state);
    }
    [super dealloc];
}

/* The loop is made before the thread starts, if something is performed on it by then. */
static CFRunLoopRef loop_of(NSThread *thread) {
    TqThread *state = STATE(thread);
    if (state->is_main)
        return CFRunLoopGetMain();
    pthread_mutex_lock(&state->lock);
    if (!state->loop)
        state->loop = TqRunLoopCreate();
    CFRunLoopRef loop = state->loop;
    pthread_mutex_unlock(&state->lock);
    return loop;
}

static void *run(void *thread) {
    NSThread *me = thread; /* the reference is the key's */
    pthread_setspecific(current, me);
    TqThread *state = STATE(me);
    TqRunLoopSetCurrent(loop_of(me));
    void *pool = objc_autoreleasePoolPush();
    if (state->name)
        set_system_name(state->name);
    if (state->priority != 0.5)
        set_priority(state->priority);
    pthread_mutex_lock(&state->lock);
    state->stage = TqRuns;
    bool cancelled = state->cancelled;
    pthread_mutex_unlock(&state->lock);
    if (!cancelled)
        [me main];
    objc_autoreleasePoolPop(pool);
    return NULL;
}

- (void)start {
    TqThread *state = STATE(self);
    pthread_mutex_lock(&state->lock);
    bool may = state->stage == TqNew && !state->is_main;
    if (may)
        state->stage = TqStarted;
    pthread_mutex_unlock(&state->lock);
    if (!may)
        TqRaise(TqInvalidArgument, "*** -[%s start]: attempt to start the thread again", object_getClassName(self));
    if (!__atomic_exchange_n(&many, true, __ATOMIC_ACQ_REL))
        [[NSNotificationCenter defaultCenter] postNotificationName:NSWillBecomeMultiThreadedNotification object:nil];
    need_current();
    pthread_attr_t attributes;
    pthread_attr_init(&attributes);
    pthread_attr_setdetachstate(&attributes, PTHREAD_CREATE_DETACHED);
    pthread_attr_setstacksize(&attributes, state->stack_size);
#ifdef __APPLE__
    if (state->quality != NSQualityOfServiceDefault)
        pthread_attr_set_qos_class_np(&attributes, (qos_class_t)state->quality, 0);
#endif
    pthread_t thread;
    int error = pthread_create(&thread, &attributes, run, [self retain]);
    pthread_attr_destroy(&attributes);
    if (!error)
        return;
    pthread_mutex_lock(&state->lock);
    state->stage = TqNew;
    pthread_mutex_unlock(&state->lock);
    [self release];
    NSLog(@"*** -[%s start]: Thread creation failed with error %d", object_getClassName(self), error);
}
- (void)main {
    TqThread *state = STATE(self);
    if (state->block)
        state->block();
    else if (state->target)
        TQ_SEND(void, id)(state->target, state->selector, state->argument);
}

/* On the thread, when it has left its function or was told to exit. */
- (void)tq_end {
    TqThread *state = STATE(self);
    [[NSNotificationCenter defaultCenter] postNotificationName:NSThreadWillExitNotification object:self];
    pthread_mutex_lock(&state->lock);
    NSMutableDictionary *dictionary = state->dictionary;
    id target = state->target, argument = state->argument;
    void (^block)(void) = state->block;
    state->dictionary = nil;
    state->target = state->argument = nil;
    state->block = nil;
    pthread_mutex_unlock(&state->lock);
    [dictionary release];
    [target release];
    [argument release];
    [block release];
    pthread_mutex_lock(&state->lock);
    state->stage = TqFinished;
    pthread_mutex_unlock(&state->lock);
}

- (void)cancel { __atomic_store_n(&STATE(self)->cancelled, true, __ATOMIC_RELEASE); }
- (BOOL)isCancelled { return __atomic_load_n(&STATE(self)->cancelled, __ATOMIC_ACQUIRE); }
static int stage_of(NSThread *thread) {
    TqThread *state = STATE(thread);
    pthread_mutex_lock(&state->lock);
    int stage = state->is_main ? TqRuns : state->stage;
    pthread_mutex_unlock(&state->lock);
    return stage;
}
- (BOOL)isExecuting { return stage_of(self) == TqRuns; }
- (BOOL)isFinished { return stage_of(self) == TqFinished; }

- (NSMutableDictionary *)threadDictionary {
    TqThread *state = STATE(self);
    pthread_mutex_lock(&state->lock);
    if (!state->dictionary)
        state->dictionary = [[NSMutableDictionary alloc] init];
    NSMutableDictionary *result = [state->dictionary retain];
    pthread_mutex_unlock(&state->lock);
    return [result autorelease];
}
- (NSString *)name {
    TqThread *state = STATE(self);
    pthread_mutex_lock(&state->lock);
    NSString *name = [state->name retain];
    pthread_mutex_unlock(&state->lock);
    return [name autorelease];
}
- (void)setName:(NSString *)name {
    TqThread *state = STATE(self);
    NSString *copy = [name copy];
    pthread_mutex_lock(&state->lock);
    NSString *old = state->name;
    state->name = copy;
    pthread_mutex_unlock(&state->lock);
    [old release];
    if (self == [NSThread currentThread])
        set_system_name(copy);
}
- (NSUInteger)stackSize { return STATE(self)->stack_size; }
- (void)setStackSize:(NSUInteger)size {
    if (size % (size_t)getpagesize() || size <= 16384)
        TqRaise(TqInvalidArgument, "Can't set stack size to %lu (it must be a multiple of the system page size and greater than 16384)",
                (unsigned long)size);
    STATE(self)->stack_size = size;
}
- (double)threadPriority { return self == [NSThread currentThread] ? get_priority() : STATE(self)->priority; }
- (void)setThreadPriority:(double)priority {
    STATE(self)->priority = priority;
    if (self == [NSThread currentThread])
        set_priority(priority);
}
- (NSQualityOfService)qualityOfService { return STATE(self)->quality; }
- (void)setQualityOfService:(NSQualityOfService)quality { STATE(self)->quality = quality; }

- (NSString *)description {
    return [NSString stringWithFormat:@"<%s: %p>{number = %lu, name = %@}", object_getClassName(self), (void *)self, STATE(self)->number,
                                      [self isMainThread] ? @"main" : [self name]];
}

+ (void)detachNewThreadSelector:(SEL)selector toTarget:(id)target withObject:(id)argument {
    NSThread *thread = [[self alloc] initWithTarget:target selector:selector object:argument];
    [thread start];
    [thread release];
}
+ (void)detachNewThreadWithBlock:(void (^)(void))block {
    NSThread *thread = [[self alloc] initWithBlock:block];
    [thread start];
    [thread release];
}
+ (void)sleepForTimeInterval:(NSTimeInterval)time {
    if (!(time > 0))
        return;
    if (time > 1e9)
        time = 1e9;
    struct timespec left = {(time_t)time, (long)((time - floor(time)) * 1e9)};
    while (nanosleep(&left, &left) && errno == EINTR)
        ;
}
+ (void)sleepUntilDate:(NSDate *)date { [self sleepForTimeInterval:[date timeIntervalSinceNow]]; }
+ (void)exit {
    [self currentThread]; /* so that it is told to the notification center */
    pthread_exit(NULL);
}
+ (double)threadPriority { return get_priority(); }
+ (BOOL)setThreadPriority:(double)priority { return set_priority(priority); }

+ (NSArray *)callStackReturnAddresses {
    TqStack stack = {.skip = 1};
    _Unwind_Backtrace(take_frame, &stack);
    NSMutableArray *result = [NSMutableArray array];
    for (int i = 0; i < stack.count; i++)
        [result addObject:[NSNumber numberWithUnsignedLong:(uintptr_t)stack.addresses[i]]];
    return result;
}
+ (NSArray *)callStackSymbols {
    TqStack stack = {.skip = 1};
    _Unwind_Backtrace(take_frame, &stack);
    NSMutableArray *result = [NSMutableArray array];
    for (int i = 0; i < stack.count; i++) {
        Dl_info info;
        const char *name = dladdr(stack.addresses[i], &info) ? info.dli_sname : NULL;
        const char *file = name && info.dli_fname ? strrchr(info.dli_fname, '/') : NULL;
        if (name)
            [result addObject:[NSString stringWithFormat:@"%-3d %-35s 0x%016lx %s + %ld", i, file ? file + 1 : "?",
                                                         (unsigned long)stack.addresses[i], name,
                                                         (long)((char *)stack.addresses[i] - (char *)info.dli_saddr)]];
        else
            [result addObject:[NSString stringWithFormat:@"%-3d %-35s 0x%016lx", i, "?", (unsigned long)stack.addresses[i]]];
    }
    return result;
}
@end

@implementation NSObject (NSThreadPerformAdditions)
- (void)performSelector:(SEL)selector onThread:(NSThread *)thread withObject:(id)argument waitUntilDone:(BOOL)wait modes:(NSArray *)modes {
    if (![modes count])
        return;
    if (wait && thread == [NSThread currentThread]) {
        TQ_SEND(void, id)(self, selector, argument);
        return;
    }
    TqRunLoopPerform(loop_of(thread), self, selector, argument, 0, (CFArrayRef)modes, wait);
}
- (void)performSelector:(SEL)selector onThread:(NSThread *)thread withObject:(id)argument waitUntilDone:(BOOL)wait {
    [self performSelector:selector onThread:thread withObject:argument waitUntilDone:wait modes:@[NSRunLoopCommonModes]];
}
- (void)performSelectorOnMainThread:(SEL)selector withObject:(id)argument waitUntilDone:(BOOL)wait modes:(NSArray *)modes {
    [self performSelector:selector onThread:[NSThread mainThread] withObject:argument waitUntilDone:wait modes:modes];
}
- (void)performSelectorOnMainThread:(SEL)selector withObject:(id)argument waitUntilDone:(BOOL)wait {
    [self performSelectorOnMainThread:selector withObject:argument waitUntilDone:wait modes:@[NSRunLoopCommonModes]];
}
- (void)performSelectorInBackground:(SEL)selector withObject:(id)argument {
    [NSThread detachNewThreadSelector:selector toTarget:self withObject:argument];
}
@end
