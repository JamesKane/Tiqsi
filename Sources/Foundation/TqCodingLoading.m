/* SPDX-License-Identifier: BSD-2-Clause */
/* The values of URL loading in archives (docs/lld/keyed-archives.md §6). Requests are in NSURLRequest.m. */
#include <float.h>

#include "TqArchive.h"
#include "TqLoading.h"
#include "TqRuntime.h"

#define NOTHING(TEXT)                                                                               \
    do {                                                                                            \
        TqDamaged(coder, TEXT);                                                                     \
        [self release];                                                                             \
        return nil;                                                                                 \
    } while (0)

static NSSet *value_classes(void) {
    return [NSSet setWithObjects:[NSURL class], [NSString class], [NSNumber class], [NSData class], [NSDictionary class], [NSArray class], [NSDate class], nil];
}
static id only(id value, Class class) { return [value isKindOfClass:class] ? value : nil; }

static NSString *part_key(int place) { return [NSString stringWithFormat:@"__nsurlrequest_proto_prop_obj_%d", place]; }
void TqPutPart(NSCoder *coder, int place, id value) {
    if ([coder requiresSecureCoding])
        [coder encodeObject:value forKey:part_key(place)];
    else
        [coder encodeObject:value];
}
id TqTakePart(NSCoder *coder, int place) {
    if ([coder containsValueForKey:part_key(0)])
        return TqDecodeAny(coder, [value_classes() allObjects], part_key(place));
    return [coder tq_decodeNextOfClasses:value_classes()];
}

/* ---- Responses */

@implementation NSURLResponse (NSCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    bool http = [self isKindOfClass:[NSHTTPURLResponse class]];
    int version = 8, kind = http, count = http ? 5 : 7;
    [coder encodeValueOfObjCType:@encode(int) at:&version];
    [coder encodeValueOfObjCType:@encode(int) at:&kind];
    [coder encodeValueOfObjCType:@encode(int) at:&count];
    TqPutPart(coder, 0, _tq_url);
    TqPutPart(coder, 1, [NSNumber numberWithDouble:CFAbsoluteTimeGetCurrent()]);
    TqPutPart(coder, 2, @0);
    if (http) {
        NSHTTPURLResponse *self_http = (NSHTTPURLResponse *)self;
        BOOL last = NO;
        int form = 9;
        TqPutPart(coder, 3, [NSNumber numberWithInteger:self_http->_tq_status]);
        TqPutPart(coder, 4, self_http->_tq_fields);
        [coder encodeValueOfObjCType:@encode(int) at:&form];
        [coder encodeValueOfObjCType:"B" at:&last];
    } else {
        TqPutPart(coder, 3, _tq_type);
        TqPutPart(coder, 4, _tq_encoding);
        TqPutPart(coder, 5, [NSNumber numberWithLongLong:_tq_length]);
        TqPutPart(coder, 6, [NSNumber numberWithDouble:DBL_MAX]);
    }
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    int head[3] = {0};
    for (int i = 0; i < 3; i++)
        [coder decodeValueOfObjCType:@encode(int) at:&head[i] size:sizeof(int)];
    bool http = [self isKindOfClass:[NSHTTPURLResponse class]];
    if (head[1] != (int)http)
        NOTHING(@"a response is of a form that is not known");
    NSURL *url = only(TqTakePart(coder, 0), [NSURL class]);
    TqTakePart(coder, 1); /* when it came */
    TqTakePart(coder, 2);
    if (http) {
        NSNumber *status = only(TqTakePart(coder, 3), [NSNumber class]);
        NSDictionary *fields = only(TqTakePart(coder, 4), [NSDictionary class]);
        NSMutableDictionary *known = [NSMutableDictionary dictionary];
        for (NSString *key in fields) {
            NSString *value = [fields objectForKey:key];
            if ([key isKindOfClass:[NSString class]] && [value isKindOfClass:[NSString class]] && ![key isEqualToString:@"__hhaa__"])
                [known setObject:value forKey:key];
        }
        return [(NSHTTPURLResponse *)self initWithURL:url statusCode:[status integerValue] HTTPVersion:nil headerFields:known]; /* the length is a field */
    }
    NSString *type = only(TqTakePart(coder, 3), [NSString class]), *encoding = only(TqTakePart(coder, 4), [NSString class]);
    NSNumber *length = only(TqTakePart(coder, 5), [NSNumber class]);
    return [self initWithURL:url MIMEType:type expectedContentLength:length ? [length integerValue] : -1 textEncodingName:encoding];
}
@end

