/* SPDX-License-Identifier: BSD-2-Clause */
/* Configurations, sessions, and what all tasks have (docs/lld/url-session.md §1, §2 and §3). */
#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "TqRuntime.h"
#include "TqSession.h"

const int64_t NSURLSessionTransferSizeUnknown = -1;
const float NSURLSessionTaskPriorityDefault = 0.5f;
const float NSURLSessionTaskPriorityLow = 0.25f;
const float NSURLSessionTaskPriorityHigh = 0.75f;
NSString *const NSURLSessionDownloadTaskResumeData = @"NSURLSessionDownloadTaskResumeData";

/* ---- Configurations */

#undef OWN
#define OWN _tq_configuration

@implementation NSURLSessionConfiguration

- (instancetype)init {
    if ((self = [super init])) {
        OWN = calloc(1, sizeof *OWN);
        *OWN = (TqConfiguration){.request_timeout = 60, .resource_timeout = 604800, .cellular = YES, .expensive = YES, .constrained = YES,
                                 .cookies = YES, .least_tls = 0x0303, .most_tls = 0x0304, .connections = 6,
                                 .accept = NSHTTPCookieAcceptPolicyOnlyFromMainDocumentDomain, .protocols = [TqBuiltInProtocols() copy]};
    }
    return self;
}
+ (NSURLSessionConfiguration *)defaultSessionConfiguration {
    NSURLSessionConfiguration *made = [[[self alloc] init] autorelease];
    [made setHTTPCookieStorage:[NSHTTPCookieStorage sharedHTTPCookieStorage]];
    [made setURLCredentialStorage:[NSURLCredentialStorage sharedCredentialStorage]];
    [made setURLCache:[NSURLCache sharedURLCache]];
    return made;
}
+ (NSURLSessionConfiguration *)ephemeralSessionConfiguration {
    NSURLSessionConfiguration *made = [[[self alloc] init] autorelease];
    [made setHTTPCookieStorage:[[[NSHTTPCookieStorage alloc] init] autorelease]];
    [made setURLCredentialStorage:[[[NSURLCredentialStorage alloc] init] autorelease]];
    [made setURLCache:[[[NSURLCache alloc] initWithMemoryCapacity:512000 diskCapacity:0 diskPath:nil] autorelease]];
    return made;
}
+ (NSURLSessionConfiguration *)backgroundSessionConfigurationWithIdentifier:(NSString *)identifier {
    NSURLSessionConfiguration *made = [self defaultSessionConfiguration];
    TqConfiguration *own = made->OWN;
    own->identifier = [identifier copy];
    own->cache = ([own->cache release], nil);
    own->waits = own->launches = YES;
    return made;
}
- (void)dealloc {
    [OWN->identifier release];
    [OWN->container release];
    [OWN->proxies release];
    [OWN->fields release];
    [OWN->cookie_storage release];
    [OWN->credential_storage release];
    [OWN->cache release];
    [OWN->protocols release];
    free(OWN);
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone {
    NSURLSessionConfiguration *copy = [[[self class] alloc] init];
    TqConfiguration *to = copy->OWN;
    [to->protocols release];
    *to = *OWN;
    to->identifier = [OWN->identifier copy];
    to->container = [OWN->container copy];
    to->proxies = [OWN->proxies copy];
    to->fields = [OWN->fields copy];
    [to->cookie_storage retain];
    [to->credential_storage retain];
    [to->cache retain];
    to->protocols = [OWN->protocols copy];
    return copy;
}
- (const TqConfiguration *)tq_values { return OWN; }

#define VALUE(TYPE, GETTER, SETTER, FIELD)                                                                       \
    -(TYPE)GETTER { return OWN->FIELD; }                                                                         \
    -(void)SETTER(TYPE)value { OWN->FIELD = value; }
#define OBJECT(TYPE, GETTER, SETTER, FIELD, HOLD)                                                                \
    -(TYPE)GETTER { return OWN->FIELD; }                                                                         \
    -(void)SETTER(TYPE)value {                                                                                   \
        value = [value HOLD];                                                                                    \
        [OWN->FIELD release];                                                                                    \
        OWN->FIELD = value;                                                                                      \
    }
- (NSString *)identifier { return OWN->identifier; }
VALUE(NSURLRequestCachePolicy, requestCachePolicy, setRequestCachePolicy:, policy)
VALUE(NSTimeInterval, timeoutIntervalForRequest, setTimeoutIntervalForRequest:, request_timeout)
VALUE(NSTimeInterval, timeoutIntervalForResource, setTimeoutIntervalForResource:, resource_timeout)
VALUE(NSURLRequestNetworkServiceType, networkServiceType, setNetworkServiceType:, service)
VALUE(BOOL, allowsCellularAccess, setAllowsCellularAccess:, cellular)
VALUE(BOOL, allowsExpensiveNetworkAccess, setAllowsExpensiveNetworkAccess:, expensive)
VALUE(BOOL, allowsConstrainedNetworkAccess, setAllowsConstrainedNetworkAccess:, constrained)
VALUE(BOOL, waitsForConnectivity, setWaitsForConnectivity:, waits)
VALUE(BOOL, isDiscretionary, setDiscretionary:, discretionary)
OBJECT(NSString *, sharedContainerIdentifier, setSharedContainerIdentifier:, container, copy)
VALUE(BOOL, sessionSendsLaunchEvents, setSessionSendsLaunchEvents:, launches)
OBJECT(NSDictionary *, connectionProxyDictionary, setConnectionProxyDictionary:, proxies, copy)
VALUE(uint16_t, TLSMinimumSupportedProtocolVersion, setTLSMinimumSupportedProtocolVersion:, least_tls)
VALUE(uint16_t, TLSMaximumSupportedProtocolVersion, setTLSMaximumSupportedProtocolVersion:, most_tls)
/* Security's older numbers: 4 is TLS 1.0, 7 is 1.1, 8 is 1.2 and 10 is 1.3. */
static int older(uint16_t version) { return version == 0x0301 ? 4 : version == 0x0302 ? 7 : version == 0x0303 ? 8 : 10; }
static uint16_t newer(int number) { return number == 4 ? 0x0301 : number == 7 ? 0x0302 : number == 10 ? 0x0304 : 0x0303; }
- (int)TLSMinimumSupportedProtocol { return older(OWN->least_tls); }
- (void)setTLSMinimumSupportedProtocol:(int)value { OWN->least_tls = newer(value); }
- (int)TLSMaximumSupportedProtocol { return older(OWN->most_tls); }
- (void)setTLSMaximumSupportedProtocol:(int)value { OWN->most_tls = newer(value); }
VALUE(BOOL, HTTPShouldUsePipelining, setHTTPShouldUsePipelining:, pipelining)
VALUE(BOOL, HTTPShouldSetCookies, setHTTPShouldSetCookies:, cookies)
VALUE(NSHTTPCookieAcceptPolicy, HTTPCookieAcceptPolicy, setHTTPCookieAcceptPolicy:, accept)
OBJECT(NSDictionary *, HTTPAdditionalHeaders, setHTTPAdditionalHeaders:, fields, copy)
VALUE(NSInteger, HTTPMaximumConnectionsPerHost, setHTTPMaximumConnectionsPerHost:, connections)
OBJECT(NSHTTPCookieStorage *, HTTPCookieStorage, setHTTPCookieStorage:, cookie_storage, retain)
OBJECT(NSURLCredentialStorage *, URLCredentialStorage, setURLCredentialStorage:, credential_storage, retain)
OBJECT(NSURLCache *, URLCache, setURLCache:, cache, retain)
VALUE(BOOL, shouldUseExtendedBackgroundIdleMode, setShouldUseExtendedBackgroundIdleMode:, idle)
OBJECT(NSArray *, protocolClasses, setProtocolClasses:, protocols, copy)
VALUE(NSURLSessionMultipathServiceType, multipathServiceType, setMultipathServiceType:, multipath)

@end

/* ---- Sessions */

#undef OWN
#define OWN _tq_session

@implementation NSURLSession

- (instancetype)tq_initWith:(NSURLSessionConfiguration *)configuration delegate:(id)delegate queue:(NSOperationQueue *)queue runner:(void (^)(dispatch_block_t))runner {
    static _Atomic uint64_t numbers;
    if ((self = [super init])) {
        OWN = calloc(1, sizeof *OWN);
        OWN->configuration = configuration ? [configuration copy] : [[NSURLSessionConfiguration defaultSessionConfiguration] retain];
        OWN->delegate = [delegate retain];
        OWN->runner = [runner copy];
        if (!runner && !queue) {
            OWN->queue = [[NSOperationQueue alloc] init];
            [OWN->queue setMaxConcurrentOperationCount:1];
        } else
            OWN->queue = [queue retain];
        OWN->work = dispatch_queue_create("tiqsi.session", NULL);
        OWN->number = ++numbers;
        pthread_mutex_init(&OWN->lock, NULL);
        OWN->tasks = [[NSMutableArray alloc] init];
        OWN->trusted = [[NSMutableDictionary alloc] init];
    }
    return self;
}
- (instancetype)init { return [self tq_initWith:nil delegate:nil queue:nil runner:nil]; }
+ (NSURLSession *)sharedSession {
    static NSURLSession *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        shared = [[NSURLSession alloc] init];
        shared->OWN->shared = shared->OWN->registered = true;
    });
    return shared;
}
+ (NSURLSession *)sessionWithConfiguration:(NSURLSessionConfiguration *)configuration { return [self sessionWithConfiguration:configuration delegate:nil delegateQueue:nil]; }
+ (NSURLSession *)sessionWithConfiguration:(NSURLSessionConfiguration *)configuration delegate:(id)delegate delegateQueue:(NSOperationQueue *)queue {
    return [[[self alloc] tq_initWith:configuration delegate:delegate queue:queue runner:nil] autorelease];
}
+ (NSURLSession *)tq_sessionWithConfiguration:(NSURLSessionConfiguration *)configuration delegate:(id)delegate runner:(void (^)(dispatch_block_t))runner {
    NSURLSession *session = [[[self alloc] tq_initWith:configuration delegate:delegate queue:nil runner:runner] autorelease];
    session->OWN->registered = true;
    return session;
}
- (void)dealloc {
    [OWN->configuration release];
    [OWN->delegate release];
    [OWN->queue release];
    [OWN->runner release];
    [OWN->tasks release];
    [OWN->trusted release];
    [OWN->description release];
    dispatch_release(OWN->work);
    pthread_mutex_destroy(&OWN->lock);
    free(OWN);
    [super dealloc];
}

