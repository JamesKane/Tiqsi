/* SPDX-License-Identifier: BSD-2-Clause */
/* The class that programs derive from, and the protocols that need no network (docs/lld/url-session.md §1). */
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include "TqRuntime.h"
#include "TqSession.h"

#define ABSTRACT() TqRaise(TqInvalidArgument, "*** %s of %s: a subclass of NSURLProtocol must do this", sel_getName(_cmd), class_getName([self class]))

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static NSMutableArray *registered; /* the last one first */

@implementation NSURLProtocol

+ (BOOL)registerClass:(Class)class {
    if (![class isSubclassOfClass:[NSURLProtocol class]])
        return NO;
    pthread_mutex_lock(&lock);
    if (!registered)
        registered = [[NSMutableArray alloc] init];
    [registered insertObject:class atIndex:0];
    pthread_mutex_unlock(&lock);
    return YES;
}
+ (void)unregisterClass:(Class)class {
    pthread_mutex_lock(&lock);
    NSUInteger at = registered ? [registered indexOfObjectIdenticalTo:class] : NSNotFound;
    if (at != NSNotFound)
        [registered removeObjectAtIndex:at];
    pthread_mutex_unlock(&lock);
}
+ (NSArray *)tq_registered {
    pthread_mutex_lock(&lock);
    NSArray *classes = registered ? [registered copy] : [[NSArray alloc] init];
    pthread_mutex_unlock(&lock);
    return [classes autorelease];
}

- (instancetype)initWithRequest:(NSURLRequest *)request cachedResponse:(NSCachedURLResponse *)cached client:(id<NSURLProtocolClient>)client {
    if ((self = [super init])) {
        _tq_request = [request copy];
        _tq_cached = [cached retain];
        _tq_client = [client retain];
    }
    return self;
}
- (void)dealloc {
    [_tq_request release];
    [_tq_cached release];
    [_tq_client release];
    [_tq_task release];
    [super dealloc];
}
- (id<NSURLProtocolClient>)client { return _tq_client; }
- (NSURLRequest *)request { return _tq_request; }
- (NSCachedURLResponse *)cachedResponse { return _tq_cached; }

+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    ABSTRACT();
}
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { ABSTRACT(); }
+ (BOOL)requestIsCacheEquivalent:(NSURLRequest *)a toRequest:(NSURLRequest *)b {
    a = [self canonicalRequestForRequest:a];
    b = [self canonicalRequestForRequest:b];
    return [[a URL] isEqual:[b URL]];
}
- (void)startLoading { ABSTRACT(); }
- (void)stopLoading { ABSTRACT(); }

+ (id)propertyForKey:(NSString *)key inRequest:(NSURLRequest *)request { return [request tq_propertyForKey:key]; }
+ (void)setProperty:(id)value forKey:(NSString *)key inRequest:(NSMutableURLRequest *)request { [request tq_setProperty:value forKey:key]; }
+ (void)removePropertyForKey:(NSString *)key inRequest:(NSMutableURLRequest *)request { [request tq_setProperty:nil forKey:key]; }

- (void)tq_proceed {}
- (void)tq_pause:(bool)paused { (void)paused; }

@end

@implementation NSURLProtocol (NSURLSessionTaskAdditions)
+ (BOOL)canInitWithTask:(NSURLSessionTask *)task {
    NSURLRequest *request = [task currentRequest];
    return request && [self canInitWithRequest:request];
}
- (instancetype)initWithTask:(NSURLSessionTask *)task cachedResponse:(NSCachedURLResponse *)cached client:(id<NSURLProtocolClient>)client {
    if ((self = [self initWithRequest:[task currentRequest] cachedResponse:cached client:client]))
        _tq_task = [task retain];
    return self;
}
- (NSURLSessionTask *)task { return _tq_task; }
@end

NSArray *TqBuiltInProtocols(void) {
    static NSArray *classes;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ classes = [[NSArray alloc] initWithObjects:[TqHTTPProtocol class], [TqDataProtocol class], [TqFileProtocol class], nil]; });
    return classes;
}

static BOOL has_scheme(NSURLRequest *request, NSString *scheme) {
    NSString *own = [[request URL] scheme];
    return own && ![own caseInsensitiveCompare:scheme];
}

/* ---- data: (RFC 2397), and about:, which is an empty page */

static int digit(char c) { return c >= '0' && c <= '9' ? c - '0' : (c | 32) >= 'a' && (c | 32) <= 'f' ? (c | 32) - 'a' + 10 : -1; }

