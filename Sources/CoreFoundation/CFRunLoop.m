/* SPDX-License-Identifier: BSD-2-Clause */
/* The run loop (docs/lld/run-loop.md). */
#import <Foundation/NSArray.h>
#import <Foundation/NSRunLoop.h>
#import <Foundation/NSString.h>

#include <Block.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#ifdef __FreeBSD__
#include <pthread_np.h>
#endif

#include "TqRunLoop.h"
#include "TqRuntime.h"

const CFRunLoopMode kCFRunLoopDefaultMode = CFSTR("kCFRunLoopDefaultMode");
const CFRunLoopMode kCFRunLoopCommonModes = CFSTR("kCFRunLoopCommonModes");

/* ---- Lists and the lock */

void TqListInsert(TqList *list, size_t index, void *item) {
    if (list->count == list->room) {
        list->room = list->room ? list->room * 2 : 4;
        if (!(list->items = realloc(list->items, list->room * sizeof *list->items)))
            TqFail("no memory for a run loop");
    }
    memmove(list->items + index + 1, list->items + index, (list->count - index) * sizeof *list->items);
    list->items[index] = item;
    list->count++;
}
bool TqListRemove(TqList *list, const void *item) {
    for (size_t i = 0; i < list->count; i++)
        if (list->items[i] == item) {
            list->count--;
            memmove(list->items + i, list->items + i + 1, (list->count - i) * sizeof *list->items);
            return true;
        }
    return false;
}
bool TqListHas(const TqList *list, const void *item) {
    for (size_t i = 0; i < list->count; i++)
        if (list->items[i] == item)
            return true;
    return false;
}

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
void TqLoopsLock(void) { pthread_mutex_lock(&lock); }
void TqLoopsUnlock(void) { pthread_mutex_unlock(&lock); }

/* ---- Items */

void TqContextTake(TqContext *mine, const void *given) {
    if (!given)
        return;
    memcpy(mine, given, sizeof *mine);
    if (mine->info && mine->retain)
        mine->info = (void *)(uintptr_t)mine->retain(mine->info);
}
void TqContextEnd(TqContext *context) {
    void *info = context->info;
    context->info = NULL;
    if (info && context->release)
        context->release(info);
}

struct __CFRunLoopSource {
    TqItem item;
    TqContext context;
    /* version 0 */
    void (*schedule)(void *info, CFRunLoopRef loop, CFRunLoopMode mode);
    void (*cancel)(void *info, CFRunLoopRef loop, CFRunLoopMode mode);
    void (*perform)(void *info);
    bool signalled;
    /* a descriptor */
    int descriptor;
    unsigned interest;
    void (*ready)(void *info, unsigned ready);
    /* version 1 */
    CFRunLoopSourceContext1 one;
    uint32_t port;
};
struct __CFRunLoopObserver {
    TqItem item;
    TqContext context;
    CFOptionFlags activities;
    bool repeats;
    CFRunLoopObserverCallBack callout;
};

static CFTypeID type_of(const TqItem *item) { return item->base.info & 0xFFFF; }
static TqList *list_for(TqMode *mode, const TqItem *item) {
    return type_of(item) == TqTypeRunLoopSource ? &mode->sources : type_of(item) == TqTypeRunLoopTimer ? &mode->timers : &mode->observers;
}

static bool is_common_name(CFStringRef name) { return CFEqual(name, kCFRunLoopCommonModes); }
/* A name that calls nothing of the program's. The caller releases it. */
static CFStringRef own_name(CFStringRef name) { return CFStringCreateCopy(NULL, name); }

static unsigned interest_in(const TqMode *mode, int descriptor) {
    unsigned all = 0;
    for (size_t i = 0; i < mode->sources.count; i++) {
        CFRunLoopSourceRef source = mode->sources.items[i];
        if (source->descriptor == descriptor)
            all |= source->interest;
    }
    return all;
}
#ifdef __APPLE__
static bool waits_for_port(const TqMode *mode, uint32_t port) {
    for (size_t i = 0; i < mode->sources.count; i++)
        if (((CFRunLoopSourceRef)mode->sources.items[i])->port == port)
            return true;
    return false;
}
#endif

/* Where an item stands or would stand in a mode: sources and observers by order, timers by age. */
static bool put_in_mode(TqMode *mode, TqItem *item) {
    TqList *list = list_for(mode, item);
    if (TqListHas(list, item))
        return false;
    size_t index = list->count;
    if (type_of(item) != TqTypeRunLoopTimer)
        while (index && ((TqItem *)list->items[index - 1])->order > item->order)
            index--;
    CFRunLoopSourceRef source = type_of(item) == TqTypeRunLoopSource ? (CFRunLoopSourceRef)item : NULL;
    unsigned before = source && source->descriptor >= 0 ? interest_in(mode, source->descriptor) : 0;
#ifdef __APPLE__
    if (source && source->port && mode->has_set && !waits_for_port(mode, source->port))
        TqWaitSetPort(&mode->set, source->port, true);
#endif
    TqListInsert(list, index, (void *)(uintptr_t)CFRetain(item));
    if (source && source->descriptor >= 0 && mode->has_set)
        TqWaitSetDescriptor(&mode->set, source->descriptor, before, interest_in(mode, source->descriptor));
    return true;
}
/* The caller releases it, without the lock, if this answers true. */
static bool take_from_mode(TqMode *mode, TqItem *item) {
    CFRunLoopSourceRef source = type_of(item) == TqTypeRunLoopSource ? (CFRunLoopSourceRef)item : NULL;
    unsigned before = source && source->descriptor >= 0 ? interest_in(mode, source->descriptor) : 0;
    if (!TqListRemove(list_for(mode, item), item))
        return false;
    if (source && source->descriptor >= 0 && mode->has_set)
        TqWaitSetDescriptor(&mode->set, source->descriptor, before, interest_in(mode, source->descriptor));
#ifdef __APPLE__
    if (source && source->port && mode->has_set && !waits_for_port(mode, source->port))
        TqWaitSetPort(&mode->set, source->port, false);
#endif
    return true;
}

