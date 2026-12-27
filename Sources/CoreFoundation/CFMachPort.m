/* SPDX-License-Identifier: BSD-2-Clause */
/* A Mach port on a run loop (docs/lld/local-ports.md §1). */
#import <Foundation/NSObjCRuntime.h>
#import <Foundation/NSObject.h>
#import <Foundation/NSString.h>

#include <CoreFoundation/CFMachPort.h>

#include "TqRunLoop.h"
#include "TqRuntime.h"

CFTypeID CFMachPortGetTypeID(void) { return TqTypeMachPort; }

#ifdef __APPLE__
#include <dispatch/dispatch.h>
#include <mach/mach.h>
#include <stdlib.h>

/* The port itself, which is given back after libdispatch has let go of it. */
typedef struct {
    mach_port_t port;
    bool ours;  /* made by CFMachPortCreate */
    id object;  /* weak */
} Right;

struct __CFMachPort {
    TqInstance base;
    pthread_mutex_t lock;
    bool valid;
    mach_port_t port;
    dispatch_source_t death;
    Right *right;
    CFMachPortCallBack callout;
    CFMachPortInvalidationCallBack ended;
    CFMachPortContext context;
    CFRunLoopSourceRef source; /* not retained: the source holds this object */
};

/* The objects by their ports: there is one for each. */
static pthread_mutex_t table_lock = PTHREAD_MUTEX_INITIALIZER;
static TqList table; /* Right */

@interface TqMachPort : NSObject
@end
@implementation TqMachPort
- (CFTypeID)tq_typeID { return TqTypeMachPort; }
- (NSString *)description {
    CFMachPortRef me = (CFMachPortRef)(void *)self;
    return [NSString stringWithFormat:@"<CFMachPort %p [%p]>{valid = %@, port = %x}", (void *)self, (const void *)CFGetAllocator((CFTypeRef)self),
                                      CFMachPortIsValid(me) ? @"Yes" : @"No", me->port];
}
- (void)dealloc {
    CFMachPortRef me = (CFMachPortRef)(void *)self;
    CFMachPortInvalidate(me);
    pthread_mutex_destroy(&me->lock);
    TqDestroy(self);
    return;
    [super dealloc]; /* not reached: TqDestroy has ended the object */
}
@end

static void give_back(void *context) {
    Right *right = context;
    if (right->ours) {
        mach_port_mod_refs(mach_task_self(), right->port, MACH_PORT_RIGHT_RECEIVE, -1);
        mach_port_deallocate(mach_task_self(), right->port);
    }
    objc_storeWeak(&right->object, nil);
    free(right);
}
static void died(void *context) {
    CFMachPortRef port = (CFMachPortRef)(void *)objc_loadWeakRetained(&((Right *)context)->object);
    if (port) {
        CFMachPortInvalidate(port);
        CFRelease(port);
    }
}

static CFMachPortRef make(CFAllocatorRef allocator, mach_port_t number, bool ours, CFMachPortCallBack callout, const CFMachPortContext *context, Boolean *kept) {
    if (kept)
        *kept = true;
    mach_port_type_t type = 0;
    if (mach_port_type(mach_task_self(), number, &type) || !(type & (MACH_PORT_TYPE_SEND_RECEIVE | MACH_PORT_TYPE_SEND_ONCE)))
        return NULL;
    pthread_mutex_lock(&table_lock);
    for (size_t i = 0; i < table.count; i++) {
        Right *each = table.items[i];
        CFMachPortRef found = each->port == number ? (CFMachPortRef)(void *)objc_loadWeakRetained(&each->object) : NULL;
        if (found) {
            pthread_mutex_unlock(&table_lock);
            return found;
        }
    }
    CFMachPortRef made = TqCreate(allocator, [TqMachPort class], TqTypeMachPort, sizeof *made);
    Right *right = calloc(1, sizeof *right);
    if (made && right) {
        pthread_mutex_init(&made->lock, NULL);
        made->valid = true;
        made->port = right->port = number;
        made->right = right;
        right->ours = ours;
        objc_storeWeak(&right->object, (id)(void *)made);
        made->callout = callout;
        TqContextTake((TqContext *)&made->context, context);
        TqListInsert(&table, table.count, right);
        if (type & MACH_PORT_TYPE_SEND) {
            made->death = dispatch_source_create(DISPATCH_SOURCE_TYPE_MACH_SEND, number, DISPATCH_MACH_SEND_DEAD, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0));
            dispatch_set_context(made->death, right);
            dispatch_source_set_event_handler_f(made->death, died);
            dispatch_source_set_cancel_handler_f(made->death, give_back);
            dispatch_resume(made->death);
        }
        if (kept)
            *kept = false;
    }
    pthread_mutex_unlock(&table_lock);
    return made;
}
CFMachPortRef CFMachPortCreateWithPort(CFAllocatorRef allocator, mach_port_t number, CFMachPortCallBack callout, CFMachPortContext *context, Boolean *kept) {
    return make(allocator, number, false, callout, context, kept);
}
CFMachPortRef CFMachPortCreate(CFAllocatorRef allocator, CFMachPortCallBack callout, CFMachPortContext *context, Boolean *kept) {
    mach_port_t number;
    if (kept)
        *kept = true;
    if (mach_port_allocate(mach_task_self(), MACH_PORT_RIGHT_RECEIVE, &number))
        return NULL;
    mach_port_insert_right(mach_task_self(), number, number, MACH_MSG_TYPE_MAKE_SEND);
    return make(allocator, number, true, callout, context, kept);
}

