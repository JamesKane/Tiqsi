/* SPDX-License-Identifier: BSD-2-Clause */
/* HTTP as a protocol like a program's own: what goes out, and what the head of an answer means (docs/lld/url-session.md §4 to §6). */
#include <stdio.h>
#include <fcntl.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

#include "TqDigest.h"
#include "TqRuntime.h"
#include "TqSession.h"

enum { Piece = 65536 };

/* ---- Heads */

NSDictionary *TqFieldsOfHead(const char *lines, size_t length) {
    NSMutableDictionary *fields = [NSMutableDictionary dictionary];
    for (const char *end = lines + length; lines < end;) {
        const char *next = memchr(lines, '\n', (size_t)(end - lines));
        const char *stop = next ? next : end;
        const char *colon = memchr(lines, ':', (size_t)(stop - lines));
        if (stop > lines && stop[-1] == '\r')
            stop--;
        if (colon && colon < stop) {
            const char *value = colon + 1;
            while (value < stop && (*value == ' ' || *value == '\t'))
                value++;
            while (stop > value && (stop[-1] == ' ' || stop[-1] == '\t'))
                stop--;
            NSString *name = [[[NSString alloc] initWithBytes:lines length:(NSUInteger)(colon - lines) encoding:NSISOLatin1StringEncoding] autorelease];
            NSString *text = [[[NSString alloc] initWithBytes:value length:(NSUInteger)(stop - value) encoding:NSUTF8StringEncoding] autorelease];
            if (!text)
                text = [[[NSString alloc] initWithBytes:value length:(NSUInteger)(stop - value) encoding:NSISOLatin1StringEncoding] autorelease];
            NSString *key = TqFieldKey(fields, name);
            if (key)
                [fields setObject:[NSString stringWithFormat:@"%@, %@", [fields objectForKey:key], text] forKey:key];
            else
                [fields setObject:text forKey:TqFieldName(name)];
        }
        lines = next ? next + 1 : end;
    }
    return fields;
}

static NSString *languages(void) {
    NSMutableArray *names = [NSMutableArray array], *pieces = [NSMutableArray array];
    for (NSString *name in [NSLocale preferredLanguages]) {
        if (![names containsObject:name])
            [names addObject:name];
        NSString *plain = [[name componentsSeparatedByString:@"-"] objectAtIndex:0];
        if (![names containsObject:plain])
            [names addObject:plain];
    }
    for (NSUInteger i = 0; i < [names count] && i < 6; i++)
        [pieces addObject:i ? [NSString stringWithFormat:@"%@;q=0.%d", [names objectAtIndex:i], 10 - (int)i] : [names objectAtIndex:i]];
    return [pieces count] ? [pieces componentsJoinedByString:@","] : nil;
}

NSMutableDictionary *TqFieldsOf(NSURLRequest *request, NSURLSession *session) {
    const TqConfiguration *values = [session->_tq_session->configuration tq_values];
    NSMutableURLRequest *all = [[[NSMutableURLRequest alloc] initWithURL:nil] autorelease];
    [all setValue:@"*/*" forHTTPHeaderField:@"Accept"];
    [all setValue:@"gzip, deflate" forHTTPHeaderField:@"Accept-Encoding"];
    [all setValue:languages() forHTTPHeaderField:@"Accept-Language"];
    for (NSString *name in values->fields)
        [all setValue:[[values->fields objectForKey:name] description] forHTTPHeaderField:[name description]];
    [all setAllHTTPHeaderFields:[request allHTTPHeaderFields]];
    return [[[all allHTTPHeaderFields] mutableCopy] autorelease];
}

static const char *proxy_from(NSDictionary *proxies, NSString *kind, const char *scheme, const char **user) {
    if (![[proxies objectForKey:[kind stringByAppendingString:@"Enable"]] boolValue] || ![proxies objectForKey:[kind stringByAppendingString:@"Proxy"]])
        return NULL;
    NSString *name = [proxies objectForKey:@"kCFProxyUsernameKey"], *password = [proxies objectForKey:@"kCFProxyPasswordKey"];
    if (name)
        *user = [[NSString stringWithFormat:@"%@:%@", name, password ? password : @""] UTF8String];
    id port = [proxies objectForKey:[kind stringByAppendingString:@"Port"]];
    return [[NSString stringWithFormat:@"%s://%@%@", scheme, [proxies objectForKey:[kind stringByAppendingString:@"Proxy"]], port ? [NSString stringWithFormat:@":%@", port] : @""] UTF8String];
}