static TqMode *find_mode(CFRunLoopRef loop, CFStringRef name) {
    for (size_t i = 0; i < loop->modes.count; i++) {
        TqMode *mode = loop->modes.items[i];
        if (mode->name == name || CFEqual(mode->name, name))
            return mode;
    }
    return NULL;
}
static TqMode *need_mode(CFRunLoopRef loop, CFStringRef name) {
    TqMode *mode = find_mode(loop, name);
    if (!mode) {
        mode = calloc(1, sizeof *mode);
        if (!mode)
            TqFail("no memory for a run loop");
        mode->name = CFRetain(name);
        TqListInsert(&loop->modes, loop->modes.count, mode);
    }
    return mode;
}

/* The wait that goes on ends, or the next one does not begin. */
static void ring(CFRunLoopRef loop) {
    if (loop->waiting)
        TqWaitSetRing(&loop->waiting->set);
    else if (loop->run)
        loop->rung = true;
}

/* ---- Adding and removing */

/* What is told to a source after the lock is given back. */
typedef struct {
    TqItem *item;
    CFRunLoopRef loop;
    TqList names;  /* retained */
    size_t drops;  /* references to the item to give back */
} TqTold;

static void tell(TqTold *told, bool scheduled) {
    CFRunLoopSourceRef source = type_of(told->item) == TqTypeRunLoopSource ? (CFRunLoopSourceRef)told->item : NULL;
    for (size_t i = 0; i < told->names.count; i++) {
        void (*call)(void *, CFRunLoopRef, CFRunLoopMode) = !source ? NULL : scheduled ? source->schedule : source->cancel;
        if (call)
            call(source->context.info, told->loop, told->names.items[i]);
        CFRelease(told->names.items[i]);
    }
    free(told->names.items);
    while (told->drops--)
        CFRelease(told->item);
}
static void add_name(TqTold *told, const TqMode *mode) {
    TqListInsert(&told->names, told->names.count, (void *)(uintptr_t)CFRetain(mode->name));
}

static void add(CFRunLoopRef loop, TqItem *item, CFStringRef given) {
    TqTold told = {.item = item, .loop = loop};
    if (!loop || !item || !given)
        return;
    CFStringRef name = own_name(given);
    TqLoopsLock();
    bool elsewhere = type_of(item) != TqTypeRunLoopSource && item->loops.count && item->loops.items[0] != loop;
    if (item->valid && !elsewhere && !loop->ended) {
        if (!TqListHas(&item->loops, loop))
            TqListInsert(&item->loops, item->loops.count, loop);
        if (!is_common_name(name)) {
            TqMode *mode = need_mode(loop, name);
            if (put_in_mode(mode, item))
                add_name(&told, mode);
        } else if (!TqListHas(&loop->common, item)) {
            TqListInsert(&loop->common, loop->common.count, (void *)(uintptr_t)CFRetain(item));
            for (size_t i = 0; i < loop->modes.count; i++) {
                TqMode *mode = loop->modes.items[i];
                if (mode->common && put_in_mode(mode, item))
                    add_name(&told, mode);
            }
        }
        if (loop->waiting && type_of(item) == TqTypeRunLoopTimer)
            ring(loop); /* it may be the first one due */
    }
    TqLoopsUnlock();
    CFRelease(name);
    tell(&told, true);
}

/* mode is NULL for every mode. */
static void take(CFRunLoopRef loop, TqItem *item, CFStringRef name, TqTold *told) {
    bool everywhere = !name || is_common_name(name), left = false;
    if (everywhere && TqListRemove(&loop->common, item))
        told->drops++;
    for (size_t i = 0; i < loop->modes.count; i++) {
        TqMode *mode = loop->modes.items[i];
        bool here = !name || (everywhere ? mode->common : CFEqual(mode->name, name));
        if (here && take_from_mode(mode, item)) {
            told->drops++;
            add_name(told, mode);
        }
        left = left || TqListHas(list_for(mode, item), item);
    }
    if (!left && !TqListHas(&loop->common, item))
        TqListRemove(&item->loops, loop);
}
static void remove_item(CFRunLoopRef loop, TqItem *item, CFStringRef given) {
    TqTold told = {.item = item, .loop = loop};
    if (!loop || !item || !given)
        return;
    CFStringRef name = own_name(given);
    TqLoopsLock();
    take(loop, item, name, &told);
    TqLoopsUnlock();
    CFRelease(name);
    tell(&told, false);
}
static bool contains(CFRunLoopRef loop, TqItem *item, CFStringRef given) {
    if (!loop || !item || !given)
        return false;
    CFStringRef name = own_name(given);
    TqLoopsLock();
    TqMode *mode = find_mode(loop, name);
    bool result = is_common_name(name) ? TqListHas(&loop->common, item) : mode && TqListHas(list_for(mode, item), item);
    TqLoopsUnlock();
    CFRelease(name);
    return result;
}

static void invalidate(TqItem *item, TqContext *context) {
    CFRetain(item);
    for (;;) {
        TqTold told = {.item = item};
        TqLoopsLock();
        item->valid = false;
        if (item->loops.count) {
            told.loop = (CFRunLoopRef)(uintptr_t)CFRetain(item->loops.items[item->loops.count - 1]);
            take(told.loop, item, NULL, &told);
        }
        TqLoopsUnlock();
        CFRunLoopRef loop = told.loop;
        if (!loop)
            break;
        tell(&told, false);
        CFRelease(loop);
    }
    TqLoopsLock(); /* so that the context is ended once */
    TqContext mine = *context;
    context->info = NULL;
    TqLoopsUnlock();
    TqContextEnd(&mine);
    CFRelease(item);
}

static bool is_valid(const TqItem *item) {
    TqLoopsLock();
    bool result = item->valid;
    TqLoopsUnlock();
    return result;
}

#define DEALLOC(...)                                                                                \
    - (void)dealloc {                                                                               \
        __VA_ARGS__;                                                                                \
        TqDestroy(self);                                                                            \
        return;                                                                                     \
        [super dealloc]; /* not reached: TqDestroy has ended the object */                          \
    }

static void end_item(TqItem *item, TqContext *context) {
    TqContextEnd(context);
    free(item->loops.items);
}

/* ---- Sources */

