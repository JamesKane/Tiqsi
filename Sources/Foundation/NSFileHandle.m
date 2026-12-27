/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/files.md §4 */
#import <Foundation/NSArray.h>
#import <Foundation/NSData.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSError.h>
#import <Foundation/NSFileHandle.h>
#import <Foundation/NSString.h>
#import <Foundation/NSURL.h>
#import <Foundation/NSValue.h>

#include <dispatch/dispatch.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <poll.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <unistd.h>

#include "TqFiles.h"
#include "TqRuntime.h"

NSExceptionName const NSFileHandleOperationException = @"NSFileHandleOperationException";
NSNotificationName const NSFileHandleReadCompletionNotification = @"NSFileHandleReadCompletionNotification";
NSNotificationName const NSFileHandleReadToEndOfFileCompletionNotification = @"NSFileHandleReadToEndOfFileCompletionNotification";
NSNotificationName const NSFileHandleConnectionAcceptedNotification = @"NSFileHandleConnectionAcceptedNotification";
NSNotificationName const NSFileHandleDataAvailableNotification = @"NSFileHandleDataAvailableNotification";
NSString *const NSFileHandleNotificationDataItem = @"NSFileHandleNotificationDataItem";
NSString *const NSFileHandleNotificationFileHandleItem = @"NSFileHandleNotificationFileHandleItem";
NSString *const NSFileHandleNotificationMonitorModes = @"NSFileHandleNotificationMonitorModes";

/* A descriptor, which closes when the last that uses it lets go: the handle, or a source that watches it. */
typedef struct {
    _Atomic int users;
    int number;
    bool closes;
} TqDescriptor;

static void let_go(TqDescriptor *descriptor) {
    if (atomic_fetch_sub(&descriptor->users, 1) > 1)
        return;
    if (descriptor->closes)
        close(descriptor->number);
    free(descriptor);
}

typedef struct {
    id handle; /* weak: a watch does not keep its handle */
    dispatch_source_t source;
    void (^block)(NSFileHandle *);
} TqWatch;

typedef struct {
    pthread_mutex_t lock;
    TqDescriptor *descriptor; /* NULL once closed */
    TqWatch *watches[2]; /* for reading and for writing */
} TqHandle;
#define OWN ((TqHandle *)_tq_handle)

/* ---- The system's calls. An error is false and errno. */

static ssize_t read_some(int file, void *bytes, size_t length) {
    ssize_t count;
    do
        count = read(file, bytes, length);
    while (count < 0 && errno == EINTR);
    return count;
}
/* nil and errno. At most `most` bytes; until the end, or what one read gives. */
static NSMutableData *read_data(int file, NSUInteger most, bool once) {
    NSMutableData *data = [NSMutableData data];
    struct stat found;
    NSUInteger step = 65536;
    if (fstat(file, &found) == 0 && S_ISREG(found.st_mode) && found.st_size > 65536)
        step = (NSUInteger)found.st_size + 1;
    while ([data length] < most) {
        NSUInteger length = [data length], room = most - length < step ? most - length : step;
        [data setLength:length + room];
        ssize_t count = read_some(file, (char *)[data mutableBytes] + length, room);
        int error = errno;
        [data setLength:length + (count > 0 ? (NSUInteger)count : 0)];
        errno = error;
        if (count < 0)
            return nil;
        if (!count || once)
            break;
    }
    return data;
}

static id fail(NSError **error, bool writes) {
    int number = errno;
    if (error)
        *error = [(NSError *)TqFileErrorCreate(number, writes, NULL, NULL) autorelease];
    return nil;
}
static _Noreturn void raise_closed(id self, SEL _cmd, int error) {
    TqRaise((CFStringRef)NSFileHandleOperationException, "*** -[%s %s]: %s", object_getClassName(self), sel_getName(_cmd), strerror(error));
}

@interface NSFileHandle (Tq)
- (int)tq_file;
- (void)tq_watch:(int)which with:(void (^)(NSFileHandle *))block;
@end

