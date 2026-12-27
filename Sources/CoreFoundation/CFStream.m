/* SPDX-License-Identifier: BSD-2-Clause */
/* Streams (docs/lld/streams.md). */
#import <Foundation/NSError.h>
#import <Foundation/NSRunLoop.h>
#import <Foundation/NSStream.h>
#import <Foundation/NSString.h>

#include <errno.h>
#include <objc/message.h>
#include <stdlib.h>
#include <string.h>

#include "TqRuntime.h"
#include "TqStream.h"

const CFStreamPropertyKey kCFStreamPropertyDataWritten = CFSTR("kCFStreamPropertyDataWritten");
const CFStreamPropertyKey kCFStreamPropertyAppendToFile = CFSTR("kCFStreamPropertyAppendToFile");
const CFStreamPropertyKey kCFStreamPropertyFileCurrentOffset = CFSTR("kCFStreamPropertyFileCurrentOffset");

TQ_DECLARE_CLASS(TqInputStream);
TQ_DECLARE_CLASS(TqOutputStream);

TqStream *TqStreamOf(CFTypeRef stream) {
    return TQ_IS(stream, TqInputStream) || TQ_IS(stream, TqOutputStream) ? (TqStream *)(uintptr_t)stream : NULL;
}
bool TqStreamReads(const TqStream *stream) { return (stream->base.info & 0xFFFF) == TqTypeReadStream; }

static void perform(void *info);

TqStream *TqStreamCreate(CFAllocatorRef allocator, const TqStreamKind *kind, const void *behind) {
    TqStream *stream = kind->read ? TqCreate(allocator, TQ_CLASS_ADDRESS(TqInputStream), TqTypeReadStream, sizeof *stream)
                                  : TqCreate(allocator, TQ_CLASS_ADDRESS(TqOutputStream), TqTypeWriteStream, sizeof *stream);
    if (!stream || !(stream->behind = malloc(kind->size)))
        TqFail("no memory for a stream");
    memcpy(stream->behind, behind, kind->size);
    stream->kind = kind;
    pthread_mutex_init(&stream->lock, NULL);
    return stream;
}

/* ---- What is pending */

static void lock(TqStream *stream) { pthread_mutex_lock(&stream->lock); }
static void unlock(TqStream *stream) { pthread_mutex_unlock(&stream->lock); }

static void perform_on_queue(void *stream) {
    perform(stream);
    CFRelease(stream);
}
/* With the lock. */
static void add_pending(TqStream *stream, CFOptionFlags events) {
    events &= stream->wanted & ~stream->pending;
    stream->pending |= events;
    if (!stream->pending)
        return;
    if (stream->queue) {
        dispatch_async_f(stream->queue, (void *)(uintptr_t)CFRetain(stream), perform_on_queue);
    } else if (stream->source && stream->loops.count) {
        CFRunLoopSourceSignal(stream->source);
        for (size_t i = 0; i < stream->loops.count; i++)
            CFRunLoopWakeUp(stream->loops.items[i]);
    }
}
void TqStreamLook(TqStream *stream) {
    lock(stream);
    bool asks = stream->status == kCFStreamStatusOpen && stream->wanted;
    unlock(stream);
    if (!asks || !stream->kind->ready(stream))
        return;
    lock(stream);
    if (stream->status == kCFStreamStatusOpen)
        add_pending(stream, TqStreamReads(stream) ? kCFStreamEventHasBytesAvailable : kCFStreamEventCanAcceptBytes);
    unlock(stream);
}

static void fail(TqStream *stream, int error) {
    CFErrorRef made = error ? CFErrorCreate(NULL, kCFErrorDomainPOSIX, error, NULL) : NULL;
    lock(stream);
    if (made && !stream->error) {
        stream->error = made;
        made = NULL;
    }
    if (error) {
        stream->status = kCFStreamStatusError;
        add_pending(stream, kCFStreamEventErrorOccurred);
    }
    unlock(stream);
    if (made)
        CFRelease(made);
}
static void reach_end(TqStream *stream, bool at_once) {
    lock(stream);
    if (stream->status == kCFStreamStatusOpen) {
        if (at_once || !(stream->wanted & kCFStreamEventEndEncountered))
            stream->status = kCFStreamStatusAtEnd;
        add_pending(stream, kCFStreamEventEndEncountered);
    }
    unlock(stream);
}

