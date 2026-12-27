/* SPDX-License-Identifier: BSD-2-Clause */
/* Tasks against a server on the loopback interface, docs/lld/url-session.md. */
#include "../Fixtures/story.h"


#include "../Fixtures/server.h"

#include <dispatch/dispatch.h>
#include <errno.h>
#include <unistd.h>

static NSURL *at(NSString *path) { return [NSURL URLWithString:[NSString stringWithFormat:@"http://127.0.0.1:%d%@", server_port, path]]; }
static NSString *text_of(NSData *data) { return data ? [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease] : nil; }
/* The path alone, since the port is another each time. */
static NSString *place(NSURL *url) { return [url path]; }
static NSString *fault(NSError *error) { return error ? [NSString stringWithFormat:@"%@ %ld %@", [error domain], (long)[error code], place([[error userInfo] objectForKey:NSURLErrorFailingURLErrorKey])] : @"no error"; }
static NSString *fault_of_system(NSError *error) { return [error code] == EMSGSIZE ? @"too long" : [error code] == ENOTCONN ? @"not connected" : @"another"; }
static bool wait_for(dispatch_semaphore_t what) { return !dispatch_semaphore_wait(what, dispatch_time(DISPATCH_TIME_NOW, 900 * NSEC_PER_MSEC)); }

/* Tells everything it hears. The lock of the story is the delegate queue, which does one thing at a time. */
@interface Listener : NSObject <NSURLSessionDataDelegate, NSURLSessionDownloadDelegate, NSURLSessionWebSocketDelegate> {
@public
    dispatch_semaphore_t done;
    NSURLSessionResponseDisposition disposition;
    NSString *user;
    BOOL quits, refuses, streams;
    int challenges;
}
@end
@implementation Listener
- (instancetype)init {
    if ((self = [super init])) {
        done = dispatch_semaphore_create(0);
        disposition = NSURLSessionResponseAllow;
    }
    return self;
}
- (void)URLSession:(NSURLSession *)session didBecomeInvalidWithError:(NSError *)error {
    say(@"invalid %@", fault(error));
    dispatch_semaphore_signal(done);
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
        completionHandler:(void (^)(NSURLRequest *))handler {
    say(@"redirect %ld to %@ %@", (long)[response statusCode], [request HTTPMethod], place([request URL]));
    handler(refuses ? nil : request);
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didReceiveChallenge:(NSURLAuthenticationChallenge *)challenge
        completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential *))handler {
    say(@"challenge %@ %@ after %ld, proposed %@", [[challenge protectionSpace] authenticationMethod], [[challenge protectionSpace] realm], (long)[challenge previousFailureCount],
        [[challenge proposedCredential] user]);
    if (quits || challenges++ > 1)
        handler(NSURLSessionAuthChallengeCancelAuthenticationChallenge, nil);
    else if (user)
        handler(NSURLSessionAuthChallengeUseCredential, [NSURLCredential credentialWithUser:user password:challenges > 1 || [user isEqual:@"user"] ? @"pass" : @"bad" persistence:NSURLCredentialPersistenceNone]);
    else
        handler(NSURLSessionAuthChallengePerformDefaultHandling, nil);
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task needNewBodyStream:(void (^)(NSInputStream *))handler {
    say(@"new body");
    handler([NSInputStream inputStreamWithData:[@"stream" dataUsingEncoding:NSUTF8StringEncoding]]);
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    say(@"complete %@, state %ld", [[error domain] isEqual:NSPOSIXErrorDomain] ? fault_of_system(error) : fault(error), (long)[task state]);
    dispatch_semaphore_signal(done);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))handler {
    say(@"response %ld %@ %@", (long)[(NSHTTPURLResponse *)response statusCode], [response MIMEType], place([response URL]));
    handler(disposition);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didBecomeDownloadTask:(NSURLSessionDownloadTask *)download {
    say(@"download now, same number %d", [task taskIdentifier] == [download taskIdentifier]);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data { say(@"data '%@'", text_of(data)); }
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task willCacheResponse:(NSCachedURLResponse *)proposed completionHandler:(void (^)(NSCachedURLResponse *))handler {
    say(@"to cache %lu", (unsigned long)[[proposed data] length]);
    handler(proposed);
}
- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task didFinishDownloadingToURL:(NSURL *)file {
    say(@"file of %lu", (unsigned long)[[NSData dataWithContentsOfURL:file] length]);
}
- (void)URLSession:(NSURLSession *)session downloadTask:(NSURLSessionDownloadTask *)task didResumeAtOffset:(int64_t)offset expectedTotalBytes:(int64_t)total {
    say(@"goes on at %lld of %lld", (long long)offset, (long long)total);
}
- (void)URLSession:(NSURLSession *)session webSocketTask:(NSURLSessionWebSocketTask *)task didOpenWithProtocol:(NSString *)protocol { say(@"open %@", protocol); }
- (void)URLSession:(NSURLSession *)session webSocketTask:(NSURLSessionWebSocketTask *)task didCloseWithCode:(NSURLSessionWebSocketCloseCode)code reason:(NSData *)reason {
    say(@"closed %ld '%@'", (long)code, text_of(reason));
}
@end

static Listener *listener;
static NSURLSession *a_session(void) {
    serve_here();
    free(server_heard()); /* of another test */
    listener = [[Listener alloc] init];
    return [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration ephemeralSessionConfiguration] delegate:listener delegateQueue:nil];
}
static NSMutableURLRequest *request(NSString *method, NSString *path, NSString *body) {
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:at(path)];
    [r setHTTPMethod:method];
    [r setHTTPBody:[body dataUsingEncoding:NSUTF8StringEncoding]];
    return r;
}
/* Runs one task to its end, and tells what the server heard. */
static void go(NSURLSessionTask *task) {
    [task resume];
    if (!wait_for(listener->done))
        say(@"no end");
    if ([[[task originalRequest] HTTPBody] length])
        say(@"sent %lld of %lld", (long long)[task countOfBytesSent], (long long)[task countOfBytesExpectedToSend]);
    char *heard = server_heard();
    say(@"server: %@", [[[NSString stringWithUTF8String:heard] componentsSeparatedByString:@"\n"] componentsJoinedByString:@", "]);
    free(heard);
}

