/* SPDX-License-Identifier: BSD-2-Clause */
/* A server whose certificate nobody knows, docs/lld/transport.md §4. */
#include "../Fixtures/story.h"


#include "../Fixtures/server.h"
#include "../Fixtures/server-tls.h"

#include <dispatch/dispatch.h>

@interface Judge : NSObject <NSURLSessionDataDelegate, NSURLSessionWebSocketDelegate> {
@public
    dispatch_semaphore_t done;
    int answer;
}
@end
@implementation Judge
- (void)URLSession:(NSURLSession *)session didReceiveChallenge:(NSURLAuthenticationChallenge *)challenge completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential *))handler {
    NSURLProtectionSpace *space = [challenge protectionSpace];
    say(@"%@ of %@, trust %d", [space authenticationMethod], [space host], [space serverTrust] != NULL);
    handler(answer, answer == NSURLSessionAuthChallengeUseCredential ? [NSURLCredential credentialForTrust:[space serverTrust]] : nil);
}
- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    say(@"data '%@'", [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease]);
}
- (void)URLSession:(NSURLSession *)session webSocketTask:(NSURLSessionWebSocketTask *)task didOpenWithProtocol:(NSString *)protocol {
    say(@"open");
    [task cancelWithCloseCode:NSURLSessionWebSocketCloseCodeNormalClosure reason:nil];
}
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    say(@"complete %@ %ld", [error domain], (long)[error code]);
    dispatch_semaphore_signal(done);
}
@end

static void load(NSString *scheme, int answer) {
    Judge *judge = [[[Judge alloc] init] autorelease];
    judge->done = dispatch_semaphore_create(0);
    judge->answer = answer;
    NSURLSession *s = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration ephemeralSessionConfiguration] delegate:judge delegateQueue:nil];
    BOOL socket = [scheme isEqual:@"wss"];
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@://localhost:%d%s", scheme, server_port, socket ? "/ws" : "/hello"]];
    [(socket ? (NSURLSessionTask *)[s webSocketTaskWithURL:url] : [s dataTaskWithURL:url]) resume];
    if (dispatch_semaphore_wait(judge->done, dispatch_time(DISPATCH_TIME_NOW, 900 * NSEC_PER_MSEC)))
        say(@"no end");
    [s invalidateAndCancel];
    char *heard = server_heard();
    say(@"server: %s", heard[0] ? "heard" : "nothing");
    free(heard);
}

/* Nobody vouches for the server's certificate. */
TEST(a_refused_certificate, "-[NSURLProtectionSpace serverTrust]") {
    serve_here_with_tls();
    load(@"https", NSURLSessionAuthChallengePerformDefaultHandling);
    load(@"https", NSURLSessionAuthChallengeCancelAuthenticationChallenge);
    SAYS("NSURLAuthenticationMethodServerTrust of localhost, trust 1\ncomplete NSURLErrorDomain -1202\nserver: nothing\nNSURLAuthenticationMethodServerTrust of localhost, trust 1\ncomplete NSURLErrorDomain -999\nserver: nothing", told());
}
TEST(an_accepted_certificate, "+[NSURLCredential credentialForTrust:]") {
    serve_here_with_tls();
    load(@"https", NSURLSessionAuthChallengeUseCredential);
    load(@"wss", NSURLSessionAuthChallengeUseCredential);
    SAYS("NSURLAuthenticationMethodServerTrust of localhost, trust 1\ndata 'hello'\ncomplete (null) 0\nserver: heard\nNSURLAuthenticationMethodServerTrust of localhost, trust 1\nopen\ncomplete (null) 0\nserver: heard", told());
}
TEST(nobody_asked, "-[NSURLSession dataTaskWithURL:]") {
    serve_here_with_tls();
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [[[NSURLSession sharedSession] dataTaskWithURL:[NSURL URLWithString:[NSString stringWithFormat:@"https://localhost:%d/hello", server_port]]
                                 completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        (void)response;
        say(@"%@ %@ %ld", data, [error domain], (long)[error code]);
        dispatch_semaphore_signal(done);
    }] resume];
    dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 900 * NSEC_PER_MSEC));
    SAYS("(null) NSURLErrorDomain -1202", told());
}
