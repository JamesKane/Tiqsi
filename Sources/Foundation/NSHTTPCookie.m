/* SPDX-License-Identifier: BSD-2-Clause */
/* Cookies, by RFC 6265 as browsers and a Mac follow it, and where they are kept. */
#include <pthread.h>
#include <stdlib.h>

#include "TqLoading.h"
#include "TqRuntime.h"

NSString *const NSHTTPCookieName = @"Name";
NSString *const NSHTTPCookieValue = @"Value";
NSString *const NSHTTPCookieOriginURL = @"OriginURL";
NSString *const NSHTTPCookieVersion = @"Version";
NSString *const NSHTTPCookieDomain = @"Domain";
NSString *const NSHTTPCookiePath = @"Path";
NSString *const NSHTTPCookieSecure = @"Secure";
NSString *const NSHTTPCookieExpires = @"Expires";
NSString *const NSHTTPCookieComment = @"Comment";
NSString *const NSHTTPCookieCommentURL = @"CommentURL";
NSString *const NSHTTPCookieDiscard = @"Discard";
NSString *const NSHTTPCookieMaximumAge = @"Max-Age";
NSString *const NSHTTPCookiePort = @"Port";
NSString *const NSHTTPCookieSameSitePolicy = @"SameSite";
NSString *const NSHTTPCookieSameSiteLax = @"lax";
NSString *const NSHTTPCookieSameSiteStrict = @"strict";
NSString *const NSHTTPCookieManagerAcceptPolicyChangedNotification = @"com.apple.Foundation.NSHTTPCookieManagerAcceptPolicyChanged";
NSString *const NSHTTPCookieManagerCookiesChangedNotification = @"NSHTTPCookieManagerCookiesChangedNotification";
static NSString *const OnlyHTTP = @"HttpOnly";
static NSString *const Created = @"Created";

static NSString *trimmed(NSString *text) { return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]; }
static BOOL is_true(id value) {
    return [value isKindOfClass:[NSNumber class]] ? [value boolValue] : [value isKindOfClass:[NSString class]] && ![value isEqual:@"FALSE"] && ![value isEqual:@"0"];
}

/* The pieces of a line that may hold several cookies. A comma ends one if a name and an equals sign follow it, which they do
   not in a date. */
static NSArray *cookies_in(NSString *line) {
    NSMutableArray *found = [NSMutableArray array];
    NSUInteger start = 0, length = [line length];
    for (NSUInteger i = 0; i < length; i++) {
        if ([line characterAtIndex:i] != ',')
            continue;
        NSUInteger at = i + 1;
        unichar c = 0;
        while (at < length && (c = [line characterAtIndex:at]) != '=' && c != ';' && c != ',')
            at++;
        if (at < length && c == '=') {
            [found addObject:[line substringWithRange:NSMakeRange(start, i - start)]];
            start = i + 1;
        }
    }
    [found addObject:[line substringFromIndex:start]];
    return found;
}

@implementation NSHTTPCookie