void TqFillTransfer(TqTransferRequest *transfer, NSURLRequest *request, NSDictionary *fields, NSURLSession *session, const char ***lines) {
    const TqConfiguration *values = [session->_tq_session->configuration tq_values];
    NSString *scheme = [[[request URL] scheme] lowercaseString];
    BOOL secure = [scheme isEqual:@"https"] || [scheme isEqual:@"wss"];
    *lines = calloc([fields count] + 1, sizeof **lines);
    for (NSString *name in fields) {
        NSString *value = [fields objectForKey:name];
        (*lines)[transfer->field_count++] = [[value length] ? [NSString stringWithFormat:@"%@: %@", name, value] : [name stringByAppendingString:@";"] UTF8String];
    }
    transfer->fields = *lines;
    transfer->timeout = [request timeoutInterval] != 60 ? [request timeoutInterval] : values->request_timeout;
    transfer->least_tls = values->least_tls;
    transfer->most_tls = values->most_tls;
    transfer->session = session->_tq_session->number;
    transfer->limit = (int)values->connections;
    if (values->proxies) {
        transfer->proxy = proxy_from(values->proxies, secure ? @"HTTPS" : @"HTTP", "http", &transfer->proxy_user);
        if (!transfer->proxy)
            transfer->proxy = proxy_from(values->proxies, @"SOCKS", "socks5h", &transfer->proxy_user);
        if (!transfer->proxy)
            transfer->proxy = "";
    }
}

/* ---- Digests of names and passwords (RFC 7616) */

