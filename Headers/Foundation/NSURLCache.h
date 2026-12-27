/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSURLCACHE_H
#define FOUNDATION_NSURLCACHE_H

#import <Foundation/NSDate.h>
#import <Foundation/NSObject.h>

@class NSCachedURLResponse, NSData, NSDictionary<KeyType, ObjectType>, NSString, NSURL, NSURLRequest, NSURLResponse, NSURLSessionDataTask;

typedef NS_ENUM(NSUInteger, NSURLCacheStoragePolicy) {
    NSURLCacheStorageAllowed,
    NSURLCacheStorageAllowedInMemoryOnly,
    NSURLCacheStorageNotAllowed
};

TQ_PUBLIC_CLASS
@interface NSCachedURLResponse : NSObject <NSCopying> {
@package
    NSURLResponse *_tq_response;
    NSData *_tq_data;
    NSDictionary *_tq_info;
    NSURLCacheStoragePolicy _tq_policy;
    double _tq_time;
}
- (instancetype)initWithResponse:(NSURLResponse *)response data:(NSData *)data;
- (instancetype)initWithResponse:(NSURLResponse *)response data:(NSData *)data userInfo:(NSDictionary *)userInfo storagePolicy:(NSURLCacheStoragePolicy)storagePolicy;
@property (readonly, copy) NSURLResponse *response;
@property (readonly, copy) NSData *data;
@property (readonly, copy) NSDictionary *userInfo;
@property (readonly) NSURLCacheStoragePolicy storagePolicy;
@end

/* In memory: what is kept ends with the process (docs/lld/url-session.md §6). */
TQ_PUBLIC_CLASS
@interface NSURLCache : NSObject {
@private
    void *_tq_cache;
}
@property (class, retain) NSURLCache *sharedURLCache;
- (instancetype)initWithMemoryCapacity:(NSUInteger)memoryCapacity diskCapacity:(NSUInteger)diskCapacity diskPath:(NSString *)path;
- (instancetype)initWithMemoryCapacity:(NSUInteger)memoryCapacity diskCapacity:(NSUInteger)diskCapacity directoryURL:(NSURL *)directoryURL;
- (NSCachedURLResponse *)cachedResponseForRequest:(NSURLRequest *)request;
- (void)storeCachedResponse:(NSCachedURLResponse *)cachedResponse forRequest:(NSURLRequest *)request;
- (void)removeCachedResponseForRequest:(NSURLRequest *)request;
- (void)removeAllCachedResponses;
- (void)removeCachedResponsesSinceDate:(NSDate *)date;
@property NSUInteger memoryCapacity;
@property NSUInteger diskCapacity;
@property (readonly) NSUInteger currentMemoryUsage;
@property (readonly) NSUInteger currentDiskUsage;
@end

@interface NSURLCache (NSURLSessionTaskAdditions)
- (void)storeCachedResponse:(NSCachedURLResponse *)cachedResponse forDataTask:(NSURLSessionDataTask *)dataTask;
- (void)getCachedResponseForDataTask:(NSURLSessionDataTask *)dataTask completionHandler:(void (^)(NSCachedURLResponse *cachedResponse))completionHandler;
- (void)removeCachedResponseForDataTask:(NSURLSessionDataTask *)dataTask;
@end

@interface NSCachedURLResponse (NSCoding) <NSSecureCoding>
@end

#endif
