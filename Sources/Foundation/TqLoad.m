/* SPDX-License-Identifier: BSD-2-Clause */
/* What loads a task (docs/lld/url-session.md §1 and §3 to §7). */
#include <fcntl.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "TqDigest.h"
#include "TqRuntime.h"
#include "TqSession.h"

enum { MostRedirects = 20, MostPending = 512 * 1024 };

#define TASK ([_task tq_task])
#define SESSION ([_task tq_task]->session)
#define VALUES ([SESSION->_tq_session->configuration tq_values])
#define LOCKED(...)                                                                                              \
    do {                                                                                                         \
        TqTask *own_ = TASK;                                                                                     \
        pthread_mutex_lock(&own_->lock);                                                                         \
        __VA_ARGS__;                                                                                             \
        pthread_mutex_unlock(&own_->lock);                                                                       \
    } while (0)

/* ---- The loader's thread */

static CFRunLoopRef loader;
static void never(void *info) { (void)info; }
void TqPerformOnLoader(dispatch_block_t block) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_semaphore_t ready = dispatch_semaphore_create(0);
        NSThread *thread = [[NSThread alloc] initWithBlock:^{
            CFRunLoopSourceContext context = {.perform = never};
            CFRunLoopSourceRef source = CFRunLoopSourceCreate(NULL, 0, &context); /* so that the loop does not end */
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, kCFRunLoopDefaultMode);
            loader = CFRunLoopGetCurrent();
            dispatch_semaphore_signal(ready);
            for (;;)
                CFRunLoopRunInMode(kCFRunLoopDefaultMode, 1e9, false);
        }];
        [thread setName:@"tiqsi.protocols"];
        [thread start];
        [thread release];
        dispatch_semaphore_wait(ready, DISPATCH_TIME_FOREVER);
        dispatch_release(ready);
    });
    CFRunLoopPerformBlock(loader, kCFRunLoopDefaultMode, block);
    CFRunLoopWakeUp(loader);
}

/* ---- The cache's rules (RFC 9111), as far as a cache in one process needs them */

