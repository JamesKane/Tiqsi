/* SPDX-License-Identifier: BSD-2-Clause */
/* The values of loading by URL, docs/lld/url-session.md. */
#include "../Fixtures/story.h"


static NSURL *url(NSString *text) { return [NSURL URLWithString:text]; }

static void parts(NSString *text) {
    NSURLComponents *c = [NSURLComponents componentsWithString:text];
    say(@"%@: %@ %@ %@ %@ %@ '%@' %@ %@ = %@", text, [c scheme], [c user], [c password], [c host], [c port], [c path], [c query], [c fragment], [c string]);
}
TEST(components_read, "NSURLComponents") {
    parts(@"http://u:p@h.com:80/a/b?q=1&r=2#f");
    parts(@"");
    parts(@"a/b");
    parts(@"//h/x");
    parts(@"http://[::1]:8/x");
    parts(@"mailto:a@b");
    parts(@"http://h/a%20b?c=%26");
    parts(@"http://h?");
    parts(@"http://h/a?b?c#d");
    say(@"%d", [NSURLComponents componentsWithString:@"http://h:abc/"] != nil);
    say(@"%@", [[NSURLComponents componentsWithString:@"http://xn--mnchen-3ya.de/"] host]);
    NSURLComponents *c = [NSURLComponents componentsWithString:@"http://u@h/p?q"];
    say(@"%@ %@ %@", NSStringFromRange([c rangeOfHost]), NSStringFromRange([c rangeOfPath]), [c rangeOfFragment].location == NSNotFound ? @"none" : @"some");
    NSURL *relative = [NSURL URLWithString:@"b?x" relativeToURL:url(@"http://h/a/c")];
    say(@"%@ %@", [[NSURLComponents componentsWithURL:relative resolvingAgainstBaseURL:YES] string], [[NSURLComponents componentsWithURL:relative resolvingAgainstBaseURL:NO] string]);
    SAYS("http://u:p@h.com:80/a/b?q=1&r=2#f: http u p h.com 80 '/a/b' q=1&r=2 f = http://u:p@h.com:80/a/b?q=1&r=2#f\n: (null) (null) (null) (null) (null) '' (null) (null) = \na/b: (null) (null) (null) (null) (null) 'a/b' (null) (null) = a/b\n//h/x: (null) (null) (null) h (null) '/x' (null) (null) = //h/x\nhttp://[::1]:8/x: http (null) (null) [::1] 8 '/x' (null) (null) = http://[::1]:8/x\nmailto:a@b: mailto (null) (null) (null) (null) 'a@b' (null) (null) = mailto:a@b\nhttp://h/a%20b?c=%26: http (null) (null) h (null) '/a b' c=& (null) = http://h/a%20b?c=%26\nhttp://h?: http (null) (null) h (null) ''  (null) = http://h?\nhttp://h/a?b?c#d: http (null) (null) h (null) '/a' b?c d = http://h/a?b?c#d\n0\nmünchen.de\n{9, 1} {10, 2} none\nhttp://h/a/b?x b?x", told());
}
TEST(components_written, "-[NSURLComponents setPath:]") {
    NSURLComponents *c = [[[NSURLComponents alloc] init] autorelease];
    say(@"'%@'", [c string]);
    [c setScheme:@"https"];
    [c setHost:@"h"];
    [c setPath:@"/a b/\u00e9?;x"];
    say(@"%@ %@", [c string], [c percentEncodedPath]);
    [c setQuery:@"a=b c&d=\u00e9+/?#"];
    say(@"%@", [c string]);
    [c setFragment:@"f g#h"];
    [c setUser:@"u:@/"];
    [c setPassword:@"p:@/"];
    [c setPort:@99];
    say(@"%@", [c string]);
    [c setPath:@"rel"];
    say(@"%@ %@", [c string], [c URL]);
    @try {
        [c setPort:@-1];
    } @catch (NSException *raised) {
        say(@"%@", [raised name]);
    }
    SAYS("''\nhttps://h/a%20b/%C3%A9%3F;x /a%20b/%C3%A9%3F;x\nhttps://h/a%20b/%C3%A9%3F;x?a=b%20c&d=%C3%A9+/?%23\nhttps://u%3A%40%2F:p%3A%40%2F@h:99/a%20b/%C3%A9%3F;x?a=b%20c&d=%C3%A9+/?%23#f%20g%23h\n(null) (null)\nNSInvalidArgumentException", told());
}
TEST(query_items, "NSURLQueryItem") {
    NSURLComponents *c = [NSURLComponents componentsWithString:@"http://h/?a=%26&b&=c&d=&e=1=2"];
    for (NSURLQueryItem *item in [c queryItems])
        say(@"[%@=%@]", [item name], [item value]);
    [c setQueryItems:@[[NSURLQueryItem queryItemWithName:@"a&b" value:@"c=d&e+f/?#;"], [NSURLQueryItem queryItemWithName:@"n" value:nil]]];
    say(@"%@", [c string]);
    [c setQueryItems:@[]];
    say(@"%@", [c string]);
    [c setQueryItems:nil];
    say(@"%@", [c string]);
    say(@"%d", [[NSURLQueryItem queryItemWithName:@"a" value:@"b"] isEqual:[NSURLQueryItem queryItemWithName:@"a" value:@"b"]]);
    SAYS("[a=&]\n[b=(null)]\n[=c]\n[d=]\n[e=1=2]\nhttp://h/?a%26b=c%3Dd%26e+f/?%23;&n\nhttp://h/?\nhttp://h/\n1", told());
}

