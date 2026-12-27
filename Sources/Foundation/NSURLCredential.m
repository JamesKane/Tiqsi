/* SPDX-License-Identifier: BSD-2-Clause */
/* Credentials, what they are for, where they are kept, and the question for one (docs/lld/url-session.md §5). */
#include <pthread.h>
#include <stdlib.h>

#include "TqLoading.h"
#include "TqRuntime.h"

#define SAME(NAME) NSString *const NAME = @ #NAME
SAME(NSURLAuthenticationMethodDefault);
SAME(NSURLAuthenticationMethodHTTPBasic);
SAME(NSURLAuthenticationMethodHTTPDigest);
SAME(NSURLAuthenticationMethodHTMLForm);
SAME(NSURLAuthenticationMethodNTLM);
SAME(NSURLAuthenticationMethodNegotiate);
SAME(NSURLAuthenticationMethodClientCertificate);
SAME(NSURLAuthenticationMethodServerTrust);
SAME(NSURLCredentialStorageChangedNotification);
SAME(NSURLCredentialStorageRemoveSynchronizableCredentials);
NSString *const NSURLProtectionSpaceHTTP = @"http";
NSString *const NSURLProtectionSpaceHTTPS = @"https";
NSString *const NSURLProtectionSpaceFTP = @"ftp";
NSString *const NSURLProtectionSpaceHTTPProxy = @"http";
NSString *const NSURLProtectionSpaceHTTPSProxy = @"https";
NSString *const NSURLProtectionSpaceFTPProxy = @"ftp";
NSString *const NSURLProtectionSpaceSOCKSProxy = @"SOCKS";

static bool same(id a, id b) { return a == b || (a && b && [a isEqual:b]); }
static const void *held(const void *object) { return object ? CFRetain(object) : NULL; }

@implementation NSURLCredential