@interface TqRunLoopSource : NSObject
@end
@implementation TqRunLoopSource
- (CFTypeID)tq_typeID { return TqTypeRunLoopSource; }
- (NSString *)description {
    CFRunLoopSourceRef me = (CFRunLoopSourceRef)(void *)self;
    return [NSString stringWithFormat:@"<CFRunLoopSource %p [%p]>{signalled = %@, valid = %@, order = %ld}", (void *)self,
                                      (const void *)CFGetAllocator((CFTypeRef)self), me->signalled ? @"Yes" : @"No",
                                      me->item.valid ? @"Yes" : @"No", (long)me->item.order];
}
DEALLOC(end_item((TqItem *)(void *)self, &((CFRunLoopSourceRef)(void *)self)->context))
@end

static CFRunLoopSourceRef make_source(CFAllocatorRef allocator, CFIndex order, const void *context) {
    CFRunLoopSourceRef source = TqCreate(allocator, [TqRunLoopSource class], TqTypeRunLoopSource, sizeof *source);
    if (!source)
        return NULL;
    source->item.order = order;
    source->item.valid = true;
    source->descriptor = -1;
    TqContextTake(&source->context, context);
    return source;
}

CFTypeID CFRunLoopSourceGetTypeID(void) { return TqTypeRunLoopSource; }
CFRunLoopSourceRef CFRunLoopSourceCreate(CFAllocatorRef allocator, CFIndex order, CFRunLoopSourceContext *context) {
    CFRunLoopSourceRef source = make_source(allocator, order, context);
    if (source && context->version == 1) {
        memcpy(&source->one, context, sizeof source->one);
#ifdef __APPLE__
        source->port = source->one.getPort(source->context.info);
#else
        source->descriptor = (int)(intptr_t)source->one.getPort(source->context.info);
        source->interest = TqWaitRead;
#endif
    } else if (source) {
        source->schedule = context->schedule;
        source->cancel = context->cancel;
        source->perform = context->perform;
    }
    return source;
}
CFRunLoopSourceRef TqSourceCreateForDescriptor(CFAllocatorRef allocator, CFIndex order, int descriptor, const CFRunLoopSourceContext *context,
                                               void (*ready)(void *, unsigned)) {
    CFRunLoopSourceRef source = make_source(allocator, order, context);
    if (source) {
        source->descriptor = descriptor;
        source->ready = ready;
        source->cancel = context->cancel;
    }
    return source;
}
void TqSourceSetInterest(CFRunLoopSourceRef source, unsigned interest) {
    TqLoopsLock();
    for (size_t i = 0; i < source->item.loops.count; i++) {
        CFRunLoopRef loop = source->item.loops.items[i];
        for (size_t j = 0; j < loop->modes.count; j++) {
            TqMode *mode = loop->modes.items[j];
            if (!mode->has_set || !TqListHas(&mode->sources, source))
                continue;
            unsigned before = interest_in(mode, source->descriptor), kept = source->interest;
            source->interest = interest;
            TqWaitSetDescriptor(&mode->set, source->descriptor, before, interest_in(mode, source->descriptor));
            source->interest = kept;
        }
    }
    source->interest = interest;
    TqLoopsUnlock();
}

CFIndex CFRunLoopSourceGetOrder(CFRunLoopSourceRef source) { return source->item.order; }
Boolean CFRunLoopSourceIsValid(CFRunLoopSourceRef source) { return is_valid(&source->item); }
void CFRunLoopSourceInvalidate(CFRunLoopSourceRef source) { invalidate(&source->item, &source->context); }
void CFRunLoopSourceGetContext(CFRunLoopSourceRef source, CFRunLoopSourceContext *context) {
    if (source->one.getPort) {
        CFRunLoopSourceContext1 *one = (CFRunLoopSourceContext1 *)(void *)context;
        *one = source->one;
        one->info = source->context.info;
        return;
    }
    memcpy(context, &source->context, sizeof source->context);
    context->equal = NULL;
    context->hash = NULL;
    context->schedule = source->schedule;
    context->cancel = source->cancel;
    context->perform = source->perform;
}
void CFRunLoopSourceSignal(CFRunLoopSourceRef source) {
    TqLoopsLock();
    source->signalled = source->item.valid;
    TqLoopsUnlock();
}
void TqSourceRing(CFRunLoopSourceRef source) {
    TqLoopsLock();
    source->signalled = source->item.valid;
    for (size_t i = 0; i < source->item.loops.count; i++)
        ring(source->item.loops.items[i]);
    TqLoopsUnlock();
}

/* ---- Observers */

@interface TqRunLoopObserver : NSObject
@end
@implementation TqRunLoopObserver
- (CFTypeID)tq_typeID { return TqTypeRunLoopObserver; }
- (NSString *)description {
    CFRunLoopObserverRef me = (CFRunLoopObserverRef)(void *)self;
    return [NSString stringWithFormat:@"<CFRunLoopObserver %p [%p]>{valid = %@, activities = 0x%lx, repeats = %@, order = %ld}",
                                      (void *)self, (const void *)CFGetAllocator((CFTypeRef)self), me->item.valid ? @"Yes" : @"No",
                                      me->activities, me->repeats ? @"Yes" : @"No", (long)me->item.order];
}
DEALLOC(end_item((TqItem *)(void *)self, &((CFRunLoopObserverRef)(void *)self)->context))
@end