@implementation NSFileHandle
- (instancetype)initWithFileDescriptor:(int)number closeOnDealloc:(BOOL)closes {
    self = [super init];
    if (!self)
        return nil;
    TqHandle *own = calloc(1, sizeof *own);
    pthread_mutex_init(&own->lock, NULL);
    own->descriptor = calloc(1, sizeof *own->descriptor);
    *own->descriptor = (TqDescriptor){.users = 1, .number = number, .closes = closes};
    _tq_handle = own;
    return self;
}
- (instancetype)init { return [self initWithFileDescriptor:-1 closeOnDealloc:NO]; }
- (void)dealloc {
    if (OWN) {
        [self tq_watch:0 with:nil];
        [self tq_watch:1 with:nil];
        if (OWN->descriptor)
            let_go(OWN->descriptor);
        pthread_mutex_destroy(&OWN->lock);
        free(OWN);
    }
    [super dealloc];
}
- (int)tq_file {
    pthread_mutex_lock(&OWN->lock);
    int number = OWN->descriptor ? OWN->descriptor->number : -1;
    pthread_mutex_unlock(&OWN->lock);
    if (number < 0)
        errno = EBADF;
    return number;
}
- (int)fileDescriptor {
    int file = [self tq_file];
    if (file < 0)
        raise_closed(self, _cmd, EBADF);
    return file;
}

- (NSData *)availableData {
    int file = [self tq_file];
    struct stat found;
    NSData *data = file < 0 ? nil : read_data(file, NSUIntegerMax, fstat(file, &found) || !S_ISREG(found.st_mode));
    if (!data)
        raise_closed(self, _cmd, errno);
    return data;
}

/* ---- With errors */

#define OPEN_OR(ANSWER, WRITES)                                                                     \
    int file = [self tq_file];                                                                      \
    if (file < 0) {                                                                                 \
        fail(error, WRITES);                                                                        \
        return ANSWER;                                                                              \
    }
- (NSData *)readDataToEndOfFileAndReturnError:(NSError **)error { return [self readDataUpToLength:NSUIntegerMax error:error]; }
- (NSData *)readDataUpToLength:(NSUInteger)length error:(NSError **)error {
    OPEN_OR(nil, false)
    NSData *data = read_data(file, length, false);
    return data ? data : fail(error, false);
}
- (BOOL)writeData:(NSData *)data error:(NSError **)error {
    OPEN_OR(NO, true)
    const char *bytes = [data bytes];
    for (NSUInteger left = [data length]; left;) {
        ssize_t count = write(file, bytes, left);
        if (count < 0 && errno == EAGAIN) {
            poll(&(struct pollfd){.fd = file, .events = POLLOUT}, 1, -1);
        } else if (count < 0 && errno != EINTR) {
            fail(error, true);
            return NO;
        } else if (count > 0) {
            bytes += count;
            left -= (NSUInteger)count;
        }
    }
    return YES;
}
static BOOL seek(int file, long long offset, int whence, unsigned long long *place, NSError **error) {
    off_t found = lseek(file, offset, whence);
    if (found < 0) {
        fail(error, false);
        return NO;
    }
    if (place)
        *place = (unsigned long long)found;
    return YES;
}
- (BOOL)getOffset:(unsigned long long *)offset error:(NSError **)error {
    OPEN_OR(NO, false)
    return seek(file, 0, SEEK_CUR, offset, error);
}
- (BOOL)seekToEndReturningOffset:(unsigned long long *)offset error:(NSError **)error {
    OPEN_OR(NO, false)
    return seek(file, 0, SEEK_END, offset, error);
}
- (BOOL)seekToOffset:(unsigned long long)offset error:(NSError **)error {
    OPEN_OR(NO, false)
    return seek(file, (long long)offset, SEEK_SET, NULL, error);
}
- (BOOL)truncateAtOffset:(unsigned long long)offset error:(NSError **)error {
    OPEN_OR(NO, true)
    if (ftruncate(file, (off_t)offset)) {
        fail(error, true);
        return NO;
    }
    return seek(file, (long long)offset, SEEK_SET, NULL, error);
}
- (BOOL)synchronizeAndReturnError:(NSError **)error {
    OPEN_OR(NO, true)
    if (fsync(file) == 0 || errno == EINVAL || errno == ENOTSUP) /* a pipe has nothing to write out */
        return YES;
    fail(error, true);
    return NO;
}
- (BOOL)closeAndReturnError:(NSError **)error {
    (void)error;
    [self tq_watch:0 with:nil];
    [self tq_watch:1 with:nil];
    pthread_mutex_lock(&OWN->lock);
    TqDescriptor *descriptor = OWN->descriptor;
    OWN->descriptor = NULL;
    if (descriptor && !descriptor->closes)
        descriptor->closes = descriptor->number > 2; /* the program's own word closes what dealloc would not */
    pthread_mutex_unlock(&OWN->lock);
    if (descriptor)
        let_go(descriptor);
    return YES;
}