/* Tells what is pending, on a loop or the queue. Before each event it is asked for again. */
static void perform(void *info) {
    TqStream *stream = info;
    static const CFStreamEventType order[] = {kCFStreamEventOpenCompleted, kCFStreamEventHasBytesAvailable, kCFStreamEventCanAcceptBytes,
                                              kCFStreamEventErrorOccurred, kCFStreamEventEndEncountered};
    [[(id)stream retain] autorelease]; /* the client may let it go */
    lock(stream);
    CFOptionFlags now = stream->pending; /* what is added by a call waits for the next pass */
    unlock(stream);
    for (size_t i = 0; i < sizeof order / sizeof *order; i++) {
        if (!(now & order[i]))
            continue;
        lock(stream);
        bool tells = stream->pending & order[i] && stream->callout;
        stream->pending &= ~order[i];
        if (order[i] == kCFStreamEventEndEncountered && stream->status == kCFStreamStatusOpen)
            stream->status = kCFStreamStatusAtEnd;
        void (*callout)(void *, CFStreamEventType, void *) = stream->callout;
        void *given = stream->context.info;
        unlock(stream);
        if (tells)
            callout(stream, order[i], given);
    }
}

/* ---- What a stream does */

static CFStreamStatus status_of(TqStream *stream) {
    lock(stream);
    CFStreamStatus status = stream->status;
    unlock(stream);
    return status;
}
static bool open_stream(TqStream *stream) {
    lock(stream);
    bool may = stream->status == kCFStreamStatusNotOpen;
    if (may)
        stream->status = kCFStreamStatusOpening;
    unlock(stream);
    if (!may)
        return false;
    int error = 0;
    if (stream->kind->open && !stream->kind->open(stream, &error)) {
        fail(stream, error ? error : EIO);
        return false;
    }
    lock(stream);
    stream->status = kCFStreamStatusOpen;
    add_pending(stream, kCFStreamEventOpenCompleted);
    unlock(stream);
    if (stream->kind->over && stream->kind->over(stream))
        reach_end(stream, true);
    TqStreamLook(stream);
    return true;
}
static void close_stream(TqStream *stream) {
    lock(stream);
    bool was_open = stream->status != kCFStreamStatusNotOpen && stream->status != kCFStreamStatusClosed;
    if (was_open)
        stream->status = kCFStreamStatusClosed;
    stream->pending = 0;
    CFRunLoopSourceRef source = stream->source;
    TqList loops = stream->loops;
    stream->source = NULL;
    stream->loops = (TqList){0};
    unlock(stream);
    if (was_open && stream->kind->close)
        stream->kind->close(stream);
    if (source) {
        CFRunLoopSourceInvalidate(source);
        CFRelease(source);
    }
    for (size_t i = 0; i < loops.count; i++)
        CFRelease(loops.items[i]);
    free(loops.items);
}

static CFIndex read_stream(TqStream *stream, UInt8 *buffer, CFIndex length) {
    CFStreamStatus status = status_of(stream);
    if (status == kCFStreamStatusAtEnd)
        return 0;
    if (status != kCFStreamStatusOpen)
        return -1;
    if (length <= 0)
        return 0;
    int error = 0;
    CFIndex count = stream->kind->read(stream, buffer, length, &error);
    if (count < 0)
        fail(stream, error);
    else if (count == 0)
        reach_end(stream, false);
    else if (stream->kind->over && stream->kind->over(stream))
        reach_end(stream, true);
    else
        TqStreamLook(stream);
    return count;
}
static CFIndex write_stream(TqStream *stream, const UInt8 *buffer, CFIndex length) {
    if (status_of(stream) != kCFStreamStatusOpen)
        return -1;
    if (length <= 0) {
        reach_end(stream, true);
        return 0;
    }
    int error = 0;
    CFIndex count = stream->kind->write(stream, buffer, length, &error);
    if (count < 0)
        fail(stream, error);
    else
        TqStreamLook(stream);
    return count;
}
static bool is_ready(TqStream *stream) { return status_of(stream) == kCFStreamStatusOpen && stream->kind->ready(stream); }

static CFErrorRef copy_error(TqStream *stream) {
    lock(stream);
    CFErrorRef error = stream->error ? (CFErrorRef)(uintptr_t)CFRetain(stream->error) : NULL;
    unlock(stream);
    return error;
}
static CFTypeRef copy_property(TqStream *stream, CFStringRef key) {
    return stream->kind->copy_property ? stream->kind->copy_property(stream, key) : NULL;
}
static bool set_property(TqStream *stream, CFStringRef key, CFTypeRef value) {
    return stream->kind->set_property && stream->kind->set_property(stream, key, value);
}

