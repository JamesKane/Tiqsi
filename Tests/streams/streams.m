/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/streams.md §2 to §5 */
#include "../Harness/tq.h"

#include <errno.h>
#include <unistd.h>
#include <CoreFoundation/CoreFoundation.h>
#import <Foundation/Foundation.h>
#include <errno.h>
#include <pthread.h>
#include <stdio.h>
#include <unistd.h>

static NSData *data(const char *text) { return [NSData dataWithBytes:text length:strlen(text)]; }
static uint8_t bytes[64];
#define READ(S, N) [(S) read:bytes maxLength:(N)]
#define WRITE(S, TEXT) [(S) write:(const uint8_t *)(TEXT) maxLength:strlen(TEXT)]

TEST(reading_memory, "+[NSInputStream inputStreamWithData:]") {
    NSInputStream *stream = [NSInputStream inputStreamWithData:data("hello")];
    EXPECT_UINT([stream streamStatus], NSStreamStatusNotOpen);
    EXPECT(![stream hasBytesAvailable]);
    EXPECT_INT(READ(stream, 2), -1);
    [stream open];
    EXPECT_UINT([stream streamStatus], NSStreamStatusOpen);
    EXPECT([stream hasBytesAvailable]);
    EXPECT_INT(READ(stream, 2), 2);
    EXPECT_BYTES(bytes, 2, "he", 2);
    EXPECT_INT(READ(stream, 0), 0);
    EXPECT_INT(READ(stream, 20), 3);
    EXPECT_BYTES(bytes, 3, "llo", 3);
    EXPECT_UINT([stream streamStatus], NSStreamStatusAtEnd);
    EXPECT(![stream hasBytesAvailable]);
    EXPECT_INT(READ(stream, 20), 0);
    [stream close];
    EXPECT_UINT([stream streamStatus], NSStreamStatusClosed);
    EXPECT_INT(READ(stream, 1), -1);
    [stream open];
    EXPECT_UINT([stream streamStatus], NSStreamStatusClosed);
    EXPECT_PTR([stream streamError], NULL);
    EXPECT_PTR([stream propertyForKey:@"tqt"], NULL);
    EXPECT_UINT(CFGetTypeID((CFTypeRef)stream), CFReadStreamGetTypeID());
}

TEST(reading_without_a_copy, "CFReadStreamGetBuffer") {
    CFReadStreamRef stream = CFReadStreamCreateWithBytesNoCopy(NULL, (const UInt8 *)"xyz", 3, kCFAllocatorNull);
    CFIndex count;
    EXPECT(CFReadStreamOpen(stream));
    const UInt8 *got = CFReadStreamGetBuffer(stream, 2, &count);
    EXPECT_BYTES(got, (size_t)count, "xy", 2);
    got = CFReadStreamGetBuffer(stream, 20, &count);
    EXPECT_BYTES(got, (size_t)count, "z", 1);
    EXPECT_INT(CFReadStreamGetStatus(stream), kCFStreamStatusAtEnd);
    CFReadStreamGetBuffer(stream, 20, &count);
    EXPECT_INT(count, 0);
    CFStreamError none = CFReadStreamGetError(stream);
    EXPECT(none.domain == 0 && none.error == 0);
    CFRelease(stream);
}

TEST(writing_memory, "+[NSOutputStream outputStreamToMemory]") {
    NSOutputStream *stream = [NSOutputStream outputStreamToMemory];
    EXPECT(![stream hasSpaceAvailable]);
    EXPECT_INT(WRITE(stream, "abc"), -1);
    [stream open];
    EXPECT([stream hasSpaceAvailable]);
    EXPECT_INT(WRITE(stream, "abc"), 3);
    EXPECT_INT(WRITE(stream, "de"), 2);
    EXPECT([[stream propertyForKey:NSStreamDataWrittenToMemoryStreamKey] isEqual:data("abcde")]);
    /* A write of nothing ends it. */
    EXPECT_INT(WRITE(stream, ""), 0);
    EXPECT_UINT([stream streamStatus], NSStreamStatusAtEnd);
    EXPECT_INT(WRITE(stream, "f"), -1);
    [stream close];
    EXPECT([[stream propertyForKey:NSStreamDataWrittenToMemoryStreamKey] isEqual:data("abcde")]);
    EXPECT_INT(WRITE(stream, "f"), -1);
}