- (NSOperationQueue *)delegateQueue { return OWN->queue; }
- (id)delegate {
    pthread_mutex_lock(&OWN->lock);
    id delegate = [OWN->delegate retain];
    pthread_mutex_unlock(&OWN->lock);
    return [delegate autorelease];
}
- (NSURLSessionConfiguration *)configuration { return [[OWN->configuration copy] autorelease]; }
- (NSString *)sessionDescription {
    pthread_mutex_lock(&OWN->lock);
    NSString *text = [OWN->description retain];
    pthread_mutex_unlock(&OWN->lock);
    return [text autorelease];
}
- (void)setSessionDescription:(NSString *)text {
    text = [text copy];
    pthread_mutex_lock(&OWN->lock);
    NSString *old = OWN->description;
    OWN->description = text;
    pthread_mutex_unlock(&OWN->lock);
    [old release];
}

/* The last word, once the session is invalid and has no task. */
- (void)tq_checkOver {
    pthread_mutex_lock(&OWN->lock);
    bool over = OWN->invalid && !OWN->told && ![OWN->tasks count];
    if (over)
        OWN->told = true;
    pthread_mutex_unlock(&OWN->lock);
    if (!over)
        return;
    dispatch_block_t last = ^{
        id delegate = [self delegate];
        if ([delegate respondsToSelector:@selector(URLSession:didBecomeInvalidWithError:)])
            [delegate URLSession:self didBecomeInvalidWithError:nil];
        pthread_mutex_lock(&OWN->lock);
        id old = OWN->delegate;
        OWN->delegate = nil;
        pthread_mutex_unlock(&OWN->lock);
        [old release];
    };
    if (OWN->runner)
        OWN->runner(last);
    else
        [OWN->queue addOperationWithBlock:last];
}
- (void)tq_ended:(NSURLSessionTask *)task {
    pthread_mutex_lock(&OWN->lock);
    [OWN->tasks removeObjectIdenticalTo:task];
    pthread_mutex_unlock(&OWN->lock);
}
- (NSArray *)tq_tasks {
    pthread_mutex_lock(&OWN->lock);
    NSArray *tasks = [OWN->tasks copy];
    pthread_mutex_unlock(&OWN->lock);
    return [tasks autorelease];
}
- (BOOL)tq_invalidate {
    if (OWN->shared) {
        NSLog(@"the shared NSURLSession is not invalidated");
        return NO;
    }
    pthread_mutex_lock(&OWN->lock);
    OWN->invalid = true;
    pthread_mutex_unlock(&OWN->lock);
    dispatch_async(OWN->work, ^{ [self tq_checkOver]; });
    return YES;
}
- (void)finishTasksAndInvalidate { [self tq_invalidate]; }
- (void)invalidateAndCancel {
    if ([self tq_invalidate])
        for (NSURLSessionTask *task in [self tq_tasks])
            [task cancel];
}
- (void)tq_answer:(dispatch_block_t)block {
    dispatch_async(OWN->work, ^{
        if (OWN->runner)
            OWN->runner(block);
        else
            [OWN->queue addOperationWithBlock:block];
    });
}
- (void)resetWithCompletionHandler:(void (^)(void))handler {
    const TqConfiguration *values = [OWN->configuration tq_values];
    [values->cache removeAllCachedResponses];
    [values->cookie_storage removeCookiesSinceDate:[NSDate distantPast]];
    dispatch_async(OWN->work, ^{ [OWN->trusted removeAllObjects]; });
    [self flushWithCompletionHandler:handler];
}
- (void)flushWithCompletionHandler:(void (^)(void))handler {
    if (handler)
        [self tq_answer:handler];
}
- (void)getAllTasksWithCompletionHandler:(void (^)(NSArray<__kindof NSURLSessionTask *> *))handler {
    [self tq_answer:^{ handler([self tq_tasks]); }];
}
- (void)getTasksWithCompletionHandler:(void (^)(NSArray<NSURLSessionDataTask *> *, NSArray<NSURLSessionUploadTask *> *, NSArray<NSURLSessionDownloadTask *> *))handler {
    [self tq_answer:^{
        NSMutableArray *kinds[4] = {[NSMutableArray array], [NSMutableArray array], [NSMutableArray array], [NSMutableArray array]};
        for (NSURLSessionTask *task in [self tq_tasks])
            [kinds[[task tq_task]->kind] addObject:task];
        handler(kinds[TqDataTask], kinds[TqUploadTask], kinds[TqDownloadTask]);
    }];
}

