/* SPDX-License-Identifier: BSD-2-Clause */
/* Streams on memory, and the bound pair (docs/lld/streams.md §4). */
#include <CoreFoundation/CoreFoundation.h>
#include <errno.h>
#include <stdlib.h>
#include <string.h>

#include "TqRuntime.h"
#include "TqStream.h"

/* ---- Bytes to read */

typedef struct {
    CFDataRef data;
    CFIndex place;
} TqBytes;
#define BYTES(S) ((TqBytes *)(S)->behind)

static CFIndex left(TqStream *stream) { return CFDataGetLength(BYTES(stream)->data) - BYTES(stream)->place; }
static const UInt8 *bytes_peek(TqStream *stream, CFIndex most, CFIndex *length) {
    *length = most < left(stream) ? most : left(stream);
    const UInt8 *bytes = CFDataGetBytePtr(BYTES(stream)->data) + BYTES(stream)->place;
    BYTES(stream)->place += *length;
    return bytes;
}
static CFIndex bytes_read(TqStream *stream, UInt8 *buffer, CFIndex length, int *error) {
    (void)error;
    CFIndex count;
    const UInt8 *bytes = bytes_peek(stream, length, &count);
    memcpy(buffer, bytes, (size_t)count);
    return count;
}
static bool bytes_ready(TqStream *stream) { return left(stream) > 0; }
static bool bytes_over(TqStream *stream) { return left(stream) == 0; }
static void bytes_end(void *behind) { CFRelease(((TqBytes *)behind)->data); }
static const TqStreamKind bytes_kind = {.size = sizeof(TqBytes), .end = bytes_end, .read = bytes_read, .ready = bytes_ready,
                                        .over = bytes_over, .peek = bytes_peek};

CFReadStreamRef CFReadStreamCreateWithBytesNoCopy(CFAllocatorRef allocator, const UInt8 *bytes, CFIndex length, CFAllocatorRef deallocator) {
    TqBytes behind = {CFDataCreateWithBytesNoCopy(allocator, bytes, length, deallocator), 0};
    return behind.data ? (CFReadStreamRef)TqStreamCreate(allocator, &bytes_kind, &behind) : NULL;
}

CFReadStreamRef TqReadStreamCreateWithData(CFDataRef data) {
    TqBytes behind = {CFRetain(data), 0};
    return (CFReadStreamRef)TqStreamCreate(NULL, &bytes_kind, &behind);
}

/* ---- A buffer of the program's, and memory that grows */

typedef struct {
    UInt8 *buffer; /* NULL if data is used */
    CFIndex capacity, place;
    CFMutableDataRef data;
} TqMemory;
#define MEMORY(S) ((TqMemory *)(S)->behind)

static CFIndex memory_write(TqStream *stream, const UInt8 *bytes, CFIndex length, int *error) {
    TqMemory *memory = MEMORY(stream);
    if (memory->data) {
        CFDataAppendBytes(memory->data, bytes, length);
        return length;
    }
    if (length > memory->capacity - memory->place) {
        *error = ENOMEM;
        return -1;
    }
    memcpy(memory->buffer + memory->place, bytes, (size_t)length);
    memory->place += length;
    return length;
}
static bool memory_ready(TqStream *stream) { return MEMORY(stream)->data || MEMORY(stream)->place < MEMORY(stream)->capacity; }
static CFTypeRef memory_property(TqStream *stream, CFStringRef key) {
    TqMemory *memory = MEMORY(stream);
    if (!CFEqual(key, kCFStreamPropertyDataWritten))
        return NULL;
    return memory->data ? CFDataCreateCopy(NULL, memory->data) : CFDataCreate(NULL, memory->buffer, memory->place);
}
static void memory_end(void *behind) {
    if (((TqMemory *)behind)->data)
        CFRelease(((TqMemory *)behind)->data);
}
static const TqStreamKind memory_kind = {.size = sizeof(TqMemory), .end = memory_end, .write = memory_write, .ready = memory_ready,
                                         .copy_property = memory_property};

CFWriteStreamRef CFWriteStreamCreateWithBuffer(CFAllocatorRef allocator, UInt8 *buffer, CFIndex capacity) {
    TqMemory behind = {.buffer = buffer, .capacity = capacity};
    return (CFWriteStreamRef)TqStreamCreate(allocator, &memory_kind, &behind);
}
CFWriteStreamRef CFWriteStreamCreateWithAllocatedBuffers(CFAllocatorRef allocator, CFAllocatorRef buffers) {
    TqMemory behind = {.data = CFDataCreateMutable(buffers, 0)};
    return behind.data ? (CFWriteStreamRef)TqStreamCreate(allocator, &memory_kind, &behind) : NULL;
}

/* ---- A bound pair */

typedef struct {
    pthread_mutex_t lock;
    pthread_cond_t changed;
    int holders;
    CFIndex size, start, count;
    bool read_closed, write_closed;
    id reader, writer; /* weak */
    UInt8 bytes[];
} TqRing;
#define RING(S) (*(TqRing **)(S)->behind)

