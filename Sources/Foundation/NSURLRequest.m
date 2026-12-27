/* SPDX-License-Identifier: BSD-2-Clause */
/* Requests, and the fields of heads that responses have too. */
#include <stdio.h>
#include <ctype.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <time.h>

#include "TqArchive.h"
#include "TqLoading.h"
#include "TqRuntime.h"

/* ---- Fields */

NSString *TqFieldName(NSString *name) {
    static NSString *const known[] = {
        @"Accept", @"Accept-Encoding", @"Accept-Language", @"Accept-Ranges", @"Age", @"Authorization", @"Cache-Control", @"Connection",
        @"Content-Disposition", @"Content-Encoding", @"Content-Language", @"Content-Length", @"Content-Location", @"Content-Type", @"Cookie",
        @"Date", @"Etag", @"Expect", @"Expires", @"Host", @"If-Modified-Since", @"If-None-Match", @"If-Range", @"Keep-Alive",
        @"Last-Modified", @"Link", @"Location", @"Origin", @"Pragma", @"Proxy-Authenticate", @"Proxy-Authorization", @"Proxy-Connection",
        @"Range", @"Referer", @"Sec-WebSocket-Accept", @"Server", @"Set-Cookie", @"Set-Cookie2", @"Status", @"Strict-Transport-Security",
        @"Transfer-Encoding", @"Upgrade", @"User-Agent", @"Vary", @"Via", @"Www-Authenticate", @"Access-Control-Allow-Origin"};
    for (size_t i = 0; i < sizeof known / sizeof *known; i++)
        if ([known[i] length] == [name length] && ![known[i] caseInsensitiveCompare:name])
            return known[i];
    return name;
}
NSString *TqFieldKey(NSDictionary *fields, NSString *name) {
    if (!name)
        return nil;
    if ([fields objectForKey:name])
        return name;
    for (NSString *key in fields)
        if ([key length] == [name length] && ![key caseInsensitiveCompare:name])
            return key;
    return nil;
}

static const char months[] = "JanFebMarAprMayJunJulAugSepOctNovDec";
static int month_of(const char *text) {
    for (int i = 0; i < 12; i++)
        if (!strncasecmp(months + 3 * i, text, 3))
            return i;
    return -1;
}
NSDate *TqDateOfHTTP(NSString *text) {
    /* The words and numbers in any order that they are written in: a date in a cookie is seldom quite right. */
    const char *at = [text UTF8String];
    struct tm time = {.tm_mday = 0, .tm_mon = -1, .tm_year = -1};
    bool clock = false;
    while (at && *at) {
        int a, b, c, used = 0;
        if (!clock && sscanf(at, "%2d:%2d:%2d%n", &a, &b, &c, &used) == 3 && used) {
            time.tm_hour = a, time.tm_min = b, time.tm_sec = c, clock = true;
            at += used;
        } else if (isdigit((unsigned char)*at)) {
            size_t digits = strspn(at, "0123456789");
            int number = digits < 6 ? atoi(at) : -1;
            if (!time.tm_mday && digits <= 2)
                time.tm_mday = number;
            else if (time.tm_year < 0)
                time.tm_year = digits <= 2 ? number + (number < 70 ? 100 : 0) : number - 1900;
            at += digits;
        } else if (isalpha((unsigned char)*at)) {
            size_t letters = 0;
            while (isalpha((unsigned char)at[letters]))
                letters++;
            if (letters >= 3 && time.tm_mon < 0)
                time.tm_mon = month_of(at);
            at += letters;
        } else
            at++;
    }
    if (!clock || time.tm_mday < 1 || time.tm_mday > 31 || time.tm_mon < 0 || time.tm_year < 0 || time.tm_hour > 23 || time.tm_min > 59 || time.tm_sec > 60)
        return nil;
    return [NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)timegm(&time)];
}

