/* SPDX-License-Identifier: BSD-2-Clause */
/* A stream of ours, and what is behind one (docs/lld/streams.md §1). */
#ifndef TQ_STREAM_H
#define TQ_STREAM_H

#include <CoreFoundation/CFStream.h>
#include <pthread.h>

#include "TqInternal.h"
#include "TqRunLoop.h"

typedef struct TqStream TqStream;

/* A function that a kind lacks is NULL. error is what errno would be. */
typedef struct {
    size_t size; /* of what stream->behind points at */
    bool (*open)(TqStream *stream, int *error);
    void (*close)(TqStream *stream);
    void (*end)(void *behind);
    CFIndex (*read)(TqStream *stream, UInt8 *buffer, CFIndex length, int *error);
    CFIndex (*write)(TqStream *stream, const UInt8 *buffer, CFIndex length, int *error);
    bool (*ready)(TqStream *stream);
    bool (*over)(TqStream *stream);
    const UInt8 *(*peek)(TqStream *stream, CFIndex most, CFIndex *length);
    CFTypeRef (*copy_property)(TqStream *stream, CFStringRef key);
    bool (*set_property)(TqStream *stream, CFStringRef key, CFTypeRef value);
} TqStreamKind;

struct TqStream {
    TqInstance base;
    const TqStreamKind *kind;
    void *behind;
    pthread_mutex_t lock; /* of what follows; not held while a function of the kind is called */
    CFStreamStatus status;
    CFErrorRef error;
    /* the client */
    CFOptionFlags wanted, pending;
    void (*callout)(void *stream, CFStreamEventType type, void *info);
    CFStreamClientContext context;
    id delegate; /* not retained */
    CFRunLoopSourceRef source;
    TqList loops; /* retained; one entry for each time it is scheduled */
    dispatch_queue_t queue;
};

/* behind is copied. */
TqStream *TqStreamCreate(CFAllocatorRef allocator, const TqStreamKind *kind, const void *behind);
/* It may have become ready by something else than its own calls. */
void TqStreamLook(TqStream *stream);
bool TqStreamReads(const TqStream *stream);
/* The stream, or NULL for one of a program's class. */
TqStream *TqStreamOf(CFTypeRef stream);
void TqStreamSetDelegate(TqStream *stream, id delegate);
void TqStreamEnd(TqStream *stream);
CFReadStreamRef TqReadStreamCreateWithData(CFDataRef data);

#endif