TEST(writing_a_buffer, "+[NSOutputStream outputStreamToBuffer:capacity:]") {
    uint8_t room[5] = "....";
    NSOutputStream *stream = [NSOutputStream outputStreamToBuffer:room capacity:4];
    [stream open];
    EXPECT_INT(WRITE(stream, "abc"), 3);
    EXPECT_INT(WRITE(stream, "def"), -1);
    EXPECT_CSTR((char *)room, "abc.");
    EXPECT_UINT([stream streamStatus], NSStreamStatusError);
    EXPECT_INT([[stream streamError] code], ENOMEM);
    EXPECT([[[stream streamError] domain] isEqualToString:NSPOSIXErrorDomain]);
    EXPECT_INT(CFWriteStreamGetError((CFWriteStreamRef)stream).domain, kCFStreamErrorDomainPOSIX);
    EXPECT(![stream hasSpaceAvailable]);
}

/* ---- Events, as letters: o opened, b bytes, r room, e error, z end; and the status after it */

static char told[128];
static void note(unsigned long event, long status) {
    char text[8];
    snprintf(text, sizeof text, "%c%ld ", event == 1 ? 'o' : event == 2 ? 'b' : event == 4 ? 'r' : event == 8 ? 'e' : 'z', status);
    strncat(told, text, sizeof told - strlen(told) - 1);
}
@interface TqtDelegate : NSObject <NSStreamDelegate>
@end
@implementation TqtDelegate
- (void)stream:(NSStream *)stream handleEvent:(NSStreamEvent)event { note(event, (long)[stream streamStatus]); }
@end
static const char *turn(void) {
    static char last[128];
    told[0] = 0;
    CFRunLoopRunInMode(CFSTR("TqtStreams"), 0.005, false);
    strcpy(last, told);
    return last;
}

TEST(events_of_reading, "-[NSStreamDelegate stream:handleEvent:]") {
    TqtDelegate *delegate = [[[TqtDelegate alloc] init] autorelease];
    NSInputStream *stream = [NSInputStream inputStreamWithData:data("hello")];
    [stream setDelegate:delegate];
    EXPECT_PTR([stream delegate], delegate);
    [stream scheduleInRunLoop:[NSRunLoop currentRunLoop] forMode:@"TqtStreams"];
    [stream open];
    EXPECT_CSTR(turn(), "o2 b2 ");
    EXPECT_CSTR(turn(), ""); /* told once, until it is read */
    READ(stream, 2);
    EXPECT_CSTR(turn(), "b2 ");
    READ(stream, 9);
    EXPECT_CSTR(turn(), "z5 ");
    READ(stream, 9);
    EXPECT_CSTR(turn(), "");
    [stream close];
    EXPECT_CSTR(turn(), "");
}

TEST(events_of_writing, "-[NSStreamDelegate stream:handleEvent:]") {
    TqtDelegate *delegate = [[[TqtDelegate alloc] init] autorelease];
    uint8_t room[4];
    NSOutputStream *stream = [NSOutputStream outputStreamToBuffer:room capacity:4];
    [stream setDelegate:delegate];
    [stream scheduleInRunLoop:[NSRunLoop currentRunLoop] forMode:@"TqtStreams"];
    [stream open];
    EXPECT_CSTR(turn(), "o2 r2 ");
    WRITE(stream, "abc");
    EXPECT_CSTR(turn(), "r2 ");
    WRITE(stream, "def");
    EXPECT_CSTR(turn(), "e7 ");
    [stream close];
    /* One that has left the loop is told nothing. */
    stream = [NSOutputStream outputStreamToMemory];
    [stream setDelegate:delegate];
    [stream scheduleInRunLoop:[NSRunLoop currentRunLoop] forMode:@"TqtStreams"];
    [stream removeFromRunLoop:[NSRunLoop currentRunLoop] forMode:@"TqtStreams"];
    [stream open];
    EXPECT_CSTR(turn(), "");
}

/* ---- A bound pair */

static void on_read(CFReadStreamRef stream, CFStreamEventType type, void *info) {
    EXPECT_PTR(info, told);
    strcat(told, "R"), note(type, CFReadStreamGetStatus(stream));
}
static void on_write(CFWriteStreamRef stream, CFStreamEventType type, void *info) {
    (void)info;
    strcat(told, "W"), note(type, CFWriteStreamGetStatus(stream));
}
#define PUT(W, TEXT) CFWriteStreamWrite((W), (const UInt8 *)(TEXT), (CFIndex)strlen(TEXT))