static NSString *hex(const uint8_t *bytes, int count) {
    char text[65];
    for (int i = 0; i < count; i++)
        snprintf(text + 2 * i, 3, "%02x", bytes[i]);
    return [NSString stringWithUTF8String:text];
}
static NSString *hashed(BOOL sha, NSString *text) {
    uint8_t digest[32];
    const char *bytes = [text UTF8String];
    if (sha)
        TqSHA256(bytes, strlen(bytes), digest);
    else
        TqMD5(bytes, strlen(bytes), digest);
    return hex(digest, sha ? 32 : 16);
}
/* The parameters of one challenge, with their names in small letters. */
static NSDictionary *parameters(NSString *text) {
    NSMutableDictionary *found = [NSMutableDictionary dictionary];
    NSUInteger length = [text length], at = 0;
    while (at < length) {
        NSUInteger start = at;
        while (at < length && [text characterAtIndex:at] != '=')
            at++;
        if (at >= length)
            break;
        NSString *name = [[text substringWithRange:NSMakeRange(start, at - start)] stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@" ,\t"]];
        NSMutableString *value = [NSMutableString string];
        bool quoted = ++at < length && [text characterAtIndex:at] == '"';
        for (at += quoted; at < length; at++) {
            unichar c = [text characterAtIndex:at];
            if (quoted ? c == '"' : c == ',')
                break;
            if (quoted && c == '\\' && at + 1 < length)
                c = [text characterAtIndex:++at];
            [value appendFormat:@"%C", c];
        }
        at++;
        [found setObject:quoted ? value : [value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] forKey:[name lowercaseString]];
    }
    return found;
}
/* The challenges of a head by their schemes in small letters: a comma ends one if a word and a space follow it. */
static NSDictionary *challenges_in(NSString *line) {
    NSMutableDictionary *found = [NSMutableDictionary dictionary];
    NSRegularExpression *starts = [NSRegularExpression regularExpressionWithPattern:@"(?:^|,)\\s*([A-Za-z][A-Za-z0-9-]*)(?=\\s+[^\\s=]|\\s*$|\\s*,)" options:0 error:NULL];
    NSArray *matches = [starts matchesInString:line options:0 range:NSMakeRange(0, [line length])];
    for (NSUInteger i = 0; i < [matches count]; i++) {
        NSRange name = [[matches objectAtIndex:i] rangeAtIndex:1];
        NSUInteger end = i + 1 < [matches count] ? [[matches objectAtIndex:i + 1] range].location : [line length];
        [found setObject:parameters([line substringWithRange:NSMakeRange(NSMaxRange(name), end - NSMaxRange(name))]) forKey:[[line substringWithRange:name] lowercaseString]];
    }
    return found;
}
static NSString *quoted(NSString *text) {
    return [NSString stringWithFormat:@"\"%@\"", [[text stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"] stringByReplacingOccurrencesOfString:@"\"" withString:@"\\\""]];
}
static NSString *digest_answer(NSDictionary *asked, NSURLCredential *credential, NSString *method, NSString *place) {
    NSString *algorithm = [asked objectForKey:@"algorithm"], *realm = [asked objectForKey:@"realm"], *nonce = [asked objectForKey:@"nonce"];
    NSString *upper = [algorithm uppercaseString];
    BOOL sha = [upper hasPrefix:@"SHA-256"], session = [upper hasSuffix:@"-SESS"];
    BOOL qop = false;
    for (NSString *one in [[asked objectForKey:@"qop"] componentsSeparatedByString:@","])
        qop |= [[one stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] isEqual:@"auth"];
    NSString *mine = [[[NSUUID UUID] UUIDString] stringByReplacingOccurrencesOfString:@"-" withString:@""], *password = [credential password];
    NSString *who = hashed(sha, [NSString stringWithFormat:@"%@:%@:%@", [credential user], realm ? realm : @"", password ? password : @""]);
    if (session)
        who = hashed(sha, [NSString stringWithFormat:@"%@:%@:%@", who, nonce, mine]);
    NSString *what = hashed(sha, [NSString stringWithFormat:@"%@:%@", method, place]);
    NSString *response = hashed(sha, qop ? [NSString stringWithFormat:@"%@:%@:00000001:%@:auth:%@", who, nonce, mine, what] : [NSString stringWithFormat:@"%@:%@:%@", who, nonce, what]);
    NSMutableString *line = [NSMutableString stringWithFormat:@"Digest username=%@, realm=%@, nonce=%@, uri=%@, response=\"%@\"", quoted([credential user]),
                                                              quoted(realm ? realm : @""), quoted(nonce ? nonce : @""), quoted(place), response];
    if (algorithm)
        [line appendFormat:@", algorithm=%@", algorithm];
    if ([asked objectForKey:@"opaque"])
        [line appendFormat:@", opaque=%@", quoted([asked objectForKey:@"opaque"])];
    if (qop || session)
        [line appendFormat:@", cnonce=\"%@\"", mine];
    if (qop)
        [line appendString:@", qop=auth, nc=00000001"];
    return line;
}

/* ---- One transfer. It is the transport's owner, so that a protocol may start another while the last one winds up. */

@interface TqExchange : NSObject {
@package
    TqHTTPProtocol *_protocol; /* W */
    dispatch_queue_t _work;
    TqTransfer *_transfer;
}
@end

@interface TqHTTPProtocol (Exchange) <NSURLAuthenticationChallengeSender>
- (void)tq_send;
- (void)tq_head:(int)status fields:(NSDictionary *)fields;
- (void)tq_ended:(int)code;
@end

@implementation TqHTTPProtocol {
@package
    TqLoad *_load; /* the client, which holds this object: not retained */
    TqExchange *_exchange;
    NSMutableDictionary *_fields; /* as sent, without cookies and names */
    NSString *_authorization;
    TqTrustRule _rule;
    NSData *_key;
    /* The body: data, or a stream that a queue of its own reads. */
    NSData *_data;
    NSUInteger _at;
    NSInputStream *_stream;
    dispatch_queue_t _reader;
    int64_t _length;
    bool _used; /* the stream has been read from */
    /* The answer. */
    NSHTTPURLResponse *_answer;
    bool _waits, _paused;
    /* The question for a name. */
    NSDictionary *_asked;
    NSString *_scheme;
    NSURLCredential *_tried;
    NSURLProtectionSpace *_space;
    NSInteger _failures;
    bool _over;
}

+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    NSString *scheme = [[request URL] scheme];
    return scheme && (![scheme caseInsensitiveCompare:@"http"] || ![scheme caseInsensitiveCompare:@"https"]);
}
/* "http:///x" is this computer's, as on a Mac. */
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request {
    if ([[[request URL] host] length])
        return request;
    NSURLComponents *parts = [NSURLComponents componentsWithURL:[request URL] resolvingAgainstBaseURL:YES];
    [parts setHost:@"localhost"];
    NSMutableURLRequest *made = [[request mutableCopy] autorelease];
    if ([parts URL])
        [made setURL:[parts URL]];
    return made;
}