mach_port_t CFMachPortGetPort(CFMachPortRef port) { return port->port; }
void CFMachPortGetContext(CFMachPortRef port, CFMachPortContext *context) { *context = port->context; }
Boolean CFMachPortIsValid(CFMachPortRef port) {
    pthread_mutex_lock(&port->lock);
    bool valid = port->valid;
    pthread_mutex_unlock(&port->lock);
    return valid;
}
CFMachPortInvalidationCallBack CFMachPortGetInvalidationCallBack(CFMachPortRef port) { return port->ended; }
void CFMachPortSetInvalidationCallBack(CFMachPortRef port, CFMachPortInvalidationCallBack callout) {
    pthread_mutex_lock(&port->lock);
    bool valid = port->valid;
    if (valid)
        port->ended = callout;
    pthread_mutex_unlock(&port->lock);
    if (!valid && callout)
        NSLog(@"CFMachPortSetInvalidationCallBack(): the port %p is invalid already", (void *)port);
}

void CFMachPortInvalidate(CFMachPortRef port) {
    pthread_mutex_lock(&port->lock);
    bool was = port->valid;
    CFRunLoopSourceRef source = was ? port->source : NULL;
    if (source)
        CFRetain(source);
    port->valid = false;
    port->source = NULL;
    pthread_mutex_unlock(&port->lock);
    if (!was)
        return;
    pthread_mutex_lock(&table_lock);
    TqListRemove(&table, port->right);
    pthread_mutex_unlock(&table_lock);
    if (source) {
        CFRunLoopSourceInvalidate(source);
        CFRelease(source);
    }
    if (port->ended)
        port->ended(port, port->context.info);
    void *info = port->context.info;
    port->context.info = NULL;
    if (info && port->context.release)
        port->context.release(info);
    if (port->death) {
        dispatch_source_cancel(port->death);
        dispatch_release(port->death);
    } else
        give_back(port->right);
}

static mach_port_t number_of(void *info) { return ((CFMachPortRef)info)->port; }
static void *arrived(void *message, CFIndex size, CFAllocatorRef allocator, void *info) {
    (void)allocator;
    CFMachPortRef port = info;
    if (CFMachPortIsValid(port) && port->callout)
        port->callout(port, message, size, port->context.info);
    return NULL;
}
static const void *hold(const void *port) { return CFRetain(port); }
static void let_go(const void *info) {
    CFMachPortRef port = (CFMachPortRef)(uintptr_t)info;
    pthread_mutex_lock(&port->lock);
    port->source = NULL;
    pthread_mutex_unlock(&port->lock);
    CFRelease(port);
}
CFRunLoopSourceRef CFMachPortCreateRunLoopSource(CFAllocatorRef allocator, CFMachPortRef port, CFIndex order) {
    pthread_mutex_lock(&port->lock);
    CFRunLoopSourceRef source = port->source;
    bool valid = port->valid;
    if (source)
        CFRetain(source);
    pthread_mutex_unlock(&port->lock);
    if (source || !valid)
        return source;
    CFRunLoopSourceContext1 context = {.version = 1, .info = port, .retain = hold, .release = let_go, .getPort = number_of, .perform = arrived};
    source = CFRunLoopSourceCreate(allocator, order, (CFRunLoopSourceContext *)&context);
    pthread_mutex_lock(&port->lock);
    port->source = source;
    pthread_mutex_unlock(&port->lock);
    return source;
}

#else /* a kernel without them: no object can be made, and the others are not given one */

CFMachPortRef CFMachPortCreate(CFAllocatorRef allocator, CFMachPortCallBack callout, CFMachPortContext *context, Boolean *kept) {
    return CFMachPortCreateWithPort(allocator, 0, callout, context, kept);
}
CFMachPortRef CFMachPortCreateWithPort(CFAllocatorRef allocator, mach_port_t number, CFMachPortCallBack callout, CFMachPortContext *context, Boolean *kept) {
    (void)allocator, (void)number, (void)callout, (void)context;
    if (kept)
        *kept = true;
    return NULL;
}
mach_port_t CFMachPortGetPort(CFMachPortRef port) { return (void)port, 0; }
void CFMachPortGetContext(CFMachPortRef port, CFMachPortContext *context) {
    (void)port;
    *context = (CFMachPortContext){0};
}
void CFMachPortInvalidate(CFMachPortRef port) { (void)port; }
Boolean CFMachPortIsValid(CFMachPortRef port) { return (void)port, false; }
CFMachPortInvalidationCallBack CFMachPortGetInvalidationCallBack(CFMachPortRef port) { return (void)port, NULL; }
void CFMachPortSetInvalidationCallBack(CFMachPortRef port, CFMachPortInvalidationCallBack callout) { (void)port, (void)callout; }
CFRunLoopSourceRef CFMachPortCreateRunLoopSource(CFAllocatorRef allocator, CFMachPortRef port, CFIndex order) {
    (void)allocator, (void)port, (void)order;
    return NULL;
}
#endif