+ (NSHTTPCookie *)cookieWithProperties:(NSDictionary *)properties { return [[[self alloc] initWithProperties:properties] autorelease]; }
- (instancetype)init { return [self initWithProperties:nil]; }
- (instancetype)initWithProperties:(NSDictionary *)given {
    if (!(self = [super init]))
        return nil;
    NSMutableDictionary *mine = [NSMutableDictionary dictionaryWithDictionary:given ? given : @{}];
    id origin = [given objectForKey:NSHTTPCookieOriginURL];
    if ([origin isKindOfClass:[NSString class]])
        origin = [NSURL URLWithString:origin];
    if (![[given objectForKey:NSHTTPCookieDomain] length] && [origin host])
        [mine setObject:[[origin host] lowercaseString] forKey:NSHTTPCookieDomain];
    if (![[mine objectForKey:NSHTTPCookieName] isKindOfClass:[NSString class]] || ![[mine objectForKey:NSHTTPCookieValue] isKindOfClass:[NSString class]] ||
        ![mine objectForKey:NSHTTPCookieDomain] || ![mine objectForKey:NSHTTPCookiePath]) {
        [self release];
        return nil;
    }
    id age = [given objectForKey:NSHTTPCookieMaximumAge], expires = [given objectForKey:NSHTTPCookieExpires];
    if (age)
        expires = [NSDate dateWithTimeIntervalSinceNow:[age doubleValue]];
    else if ([expires isKindOfClass:[NSString class]])
        expires = TqDateOfHTTP(expires);
    if ([expires timeIntervalSinceNow] > 400 * 86400.0) /* the most that a cookie may ask for, on a Mac too */
        expires = [NSDate dateWithTimeIntervalSinceNow:400 * 86400.0];
    if (expires)
        [mine setObject:expires forKey:NSHTTPCookieExpires];
    else {
        [mine removeObjectForKey:NSHTTPCookieExpires];
        [mine setObject:@"TRUE" forKey:NSHTTPCookieDiscard];
    }
    if (![mine objectForKey:Created])
        [mine setObject:[NSNumber numberWithDouble:[NSDate timeIntervalSinceReferenceDate]] forKey:Created];
    _tq_properties = [mine copy];
    return self;
}
- (void)dealloc {
    [_tq_properties release];
    [super dealloc];
}

+ (NSDictionary *)requestHeaderFieldsWithCookies:(NSArray *)cookies {
    NSMutableArray *pairs = [NSMutableArray array];
    for (NSHTTPCookie *cookie in cookies)
        [pairs addObject:[NSString stringWithFormat:@"%@=%@", [cookie name], [cookie value]]];
    return [pairs count] ? [NSDictionary dictionaryWithObject:[pairs componentsJoinedByString:@"; "] forKey:@"Cookie"] : [NSDictionary dictionary];
}

+ (NSArray *)cookiesWithResponseHeaderFields:(NSDictionary *)fields forURL:(NSURL *)URL {
    NSMutableArray *cookies = [NSMutableArray array];
    NSString *line = TqField(fields, @"Set-Cookie"), *path = [URL path];
    NSUInteger last = [path rangeOfString:@"/" options:NSBackwardsSearch].location;
    path = last == NSNotFound || !last ? @"/" : [path substringToIndex:last];
    for (NSString *one in line ? cookies_in(line) : @[]) {
        NSMutableDictionary *properties = [NSMutableDictionary dictionaryWithObject:path forKey:NSHTTPCookiePath];
        bool first = true;
        for (NSString *piece in [one componentsSeparatedByString:@";"]) {
            NSUInteger equals = [piece rangeOfString:@"="].location;
            NSString *name = trimmed(equals == NSNotFound ? piece : [piece substringToIndex:equals]);
            NSString *value = equals == NSNotFound ? nil : trimmed([piece substringFromIndex:equals + 1]);
            if (first) {
                if (!value || ![name length])
                    break;
                [properties setObject:name forKey:NSHTTPCookieName];
                [properties setObject:value forKey:NSHTTPCookieValue];
                first = false;
                continue;
            }
            NSString *key = [name lowercaseString];
            if ([key isEqual:@"secure"])
                [properties setObject:@"TRUE" forKey:NSHTTPCookieSecure];
            else if ([key isEqual:@"httponly"])
                [properties setObject:@"TRUE" forKey:OnlyHTTP];
            else if ([key isEqual:@"path"] && [value hasPrefix:@"/"])
                [properties setObject:value forKey:NSHTTPCookiePath];
            else if ([key isEqual:@"domain"] && [value length])
                [properties setObject:[[value hasPrefix:@"."] ? value : [@"." stringByAppendingString:value] lowercaseString] forKey:NSHTTPCookieDomain];
            else if ([key isEqual:@"expires"] && TqDateOfHTTP(value))
                [properties setObject:TqDateOfHTTP(value) forKey:NSHTTPCookieExpires];
            else if ([key isEqual:@"max-age"] && [value length])
                [properties setObject:value forKey:NSHTTPCookieMaximumAge];
            else if ([key isEqual:@"version"] && value)
                [properties setObject:value forKey:NSHTTPCookieVersion];
            else if ([key isEqual:@"comment"] && value)
                [properties setObject:value forKey:NSHTTPCookieComment];
            else if ([key isEqual:@"samesite"] && value)
                [properties setObject:[value lowercaseString] forKey:NSHTTPCookieSameSitePolicy];
        }
        /* One that is for secure connections is not taken from another. */
        if (first || ([properties objectForKey:NSHTTPCookieSecure] && [[URL scheme] caseInsensitiveCompare:@"https"] && [[URL scheme] caseInsensitiveCompare:@"wss"]))
            continue;
        [properties setObject:URL forKey:NSHTTPCookieOriginURL];
        NSHTTPCookie *cookie = [self cookieWithProperties:properties];
        if (cookie)
            [cookies addObject:cookie];
    }
    return cookies;
}