- (void)dealloc {
    [_tq_user release];
    [_tq_password release];
    [_tq_certificates release];
    if (_tq_identity)
        CFRelease(_tq_identity);
    if (_tq_trust)
        CFRelease(_tq_trust);
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
- (NSURLCredentialPersistence)persistence { return _tq_persistence; }
- (BOOL)isEqual:(id)other {
    if (self == other)
        return YES;
    if (![other isKindOfClass:[NSURLCredential class]])
        return NO;
    return _tq_persistence == [other persistence] && same(_tq_user, [other user]) && same(_tq_password, [other password]) &&
           (const void *)[other identity] == _tq_identity && same(_tq_certificates, [other certificates]) && [other tq_trust] == _tq_trust;
}
- (NSUInteger)hash { return [_tq_user hash] ^ _tq_persistence; }
/* Without the password: descriptions get into logs. */
- (NSString *)description { return [NSString stringWithFormat:@"<%s: %p>: %@", class_getName([self class]), self, _tq_user]; }
- (CFTypeRef)tq_trust { return _tq_trust; }
- (void)tq_setUser:(NSString *)user password:(NSString *)password persistence:(NSURLCredentialPersistence)persistence {
    _tq_user = [user copy];
    _tq_password = [password copy];
    _tq_persistence = persistence;
}
- (void)tq_setIdentity:(const void *)identity certificates:(NSArray *)certificates persistence:(NSURLCredentialPersistence)persistence {
    _tq_identity = held(identity);
    _tq_certificates = [certificates copy];
    _tq_persistence = persistence;
}
- (void)tq_setTrust:(const void *)trust { _tq_trust = held(trust); }
- (const void *)tq_identity { return _tq_identity; }
- (NSString *)tq_user { return _tq_user; }
- (NSString *)tq_password { return _tq_password; }
- (NSArray *)tq_certificates { return _tq_certificates; }

@end

@implementation NSURLCredential (NSInternetPassword)
- (instancetype)initWithUser:(NSString *)user password:(NSString *)password persistence:(NSURLCredentialPersistence)persistence {
    if ((self = [super init]))
        [self tq_setUser:user password:password persistence:persistence];
    return self;
}
+ (NSURLCredential *)credentialWithUser:(NSString *)user password:(NSString *)password persistence:(NSURLCredentialPersistence)persistence {
    return [[[self alloc] initWithUser:user password:password persistence:persistence] autorelease];
}
- (NSString *)user { return [self tq_user]; }
- (NSString *)password { return [self tq_password]; }
- (BOOL)hasPassword { return [self tq_password] != nil; }
@end

@implementation NSURLCredential (NSClientCertificate)
- (instancetype)initWithIdentity:(SecIdentityRef)identity certificates:(NSArray *)certificates persistence:(NSURLCredentialPersistence)persistence {
    if ((self = [super init]))
        [self tq_setIdentity:identity certificates:certificates persistence:persistence];
    return self;
}
+ (NSURLCredential *)credentialWithIdentity:(SecIdentityRef)identity certificates:(NSArray *)certificates persistence:(NSURLCredentialPersistence)persistence {
    return [[[self alloc] initWithIdentity:identity certificates:certificates persistence:persistence] autorelease];
}
- (SecIdentityRef)identity { return (SecIdentityRef)[self tq_identity]; }
- (NSArray *)certificates { return [self tq_certificates]; }
@end

@implementation NSURLCredential (NSServerTrust)
- (instancetype)initWithTrust:(SecTrustRef)trust {
    if ((self = [super init]))
        [self tq_setTrust:trust];
    return self;
}
+ (NSURLCredential *)credentialForTrust:(SecTrustRef)trust { return [[[self alloc] initWithTrust:trust] autorelease]; }
@end

/* ---- Protection spaces */

@implementation NSURLProtectionSpace

- (instancetype)tq_initWithHost:(NSString *)host port:(NSInteger)port protocol:(NSString *)protocol proxy:(NSString *)proxy realm:(NSString *)realm method:(NSString *)method trust:(CFTypeRef)trust {
    if ((self = [super init])) {
        _tq_host = [host copy];
        _tq_port = port;
        _tq_protocol = [protocol copy];
        _tq_proxy = [proxy copy];
        _tq_realm = [realm copy];
        _tq_method = [method ? method : NSURLAuthenticationMethodDefault copy];
        _tq_trust = held(trust);
    }
    return self;
}
- (instancetype)initWithHost:(NSString *)host port:(NSInteger)port protocol:(NSString *)protocol realm:(NSString *)realm authenticationMethod:(NSString *)method {
    return [self tq_initWithHost:host port:port protocol:protocol proxy:nil realm:realm method:method trust:NULL];
}
- (instancetype)initWithProxyHost:(NSString *)host port:(NSInteger)port type:(NSString *)type realm:(NSString *)realm authenticationMethod:(NSString *)method {
    return [self tq_initWithHost:host port:port protocol:type proxy:type realm:realm method:method trust:NULL];
}
- (instancetype)tq_initWithHost:(NSString *)host port:(NSInteger)port trust:(CFTypeRef)trust {
    return [self tq_initWithHost:host port:port protocol:NSURLProtectionSpaceHTTPS proxy:nil realm:nil method:NSURLAuthenticationMethodServerTrust trust:trust];
}
- (void)dealloc {
    [_tq_host release];
    [_tq_protocol release];
    [_tq_proxy release];
    [_tq_realm release];
    [_tq_method release];
    if (_tq_trust)
        CFRelease(_tq_trust);
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
- (NSString *)host { return _tq_host; }
- (NSInteger)port { return _tq_port; }
- (NSString *)protocol { return _tq_protocol; }
- (NSString *)realm { return _tq_realm; }
- (NSString *)proxyType { return _tq_proxy; }
- (BOOL)isProxy { return _tq_proxy != nil; }
- (NSString *)authenticationMethod { return _tq_method; }
- (BOOL)receivesCredentialSecurely {
    return [_tq_protocol isEqual:NSURLProtectionSpaceHTTPS] || [_tq_method isEqual:NSURLAuthenticationMethodHTTPDigest] ||
           [_tq_method isEqual:NSURLAuthenticationMethodNTLM] || [_tq_method isEqual:NSURLAuthenticationMethodNegotiate] ||
           [_tq_method isEqual:NSURLAuthenticationMethodClientCertificate] || [_tq_method isEqual:NSURLAuthenticationMethodServerTrust];
}
- (BOOL)isEqual:(id)other {
    if (self == other)
        return YES;
    if (![other isKindOfClass:[NSURLProtectionSpace class]])
        return NO;
    NSURLProtectionSpace *b = other;
    return _tq_port == b->_tq_port && same(_tq_host, b->_tq_host) && same(_tq_protocol, b->_tq_protocol) && same(_tq_proxy, b->_tq_proxy) &&
           same(_tq_realm, b->_tq_realm) && same(_tq_method, b->_tq_method);
}
- (NSUInteger)hash { return [_tq_host hash] ^ (NSUInteger)_tq_port ^ [_tq_realm hash]; }
- (NSString *)description {
    return [NSString stringWithFormat:@"<%s: %p>: Host:%@, Server:%@, Auth-Scheme:%@, Realm:%@, Port:%ld, Proxy:%@, Proxy-Type:%@",
                                      class_getName([self class]), self, _tq_host, _tq_protocol, _tq_method, _tq_realm, (long)_tq_port,
                                      _tq_proxy ? @"YES" : @"NO", _tq_proxy];
}
- (CFTypeRef)tq_trust { return _tq_trust; }
/* Two spaces that take the same credentials have the same key: the method that nobody named is the basic one. */
- (NSString *)tq_key {
    NSString *method = [_tq_method isEqual:NSURLAuthenticationMethodDefault] ? NSURLAuthenticationMethodHTTPBasic : _tq_method;
    return [NSString stringWithFormat:@"%@\n%ld\n%@\n%@\n%@\n%@", _tq_host, (long)_tq_port, _tq_protocol, _tq_proxy, _tq_realm, method];
}

@end

@implementation NSURLProtectionSpace (NSClientCertificateSpace)
- (NSArray *)distinguishedNames { return nil; }
@end
@implementation NSURLProtectionSpace (NSServerTrustValidationSpace)
- (SecTrustRef)serverTrust { return (SecTrustRef)[self tq_trust]; }
@end

/* ---- Storage */

typedef struct {
    pthread_mutex_t lock;
    NSMutableDictionary *spaces; /* by key: an array of the space, its credentials by user, and the user of the default one or nothing */
} Storage;
#define OWN ((Storage *)_tq_storage)

@implementation NSURLCredentialStorage

+ (NSURLCredentialStorage *)sharedCredentialStorage {
    static NSURLCredentialStorage *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [[self alloc] init]; });
    return shared;
}
- (instancetype)init {
    if ((self = [super init])) {
        _tq_storage = calloc(1, sizeof(Storage));
        pthread_mutex_init(&OWN->lock, NULL);
        OWN->spaces = [[NSMutableDictionary alloc] init];
    }
    return self;
}
- (void)dealloc {
    pthread_mutex_destroy(&OWN->lock);
    [OWN->spaces release];
    free(OWN);
    [super dealloc];
}
- (void)tq_changed {
    [[NSNotificationCenter defaultCenter] postNotificationName:NSURLCredentialStorageChangedNotification object:self];
}
- (NSDictionary *)credentialsForProtectionSpace:(NSURLProtectionSpace *)space {
    pthread_mutex_lock(&OWN->lock);
    NSDictionary *users = [[[OWN->spaces objectForKey:[space tq_key]] objectAtIndex:1] copy];
    pthread_mutex_unlock(&OWN->lock);
    return [users autorelease];
}
- (NSDictionary *)allCredentials {
    NSMutableDictionary *all = [NSMutableDictionary dictionary];
    pthread_mutex_lock(&OWN->lock);
    for (NSString *key in OWN->spaces) {
        NSArray *entry = [OWN->spaces objectForKey:key];
        [all setObject:[[[entry objectAtIndex:1] copy] autorelease] forKey:[entry objectAtIndex:0]];
    }
    pthread_mutex_unlock(&OWN->lock);
    return all;
}
- (void)tq_set:(NSURLCredential *)credential space:(NSURLProtectionSpace *)space asDefault:(BOOL)is_default {
    if (!space || ![credential user] || [credential persistence] == NSURLCredentialPersistenceNone)
        return;
    pthread_mutex_lock(&OWN->lock);
    NSString *key = [space tq_key];
    NSMutableArray *entry = [OWN->spaces objectForKey:key];
    if (!entry)
        [OWN->spaces setObject:entry = [NSMutableArray arrayWithObjects:space, [NSMutableDictionary dictionary], nil] forKey:key];
    [[entry objectAtIndex:1] setObject:credential forKey:[credential user]];
    if (is_default) {
        if ([entry count] > 2)
            [entry removeLastObject];
        [entry addObject:[credential user]];
    }
    pthread_mutex_unlock(&OWN->lock);
    [self tq_changed];
}
- (void)setCredential:(NSURLCredential *)credential forProtectionSpace:(NSURLProtectionSpace *)space { [self tq_set:credential space:space asDefault:NO]; }
- (void)setDefaultCredential:(NSURLCredential *)credential forProtectionSpace:(NSURLProtectionSpace *)space { [self tq_set:credential space:space asDefault:YES]; }
- (NSURLCredential *)defaultCredentialForProtectionSpace:(NSURLProtectionSpace *)space {
    pthread_mutex_lock(&OWN->lock);
    NSArray *entry = [OWN->spaces objectForKey:[space tq_key]];
    NSDictionary *users = [entry objectAtIndex:1];
    /* The only one is the default too. */
    id user = [entry count] > 2 ? [entry objectAtIndex:2] : [users count] == 1 ? [[users allKeys] objectAtIndex:0] : nil;
    NSURLCredential *found = user ? [[users objectForKey:user] retain] : nil;
    pthread_mutex_unlock(&OWN->lock);
    return [found autorelease];
}
- (void)removeCredential:(NSURLCredential *)credential forProtectionSpace:(NSURLProtectionSpace *)space { [self removeCredential:credential forProtectionSpace:space options:nil]; }
- (void)removeCredential:(NSURLCredential *)credential forProtectionSpace:(NSURLProtectionSpace *)space options:(NSDictionary *)options {
    BOOL found = NO;
    pthread_mutex_lock(&OWN->lock);
    NSString *key = [space tq_key];
    NSMutableArray *entry = [OWN->spaces objectForKey:key];
    NSMutableDictionary *users = [entry objectAtIndex:1];
    if ([credential user] && [users objectForKey:[credential user]]) {
        found = YES;
        if ([entry count] > 2 && [[entry objectAtIndex:2] isEqual:[credential user]])
            [entry replaceObjectAtIndex:2 withObject:@""]; /* no other takes its place */
        [users removeObjectForKey:[credential user]];
        if (![users count])
            [OWN->spaces removeObjectForKey:key];
    }
    pthread_mutex_unlock(&OWN->lock);
    if (found)
        [self tq_changed];
}