- (void)dealloc {
    [_exchange release];
    [_fields release];
    [_authorization release];
    [_key release];
    [_data release];
    [_stream release];
    if (_reader)
        dispatch_release(_reader);
    [_answer release];
    [_asked release];
    [_scheme release];
    [_tried release];
    [_space release];
    [super dealloc];
}

- (NSURLSession *)tq_session { return [[self task] tq_task]->session; }
- (void)tq_fail:(NSInteger)code { [_load URLProtocol:self didFailWithError:TqLoadError(code, [[self request] URL], nil)]; }

- (void)startLoading {
    _load = (TqLoad *)[self client];
    TqTask *own = [[self task] tq_task];
    NSURLRequest *request = [self request];
    _fields = [TqFieldsOf(request, own->session) retain];
    if (_length = TqNoBody, own->kind == TqUploadTask && !own->redirects) {
        if (own->file) {
            struct stat about;
            if (stat([[own->file path] fileSystemRepresentation], &about) || !S_ISREG(about.st_mode)) {
                [self tq_fail:NSURLErrorFileDoesNotExist];
                return;
            }
            _length = about.st_size;
        } else if (own->body) {
            _data = [own->body retain];
            _length = (int64_t)[_data length];
        } else if (own->streams || [request HTTPBodyStream])
            _length = TqLengthUnknown;
        else if ([request HTTPBody])
            _data = [[request HTTPBody] retain], _length = (int64_t)[_data length];
    } else if ([request tq_body])
        _data = [[request tq_body] retain], _length = (int64_t)[_data length];
    else if ([request HTTPBodyStream])
        _length = TqLengthUnknown;
    NSString *said = TqField(_fields, @"Content-Length");
    if (_length == TqLengthUnknown && said)
        _length = [said longLongValue];
    if (said)
        [_fields removeObjectForKey:TqFieldKey(_fields, @"Content-Length")];
    NSString *method = [request HTTPMethod];
    if (_length != TqNoBody && (!method || [method isEqual:@"GET"])) {
        [self tq_fail:NSURLErrorDataLengthExceedsMaximum];
        return;
    }
    if (_length != TqNoBody && !TqField(_fields, @"Content-Type")) {
        if ([method isEqual:@"POST"])
            [_fields setObject:@"application/x-www-form-urlencoded" forKey:@"Content-Type"];
        else if (own->file)
            [_fields setObject:@"application/octet-stream" forKey:@"Content-Type"];
    }
    if (_length == TqNoBody && ([method isEqual:@"POST"] || [method isEqual:@"PUT"]))
        [_fields setObject:@"0" forKey:@"Content-Length"];
    pthread_mutex_lock(&own->lock);
    if (_length != TqNoBody || !own->redirects) /* after a redirect it says what went before */
        own->to_send = _length == TqNoBody ? 0 : _length;
    pthread_mutex_unlock(&own->lock);

    if ([[[request URL] scheme] caseInsensitiveCompare:@"https"]) {
        [self tq_send];
        return;
    }
    [self retain];
    TqDecideTrust([self task], [request URL], ^(int code, TqTrustRule rule, NSData *key) {
        if (!_over) {
            _rule = rule;
            _key = [key retain];
            if (code)
                [self tq_fail:code];
            else
                [self tq_send];
        }
        [self release];
    });
}