@implementation NSCachedURLResponse (NSCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    int version = 12, policy = (int)_tq_policy;
    [coder encodeValueOfObjCType:@encode(int) at:&version];
    [coder encodeValueOfObjCType:@encode(int) at:&policy];
    [coder encodeObject:_tq_response forKey:@"_NSURLResponseType"];
    [coder encodeObject:_tq_data forKey:@"_NSDataType"];
    [coder encodeObject:_tq_info forKey:@"_NSDictionaryType"];
    [coder encodeObject:_tq_data ? @[_tq_data] : nil forKey:@"_CFCachedURLResponseReceiverDataArray"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    int head[2] = {0};
    for (int i = 0; i < 2; i++)
        [coder decodeValueOfObjCType:@encode(int) at:&head[i] size:sizeof(int)];
    NSURLResponse *response = TqDecode(coder, [NSURLResponse class], @"_NSURLResponseType");
    NSData *data = TqDecode(coder, [NSData class], @"_NSDataType");
    id info = TqDecodeAny(coder, [value_classes() allObjects], @"_NSDictionaryType");
    if (!response || head[1] < 0 || head[1] > (int)NSURLCacheStorageNotAllowed)
        NOTHING(@"a kept response is of a form that is not known");
    return [self initWithResponse:response data:data ? data : [NSData data] userInfo:only(info, [NSDictionary class]) storagePolicy:(NSURLCacheStoragePolicy)head[1]];
}
@end

/* ---- Those that are one dictionary */

#define OF_CREDENTIAL @"__nsurlcredential_proto_plist"
#define OF_SPACE @"__nsurlprotectionspace_proto_plist"
static void write_dictionary(NSCoder *coder, NSDictionary *values, NSString *key) {
    if ([coder requiresSecureCoding])
        [coder encodeObject:values forKey:key];
    else
        [coder encodeObject:values];
}
static NSDictionary *read_dictionary(NSCoder *coder, NSString *key) {
    id values = [coder containsValueForKey:key] ? TqDecodeAny(coder, [value_classes() allObjects], key) : [coder tq_decodeNextOfClasses:value_classes()];
    return only(values, [NSDictionary class]);
}
static id member(NSDictionary *values, NSString *key, Class class) { return only([values objectForKey:key], class); }

@implementation NSURLCredential (NSCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    if (_tq_trust || _tq_identity)
        TqRaise(TqInvalidArgument, "a credential with a trust or an identity cannot be encoded");
    NSMutableDictionary *values = [NSMutableDictionary dictionaryWithObjectsAndKeys:@"credential", @"_kind", @3, @"_version", @0, @"credKind",
                                   [NSNumber numberWithInt:(int)_tq_persistence + 1], @"persistence", nil];
    if (_tq_user)
        [values setObject:_tq_user forKey:@"username"];
    if (_tq_password)
        [values setObject:_tq_password forKey:@"password"];
    write_dictionary(coder, values, OF_CREDENTIAL);
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSDictionary *values = read_dictionary(coder, OF_CREDENTIAL);
    NSNumber *kind = member(values, @"credKind", [NSNumber class]), *persistence = member(values, @"persistence", [NSNumber class]);
    if (!values || [kind intValue] || [persistence intValue] < 0 || [persistence intValue] > 4)
        NOTHING(@"a credential is of a form that is not known");
    int lasts = [persistence intValue] ? [persistence intValue] - 1 : 0;
    return [self initWithUser:member(values, @"username", [NSString class]) password:member(values, @"password", [NSString class])
                  persistence:(NSURLCredentialPersistence)lasts];
}
@end

/* By place: the kinds of server and proxy, and the methods. */
@implementation NSURLProtectionSpace (NSCoding)
+ (BOOL)supportsSecureCoding { return YES; }
static NSArray *schemes(void) { return @[@"http", @"https", @"ftp", @"ftps"]; }
static NSArray *proxies(void) { return @[NSURLProtectionSpaceHTTPProxy, NSURLProtectionSpaceHTTPSProxy, NSURLProtectionSpaceFTPProxy, NSURLProtectionSpaceSOCKSProxy]; }
static NSArray *methods(void) {
    return @[NSURLAuthenticationMethodDefault, NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest, NSURLAuthenticationMethodHTMLForm,
             NSURLAuthenticationMethodNTLM, NSURLAuthenticationMethodNegotiate, NSURLAuthenticationMethodClientCertificate, NSURLAuthenticationMethodServerTrust];
}
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSMutableDictionary *values = [NSMutableDictionary dictionaryWithObjectsAndKeys:@"protection_space", @"_kind", @3, @"_version",
                                   [NSNumber numberWithInteger:_tq_port], @"port", nil];
    NSUInteger type = _tq_proxy ? [proxies() indexOfObject:_tq_proxy] : [schemes() indexOfObject:_tq_protocol ? [_tq_protocol lowercaseString] : @""];
    if (type != NSNotFound)
        [values setObject:[NSNumber numberWithUnsignedInteger:type + (_tq_proxy ? 5 : 1)] forKey:@"type"];
    NSUInteger method = [methods() indexOfObject:_tq_method ? _tq_method : NSURLAuthenticationMethodDefault];
    if (method != NSNotFound)
        [values setObject:[NSNumber numberWithUnsignedInteger:method + 1] forKey:@"scheme"];
    if (_tq_host)
        [values setObject:_tq_host forKey:@"host"];
    if (_tq_realm)
        [values setObject:_tq_realm forKey:@"realm"];
    write_dictionary(coder, values, OF_SPACE);
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSDictionary *values = read_dictionary(coder, OF_SPACE);
    int type = [member(values, @"type", [NSNumber class]) intValue], method = [member(values, @"scheme", [NSNumber class]) intValue];
    NSString *host = member(values, @"host", [NSString class]), *realm = member(values, @"realm", [NSString class]);
    if (!values || type < 0 || type > 8 || method < 0 || method > (int)[methods() count])
        NOTHING(@"a protection space is of a form that is not known");
    NSInteger port = [member(values, @"port", [NSNumber class]) integerValue];
    NSString *name = method ? [methods() objectAtIndex:(NSUInteger)method - 1] : nil;
    if (type >= 5)
        return [self initWithProxyHost:host port:port type:[proxies() objectAtIndex:(NSUInteger)type - 5] realm:realm authenticationMethod:name];
    return [self initWithHost:host port:port protocol:type ? [schemes() objectAtIndex:(NSUInteger)type - 1] : nil realm:realm authenticationMethod:name];
}
@end