@end

@implementation NSURLCredentialStorage (NSURLSessionTaskAdditions)
- (void)getCredentialsForProtectionSpace:(NSURLProtectionSpace *)space task:(NSURLSessionTask *)task completionHandler:(void (^)(NSDictionary<NSString *, NSURLCredential *> *))handler {
    handler([self credentialsForProtectionSpace:space]);
}
- (void)setCredential:(NSURLCredential *)credential forProtectionSpace:(NSURLProtectionSpace *)space task:(NSURLSessionTask *)task {
    [self setCredential:credential forProtectionSpace:space];
}
- (void)removeCredential:(NSURLCredential *)credential forProtectionSpace:(NSURLProtectionSpace *)space options:(NSDictionary *)options task:(NSURLSessionTask *)task {
    [self removeCredential:credential forProtectionSpace:space options:options];
}
- (void)getDefaultCredentialForProtectionSpace:(NSURLProtectionSpace *)space task:(NSURLSessionTask *)task completionHandler:(void (^)(NSURLCredential *))handler {
    handler([self defaultCredentialForProtectionSpace:space]);
}
- (void)setDefaultCredential:(NSURLCredential *)credential forProtectionSpace:(NSURLProtectionSpace *)space task:(NSURLSessionTask *)task {
    [self setDefaultCredential:credential forProtectionSpace:space];
}
@end