/* ---- The body */

static void close_stream(NSInputStream *stream, dispatch_queue_t queue) {
    if (stream)
        dispatch_async(queue, ^{ [stream close]; });
}
/* A stream that has not been read from, if one is needed, and then the block. */
- (void)tq_withBody:(dispatch_block_t)then {
    TqTask *own = [[self task] tq_task];
    if (_length == TqNoBody || _data) {
        _at = 0;
        then();
        return;
    }
    if (!_reader)
        _reader = dispatch_queue_create("tiqsi.body", NULL);
    void (^take)(NSInputStream *) = ^(NSInputStream *stream) {
        if (!stream) {
            [self tq_fail:NSURLErrorRequestBodyStreamExhausted];
            return;
        }
        close_stream(_stream, _reader);
        [_stream release];
        _stream = [stream retain];
        dispatch_async(_reader, ^{
            if ([stream streamStatus] == NSStreamStatusNotOpen)
                [stream open];
        });
        _used = true;
        then();
    };
    if (own->kind == TqUploadTask && own->file && !own->redirects)
        take([NSInputStream inputStreamWithURL:own->file]);
    else if (!_used && !own->streams && [[self request] HTTPBodyStream])
        take([[self request] HTTPBodyStream]);
    else
        [_load needStream:take];
}
- (void)tq_give {
    TqTransfer *transfer = _exchange ? _exchange->_transfer : NULL;
    if (!transfer)
        return;
    if (_data) {
        NSUInteger left = [_data length] - _at, part = left < Piece ? left : Piece;
        TqTransferGive(transfer, (const char *)[_data bytes] + _at, part, part == left);
        _at += part;
        return;
    }
    TqExchange *exchange = _exchange;
    NSInputStream *stream = _stream;
    dispatch_async(_reader, ^{
        uint8_t *bytes = malloc(Piece);
        NSInteger count = [stream read:bytes maxLength:Piece];
        NSData *piece = [NSData dataWithBytesNoCopy:bytes length:count > 0 ? (NSUInteger)count : 0 freeWhenDone:YES];
        dispatch_async(exchange->_work, ^{
            if (!exchange->_protocol)
                return;
            if (count < 0)
                [exchange->_protocol tq_fail:NSURLErrorRequestBodyStreamExhausted];
            else
                TqTransferGive(exchange->_transfer, [piece bytes], [piece length], count == 0);
        });
    });
}

/* ---- What the transport tells, each on W */

@end

@implementation TqExchange
- (void)dealloc {
    dispatch_release(_work);
    [super dealloc];
}
#define ON_WORK(...)                                                                                             \
    TqExchange *self = owner;                                                                                    \
    dispatch_async(self->_work, ^{                                                                               \
        TqHTTPProtocol *protocol = [self->_protocol retain];                                                     \
        if (protocol) {                                                                                          \
            __VA_ARGS__;                                                                                         \
        }                                                                                                        \
        [protocol release];                                                                                      \
    })
static void on_head(void *owner, int status, const char *version, const char *lines, size_t length) {
    @autoreleasepool {
        NSDictionary *fields = TqFieldsOfHead(lines, length);
        (void)version;
        ON_WORK([protocol tq_head:status fields:fields]);
    }
}
static void on_body(void *owner, const void *bytes, size_t length) {
    @autoreleasepool {
        NSData *data = [NSData dataWithBytes:bytes length:length];
        ON_WORK([protocol->_load tq_event:^{ [protocol->_load tq_gotData:data]; }]);
    }
}
static void on_sent(void *owner, int64_t total) { ON_WORK([protocol->_load sent:total]); }
static void on_wants(void *owner) { ON_WORK([protocol tq_give]); }
static void on_ended(void *owner, int code, const TqCertificate *certificates, int count) {
    (void)certificates, (void)count;
    ON_WORK([protocol tq_ended:code]);
}
static void on_gone(void *owner) { [(id)owner release]; }
@end

@implementation TqHTTPProtocol (Exchange)