/* ---- Tasks */

- (id)tq_task:(TqTaskKind)kind request:(NSURLRequest *)request handler:(id)handler {
    if (!request)
        TqRaise(TqInvalidArgument, "a task needs a request");
    Class class = kind == TqDataTask       ? [NSURLSessionDataTask class]
                  : kind == TqUploadTask   ? [NSURLSessionUploadTask class]
                  : kind == TqDownloadTask ? [NSURLSessionDownloadTask class]
                                           : [NSURLSessionWebSocketTask class];
    NSURLSessionTask *task = [[class alloc] tq_initWithSession:self kind:kind request:request];
    pthread_mutex_lock(&OWN->lock);
    bool invalid = OWN->invalid;
    if (!invalid) {
        [task tq_task]->identifier = ++OWN->last_identifier;
        [OWN->tasks addObject:task];
    }
    pthread_mutex_unlock(&OWN->lock);
    [task autorelease];
    if (invalid)
        TqRaise(CFSTR("NSGenericException"), "a task was asked of a session that has been invalidated");
    [task tq_task]->handler = [handler copy];
    if ([[self delegate] respondsToSelector:@selector(URLSession:didCreateTask:)])
        [task tq_call:^{ [(id<NSURLSessionTaskDelegate>)[self delegate] URLSession:self didCreateTask:task]; }];
    return task;
}
static NSURLRequest *of(NSURL *url) { return url ? [NSURLRequest requestWithURL:url] : nil; }

