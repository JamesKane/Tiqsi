/* SPDX-License-Identifier: BSD-2-Clause */
/* The older class, as a task of a session with one task, whose calls come on run loops (docs/lld/url-session.md §1). */
#include <pthread.h>
#include <stdlib.h>

#include "TqRuntime.h"
#include "TqSession.h"

@interface TqConnection : NSObject <NSURLSessionDataDelegate, NSURLAuthenticationChallengeSender> {
@package
    NSURLConnection *_connection; /* held while it loads */
    id _delegate;
    NSURLRequest *_original, *_current;
    NSURLSessionDataTask *_task;
    NSMutableArray *_places; /* pairs of a run loop and a mode */
    NSOperationQueue *_queue;
    NSMutableArray *_calls;
    BOOL _started, _over;
    pthread_mutex_t _lock;
    void (^_answer)(NSURLSessionAuthChallengeDisposition, NSURLCredential *);
    BOOL _refused; /* a challenge was cancelled */
}
@end

@implementation TqConnection

- (instancetype)init {
    if ((self = [super init])) {
        pthread_mutex_init(&_lock, NULL);
        _places = [[NSMutableArray alloc] init];
        _calls = [[NSMutableArray alloc] init];
    }
    return self;
}
- (void)dealloc {
    [_delegate release];
    [_original release];
    [_current release];
    [_task release];
    [_places release];
    [_queue release];
    [_calls release];
    [_answer release];
    pthread_mutex_destroy(&_lock);
    [super dealloc];
}

/* ---- Where calls are made */

- (void)tq_next {
    pthread_mutex_lock(&_lock);
    dispatch_block_t call = [_calls count] ? [[_calls objectAtIndex:0] retain] : nil;
    if (call)
        [_calls removeObjectAtIndex:0];
    pthread_mutex_unlock(&_lock);
    if (call)
        call();
    [call release];
}
/* Wherever it is scheduled, the first place that gets there makes the call. */
- (void)tq_ask {
    pthread_mutex_lock(&_lock);
    NSArray *places = [[_places copy] autorelease];
    NSOperationQueue *queue = [[_queue retain] autorelease];
    NSUInteger count = [_calls count];
    pthread_mutex_unlock(&_lock);
    for (NSUInteger i = 0; i < count; i++)
        if (queue)
            [queue addOperationWithBlock:^{ [self tq_next]; }];
        else
            for (NSArray *place in places) {
                CFRunLoopRef loop = [[place objectAtIndex:0] getCFRunLoop];
                CFRunLoopPerformBlock(loop, (CFTypeRef)[place objectAtIndex:1], ^{ [self tq_next]; });
                CFRunLoopWakeUp(loop);
            }
}
- (void)tq_perform:(dispatch_block_t)call {
    call = [call copy];
    pthread_mutex_lock(&_lock);
    [_calls addObject:call];
    pthread_mutex_unlock(&_lock);
    [call release];
    [self tq_ask];
}

- (BOOL)tq_wants:(SEL)selector { return !_over && [_delegate respondsToSelector:selector]; }
- (void)tq_setCurrent:(NSURLRequest *)request {
    request = [request copy];
    pthread_mutex_lock(&_lock);
    NSURLRequest *old = _current;
    _current = request;
    pthread_mutex_unlock(&_lock);
    [old release];
}
- (void)tq_over {
    _over = YES;
    NSURLConnection *connection = _connection;
    _connection = nil;
    [connection autorelease];
}

- (void)tq_begin {
    if (_over)
        return;
    NSURLRequest *request = _original;
    if ([self tq_wants:@selector(connection:willSendRequest:redirectResponse:)])
        request = [_delegate connection:_connection willSendRequest:request redirectResponse:nil];
    if (_over)
        return;
    if (!request) {
        [self tq_over];
        return;
    }
    [self tq_setCurrent:request];
    NSURLSession *session = [NSURLSession tq_sessionWithConfiguration:nil delegate:self runner:^(dispatch_block_t call) { [self tq_perform:call]; }];
    _task = [[session dataTaskWithRequest:request] retain];
    [session finishTasksAndInvalidate];
    [_task resume];
}

