/* SPDX-License-Identifier: BSD-2-Clause */
/* Tasks that exchange messages (docs/lld/url-session.md §8). */
#include <errno.h>
#include <stdlib.h>
#include <string.h>

#include "TqRuntime.h"
#include "TqSession.h"

enum { MostWaiting = 4 * 1024 * 1024, SecondsToClose = 5 };

@implementation NSURLSessionWebSocketMessage
- (instancetype)initWithData:(NSData *)data {
    if ((self = [super init]))
        _tq_content = [data copy];
    return self;
}
- (instancetype)initWithString:(NSString *)string {
    if ((self = [super init])) {
        _tq_content = [string copy];
        _tq_type = NSURLSessionWebSocketMessageTypeString;
    }
    return self;
}
- (void)dealloc {
    [_tq_content release];
    [super dealloc];
}
- (NSURLSessionWebSocketMessageType)type { return _tq_type; }
- (NSData *)data { return _tq_type == NSURLSessionWebSocketMessageTypeData ? _tq_content : nil; }
- (NSString *)string { return _tq_type == NSURLSessionWebSocketMessageTypeString ? _tq_content : nil; }
@end

/* The transport's owner. */
@interface TqSocketEnd : NSObject {
@package
    NSURLSessionWebSocketTask *_task; /* W */
    dispatch_queue_t _work;
}
@end

struct TqWebSocket {
    NSInteger maximum;  /* these three under the task's lock */
    NSURLSessionWebSocketCloseCode code;
    NSData *reason;
    /* W */
    TqSocketEnd *end;
    TqTransfer *transfer;
    bool open, closing; /* closing: our frame of closing has gone */
    NSMutableArray *early;    /* blocks, until it is open */
    NSMutableArray *messages, *receivers, *pings;
    NSUInteger waiting;       /* bytes of messages */
    bool paused;
    NSMutableData *message, *control;
    bool text;
};

#define OWN _tq_task
#define SOCKET _tq_socket
#define WORK (OWN->session->_tq_session->work)
#define LOCKED(...)                                                                                              \
    do {                                                                                                         \
        pthread_mutex_lock(&OWN->lock);                                                                          \
        __VA_ARGS__;                                                                                             \
        pthread_mutex_unlock(&OWN->lock);                                                                        \
    } while (0)

@interface NSURLSessionWebSocketTask (Events)
- (void)tq_opened:(NSDictionary *)fields status:(int)status;
- (void)tq_frame:(unsigned)kind bytes:(NSData *)data last:(bool)last;
- (void)tq_lost:(int)code;
@end

@implementation TqSocketEnd
- (void)dealloc {
    dispatch_release(_work);
    [super dealloc];
}
#define ON_WORK(...)                                                                                             \
    TqSocketEnd *self = owner;                                                                                   \
    dispatch_async(self->_work, ^{                                                                               \
        NSURLSessionWebSocketTask *task = [self->_task retain];                                                  \
        if (task) {                                                                                              \
            __VA_ARGS__;                                                                                         \
        }                                                                                                        \
        [task release];                                                                                          \
    })
static void on_head(void *owner, int status, const char *version, const char *lines, size_t length) {
    (void)version;
    @autoreleasepool {
        NSDictionary *fields = TqFieldsOfHead(lines, length);
        ON_WORK([task tq_opened:fields status:status]);
    }
}
static void on_frame(void *owner, unsigned kind, const void *bytes, size_t length, int64_t left) {
    @autoreleasepool {
        NSData *data = [NSData dataWithBytes:bytes length:length];
        ON_WORK([task tq_frame:kind bytes:data last:left == 0]);
    }
}
static void on_sent(void *owner, int64_t total) { (void)owner, (void)total; }
static void on_ended(void *owner, int code, const TqCertificate *certificates, int count) {
    (void)certificates, (void)count;
    ON_WORK([task tq_lost:code]);
}
static void on_gone(void *owner) { [(id)owner release]; }
@end

@implementation NSURLSessionWebSocketTask

- (instancetype)tq_initWithSession:(NSURLSession *)session kind:(TqTaskKind)kind request:(NSURLRequest *)request {
    if ((self = [super tq_initWithSession:session kind:kind request:request])) {
        SOCKET = calloc(1, sizeof *SOCKET);
        SOCKET->maximum = 1048576;
        SOCKET->early = [[NSMutableArray alloc] init];
        SOCKET->messages = [[NSMutableArray alloc] init];
        SOCKET->receivers = [[NSMutableArray alloc] init];
        SOCKET->pings = [[NSMutableArray alloc] init];
    }
    return self;
}
- (void)dealloc {
    if (SOCKET) {
        [SOCKET->reason release];
        [SOCKET->early release];
        [SOCKET->messages release];
        [SOCKET->receivers release];
        [SOCKET->pings release];
        [SOCKET->message release];
        [SOCKET->control release];
        free(SOCKET);
    }
    [super dealloc];
}

