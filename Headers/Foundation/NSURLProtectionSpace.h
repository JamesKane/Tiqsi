/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSURLPROTECTIONSPACE_H
#define FOUNDATION_NSURLPROTECTIONSPACE_H

#import <Foundation/NSObject.h>
#import <Foundation/NSURLCredential.h>

@class NSArray<ObjectType>, NSData, NSString;

FOUNDATION_EXPORT NSString *const NSURLProtectionSpaceHTTP;
FOUNDATION_EXPORT NSString *const NSURLProtectionSpaceHTTPS;
FOUNDATION_EXPORT NSString *const NSURLProtectionSpaceFTP;
FOUNDATION_EXPORT NSString *const NSURLProtectionSpaceHTTPProxy;
FOUNDATION_EXPORT NSString *const NSURLProtectionSpaceHTTPSProxy;
FOUNDATION_EXPORT NSString *const NSURLProtectionSpaceFTPProxy;
FOUNDATION_EXPORT NSString *const NSURLProtectionSpaceSOCKSProxy;
FOUNDATION_EXPORT NSString *const NSURLAuthenticationMethodDefault;
FOUNDATION_EXPORT NSString *const NSURLAuthenticationMethodHTTPBasic;
FOUNDATION_EXPORT NSString *const NSURLAuthenticationMethodHTTPDigest;
FOUNDATION_EXPORT NSString *const NSURLAuthenticationMethodHTMLForm;
FOUNDATION_EXPORT NSString *const NSURLAuthenticationMethodNTLM;
FOUNDATION_EXPORT NSString *const NSURLAuthenticationMethodNegotiate;
FOUNDATION_EXPORT NSString *const NSURLAuthenticationMethodClientCertificate;
FOUNDATION_EXPORT NSString *const NSURLAuthenticationMethodServerTrust;

TQ_PUBLIC_CLASS
@interface NSURLProtectionSpace : NSObject <NSCopying> {
@package
    NSString *_tq_host, *_tq_protocol, *_tq_realm, *_tq_method, *_tq_proxy;
    NSInteger _tq_port;
    const void *_tq_trust;
}
- (instancetype)initWithHost:(NSString *)host port:(NSInteger)port protocol:(NSString *)protocol realm:(NSString *)realm authenticationMethod:(NSString *)authenticationMethod;
- (instancetype)initWithProxyHost:(NSString *)host port:(NSInteger)port type:(NSString *)type realm:(NSString *)realm authenticationMethod:(NSString *)authenticationMethod;
@property (readonly, copy) NSString *realm;
@property (readonly) BOOL receivesCredentialSecurely;
@property (readonly) BOOL isProxy;
@property (readonly, copy) NSString *host;
@property (readonly) NSInteger port;
@property (readonly, copy) NSString *proxyType;
@property (readonly, copy) NSString *protocol;
@property (readonly, copy) NSString *authenticationMethod;
@end

@interface NSURLProtectionSpace (NSClientCertificateSpace)
@property (readonly, copy) NSArray<NSData *> *distinguishedNames;
@end

@interface NSURLProtectionSpace (NSServerTrustValidationSpace)
/* An object of ours, whose certificates TqServerTrustCopyCertificates gives. */
@property (readonly) SecTrustRef serverTrust;
@end

@interface NSURLProtectionSpace (NSCoding) <NSSecureCoding>
@end

#endif