@implementation TqDataProtocol {
    NSData *_data;
}
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return has_scheme(request, @"data") || has_scheme(request, @"about"); }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)dealloc {
    [_data release];
    [super dealloc];
}
/* As on a Mac, which gives no error of NSURLErrorDomain here. */
- (void)tq_failMalformed { [[self client] URLProtocol:self didFailWithError:[NSError errorWithDomain:@"kCFErrorDomainCFNetwork" code:-10 userInfo:nil]]; }
- (void)startLoading {
    NSURL *url = [[self request] URL];
    NSString *text = [url absoluteString], *type = @"text/html", *charset = nil;
    _data = [[NSData alloc] init];
    if (!has_scheme([self request], @"about")) {
        NSUInteger comma = [text rangeOfString:@","].location;
        if (comma == NSNotFound || comma < 5) {
            [self tq_failMalformed];
            return;
        }
        NSString *head = [text substringWithRange:NSMakeRange(5, comma - 5)];
        const char *from = [[text substringFromIndex:comma + 1] UTF8String];
        NSMutableData *bytes = [NSMutableData data];
        for (; *from; from++) {
            char c = *from;
            if (c == '%' && digit(from[1]) >= 0 && digit(from[2]) >= 0) {
                c = (char)(digit(from[1]) << 4 | digit(from[2]));
                from += 2;
            }
            [bytes appendBytes:&c length:1];
        }
        NSData *found = bytes;
        if ([[head lowercaseString] hasSuffix:@";base64"]) {
            head = [head substringToIndex:[head length] - 7];
            found = [[[NSData alloc] initWithBase64EncodedData:bytes options:0] autorelease];
            if (!found) {
                [self tq_failMalformed];
                return;
            }
        }
        [_data release];
        _data = [found copy];
        type = [[[head componentsSeparatedByString:@";"] objectAtIndex:0] lowercaseString];
        charset = TqParameter(head, @"charset");
        if (![type length]) {
            type = @"text/plain";
            charset = charset ? charset : @"US-ASCII";
        }
    }
    NSURLResponse *response = [[[NSURLResponse alloc] initWithURL:url MIMEType:type expectedContentLength:(NSInteger)[_data length] textEncodingName:charset] autorelease];
    [[self client] URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
}
- (void)tq_proceed {
    [[self client] URLProtocol:self didLoadData:_data];
    [[self client] URLProtocolDidFinishLoading:self];
}
- (void)stopLoading {}
@end

/* ---- file: */

/* For a name that says nothing: text, if its start has no byte that text has not. */
static NSString *type_of_start(int file) {
    unsigned char start[512];
    ssize_t count = pread(file, start, sizeof start, 0);
    for (ssize_t i = 0; i < count; i++)
        if (start[i] < 32 && !strchr("\t\n\f\r\033", start[i]))
            return @"application/octet-stream";
    return count < 0 ? @"application/octet-stream" : @"text/plain";
}

@implementation TqFileProtocol {
    int _file;
    bool _paused, _reading;
    dispatch_queue_t _work;
}
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return has_scheme(request, @"file"); }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    NSURL *url = [[self request] URL];
    struct stat about;
    NSString *path = [url path];
    _work = [[self task] tq_task]->session->_tq_session->work;
    _file = -1;
    NSInteger code = 0;
    if (![path length] || stat([path fileSystemRepresentation], &about))
        code = NSURLErrorFileDoesNotExist;
    else if (S_ISDIR(about.st_mode))
        code = NSURLErrorFileIsDirectory;
    else if ((_file = open([path fileSystemRepresentation], O_RDONLY | O_CLOEXEC | O_NONBLOCK)) < 0)
        code = errno == EACCES ? NSURLErrorNoPermissionsToReadFile : NSURLErrorCannotOpenFile;
    if (code) {
        [[self client] URLProtocol:self didFailWithError:TqLoadError(code, url, nil)];
        return;
    }
    NSString *type = TqTypeOfExtension([path pathExtension]);
    NSURLResponse *response = [[[NSURLResponse alloc] initWithURL:url MIMEType:type ? type : type_of_start(_file) expectedContentLength:S_ISREG(about.st_mode) ? (NSInteger)about.st_size : -1
                                                 textEncodingName:nil] autorelease];
    [[self client] URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
}
- (void)tq_read {
    enum { Piece = 65536 };
    if (_paused || _file < 0)
        return;
    NSMutableData *data = [NSMutableData dataWithLength:Piece];
    ssize_t count = read(_file, [data mutableBytes], Piece);
    if (count > 0) {
        [data setLength:(NSUInteger)count];
        [[self client] URLProtocol:self didLoadData:data];
        dispatch_async(_work, ^{ [self tq_read]; });
        return;
    }
    if (count < 0)
        [[self client] URLProtocol:self didFailWithError:TqLoadError(NSURLErrorCannotOpenFile, [[self request] URL], nil)];
    else
        [[self client] URLProtocolDidFinishLoading:self];
    [self stopLoading];
}
- (void)tq_proceed {
    _reading = true;
    [self tq_read];
}
- (void)tq_pause:(bool)paused {
    bool before = _paused;
    _paused = paused;
    if (before && !paused && _reading)
        [self tq_read];
}
- (void)stopLoading {
    if (_file >= 0)
        close(_file);
    _file = -1;
}
@end