/* ---- Watching */

- (void)tq_watch:(int)which with:(void (^)(NSFileHandle *))block {
    TqWatch *made = NULL;
    TqDescriptor *descriptor = NULL;
    pthread_mutex_lock(&OWN->lock);
    TqWatch *old = OWN->watches[which];
    OWN->watches[which] = NULL;
    if (block && OWN->descriptor) {
        descriptor = OWN->descriptor;
        atomic_fetch_add(&descriptor->users, 1);
        made = calloc(1, sizeof *made);
        made->block = [block copy];
        objc_initWeak(&made->handle, self);
        dispatch_source_type_t type = which ? DISPATCH_SOURCE_TYPE_WRITE : DISPATCH_SOURCE_TYPE_READ;
        dispatch_queue_t queue = dispatch_queue_create("org.tiqsi.file-handle", NULL);
        made->source = dispatch_source_create(type, (uintptr_t)descriptor->number, 0, queue);
        dispatch_release(queue);
        OWN->watches[which] = made;
    }
    pthread_mutex_unlock(&OWN->lock);
    if (made) {
        dispatch_source_set_event_handler(made->source, ^{
            NSFileHandle *handle = objc_loadWeakRetained(&made->handle);
            if (!handle)
                return;
            bool again;
            do {
                @autoreleasepool {
                    made->block(handle);
                }
                again = false;
#ifndef __APPLE__ /* elsewhere libdispatch may tell of the end together with the last bytes, and then no more */
                struct pollfd state = {descriptor->number, POLLIN, 0};
                again = !which && !dispatch_source_testcancel(made->source) && poll(&state, 1, 0) > 0 && state.revents & POLLHUP;
#endif
            } while (again);
            [handle release];
        });
        dispatch_source_set_cancel_handler(made->source, ^{
            objc_destroyWeak(&made->handle);
            [made->block release];
            free(made);
            let_go(descriptor);
        });
        dispatch_resume(made->source);
    }
    if (old) {
        dispatch_source_t source = old->source;
        dispatch_source_cancel(source);
        dispatch_release(source);
    }
}
static id block_of(NSFileHandle *self, int which) {
    TqHandle *own = self->_tq_handle;
    pthread_mutex_lock(&own->lock);
    id block = own->watches[which] ? [own->watches[which]->block retain] : nil;
    pthread_mutex_unlock(&own->lock);
    return [block autorelease];
}
- (void (^)(NSFileHandle *))readabilityHandler { return block_of(self, 0); }
- (void)setReadabilityHandler:(void (^)(NSFileHandle *))block { [self tq_watch:0 with:block]; }
- (void (^)(NSFileHandle *))writeabilityHandler { return block_of(self, 1); }
- (void)setWriteabilityHandler:(void (^)(NSFileHandle *))block { [self tq_watch:1 with:block]; }
@end

/* ---- With exceptions */

@implementation NSFileHandle (NSFileHandleRaising)
static void check(id self, SEL _cmd, NSError *error) {
    int number = [[[error userInfo] objectForKey:NSUnderlyingErrorKey] code];
    if (error)
        raise_closed(self, _cmd, [self tq_file] < 0 ? EBADF : number);
}
- (NSData *)readDataToEndOfFile {
    NSError *error = nil;
    NSData *data = [self readDataToEndOfFileAndReturnError:&error];
    check(self, _cmd, error);
    return data;
}
- (NSData *)readDataOfLength:(NSUInteger)length {
    NSError *error = nil;
    NSData *data = [self readDataUpToLength:length error:&error];
    check(self, _cmd, error);
    return data;
}
- (void)writeData:(NSData *)data {
    NSError *error = nil;
    [self writeData:data error:&error];
    check(self, _cmd, error);
}
- (unsigned long long)offsetInFile {
    NSError *error = nil;
    unsigned long long offset = 0;
    [self getOffset:&offset error:&error];
    check(self, _cmd, error);
    return offset;
}
- (unsigned long long)seekToEndOfFile {
    NSError *error = nil;
    unsigned long long offset = 0;
    [self seekToEndReturningOffset:&offset error:&error];
    check(self, _cmd, error);
    return offset;
}
- (void)seekToFileOffset:(unsigned long long)offset {
    NSError *error = nil;
    [self seekToOffset:offset error:&error];
    check(self, _cmd, error);
}
- (void)truncateFileAtOffset:(unsigned long long)offset {
    NSError *error = nil;
    [self truncateAtOffset:offset error:&error];
    check(self, _cmd, error);
}
- (void)synchronizeFile {
    NSError *error = nil;
    [self synchronizeAndReturnError:&error];
    check(self, _cmd, error);
}
- (void)closeFile { [self closeAndReturnError:NULL]; }
@end