CFTypeID CFRunLoopObserverGetTypeID(void) { return TqTypeRunLoopObserver; }
CFRunLoopObserverRef CFRunLoopObserverCreate(CFAllocatorRef allocator, CFOptionFlags activities, Boolean repeats, CFIndex order,
                                             CFRunLoopObserverCallBack callout, CFRunLoopObserverContext *context) {
    CFRunLoopObserverRef observer = TqCreate(allocator, [TqRunLoopObserver class], TqTypeRunLoopObserver, sizeof *observer);
    if (!observer)
        return NULL;
    observer->item.order = order;
    observer->item.valid = true;
    observer->activities = activities;
    observer->repeats = repeats;
    observer->callout = callout;
    TqContextTake(&observer->context, context);
    return observer;
}
static const void *copy_block(const void *block) { return _Block_copy(block); }
static void end_block(const void *block) { _Block_release(block); }
static void call_observer_block(CFRunLoopObserverRef observer, CFRunLoopActivity activity, void *block) {
    ((void (^)(CFRunLoopObserverRef, CFRunLoopActivity))block)(observer, activity);
}
CFRunLoopObserverRef CFRunLoopObserverCreateWithHandler(CFAllocatorRef allocator, CFOptionFlags activities, Boolean repeats, CFIndex order,
                                                        void (^block)(CFRunLoopObserverRef, CFRunLoopActivity)) {
    CFRunLoopObserverContext context = {0, (void *)block, copy_block, end_block, NULL};
    return CFRunLoopObserverCreate(allocator, activities, repeats, order, call_observer_block, &context);
}
CFOptionFlags CFRunLoopObserverGetActivities(CFRunLoopObserverRef observer) { return observer->activities; }
Boolean CFRunLoopObserverDoesRepeat(CFRunLoopObserverRef observer) { return observer->repeats; }
CFIndex CFRunLoopObserverGetOrder(CFRunLoopObserverRef observer) { return observer->item.order; }
void CFRunLoopObserverInvalidate(CFRunLoopObserverRef observer) { invalidate(&observer->item, &observer->context); }
Boolean CFRunLoopObserverIsValid(CFRunLoopObserverRef observer) { return is_valid(&observer->item); }
void CFRunLoopObserverGetContext(CFRunLoopObserverRef observer, CFRunLoopObserverContext *context) {
    memcpy(context, &observer->context, sizeof *context);
}

/* ---- Timers: their class is in NSTimer.m */

uint64_t TqDueAt(CFAbsoluteTime date) {
    double left = date - CFAbsoluteTimeGetCurrent();
    return left <= 0 || isnan(left) ? TqNow() : left >= 1e9 ? TQ_FOREVER : TqNow() + (uint64_t)(left * 1e9);
}
CFRunLoopTimerRef CFRunLoopTimerCreate(CFAllocatorRef allocator, CFAbsoluteTime date, CFTimeInterval interval, CFOptionFlags flags,
                                       CFIndex order, CFRunLoopTimerCallBack callout, CFRunLoopTimerContext *context) {
    (void)flags;
    return TqTimerCreate(allocator, date, interval, order, callout, context);
}
static void call_timer_block(CFRunLoopTimerRef timer, void *block) { ((void (^)(CFRunLoopTimerRef))block)(timer); }
CFRunLoopTimerRef CFRunLoopTimerCreateWithHandler(CFAllocatorRef allocator, CFAbsoluteTime date, CFTimeInterval interval, CFOptionFlags flags,
                                                  CFIndex order, void (^block)(CFRunLoopTimerRef)) {
    CFRunLoopTimerContext context = {0, (void *)block, copy_block, end_block, NULL};
    return CFRunLoopTimerCreate(allocator, date, interval, flags, order, call_timer_block, &context);
}
CFTypeID CFRunLoopTimerGetTypeID(void) { return TqTypeRunLoopTimer; }
CFAbsoluteTime CFRunLoopTimerGetNextFireDate(CFRunLoopTimerRef timer) {
    TqLoopsLock();
    CFAbsoluteTime date = timer->item.valid ? timer->date : 0;
    TqLoopsUnlock();
    return date;
}
void CFRunLoopTimerSetNextFireDate(CFRunLoopTimerRef timer, CFAbsoluteTime date) {
    uint64_t due = TqDueAt(date);
    TqLoopsLock();
    if (timer->item.valid) {
        timer->date = date;
        timer->due = due;
        timer->moved++;
        for (size_t i = 0; i < timer->item.loops.count; i++)
            if (((CFRunLoopRef)timer->item.loops.items[i])->waiting)
                ring(timer->item.loops.items[i]);
    }
    TqLoopsUnlock();
}
CFTimeInterval CFRunLoopTimerGetInterval(CFRunLoopTimerRef timer) { return timer->interval; }
Boolean CFRunLoopTimerDoesRepeat(CFRunLoopTimerRef timer) { return timer->interval > 0; }
CFIndex CFRunLoopTimerGetOrder(CFRunLoopTimerRef timer) { return timer->item.order; }
void CFRunLoopTimerInvalidate(CFRunLoopTimerRef timer) { invalidate(&timer->item, &timer->context); }
Boolean CFRunLoopTimerIsValid(CFRunLoopTimerRef timer) { return is_valid(&timer->item); }
void CFRunLoopTimerGetContext(CFRunLoopTimerRef timer, CFRunLoopTimerContext *context) { memcpy(context, &timer->context, sizeof *context); }
CFTimeInterval CFRunLoopTimerGetTolerance(CFRunLoopTimerRef timer) { return timer->tolerance; }
void CFRunLoopTimerSetTolerance(CFRunLoopTimerRef timer, CFTimeInterval tolerance) {
    TqLoopsLock();
    timer->tolerance = timer->interval > 0 && tolerance > timer->interval / 2 ? timer->interval / 2 : tolerance;
    TqLoopsUnlock();
}
static uint64_t latest(CFRunLoopTimerRef timer) {
    double tolerance = timer->tolerance > 0 ? timer->tolerance * 1e9 : 0;
    return tolerance >= (double)(TQ_FOREVER - timer->due) ? TQ_FOREVER : timer->due + (uint64_t)tolerance;
}

/* ---- Loops */

@implementation NSRunLoop (TqClass)
- (CFTypeID)tq_typeID { return TqTypeRunLoop; }
@end

@interface TqRunLoop : NSRunLoop
@end

typedef struct TqLaterBlock {
    struct TqLaterBlock *next;
    CFTypeRef modes; /* an array of names */
    void (^block)(void);
} TqLaterBlock;