/* ---- The session's calls */

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
        completionHandler:(void (^)(NSURLRequest *))handler {
    if ([self tq_wants:@selector(connection:willSendRequest:redirectResponse:)])
        request = [_delegate connection:_connection willSendRequest:request redirectResponse:response];
    if (request)
        [self tq_setCurrent:request];
    handler(request);
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didReceiveChallenge:(NSURLAuthenticationChallenge *)challenge
        completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential *))handler {
    BOOL newer = [self tq_wants:@selector(connection:willSendRequestForAuthenticationChallenge:)];
    BOOL older = !newer && [self tq_wants:@selector(connection:didReceiveAuthenticationChallenge:)] &&
                 (![self tq_wants:@selector(connection:canAuthenticateAgainstProtectionSpace:)] ||
                  [_delegate connection:_connection canAuthenticateAgainstProtectionSpace:[challenge protectionSpace]]);
    if (!newer && !older) {
        handler(NSURLSessionAuthChallengePerformDefaultHandling, nil);
        return;
    }
    pthread_mutex_lock(&_lock);
    [_answer release];
    _answer = [handler copy];
    pthread_mutex_unlock(&_lock);
    challenge = [[[NSURLAuthenticationChallenge alloc] initWithAuthenticationChallenge:challenge sender:self] autorelease];
    if (newer)
        [_delegate connection:_connection willSendRequestForAuthenticationChallenge:challenge];
    else
        [_delegate connection:_connection didReceiveAuthenticationChallenge:challenge];
}
- (void)tq_answer:(NSURLSessionAuthChallengeDisposition)disposition credential:(NSURLCredential *)credential {
    pthread_mutex_lock(&_lock);
    void (^answer)(NSURLSessionAuthChallengeDisposition, NSURLCredential *) = _answer;
    _answer = nil;
    _refused |= answer && disposition == NSURLSessionAuthChallengeCancelAuthenticationChallenge;
    pthread_mutex_unlock(&_lock);
    if (answer)
        answer(disposition, credential);
    [answer release];
}
- (void)useCredential:(NSURLCredential *)credential forAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge {
    [self tq_answer:NSURLSessionAuthChallengeUseCredential credential:credential];
}
- (void)continueWithoutCredentialForAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge { [self tq_answer:NSURLSessionAuthChallengeUseCredential credential:nil]; }
- (void)cancelAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge { [self tq_answer:NSURLSessionAuthChallengeCancelAuthenticationChallenge credential:nil]; }
- (void)performDefaultHandlingForAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge { [self tq_answer:NSURLSessionAuthChallengePerformDefaultHandling credential:nil]; }
- (void)rejectProtectionSpaceAndContinueWithChallenge:(NSURLAuthenticationChallenge *)challenge { [self tq_answer:NSURLSessionAuthChallengeRejectProtectionSpace credential:nil]; }

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task needNewBodyStream:(void (^)(NSInputStream *))handler {
    handler([self tq_wants:@selector(connection:needNewBodyStream:)] ? [_delegate connection:_connection needNewBodyStream:[task currentRequest]] : nil);
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didSendBodyData:(int64_t)bytes totalBytesSent:(int64_t)sent totalBytesExpectedToSend:(int64_t)expected {
    if ([self tq_wants:@selector(connection:didSendBodyData:totalBytesWritten:totalBytesExpectedToWrite:)])
        [_delegate connection:_connection didSendBodyData:(NSInteger)bytes totalBytesWritten:(NSInteger)sent totalBytesExpectedToWrite:(NSInteger)expected];
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))handler {
    if ([self tq_wants:@selector(connection:didReceiveResponse:)])
        [_delegate connection:_connection didReceiveResponse:response];
    handler(_over ? NSURLSessionResponseCancel : NSURLSessionResponseAllow);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    if ([self tq_wants:@selector(connection:didReceiveData:)])
        [_delegate connection:_connection didReceiveData:data];
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task willCacheResponse:(NSCachedURLResponse *)proposed completionHandler:(void (^)(NSCachedURLResponse *))handler {
    BOOL plain = [[[task currentRequest] HTTPMethod] isEqual:@"GET"] && [(NSHTTPURLResponse *)[proposed response] statusCode] == 200;
    handler(plain && [self tq_wants:@selector(connection:willCacheResponse:)] ? [_delegate connection:_connection willCacheResponse:proposed] : proposed);
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (_over)
        return;
    if (_refused)
        error = TqLoadError(NSURLErrorUserCancelledAuthentication, [[task currentRequest] URL], nil);
    if (error && [self tq_wants:@selector(connection:didFailWithError:)])
        [_delegate connection:_connection didFailWithError:error];
    else if (!error && [self tq_wants:@selector(connectionDidFinishLoading:)])
        [_delegate connectionDidFinishLoading:_connection];
    if (!_over)
        [self tq_over];
}

@end

#define OWN ((TqConnection *)_tq_connection)

@implementation NSURLConnection

- (instancetype)initWithRequest:(NSURLRequest *)request delegate:(id)delegate startImmediately:(BOOL)start {
    if ((self = [super init])) {
        if (!request) {
            [self release];
            return nil;
        }
        _tq_connection = [[TqConnection alloc] init];
        OWN->_original = [request copy];
        OWN->_current = [request copy];
        OWN->_delegate = [delegate retain];
        if (start)
            [self start];
    }
    return self;
}
- (instancetype)initWithRequest:(NSURLRequest *)request delegate:(id)delegate { return [self initWithRequest:request delegate:delegate startImmediately:YES]; }
+ (NSURLConnection *)connectionWithRequest:(NSURLRequest *)request delegate:(id)delegate { return [[[self alloc] initWithRequest:request delegate:delegate] autorelease]; }
- (void)dealloc {
    [OWN release];
    [super dealloc];
}
- (NSURLRequest *)originalRequest { return OWN->_original; }
- (NSURLRequest *)currentRequest {
    pthread_mutex_lock(&OWN->_lock);
    NSURLRequest *request = [OWN->_current retain];
    pthread_mutex_unlock(&OWN->_lock);
    return [request autorelease];
}

- (void)start {
    if (OWN->_started)
        return;
    OWN->_started = YES;
    OWN->_connection = [self retain];
    pthread_mutex_lock(&OWN->_lock);
    BOOL nowhere = !OWN->_queue && ![OWN->_places count];
    pthread_mutex_unlock(&OWN->_lock);
    if (nowhere)
        [self scheduleInRunLoop:[NSRunLoop currentRunLoop] forMode:NSDefaultRunLoopMode];
    TqConnection *own = OWN;
    [own tq_perform:^{ [own tq_begin]; }];
}
- (void)cancel {
    TqConnection *own = OWN;
    if (own->_over)
        return;
    [own->_task cancel];
    if (own->_started)
        [own tq_over];
    own->_over = YES;
    own->_started = YES;
}
- (void)scheduleInRunLoop:(NSRunLoop *)loop forMode:(NSString *)mode {
    pthread_mutex_lock(&OWN->_lock);
    [OWN->_places addObject:[NSArray arrayWithObjects:loop, mode, nil]];
    pthread_mutex_unlock(&OWN->_lock);
    [OWN tq_ask];
}
- (void)unscheduleFromRunLoop:(NSRunLoop *)loop forMode:(NSString *)mode {
    pthread_mutex_lock(&OWN->_lock);
    for (NSUInteger i = [OWN->_places count]; i--;) {
        NSArray *place = [OWN->_places objectAtIndex:i];
        if ([place objectAtIndex:0] == loop && [[place objectAtIndex:1] isEqual:mode])
            [OWN->_places removeObjectAtIndex:i];
    }
    pthread_mutex_unlock(&OWN->_lock);
}
- (void)setDelegateQueue:(NSOperationQueue *)queue {
    [queue retain];
    pthread_mutex_lock(&OWN->_lock);
    NSOperationQueue *old = OWN->_queue;
    OWN->_queue = queue;
    pthread_mutex_unlock(&OWN->_lock);
    [old release];
    [OWN tq_ask];
}
+ (BOOL)canHandleRequest:(NSURLRequest *)request {
    if (![request URL])
        return NO;
    for (Class class in [[NSURLProtocol tq_registered] arrayByAddingObjectsFromArray:TqBuiltInProtocols()])
        if ([class canInitWithRequest:request])
            return YES;
    return NO;
}

@end

/* A connection reports a name that was asked for in vain as an error. */
static NSError *asked_in_vain(NSURLRequest *request, NSURLResponse *response) {
    if (![response isKindOfClass:[NSHTTPURLResponse class]] || [(NSHTTPURLResponse *)response statusCode] != 401 ||
        ![(NSHTTPURLResponse *)response valueForHTTPHeaderField:@"WWW-Authenticate"])
        return nil;
    return TqLoadError(NSURLErrorUserCancelledAuthentication, [request URL], nil);
}

@implementation NSURLConnection (NSURLConnectionSynchronousLoading)
+ (NSData *)sendSynchronousRequest:(NSURLRequest *)request returningResponse:(NSURLResponse **)response error:(NSError **)error {
    static NSURLSession *session; /* its one call is made where the task ends */
    static dispatch_once_t once;
    dispatch_once(&once, ^{ session = [[NSURLSession tq_sessionWithConfiguration:nil delegate:nil runner:^(dispatch_block_t call) { call(); }] retain]; });
    __block NSData *data = nil;
    __block NSURLResponse *answer = nil;
    __block NSError *failure = nil;
    if (response)
        *response = nil;
    if (!request)
        return nil;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [[session dataTaskWithRequest:request completionHandler:^(NSData *found, NSURLResponse *head, NSError *problem) {
        data = [found retain];
        answer = [head retain];
        failure = [problem retain];
        dispatch_semaphore_signal(done);
    }] resume];
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    dispatch_release(done);
    [data autorelease];
    [answer autorelease];
    [failure autorelease];
    if (!failure && (failure = asked_in_vain(request, answer)))
        answer = nil;
    if (response)
        *response = answer;
    if (error && failure)
        *error = failure;
    return data;
}
@end

@implementation NSURLConnection (NSURLConnectionQueuedLoading)
+ (void)sendAsynchronousRequest:(NSURLRequest *)request queue:(NSOperationQueue *)queue completionHandler:(void (^)(NSURLResponse *, NSData *, NSError *))handler {
    NSURLSession *session = [NSURLSession tq_sessionWithConfiguration:nil delegate:nil runner:^(dispatch_block_t call) { [queue addOperationWithBlock:call]; }];
    NSURLSessionDataTask *task = [session dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSError *vain = error ? nil : asked_in_vain(request, response);
        handler(vain ? nil : response, data, error ? error : vain);
    }];
    [session finishTasksAndInvalidate];
    [task resume];
}
@end
