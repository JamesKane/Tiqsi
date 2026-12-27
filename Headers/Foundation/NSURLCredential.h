/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSURLCREDENTIAL_H
#define FOUNDATION_NSURLCREDENTIAL_H

#import <Foundation/NSObject.h>

@class NSArray<ObjectType>, NSString;

/* Security's, which is not part of Foundation. */
typedef struct __SecIdentity *SecIdentityRef;
typedef struct __SecTrust *SecTrustRef;

typedef NS_ENUM(NSUInteger, NSURLCredentialPersistence) {
    NSURLCredentialPersistenceNone,
    NSURLCredentialPersistenceForSession,
    NSURLCredentialPersistencePermanent,
    NSURLCredentialPersistenceSynchronizable
};

TQ_PUBLIC_CLASS
@interface NSURLCredential : NSObject <NSCopying> {
@private
    NSString *_tq_user, *_tq_password;
    NSArray *_tq_certificates;
    const void *_tq_identity, *_tq_trust;
    NSURLCredentialPersistence _tq_persistence;
}
@property (readonly) NSURLCredentialPersistence persistence;
@end

@interface NSURLCredential (NSInternetPassword)
- (instancetype)initWithUser:(NSString *)user password:(NSString *)password persistence:(NSURLCredentialPersistence)persistence;
+ (NSURLCredential *)credentialWithUser:(NSString *)user password:(NSString *)password persistence:(NSURLCredentialPersistence)persistence;
@property (readonly, copy) NSString *user;
@property (readonly, copy) NSString *password;
@property (readonly) BOOL hasPassword;
@end

@interface NSURLCredential (NSClientCertificate)
- (instancetype)initWithIdentity:(SecIdentityRef)identity certificates:(NSArray *)certArray persistence:(NSURLCredentialPersistence)persistence;
+ (NSURLCredential *)credentialWithIdentity:(SecIdentityRef)identity certificates:(NSArray *)certArray persistence:(NSURLCredentialPersistence)persistence;
@property (readonly) SecIdentityRef identity;
@property (readonly, copy) NSArray *certificates;
@end

@interface NSURLCredential (NSServerTrust)
- (instancetype)initWithTrust:(SecTrustRef)trust;
+ (NSURLCredential *)credentialForTrust:(SecTrustRef)trust;
@end

@interface NSURLCredential (NSCoding) <NSSecureCoding>
@end

#endif