- (void)tq_leaveExchange {
    if (!_exchange)
        return;
    _exchange->_protocol = nil;
    TqTransferAbandon(_exchange->_transfer);
    [_exchange release];
    _exchange = nil;
}

- (void)tq_send {
    [self tq_withBody:^{ [self tq_sendNow]; }];
}
- (void)tq_sendNow {
    if (_over)
        return;
    NSURLSession *session = [self tq_session];
    const TqConfiguration *values = [session->_tq_session->configuration tq_values];
    NSURLRequest *request = [self request];
    NSURL *url = [request URL];
    NSMutableDictionary *fields = [[_fields mutableCopy] autorelease];
    if ([request HTTPShouldHandleCookies] && values->cookies && !TqField(fields, @"Cookie"))
        [fields addEntriesFromDictionary:[NSHTTPCookie requestHeaderFieldsWithCookies:[values->cookie_storage cookiesForURL:url]]];
    if (_authorization)
        [fields setObject:_authorization forKey:@"Authorization"];
    if ([self cachedResponse] && !TqField(fields, @"If-None-Match") && !TqField(fields, @"If-Modified-Since")) {
        NSHTTPURLResponse *kept = (NSHTTPURLResponse *)[[self cachedResponse] response];
        NSString *tag = [kept valueForHTTPHeaderField:@"ETag"], *date = [kept valueForHTTPHeaderField:@"Last-Modified"];
        if (tag)
            [fields setObject:tag forKey:@"If-None-Match"];
        if (date)
            [fields setObject:date forKey:@"If-Modified-Since"];
    }
    TqTransferRequest transfer = {.length = _length, .trust = _rule};
    const char **lines;
    if (_key)
        memcpy(transfer.key, [_key bytes], 32);
    TqFillTransfer(&transfer, request, fields, session, &lines);
    /* A name and password in the URL are for a challenge, and are not sent before one. */
    NSString *text = [url absoluteString];
    if ([url user] || [url password]) {
        NSURLComponents *parts = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:YES];
        [parts setUser:nil];
        [parts setPassword:nil];
        text = [parts string] ? [parts string] : text;
    }
    transfer.url = [text UTF8String];
    transfer.method = [[request HTTPMethod] length] ? [[request HTTPMethod] UTF8String] : "GET";
    static const TqTransferEvents events = {on_head, on_body, on_sent, on_wants, NULL, on_ended, on_gone};
    [self tq_leaveExchange];
    [[self task] tq_task]->sent_told = 0;
    _exchange = [[TqExchange alloc] init];
    _exchange->_protocol = self;
    _exchange->_work = session->_tq_session->work;
    dispatch_retain(_exchange->_work);
    _exchange->_transfer = TqTransferStart(&transfer, &events, [_exchange retain]);
    if (_paused)
        TqTransferPause(_exchange->_transfer, true);
    free(lines);
}
- (void)stopLoading {
    _over = true;
    [self tq_leaveExchange];
    if (_reader)
        close_stream(_stream, _reader);
}
- (void)tq_pause:(bool)paused {
    _paused = paused;
    if (_exchange)
        TqTransferPause(_exchange->_transfer, paused);
}
- (void)tq_proceed {
    if (_waits && _exchange)
        TqTransferProceed(_exchange->_transfer);
    _waits = false;
}
- (void)tq_ended:(int)code {
    if (_over)
        return;
    if (code)
        [self tq_fail:code];
    else
        [_load URLProtocolDidFinishLoading:self];
}

/* ---- The head of the answer. The transfer stands still until tq_proceed. */