NSString *TqParameter(NSString *field, NSString *name) {
    NSUInteger length = [field length], at = 0;
    bool quoted = false;
    NSUInteger start = NSNotFound; /* of a parameter, after its semicolon */
    for (;; at++) {
        unichar c = at < length ? [field characterAtIndex:at] : ';';
        if (at < length && quoted) {
            if (c == '\\')
                at++;
            else if (c == '"')
                quoted = false;
            continue;
        }
        if (c == '"')
            quoted = true;
        if (c != ';')
            continue;
        if (start != NSNotFound && at <= length) {
            NSString *part = [field substringWithRange:NSMakeRange(start, at - start)];
            NSRange equals = [part rangeOfString:@"="];
            NSCharacterSet *spaces = [NSCharacterSet whitespaceCharacterSet];
            if (equals.length && ![[[part substringToIndex:equals.location] stringByTrimmingCharactersInSet:spaces] caseInsensitiveCompare:name])
                return [[part substringFromIndex:equals.location + 1] stringByTrimmingCharactersInSet:spaces];
        }
        start = at + 1;
        if (at >= length)
            return nil;
    }
}

/* ---- Requests */

typedef struct TqRequest {
    NSURL *url, *document;
    NSURLRequestCachePolicy policy;
    NSTimeInterval timeout;
    NSURLRequestNetworkServiceType service;
    NSURLRequestAttribution attribution;
    BOOL cellular, expensive, constrained, http3, dnssec, cookies, pipelining;
    NSString *method;
    NSMutableDictionary *fields, *properties; /* or nil */
    NSData *body, *streamed; /* the second is what the stream reads, if that is known */
    NSInputStream *stream;
} TqRequest;

#define OWN _tq_request
#define SET(FIELD, VALUE)                                                                                        \
    do {                                                                                                         \
        id value_ = (VALUE);                                                                                     \
        [OWN->FIELD release];                                                                                    \
        OWN->FIELD = value_;                                                                                     \
    } while (0)

@implementation NSURLRequest

+ (instancetype)requestWithURL:(NSURL *)URL { return [[[self alloc] initWithURL:URL] autorelease]; }
+ (instancetype)requestWithURL:(NSURL *)URL cachePolicy:(NSURLRequestCachePolicy)cachePolicy timeoutInterval:(NSTimeInterval)timeoutInterval {
    return [[[self alloc] initWithURL:URL cachePolicy:cachePolicy timeoutInterval:timeoutInterval] autorelease];
}
- (instancetype)init { return [self initWithURL:nil]; }
- (instancetype)initWithURL:(NSURL *)URL { return [self initWithURL:URL cachePolicy:NSURLRequestUseProtocolCachePolicy timeoutInterval:60]; }
- (instancetype)initWithURL:(NSURL *)URL cachePolicy:(NSURLRequestCachePolicy)cachePolicy timeoutInterval:(NSTimeInterval)timeoutInterval {
    if ((self = [super init])) {
        OWN = calloc(1, sizeof *OWN);
        *OWN = (TqRequest){.url = [URL copy], .policy = cachePolicy, .timeout = timeoutInterval, .cellular = YES, .expensive = YES,
                           .constrained = YES, .cookies = YES, .method = [@"GET" retain]};
    }
    return self;
}
- (void)dealloc {
    if (OWN) {
        [OWN->url release];
        [OWN->document release];
        [OWN->method release];
        [OWN->fields release];
        [OWN->properties release];
        [OWN->body release];
        [OWN->streamed release];
        [OWN->stream release];
        free(OWN);
    }
    [super dealloc];
}
- (id)tq_copyAs:(Class)class {
    NSURLRequest *copy = [[class alloc] initWithURL:OWN->url cachePolicy:OWN->policy timeoutInterval:OWN->timeout];
    TqRequest *to = copy->_tq_request;
    NSString *method = to->method;
    NSURL *url = to->url;
    [method release];
    *to = *OWN;
    to->url = url;
    to->document = [OWN->document copy];
    to->method = [OWN->method copy];
    to->fields = [OWN->fields mutableCopy];
    to->properties = [OWN->properties mutableCopy];
    to->body = [OWN->body copy];
    to->streamed = [OWN->streamed retain];
    to->stream = [OWN->stream retain];
    return copy;
}
- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
- (id)mutableCopyWithZone:(NSZone *)zone { return [self tq_copyAs:[NSMutableURLRequest class]]; }

- (NSURL *)URL { return OWN->url; }
- (NSURLRequestCachePolicy)cachePolicy { return OWN->policy; }
- (NSTimeInterval)timeoutInterval { return OWN->timeout; }
- (NSURL *)mainDocumentURL { return OWN->document; }
- (NSURLRequestNetworkServiceType)networkServiceType { return OWN->service; }
- (BOOL)allowsCellularAccess { return OWN->cellular; }
- (BOOL)allowsExpensiveNetworkAccess { return OWN->expensive; }
- (BOOL)allowsConstrainedNetworkAccess { return OWN->constrained; }
- (BOOL)assumesHTTP3Capable { return OWN->http3; }
- (NSURLRequestAttribution)attribution { return OWN->attribution; }
- (BOOL)requiresDNSSECValidation { return OWN->dnssec; }