static NSString *directive(NSString *line, NSString *name) {
    for (NSString *piece in [line componentsSeparatedByString:@","]) {
        piece = [piece stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        NSUInteger equals = [piece rangeOfString:@"="].location;
        if (![(equals == NSNotFound ? piece : [piece substringToIndex:equals]) caseInsensitiveCompare:name])
            return equals == NSNotFound ? @"" : [piece substringFromIndex:equals + 1];
    }
    return nil;
}
static bool may_keep(NSURLRequest *request, NSHTTPURLResponse *response) {
    NSString *control = [response valueForHTTPHeaderField:@"Cache-Control"], *vary = [response valueForHTTPHeaderField:@"Vary"];
    NSInteger status = [response statusCode];
    return [[request HTTPMethod] isEqual:@"GET"] && !directive(control, @"no-store") && !directive([request valueForHTTPHeaderField:@"Cache-Control"], @"no-store") &&
           ![request valueForHTTPHeaderField:@"Range"] && ![request valueForHTTPHeaderField:@"Authorization"] &&
           (!vary || ![vary caseInsensitiveCompare:@"Accept-Encoding"]) &&
           (status == 200 || status == 203 || status == 300 || status == 301 || status == 308 || status == 404 || status == 410);
}
static bool is_fresh(NSCachedURLResponse *kept) {
    NSHTTPURLResponse *response = (NSHTTPURLResponse *)[kept response];
    if (![response isKindOfClass:[NSHTTPURLResponse class]])
        return true;
    NSString *control = [response valueForHTTPHeaderField:@"Cache-Control"], *age = directive(control, @"max-age");
    if (directive(control, @"no-cache"))
        return false;
    double old = CFAbsoluteTimeGetCurrent() - kept->_tq_time + [[response valueForHTTPHeaderField:@"Age"] doubleValue];
    if (age)
        return old < [age doubleValue];
    NSDate *expires = TqDateOfHTTP([response valueForHTTPHeaderField:@"Expires"]), *date = TqDateOfHTTP([response valueForHTTPHeaderField:@"Date"]);
    return expires && (date ? old < [expires timeIntervalSinceDate:date] : [expires timeIntervalSinceNow] > 0);
}

@implementation TqLoad

- (void)dealloc {
    [_task release];
    [_request release];
    [_protocol release];
    [_later release];
    [_cached release];
    [_kept release];
    [super dealloc];
}

static Class class_for(NSURLSessionTask *task) {
    NSURLSession *session = [task tq_task]->session;
    NSMutableArray *classes = [NSMutableArray array];
    if (session->_tq_session->registered)
        [classes addObjectsFromArray:[NSURLProtocol tq_registered]];
    [classes addObjectsFromArray:[session->_tq_session->configuration tq_values]->protocols];
    [classes addObjectsFromArray:TqBuiltInProtocols()];
    for (Class class in classes)
        if ([class canInitWithTask:task])
            return class;
    return Nil;
}

+ (void)startTask:(NSURLSessionTask *)task request:(NSURLRequest *)request {
    TqTask *own = [task tq_task];
    if (own->over)
        return;
    [task tq_setCurrent:request];
    Class class = [request URL] ? class_for(task) : Nil;
    if (!class) {
        [task tq_endWithCode:[request URL] ? NSURLErrorUnsupportedURL : NSURLErrorBadURL];
        return;
    }
    request = [class canonicalRequestForRequest:request];
    [task tq_setCurrent:request];

    TqLoad *load = [[[self alloc] init] autorelease];
    load->_task = [task retain];
    load->_request = [request copy];
    load->_later = [[NSMutableArray alloc] init];
    load->_ours = [TqBuiltInProtocols() containsObject:class];
    own->load = [load retain];

    const TqConfiguration *values = [own->session->_tq_session->configuration tq_values];
    NSURLRequestCachePolicy policy = [request cachePolicy] ? [request cachePolicy] : values->policy;
    NSCachedURLResponse *kept = own->kind == TqDownloadTask || policy == NSURLRequestReloadIgnoringLocalCacheData || policy == NSURLRequestReloadIgnoringLocalAndRemoteCacheData
                                    ? nil : [values->cache cachedResponseForRequest:request];
    BOOL whatever = policy == NSURLRequestReturnCacheDataElseLoad || policy == NSURLRequestReturnCacheDataDontLoad;
    if (kept && class == [TqHTTPProtocol class] && (whatever || (policy != NSURLRequestReloadRevalidatingCacheData && is_fresh(kept)))) {
        [load tq_serve:kept];
        return;
    }
    if (policy == NSURLRequestReturnCacheDataDontLoad) {
        [task tq_endWithCode:NSURLErrorResourceUnavailable];
        return;
    }
    load->_cached = [kept retain];
    load->_protocol = [[class alloc] initWithTask:task cachedResponse:kept client:load];
    if (!load->_protocol)
        [task tq_endWithCode:NSURLErrorUnknown];
    else if (load->_ours)
        [load->_protocol startLoading];
    else {
        NSURLProtocol *protocol = load->_protocol;
        TqPerformOnLoader(^{ [protocol startLoading]; });
    }
}

- (void)tq_serve:(NSCachedURLResponse *)kept {
    _served = YES;
    [self tq_gotResponse:[kept response] policy:[kept storagePolicy]];
    [self tq_event:^{ [self tq_gotData:[kept data]]; }];
    [self tq_event:^{ [self tq_finished]; }];
}

- (void)stop {
    if (_stopped)
        return;
    _stopped = YES;
    [_later removeAllObjects];
    /* The protocol holds its client, so this ends the ring. */
    NSURLProtocol *protocol = [_protocol autorelease];
    _protocol = nil;
    if (_ours)
        [protocol stopLoading];
    else if (protocol)
        TqPerformOnLoader(^{ [protocol stopLoading]; });
}
- (void)pause:(bool)paused {
    if (_ours && !_stopped)
        [_protocol tq_pause:paused];
}

/* ---- Events in order. One that awaits an answer closes the way for those after it. */

- (void)tq_event:(dispatch_block_t)event {
    if (_stopped)
        return;
    if (_closed || [_later count])
        [_later addObject:[[event copy] autorelease]];
    else
        event();
}
- (void)tq_open {
    _closed = NO;
    while (!_closed && !_stopped && [_later count]) {
        dispatch_block_t event = [[_later objectAtIndex:0] retain];
        [_later removeObjectAtIndex:0];
        event();
        [event release];
    }
}
- (void)tq_from:(dispatch_block_t)event {
    dispatch_async(SESSION->_tq_session->work, ^{ [self tq_event:event]; });
}
/* Closes the way until the block that is given to the caller has been called, once, by whatever thread. */
- (void (^)(id))tq_await:(void (^)(id answer))then {
    _closed = YES;
    dispatch_queue_t work = SESSION->_tq_session->work;
    __block bool answered = false;
    return [[^(id answer) {
        dispatch_async(work, ^{
            if (answered || self->_stopped)
                return;
            answered = true;
            self->_closed = NO;
            then(answer);
            if (!self->_closed)
                [self tq_open];
        });
    } copy] autorelease];
}

/* ---- What a protocol tells */

- (void)URLProtocol:(NSURLProtocol *)protocol wasRedirectedToRequest:(NSURLRequest *)request redirectResponse:(NSURLResponse *)response {
    [self tq_from:^{ [self tq_redirect:request response:response]; }];
}
- (void)tq_redirect:(NSURLRequest *)request response:(NSURLResponse *)response {
    NSURLSessionTask *task = _task;
    if (++TASK->redirects > MostRedirects) {
        [task tq_endWithCode:NSURLErrorHTTPTooManyRedirects];
        return;
    }
    void (^decided)(id) = ^(NSURLRequest *chosen) {
        if (!chosen) {
            [self tq_gotResponse:response policy:NSURLCacheStorageNotAllowed];
            return;
        }
        TqLoad *me = [self retain];
        [task tq_stop];
        [TqLoad startTask:task request:chosen];
        [me release];
    };
    id delegate = [task tq_delegateFor:@selector(URLSession:task:willPerformHTTPRedirection:newRequest:completionHandler:)];
    if (!delegate) {
        decided(request);
        return;
    }
    void (^answer)(id) = [self tq_await:decided];
    NSURLSession *session = SESSION;
    [task tq_call:^{
        [delegate URLSession:session task:task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:request completionHandler:^(NSURLRequest *chosen) { answer(chosen); }];
    }];
}

- (void)URLProtocol:(NSURLProtocol *)protocol cachedResponseIsValid:(NSCachedURLResponse *)response {
    [self tq_from:^{
        [self tq_gotResponse:[response response] policy:NSURLCacheStorageNotAllowed];
        [self tq_event:^{ [self tq_gotData:[response data]]; }];
    }];
}

- (void)URLProtocol:(NSURLProtocol *)protocol didReceiveResponse:(NSURLResponse *)response cacheStoragePolicy:(NSURLCacheStoragePolicy)policy {
    response = [[response copy] autorelease];
    [self tq_from:^{ [self tq_gotResponse:response policy:policy]; }];
}
- (void)tq_gotResponse:(NSURLResponse *)response policy:(NSURLCacheStoragePolicy)policy {
    NSURLSessionTask *task = _task;
    TqTask *own = TASK;
    int64_t length = [response expectedContentLength];
    [task tq_setResponse:response];
    LOCKED(own->to_receive = length; own->received = 0; [own->progress setTotalUnitCount:length > 0 ? length : -1]);
    _storage = policy;
    [_kept release];
    _kept = policy != NSURLCacheStorageNotAllowed && own->kind != TqDownloadTask && VALUES->cache ? [[NSMutableData alloc] init] : nil;
    if (own->kind == TqDownloadTask) {
        [self tq_openFile:response];
        return;
    }
    id delegate = own->handler ? nil : [task tq_delegateFor:@selector(URLSession:dataTask:didReceiveResponse:completionHandler:)];
    if (!delegate) {
        if (own->handler) {
            [own->data release];
            own->data = [[NSMutableData alloc] init];
        }
        [_protocol tq_proceed];
        return;
    }
    void (^answer)(id) = [self tq_await:^(NSNumber *disposition) {
        switch ([disposition integerValue]) {
            case NSURLSessionResponseCancel: [task tq_endWithCode:NSURLErrorCancelled]; break;
            case NSURLSessionResponseBecomeDownload: [self tq_becomeDownload:response]; break;
            default: [_protocol tq_proceed];
        }
    }];
    NSURLSession *session = SESSION;
    [task tq_call:^{
        [delegate URLSession:session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:response completionHandler:^(NSURLSessionResponseDisposition disposition) {
            answer([NSNumber numberWithInteger:disposition]);
        }];
    }];
}

/* Another task goes on with the load, under the same number. */
- (void)tq_becomeDownload:(NSURLResponse *)response {
    NSURLSessionTask *old = [[_task retain] autorelease];
    TqTask *from = TASK;
    NSURLSession *session = from->session;
    NSURLSessionDownloadTask *made = [[[NSURLSessionDownloadTask alloc] tq_initWithSession:session kind:TqDownloadTask request:[old originalRequest]] autorelease];
    TqTask *to = [made tq_task];
    to->identifier = from->identifier;
    to->started = true;
    to->state = NSURLSessionTaskStateRunning;
    to->sent = from->sent, to->to_send = from->to_send, to->to_receive = from->to_receive;
    [made tq_setCurrent:[old currentRequest]];
    [made tq_setResponse:response];
    [made setTaskDescription:[old taskDescription]];
    [made setDelegate:[old delegate]];
    to->timer = NULL;
    pthread_mutex_lock(&session->_tq_session->lock);
    [session->_tq_session->tasks addObject:made];
    pthread_mutex_unlock(&session->_tq_session->lock);
    to->load = from->load; /* with its hold */
    from->load = nil;
    [_kept release];
    _kept = nil;
    [_task release];
    _task = [made retain];
    [old tq_call:^{
        id delegate = [old tq_delegateFor:@selector(URLSession:dataTask:didBecomeDownloadTask:)];
        [delegate URLSession:session dataTask:(NSURLSessionDataTask *)old didBecomeDownloadTask:made];
    }];
    /* The old one is over, and its delegate hears no end. */
    from->over = true;
    if (from->timer) {
        dispatch_source_cancel(from->timer);
        dispatch_release(from->timer);
        from->timer = NULL;
    }
    pthread_mutex_lock(&from->lock);
    from->state = NSURLSessionTaskStateCompleted;
    pthread_mutex_unlock(&from->lock);
    [session tq_ended:old];
    /* What the new one tells comes after that call, which is in the old one's line. */
    void (^answer)(id) = [self tq_await:^(id answered) { (void)answered; [self tq_openFile:response]; }];
    [old tq_call:^{ answer(nil); }];
}

- (void)tq_openFile:(NSURLResponse *)response {
    TqTask *own = TASK;
    NSInteger status = [response isKindOfClass:[NSHTTPURLResponse class]] ? [(NSHTTPURLResponse *)response statusCode] : 200;
    if (own->output < 0 && own->path) { /* one that goes on */
        own->output = open([own->path fileSystemRepresentation], O_WRONLY | O_CLOEXEC | O_NOFOLLOW);
        off_t have = own->output < 0 ? -1 : lseek(own->output, 0, SEEK_END);
        int64_t offset = own->offset;
        if (status == 206 && have >= offset && !ftruncate(own->output, offset)) {
            lseek(own->output, 0, SEEK_END);
            int64_t length = [response expectedContentLength] < 0 ? -1 : [response expectedContentLength] + offset;
            LOCKED(own->received = own->written_told = offset; own->to_receive = length);
            NSURLSessionTask *task = _task;
            NSURLSession *session = own->session;
            [task tq_call:^{
                id delegate = [task tq_delegateFor:@selector(URLSession:downloadTask:didResumeAtOffset:expectedTotalBytes:)];
                [delegate URLSession:session downloadTask:(NSURLSessionDownloadTask *)task didResumeAtOffset:offset expectedTotalBytes:length];
            }];
            [_protocol tq_proceed];
            return;
        }
        if (own->output >= 0)
            close(own->output);
        own->output = -1;
        if (status == 206) { /* a part, and what comes before it is gone */
            [_task tq_endWithCode:NSURLErrorCannotOpenFile];
            return;
        }
        unlink([own->path fileSystemRepresentation]);
    } else if (own->output >= 0) {
        close(own->output);
        own->output = -1;
    }
    NSString *pattern = [NSTemporaryDirectory() stringByAppendingPathComponent:@"CFNetworkDownload_XXXXXX.tmp"];
    char *path = strdup([pattern fileSystemRepresentation]);
    own->output = mkostemps(path, 4, O_CLOEXEC);
    [own->path release];
    own->path = own->output < 0 ? nil : [[[NSFileManager defaultManager] stringWithFileSystemRepresentation:path length:strlen(path)] copy];
    free(path);
    if (own->output < 0)
        [_task tq_endWithCode:NSURLErrorCannotCreateFile];
    else
        [_protocol tq_proceed];
}

- (void)URLProtocol:(NSURLProtocol *)protocol didLoadData:(NSData *)data {
    data = [[data copy] autorelease];
    [self tq_from:^{ [self tq_gotData:data]; }];
}
- (void)tq_gotData:(NSData *)data {
    NSURLSessionTask *task = _task;
    TqTask *own = TASK;
    int64_t length = (int64_t)[data length];
    if (!length)
        return;
    LOCKED(own->received += length; [own->progress setCompletedUnitCount:own->received]);
    if (_kept) {
        if ([_kept length] + (NSUInteger)length > [VALUES->cache memoryCapacity] / 20) {
            [_kept release];
            _kept = nil;
        } else
            [_kept appendData:data];
    }
    if (own->kind == TqDownloadTask) {
        for (const char *from = [data bytes], *end = from + length; from < end;) {
            ssize_t done = write(own->output, from, (size_t)(end - from));
            if (done <= 0) {
                [task tq_endWithCode:NSURLErrorCannotWriteToFile];
                return;
            }
            from += done;
        }
        [self tq_tellWritten];
        return;
    }
    if (own->handler) {
        [own->data appendData:data];
        return;
    }
    id delegate = [task tq_delegateFor:@selector(URLSession:dataTask:didReceiveData:)];
    if (!delegate)
        return;
    bool first;
    NSUInteger pending;
    LOCKED(first = !own->pending; if (first) own->pending = [[NSMutableData alloc] init]; [own->pending appendData:data]; pending = [own->pending length]);
    if (pending > MostPending && !_slowed) {
        _slowed = true;
        [self pause:true];
    }
    if (!first)
        return;
    NSURLSession *session = own->session;
    [task tq_call:^{
        NSMutableData *all;
        pthread_mutex_lock(&own->lock);
        all = own->pending;
        own->pending = nil;
        pthread_mutex_unlock(&own->lock);
        [delegate URLSession:session dataTask:(NSURLSessionDataTask *)task didReceiveData:all];
        [all release];
        dispatch_async(session->_tq_session->work, ^{ [self delivered]; });
    }];
}
- (void)delivered {
    if (_slowed && !_stopped) {
        _slowed = false;
        if ([_task state] != NSURLSessionTaskStateSuspended)
            [self pause:false];
    }
}
- (void)tq_tellWritten {
    NSURLSessionTask *task = _task;
    TqTask *own = TASK;
    id delegate = own->handler ? nil : [task tq_delegateFor:@selector(URLSession:downloadTask:didWriteData:totalBytesWritten:totalBytesExpectedToWrite:)];
    bool first;
    LOCKED(first = !own->wrote; own->wrote = true);
    if (!delegate || !first)
        return;
    NSURLSession *session = own->session;
    [task tq_call:^{
        pthread_mutex_lock(&own->lock);
        int64_t total = own->received, before = own->written_told, expected = own->to_receive;
        own->wrote = false;
        own->written_told = total;
        pthread_mutex_unlock(&own->lock);
        [delegate URLSession:session downloadTask:(NSURLSessionDownloadTask *)task didWriteData:total - before totalBytesWritten:total totalBytesExpectedToWrite:expected];
    }];
}

- (void)URLProtocolDidFinishLoading:(NSURLProtocol *)protocol {
    [self tq_from:^{ [self tq_finished]; }];
}
- (void)tq_finished {
    NSURLSessionTask *task = _task;
    TqTask *own = TASK;
    NSURLResponse *response = [task response];
    if (!_kept || !response) {
        [task tq_end:nil];
        return;
    }
    NSCachedURLResponse *made = [[[NSCachedURLResponse alloc] initWithResponse:response data:_kept userInfo:nil storagePolicy:_storage] autorelease];
    NSURLRequest *request = _request;
    NSURLCache *cache = VALUES->cache;
    bool http = [response isKindOfClass:[NSHTTPURLResponse class]];
    void (^keep)(id) = ^(NSCachedURLResponse *chosen) {
        if (chosen && !_served && (!http || may_keep(request, (NSHTTPURLResponse *)response)))
            [cache storeCachedResponse:chosen forRequest:request];
        [task tq_end:nil];
    };
    id delegate = own->handler ? nil : [task tq_delegateFor:@selector(URLSession:dataTask:willCacheResponse:completionHandler:)];
    /* A Mac asks about these alone. */
    NSString *method = [request HTTPMethod];
    NSInteger status = http ? [(NSHTTPURLResponse *)response statusCode] : 0;
    bool asks = ([method isEqual:@"GET"] || [method isEqual:@"HEAD"] || [method isEqual:@"POST"]) && (status == 200 || status == 203 || status == 304 || status == 404 || status == 410);
    if (!delegate || !asks) {
        keep(made);
        return;
    }
    void (^answer)(id) = [self tq_await:keep];
    NSURLSession *session = own->session;
    [task tq_call:^{
        [delegate URLSession:session dataTask:(NSURLSessionDataTask *)task willCacheResponse:made completionHandler:^(NSCachedURLResponse *chosen) { answer(chosen); }];
    }];
}
/* Without a network a session may wait for one: the request is tried again every other second. */
- (BOOL)tq_waitsAfter:(NSError *)error {
    if (!VALUES->waits || [error code] != NSURLErrorNotConnectedToInternet || ![[error domain] isEqual:NSURLErrorDomain])
        return NO;
    NSURLSessionTask *task = _task;
    NSURLSession *session = SESSION;
    NSURLRequest *request = _request;
    if (!TASK->waiting)
        [task tq_call:^{
            [[task tq_delegateFor:@selector(URLSession:taskIsWaitingForConnectivity:)] URLSession:session taskIsWaitingForConnectivity:task];
        }];
    TASK->waiting = true;
    [task tq_stop];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * (int64_t)NSEC_PER_SEC), session->_tq_session->work, ^{ [TqLoad startTask:task request:request]; });
    return YES;
}
- (void)URLProtocol:(NSURLProtocol *)protocol didFailWithError:(NSError *)error {
    error = error ? error : TqLoadError(NSURLErrorUnknown, [_request URL], nil);
    [self tq_from:^{
        if (![self tq_waitsAfter:error])
            [_task tq_end:error];
    }];
}