/* Takes everything out of a loop, whose thread has ended or which nothing holds. */
static void empty(CFRunLoopRef loop) {
    for (;;) {
        TqTold told = {.loop = loop};
        TqLoopsLock();
        loop->ended = true;
        for (size_t i = 0; i < loop->modes.count && !told.item; i++) {
            TqMode *mode = loop->modes.items[i];
            TqList *lists[] = {&mode->sources, &mode->observers, &mode->timers};
            for (int j = 0; j < 3; j++)
                if (lists[j]->count)
                    told.item = lists[j]->items[0];
        }
        if (!told.item && loop->common.count)
            told.item = loop->common.items[0];
        if (told.item)
            take(loop, told.item, NULL, &told);
        TqLoopsUnlock();
        if (!told.item)
            break;
        tell(&told, false);
    }
    TqLoopsLock();
    TqLaterBlock *blocks = loop->blocks;
    loop->blocks = NULL;
    TqLoopsUnlock();
    while (blocks) {
        TqLaterBlock *next = blocks->next;
        CFRelease(blocks->modes);
        _Block_release(blocks->block);
        free(blocks);
        blocks = next;
    }
    TqRunLoopEndPerforms(loop);
}

@implementation TqRunLoop
- (void)dealloc {
    CFRunLoopRef me = (CFRunLoopRef)(void *)self;
    empty(me);
    for (size_t i = 0; i < me->modes.count; i++) {
        TqMode *mode = me->modes.items[i];
        CFRelease(mode->name);
        if (mode->has_set)
            TqWaitSetClose(&mode->set);
        free(mode->sources.items), free(mode->observers.items), free(mode->timers.items);
        free(mode);
    }
    free(me->modes.items), free(me->common.items);
    TqDestroy(self);
    return;
    [super dealloc]; /* not reached: TqDestroy has ended the object */
}
- (NSString *)description {
    return [NSString stringWithFormat:@"<CFRunLoop %p [%p]>{wakeup = %@, current mode = %@, modes = %@}", (void *)self,
                                      (const void *)kCFAllocatorSystemDefault, ((CFRunLoopRef)(void *)self)->rung ? @"Yes" : @"No",
                                      [self currentMode], [(NSArray *)CFRunLoopCopyAllModes((CFRunLoopRef)(void *)self) autorelease]];
}
@end

CFRunLoopRef TqRunLoopCreate(void) {
    CFRunLoopRef loop = TqCreate(NULL, [TqRunLoop class], TqTypeRunLoop, sizeof *loop);
    if (!loop)
        TqFail("no memory for a run loop");
    CFRunLoopAddCommonMode(loop, kCFRunLoopDefaultMode);
    return loop;
}

bool TqIsMainThread(void) {
#ifdef __linux__
    return getpid() == gettid();
#else
    return pthread_main_np() == 1;
#endif
}

static CFRunLoopRef main_loop;
static void make_main(void) { main_loop = TqRunLoopCreate(); }
CFRunLoopRef CFRunLoopGetMain(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, make_main);
    return main_loop;
}

static pthread_key_t current;
static void thread_ended(void *loop) {
    empty(loop);
    CFRelease(loop);
}
static void make_key(void) { pthread_key_create(&current, thread_ended); }
static void need_key(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, make_key);
}
void TqRunLoopSetCurrent(CFRunLoopRef loop) {
    need_key();
    pthread_setspecific(current, CFRetain(loop));
}
CFRunLoopRef CFRunLoopGetCurrent(void) {
    need_key();
    CFRunLoopRef loop = pthread_getspecific(current);
    if (loop)
        return loop;
    if (TqIsMainThread())
        return CFRunLoopGetMain();
    loop = TqRunLoopCreate();
    TqRunLoopSetCurrent(loop);
    CFRelease(loop);
    return loop;
}

CFTypeID CFRunLoopGetTypeID(void) { return TqTypeRunLoop; }
CFRunLoopMode CFRunLoopCopyCurrentMode(CFRunLoopRef loop) {
    TqLoopsLock();
    CFStringRef name = loop->run ? CFRetain(loop->run->mode->name) : NULL;
    TqLoopsUnlock();
    return name;
}
CFArrayRef CFRunLoopCopyAllModes(CFRunLoopRef loop) {
    CFMutableArrayRef names = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    TqLoopsLock();
    for (size_t i = 0; i < loop->modes.count; i++)
        CFArrayAppendValue(names, ((TqMode *)loop->modes.items[i])->name);
    TqLoopsUnlock();
    return names;
}
void CFRunLoopAddCommonMode(CFRunLoopRef loop, CFRunLoopMode given) {
    CFStringRef name = own_name(given);
    TqLoopsLock();
    TqMode *mode = is_common_name(name) ? NULL : need_mode(loop, name);
    size_t count = 0;
    TqTold *told = NULL;
    if (mode && !mode->common) {
        mode->common = true;
        if (loop->common.count && !(told = calloc(loop->common.count, sizeof *told)))
            TqFail("no memory for a run loop");
        for (size_t i = 0; i < loop->common.count; i++) {
            TqItem *item = loop->common.items[i];
            if (!put_in_mode(mode, item))
                continue;
            told[count] = (TqTold){.item = (TqItem *)(uintptr_t)CFRetain(item), .loop = loop, .drops = 1};
            add_name(&told[count++], mode);
        }
    }
    TqLoopsUnlock();
    for (size_t i = 0; i < count; i++)
        tell(&told[i], true);
    free(told);
    CFRelease(name);
}
CFAbsoluteTime CFRunLoopGetNextTimerFireDate(CFRunLoopRef loop, CFRunLoopMode given) {
    CFStringRef name = own_name(given);
    TqLoopsLock();
    TqMode *mode = find_mode(loop, name);
    CFRunLoopTimerRef first = NULL;
    for (size_t i = 0; mode && i < mode->timers.count; i++) {
        CFRunLoopTimerRef timer = mode->timers.items[i];
        if (!first || timer->due < first->due)
            first = timer;
    }
    CFAbsoluteTime date = first ? first->date : 0;
    TqLoopsUnlock();
    CFRelease(name);
    return date;
}
Boolean CFRunLoopIsWaiting(CFRunLoopRef loop) {
    TqLoopsLock();
    bool result = loop->sleeps;
    TqLoopsUnlock();
    return result;
}
void CFRunLoopWakeUp(CFRunLoopRef loop) {
    TqLoopsLock();
    ring(loop);
    TqLoopsUnlock();
}
void CFRunLoopStop(CFRunLoopRef loop) {
    TqLoopsLock();
    if (loop->run) {
        loop->run->stopped = true;
        ring(loop);
    }
    TqLoopsUnlock();
}
void CFRunLoopPerformBlock(CFRunLoopRef loop, CFTypeRef given, void (^block)(void)) {
    CFMutableArrayRef modes = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    bool many = CFGetTypeID(given) == CFArrayGetTypeID();
    for (CFIndex i = 0; i < (many ? CFArrayGetCount(given) : 1); i++) {
        CFStringRef name = own_name(many ? CFArrayGetValueAtIndex(given, i) : given);
        CFArrayAppendValue(modes, name);
        CFRelease(name);
    }
    TqLaterBlock *later = calloc(1, sizeof *later);
    if (!later)
        TqFail("no memory for a run loop");
    later->modes = modes;
    later->block = _Block_copy(block);
    TqLoopsLock();
    for (CFIndex i = 0; i < CFArrayGetCount(modes); i++)
        if (!is_common_name(CFArrayGetValueAtIndex(modes, i)))
            need_mode(loop, CFArrayGetValueAtIndex(modes, i));
    TqLaterBlock **last = &loop->blocks;
    while (*last)
        last = &(*last)->next;
    *last = later;
    TqLoopsUnlock();
}