static bool same(id a, id b) { return a == b || (a && b && [a isEqual:b]); }
- (BOOL)isEqual:(id)other {
    if (self == other)
        return YES;
    if (![other isKindOfClass:[NSURLRequest class]])
        return NO;
    const TqRequest *b = ((NSURLRequest *)other)->_tq_request;
    return same(OWN->url, b->url) && same(OWN->document, b->document) && same(OWN->method, b->method) && OWN->policy == b->policy &&
           (same(OWN->fields, b->fields) || (![OWN->fields count] && ![b->fields count])) && same(OWN->body, b->body) && OWN->stream == b->stream &&
           OWN->cookies == b->cookies;
}
- (NSUInteger)hash { return [OWN->url hash]; }
- (NSString *)description { return [NSString stringWithFormat:@"<%s: %p> { URL: %@ }", class_getName([self class]), self, OWN->url]; }

- (id)tq_propertyForKey:(NSString *)key { return key ? [OWN->properties objectForKey:key] : nil; }
- (NSData *)tq_body { return OWN->body ? OWN->body : OWN->streamed; }

@end

@implementation NSURLRequest (NSHTTPURLRequest)
- (NSString *)HTTPMethod { return OWN->method; }
- (NSDictionary *)allHTTPHeaderFields { return OWN->fields ? [[OWN->fields copy] autorelease] : nil; }
- (NSString *)valueForHTTPHeaderField:(NSString *)field { return TqField(OWN->fields, field); }
- (NSData *)HTTPBody { return OWN->body; }
- (NSInputStream *)HTTPBodyStream { return OWN->stream; }
- (BOOL)HTTPShouldHandleCookies { return OWN->cookies; }
- (BOOL)HTTPShouldUsePipelining { return OWN->pipelining; }
@end

@implementation NSMutableURLRequest
@dynamic URL, cachePolicy, timeoutInterval, mainDocumentURL, networkServiceType, allowsCellularAccess, allowsExpensiveNetworkAccess,
    allowsConstrainedNetworkAccess, assumesHTTP3Capable, attribution, requiresDNSSECValidation;

- (id)copyWithZone:(NSZone *)zone { return [self tq_copyAs:[self class]]; }

- (void)setURL:(NSURL *)URL { SET(url, [URL copy]); }
- (void)setCachePolicy:(NSURLRequestCachePolicy)policy { OWN->policy = policy; }
- (void)setTimeoutInterval:(NSTimeInterval)seconds { OWN->timeout = seconds; }
- (void)setMainDocumentURL:(NSURL *)URL { SET(document, [URL copy]); }
- (void)setNetworkServiceType:(NSURLRequestNetworkServiceType)type { OWN->service = type; }
- (void)setAllowsCellularAccess:(BOOL)allow { OWN->cellular = allow; }
- (void)setAllowsExpensiveNetworkAccess:(BOOL)allow { OWN->expensive = allow; }
- (void)setAllowsConstrainedNetworkAccess:(BOOL)allow { OWN->constrained = allow; }
- (void)setAssumesHTTP3Capable:(BOOL)capable { OWN->http3 = capable; }
- (void)setAttribution:(NSURLRequestAttribution)attribution { OWN->attribution = attribution; }
- (void)setRequiresDNSSECValidation:(BOOL)required { OWN->dnssec = required; }

- (void)tq_setProperty:(id)value forKey:(NSString *)key {
    if (!value) {
        [OWN->properties removeObjectForKey:key];
        return;
    }
    if (!OWN->properties)
        OWN->properties = [[NSMutableDictionary alloc] init];
    [OWN->properties setObject:value forKey:key];
}
- (void)tq_setStreamOfBody:(NSData *)body {
    [self setHTTPBodyStream:body ? [NSInputStream inputStreamWithData:body] : nil];
    SET(streamed, [body copy]);
}
- (void)tq_removeField:(NSString *)name {
    NSString *key = TqFieldKey(OWN->fields, name);
    if (key)
        [OWN->fields removeObjectForKey:key];
}