TEST(a_request, "NSMutableURLRequest") {
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:url(@"http://h/x")];
    say(@"%@ %g %lu %d %d %@ %@", [r HTTPMethod], [r timeoutInterval], (unsigned long)[r cachePolicy], [r HTTPShouldHandleCookies], [r allowsCellularAccess], [r HTTPBody], [r allHTTPHeaderFields]);
    [r setValue:@"a" forHTTPHeaderField:@"x-own"];
    [r addValue:@"b" forHTTPHeaderField:@"X-Own"];
    [r setValue:@"q" forHTTPHeaderField:@"content-type"];
    say(@"%@ %@", [r allHTTPHeaderFields], [r valueForHTTPHeaderField:@"X-OWN"]);
    [r setValue:nil forHTTPHeaderField:@"X-own"];
    say(@"%@", [r allHTTPHeaderFields]);
    [r setHTTPMethod:@"post"];
    say(@"%@", [r HTTPMethod]);
    [r setHTTPMethod:@"zork"];
    say(@"%@", [r HTTPMethod]);
    [r setHTTPBody:[@"x" dataUsingEncoding:NSUTF8StringEncoding]];
    say(@"%lu %d", (unsigned long)[[r HTTPBody] length], [r HTTPBodyStream] != nil);
    [r setHTTPBodyStream:[NSInputStream inputStreamWithData:[NSData data]]];
    say(@"%@ %d", [r HTTPBody], [r HTTPBodyStream] != nil);
    NSURLRequest *kept = [[r copy] autorelease];
    [r setURL:url(@"http://other/")];
    say(@"%@ %d %d", [kept URL], [[kept copy] autorelease] == kept, [[[kept mutableCopy] autorelease] isKindOfClass:[NSMutableURLRequest class]]);
    say(@"%d %d", [[NSURLRequest requestWithURL:url(@"http://h/x")] isEqual:[NSURLRequest requestWithURL:url(@"http://h/x")]], [kept isEqual:r]);
    SAYS("GET 60 0 1 1 (null) (null)\n{ \"Content-Type\" = q; \"X-Own\" = \"a,b\"; } a,b\n{ \"Content-Type\" = q; }\nPOST\nzork\n1 0\n(null) 1\nhttp://h/x 0 1\n1 0", told());
}
TEST(properties_of_requests, "+[NSURLProtocol setProperty:forKey:inRequest:]") {
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:url(@"http://h/x")];
    say(@"%@", [NSURLProtocol propertyForKey:@"k" inRequest:r]);
    [NSURLProtocol setProperty:@7 forKey:@"k" inRequest:r];
    say(@"%@ %@", [NSURLProtocol propertyForKey:@"k" inRequest:r], [NSURLProtocol propertyForKey:@"k" inRequest:[[r copy] autorelease]]);
    [NSURLProtocol removePropertyForKey:@"k" inRequest:r];
    say(@"%@", [NSURLProtocol propertyForKey:@"k" inRequest:r]);
    SAYS("(null)\n7 7\n(null)", told());
}