Boolean CFRunLoopContainsSource(CFRunLoopRef loop, CFRunLoopSourceRef source, CFRunLoopMode mode) { return contains(loop, (TqItem *)source, mode); }
void CFRunLoopAddSource(CFRunLoopRef loop, CFRunLoopSourceRef source, CFRunLoopMode mode) { add(loop, (TqItem *)source, mode); }
void CFRunLoopRemoveSource(CFRunLoopRef loop, CFRunLoopSourceRef source, CFRunLoopMode mode) { remove_item(loop, (TqItem *)source, mode); }
Boolean CFRunLoopContainsObserver(CFRunLoopRef loop, CFRunLoopObserverRef observer, CFRunLoopMode mode) { return contains(loop, (TqItem *)observer, mode); }
void CFRunLoopAddObserver(CFRunLoopRef loop, CFRunLoopObserverRef observer, CFRunLoopMode mode) { add(loop, (TqItem *)observer, mode); }
void CFRunLoopRemoveObserver(CFRunLoopRef loop, CFRunLoopObserverRef observer, CFRunLoopMode mode) { remove_item(loop, (TqItem *)observer, mode); }
Boolean CFRunLoopContainsTimer(CFRunLoopRef loop, CFRunLoopTimerRef timer, CFRunLoopMode mode) { return contains(loop, (TqItem *)timer, mode); }
void CFRunLoopAddTimer(CFRunLoopRef loop, CFRunLoopTimerRef timer, CFRunLoopMode mode) { add(loop, (TqItem *)timer, mode); }
void CFRunLoopRemoveTimer(CFRunLoopRef loop, CFRunLoopTimerRef timer, CFRunLoopMode mode) { remove_item(loop, (TqItem *)timer, mode); }

/* ---- A pass (docs/lld/run-loop.md §3) */

/* What is to be called, retained. Ends well also when an exception passes. */
typedef struct {
    TqList items;
    TqItem *now;
} TqCalls;
static void end_calls(TqCalls *calls) {
    if (calls->now) {
        TqLoopsLock();
        calls->now->called = false;
        TqLoopsUnlock();
    }
    for (size_t i = 0; i < calls->items.count; i++)
        CFRelease(calls->items.items[i]);
    free(calls->items.items);
}
#define TQ_CALLS(name) __attribute__((cleanup(end_calls))) TqCalls name = {0}
static void collect(TqCalls *calls, void *item) { TqListInsert(&calls->items, calls->items.count, (void *)(uintptr_t)CFRetain(item)); }

/* Whether it may still be called. If so it is marked. */
static bool begin(TqCalls *calls, TqItem *item, TqMode *mode) {
    TqLoopsLock();
    bool may = item->valid && !item->called && TqListHas(list_for(mode, item), item);
    if (may) {
        item->called = true;
        calls->now = item;
    }
    TqLoopsUnlock();
    return may;
}
static void done(TqCalls *calls) {
    TqLoopsLock();
    calls->now->called = false;
    calls->now = NULL;
    TqLoopsUnlock();
}

static void call_observers(TqRun *run, CFRunLoopActivity activity) {
    TQ_CALLS(calls);
    TqLoopsLock();
    for (size_t i = 0; i < run->mode->observers.count; i++) {
        CFRunLoopObserverRef observer = run->mode->observers.items[i];
        if (observer->activities & activity && !observer->item.called)
            collect(&calls, observer);
    }
    TqLoopsUnlock();
    for (size_t i = 0; i < calls.items.count; i++) {
        CFRunLoopObserverRef observer = calls.items.items[i];
        if (!begin(&calls, &observer->item, run->mode))
            continue;
        void *pool = objc_autoreleasePoolPush();
        observer->callout(observer, activity, observer->context.info);
        objc_autoreleasePoolPop(pool);
        done(&calls);
        if (!observer->repeats)
            CFRunLoopObserverInvalidate(observer);
    }
}

static bool is_for(const TqLaterBlock *later, const TqMode *mode) {
    for (CFIndex i = 0; i < CFArrayGetCount(later->modes); i++) {
        CFStringRef name = CFArrayGetValueAtIndex(later->modes, i);
        if (CFEqual(name, mode->name) || (mode->common && is_common_name(name)))
            return true;
    }
    return false;
}
/* Those that are there now; one that such a block adds waits for the next time. */
static void call_blocks(TqRun *run) {
    TqLoopsLock();
    TqLaterBlock *mine = NULL, **mine_last = &mine, **place = &run->loop->blocks;
    while (*place) {
        TqLaterBlock *each = *place;
        if (!is_for(each, run->mode)) {
            place = &each->next;
            continue;
        }
        *place = each->next;
        each->next = NULL;
        *mine_last = each;
        mine_last = &each->next;
    }
    TqLoopsUnlock();
    while (mine) {
        TqLaterBlock *each = mine;
        void (^block)(void) = [each->block autorelease]; /* an exception leaves nothing behind */
        mine = each->next;
        CFRelease(each->modes);
        free(each);
        if (mine) {
            /* If this one throws, the rest stay for the next run. */
            TqLoopsLock();
            TqLaterBlock *last = mine;
            while (last->next)
                last = last->next;
            last->next = run->loop->blocks;
            run->loop->blocks = mine;
            TqLoopsUnlock();
        }
        void *pool = objc_autoreleasePoolPush();
        block();
        objc_autoreleasePoolPop(pool);
        if (mine) {
            TqLoopsLock();
            /* They are at the front, unless a run inside the block has called them. */
            TqLaterBlock *next = NULL;
            if (run->loop->blocks == mine) {
                next = mine;
                run->loop->blocks = mine->next;
                mine->next = NULL;
            }
            mine = next;
            TqLoopsUnlock();
        }
    }
}