- (NSURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)request { return [self tq_task:TqDataTask request:request handler:nil]; }
- (NSURLSessionDataTask *)dataTaskWithURL:(NSURL *)url { return [self tq_task:TqDataTask request:of(url) handler:nil]; }
- (NSURLSessionDataTask *)dataTaskWithRequest:(NSURLRequest *)request completionHandler:(void (^)(NSData *, NSURLResponse *, NSError *))handler {
    return [self tq_task:TqDataTask request:request handler:handler];
}
- (NSURLSessionDataTask *)dataTaskWithURL:(NSURL *)url completionHandler:(void (^)(NSData *, NSURLResponse *, NSError *))handler {
    return [self tq_task:TqDataTask request:of(url) handler:handler];
}
- (NSURLSessionUploadTask *)uploadTaskWithRequest:(NSURLRequest *)request fromFile:(NSURL *)file completionHandler:(void (^)(NSData *, NSURLResponse *, NSError *))handler {
    if (![file isFileURL])
        TqRaise(TqInvalidArgument, "an upload from a file needs the URL of one");
    NSURLSessionUploadTask *task = [self tq_task:TqUploadTask request:request handler:handler];
    [task tq_task]->file = [file copy];
    return task;
}
- (NSURLSessionUploadTask *)uploadTaskWithRequest:(NSURLRequest *)request fromData:(NSData *)data completionHandler:(void (^)(NSData *, NSURLResponse *, NSError *))handler {
    NSURLSessionUploadTask *task = [self tq_task:TqUploadTask request:request handler:handler];
    [task tq_task]->body = data ? [data copy] : nil;
    return task;
}
- (NSURLSessionUploadTask *)uploadTaskWithRequest:(NSURLRequest *)request fromFile:(NSURL *)file { return [self uploadTaskWithRequest:request fromFile:file completionHandler:nil]; }
- (NSURLSessionUploadTask *)uploadTaskWithRequest:(NSURLRequest *)request fromData:(NSData *)data { return [self uploadTaskWithRequest:request fromData:data completionHandler:nil]; }
- (NSURLSessionUploadTask *)uploadTaskWithStreamedRequest:(NSURLRequest *)request {
    NSURLSessionUploadTask *task = [self tq_task:TqUploadTask request:request handler:nil];
    [task tq_task]->streams = true;
    return task;
}
- (NSURLSessionDownloadTask *)downloadTaskWithRequest:(NSURLRequest *)request { return [self tq_task:TqDownloadTask request:request handler:nil]; }
- (NSURLSessionDownloadTask *)downloadTaskWithURL:(NSURL *)url { return [self tq_task:TqDownloadTask request:of(url) handler:nil]; }
- (NSURLSessionDownloadTask *)downloadTaskWithRequest:(NSURLRequest *)request completionHandler:(void (^)(NSURL *, NSURLResponse *, NSError *))handler {
    return [self tq_task:TqDownloadTask request:request handler:handler];
}
- (NSURLSessionDownloadTask *)downloadTaskWithURL:(NSURL *)url completionHandler:(void (^)(NSURL *, NSURLResponse *, NSError *))handler {
    return [self tq_task:TqDownloadTask request:of(url) handler:handler];
}
- (NSURLSessionDownloadTask *)downloadTaskWithResumeData:(NSData *)data { return [self downloadTaskWithResumeData:data completionHandler:nil]; }
- (NSURLSessionDownloadTask *)downloadTaskWithResumeData:(NSData *)data completionHandler:(void (^)(NSURL *, NSURLResponse *, NSError *))handler {
    NSDictionary *info = data ? [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL] : nil;
    if (![info isKindOfClass:[NSDictionary class]] || ![[info objectForKey:@"TqDownload"] isEqual:@1])
        TqRaise(TqInvalidArgument, "these data are not of a download that was cancelled here");
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:[info objectForKey:@"URL"]]];
    [request setHTTPMethod:[info objectForKey:@"Method"]];
    [request setAllHTTPHeaderFields:[info objectForKey:@"Fields"]];
    [request setValue:[NSString stringWithFormat:@"bytes=%@-", [info objectForKey:@"Received"]] forHTTPHeaderField:@"Range"];
    [request setValue:[info objectForKey:@"Validator"] forHTTPHeaderField:@"If-Range"];
    [request setCachePolicy:NSURLRequestReloadIgnoringLocalCacheData];
    NSURLSessionDownloadTask *task = [self tq_task:TqDownloadTask request:request handler:handler];
    [task tq_task]->path = [[info objectForKey:@"File"] copy];
    [task tq_task]->offset = [[info objectForKey:@"Received"] longLongValue];
    return task;
}
- (NSURLSessionWebSocketTask *)webSocketTaskWithURL:(NSURL *)url { return [self webSocketTaskWithRequest:of(url)]; }
- (NSURLSessionWebSocketTask *)webSocketTaskWithURL:(NSURL *)url protocols:(NSArray *)protocols {
    NSMutableURLRequest *request = [[of(url) mutableCopy] autorelease];
    if ([protocols count])
        [request setValue:[protocols componentsJoinedByString:@", "] forHTTPHeaderField:@"Sec-WebSocket-Protocol"];
    return [self webSocketTaskWithRequest:request];
}
- (NSURLSessionWebSocketTask *)webSocketTaskWithRequest:(NSURLRequest *)request {
    NSString *scheme = [[[request URL] scheme] lowercaseString];
    if (request && ![scheme isEqual:@"ws"] && ![scheme isEqual:@"wss"] && ![scheme isEqual:@"http"] && ![scheme isEqual:@"https"])
        TqRaise(CFSTR("NSGenericException"), "a WebSocket has a URL of the scheme ws or wss");
    return [self tq_task:TqWebSocketTask request:request handler:nil];
}