TEST(bound_pair, "CFStreamCreateBoundPair") {
    CFReadStreamRef in;
    CFWriteStreamRef out;
    CFStreamCreateBoundPair(NULL, &in, &out, 4);
    EXPECT(CFReadStreamOpen(in) && CFWriteStreamOpen(out));
    EXPECT(!CFReadStreamHasBytesAvailable(in) && CFWriteStreamCanAcceptBytes(out));
    EXPECT_INT(PUT(out, "abc"), 3);
    EXPECT(CFReadStreamHasBytesAvailable(in) && CFWriteStreamCanAcceptBytes(out));
    EXPECT_INT(PUT(out, "def"), 1); /* what fits */
    EXPECT(!CFWriteStreamCanAcceptBytes(out));
    EXPECT_INT(CFReadStreamRead(in, bytes, 2), 2);
    EXPECT(CFWriteStreamCanAcceptBytes(out));
    CFWriteStreamClose(out);
    EXPECT_INT(CFReadStreamRead(in, bytes, 20), 2);
    EXPECT_BYTES(bytes, 2, "cd", 2);
    EXPECT_INT(CFReadStreamGetStatus(in), kCFStreamStatusOpen);
    EXPECT_INT(CFReadStreamRead(in, bytes, 20), 0);
    EXPECT_INT(CFReadStreamGetStatus(in), kCFStreamStatusAtEnd);
    CFRelease(in), CFRelease(out);
    CFStreamCreateBoundPair(NULL, &in, &out, 4);
    CFReadStreamOpen(in), CFWriteStreamOpen(out);
    CFReadStreamClose(in);
    EXPECT_INT(PUT(out, "abc"), -1);
    CFRelease(in), CFRelease(out);
}

TEST(events_of_a_pair, "CFReadStreamSetClient") {
    CFReadStreamRef in;
    CFWriteStreamRef out;
    CFStreamCreateBoundPair(NULL, &in, &out, 4);
    CFStreamClientContext context = {0, told, NULL, NULL, NULL};
    EXPECT(CFReadStreamSetClient(in, 31, on_read, &context) && CFWriteStreamSetClient(out, 31, on_write, &context));
    CFReadStreamScheduleWithRunLoop(in, CFRunLoopGetCurrent(), CFSTR("TqtStreams"));
    CFWriteStreamScheduleWithRunLoop(out, CFRunLoopGetCurrent(), CFSTR("TqtStreams"));
    CFReadStreamOpen(in), CFWriteStreamOpen(out);
    const char *seen = turn();
    EXPECT(strstr(seen, "Ro2 ") && strstr(seen, "Wo2 Wr2 ") && !strstr(seen, "Rb"));
    PUT(out, "abc");
    seen = turn();
    EXPECT(strstr(seen, "Rb2 ") && strstr(seen, "Wr2 "));
    PUT(out, "d");
    EXPECT_CSTR(turn(), "Rb2 ");
    CFReadStreamRead(in, bytes, 2);
    seen = turn();
    EXPECT(strstr(seen, "Rb2 ") && strstr(seen, "Wr2 "));
    CFReadStreamRead(in, bytes, 9);
    EXPECT_CSTR(turn(), "Wr2 ");
    CFWriteStreamClose(out);
    EXPECT_CSTR(turn(), "Rb2 ");
    EXPECT_INT(CFReadStreamRead(in, bytes, 9), 0);
    EXPECT_INT(CFReadStreamGetStatus(in), kCFStreamStatusOpen);
    told[0] = 0;
    CFRunLoopRunInMode(CFSTR("TqtStreams"), 0.005, false);
    EXPECT(strncmp(told, "Rz", 2) == 0);
    CFReadStreamClose(in);
    CFRelease(in), CFRelease(out);
}

static void *writes(void *stream) {
    usleep(1000);
    for (const char *each = "a long line, longer than the pair"; *each; each++)
        CFWriteStreamWrite(stream, (const UInt8 *)each, 1);
    CFWriteStreamClose(stream);
    return NULL;
}
TEST(pair_in_two_threads, "CFStreamCreateBoundPair") {
    CFReadStreamRef in;
    CFWriteStreamRef out;
    CFStreamCreateBoundPair(NULL, &in, &out, 5);
    CFReadStreamOpen(in), CFWriteStreamOpen(out);
    pthread_t thread;
    pthread_create(&thread, NULL, writes, out);
    char text[64] = "";
    CFIndex length = 0, count;
    while ((count = CFReadStreamRead(in, (UInt8 *)text + length, 63 - length)) > 0)
        length += count;
    pthread_join(thread, NULL);
    EXPECT_CSTR(text, "a long line, longer than the pair");
    CFRelease(in), CFRelease(out);
}

TEST(events_on_a_queue, "CFReadStreamSetDispatchQueue") {
    CFReadStreamRef in = CFReadStreamCreateWithBytesNoCopy(NULL, (const UInt8 *)"x", 1, kCFAllocatorNull);
    CFStreamClientContext context = {0, told, NULL, NULL, NULL};
    dispatch_queue_t queue = dispatch_queue_create("tqt", NULL);
    told[0] = 0;
    CFReadStreamSetClient(in, kCFStreamEventHasBytesAvailable, on_read, &context);
    CFReadStreamSetDispatchQueue(in, queue);
    CFReadStreamOpen(in);
    for (int i = 0; i < 1000; i++) {
        __block bool done = false;
        dispatch_sync(queue, ^{ done = told[0] != 0; });
        if (done)
            break;
        usleep(100);
    }
    EXPECT_CSTR(told, "Rb2 ");
    CFReadStreamSetDispatchQueue(in, NULL);
    CFReadStreamClose(in);
    CFRelease(in);
    dispatch_release(queue);
}