@end

@implementation NSMutableURLRequest (NSMutableHTTPURLRequest)
@dynamic HTTPMethod, allHTTPHeaderFields, HTTPBody, HTTPBodyStream, HTTPShouldHandleCookies, HTTPShouldUsePipelining;

- (void)setHTTPMethod:(NSString *)method {
    static NSString *const known[] = {@"GET", @"HEAD", @"POST", @"PUT", @"DELETE", @"OPTIONS", @"CONNECT"};
    for (size_t i = 0; method && i < sizeof known / sizeof *known; i++)
        if (![known[i] caseInsensitiveCompare:method])
            method = known[i];
    SET(method, [method copy]);
}
- (void)tq_put:(NSString *)value field:(NSString *)field {
    if (!field)
        return;
    /* A line end would begin another field, or another request. */
    if (value && [value rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"\r\n"]].length)
        return;
    if ([field rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"\r\n:"]].length)
        return;
    [self tq_removeField:field];
    if (!OWN->fields)
        OWN->fields = [[NSMutableDictionary alloc] init];
    if (value)
        [OWN->fields setObject:value forKey:TqFieldName(field)];
}
- (void)setAllHTTPHeaderFields:(NSDictionary *)fields {
    for (NSString *key in fields)
        [self tq_put:[fields objectForKey:key] field:key];
}
- (void)setValue:(NSString *)value forHTTPHeaderField:(NSString *)field { [self tq_put:[[value copy] autorelease] field:field]; }
- (void)addValue:(NSString *)value forHTTPHeaderField:(NSString *)field {
    NSString *before = TqField(OWN->fields, field);
    if (value)
        [self tq_put:before ? [NSString stringWithFormat:@"%@,%@", before, value] : value field:field];
}
- (void)setHTTPBody:(NSData *)body {
    SET(body, [body copy]);
    SET(stream, nil);
    SET(streamed, nil);
}
- (void)setHTTPBodyStream:(NSInputStream *)stream {
    SET(stream, [stream retain]);
    SET(body, nil);
    SET(streamed, nil);
}
- (void)setHTTPShouldHandleCookies:(BOOL)handle { OWN->cookies = handle; }
- (void)setHTTPShouldUsePipelining:(BOOL)use { OWN->pipelining = use; }
@end

/* ---- In archives (docs/lld/keyed-archives.md §6): values without keys, whose order is Apple's */

enum { OfRequest = 16, OfHTTP = 22 };
#define PROPERTIES @"__nsurlrequest_proto_props"

/* A number, or nil, among the values, each of which is an object. */
static NSNumber *number_of(NSArray *values, NSUInteger place) {
    id value = place < [values count] ? [values objectAtIndex:place] : nil;
    return [value isKindOfClass:[NSNumber class]] ? value : nil;
}
static id value_of(NSArray *values, NSUInteger place, Class class) {
    id value = place < [values count] ? [values objectAtIndex:place] : nil;
    return [value isKindOfClass:class] ? value : nil;
}