/* ---- The client */

static void set_client(TqStream *stream, CFOptionFlags events, void *callout, const CFStreamClientContext *context, id delegate) {
    CFStreamClientContext mine = {0};
    if (callout && context) {
        mine = *context;
        if (mine.info && mine.retain)
            mine.info = mine.retain(mine.info);
    }
    lock(stream);
    CFStreamClientContext old = stream->context;
    stream->context = mine;
    stream->callout = callout;
    stream->wanted = callout ? events : 0;
    stream->pending &= stream->wanted;
    stream->delegate = delegate;
    unlock(stream);
    if (old.info && old.release)
        old.release(old.info);
    TqStreamLook(stream);
}
static void tell_delegate(void *stream, CFStreamEventType type, void *info) {
    (void)info;
    lock(stream);
    id delegate = [((TqStream *)stream)->delegate retain];
    unlock(stream);
    if ([delegate respondsToSelector:@selector(stream:handleEvent:)])
        [delegate stream:(id)stream handleEvent:(NSStreamEvent)type];
    [delegate release];
}
void TqStreamSetDelegate(TqStream *stream, id delegate) {
    set_client(stream, 31, delegate ? (void *)tell_delegate : NULL, NULL, delegate);
}

static void schedule(TqStream *stream, CFRunLoopRef loop, CFStringRef mode) {
    if (!loop || !mode)
        return;
    CFRunLoopSourceContext context = {.info = stream, .perform = perform}; /* the stream holds the source */
    lock(stream);
    if (stream->status == kCFStreamStatusClosed) {
        unlock(stream);
        return;
    }
    if (!stream->source)
        stream->source = CFRunLoopSourceCreate(NULL, 0, &context);
    CFRunLoopSourceRef source = (CFRunLoopSourceRef)(uintptr_t)CFRetain(stream->source);
    TqListInsert(&stream->loops, stream->loops.count, (void *)(uintptr_t)CFRetain(loop));
    unlock(stream);
    CFRunLoopAddSource(loop, source, mode);
    CFRelease(source);
    lock(stream);
    add_pending(stream, 0);
    unlock(stream);
    TqStreamLook(stream);
}
static void unschedule(TqStream *stream, CFRunLoopRef loop, CFStringRef mode) {
    lock(stream);
    CFRunLoopSourceRef source = stream->source ? (CFRunLoopSourceRef)(uintptr_t)CFRetain(stream->source) : NULL;
    bool had = loop && TqListRemove(&stream->loops, loop);
    unlock(stream);
    if (source && loop && mode)
        CFRunLoopRemoveSource(loop, source, mode);
    if (source)
        CFRelease(source);
    if (had)
        CFRelease(loop);
}
static void set_queue(TqStream *stream, dispatch_queue_t queue) {
    if (queue)
        dispatch_retain(queue);
    lock(stream);
    dispatch_queue_t old = stream->queue;
    stream->queue = queue;
    if (queue)
        add_pending(stream, 0);
    unlock(stream);
    if (old)
        dispatch_release(old);
}
static dispatch_queue_t copy_queue(TqStream *stream) {
    lock(stream);
    dispatch_queue_t queue = stream->queue;
    if (queue)
        dispatch_retain(queue);
    unlock(stream);
    return queue;
}

/* ---- The functions. One of a program's class is sent the messages instead (docs/lld/streams.md §5). */

CFTypeID CFReadStreamGetTypeID(void) { return TqTypeReadStream; }
CFTypeID CFWriteStreamGetTypeID(void) { return TqTypeWriteStream; }