@end

/* ---- What all tasks have */

#undef OWN
#define OWN _tq_task
#define WORK (OWN->session->_tq_session->work)
#define LOCKED(...)                                                                                              \
    do {                                                                                                         \
        pthread_mutex_lock(&OWN->lock);                                                                          \
        __VA_ARGS__;                                                                                             \
        pthread_mutex_unlock(&OWN->lock);                                                                        \
    } while (0)

@implementation NSURLSessionTask

- (instancetype)tq_initWithSession:(NSURLSession *)session kind:(TqTaskKind)kind request:(NSURLRequest *)request {
    if ((self = [super init])) {
        OWN = calloc(1, sizeof *OWN);
        *OWN = (TqTask){.session = [session retain], .kind = kind, .original = [request copy], .current = [request copy],
                        .state = NSURLSessionTaskStateSuspended, .priority = NSURLSessionTaskPriorityDefault, .output = -1,
                        .client_sends = -1, .client_receives = -1, .calls = [[NSMutableArray alloc] init]};
        pthread_mutex_init(&OWN->lock, NULL);
    }
    return self;
}
- (void)dealloc {
    if (OWN) {
        [OWN->session release];
        [OWN->original release];
        [OWN->current release];
        [OWN->response release];
        [OWN->error release];
        [OWN->description release];
        [OWN->begins release];
        [OWN->delegate release];
        [OWN->progress release];
        [OWN->calls release];
        [OWN->pending release];
        [OWN->handler release];
        [OWN->data release];
        [OWN->load release];
        [OWN->body release];
        [OWN->file release];
        if (OWN->output >= 0)
            close(OWN->output);
        [OWN->path release];
        [OWN->resume_handler release];
        pthread_mutex_destroy(&OWN->lock);
        free(OWN);
    }
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
- (TqTask *)tq_task { return OWN; }

#define READ(TYPE, GETTER, FIELD)                                                                                \
    -(TYPE)GETTER {                                                                                              \
        TYPE value;                                                                                              \
        LOCKED(value = OWN->FIELD);                                                                              \
        return value;                                                                                            \
    }
#define READ_OBJECT(TYPE, GETTER, FIELD)                                                                         \
    -(TYPE)GETTER {                                                                                              \
        TYPE value;                                                                                              \
        LOCKED(value = [OWN->FIELD retain]);                                                                     \
        return [value autorelease];                                                                              \
    }
#define WRITE(TYPE, SETTER, FIELD)                                                                               \
    -(void)SETTER(TYPE)value { LOCKED(OWN->FIELD = value); }
#define WRITE_OBJECT(TYPE, SETTER, FIELD, HOLD)                                                                  \
    -(void)SETTER(TYPE)value {                                                                                   \
        TYPE old;                                                                                                \
        value = [value HOLD];                                                                                    \
        LOCKED(old = OWN->FIELD; OWN->FIELD = value);                                                            \
        [old release];                                                                                           \
    }
- (NSUInteger)taskIdentifier { return OWN->identifier; }
- (NSURLRequest *)originalRequest { return OWN->original; }
READ_OBJECT(NSURLRequest *, currentRequest, current)
READ_OBJECT(NSURLResponse *, response, response)
READ_OBJECT(NSError *, error, error)
READ_OBJECT(id, delegate, delegate)
WRITE_OBJECT(id, setDelegate:, delegate, retain)
READ_OBJECT(NSString *, taskDescription, description)
WRITE_OBJECT(NSString *, setTaskDescription:, description, copy)
READ_OBJECT(NSDate *, earliestBeginDate, begins)
WRITE_OBJECT(NSDate *, setEarliestBeginDate:, begins, copy)
WRITE_OBJECT(NSURLRequest *, tq_setCurrent:, current, copy)
WRITE_OBJECT(NSURLResponse *, tq_setResponse:, response, copy)
READ(NSURLSessionTaskState, state, state)
READ(int64_t, countOfBytesReceived, received)
READ(int64_t, countOfBytesSent, sent)
READ(int64_t, countOfBytesExpectedToSend, to_send)
READ(int64_t, countOfBytesExpectedToReceive, to_receive)
READ(int64_t, countOfBytesClientExpectsToSend, client_sends)
WRITE(int64_t, setCountOfBytesClientExpectsToSend:, client_sends)
READ(int64_t, countOfBytesClientExpectsToReceive, client_receives)
WRITE(int64_t, setCountOfBytesClientExpectsToReceive:, client_receives)
READ(float, priority, priority)
WRITE(float, setPriority:, priority)
READ(BOOL, prefersIncrementalDelivery, incremental)
WRITE(BOOL, setPrefersIncrementalDelivery:, incremental)

- (NSProgress *)progress {
    NSProgress *progress;
    LOCKED(progress = [OWN->progress retain]);
    if (progress)
        return [progress autorelease];
    progress = [[NSProgress alloc] initWithParent:nil userInfo:nil];
    bool mine;
    /* The handler holds the task, which holds the progress, until the task ends. */
    if ([self state] != NSURLSessionTaskStateCompleted)
        [progress setCancellationHandler:^{ [self cancel]; }];
    LOCKED(mine = !OWN->progress; if (mine) OWN->progress = [progress retain]; int64_t total = OWN->to_receive > 0 ? OWN->to_receive : -1;
           [OWN->progress setTotalUnitCount:total]; [OWN->progress setCompletedUnitCount:OWN->received]);
    [progress release];
    LOCKED(progress = [OWN->progress retain]);
    return [progress autorelease];
}

- (id)tq_delegateFor:(SEL)selector {
    id delegate = [self delegate];
    if ([delegate respondsToSelector:selector])
        return delegate;
    delegate = [OWN->session delegate];
    return [delegate respondsToSelector:selector] ? delegate : nil;
}

/* One call at a time, so that their order is kept in a queue that does several things at once too. */
- (void)tq_runNext {
    dispatch_block_t step = ^{
        dispatch_block_t call;
        bool more;
        LOCKED(call = [[OWN->calls objectAtIndex:0] retain]; [OWN->calls removeObjectAtIndex:0]);
        call();
        [call release];
        LOCKED(more = [OWN->calls count] > 0; OWN->calling = more);
        if (more)
            [self tq_runNext];
    };
    TqSession *session = OWN->session->_tq_session;
    if (session->runner)
        session->runner(step);
    else
        [session->queue addOperationWithBlock:step];
}
- (void)tq_call:(dispatch_block_t)call {
    bool first;
    call = [call copy];
    LOCKED([OWN->calls addObject:call]; first = !OWN->calling; OWN->calling = true);
    [call release];
    if (first)
        [self tq_runNext];
}

/* ---- States */

- (void)resume {
    LOCKED(bool live = OWN->state == NSURLSessionTaskStateSuspended; if (live) OWN->state = NSURLSessionTaskStateRunning);
    dispatch_async(WORK, ^{
        if (OWN->over || [self state] != NSURLSessionTaskStateRunning)
            return;
        if (OWN->started) {
            [self tq_pause:false];
            return;
        }
        OWN->started = true;
        double limit = [OWN->session->_tq_session->configuration tq_values]->resource_timeout;
        double wait = [[self earliestBeginDate] timeIntervalSinceNow];
        if (limit > 0 && limit < 604800) {
            OWN->timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, WORK);
            dispatch_source_set_timer(OWN->timer, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(limit * NSEC_PER_SEC)), DISPATCH_TIME_FOREVER, NSEC_PER_MSEC);
            dispatch_source_set_event_handler(OWN->timer, ^{ [self tq_endWithCode:NSURLErrorTimedOut]; });
            dispatch_resume(OWN->timer);
        }
        if (wait > 0)
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), WORK, ^{
                if (!OWN->over)
                    [self tq_begin];
            });
        else
            [self tq_begin];
    });
}
- (void)suspend {
    LOCKED(if (OWN->state == NSURLSessionTaskStateRunning) OWN->state = NSURLSessionTaskStateSuspended);
    dispatch_async(WORK, ^{
        if (!OWN->over && OWN->started && [self state] == NSURLSessionTaskStateSuspended)
            [self tq_pause:true];
    });
}
- (void)cancel {
    LOCKED(if (OWN->state != NSURLSessionTaskStateCompleted) OWN->state = NSURLSessionTaskStateCanceling);
    dispatch_async(WORK, ^{ [self tq_endWithCode:NSURLErrorCancelled]; });
}
- (void)tq_endWithCode:(NSInteger)code { [self tq_end:TqLoadError(code, [[self currentRequest] URL], nil)]; }
- (void)tq_end:(NSError *)error {
    if (OWN->over)
        return;
    OWN->over = true;
    [self retain];
    if (OWN->timer) {
        dispatch_source_cancel(OWN->timer);
        dispatch_release(OWN->timer);
        OWN->timer = NULL;
    }
    [self tq_stop];
    NSProgress *progress;
    LOCKED(progress = [OWN->progress retain]);
    [progress setCancellationHandler:nil];
    [progress release];
    LOCKED(OWN->error = [error copy]; OWN->state = NSURLSessionTaskStateCompleted);
    [self tq_tellEnd:error];
    [OWN->session tq_ended:self];
    /* After the task's own last call. */
    NSURLSession *session = OWN->session;
    [self tq_call:^{ [session tq_checkOver]; }];
    [self release];
}