static void response(NSString *text, NSDictionary *fields) {
    NSHTTPURLResponse *r = [[[NSHTTPURLResponse alloc] initWithURL:url(text) statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:fields] autorelease];
    say(@"%@ %@ %lld %@", [r MIMEType], [r textEncodingName], [r expectedContentLength], [r suggestedFilename]);
}
TEST(a_response, "NSHTTPURLResponse") {
    response(@"http://h/a/b.txt", @{@"content-type": @"Text/HTML; Charset=UTF-8", @"Content-Length": @"12"});
    response(@"http://h/a/b.txt", @{});
    response(@"http://h/a/b", @{@"Content-Type": @"text/html"});
    response(@"http://h/", @{@"Content-Type": @"text/html"});
    response(@"http://h/", @{});
    response(@"http://h/x", @{@"Content-Disposition": @"attachment; filename=\"q r.pdf\"", @"Content-Type": @"application/pdf"});
    response(@"http://h/x", @{@"Content-Disposition": @"attachment; filename*=UTF-8''%e2%82%ac.txt"});
    response(@"http://h/x", @{@"Content-Disposition": @"attachment; filename=../../etc/pw"});
    response(@"http://h/x.tar.gz", @{@"Content-Type": @"application/gzip"});
    response(@"http://h/x.png", @{@"Content-Type": @"image/jpeg"});
    NSHTTPURLResponse *r = [[[NSHTTPURLResponse alloc] initWithURL:url(@"http://h/") statusCode:404 HTTPVersion:nil headerFields:@{@"etag": @"q", @"X-a": @"1"}] autorelease];
    say(@"%ld %@ %@ %@", (long)[r statusCode], [r allHeaderFields], [r valueForHTTPHeaderField:@"ETAG"], [r valueForHTTPHeaderField:@"x-A"]);
    NSURLResponse *plain = [[[NSURLResponse alloc] initWithURL:url(@"http://h/q/x.y") MIMEType:@"Text/Plain" expectedContentLength:7 textEncodingName:@"UTF-8"] autorelease];
    say(@"%@ %@ %lld %@ %@", [plain URL], [plain MIMEType], [plain expectedContentLength], [plain textEncodingName], [plain suggestedFilename]);
    SAYS("text/html utf-8 12 b.txt.html\n(null) (null) -1 b.txt\ntext/html (null) -1 b.html\ntext/html (null) -1 h.html\n(null) (null) -1 Unknown\napplication/pdf (null) -1 q r.pdf\n(null) (null) -1 €.txt\n(null) (null) -1 _.._etc_pw\napplication/gzip (null) -1 x.tar.gz\nimage/jpeg (null) -1 x.png.jpeg\n404 { Etag = q; \"X-a\" = 1; } q 1\nhttp://h/q/x.y Text/Plain 7 UTF-8 x.y", told());
}

TEST(credentials, "NSURLCredential") {
    NSURLCredential *c = [NSURLCredential credentialWithUser:@"u" password:@"p" persistence:NSURLCredentialPersistenceForSession];
    say(@"%@ %@ %d %lu", [c user], [c password], [c hasPassword], (unsigned long)[c persistence]);
    say(@"%d %d", [c isEqual:[NSURLCredential credentialWithUser:@"u" password:@"p" persistence:NSURLCredentialPersistenceForSession]],
        [c isEqual:[NSURLCredential credentialWithUser:@"v" password:@"p" persistence:NSURLCredentialPersistenceForSession]]);
    NSURLProtectionSpace *s = [[[NSURLProtectionSpace alloc] initWithHost:@"h" port:8 protocol:@"https" realm:@"r" authenticationMethod:nil] autorelease];
    say(@"%@ %ld %@ %@ %@ %d %d", [s host], (long)[s port], [s protocol], [s realm], [s authenticationMethod], [s receivesCredentialSecurely], [s isProxy]);
    NSURLProtectionSpace *t = [[[NSURLProtectionSpace alloc] initWithProxyHost:@"h" port:8 type:NSURLProtectionSpaceHTTPProxy realm:nil authenticationMethod:NSURLAuthenticationMethodHTTPDigest] autorelease];
    say(@"%d %@ %d %d", [t isProxy], [t proxyType], [t receivesCredentialSecurely], [s isEqual:t]);
    NSURLCredentialStorage *store = [[NSURLSessionConfiguration ephemeralSessionConfiguration] URLCredentialStorage];
    say(@"%@", [store defaultCredentialForProtectionSpace:s]);
    [store setDefaultCredential:c forProtectionSpace:s];
    say(@"%@ %@", [[store defaultCredentialForProtectionSpace:s] user], [[[store credentialsForProtectionSpace:s] allKeys] componentsJoinedByString:@","]);
    [store removeCredential:c forProtectionSpace:s];
    say(@"%@", [store defaultCredentialForProtectionSpace:s]);
    SAYS("u p 1 1\n1 0\nh 8 https r NSURLAuthenticationMethodDefault 1 0\n1 http 1 0\n(null)\nu u\n(null)", told());
}