- (NSInteger)maximumMessageSize {
    NSInteger value;
    LOCKED(value = SOCKET->maximum);
    return value;
}
- (void)setMaximumMessageSize:(NSInteger)value { LOCKED(SOCKET->maximum = value); }
- (NSURLSessionWebSocketCloseCode)closeCode {
    NSURLSessionWebSocketCloseCode value;
    LOCKED(value = SOCKET->code);
    return value;
}
- (NSData *)closeReason {
    NSData *value;
    LOCKED(value = [SOCKET->reason retain]);
    return [value autorelease];
}

/* ---- Its life, on W */

- (void)tq_begin {
    NSURL *url = [[self currentRequest] URL];
    BOOL secure = [[[url scheme] lowercaseString] isEqual:@"wss"] || [[[url scheme] lowercaseString] isEqual:@"https"];
    if (!secure) {
        [self tq_startWithRule:TqTrustOfSystem key:nil];
        return;
    }
    TqDecideTrust(self, url, ^(int code, TqTrustRule rule, NSData *key) {
        if (code)
            [self tq_endWithCode:code];
        else if (!OWN->over)
            [self tq_startWithRule:rule key:key];
    });
}
- (void)tq_startWithRule:(TqTrustRule)rule key:(NSData *)key {
    NSURLSession *session = OWN->session;
    NSURLRequest *request = [self currentRequest];
    const TqConfiguration *values = [session->_tq_session->configuration tq_values];
    NSMutableDictionary *fields = TqFieldsOf(request, session);
    if ([request HTTPShouldHandleCookies] && values->cookies && !TqField(fields, @"Cookie"))
        [fields addEntriesFromDictionary:[NSHTTPCookie requestHeaderFieldsWithCookies:[values->cookie_storage cookiesForURL:[request URL]]]];
    TqTransferRequest transfer = {.length = TqNoBody, .trust = rule, .websocket = true, .method = "GET"};
    const char **lines;
    if (key)
        memcpy(transfer.key, [key bytes], 32);
    TqFillTransfer(&transfer, request, fields, session, &lines);
    NSString *text = [[request URL] absoluteString];
    if ([[text lowercaseString] hasPrefix:@"http"])
        text = [@"ws" stringByAppendingString:[text substringFromIndex:4]];
    transfer.url = [text UTF8String];
    static const TqTransferEvents events = {.head = on_head, .sent = on_sent, .frame = on_frame, .ended = on_ended, .gone = on_gone};
    SOCKET->end = [[TqSocketEnd alloc] init];
    SOCKET->end->_task = self;
    SOCKET->end->_work = WORK;
    dispatch_retain(WORK);
    SOCKET->transfer = TqTransferStart(&transfer, &events, [SOCKET->end retain]);
    free(lines);
}
- (void)tq_pause:(bool)paused {
    if (SOCKET->transfer)
        TqTransferPause(SOCKET->transfer, paused || SOCKET->paused);
}
- (void)tq_stop {
    if (!SOCKET->transfer)
        return;
    if (SOCKET->open && !SOCKET->closing)
        TqTransferSendFrame(SOCKET->transfer, TqFrameClose, NULL, 0);
    TqTransferAbandon(SOCKET->transfer);
    SOCKET->transfer = NULL;
    SOCKET->end->_task = nil;
    [SOCKET->end release];
    SOCKET->end = nil;
}
/* Why a message can no longer come: what went wrong with the task, or that it was closed or cancelled. */
- (NSError *)tq_reason {
    NSError *error = [self error];
    return error && [error code] != NSURLErrorCancelled ? error : [self tq_notConnected];
}
- (NSError *)tq_notConnected {
    NSURL *url = [[self currentRequest] URL];
    NSDictionary *info = url ? @{NSURLErrorFailingURLErrorKey: url, NSURLErrorFailingURLStringErrorKey: [url absoluteString]} : nil;
    return [NSError errorWithDomain:NSPOSIXErrorDomain code:ENOTCONN userInfo:info];
}
- (void)tq_tellEnd:(NSError *)error {
    NSError *none = [self tq_reason];
    for (void (^handler)(NSURLSessionWebSocketMessage *, NSError *) in SOCKET->receivers)
        [self tq_call:^{ handler(nil, none); }];
    for (void (^handler)(NSError *) in SOCKET->pings)
        [self tq_call:^{ handler(none); }];
    [SOCKET->receivers removeAllObjects];
    [SOCKET->pings removeAllObjects];
    NSArray *early = SOCKET->early;
    SOCKET->early = nil;
    for (dispatch_block_t block in early) /* each finds that it is over */
        block();
    [early release];
    [super tq_tellEnd:error];
}