- (NSURLRequest *)tq_requestAfter:(NSHTTPURLResponse *)response {
    NSInteger status = [response statusCode];
    NSString *place = [response valueForHTTPHeaderField:@"Location"];
    if (!place || (status != 301 && status != 302 && status != 303 && status != 307 && status != 308))
        return nil;
    NSURL *url = [[NSURL URLWithString:place relativeToURL:[[self request] URL]] absoluteURL];
    if (!url)
        return nil;
    NSMutableURLRequest *made = [[[self request] mutableCopy] autorelease];
    NSString *method = [made HTTPMethod];
    [made setURL:url];
    [made setAllHTTPHeaderFields:_fields];
    [made tq_removeField:@"Authorization"];
    [made tq_removeField:@"Cookie"];
    [made tq_removeField:@"Host"];
    if ((status == 303 && ![method isEqual:@"HEAD"]) || (status <= 302 && [method isEqual:@"POST"])) {
        [made setHTTPMethod:@"GET"];
        [made setHTTPBody:nil];
        for (NSString *name in @[@"Content-Type", @"Content-Length", @"Content-Encoding", @"Transfer-Encoding"])
            [made tq_removeField:name];
        return made;
    }
    if (_data) {
        [made tq_setStreamOfBody:_data];
        [made setValue:[NSString stringWithFormat:@"%lu", (unsigned long)[_data length]] forHTTPHeaderField:@"Content-Length"];
    } else if (_length != TqNoBody) {
        NSURL *file = [[self task] tq_task]->file;
        if (_length >= 0)
            [made setValue:[NSString stringWithFormat:@"%lld", (long long)_length] forHTTPHeaderField:@"Content-Length"];
        if (file)
            [made setHTTPBodyStream:[NSInputStream inputStreamWithURL:file]];
    }
    return made;
}

- (void)tq_head:(int)status fields:(NSDictionary *)fields {
    if (_over)
        return;
    NSURLSession *session = [self tq_session];
    const TqConfiguration *values = [session->_tq_session->configuration tq_values];
    NSURL *url = [[self request] URL];
    NSHTTPURLResponse *response = [[[NSHTTPURLResponse alloc] initWithURL:url statusCode:status HTTPVersion:@"HTTP/1.1" headerFields:fields] autorelease];
    NSString *coding = [response valueForHTTPHeaderField:@"Content-Encoding"];
    if (coding && [coding caseInsensitiveCompare:@"identity"])
        response->_tq_length = -1; /* what is given is longer than what was sent */
    [_answer release];
    _answer = [response retain];
    _waits = true;
    if ([[self request] HTTPShouldHandleCookies] && values->cookies && values->accept != NSHTTPCookieAcceptPolicyNever && [response valueForHTTPHeaderField:@"Set-Cookie"])
        [values->cookie_storage setCookies:[NSHTTPCookie cookiesWithResponseHeaderFields:fields forURL:url] forURL:url mainDocumentURL:[[self request] mainDocumentURL]];

    if (status == 401 && [self tq_ask:response])
        return;
    if (_tried && status != 401 && [_tried persistence] != NSURLCredentialPersistenceNone)
        [values->credential_storage setDefaultCredential:_tried forProtectionSpace:_space];

    NSURLRequest *next = [self tq_requestAfter:response];
    if (next) {
        [_load URLProtocol:self wasRedirectedToRequest:next redirectResponse:response];
        return;
    }
    NSCachedURLResponse *kept = [self cachedResponse];
    if (status == 304 && kept) {
        /* The kept answer with the new head's fields, which say how long it is good for. */
        NSMutableDictionary *merged = [[[(NSHTTPURLResponse *)[kept response] allHeaderFields] mutableCopy] autorelease];
        for (NSString *name in fields)
            if ([name caseInsensitiveCompare:@"Content-Length"] && [name caseInsensitiveCompare:@"Content-Encoding"]) {
                NSString *old = TqFieldKey(merged, name);
                if (old)
                    [merged removeObjectForKey:old];
                [merged setObject:[fields objectForKey:name] forKey:name];
            }
        NSHTTPURLResponse *renewed = [[[NSHTTPURLResponse alloc] initWithURL:url statusCode:[(NSHTTPURLResponse *)[kept response] statusCode] HTTPVersion:@"HTTP/1.1"
                                                                headerFields:merged] autorelease];
        kept = [[[NSCachedURLResponse alloc] initWithResponse:renewed data:[kept data] userInfo:[kept userInfo] storagePolicy:[kept storagePolicy]] autorelease];
        [values->cache storeCachedResponse:kept forRequest:[self request]];
        [_load URLProtocol:self cachedResponseIsValid:kept];
        return;
    }
    [_load URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageAllowed];
}