static void cookies(NSString *line) {
    say(@"%@", line);
    for (NSHTTPCookie *c in [NSHTTPCookie cookiesWithResponseHeaderFields:@{@"Set-Cookie": line} forURL:url(@"http://www.h.com/d/e/f")])
        say(@"  %@=%@ %@ %@ %d %d %d %@", [c name], [c value], [c domain], [c path], [c isSecure], [c isHTTPOnly], [c isSessionOnly], [c expiresDate] ? [NSString stringWithFormat:@"%.0f days", [[c expiresDate] timeIntervalSinceNow] / 86400] : @"-");
}
TEST(cookies_read, "+[NSHTTPCookie cookiesWithResponseHeaderFields:forURL:]") {
    cookies(@"a=1");
    cookies(@"a=1; Path=/x; Domain=.h.com; HttpOnly; Expires=Wed, 09 Jun 2100 10:18:14 GMT");
    cookies(@"a=1, b=2; Path=/");
    cookies(@"a=");
    cookies(@"a=1; Domain=other.com");
    cookies(@"a=1; expires=Wed, 09 Jun 2100 10:18:14 GMT, b=2");
    cookies(@"a=b=c");
    cookies(@"a=1; Max-Age=864000");
    cookies(@"a=1; Max-Age=86400000");
    SAYS("a=1\n  a=1 www.h.com /d/e 0 0 1 -\na=1; Path=/x; Domain=.h.com; HttpOnly; Expires=Wed, 09 Jun 2100 10:18:14 GMT\n  a=1 .h.com /x 0 1 0 400 days\na=1, b=2; Path=/\n  a=1 www.h.com /d/e 0 0 1 -\n  b=2 www.h.com / 0 0 1 -\na=\n  a= www.h.com /d/e 0 0 1 -\na=1; Domain=other.com\n  a=1 .other.com /d/e 0 0 1 -\na=1; expires=Wed, 09 Jun 2100 10:18:14 GMT, b=2\n  a=1 www.h.com /d/e 0 0 0 400 days\n  b=2 www.h.com /d/e 0 0 1 -\na=b=c\n  a=b=c www.h.com /d/e 0 0 1 -\na=1; Max-Age=864000\n  a=1 www.h.com /d/e 0 0 0 10 days\na=1; Max-Age=86400000\n  a=1 www.h.com /d/e 0 0 0 400 days", told());
}
TEST(cookies_kept, "NSHTTPCookieStorage") {
    NSHTTPCookieStorage *store = [[NSURLSessionConfiguration ephemeralSessionConfiguration] HTTPCookieStorage];
    NSURL *place = url(@"http://www.h.com/d/e/f");
    [store setCookies:[NSHTTPCookie cookiesWithResponseHeaderFields:@{@"Set-Cookie": @"a=1; Path=/, b=2; Path=/d/e, c=3; Path=/z"} forURL:place] forURL:place mainDocumentURL:nil];
    say(@"%lu", (unsigned long)[[store cookies] count]);
    say(@"%@", [NSHTTPCookie requestHeaderFieldsWithCookies:[store cookiesForURL:place]]);
    say(@"%@", [NSHTTPCookie requestHeaderFieldsWithCookies:[store cookiesForURL:url(@"http://www.h.com/")]]);
    say(@"%lu", (unsigned long)[[store cookiesForURL:url(@"http://h.com/")] count]);
    [store setCookie:[NSHTTPCookie cookieWithProperties:@{NSHTTPCookieName: @"a", NSHTTPCookieValue: @"9", NSHTTPCookieDomain: @"www.h.com", NSHTTPCookiePath: @"/"}]];
    say(@"%@", [NSHTTPCookie requestHeaderFieldsWithCookies:[store cookiesForURL:url(@"http://www.h.com/")]]);
    [store deleteCookie:[[store cookiesForURL:url(@"http://www.h.com/")] objectAtIndex:0]];
    say(@"%lu", (unsigned long)[[store cookies] count]);
    say(@"%@", [NSHTTPCookie cookieWithProperties:@{NSHTTPCookieName: @"n", NSHTTPCookieValue: @"v", NSHTTPCookieDomain: @"h"}]);
    SAYS("3\n{ Cookie = \"b=2; a=1\"; }\n{ Cookie = \"a=1\"; }\n0\n{ Cookie = \"a=9\"; }\n2\n(null)", told());
}
TEST(answers_kept, "NSURLCache") {
    NSURLCache *cache = [[[NSURLCache alloc] initWithMemoryCapacity:100000 diskCapacity:0 diskPath:nil] autorelease];
    NSURLRequest *r = [NSURLRequest requestWithURL:url(@"http://h/x")];
    NSHTTPURLResponse *head = [[[NSHTTPURLResponse alloc] initWithURL:[r URL] statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:@{@"Cache-Control": @"max-age=100"}] autorelease];
    say(@"%@", [cache cachedResponseForRequest:r]);
    NSCachedURLResponse *kept = [[[NSCachedURLResponse alloc] initWithResponse:head data:[@"abc" dataUsingEncoding:NSUTF8StringEncoding]] autorelease];
    say(@"%@ %lu", [kept userInfo], (unsigned long)[kept storagePolicy]);
    [cache storeCachedResponse:kept forRequest:r];
    say(@"%lu %lu", (unsigned long)[[[cache cachedResponseForRequest:r] data] length], (unsigned long)[cache memoryCapacity]);
    [cache removeAllCachedResponses];
    say(@"%@ %lu", [cache cachedResponseForRequest:r], (unsigned long)[cache currentMemoryUsage]);
    SAYS("(null)\n(null) 0\n3 100000\n(null) 0", told());
}
TEST(configurations, "NSURLSessionConfiguration") {
    NSURLSessionConfiguration *c = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    say(@"%g %g %d %d %lu %ld %x %x", [c timeoutIntervalForRequest], [c timeoutIntervalForResource], [c allowsCellularAccess], [c HTTPShouldSetCookies], (unsigned long)[c HTTPCookieAcceptPolicy],
        (long)[c HTTPMaximumConnectionsPerHost], [c TLSMinimumSupportedProtocolVersion], [c TLSMaximumSupportedProtocolVersion]);
    say(@"%d %d", [[NSURLSessionConfiguration defaultSessionConfiguration] HTTPCookieStorage] == [NSHTTPCookieStorage sharedHTTPCookieStorage], [c HTTPCookieStorage] == [NSHTTPCookieStorage sharedHTTPCookieStorage]);
    NSURLSession *s = [NSURLSession sessionWithConfiguration:c];
    [c setTimeoutIntervalForRequest:5];
    [[s configuration] setTimeoutIntervalForRequest:6];
    say(@"%g %ld %@", [[s configuration] timeoutIntervalForRequest], (long)[[s delegateQueue] maxConcurrentOperationCount], [s delegate]);
    NSURLSessionTask *t = [s dataTaskWithURL:url(@"http://h/x")];
    say(@"%ld %lu %g %@ %@", (long)[t state], (unsigned long)[t taskIdentifier], [t priority], [t taskDescription], [t response]);
    say(@"%lu", (unsigned long)[[s dataTaskWithURL:url(@"http://h/x")] taskIdentifier]);
    @try {
        [s webSocketTaskWithURL:url(@"ftp://h/x")];
    } @catch (NSException *raised) {
        say(@"%@", [raised name]);
    }
    [s invalidateAndCancel];
    SAYS("60 604800 1 1 2 6 303 304\n1 0\n60 1 (null)\n1 1 0.5 (null) (null)\n2\nNSGenericException", told());
}