TEST(a_task, "-[NSURLSession dataTaskWithURL:]") {
    NSURLSession *s = a_session();
    NSURLSessionTask *task = [s dataTaskWithURL:at(@"/hello")];
    go(task);
    say(@"%lld %lld %@", (long long)[task countOfBytesReceived], (long long)[task countOfBytesExpectedToReceive], [task error]);
    go([s dataTaskWithURL:at(@"/status/404")]);
    go([s dataTaskWithURL:at(@"/chunked")]);
    go([s dataTaskWithURL:at(@"/gzip")]);
    go([s dataTaskWithRequest:request(@"HEAD", @"/hello", nil)]);
    [s finishTasksAndInvalidate];
    wait_for(listener->done);
    SAYS("response 200 text/plain /hello\ndata 'hello'\nto cache 5\ncomplete no error, state 3\nserver: GET /hello\n5 5 (null)\nresponse 404 text/plain /status/404\ndata 'body'\nto cache 4\ncomplete no error, state 3\nserver: GET /status/404\nresponse 200 text/plain /chunked\ndata 'hello'\nto cache 5\ncomplete no error, state 3\nserver: GET /chunked\nresponse 200 text/plain /gzip\ndata 'hello'\nto cache 5\ncomplete no error, state 3\nserver: GET /gzip\nresponse 200 text/plain /hello\nto cache 0\ncomplete no error, state 3\nserver: HEAD /hello\ninvalid no error", told());
}
TEST(bodies, "-[NSURLSession uploadTaskWithRequest:fromData:]") {
    NSURLSession *s = a_session();
    go([s dataTaskWithRequest:request(@"POST", @"/echo", @"a=b")]);
    go([s uploadTaskWithRequest:request(@"PUT", @"/echo", nil) fromData:[@"up" dataUsingEncoding:NSUTF8StringEncoding]]);
    go([s uploadTaskWithStreamedRequest:request(@"POST", @"/echo", nil)]);
    NSString *file = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
    [@"of a file" writeToFile:file atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    go([s uploadTaskWithRequest:request(@"PUT", @"/echo", nil) fromFile:[NSURL fileURLWithPath:file]]);
    unlink([file fileSystemRepresentation]);
    SAYS("response 200 text/plain /echo\ndata 'POST /echo Content-Type: application/x-www-form-urlencoded Content-Length: 3 Accept: */* 3 a=b'\nto cache 94\ncomplete no error, state 3\nsent 3 of 3\nserver: POST /echo\nresponse 200 text/plain /echo\ndata 'PUT /echo Content-Length: 2 Accept: */* 2 up'\ncomplete no error, state 3\nserver: PUT /echo\nnew body\nresponse 200 text/plain /echo\ndata 'POST /echo Content-Type: application/x-www-form-urlencoded Transfer-Encoding: chunked Accept: */* 6 stream'\nto cache 106\ncomplete no error, state 3\nserver: POST /echo\nresponse 200 text/plain /echo\ndata 'PUT /echo Content-Type: application/octet-stream Content-Length: 9 Accept: */* 9 of a file'\ncomplete no error, state 3\nserver: PUT /echo", told());
}
TEST(redirects, "-[NSURLSessionTask currentRequest]") {
    NSURLSession *s = a_session();
    go([s dataTaskWithRequest:request(@"POST", @"/to/301/echo", @"b")]);
    go([s dataTaskWithRequest:request(@"PUT", @"/to/302/echo", @"b")]);
    go([s dataTaskWithRequest:request(@"PUT", @"/to/303/echo", @"b")]);
    go([s dataTaskWithRequest:request(@"POST", @"/to/307/echo", @"b")]);
    NSURLSessionTask *task = [s dataTaskWithURL:at(@"/to/308/to/301/hello")];
    go(task);
    say(@"%@ %@", place([[task originalRequest] URL]), place([[task currentRequest] URL]));
    listener->refuses = YES;
    go([s dataTaskWithURL:at(@"/to/302/hello")]);
    SAYS("redirect 301 to GET /echo\nresponse 200 text/plain /echo\ndata 'GET /echo Accept: */* 0 '\nto cache 24\ncomplete no error, state 3\nsent 1 of 1\nserver: POST /to/301/echo, GET /echo\nredirect 302 to PUT /echo\nresponse 200 text/plain /echo\ndata 'PUT /echo Content-Length: 1 Accept: */* 1 b'\ncomplete no error, state 3\nsent 1 of 1\nserver: PUT /to/302/echo, PUT /echo\nredirect 303 to GET /echo\nresponse 200 text/plain /echo\ndata 'GET /echo Accept: */* 0 '\nto cache 24\ncomplete no error, state 3\nsent 1 of 1\nserver: PUT /to/303/echo, GET /echo\nredirect 307 to POST /echo\nresponse 200 text/plain /echo\ndata 'POST /echo Content-Type: application/x-www-form-urlencoded Content-Length: 1 Accept: */* 1 b'\nto cache 92\ncomplete no error, state 3\nsent 1 of 1\nserver: POST /to/307/echo, POST /echo\nredirect 308 to GET /to/301/hello\nredirect 301 to GET /hello\nresponse 200 text/plain /hello\ndata 'hello'\nto cache 5\ncomplete no error, state 3\nserver: GET /to/308/to/301/hello, GET /to/301/hello, GET /hello\n/to/308/to/301/hello /hello\nredirect 302 to GET /hello\nresponse 302 text/plain /to/302/hello\ndata 'moved'\ncomplete no error, state 3\nserver: GET /to/302/hello", told());
}
TEST(names_and_passwords, "NSURLAuthenticationChallenge") {
    NSURLSession *s = a_session();
    listener->user = @"user";
    go([s dataTaskWithURL:at(@"/basic")]);
    listener->challenges = 0;
    go([s dataTaskWithURL:at(@"/digest")]);
    listener->user = @"nobody";
    listener->challenges = 0;
    go([s dataTaskWithURL:at(@"/basic")]);
    listener->quits = YES;
    go([s dataTaskWithURL:at(@"/basic")]);
    SAYS("challenge NSURLAuthenticationMethodHTTPBasic here after 0, proposed (null)\nresponse 200 text/plain /basic\ndata 'let in'\nto cache 6\ncomplete no error, state 3\nserver: GET /basic, GET /basic\nchallenge NSURLAuthenticationMethodHTTPDigest there after 0, proposed (null)\nresponse 200 text/plain /digest\ndata 'let in'\nto cache 6\ncomplete no error, state 3\nserver: GET /digest, GET /digest\nchallenge NSURLAuthenticationMethodHTTPBasic here after 0, proposed (null)\nchallenge NSURLAuthenticationMethodHTTPBasic here after 1, proposed nobody\nchallenge NSURLAuthenticationMethodHTTPBasic here after 2, proposed nobody\ncomplete NSURLErrorDomain -999 /basic, state 3\nserver: GET /basic, GET /basic, GET /basic\nchallenge NSURLAuthenticationMethodHTTPBasic here after 0, proposed (null)\ncomplete NSURLErrorDomain -999 /basic, state 3\nserver: GET /basic", told());
}
TEST(cancelling, "-[NSURLSessionTask cancel]") {
    NSURLSession *s = a_session();
    listener->disposition = NSURLSessionResponseCancel;
    go([s dataTaskWithURL:at(@"/slow")]);
    NSURLSessionTask *task = [s dataTaskWithURL:at(@"/never")];
    [task resume];
    usleep(30000);
    [task cancel];
    NSURLSessionTaskState state = [task state];
    wait_for(listener->done);
    say(@"over at once %d", state > NSURLSessionTaskStateSuspended);
    task = [s dataTaskWithURL:at(@"/never")];
    [task cancel];
    wait_for(listener->done);
    say(@"%ld %@", (long)[task state], fault([task error]));
    [[s dataTaskWithURL:at(@"/never")] resume];
    usleep(30000);
    [s invalidateAndCancel];
    wait_for(listener->done);
    wait_for(listener->done);
    SAYS("response 200 application/octet-stream /slow\ncomplete NSURLErrorDomain -999 /slow, state 3\nserver: GET /slow\ncomplete NSURLErrorDomain -999 /never, state 3\nover at once 1\ncomplete NSURLErrorDomain -999 /never, state 3\n3 NSURLErrorDomain -999 /never\ncomplete NSURLErrorDomain -999 /never, state 3\ninvalid no error", told());
}
TEST(failures, "NSURLErrorDomain") {
    NSURLSession *s = a_session();
    [[s dataTaskWithURL:at(@"/drop")] resume]; /* Apple's tries it more than once */
    wait_for(listener->done);
    free(server_heard());
    NSMutableURLRequest *slow = request(@"GET", @"/never", nil);
    [slow setTimeoutInterval:0.1];
    go([s dataTaskWithRequest:slow]);
    go([s dataTaskWithURL:[NSURL URLWithString:@"zork://h/x"]]);
    go([s dataTaskWithRequest:request(@"GET", @"/hello", @"body")]);
    go([s dataTaskWithURL:[NSURL URLWithString:@"file:///no/such"]]);
    /* A port where nobody listens: one that was bound and is closed. */
    struct sockaddr_in address = {.sin_family = AF_INET, .sin_addr.s_addr = htonl(INADDR_LOOPBACK)};
    socklen_t length = sizeof address;
    int nobody = socket(AF_INET, SOCK_STREAM, 0);
    bind(nobody, (struct sockaddr *)&address, sizeof address);
    getsockname(nobody, (struct sockaddr *)&address, &length);
    close(nobody);
    go([s dataTaskWithURL:[NSURL URLWithString:[NSString stringWithFormat:@"http://127.0.0.1:%d/x", ntohs(address.sin_port)]]]);
    SAYS("complete NSURLErrorDomain -1005 /drop, state 3\ncomplete NSURLErrorDomain -1001 /never, state 3\nserver: GET /never\ncomplete NSURLErrorDomain -1002 /x, state 3\nserver: \ncomplete NSURLErrorDomain -1103 /hello, state 3\nsent 0 of 0\nserver: \ncomplete NSURLErrorDomain -1100 /no/such, state 3\nserver: \ncomplete NSURLErrorDomain -1004 /x, state 3\nserver: ", told());
}
TEST(handlers, "-[NSURLSession dataTaskWithURL:completionHandler:]") {
    serve_here();
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    for (NSString *path in @[@"/hello", @"/status/204", @"/drop"]) {
        [[[NSURLSession sharedSession] dataTaskWithURL:at(path) completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            say(@"%@ '%@' %ld %@ main %d", path, text_of(data), (long)[(NSHTTPURLResponse *)response statusCode], fault(error), [NSThread isMainThread]);
            dispatch_semaphore_signal(done);
        }] resume];
        wait_for(done);
    }
    [[[NSURLSession sharedSession] dataTaskWithURL:[NSURL URLWithString:@"data:text/plain;charset=utf-8;base64,aGk="] completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        say(@"'%@' %@ %@ %lld %@", text_of(data), [response MIMEType], [response textEncodingName], [response expectedContentLength], fault(error));
        dispatch_semaphore_signal(done);
    }] resume];
    wait_for(done);
    SAYS("/hello 'hello' 200 no error main 0\n/status/204 '' 204 no error main 0\n/drop '(null)' 0 NSURLErrorDomain -1005 /drop main 0\n'hi' text/plain utf-8 2 no error", told());
}
TEST(downloads, "-[NSURLSession downloadTaskWithURL:]") {
    NSURLSession *s = a_session();
    go([s downloadTaskWithURL:at(@"/file")]);
    __block NSURL *file = nil;
    [[s downloadTaskWithURL:at(@"/hello") completionHandler:^(NSURL *found, NSURLResponse *response, NSError *error) {
        (void)response, (void)error;
        file = [[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]]] retain];
        say(@"moved %d", [[NSFileManager defaultManager] moveItemAtURL:found toURL:file error:NULL]);
        dispatch_semaphore_signal(listener->done);
    }] resume];
    wait_for(listener->done);
    say(@"'%@'", text_of([NSData dataWithContentsOfURL:file]));
    [[NSFileManager defaultManager] removeItemAtURL:file error:NULL];
    [file release];
    free(server_heard());
    listener->disposition = NSURLSessionResponseBecomeDownload;
    go([s dataTaskWithURL:at(@"/hello")]);
    SAYS("file of 100000\ncomplete no error, state 3\nserver: GET /file\nmoved 1\n'hello'\nresponse 200 text/plain /hello\ndownload now, same number 1\nfile of 5\ncomplete no error, state 3\nserver: GET /hello", told());
}
TEST(downloads_that_go_on, "-[NSURLSession downloadTaskWithResumeData:]") {
    NSURLSession *s = a_session();
    NSURLSessionDownloadTask *task = [s downloadTaskWithURL:at(@"/part")];
    [task resume];
    while ([task countOfBytesReceived] < 20000 && usleep(1000) == 0) {}
    __block NSData *kept = nil;
    dispatch_semaphore_t given = dispatch_semaphore_create(0);
    [task cancelByProducingResumeData:^(NSData *data) {
        kept = [data retain];
        dispatch_semaphore_signal(given);
    }];
    wait_for(given);
    wait_for(listener->done);
    say(@"data %d", kept != nil);
    free(server_heard());
    go([s downloadTaskWithResumeData:kept]);
    [kept release];
    SAYS("complete NSURLErrorDomain -999 /part, state 3\ndata 1\ngoes on at 20000 of 40000\nfile of 40000\ncomplete no error, state 3\nserver: GET /part", told());
}
TEST(cookies_and_the_cache, "-[NSURLSessionConfiguration HTTPCookieStorage]") {
    NSURLSession *s = a_session();
    go([s dataTaskWithURL:at(@"/cookie")]);
    say(@"%lu", (unsigned long)[[[[s configuration] HTTPCookieStorage] cookiesForURL:at(@"/cookie")] count]);
    go([s dataTaskWithURL:at(@"/cached")]);
    usleep(50000); /* it is kept after the end */
    go([s dataTaskWithURL:at(@"/cached")]);
    NSMutableURLRequest *anew = request(@"GET", @"/cached", nil);
    [anew setCachePolicy:NSURLRequestReloadIgnoringLocalCacheData];
    go([s dataTaskWithRequest:anew]);
    NSMutableURLRequest *kept = request(@"GET", @"/hello?none", nil);
    [kept setCachePolicy:NSURLRequestReturnCacheDataDontLoad];
    go([s dataTaskWithRequest:kept]);
    SAYS("response 200 text/plain /cookie\ndata 'set'\nto cache 3\ncomplete no error, state 3\nserver: GET /cookie\n1\nresponse 200 text/plain /cached\ndata 'kept'\nto cache 4\ncomplete no error, state 3\nserver: GET /cached\nresponse 200 text/plain /cached\ndata 'kept'\nto cache 4\ncomplete no error, state 3\nserver: \nresponse 200 text/plain /cached\ndata 'kept'\nto cache 4\ncomplete no error, state 3\nserver: GET /cached\ncomplete NSURLErrorDomain -1008 /hello, state 3\nserver: ", told());
}