- (NSDictionary *)properties { return _tq_properties; }
- (NSUInteger)version { return (NSUInteger)[[_tq_properties objectForKey:NSHTTPCookieVersion] integerValue]; }
- (NSString *)name { return [_tq_properties objectForKey:NSHTTPCookieName]; }
- (NSString *)value { return [_tq_properties objectForKey:NSHTTPCookieValue]; }
- (NSDate *)expiresDate { return [_tq_properties objectForKey:NSHTTPCookieExpires]; }
- (BOOL)isSessionOnly { return ![self expiresDate]; }
- (NSString *)domain { return [_tq_properties objectForKey:NSHTTPCookieDomain]; }
- (NSString *)path { return [_tq_properties objectForKey:NSHTTPCookiePath]; }
- (BOOL)isSecure { return is_true([_tq_properties objectForKey:NSHTTPCookieSecure]); }
- (BOOL)isHTTPOnly { return is_true([_tq_properties objectForKey:OnlyHTTP]); }
- (NSString *)comment { return [_tq_properties objectForKey:NSHTTPCookieComment]; }
- (NSURL *)commentURL { return [_tq_properties objectForKey:NSHTTPCookieCommentURL]; }
- (NSArray *)portList {
    NSMutableArray *ports = [NSMutableArray array];
    for (NSString *port in [[_tq_properties objectForKey:NSHTTPCookiePort] componentsSeparatedByString:@","])
        [ports addObject:[NSNumber numberWithInteger:[port integerValue]]];
    return ports;
}
- (NSString *)sameSitePolicy { return [_tq_properties objectForKey:NSHTTPCookieSameSitePolicy]; }
- (BOOL)isEqual:(id)other {
    return self == other || ([other isKindOfClass:[NSHTTPCookie class]] && [[self name] isEqual:[other name]] && [[self value] isEqual:[other value]] &&
                             [[self domain] isEqual:[other domain]] && [[self path] isEqual:[other path]] && [self isSecure] == [other isSecure]);
}
- (NSUInteger)hash { return [[self name] hash] ^ [[self domain] hash]; }
/* Without the value: it is often as good as a password. */
- (NSString *)description {
    return [NSString stringWithFormat:@"<%s %p> name:%@ domain:%@ path:%@ expires:%@%@", class_getName([self class]), self, [self name], [self domain], [self path],
                                      [self expiresDate], [self isSecure] ? @" secure" : @""];
}

@end

/* ---- Storage */

typedef struct {
    pthread_mutex_t lock;
    NSMutableArray *cookies; /* in the order in which they came */
    NSHTTPCookieAcceptPolicy policy;
} Storage;
#define OWN ((Storage *)_tq_storage)

