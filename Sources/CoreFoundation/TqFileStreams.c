/* SPDX-License-Identifier: BSD-2-Clause */
/* Streams on files (docs/lld/streams.md §8). */
#include <CoreFoundation/CoreFoundation.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <poll.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "TqFiles.h"
#include "TqRuntime.h"
#include "TqStream.h"

typedef struct {
    char *path;
    int file; /* -1 if it is not open */
    bool writes, appends;
    long long start; /* where to begin, if it was set before the file was open */
} TqFileBehind;
#define BEHIND(S) ((TqFileBehind *)(S)->behind)

static bool file_open(TqStream *stream, int *error) {
    TqFileBehind *behind = BEHIND(stream);
    int how = behind->writes ? O_WRONLY | O_CREAT | (behind->appends ? O_APPEND : O_TRUNC) : O_RDONLY;
    behind->file = open(behind->path, how | O_CLOEXEC, 0666);
    if (behind->file < 0) {
        *error = errno;
        return false;
    }
    if (behind->start)
        lseek(behind->file, behind->start, SEEK_SET);
    return true;
}
static void file_close(TqStream *stream) {
    if (BEHIND(stream)->file >= 0)
        close(BEHIND(stream)->file);
    BEHIND(stream)->file = -1;
}
static void file_end(void *behind) {
    if (((TqFileBehind *)behind)->file >= 0)
        close(((TqFileBehind *)behind)->file);
    free(((TqFileBehind *)behind)->path);
}
static CFIndex file_read(TqStream *stream, UInt8 *buffer, CFIndex length, int *error) {
    ssize_t count;
    do
        count = read(BEHIND(stream)->file, buffer, (size_t)length);
    while (count < 0 && errno == EINTR);
    if (count < 0)
        *error = errno;
    return count;
}
static CFIndex file_write(TqStream *stream, const UInt8 *buffer, CFIndex length, int *error) {
    ssize_t count;
    do
        count = write(BEHIND(stream)->file, buffer, (size_t)length);
    while (count < 0 && errno == EINTR);
    if (count < 0)
        *error = errno;
    return count;
}
/* A plain file always is; a named pipe may not be. */
static bool file_ready(TqStream *stream) {
    struct pollfd wanted = {.fd = BEHIND(stream)->file, .events = BEHIND(stream)->writes ? POLLOUT : POLLIN};
    return poll(&wanted, 1, 0) != 0;
}
static CFTypeRef file_property(TqStream *stream, CFStringRef key) {
    TqFileBehind *behind = BEHIND(stream);
    if (!CFEqual(key, kCFStreamPropertyFileCurrentOffset) || behind->appends)
        return NULL;
    long long place = behind->file >= 0 ? lseek(behind->file, 0, SEEK_CUR) : behind->start;
    return place < 0 ? NULL : CFNumberCreate(NULL, kCFNumberLongLongType, &place);
}
static bool file_set_property(TqStream *stream, CFStringRef key, CFTypeRef value) {
    TqFileBehind *behind = BEHIND(stream);
    if (behind->writes && behind->file < 0 && CFEqual(key, kCFStreamPropertyAppendToFile)) {
        behind->appends = value == kCFBooleanTrue;
        return true;
    }
    long long place;
    if (!CFEqual(key, kCFStreamPropertyFileCurrentOffset) || behind->appends || !value || CFGetTypeID(value) != CFNumberGetTypeID() ||
        !CFNumberGetValue(value, kCFNumberLongLongType, &place) || place < 0)
        return false;
    if (behind->file >= 0)
        return lseek(behind->file, place, SEEK_SET) >= 0;
    behind->start = place;
    return true;
}
static const TqStreamKind reading = {.size = sizeof(TqFileBehind), .open = file_open, .close = file_close, .end = file_end,
                                     .read = file_read, .ready = file_ready, .copy_property = file_property, .set_property = file_set_property};
static const TqStreamKind writing = {.size = sizeof(TqFileBehind), .open = file_open, .close = file_close, .end = file_end,
                                     .write = file_write, .ready = file_ready, .copy_property = file_property, .set_property = file_set_property};

static TqStream *create(CFAllocatorRef allocator, CFURLRef url, bool writes) {
    char path[PATH_MAX];
    if (!url || !TqURLIsFile(url) || !TqURLGetPath(url, path, sizeof path))
        return NULL;
    TqFileBehind behind = {.path = strdup(path), .file = -1, .writes = writes};
    return TqStreamCreate(allocator, writes ? &writing : &reading, &behind);
}
CFReadStreamRef CFReadStreamCreateWithFile(CFAllocatorRef allocator, CFURLRef url) { return (CFReadStreamRef)create(allocator, url, false); }
CFWriteStreamRef CFWriteStreamCreateWithFile(CFAllocatorRef allocator, CFURLRef url) { return (CFWriteStreamRef)create(allocator, url, true); }