@implementation NSURLRequest (NSCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    bool http = [OWN->fields count] || OWN->body || OWN->pipelining || ![OWN->method isEqualToString:@"GET"];
    int kind = 2, version = 9, count = http ? OfHTTP : OfRequest, part = 2, attribution = (int)OWN->attribution;
    int marks = (OWN->cookies ? 0 : 2) | (OWN->service ? 4 : 0) | (OWN->cellular ? 0 : 8) | (OWN->pipelining ? 64 : 0) | (OWN->policy ? 128 : 0) | (OWN->timeout != 60 ? 256 : 0);
    [coder encodeValueOfObjCType:@encode(int) at:&kind];
    [coder encodeValueOfObjCType:@encode(int) at:&version];
    [coder encodeValueOfObjCType:@encode(int) at:&count];
    int place = 0;
#define PUT(VALUE) TqPutPart(coder, place++, VALUE)
    PUT(@YES);
    PUT(OWN->url);
    PUT([NSNumber numberWithDouble:OWN->timeout]);
    PUT([NSNumber numberWithInt:(int)OWN->policy]);
    PUT(OWN->document);
    PUT([NSNumber numberWithBool:OWN->cookies]);
    PUT([NSNumber numberWithInt:marks]);
    PUT(nil);
    PUT(nil);
    PUT([NSNumber numberWithBool:OWN->cellular]);
    PUT(@NO);
    PUT(@0);
    PUT(@0.0);
    PUT(@0.0);
    PUT([NSNumber numberWithInt:(int)OWN->service]);
    PUT(@-1);
    if (http) {
        PUT(nil);
        PUT([NSNumber numberWithInt:part]);
        PUT(OWN->method);
        PUT(OWN->fields);
        PUT(OWN->body);
        PUT(nil);
    }
    if ([coder requiresSecureCoding])
        [coder encodeObject:OWN->properties forKey:PROPERTIES];
    else
        [coder encodeObject:OWN->properties];
    [coder encodeInt:OWN->expensive ? 0 : 2 forKey:@"allowsExpensiveNetworkAccess"];
    [coder encodeInt:OWN->constrained ? 0 : 2 forKey:@"allowsConstrainedNetworkAccess"];
    [coder encodeBool:OWN->http3 forKey:@"assumesHTTP3Capable"];
    [coder encodeInt:attribution forKey:@"attribution"];
    [coder encodeInt:OWN->dnssec ? 1 : 0 forKey:@"requiresDNSSECValidation"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSMutableArray *values = [NSMutableArray array]; /* from the third on, NSNull for nil */
    int head[3] = {0};
    for (int i = 0; i < 3; i++)
        [coder decodeValueOfObjCType:@encode(int) at:&head[i] size:sizeof(int)];
    if (head[0] != 2 || head[2] < 2 || head[2] > 64)
        TqDamaged(coder, @"a request is of a form that is not known");
    for (int i = 0; i < head[2] && ![coder error]; i++) {
        id value = TqTakePart(coder, i);
        [values addObject:value ? value : (id)[NSNull null]];
    }
    id properties = [coder containsValueForKey:PROPERTIES] ? TqDecodeAny(coder, @[[NSDictionary class], [NSURL class], [NSArray class], [NSString class], [NSNumber class],
                                                                                   [NSData class], [NSDate class]], PROPERTIES) : TqTakePart(coder, head[2]);
    if (!(self = [self initWithURL:value_of(values, 1, [NSURL class])]))
        return nil;
    NSNumber *timeout = number_of(values, 2), *policy = number_of(values, 3), *cookies = number_of(values, 5), *cellular = number_of(values, 9);
    if (timeout)
        OWN->timeout = [timeout doubleValue];
    if ([policy unsignedIntegerValue] <= NSURLRequestReloadRevalidatingCacheData)
        OWN->policy = [policy unsignedIntegerValue];
    OWN->document = [value_of(values, 4, [NSURL class]) copy];
    OWN->cookies = cookies ? [cookies boolValue] : YES;
    OWN->cellular = cellular ? [cellular boolValue] : YES;
    OWN->service = [number_of(values, 14) unsignedIntegerValue];
    OWN->properties = [properties isKindOfClass:[NSDictionary class]] ? [properties mutableCopy] : nil;
    NSString *method = value_of(values, 18, [NSString class]);
    NSDictionary *fields = value_of(values, 19, [NSDictionary class]);
    if ([method length])
        SET(method, [method copy]);
    for (NSString *key in fields) {
        NSString *value = [fields objectForKey:key];
        if (![key isKindOfClass:[NSString class]] || ![value isKindOfClass:[NSString class]] || [key isEqualToString:@"__hhaa__"])
            continue;
        if (!OWN->fields)
            OWN->fields = [[NSMutableDictionary alloc] init];
        [OWN->fields setObject:value forKey:key];
    }
    OWN->body = [value_of(values, 20, [NSData class]) copy];
    OWN->pipelining = ([number_of(values, 6) intValue] & 64) != 0;
    OWN->expensive = [coder decodeIntForKey:@"allowsExpensiveNetworkAccess"] != 2;
    OWN->constrained = [coder decodeIntForKey:@"allowsConstrainedNetworkAccess"] != 2;
    OWN->http3 = [coder containsValueForKey:@"assumesHTTP3Capable"] && [coder decodeBoolForKey:@"assumesHTTP3Capable"];
    OWN->attribution = (NSURLRequestAttribution)[coder decodeIntForKey:@"attribution"];
    OWN->dnssec = [coder decodeIntForKey:@"requiresDNSSECValidation"] == 1;
    return self;
}
@end