static CFStreamStatus any_status(CFTypeRef any) {
    TqStream *stream = TqStreamOf(any);
    return stream ? status_of(stream) : (CFStreamStatus)[(NSStream *)any streamStatus];
}
static CFErrorRef any_error(CFTypeRef any) {
    TqStream *stream = TqStreamOf(any);
    return stream ? copy_error(stream) : (CFErrorRef)[[(NSStream *)any streamError] retain];
}
static CFStreamError old_error(CFTypeRef any) {
    CFErrorRef error = any_error(any);
    if (!error)
        return (CFStreamError){0, 0};
    CFStringRef domain = CFErrorGetDomain(error);
    CFStreamError result = {CFEqual(domain, kCFErrorDomainPOSIX)      ? kCFStreamErrorDomainPOSIX
                            : CFEqual(domain, kCFErrorDomainOSStatus) ? kCFStreamErrorDomainMacOSStatus
                                                                      : kCFStreamErrorDomainCustom,
                            (SInt32)CFErrorGetCode(error)};
    CFRelease(error);
    return result;
}
static bool any_open(CFTypeRef any) {
    TqStream *stream = TqStreamOf(any);
    if (stream)
        return open_stream(stream);
    [(NSStream *)any open];
    return [(NSStream *)any streamStatus] != NSStreamStatusError;
}
static void any_close(CFTypeRef any) {
    TqStream *stream = TqStreamOf(any);
    if (stream)
        close_stream(stream);
    else
        [(NSStream *)any close];
}
static CFTypeRef any_property(CFTypeRef any, CFStringRef key) {
    TqStream *stream = TqStreamOf(any);
    return stream ? copy_property(stream, key) : (CFTypeRef)[[(NSStream *)any propertyForKey:(NSString *)key] retain];
}
static bool any_set_property(CFTypeRef any, CFStringRef key, CFTypeRef value) {
    TqStream *stream = TqStreamOf(any);
    return stream ? set_property(stream, key, value) : [(NSStream *)any setProperty:(id)value forKey:(NSString *)key];
}
static bool any_set_client(CFTypeRef any, CFOptionFlags events, void *callout, CFStreamClientContext *context) {
    TqStream *stream = TqStreamOf(any);
    if (stream) {
        set_client(stream, events, callout, context, nil);
        return true;
    }
    SEL selector = sel_registerName("_setCFClientFlags:callback:context:");
    return [(id)any respondsToSelector:selector] &&
           TQ_SEND(BOOL, CFOptionFlags, void *, CFStreamClientContext *)((id)any, selector, events, callout, context);
}
static void any_schedule(CFTypeRef any, CFRunLoopRef loop, CFStringRef mode, bool in) {
    TqStream *stream = TqStreamOf(any);
    if (stream) {
        in ? schedule(stream, loop, mode) : unschedule(stream, loop, mode);
        return;
    }
    SEL selector = sel_registerName(in ? "_scheduleInCFRunLoop:forMode:" : "_unscheduleFromCFRunLoop:forMode:");
    if ([(id)any respondsToSelector:selector])
        TQ_SEND(void, CFRunLoopRef, CFStringRef)((id)any, selector, loop, mode);
    else if (in)
        [(NSStream *)any scheduleInRunLoop:(NSRunLoop *)loop forMode:(NSString *)mode];
    else
        [(NSStream *)any removeFromRunLoop:(NSRunLoop *)loop forMode:(NSString *)mode];
}

