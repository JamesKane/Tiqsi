/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSURLCREDENTIALSTORAGE_H
#define FOUNDATION_NSURLCREDENTIALSTORAGE_H

#import <Foundation/NSNotification.h>
#import <Foundation/NSObject.h>

@class NSDictionary<KeyType, ObjectType>, NSString, NSURLCredential, NSURLProtectionSpace, NSURLSessionTask;

/* What is kept ends with the process (docs/lld/url-session.md §10). */
TQ_PUBLIC_CLASS
@interface NSURLCredentialStorage : NSObject {
@private
    void *_tq_storage;
}
@property (class, readonly, retain) NSURLCredentialStorage *sharedCredentialStorage;
- (NSDictionary<NSString *, NSURLCredential *> *)credentialsForProtectionSpace:(NSURLProtectionSpace *)space;
@property (readonly, copy) NSDictionary<NSURLProtectionSpace *, NSDictionary<NSString *, NSURLCredential *> *> *allCredentials;
- (void)setCredential:(NSURLCredential *)credential forProtectionSpace:(NSURLProtectionSpace *)space;
- (void)removeCredential:(NSURLCredential *)credential forProtectionSpace:(NSURLProtectionSpace *)space;
- (void)removeCredential:(NSURLCredential *)credential forProtectionSpace:(NSURLProtectionSpace *)space options:(NSDictionary<NSString *, id> *)options;
- (NSURLCredential *)defaultCredentialForProtectionSpace:(NSURLProtectionSpace *)space;
- (void)setDefaultCredential:(NSURLCredential *)credential forProtectionSpace:(NSURLProtectionSpace *)space;
@end

@interface NSURLCredentialStorage (NSURLSessionTaskAdditions)
- (void)getCredentialsForProtectionSpace:(NSURLProtectionSpace *)protectionSpace task:(NSURLSessionTask *)task completionHandler:(void (^)(NSDictionary<NSString *, NSURLCredential *> *credentials))completionHandler;
- (void)setCredential:(NSURLCredential *)credential forProtectionSpace:(NSURLProtectionSpace *)protectionSpace task:(NSURLSessionTask *)task;
- (void)removeCredential:(NSURLCredential *)credential forProtectionSpace:(NSURLProtectionSpace *)protectionSpace options:(NSDictionary<NSString *, id> *)options task:(NSURLSessionTask *)task;
- (void)getDefaultCredentialForProtectionSpace:(NSURLProtectionSpace *)space task:(NSURLSessionTask *)task completionHandler:(void (^)(NSURLCredential *credential))completionHandler;
- (void)setDefaultCredential:(NSURLCredential *)credential forProtectionSpace:(NSURLProtectionSpace *)protectionSpace task:(NSURLSessionTask *)task;
@end

FOUNDATION_EXPORT NSNotificationName const NSURLCredentialStorageChangedNotification;
FOUNDATION_EXPORT NSString *const NSURLCredentialStorageRemoveSynchronizableCredentials;

#endif