/* ---- Bodies that go out */

- (void)sent:(int64_t)total {
    if (_stopped)
        return;
    NSURLSessionTask *task = _task;
    TqTask *own = TASK;
    id delegate = [task tq_delegateFor:@selector(URLSession:task:didSendBodyData:totalBytesSent:totalBytesExpectedToSend:)];
    int64_t before = own->sent_told, expected;
    own->sent_told = total;
    LOCKED(own->sent = total; expected = own->to_send);
    if (!delegate || own->handler)
        return;
    NSURLSession *session = own->session;
    [task tq_call:^{ [delegate URLSession:session task:task didSendBodyData:total - before totalBytesSent:total totalBytesExpectedToSend:expected]; }];
}
- (void)needStream:(void (^)(NSInputStream *))reply {
    NSURLSessionTask *task = _task;
    id delegate = [task tq_delegateFor:@selector(URLSession:task:needNewBodyStream:)];
    if (!delegate) {
        reply(nil);
        return;
    }
    void (^answer)(id) = [self tq_await:^(NSInputStream *stream) { reply(stream); }];
    NSURLSession *session = SESSION;
    [task tq_call:^{ [delegate URLSession:session task:task needNewBodyStream:^(NSInputStream *stream) { answer(stream); }]; }];
}

/* ---- Challenges */