static NSURLSessionWebSocketTask *a_socket(NSURLSession *s, NSString *path) {
    return [s webSocketTaskWithURL:[NSURL URLWithString:[NSString stringWithFormat:@"ws://127.0.0.1:%d%@", server_port, path]]];
}
static void receive(NSURLSessionWebSocketTask *task) {
    dispatch_semaphore_t got = dispatch_semaphore_create(0);
    [task receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *message, NSError *error) {
        say(@"message %ld '%@' %lu bytes %@ %d", (long)[message type], [[message string] length] < 100 ? [message string] : @"long", (unsigned long)[[message data] length], [error domain],
            [error code] == ENOTCONN);
        dispatch_semaphore_signal(got);
    }];
    if (!wait_for(got))
        say(@"no message");
}
TEST(messages, "NSURLSessionWebSocketTask") {
    NSURLSession *s = a_session();
    NSURLSessionWebSocketTask *task = a_socket(s, @"/ws");
    [task resume];
    for (NSString *text in @[@"h\u00e9llo", @"", [@"" stringByPaddingToLength:70000 withString:@"abc" startingAtIndex:0]]) {
        [task sendMessage:[[[NSURLSessionWebSocketMessage alloc] initWithString:text] autorelease] completionHandler:^(NSError *error) { (void)error; }];
        receive(task);
    }
    [task sendMessage:[[[NSURLSessionWebSocketMessage alloc] initWithData:[NSData dataWithBytes:"\0\1" length:2]] autorelease] completionHandler:^(NSError *error) { (void)error; }];
    receive(task);
    dispatch_semaphore_t pong = dispatch_semaphore_create(0);
    [task sendPingWithPongReceiveHandler:^(NSError *error) {
        say(@"pong %@", error);
        dispatch_semaphore_signal(pong);
    }];
    wait_for(pong);
    [task cancelWithCloseCode:NSURLSessionWebSocketCloseCodeGoingAway reason:[@"off" dataUsingEncoding:NSUTF8StringEncoding]];
    wait_for(listener->done);
    say(@"%ld", (long)[(NSHTTPURLResponse *)[task response] statusCode]);
    SAYS("open (null)\nmessage 1 'héllo' 0 bytes (null) 0\nmessage 1 '' 0 bytes (null) 0\nmessage 1 'long' 0 bytes (null) 0\nmessage 0 '(null)' 2 bytes (null) 0\npong (null)\nclosed 1001 'off'\ncomplete no error, state 3\n101", told());
}
TEST(sockets_that_end, "-[NSURLSessionWebSocketTask closeCode]") {
    NSURLSession *s = a_session();
    NSURLSessionWebSocketTask *task = a_socket(s, @"/ws-close");
    dispatch_semaphore_t got = dispatch_semaphore_create(0);
    [task receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *message, NSError *error) { /* Apple's sees the end only if a message is awaited */
        (void)message, (void)error;
        dispatch_semaphore_signal(got);
    }];
    [task resume];
    wait_for(got);
    wait_for(listener->done);
    say(@"%ld '%@'", (long)[task closeCode], text_of([task closeReason]));
    task = a_socket(s, @"/hello");
    [task resume];
    wait_for(listener->done);
    say(@"%ld", (long)[(NSHTTPURLResponse *)[task response] statusCode]);
    task = a_socket(s, @"/ws");
    [task setMaximumMessageSize:10];
    [task resume];
    [task sendMessage:[[[NSURLSessionWebSocketMessage alloc] initWithString:@"eleven char"] autorelease] completionHandler:^(NSError *error) { (void)error; }];
    [task receiveMessageWithCompletionHandler:^(NSURLSessionWebSocketMessage *message, NSError *error) {
        (void)message;
        say(@"too long %d", [error code] == EMSGSIZE);
        dispatch_semaphore_signal(got);
    }];
    wait_for(got);
    wait_for(listener->done);
    SAYS("open (null)\nclosed 4001 'bye'\ncomplete no error, state 3\n4001 'bye'\ncomplete NSURLErrorDomain -1011 /hello, state 3\n200\nopen (null)\ntoo long 1\ncomplete too long, state 3", told());
}

