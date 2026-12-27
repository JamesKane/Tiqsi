/* SPDX-License-Identifier: BSD-2-Clause */
/* A descriptor on a run loop (docs/lld/run-loop.md §7). */
#import <Foundation/NSObject.h>
#import <Foundation/NSString.h>

#include <poll.h>
#include <unistd.h>

#include "TqRunLoop.h"
#include "TqRuntime.h"

struct __CFFileDescriptor {
    TqInstance base;
    pthread_mutex_t lock;
    int descriptor; /* -1 when it is invalid */
    bool closes;
    unsigned enabled;
    CFFileDescriptorCallBack callout;
    CFFileDescriptorContext context;
    CFRunLoopSourceRef source; /* not retained: the source holds this object */
};

@interface TqFileDescriptor : NSObject
@end
@implementation TqFileDescriptor
- (CFTypeID)tq_typeID { return TqTypeFileDescriptor; }
- (NSString *)description {
    CFFileDescriptorRef me = (CFFileDescriptorRef)(void *)self;
    return [NSString stringWithFormat:@"<CFFileDescriptor %p [%p]>{valid = %@, fd = %d}", (void *)self,
                                      (const void *)CFGetAllocator((CFTypeRef)self), me->descriptor >= 0 ? @"Yes" : @"No", me->descriptor];
}
- (void)dealloc {
    CFFileDescriptorRef me = (CFFileDescriptorRef)(void *)self;
    CFFileDescriptorInvalidate(me);
    pthread_mutex_destroy(&me->lock);
    TqDestroy(self);
    return;
    [super dealloc]; /* not reached: TqDestroy has ended the object */
}
@end

CFTypeID CFFileDescriptorGetTypeID(void) { return TqTypeFileDescriptor; }
CFFileDescriptorRef CFFileDescriptorCreate(CFAllocatorRef allocator, int descriptor, Boolean closes, CFFileDescriptorCallBack callout,
                                           const CFFileDescriptorContext *context) {
    if (descriptor < 0)
        return NULL;
    CFFileDescriptorRef made = TqCreate(allocator, [TqFileDescriptor class], TqTypeFileDescriptor, sizeof *made);
    if (!made)
        return NULL;
    pthread_mutex_init(&made->lock, NULL);
    made->descriptor = descriptor;
    made->closes = closes;
    made->callout = callout;
    if (context) {
        made->context = *context;
        if (context->info && context->retain)
            made->context.info = context->retain(context->info);
    }
    return made;
}
int CFFileDescriptorGetNativeDescriptor(CFFileDescriptorRef f) {
    pthread_mutex_lock(&f->lock);
    int result = f->descriptor;
    pthread_mutex_unlock(&f->lock);
    return result;
}
Boolean CFFileDescriptorIsValid(CFFileDescriptorRef f) { return CFFileDescriptorGetNativeDescriptor(f) >= 0; }
void CFFileDescriptorGetContext(CFFileDescriptorRef f, CFFileDescriptorContext *context) { *context = f->context; }

static void change(CFFileDescriptorRef f, unsigned add, unsigned take) {
    pthread_mutex_lock(&f->lock);
    f->enabled = f->descriptor < 0 ? 0 : (f->enabled | (add & 3)) & ~take;
    if (f->source)
        TqSourceSetInterest(f->source, f->enabled); /* the two callbacks have the numbers of the two interests */
    pthread_mutex_unlock(&f->lock);
}
void CFFileDescriptorEnableCallBacks(CFFileDescriptorRef f, CFOptionFlags types) { change(f, (unsigned)types, 0); }
void CFFileDescriptorDisableCallBacks(CFFileDescriptorRef f, CFOptionFlags types) { change(f, 0, (unsigned)types); }

void CFFileDescriptorInvalidate(CFFileDescriptorRef f) {
    pthread_mutex_lock(&f->lock);
    int descriptor = f->descriptor;
    CFRunLoopSourceRef source = f->source;
    void *info = f->context.info;
    if (source)
        CFRetain(source);
    f->descriptor = -1;
    f->source = NULL;
    f->context.info = NULL;
    pthread_mutex_unlock(&f->lock);
    /* The source leaves its loops first, since a closed descriptor cannot be taken out of a set. */
    if (source) {
        CFRunLoopSourceInvalidate(source);
        CFRelease(source);
    }
    if (descriptor >= 0 && f->closes)
        close(descriptor);
    if (info && f->context.release)
        f->context.release(info);
}

static void ready(void *info, unsigned what) {
    CFFileDescriptorRef f = info;
    pthread_mutex_lock(&f->lock);
    struct pollfd asked = {.fd = f->descriptor, .events = POLLIN | POLLOUT};
    if (asked.fd >= 0 && poll(&asked, 1, 0) > 0)
        what |= (asked.revents & POLLIN ? TqWaitRead : 0) | (asked.revents & POLLOUT ? TqWaitWrite : 0);
    unsigned called = f->enabled & what;
    pthread_mutex_unlock(&f->lock);
    if (!called)
        return;
    /* One call tells both, and the program enables each again. */
    change(f, 0, called);
    if (f->callout)
        f->callout(f, called, f->context.info);
}
static const void *hold(const void *f) { return CFRetain(f); }
static void let_go(const void *f) {
    CFFileDescriptorRef me = (CFFileDescriptorRef)(uintptr_t)f;
    pthread_mutex_lock(&me->lock);
    me->source = NULL;
    pthread_mutex_unlock(&me->lock);
    CFRelease(f);
}
CFRunLoopSourceRef CFFileDescriptorCreateRunLoopSource(CFAllocatorRef allocator, CFFileDescriptorRef f, CFIndex order) {
    pthread_mutex_lock(&f->lock);
    CFRunLoopSourceRef source = f->source;
    if (source && f->descriptor >= 0)
        CFRetain(source);
    pthread_mutex_unlock(&f->lock);
    if (source || f->descriptor < 0)
        return source;
    CFRunLoopSourceContext context = {.info = f, .retain = hold, .release = let_go};
    source = TqSourceCreateForDescriptor(allocator, order, f->descriptor, &context, ready);
    pthread_mutex_lock(&f->lock);
    f->source = source;
    TqSourceSetInterest(source, f->enabled);
    pthread_mutex_unlock(&f->lock);
    return source;
}
