/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSURLCOMPONENTS_H
#define FOUNDATION_NSURLCOMPONENTS_H

#import <Foundation/NSObject.h>
#import <Foundation/NSRange.h>

@class NSArray<ObjectType>, NSNumber, NSString, NSURL;

TQ_PUBLIC_CLASS
@interface NSURLQueryItem : NSObject <NSCopying> {
@private
    NSString *_tq_name, *_tq_value;
}
- (instancetype)initWithName:(NSString *)name value:(NSString *)value;
+ (instancetype)queryItemWithName:(NSString *)name value:(NSString *)value;
@property (readonly) NSString *name;
@property (readonly) NSString *value;
@end

TQ_PUBLIC_CLASS
@interface NSURLComponents : NSObject <NSCopying> {
@private
    NSString *_tq_parts[8]; /* escaped */
}
- (instancetype)init;
- (instancetype)initWithURL:(NSURL *)url resolvingAgainstBaseURL:(BOOL)resolve;
+ (instancetype)componentsWithURL:(NSURL *)url resolvingAgainstBaseURL:(BOOL)resolve;
- (instancetype)initWithString:(NSString *)URLString;
+ (instancetype)componentsWithString:(NSString *)URLString;
- (instancetype)initWithString:(NSString *)URLString encodingInvalidCharacters:(BOOL)encodingInvalidCharacters;
+ (instancetype)componentsWithString:(NSString *)URLString encodingInvalidCharacters:(BOOL)encodingInvalidCharacters;
@property (readonly, copy) NSURL *URL;
- (NSURL *)URLRelativeToURL:(NSURL *)baseURL;
@property (readonly, copy) NSString *string;

@property (copy) NSString *scheme;
@property (copy) NSString *user;
@property (copy) NSString *password;
@property (copy) NSString *host;
@property (copy) NSNumber *port;
@property (copy) NSString *path;
@property (copy) NSString *query;
@property (copy) NSString *fragment;
@property (copy) NSString *percentEncodedUser;
@property (copy) NSString *percentEncodedPassword;
@property (copy) NSString *percentEncodedHost;
@property (copy) NSString *encodedHost;
@property (copy) NSString *percentEncodedPath;
@property (copy) NSString *percentEncodedQuery;
@property (copy) NSString *percentEncodedFragment;
@property (copy) NSArray<NSURLQueryItem *> *queryItems;
@property (copy) NSArray<NSURLQueryItem *> *percentEncodedQueryItems;

@property (readonly) NSRange rangeOfScheme;
@property (readonly) NSRange rangeOfUser;
@property (readonly) NSRange rangeOfPassword;
@property (readonly) NSRange rangeOfHost;
@property (readonly) NSRange rangeOfPort;
@property (readonly) NSRange rangeOfPath;
@property (readonly) NSRange rangeOfQuery;
@property (readonly) NSRange rangeOfFragment;
@end

@interface NSURLQueryItem (NSCoding) <NSSecureCoding>
@end

#endif