/* The keys are ours: what Apple's hold is not known. */
@implementation NSURLAuthenticationChallenge (NSCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    [coder encodeObject:_tq_space forKey:@"protectionSpace"];
    [coder encodeObject:_tq_proposed forKey:@"proposedCredential"];
    [coder encodeInteger:_tq_failures forKey:@"previousFailureCount"];
    [coder encodeObject:_tq_response forKey:@"failureResponse"];
    [coder encodeObject:_tq_error forKey:@"error"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSURLProtectionSpace *space = TqDecode(coder, [NSURLProtectionSpace class], @"protectionSpace");
    NSURLCredential *proposed = TqDecode(coder, [NSURLCredential class], @"proposedCredential");
    NSURLResponse *response = TqDecode(coder, [NSURLResponse class], @"failureResponse");
    NSError *error = TqDecode(coder, [NSError class], @"error");
    return [self initWithProtectionSpace:space proposedCredential:proposed previousFailureCount:[coder decodeIntegerForKey:@"previousFailureCount"]
                         failureResponse:response error:error sender:nil];
}
@end

@implementation NSHTTPCookie (NSCoding)
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    [coder encodeObject:_tq_properties];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSDictionary *values = read_dictionary(coder, nil);
    return [self initWithProperties:values ? values : @{}];
}
@end

@implementation NSURLQueryItem (NSCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    [coder encodeObject:_tq_name forKey:@"NS.name"];
    [coder encodeObject:_tq_value forKey:@"NS.value"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSString *name = TqDecode(coder, [NSString class], @"NS.name"), *value = TqDecode(coder, [NSString class], @"NS.value");
    return [self initWithName:name ? name : @"" value:value];
}
@end