- (void)tq_opened:(NSDictionary *)fields status:(int)status {
    NSURLSession *session = OWN->session;
    NSHTTPURLResponse *response = [[[NSHTTPURLResponse alloc] initWithURL:[[self currentRequest] URL] statusCode:status HTTPVersion:@"HTTP/1.1" headerFields:fields] autorelease];
    [self tq_setResponse:response];
    if (status != 101)
        return;
    SOCKET->open = true;
    NSString *protocol = [response valueForHTTPHeaderField:@"Sec-WebSocket-Protocol"];
    [self tq_call:^{
        [[self tq_delegateFor:@selector(URLSession:webSocketTask:didOpenWithProtocol:)] URLSession:session webSocketTask:self didOpenWithProtocol:protocol];
    }];
    NSArray *early = [SOCKET->early autorelease];
    SOCKET->early = nil;
    for (dispatch_block_t block in early)
        block();
}
- (void)tq_lost:(int)code {
    if (SOCKET->closing && [self closeCode])
        [self tq_closed];
    else
        [self tq_endWithCode:code ? code : SOCKET->open ? NSURLErrorNetworkConnectionLost : NSURLErrorBadServerResponse];
}
- (void)tq_closed {
    NSURLSession *session = OWN->session;
    NSURLSessionWebSocketCloseCode code = [self closeCode];
    NSData *reason = [self closeReason];
    [self tq_call:^{
        [[self tq_delegateFor:@selector(URLSession:webSocketTask:didCloseWithCode:reason:)] URLSession:session webSocketTask:self didCloseWithCode:code reason:reason];
    }];
    [self tq_end:nil];
}
/* A frame of closing: two bytes of a code, and the reason. */
static NSData *closing(NSURLSessionWebSocketCloseCode code, NSData *reason) {
    uint8_t number[2] = {(uint8_t)(code >> 8), (uint8_t)code};
    NSMutableData *data = [NSMutableData dataWithBytes:number length:code ? 2 : 0];
    if (code && reason)
        [data appendData:[reason length] > 123 ? [reason subdataWithRange:NSMakeRange(0, 123)] : reason];
    return data;
}
- (void)tq_setCode:(NSURLSessionWebSocketCloseCode)code reason:(NSData *)reason {
    NSData *old;
    reason = [reason copy];
    LOCKED(SOCKET->code = code; old = SOCKET->reason; SOCKET->reason = reason);
    [old release];
    SOCKET->closing = true;
}
- (void)tq_closeWith:(NSURLSessionWebSocketCloseCode)code reason:(NSData *)reason {
    SOCKET->closing = true;
    NSData *frame = closing(code == NSURLSessionWebSocketCloseCodeNoStatusReceived ? 0 : code, reason);
    TqTransferSendFrame(SOCKET->transfer, TqFrameClose, [frame bytes], [frame length]);
}

- (void)tq_frame:(unsigned)kind bytes:(NSData *)data last:(bool)last {
    if (kind & (TqFrameClose | TqFramePing | TqFramePong)) {
        if (!SOCKET->control)
            SOCKET->control = [[NSMutableData alloc] init];
        [SOCKET->control appendData:data];
        if (!last)
            return;
        NSData *whole = [SOCKET->control autorelease];
        SOCKET->control = nil;
        if (kind & TqFramePong && [SOCKET->pings count]) {
            void (^handler)(NSError *) = [SOCKET->pings objectAtIndex:0];
            [self tq_call:^{ handler(nil); }];
            [SOCKET->pings removeObjectAtIndex:0];
        }
        if (kind & TqFrameClose) {
            const uint8_t *bytes = [whole bytes];
            NSUInteger length = [whole length];
            if (!SOCKET->closing) /* the transport has answered */
                [self tq_setCode:length < 2 ? NSURLSessionWebSocketCloseCodeNoStatusReceived : (NSInteger)(bytes[0] << 8 | bytes[1])
                          reason:length > 2 ? [whole subdataWithRange:NSMakeRange(2, length - 2)] : nil];
            [self tq_closed];
        }
        return;
    }
    if (!SOCKET->message) {
        SOCKET->message = [[NSMutableData alloc] init];
        SOCKET->text = kind & TqFrameText;
    }
    [SOCKET->message appendData:data];
    NSInteger most = [self maximumMessageSize];
    if (most > 0 && [SOCKET->message length] > (NSUInteger)most) {
        [self tq_closeWith:NSURLSessionWebSocketCloseCodeMessageTooBig reason:nil];
        [self tq_end:[NSError errorWithDomain:NSPOSIXErrorDomain code:EMSGSIZE userInfo:nil]];
        return;
    }
    if (!last || kind & TqFrameContinues)
        return;
    NSMutableData *whole = [SOCKET->message autorelease];
    SOCKET->message = nil;
    NSURLSessionWebSocketMessage *message;
    if (SOCKET->text) {
        NSString *string = [[[NSString alloc] initWithData:whole encoding:NSUTF8StringEncoding] autorelease];
        if (!string) {
            [self tq_closeWith:NSURLSessionWebSocketCloseCodeInvalidFramePayloadData reason:nil];
            [self tq_endWithCode:NSURLErrorBadServerResponse];
            return;
        }
        message = [[[NSURLSessionWebSocketMessage alloc] initWithString:string] autorelease];
    } else
        message = [[[NSURLSessionWebSocketMessage alloc] initWithData:whole] autorelease];
    if ([SOCKET->receivers count]) {
        void (^handler)(NSURLSessionWebSocketMessage *, NSError *) = [SOCKET->receivers objectAtIndex:0];
        [self tq_call:^{ handler(message, nil); }];
        [SOCKET->receivers removeObjectAtIndex:0];
        return;
    }
    [SOCKET->messages addObject:@[message, @([whole length])]];
    SOCKET->waiting += [whole length];
    if (SOCKET->waiting > MostWaiting && !SOCKET->paused) {
        SOCKET->paused = true;
        TqTransferPause(SOCKET->transfer, true);
    }
}