/* ---- A program's own protocol: no server runs, so no socket is opened */

@interface Own : NSURLProtocol
@end
static dispatch_semaphore_t stopped;
@implementation Own
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return [[[request URL] scheme] isEqual:@"tqt"]; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    NSURL *url = [[self request] URL];
    NSString *path = [url path];
    if ([path isEqual:@"/fails"]) {
        [[self client] URLProtocol:self didFailWithError:[NSError errorWithDomain:@"Mine" code:7 userInfo:nil]];
        return;
    }
    if ([path isEqual:@"/moved"]) {
        NSHTTPURLResponse *moved = [[[NSHTTPURLResponse alloc] initWithURL:url statusCode:302 HTTPVersion:@"HTTP/1.1" headerFields:nil] autorelease];
        [[self client] URLProtocol:self wasRedirectedToRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"tqt://h/there"]] redirectResponse:moved];
        return;
    }
    NSHTTPURLResponse *response = [[[NSHTTPURLResponse alloc] initWithURL:url statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:@{@"Content-Type": @"text/x-own"}] autorelease];
    [[self client] URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    [[self client] URLProtocol:self didLoadData:[path dataUsingEncoding:NSUTF8StringEncoding]];
    [[self client] URLProtocolDidFinishLoading:self];
}
- (void)stopLoading { dispatch_semaphore_signal(stopped); }
@end
TEST(own_protocols, "NSURLProtocol") {
    stopped = dispatch_semaphore_create(0);
    listener = [[Listener alloc] init];
    NSURLSessionConfiguration *configuration = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    [configuration setProtocolClasses:@[[Own class]]];
    NSURLSession *s = [NSURLSession sessionWithConfiguration:configuration delegate:listener delegateQueue:nil];
    for (NSString *path in @[@"tqt://h/a", @"tqt://h/fails", @"tqt://h/moved"]) {
        [[s dataTaskWithURL:[NSURL URLWithString:path]] resume];
        wait_for(listener->done);
        say(@"stopped %d", wait_for(stopped));
    }
    SAYS("response 200 text/x-own /a\ndata '/a'\ncomplete no error, state 3\nstopped 1\ncomplete Mine 7 (null), state 3\nstopped 1\nredirect 302 to GET /there\nresponse 200 text/x-own /there\ndata '/there'\ncomplete no error, state 3\nstopped 1", told());
}
TEST(registered_protocols, "+[NSURLProtocol registerClass:]") {
    stopped = dispatch_semaphore_create(0);
    NSURLRequest *r = [NSURLRequest requestWithURL:[NSURL URLWithString:@"tqt://h/a"]];
    say(@"%d %d", [NSURLConnection canHandleRequest:r], [NSURLProtocol registerClass:[NSObject class]]);
    say(@"%d %d", [NSURLProtocol registerClass:[Own class]], [NSURLConnection canHandleRequest:r]);
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [[[NSURLSession sharedSession] dataTaskWithRequest:r completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        say(@"'%@' %@ %@", text_of(data), [response MIMEType], fault(error));
        dispatch_semaphore_signal(done);
    }] resume];
    wait_for(done);
    [NSURLProtocol unregisterClass:[Own class]];
    say(@"%d", [NSURLConnection canHandleRequest:r]);
    SAYS("0 0\n1 1\n'/a' text/x-own no error\n0", told());
}