- (void)URLProtocol:(NSURLProtocol *)protocol didCancelAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge {}
- (void)URLProtocol:(NSURLProtocol *)protocol didReceiveAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge {
    [self tq_from:^{ [self tq_challenge:challenge]; }];
}
- (void)tq_challenge:(NSURLAuthenticationChallenge *)challenge {
    NSURLSessionTask *task = _task;
    NSURLCredential *proposed = [challenge proposedCredential];
    void (^decided)(id) = ^(NSArray *answer) {
        NSURLCredential *credential = [answer count] > 1 ? [answer objectAtIndex:1] : nil;
        switch ([[answer objectAtIndex:0] integerValue]) {
            case NSURLSessionAuthChallengeUseCredential: break;
            case NSURLSessionAuthChallengePerformDefaultHandling: credential = [challenge previousFailureCount] ? nil : proposed; break;
            case NSURLSessionAuthChallengeRejectProtectionSpace: credential = nil; break;
            default: [task tq_endWithCode:NSURLErrorCancelled]; return;
        }
        if (credential)
            [[challenge sender] useCredential:credential forAuthenticationChallenge:challenge];
        else
            [[challenge sender] continueWithoutCredentialForAuthenticationChallenge:challenge];
    };
    id delegate = [task tq_delegateFor:@selector(URLSession:task:didReceiveChallenge:completionHandler:)];
    if (!delegate) {
        decided(@[@(NSURLSessionAuthChallengePerformDefaultHandling)]);
        return;
    }
    void (^answer)(id) = [self tq_await:decided];
    NSURLSession *session = SESSION;
    [task tq_call:^{
        [delegate URLSession:session task:task didReceiveChallenge:challenge completionHandler:^(NSURLSessionAuthChallengeDisposition disposition, NSURLCredential *credential) {
            answer(credential ? @[@(disposition), credential] : @[@(disposition)]);
        }];
    }];
}