/* Whether a host is of a cookie's domain: the same, or one below it if the domain begins with a point. */
static bool is_within(NSString *host, NSString *domain) {
    host = [host lowercaseString], domain = [domain lowercaseString];
    if (![domain hasPrefix:@"."])
        return [host isEqual:domain];
    return [host hasSuffix:domain] || [host isEqual:[domain substringFromIndex:1]];
}
static bool is_below(NSString *path, NSString *of) {
    if (![path length])
        path = @"/";
    return [path hasPrefix:of] && ([path length] == [of length] || [of hasSuffix:@"/"] || [path characterAtIndex:[of length]] == '/');
}
/* The last two names of a host, or the whole if it is a number. */
static NSString *site_of(NSString *host) {
    NSArray *names = [[host lowercaseString] componentsSeparatedByString:@"."];
    NSUInteger count = [names count];
    if (count < 3 || [host rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@":"]].length || [[names lastObject] integerValue])
        return [host lowercaseString];
    return [[names subarrayWithRange:NSMakeRange(count - 2, 2)] componentsJoinedByString:@"."];
}

@implementation NSHTTPCookieStorage

+ (NSHTTPCookieStorage *)sharedHTTPCookieStorage {
    static NSHTTPCookieStorage *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [[self alloc] init]; });
    return shared;
}
+ (NSHTTPCookieStorage *)sharedCookieStorageForGroupContainerIdentifier:(NSString *)identifier { return [[[self alloc] init] autorelease]; }
- (instancetype)init {
    if ((self = [super init])) {
        _tq_storage = calloc(1, sizeof(Storage));
        pthread_mutex_init(&OWN->lock, NULL);
        OWN->cookies = [[NSMutableArray alloc] init];
        OWN->policy = NSHTTPCookieAcceptPolicyOnlyFromMainDocumentDomain;
    }
    return self;
}
- (void)dealloc {
    pthread_mutex_destroy(&OWN->lock);
    [OWN->cookies release];
    free(OWN);
    [super dealloc];
}
- (void)tq_changed {
    [[NSNotificationCenter defaultCenter] postNotificationName:NSHTTPCookieManagerCookiesChangedNotification object:self];
}
/* With the lock: takes away the ones that the block names. */
- (BOOL)tq_drop:(BOOL (^)(NSHTTPCookie *cookie))gone {
    BOOL any = NO;
    for (NSUInteger i = [OWN->cookies count]; i-- > 0;)
        if (gone([OWN->cookies objectAtIndex:i])) {
            [OWN->cookies removeObjectAtIndex:i];
            any = YES;
        }
    return any;
}
- (BOOL)tq_dropLike:(NSHTTPCookie *)cookie {
    return [self tq_drop:^BOOL(NSHTTPCookie *other) {
        return [[other name] isEqual:[cookie name]] && [[other domain] isEqual:[cookie domain]] && [[other path] isEqual:[cookie path]];
    }];
}
static BOOL is_over(NSHTTPCookie *cookie) { return [cookie expiresDate] && [[cookie expiresDate] timeIntervalSinceNow] <= 0; }