/* ---- What a program asks */

/* Now, or once it is open. A block that comes late finds the task over. */
- (void)tq_whenOpen:(dispatch_block_t)block {
    dispatch_async(WORK, ^{
        if (SOCKET->open || OWN->over)
            block();
        else
            [SOCKET->early addObject:[[block copy] autorelease]];
    });
}
- (void)sendMessage:(NSURLSessionWebSocketMessage *)message completionHandler:(void (^)(NSError *))handler {
    BOOL text = [message type] == NSURLSessionWebSocketMessageTypeString;
    NSData *data = text ? [[message string] dataUsingEncoding:NSUTF8StringEncoding] : [message data];
    [self tq_whenOpen:^{
        NSError *error = OWN->over || SOCKET->closing || !SOCKET->transfer ? [self tq_notConnected] : nil;
        if (!error)
            TqTransferSendFrame(SOCKET->transfer, text ? TqFrameText : TqFrameBinary, [data bytes], [data length]);
        if (handler)
            [self tq_call:^{ handler(error); }];
    }];
}
- (void)receiveMessageWithCompletionHandler:(void (^)(NSURLSessionWebSocketMessage *, NSError *))handler {
    dispatch_async(WORK, ^{
        if ([SOCKET->messages count]) {
            NSArray *first = [SOCKET->messages objectAtIndex:0];
            NSURLSessionWebSocketMessage *message = [first objectAtIndex:0];
            [self tq_call:^{ handler(message, nil); }];
            SOCKET->waiting -= [[first objectAtIndex:1] unsignedIntegerValue];
            [SOCKET->messages removeObjectAtIndex:0];
            if (SOCKET->paused && SOCKET->waiting < MostWaiting / 2) {
                SOCKET->paused = false;
                if (SOCKET->transfer)
                    TqTransferPause(SOCKET->transfer, false);
            }
        } else if (OWN->over) {
            NSError *error = [self tq_reason];
            [self tq_call:^{ handler(nil, error); }];
        } else
            [SOCKET->receivers addObject:[[handler copy] autorelease]];
    });
}
- (void)sendPingWithPongReceiveHandler:(void (^)(NSError *))handler {
    [self tq_whenOpen:^{
        if (OWN->over || !SOCKET->transfer) {
            NSError *error = [self tq_notConnected];
            [self tq_call:^{ handler(error); }];
            return;
        }
        [SOCKET->pings addObject:[[handler copy] autorelease]];
        /* With something in it, as a Mac's. */
        uint32_t number = arc4random();
        TqTransferSendFrame(SOCKET->transfer, TqFramePing, &number, sizeof number);
    }];
}
- (void)cancelWithCloseCode:(NSURLSessionWebSocketCloseCode)code reason:(NSData *)reason {
    LOCKED(if (OWN->state != NSURLSessionTaskStateCompleted) OWN->state = NSURLSessionTaskStateCanceling);
    dispatch_async(WORK, ^{
        if (OWN->over || SOCKET->closing)
            return;
        if (!SOCKET->open) {
            [self tq_endWithCode:NSURLErrorCancelled];
            return;
        }
        [self tq_setCode:code reason:reason];
        [self tq_closeWith:code reason:reason];
        /* For the other side's frame. */
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, SecondsToClose * (int64_t)NSEC_PER_SEC), WORK, ^{
            if (!OWN->over)
                [self tq_closed];
        });
    });
}

@end