/* ---- Of tasks that load */

- (void)tq_begin { [TqLoad startTask:self request:[self currentRequest]]; }
- (void)tq_pause:(bool)paused { [OWN->load pause:paused]; }
- (void)tq_stop {
    TqLoad *load = OWN->load;
    OWN->load = nil;
    [load stop];
    [load release];
}
- (void)tq_tellEnd:(NSError *)error {
    id handler = OWN->handler;
    NSData *data = error ? nil : OWN->data ? OWN->data : [NSData data];
    if (handler) {
        void (^block)(NSData *, NSURLResponse *, NSError *) = handler;
        [self tq_call:^{ block(data, [self response], error); }];
        [handler release];
        OWN->handler = nil;
        return;
    }
    [self tq_call:^{
        id delegate = [self tq_delegateFor:@selector(URLSession:task:didCompleteWithError:)];
        [delegate URLSession:OWN->session task:self didCompleteWithError:error];
    }];
}

@end

@implementation NSURLSessionDataTask
@end
@implementation NSURLSessionUploadTask
@end

@implementation NSURLSessionDownloadTask

/* What is needed to go on, if the server can. */
- (NSData *)tq_resumeData {
    NSHTTPURLResponse *response = (NSHTTPURLResponse *)[self response];
    if (OWN->output < 0 || ![response isKindOfClass:[NSHTTPURLResponse class]])
        return nil;
    NSString *tag = [response valueForHTTPHeaderField:@"ETag"], *date = [response valueForHTTPHeaderField:@"Last-Modified"];
    NSString *validator = tag && ![tag hasPrefix:@"W/"] ? tag : date;
    NSURLRequest *request = [self currentRequest];
    if (!validator || [[response valueForHTTPHeaderField:@"Accept-Ranges"] isEqual:@"none"] || ![[request HTTPMethod] isEqual:@"GET"] ||
        ([response statusCode] != 200 && [response statusCode] != 206))
        return nil;
    off_t have = lseek(OWN->output, 0, SEEK_END);
    if (have <= 0)
        return nil;
    NSDictionary *fields = [request allHTTPHeaderFields];
    return [NSPropertyListSerialization dataWithPropertyList:@{
        @"TqDownload": @1, @"URL": [[request URL] absoluteString], @"Method": [request HTTPMethod], @"Fields": fields ? fields : @{},
        @"File": OWN->path, @"Received": [NSNumber numberWithLongLong:have], @"Validator": validator
    } format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
}
- (void)cancelByProducingResumeData:(void (^)(NSData *))handler {
    LOCKED(if (OWN->state != NSURLSessionTaskStateCompleted) OWN->state = NSURLSessionTaskStateCanceling);
    dispatch_async(WORK, ^{
        if (OWN->over) {
            [self tq_call:^{ handler(nil); }];
            return;
        }
        OWN->resume_handler = [handler copy];
        [self tq_endWithCode:NSURLErrorCancelled];
    });
}
- (void)tq_tellEnd:(NSError *)error {
    NSString *path = OWN->path;
    NSData *resume = error ? [self tq_resumeData] : nil;
    if (OWN->output >= 0)
        close(OWN->output);
    OWN->output = -1;
    if (resume && !OWN->resume_handler) {
        NSMutableDictionary *info = [NSMutableDictionary dictionaryWithDictionary:[error userInfo]];
        [info setObject:resume forKey:NSURLSessionDownloadTaskResumeData];
        error = [NSError errorWithDomain:[error domain] code:[error code] userInfo:info];
        NSError *old;
        LOCKED(old = OWN->error; OWN->error = [error copy]);
        [old release];
    }
    if (OWN->resume_handler) {
        void (^handler)(NSData *) = OWN->resume_handler;
        [self tq_call:^{ handler(resume); }];
        [handler release];
        OWN->resume_handler = nil;
    }
    if (error && !resume && path)
        unlink([path fileSystemRepresentation]);
    NSURL *place = path ? [NSURL fileURLWithPath:path isDirectory:NO] : nil;
    if (OWN->handler) {
        void (^handler)(NSURL *, NSURLResponse *, NSError *) = OWN->handler;
        [self tq_call:^{
            handler(error ? nil : place, [self response], error);
            if (!error)
                unlink([path fileSystemRepresentation]);
        }];
        [handler release];
        OWN->handler = nil;
        return;
    }
    if (!error && path)
        [self tq_call:^{
            [[self tq_delegateFor:@selector(URLSession:downloadTask:didFinishDownloadingToURL:)] URLSession:OWN->session downloadTask:self didFinishDownloadingToURL:place];
            unlink([path fileSystemRepresentation]);
        }];
    [super tq_tellEnd:error];
}

@end