- (NSArray *)cookies {
    pthread_mutex_lock(&OWN->lock);
    [self tq_drop:^BOOL(NSHTTPCookie *cookie) { return is_over(cookie); }];
    NSArray *all = [OWN->cookies copy];
    pthread_mutex_unlock(&OWN->lock);
    return [all autorelease];
}
- (void)tq_add:(NSArray *)cookies {
    BOOL changed = NO;
    pthread_mutex_lock(&OWN->lock);
    for (NSHTTPCookie *cookie in cookies) {
        changed |= [self tq_dropLike:cookie];
        if (!is_over(cookie)) {
            [OWN->cookies addObject:cookie];
            changed = YES;
        }
    }
    pthread_mutex_unlock(&OWN->lock);
    if (changed)
        [self tq_changed];
}
- (void)setCookie:(NSHTTPCookie *)cookie {
    if (cookie && [self cookieAcceptPolicy] != NSHTTPCookieAcceptPolicyNever)
        [self tq_add:@[cookie]];
}
- (void)deleteCookie:(NSHTTPCookie *)cookie {
    pthread_mutex_lock(&OWN->lock);
    BOOL changed = [self tq_dropLike:cookie];
    pthread_mutex_unlock(&OWN->lock);
    if (changed)
        [self tq_changed];
}
- (void)removeCookiesSinceDate:(NSDate *)date {
    double since = [date timeIntervalSinceReferenceDate];
    pthread_mutex_lock(&OWN->lock);
    BOOL changed = [self tq_drop:^BOOL(NSHTTPCookie *cookie) { return [[[cookie properties] objectForKey:Created] doubleValue] >= since; }];
    pthread_mutex_unlock(&OWN->lock);
    if (changed)
        [self tq_changed];
}
- (NSArray *)cookiesForURL:(NSURL *)URL {
    NSMutableArray *found = [NSMutableArray array];
    NSString *host = [URL host], *path = [URL path], *scheme = [[URL scheme] lowercaseString];
    BOOL secure = [scheme isEqual:@"https"] || [scheme isEqual:@"wss"];
    for (NSHTTPCookie *cookie in host ? [self cookies] : @[])
        if (is_within(host, [cookie domain]) && is_below(path, [cookie path]) && (secure || ![cookie isSecure]))
            [found addObject:cookie];
    /* The one with the longest path first, as RFC 6265 has it. */
    [found sortWithOptions:NSSortStable usingComparator:^NSComparisonResult(NSHTTPCookie *a, NSHTTPCookie *b) {
        NSUInteger one = [[a path] length], two = [[b path] length];
        return one > two ? NSOrderedAscending : one < two ? NSOrderedDescending : NSOrderedSame;
    }];
    return found;
}
- (void)setCookies:(NSArray *)cookies forURL:(NSURL *)URL mainDocumentURL:(NSURL *)document {
    NSHTTPCookieAcceptPolicy policy = [self cookieAcceptPolicy];
    NSMutableArray *taken = [NSMutableArray array];
    if (policy == NSHTTPCookieAcceptPolicyNever)
        return;
    /* From another site than the document's: only for a site that has cookies here already. */
    if (policy == NSHTTPCookieAcceptPolicyOnlyFromMainDocumentDomain && [document host] && ![site_of([document host]) isEqual:site_of([URL host])] &&
        ![[self cookiesForURL:URL] count])
        return;
    for (NSHTTPCookie *cookie in cookies) {
        NSString *domain = [cookie domain];
        /* Nobody may set one for a whole top level. */
        BOOL wide = [domain hasPrefix:@"."] && [[domain substringFromIndex:1] rangeOfString:@"."].location == NSNotFound && ![[domain substringFromIndex:1] isEqual:[URL host]];
        if (is_within([URL host], domain) && !wide)
            [taken addObject:cookie];
    }
    [self tq_add:taken];
}
- (NSHTTPCookieAcceptPolicy)cookieAcceptPolicy {
    pthread_mutex_lock(&OWN->lock);
    NSHTTPCookieAcceptPolicy policy = OWN->policy;
    pthread_mutex_unlock(&OWN->lock);
    return policy;
}
- (void)setCookieAcceptPolicy:(NSHTTPCookieAcceptPolicy)policy {
    pthread_mutex_lock(&OWN->lock);
    OWN->policy = policy;
    pthread_mutex_unlock(&OWN->lock);
    [[NSNotificationCenter defaultCenter] postNotificationName:NSHTTPCookieManagerAcceptPolicyChangedNotification object:self];
}
- (NSArray *)sortedCookiesUsingDescriptors:(NSArray *)order { return [[self cookies] sortedArrayUsingDescriptors:order]; }

@end

@implementation NSHTTPCookieStorage (NSURLSessionTaskAdditions)
- (void)storeCookies:(NSArray *)cookies forTask:(NSURLSessionTask *)task {
    [self setCookies:cookies forURL:[[task currentRequest] URL] mainDocumentURL:[[task currentRequest] mainDocumentURL]];
}
- (void)getCookiesForTask:(NSURLSessionTask *)task completionHandler:(void (^)(NSArray<NSHTTPCookie *> *))handler { handler([self cookiesForURL:[[task currentRequest] URL]]); }
@end