/* ---- The question */

@implementation NSURLAuthenticationChallenge

- (instancetype)initWithProtectionSpace:(NSURLProtectionSpace *)space proposedCredential:(NSURLCredential *)credential previousFailureCount:(NSInteger)failures failureResponse:(NSURLResponse *)response error:(NSError *)error sender:(id<NSURLAuthenticationChallengeSender>)sender {
    if ((self = [super init])) {
        _tq_space = [space copy];
        _tq_proposed = [credential copy];
        _tq_failures = failures;
        _tq_response = [response copy];
        _tq_error = [error copy];
        _tq_sender = [sender retain];
    }
    return self;
}
- (instancetype)initWithAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge sender:(id<NSURLAuthenticationChallengeSender>)sender {
    return [self initWithProtectionSpace:[challenge protectionSpace]
                      proposedCredential:[challenge proposedCredential]
                    previousFailureCount:[challenge previousFailureCount]
                         failureResponse:[challenge failureResponse]
                                   error:[challenge error]
                                  sender:sender];
}
- (void)dealloc {
    [_tq_space release];
    [_tq_proposed release];
    [_tq_response release];
    [_tq_error release];
    [_tq_sender release];
    [super dealloc];
}
- (NSURLProtectionSpace *)protectionSpace { return _tq_space; }
- (NSURLCredential *)proposedCredential { return _tq_proposed; }
- (NSInteger)previousFailureCount { return _tq_failures; }
- (NSURLResponse *)failureResponse { return _tq_response; }
- (NSError *)error { return _tq_error; }
- (id<NSURLAuthenticationChallengeSender>)sender { return _tq_sender; }

@end