CFStreamStatus CFReadStreamGetStatus(CFReadStreamRef s) { return any_status(s); }
CFStreamStatus CFWriteStreamGetStatus(CFWriteStreamRef s) { return any_status(s); }
CFErrorRef CFReadStreamCopyError(CFReadStreamRef s) { return any_error(s); }
CFErrorRef CFWriteStreamCopyError(CFWriteStreamRef s) { return any_error(s); }
CFStreamError CFReadStreamGetError(CFReadStreamRef s) { return old_error(s); }
CFStreamError CFWriteStreamGetError(CFWriteStreamRef s) { return old_error(s); }
Boolean CFReadStreamOpen(CFReadStreamRef s) { return any_open(s); }
Boolean CFWriteStreamOpen(CFWriteStreamRef s) { return any_open(s); }
void CFReadStreamClose(CFReadStreamRef s) { any_close(s); }
void CFWriteStreamClose(CFWriteStreamRef s) { any_close(s); }
CFTypeRef CFReadStreamCopyProperty(CFReadStreamRef s, CFStringRef key) { return any_property(s, key); }
CFTypeRef CFWriteStreamCopyProperty(CFWriteStreamRef s, CFStringRef key) { return any_property(s, key); }
Boolean CFReadStreamSetProperty(CFReadStreamRef s, CFStringRef key, CFTypeRef value) { return any_set_property(s, key, value); }
Boolean CFWriteStreamSetProperty(CFWriteStreamRef s, CFStringRef key, CFTypeRef value) { return any_set_property(s, key, value); }
Boolean CFReadStreamSetClient(CFReadStreamRef s, CFOptionFlags events, CFReadStreamClientCallBack callout, CFStreamClientContext *context) {
    return any_set_client(s, events, (void *)callout, context);
}
Boolean CFWriteStreamSetClient(CFWriteStreamRef s, CFOptionFlags events, CFWriteStreamClientCallBack callout, CFStreamClientContext *context) {
    return any_set_client(s, events, (void *)callout, context);
}
void CFReadStreamScheduleWithRunLoop(CFReadStreamRef s, CFRunLoopRef loop, CFRunLoopMode mode) { any_schedule(s, loop, mode, true); }
void CFWriteStreamScheduleWithRunLoop(CFWriteStreamRef s, CFRunLoopRef loop, CFRunLoopMode mode) { any_schedule(s, loop, mode, true); }
void CFReadStreamUnscheduleFromRunLoop(CFReadStreamRef s, CFRunLoopRef loop, CFRunLoopMode mode) { any_schedule(s, loop, mode, false); }
void CFWriteStreamUnscheduleFromRunLoop(CFWriteStreamRef s, CFRunLoopRef loop, CFRunLoopMode mode) { any_schedule(s, loop, mode, false); }
void CFReadStreamSetDispatchQueue(CFReadStreamRef s, dispatch_queue_t queue) {
    if (TqStreamOf(s))
        set_queue(TqStreamOf(s), queue);
}
void CFWriteStreamSetDispatchQueue(CFWriteStreamRef s, dispatch_queue_t queue) {
    if (TqStreamOf(s))
        set_queue(TqStreamOf(s), queue);
}
dispatch_queue_t CFReadStreamCopyDispatchQueue(CFReadStreamRef s) { return TqStreamOf(s) ? copy_queue(TqStreamOf(s)) : NULL; }
dispatch_queue_t CFWriteStreamCopyDispatchQueue(CFWriteStreamRef s) { return TqStreamOf(s) ? copy_queue(TqStreamOf(s)) : NULL; }

CFIndex CFReadStreamRead(CFReadStreamRef s, UInt8 *buffer, CFIndex length) {
    return TqStreamOf(s) ? read_stream(TqStreamOf(s), buffer, length) : [(NSInputStream *)s read:buffer maxLength:(NSUInteger)length];
}
Boolean CFReadStreamHasBytesAvailable(CFReadStreamRef s) {
    return TqStreamOf(s) ? is_ready(TqStreamOf(s)) : [(NSInputStream *)s hasBytesAvailable];
}
const UInt8 *CFReadStreamGetBuffer(CFReadStreamRef s, CFIndex most, CFIndex *length) {
    TqStream *stream = TqStreamOf(s);
    *length = 0;
    if (!stream) {
        uint8_t *bytes = NULL;
        NSUInteger count = 0;
        if (![(NSInputStream *)s getBuffer:&bytes length:&count])
            return NULL;
        *length = (CFIndex)count;
        return bytes;
    }
    if (status_of(stream) != kCFStreamStatusOpen || !stream->kind->peek)
        return NULL;
    const UInt8 *bytes = stream->kind->peek(stream, most <= 0 ? LONG_MAX : most, length);
    if (stream->kind->over && stream->kind->over(stream))
        reach_end(stream, true);
    else
        TqStreamLook(stream);
    return bytes;
}
CFIndex CFWriteStreamWrite(CFWriteStreamRef s, const UInt8 *buffer, CFIndex length) {
    return TqStreamOf(s) ? write_stream(TqStreamOf(s), buffer, length) : [(NSOutputStream *)s write:buffer maxLength:(NSUInteger)length];
}
Boolean CFWriteStreamCanAcceptBytes(CFWriteStreamRef s) {
    return TqStreamOf(s) ? is_ready(TqStreamOf(s)) : [(NSOutputStream *)s hasSpaceAvailable];
}

/* ---- The end of a stream, for its two classes */

void TqStreamEnd(TqStream *stream) {
    close_stream(stream);
    set_client(stream, 0, NULL, NULL, nil);
    set_queue(stream, NULL);
    if (stream->error)
        CFRelease(stream->error);
    if (stream->kind->end)
        stream->kind->end(stream->behind);
    free(stream->behind);
    pthread_mutex_destroy(&stream->lock);
}