/* The other end may end meanwhile, so it is held while it is told. */
static void tell_other(TqRing *ring, bool reader) {
    TqStream *other = (TqStream *)objc_loadWeakRetained(reader ? &ring->reader : &ring->writer);
    if (other) {
        TqStreamLook(other);
        CFRelease(other);
    }
}

static CFIndex ring_read(TqStream *stream, UInt8 *buffer, CFIndex length, int *error) {
    (void)error;
    TqRing *ring = RING(stream);
    pthread_mutex_lock(&ring->lock);
    while (!ring->count && !ring->write_closed && !ring->read_closed)
        pthread_cond_wait(&ring->changed, &ring->lock);
    CFIndex taken = length < ring->count ? length : ring->count;
    for (CFIndex i = 0; i < taken; i++)
        buffer[i] = ring->bytes[(ring->start + i) % ring->size];
    ring->start = (ring->start + taken) % ring->size;
    ring->count -= taken;
    pthread_cond_broadcast(&ring->changed);
    pthread_mutex_unlock(&ring->lock);
    if (taken)
        tell_other(ring, false);
    return taken;
}
static CFIndex ring_write(TqStream *stream, const UInt8 *buffer, CFIndex length, int *error) {
    (void)error; /* the reader is gone: -1 and no error, as on a Mac */
    TqRing *ring = RING(stream);
    pthread_mutex_lock(&ring->lock);
    while (ring->count == ring->size && !ring->read_closed && !ring->write_closed)
        pthread_cond_wait(&ring->changed, &ring->lock);
    CFIndex put = ring->read_closed || ring->write_closed ? -1 : ring->size - ring->count;
    put = put > length ? length : put;
    for (CFIndex i = 0; i < put; i++)
        ring->bytes[(ring->start + ring->count + i) % ring->size] = buffer[i];
    ring->count += put > 0 ? put : 0;
    pthread_cond_broadcast(&ring->changed);
    pthread_mutex_unlock(&ring->lock);
    if (put > 0)
        tell_other(ring, true);
    return put;
}
static bool ring_can_read(TqStream *stream) {
    TqRing *ring = RING(stream);
    pthread_mutex_lock(&ring->lock);
    bool result = ring->count || ring->write_closed;
    pthread_mutex_unlock(&ring->lock);
    return result;
}
static bool ring_can_write(TqStream *stream) {
    TqRing *ring = RING(stream);
    pthread_mutex_lock(&ring->lock);
    bool result = ring->count < ring->size || ring->read_closed;
    pthread_mutex_unlock(&ring->lock);
    return result;
}
static void ring_close(TqStream *stream) {
    TqRing *ring = RING(stream);
    bool reads = TqStreamReads(stream);
    pthread_mutex_lock(&ring->lock);
    *(reads ? &ring->read_closed : &ring->write_closed) = true;
    pthread_cond_broadcast(&ring->changed);
    pthread_mutex_unlock(&ring->lock);
    tell_other(ring, !reads);
}
static bool ring_open(TqStream *stream, int *error) {
    (void)error;
    TqRing *ring = RING(stream);
    objc_storeWeak(TqStreamReads(stream) ? &ring->reader : &ring->writer, (id)stream);
    return true;
}
static void ring_end(void *behind) {
    TqRing *ring = *(TqRing **)behind;
    if (__atomic_sub_fetch(&ring->holders, 1, __ATOMIC_ACQ_REL))
        return;
    objc_destroyWeak(&ring->reader);
    objc_destroyWeak(&ring->writer);
    pthread_mutex_destroy(&ring->lock);
    pthread_cond_destroy(&ring->changed);
    free(ring);
}
static const TqStreamKind ring_read_kind = {.size = sizeof(TqRing *), .open = ring_open, .close = ring_close, .end = ring_end,
                                            .read = ring_read, .ready = ring_can_read};
static const TqStreamKind ring_write_kind = {.size = sizeof(TqRing *), .open = ring_open, .close = ring_close, .end = ring_end,
                                             .write = ring_write, .ready = ring_can_write};

void CFStreamCreateBoundPair(CFAllocatorRef allocator, CFReadStreamRef *reader, CFWriteStreamRef *writer, CFIndex size) {
    if (size < 1)
        size = 1;
    TqRing *ring = calloc(1, sizeof *ring + (size_t)size);
    if (!ring)
        TqFail("no memory for a pair of streams");
    pthread_mutex_init(&ring->lock, NULL);
    pthread_cond_init(&ring->changed, NULL);
    ring->size = size;
    ring->holders = 2;
    *reader = (CFReadStreamRef)TqStreamCreate(allocator, &ring_read_kind, &ring);
    *writer = (CFWriteStreamRef)TqStreamCreate(allocator, &ring_write_kind, &ring);
}