/* ---- A program's own */

@interface TqtStream : NSInputStream {
    NSUInteger _turns;
    NSStreamStatus _status;
}
@end
@implementation TqtStream
- (void)open { _status = NSStreamStatusOpen; }
- (void)close { _status = NSStreamStatusClosed; }
- (NSStreamStatus)streamStatus { return _status; }
- (NSError *)streamError { return nil; }
- (NSInteger)read:(uint8_t *)buffer maxLength:(NSUInteger)length {
    if (_turns++ == 2)
        return 0;
    memset(buffer, 'z', length);
    return (NSInteger)length;
}
- (BOOL)hasBytesAvailable { return _turns < 2; }
@end
TEST(program_stream, "CFReadStreamRead") {
    TqtStream *mine = [[[TqtStream alloc] initWithData:data("")] autorelease];
    CFReadStreamRef stream = (CFReadStreamRef)mine;
    EXPECT_UINT(CFGetTypeID(stream), CFReadStreamGetTypeID());
    EXPECT(CFReadStreamOpen(stream));
    EXPECT_INT(CFReadStreamGetStatus(stream), kCFStreamStatusOpen);
    EXPECT_INT(CFReadStreamRead(stream, bytes, 3), 3);
    EXPECT_BYTES(bytes, 3, "zzz", 3);
    EXPECT(CFReadStreamHasBytesAvailable(stream));
    EXPECT_INT(CFReadStreamRead(stream, bytes, 3), 3);
    EXPECT(!CFReadStreamHasBytesAvailable(stream));
    EXPECT_INT(CFReadStreamRead(stream, bytes, 3), 0);
    EXPECT_PTR(CFReadStreamCopyError(stream), NULL);
    CFReadStreamClose(stream);
    EXPECT_INT(CFReadStreamGetStatus(stream), kCFStreamStatusClosed);
}

/* ---- On files */

TEST(streams_on_files, "CFReadStreamCreateWithFile") {
    chdir(tq_scratch());
    uint8_t bytes[16];
#define ON(APPENDS) [NSOutputStream outputStreamToFileAtPath:@"f" append:APPENDS]
    NSOutputStream *out = ON(NO);
    EXPECT(access("f", F_OK) != 0);
    [out open];
    EXPECT_INT([out write:(const uint8_t *)"abc" maxLength:3], 3);
    EXPECT([[out propertyForKey:NSStreamFileCurrentOffsetKey] isEqual:@3]);
    EXPECT([out setProperty:@1 forKey:NSStreamFileCurrentOffsetKey] && [out write:(const uint8_t *)"X" maxLength:1] == 1);
    [out close];
    out = ON(YES);
    [out open];
    EXPECT_INT([out write:(const uint8_t *)"+" maxLength:1], 1);
    EXPECT_PTR([out propertyForKey:NSStreamFileCurrentOffsetKey], NULL);
    [out close];

    CFReadStreamRef in = CFReadStreamCreateWithFile(NULL, (CFURLRef)[NSURL fileURLWithPath:@"f"]);
    EXPECT(CFReadStreamOpen(in) && CFReadStreamHasBytesAvailable(in));
    EXPECT_INT(CFReadStreamRead(in, bytes, 2), 2);
    EXPECT(CFReadStreamSetProperty(in, kCFStreamPropertyFileCurrentOffset, (CFTypeRef)@0));
    EXPECT_INT(CFReadStreamRead(in, bytes, 16), 4);
    EXPECT_BYTES(bytes, 4, "aXc+", 4);
    EXPECT_INT(CFReadStreamGetStatus(in), kCFStreamStatusOpen);
    EXPECT_INT(CFReadStreamRead(in, bytes, 16), 0);
    EXPECT_INT(CFReadStreamGetStatus(in), kCFStreamStatusAtEnd);
    CFReadStreamClose(in);
    CFRelease(in);

    NSInputStream *none = [NSInputStream inputStreamWithFileAtPath:@"none"];
    [none open];
    EXPECT_UINT([none streamStatus], NSStreamStatusError);
    EXPECT_INT([[none streamError] code], ENOENT);
    EXPECT_PTR(CFReadStreamCreateWithFile(NULL, (CFURLRef)[NSURL URLWithString:@"http://h/"]), NULL);
}