/* ---- Making */

/* What is written goes nowhere, and there is nothing to read. */
@interface TqNullHandle : NSFileHandle
@end
@implementation TqNullHandle
- (int)fileDescriptor { return -1; }
- (NSData *)availableData { return [NSData data]; }
- (NSData *)readDataUpToLength:(NSUInteger)length error:(NSError **)error {
    (void)length, (void)error;
    return [NSData data];
}
- (BOOL)writeData:(NSData *)data error:(NSError **)error {
    (void)data, (void)error;
    return YES;
}
- (BOOL)getOffset:(unsigned long long *)offset error:(NSError **)error {
    (void)error;
    if (offset)
        *offset = 0;
    return YES;
}
- (BOOL)seekToEndReturningOffset:(unsigned long long *)offset error:(NSError **)error { return [self getOffset:offset error:error]; }
- (BOOL)seekToOffset:(unsigned long long)offset error:(NSError **)error {
    (void)offset, (void)error;
    return YES;
}
- (BOOL)truncateAtOffset:(unsigned long long)offset error:(NSError **)error { return [self seekToOffset:offset error:error]; }
- (BOOL)synchronizeAndReturnError:(NSError **)error {
    (void)error;
    return YES;
}
@end

@implementation NSFileHandle (NSFileHandleCreation)
static id standard(int number) {
    static _Atomic(id) shared[4];
    id found = atomic_load(&shared[number]), none = nil;
    if (found)
        return found;
    found = number == 3 ? [[TqNullHandle alloc] init] : [[NSFileHandle alloc] initWithFileDescriptor:number closeOnDealloc:NO];
    if (atomic_compare_exchange_strong(&shared[number], &none, found))
        return found;
    [found release];
    return none;
}
+ (NSFileHandle *)fileHandleWithStandardInput { return standard(0); }
+ (NSFileHandle *)fileHandleWithStandardOutput { return standard(1); }
+ (NSFileHandle *)fileHandleWithStandardError { return standard(2); }
+ (NSFileHandle *)fileHandleWithNullDevice { return standard(3); }

static id open_at(Class class, NSString *path, int how, NSError **error) {
    char bytes[PATH_MAX];
    int file = -1;
    errno = ENOENT;
    if (TqFilePath((CFStringRef)path, bytes)) {
        file = open(bytes, how);
        struct stat found;
        if (file >= 0 && fstat(file, &found) == 0 && S_ISDIR(found.st_mode)) {
            close(file);
            file = -1;
            errno = EISDIR;
        }
    }
    if (file >= 0)
        return [[[class alloc] initWithFileDescriptor:file closeOnDealloc:YES] autorelease];
    if (error) /* a missing file has the code of writing, as on a Mac */
        *error = [(NSError *)TqFileErrorCreate(errno, errno == ENOENT || how != O_RDONLY, (CFStringRef)path, NULL) autorelease];
    return nil;
}
+ (instancetype)fileHandleForReadingAtPath:(NSString *)path { return open_at(self, path, O_RDONLY, NULL); }
+ (instancetype)fileHandleForWritingAtPath:(NSString *)path { return open_at(self, path, O_WRONLY, NULL); }
+ (instancetype)fileHandleForUpdatingAtPath:(NSString *)path { return open_at(self, path, O_RDWR, NULL); }
+ (instancetype)fileHandleForReadingFromURL:(NSURL *)url error:(NSError **)error { return open_at(self, [url path], O_RDONLY, error); }
+ (instancetype)fileHandleForWritingToURL:(NSURL *)url error:(NSError **)error { return open_at(self, [url path], O_WRONLY, error); }
+ (instancetype)fileHandleForUpdatingURL:(NSURL *)url error:(NSError **)error { return open_at(self, [url path], O_RDWR, error); }
- (instancetype)initWithFileDescriptor:(int)number { return [self initWithFileDescriptor:number closeOnDealloc:NO]; }
@end