/* ---- The older class */

#pragma clang diagnostic ignored "-Wdeprecated-declarations"

@interface Older : NSObject <NSURLConnectionDataDelegate> {
@public
    BOOL done;
}
@end
@implementation Older
- (NSURLRequest *)connection:(NSURLConnection *)connection willSendRequest:(NSURLRequest *)request redirectResponse:(NSURLResponse *)response {
    say(@"will send %@ after %ld", place([request URL]), (long)[(NSHTTPURLResponse *)response statusCode]);
    return request;
}
- (void)connection:(NSURLConnection *)connection willSendRequestForAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge {
    say(@"challenge %ld", (long)[challenge previousFailureCount]);
    [[challenge sender] useCredential:[NSURLCredential credentialWithUser:@"user" password:@"pass" persistence:NSURLCredentialPersistenceNone] forAuthenticationChallenge:challenge];
}
- (void)connection:(NSURLConnection *)connection didReceiveResponse:(NSURLResponse *)response { say(@"response %ld main %d", (long)[(NSHTTPURLResponse *)response statusCode], [NSThread isMainThread]); }
- (void)connection:(NSURLConnection *)connection didReceiveData:(NSData *)data { say(@"data '%@'", text_of(data)); }
- (void)connectionDidFinishLoading:(NSURLConnection *)connection {
    say(@"finished");
    done = YES;
}
- (void)connection:(NSURLConnection *)connection didFailWithError:(NSError *)error {
    say(@"failed %@", fault(error));
    done = YES;
}
@end
TEST(connections, "NSURLConnection") {
    serve_here();
    for (NSString *path in @[@"/hello", @"/to/302/hello", @"/basic", @"/drop"]) {
        Older *older = [[[Older alloc] init] autorelease];
        [NSURLConnection connectionWithRequest:request(@"GET", path, nil) delegate:older];
        for (int i = 0; i < 90 && !older->done; i++)
            [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    }
    NSURLResponse *response = nil;
    NSError *error = nil;
    NSData *data = [NSURLConnection sendSynchronousRequest:request(@"POST", @"/echo", @"x") returningResponse:&response error:&error];
    say(@"'%@' %ld %@", text_of(data), (long)[(NSHTTPURLResponse *)response statusCode], fault(error));
    data = [NSURLConnection sendSynchronousRequest:request(@"GET", @"/drop", nil) returningResponse:&response error:&error];
    say(@"%@ %@ %@", data, response, fault(error));
    SAYS("will send /hello after 0\nresponse 200 main 1\ndata 'hello'\nfinished\nwill send /to/302/hello after 0\nwill send /hello after 302\nresponse 200 main 1\ndata 'hello'\nfinished\nwill send /basic after 0\nchallenge 0\nresponse 200 main 1\ndata 'let in'\nfinished\nwill send /drop after 0\nfailed NSURLErrorDomain -1005 /drop\n'POST /echo Content-Type: application/x-www-form-urlencoded Content-Length: 1 Accept: */* 1 x' 200 no error\n(null) (null) NSURLErrorDomain -1005 /drop", told());
}