static bool call_signalled(TqRun *run, bool only_one) {
    TQ_CALLS(calls);
    TqLoopsLock();
    for (size_t i = 0; i < run->mode->sources.count; i++) {
        CFRunLoopSourceRef source = run->mode->sources.items[i];
        if (source->signalled && !source->ready && !source->one.getPort)
            collect(&calls, source);
    }
    TqLoopsUnlock();
    bool any = false;
    for (size_t i = 0; i < calls.items.count && !(any && only_one); i++) {
        CFRunLoopSourceRef source = calls.items.items[i];
        TqLoopsLock();
        bool may = source->item.valid && source->signalled && TqListHas(&run->mode->sources, source);
        if (may)
            source->signalled = false;
        TqLoopsUnlock();
        if (!may)
            continue;
        if (source->perform) {
            void *pool = objc_autoreleasePoolPush();
            source->perform(source->context.info);
            objc_autoreleasePoolPop(pool);
        }
        any = true;
    }
    return any;
}

/* Of those that are not being called. */
static uint64_t first_timer(const TqMode *mode) {
    uint64_t first = TQ_FOREVER;
    for (size_t i = 0; i < mode->timers.count; i++) {
        CFRunLoopTimerRef timer = mode->timers.items[i];
        if (!timer->item.called && latest(timer) < first)
            first = latest(timer);
    }
    return first;
}

void TqTimerCall(CFRunLoopTimerRef timer) {
    TqLoopsLock();
    unsigned long moved = timer->moved;
    uint64_t due = timer->due;
    TqLoopsUnlock();
    void *pool = objc_autoreleasePoolPush();
    timer->callout(timer, timer->context.info);
    objc_autoreleasePoolPop(pool);
    if (timer->interval <= 0) {
        CFRunLoopTimerInvalidate(timer);
        return;
    }
    TqLoopsLock();
    uint64_t now = TqNow();
    if (timer->moved == moved && timer->due == due && due <= now) {
        double interval = timer->interval * 1e9;
        uint64_t step = interval >= 9e18 ? (uint64_t)9e18 : interval < 1 ? 1 : (uint64_t)interval;
        uint64_t next = due + ((now - due) / step + 1) * step;
        timer->due = next;
        timer->date = CFAbsoluteTimeGetCurrent() + (double)(next - now) / 1e9;
    }
    TqLoopsUnlock();
}
static void call_timers(TqRun *run) {
    TQ_CALLS(calls);
    TqLoopsLock();
    uint64_t now = TqNow();
    for (size_t i = 0; i < run->mode->timers.count; i++) {
        CFRunLoopTimerRef timer = run->mode->timers.items[i];
        if (timer->due > now || timer->item.called)
            continue;
        size_t place = calls.items.count;
        while (place && ((CFRunLoopTimerRef)calls.items.items[place - 1])->due > timer->due)
            place--;
        TqListInsert(&calls.items, place, (void *)(uintptr_t)CFRetain(timer));
    }
    TqLoopsUnlock();
    for (size_t i = 0; i < calls.items.count; i++) {
        CFRunLoopTimerRef timer = calls.items.items[i];
        if (!begin(&calls, &timer->item, run->mode))
            continue;
        TqTimerCall(timer);
        done(&calls);
    }
}

#ifdef __APPLE__
/* A message for a source of version 1, and what it answers. */
static bool call_with_message(CFRunLoopSourceRef source) {
    mach_msg_size_t size = 1024;
    mach_msg_header_t *message = NULL;
    kern_return_t result;
    do {
        message = realloc(message, size);
        if (!message)
            return false;
        result = mach_msg(message, MACH_RCV_MSG | MACH_RCV_LARGE | MACH_RCV_TIMEOUT, 0, size, source->port, 0, MACH_PORT_NULL);
        if (result == MACH_RCV_TOO_LARGE)
            size = message->msgh_size + MAX_TRAILER_SIZE;
    } while (result == MACH_RCV_TOO_LARGE);
    if (result != MACH_MSG_SUCCESS) {
        free(message);
        return false;
    }
    mach_msg_header_t *reply = source->one.perform(message, (CFIndex)message->msgh_size, kCFAllocatorSystemDefault, source->context.info);
    free(message);
    if (reply) {
        mach_msg(reply, MACH_SEND_MSG, reply->msgh_size, 0, MACH_PORT_NULL, 0, MACH_PORT_NULL);
        CFAllocatorDeallocate(kCFAllocatorSystemDefault, reply);
    }
    return true;
}
#endif

static bool call_ready(TqRun *run, const TqEvent *event) {
    TQ_CALLS(calls);
    TqLoopsLock();
    for (size_t i = 0; i < run->mode->sources.count; i++) {
        CFRunLoopSourceRef source = run->mode->sources.items[i];
        bool for_it = event->kind == TqEventPort ? source->port && source->port == event->port
                                                 : source->descriptor == event->descriptor && source->interest & event->ready;
        if (for_it)
            collect(&calls, source);
    }
    TqLoopsUnlock();
    bool any = false;
    for (size_t i = 0; i < calls.items.count; i++) {
        CFRunLoopSourceRef source = calls.items.items[i];
        TqLoopsLock();
        bool may = source->item.valid && TqListHas(&run->mode->sources, source);
        TqLoopsUnlock();
        if (!may)
            continue;
        void *pool = objc_autoreleasePoolPush();
#ifdef __APPLE__
        if (source->port)
            call_with_message(source);
        else
            source->ready(source->context.info, source->interest & event->ready);
#else
        if (source->one.getPort)
            source->one.perform(source->context.info);
        else
            source->ready(source->context.info, source->interest & event->ready);
#endif
        objc_autoreleasePoolPop(pool);
        any = true;
    }
    return any;
}