/* ---- In the background. A thread of the system's waits, and the loop that asked is told. */

@implementation NSFileHandle (NSFileHandleAsynchronousAccess)
static void in_background(NSFileHandle *handle, NSArray *modes, NSString *name, NSDictionary *(^work)(int file)) {
    int file = [handle fileDescriptor];
    CFRunLoopRef loop = (CFRunLoopRef)CFRetain(CFRunLoopGetCurrent());
    NSArray *where = modes ? [modes copy] : [[NSArray alloc] initWithObjects:(NSString *)kCFRunLoopDefaultMode, nil];
    [handle retain];
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        @autoreleasepool {
            poll(&(struct pollfd){.fd = file, .events = POLLIN}, 1, -1);
            NSDictionary *info = work ? work(file) : [NSDictionary dictionary];
            CFRunLoopPerformBlock(loop, (CFTypeRef)where, ^{
                [[NSNotificationCenter defaultCenter] postNotificationName:name object:handle userInfo:info];
                [handle release];
            });
            CFRunLoopWakeUp(loop);
            CFRelease(loop);
            [where release];
        }
    });
}
static NSDictionary *what_was_read(int file, bool once) {
    NSData *data = read_data(file, NSUIntegerMax, once);
    int error = errno;
    if (data)
        return [NSDictionary dictionaryWithObject:data forKey:NSFileHandleNotificationDataItem];
    return [NSDictionary dictionaryWithObjectsAndKeys:[NSData data], NSFileHandleNotificationDataItem, [NSNumber numberWithInt:error],
                                                      @"NSFileHandleError", nil];
}
- (void)readInBackgroundAndNotifyForModes:(NSArray *)modes {
    in_background(self, modes, NSFileHandleReadCompletionNotification, ^(int file) { return what_was_read(file, true); });
}
- (void)readToEndOfFileInBackgroundAndNotifyForModes:(NSArray *)modes {
    in_background(self, modes, NSFileHandleReadToEndOfFileCompletionNotification, ^(int file) { return what_was_read(file, false); });
}
- (void)acceptConnectionInBackgroundAndNotifyForModes:(NSArray *)modes {
    in_background(self, modes, NSFileHandleConnectionAcceptedNotification, ^NSDictionary *(int file) {
        int accepted = accept(file, NULL, NULL);
        if (accepted < 0)
            return [NSDictionary dictionaryWithObject:[NSNumber numberWithInt:errno] forKey:@"NSFileHandleError"];
        NSFileHandle *made = [[[NSFileHandle alloc] initWithFileDescriptor:accepted closeOnDealloc:YES] autorelease];
        return [NSDictionary dictionaryWithObject:made forKey:NSFileHandleNotificationFileHandleItem];
    });
}
- (void)waitForDataInBackgroundAndNotifyForModes:(NSArray *)modes {
    in_background(self, modes, NSFileHandleDataAvailableNotification, NULL);
}
- (void)readInBackgroundAndNotify { [self readInBackgroundAndNotifyForModes:nil]; }
- (void)readToEndOfFileInBackgroundAndNotify { [self readToEndOfFileInBackgroundAndNotifyForModes:nil]; }
- (void)acceptConnectionInBackgroundAndNotify { [self acceptConnectionInBackgroundAndNotifyForModes:nil]; }
- (void)waitForDataInBackgroundAndNotify { [self waitForDataInBackgroundAndNotifyForModes:nil]; }
@end

@implementation NSPipe
+ (NSPipe *)pipe { return [[[self alloc] init] autorelease]; }
- (instancetype)init {
    int files[2];
    self = [super init];
    if (self && pipe(files)) {
        [self release];
        return nil;
    }
    if (self) {
        _tq_reading = [[NSFileHandle alloc] initWithFileDescriptor:files[0] closeOnDealloc:YES];
        _tq_writing = [[NSFileHandle alloc] initWithFileDescriptor:files[1] closeOnDealloc:YES];
    }
    return self;
}
- (void)dealloc {
    [_tq_reading release];
    [_tq_writing release];
    [super dealloc];
}
- (NSFileHandle *)fileHandleForReading { return [[_tq_reading retain] autorelease]; }
- (NSFileHandle *)fileHandleForWriting { return [[_tq_writing retain] autorelease]; }
@end