@end

/* ---- Servers' certificates (docs/lld/transport.md §4) */

@interface TqTrustQuestion : NSObject {
@package
    NSURLSessionTask *_task;
    NSURL *_url;
    TqTransfer *_transfer;
    void (^_decided)(int code, TqTrustRule rule, NSData *key);
}
@end
@implementation TqTrustQuestion
- (void)dealloc {
    [_task release];
    [_url release];
    [_decided release];
    [super dealloc];
}

- (void)tq_answer:(int)code rule:(TqTrustRule)rule key:(NSData *)key {
    if (!_decided)
        return;
    void (^decided)(int, TqTrustRule, NSData *) = [_decided autorelease];
    _decided = nil;
    if ([_task tq_task]->over)
        return;
    if (!code)
        [[_task tq_task]->session->_tq_session->trusted setObject:key ? key : [NSData data] forKey:[self tq_place]];
    decided(code, rule, key);
}
- (NSInteger)tq_port { return [_url port] ? [[_url port] integerValue] : 443; }
- (NSString *)tq_place { return [NSString stringWithFormat:@"%@:%ld", [[_url host] lowercaseString], (long)[self tq_port]]; }

- (void)tq_certificates:(NSArray *)certificates {
    if ([_task tq_task]->over)
        return;
    uint8_t digest[32];
    if (![certificates count] || !TqCertificateKeyDigest([[certificates objectAtIndex:0] bytes], [[certificates objectAtIndex:0] length], digest)) {
        [self tq_answer:0 rule:TqTrustOfSystem key:nil];
        return;
    }
    NSData *key = [NSData dataWithBytes:digest length:32];
    CFTypeRef trust = TqServerTrustCreate((CFStringRef)[_url host], (CFArrayRef)certificates);
    NSURLProtectionSpace *space = [[[NSURLProtectionSpace alloc] tq_initWithHost:[_url host] port:[self tq_port] trust:trust] autorelease];
    CFRelease(trust);
    NSURLAuthenticationChallenge *challenge = [[[NSURLAuthenticationChallenge alloc] initWithProtectionSpace:space proposedCredential:nil previousFailureCount:0 failureResponse:nil
                                                                                                       error:nil sender:nil] autorelease];
    NSURLSession *session = [_task tq_task]->session;
    dispatch_queue_t work = session->_tq_session->work;
    void (^answer)(NSURLSessionAuthChallengeDisposition, NSURLCredential *) = ^(NSURLSessionAuthChallengeDisposition disposition, NSURLCredential *credential) {
        bool accepted = disposition == NSURLSessionAuthChallengeUseCredential && [credential tq_trust] == [space serverTrust];
        dispatch_async(work, ^{
            [self tq_answer:disposition == NSURLSessionAuthChallengeCancelAuthenticationChallenge ? NSURLErrorCancelled : 0
                       rule:accepted ? TqTrustOfKey : TqTrustOfSystem
                        key:accepted ? key : nil];
        });
    };
    [_task tq_call:^{
        id delegate = [session delegate];
        if ([delegate respondsToSelector:@selector(URLSession:didReceiveChallenge:completionHandler:)])
            [delegate URLSession:session didReceiveChallenge:challenge completionHandler:answer];
        else if ((delegate = [_task tq_delegateFor:@selector(URLSession:task:didReceiveChallenge:completionHandler:)]))
            [delegate URLSession:session task:_task didReceiveChallenge:challenge completionHandler:answer];
        else
            answer(NSURLSessionAuthChallengePerformDefaultHandling, nil);
    }];
}