/* The main queue. Its flag is the main thread's alone. */
static bool in_main_queue;
static void left_main_queue(bool *unused) { (void)unused, in_main_queue = false; }
static void serve_main(void (*function)(void *), void *argument) {
    __attribute__((cleanup(left_main_queue))) bool flag = in_main_queue = true;
    (void)flag;
    void *pool = objc_autoreleasePoolPush();
    function(argument);
    objc_autoreleasePoolPop(pool);
}
static bool may_serve_main(const TqRun *run) { return run->loop == main_loop && run->mode->common && TqIsMainThread() && !in_main_queue; }

static bool is_empty(const TqRun *run) {
    if (run->mode->sources.count || run->mode->timers.count || may_serve_main(run))
        return false;
    for (const TqLaterBlock *each = run->loop->blocks; each; each = each->next)
        if (is_for(each, run->mode))
            return false;
    return true;
}

/* The mode's set as the mode is now. */
static void prepare(TqRun *run) {
    TqMode *mode = run->mode;
    if (!mode->has_set) {
        if (!TqWaitSetOpen(&mode->set))
            TqFail("the system has no descriptor for a run loop");
        mode->has_set = true;
        for (size_t i = 0; i < mode->sources.count; i++) {
            CFRunLoopSourceRef source = mode->sources.items[i];
            bool seen = false; /* an earlier source has the same descriptor */
            for (size_t j = 0; j < i && source->descriptor >= 0; j++)
                seen = seen || ((CFRunLoopSourceRef)mode->sources.items[j])->descriptor == source->descriptor;
            if (source->descriptor >= 0 && !seen)
                TqWaitSetDescriptor(&mode->set, source->descriptor, 0, interest_in(mode, source->descriptor));
#ifdef __APPLE__
            if (source->port)
                TqWaitSetPort(&mode->set, source->port, true);
#endif
        }
    }
    bool wanted = may_serve_main(run);
    if (wanted != mode->watches_main) {
        TqMainQueueWatch(&mode->set, wanted);
        mode->watches_main = wanted;
    }
}

static void leave(TqRun *run) {
    TqLoopsLock();
    run->loop->run = run->previous;
    TqLoopsUnlock();
    CFRelease(run->loop);
}

static CFRunLoopRunResult pass_until_over(TqRun *run, uint64_t end, bool only_one) {
    CFRunLoopRef loop = run->loop;
    bool served_main = true, called_timers = false;
    for (;;) {
        TqLoopsLock();
        loop->rung = false;
        TqLoopsUnlock();
        call_observers(run, kCFRunLoopBeforeTimers);
        call_observers(run, kCFRunLoopBeforeSources);
        call_blocks(run);
        bool handled = call_signalled(run, only_one);
        if (handled)
            call_blocks(run);

        bool looks_only = handled || end == 0;
        if (!served_main && may_serve_main(run) && TqMainQueueServe(serve_main)) {
            served_main = handled = true;
        } else {
            served_main = false;
            if (!looks_only)
                call_observers(run, kCFRunLoopBeforeWaiting);
            TqLoopsLock();
            prepare(run);
            uint64_t now = TqNow(), timer = first_timer(run->mode), until = timer < end ? timer : end;
            TqEvent event = {.kind = TqEventBell};
            if (timer <= now && !called_timers) {
                event.kind = TqEventTime;
            } else if (!loop->rung) {
                uint64_t left = looks_only || until <= now ? 0 : until == TQ_FOREVER ? TQ_FOREVER : until - now;
                loop->waiting = run->mode;
                loop->sleeps = left > 0;
                TqLoopsUnlock();
                event = TqWaitSetWait(&run->mode->set, left);
                TqLoopsLock();
                loop->waiting = NULL;
                loop->sleeps = false;
            }
            called_timers = event.kind == TqEventTime && first_timer(run->mode) <= TqNow();
            TqLoopsUnlock();
            if (!looks_only)
                call_observers(run, kCFRunLoopAfterWaiting);
            if (called_timers)
                call_timers(run);
            else if (TqMainQueueIs(&event))
                served_main = TqMainQueueServe(serve_main);
            else if (event.kind == TqEventDescriptor || event.kind == TqEventPort)
                handled = call_ready(run, &event) || handled;
            handled = handled || served_main;
        }
        call_blocks(run);

        TqLoopsLock();
        CFRunLoopRunResult result = handled && only_one          ? kCFRunLoopRunHandledSource
                                    : end <= TqNow()             ? kCFRunLoopRunTimedOut
                                    : run->stopped               ? kCFRunLoopRunStopped
                                    : is_empty(run)              ? kCFRunLoopRunFinished
                                                                 : 0;
        TqLoopsUnlock();
        if (result)
            return result;
    }
}

CFRunLoopRunResult CFRunLoopRunInMode(CFRunLoopMode given, CFTimeInterval seconds, Boolean only_one) {
    CFRunLoopRef loop = CFRunLoopGetCurrent();
    CFStringRef name = own_name(given);
    TqLoopsLock();
    TqRun run = {.loop = loop, .mode = find_mode(loop, name)};
    bool idle = !run.mode || is_empty(&run);
    TqLoopsUnlock();
    CFRelease(name);
    if (idle)
        return kCFRunLoopRunFinished;

    uint64_t end = seconds <= 0 || isnan(seconds) ? 0 : seconds >= 1e9 ? TQ_FOREVER : TqNow() + (uint64_t)(seconds * 1e9);
    CFRetain(loop);
    __attribute__((cleanup(leave))) TqRun frame = run;
    TqLoopsLock();
    frame.previous = loop->run;
    loop->run = &frame;
    TqLoopsUnlock();
    call_observers(&frame, kCFRunLoopEntry);
    CFRunLoopRunResult result = pass_until_over(&frame, end, only_one);
    call_observers(&frame, kCFRunLoopExit);
    return result;
}

void CFRunLoopRun(void) {
    CFRunLoopRunResult result;
    do
        result = CFRunLoopRunInMode(kCFRunLoopDefaultMode, 1e10, false);
    while (result != kCFRunLoopRunStopped && result != kCFRunLoopRunFinished);
}
