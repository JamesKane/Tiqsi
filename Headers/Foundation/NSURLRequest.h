/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSURLREQUEST_H
#define FOUNDATION_NSURLREQUEST_H

#import <Foundation/NSDate.h>
#import <Foundation/NSObject.h>

@class NSData, NSDictionary<KeyType, ObjectType>, NSInputStream, NSMutableDictionary<KeyType, ObjectType>, NSString, NSURL;

typedef NS_ENUM(NSUInteger, NSURLRequestCachePolicy) {
    NSURLRequestUseProtocolCachePolicy = 0,
    NSURLRequestReloadIgnoringLocalCacheData = 1,
    NSURLRequestReloadIgnoringLocalAndRemoteCacheData = 4,
    NSURLRequestReloadIgnoringCacheData = NSURLRequestReloadIgnoringLocalCacheData,
    NSURLRequestReturnCacheDataElseLoad = 2,
    NSURLRequestReturnCacheDataDontLoad = 3,
    NSURLRequestReloadRevalidatingCacheData = 5
};
typedef NS_ENUM(NSUInteger, NSURLRequestNetworkServiceType) {
    NSURLNetworkServiceTypeDefault = 0,
    NSURLNetworkServiceTypeVoIP = 1,
    NSURLNetworkServiceTypeVideo = 2,
    NSURLNetworkServiceTypeBackground = 3,
    NSURLNetworkServiceTypeVoice = 4,
    NSURLNetworkServiceTypeResponsiveData = 6,
    NSURLNetworkServiceTypeAVStreaming = 8,
    NSURLNetworkServiceTypeResponsiveAV = 9,
    NSURLNetworkServiceTypeCallSignaling = 11
};
typedef NS_ENUM(NSUInteger, NSURLRequestAttribution) {
    NSURLRequestAttributionDeveloper = 0,
    NSURLRequestAttributionUser = 1
};

TQ_PUBLIC_CLASS
@interface NSURLRequest : NSObject <NSCopying, NSMutableCopying> {
@package
    struct TqRequest *_tq_request;
}
+ (instancetype)requestWithURL:(NSURL *)URL;
+ (instancetype)requestWithURL:(NSURL *)URL cachePolicy:(NSURLRequestCachePolicy)cachePolicy timeoutInterval:(NSTimeInterval)timeoutInterval;
- (instancetype)initWithURL:(NSURL *)URL;
- (instancetype)initWithURL:(NSURL *)URL cachePolicy:(NSURLRequestCachePolicy)cachePolicy timeoutInterval:(NSTimeInterval)timeoutInterval;
@property (readonly, copy) NSURL *URL;
@property (readonly) NSURLRequestCachePolicy cachePolicy;
@property (readonly) NSTimeInterval timeoutInterval;
@property (readonly, copy) NSURL *mainDocumentURL;
@property (readonly) NSURLRequestNetworkServiceType networkServiceType;
@property (readonly) BOOL allowsCellularAccess;
@property (readonly) BOOL allowsExpensiveNetworkAccess;
@property (readonly) BOOL allowsConstrainedNetworkAccess;
@property (readonly) BOOL assumesHTTP3Capable;
@property (readonly) NSURLRequestAttribution attribution;
@property (readonly) BOOL requiresDNSSECValidation;
@end

TQ_PUBLIC_CLASS
@interface NSMutableURLRequest : NSURLRequest
@property (copy) NSURL *URL;
@property NSURLRequestCachePolicy cachePolicy;
@property NSTimeInterval timeoutInterval;
@property (copy) NSURL *mainDocumentURL;
@property NSURLRequestNetworkServiceType networkServiceType;
@property BOOL allowsCellularAccess;
@property BOOL allowsExpensiveNetworkAccess;
@property BOOL allowsConstrainedNetworkAccess;
@property BOOL assumesHTTP3Capable;
@property NSURLRequestAttribution attribution;
@property BOOL requiresDNSSECValidation;
@end

@interface NSURLRequest (NSHTTPURLRequest)
@property (readonly, copy) NSString *HTTPMethod;
@property (readonly, copy) NSDictionary<NSString *, NSString *> *allHTTPHeaderFields;
- (NSString *)valueForHTTPHeaderField:(NSString *)field;
@property (readonly, copy) NSData *HTTPBody;
@property (readonly, retain) NSInputStream *HTTPBodyStream;
@property (readonly) BOOL HTTPShouldHandleCookies;
@property (readonly) BOOL HTTPShouldUsePipelining;
@end

@interface NSMutableURLRequest (NSMutableHTTPURLRequest)
@property (copy) NSString *HTTPMethod;
/* Sets each of these fields, and leaves the others. */
@property (copy) NSDictionary<NSString *, NSString *> *allHTTPHeaderFields;
- (void)setValue:(NSString *)value forHTTPHeaderField:(NSString *)field;
- (void)addValue:(NSString *)value forHTTPHeaderField:(NSString *)field;
@property (copy) NSData *HTTPBody;
@property (retain) NSInputStream *HTTPBodyStream;
@property BOOL HTTPShouldHandleCookies;
@property BOOL HTTPShouldUsePipelining;
@end

@interface NSURLRequest (NSCoding) <NSSecureCoding>
@end

#endif