static void trust_ended(void *owner, int code, const TqCertificate *certificates, int count) {
    @autoreleasepool {
        TqTrustQuestion *self = owner;
        NSMutableArray *list = [NSMutableArray array];
        for (int i = 0; i < count; i++)
            [list addObject:[NSData dataWithBytes:certificates[i].bytes length:certificates[i].length]];
        dispatch_async([self->_task tq_task]->session->_tq_session->work, ^{
            TqTransferAbandon(self->_transfer);
            if (code)
                [self tq_answer:code rule:TqTrustOfSystem key:nil];
            else
                [self tq_certificates:list];
        });
    }
}
static void trust_gone(void *owner) { [(id)owner release]; }
@end

void TqDecideTrust(NSURLSessionTask *task, NSURL *url, void (^decided)(int code, TqTrustRule rule, NSData *key)) {
    NSURLSession *session = [task tq_task]->session;
    TqTrustQuestion *question = [[TqTrustQuestion alloc] init];
    question->_task = [task retain];
    question->_url = [url copy];
    question->_decided = [decided copy];
    NSData *known = [session->_tq_session->trusted objectForKey:[question tq_place]];
    BOOL asks = [[session delegate] respondsToSelector:@selector(URLSession:didReceiveChallenge:completionHandler:)] ||
                [task tq_delegateFor:@selector(URLSession:task:didReceiveChallenge:completionHandler:)];
    if (known || !asks) {
        [question release];
        decided(0, [known length] ? TqTrustOfKey : TqTrustOfSystem, [known length] ? known : nil);
        return;
    }
    TqTransferRequest request = {.trust = TqTrustAsked, .length = TqNoBody};
    const char **lines;
    TqFillTransfer(&request, [task currentRequest], [NSDictionary dictionary], session, &lines);
    /* A WebSocket's server is asked as any other: curl connects by the scheme of the URL. */
    NSString *text = [NSString stringWithFormat:@"https://%@:%ld/", [[url host] rangeOfString:@":"].length ? [NSString stringWithFormat:@"[%@]", [url host]] : [url host], (long)[question tq_port]];
    request.url = [text UTF8String];
    request.method = "GET";
    static const TqTransferEvents events = {.ended = trust_ended, .gone = trust_gone};
    question->_transfer = TqTransferStart(&request, &events, question); /* with its hold, until it is gone */
    free(lines);
}