/* ---- Names and passwords */

- (BOOL)tq_ask:(NSHTTPURLResponse *)response {
    NSDictionary *found = challenges_in([response valueForHTTPHeaderField:@"WWW-Authenticate"]);
    NSDictionary *digest = [found objectForKey:@"digest"];
    NSString *algorithm = [[digest objectForKey:@"algorithm"] uppercaseString], *qop = [digest objectForKey:@"qop"];
    if (algorithm && ![@[@"MD5", @"MD5-SESS", @"SHA-256", @"SHA-256-SESS"] containsObject:algorithm])
        digest = nil;
    if (qop && ![qop rangeOfString:@"auth\\s*(,|$)" options:NSRegularExpressionSearch].length)
        digest = nil;
    NSDictionary *asked = digest ? digest : [found objectForKey:@"basic"];
    if (!asked || TqField([[self request] allHTTPHeaderFields], @"Authorization"))
        return NO;
    [_asked release];
    [_scheme release];
    [_space release];
    _asked = [asked retain];
    _scheme = [digest ? NSURLAuthenticationMethodHTTPDigest : NSURLAuthenticationMethodHTTPBasic retain];
    NSURL *url = [[self request] URL];
    NSString *protocol = [[url scheme] lowercaseString];
    NSInteger port = [url port] ? [[url port] integerValue] : [protocol isEqual:@"https"] ? 443 : 80;
    _space = [[NSURLProtectionSpace alloc] initWithHost:[url host] port:port protocol:protocol realm:[asked objectForKey:@"realm"] authenticationMethod:_scheme];
    NSURLCredential *proposed = _tried;
    if (!proposed && [url user])
        proposed = [NSURLCredential credentialWithUser:[url user] password:[[url password] stringByRemovingPercentEncoding] persistence:NSURLCredentialPersistenceForSession];
    if (!proposed)
        proposed = [[[self tq_session]->_tq_session->configuration tq_values]->credential_storage defaultCredentialForProtectionSpace:_space];
    NSURLAuthenticationChallenge *challenge = [[[NSURLAuthenticationChallenge alloc] initWithProtectionSpace:_space proposedCredential:proposed previousFailureCount:_failures
                                                                                             failureResponse:response error:nil sender:self] autorelease];
    [_load URLProtocol:self didReceiveAuthenticationChallenge:challenge];
    return YES;
}
/* The answer comes on W. */
- (void)useCredential:(NSURLCredential *)credential forAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge {
    if (![credential user]) {
        [self continueWithoutCredentialForAuthenticationChallenge:challenge];
        return;
    }
    NSURL *url = [[self request] URL];
    [_authorization release];
    if ([_scheme isEqual:NSURLAuthenticationMethodHTTPDigest]) {
        NSURLComponents *parts = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:YES];
        NSString *path = [[parts percentEncodedPath] length] ? [parts percentEncodedPath] : @"/";
        if ([parts percentEncodedQuery])
            path = [NSString stringWithFormat:@"%@?%@", path, [parts percentEncodedQuery]];
        _authorization = [digest_answer(_asked, credential, [[self request] HTTPMethod], path) copy];
    } else {
        NSData *pair = [[NSString stringWithFormat:@"%@:%@", [credential user], [credential password] ? [credential password] : @""] dataUsingEncoding:NSUTF8StringEncoding];
        _authorization = [[@"Basic " stringByAppendingString:[pair base64EncodedStringWithOptions:0]] copy];
    }
    [credential retain];
    [_tried release];
    _tried = credential;
    _failures++;
    [self tq_leaveExchange]; /* what is left of the 401 is read away */
    [self tq_send];
}
- (void)continueWithoutCredentialForAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge {
    [_load URLProtocol:self didReceiveResponse:_answer cacheStoragePolicy:NSURLCacheStorageAllowed];
}
- (void)cancelAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge { [self tq_fail:NSURLErrorCancelled]; }

@end
