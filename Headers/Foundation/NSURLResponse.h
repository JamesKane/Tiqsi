/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSURLRESPONSE_H
#define FOUNDATION_NSURLRESPONSE_H

#import <Foundation/NSObject.h>

@class NSDictionary<KeyType, ObjectType>, NSString, NSURL;

#define NSURLResponseUnknownLength ((long long)-1)

TQ_PUBLIC_CLASS
@interface NSURLResponse : NSObject <NSCopying> {
@package
    NSURL *_tq_url;
    NSString *_tq_type, *_tq_encoding;
    long long _tq_length;
}
- (instancetype)initWithURL:(NSURL *)URL MIMEType:(NSString *)MIMEType expectedContentLength:(NSInteger)length textEncodingName:(NSString *)name;
@property (readonly, copy) NSURL *URL;
@property (readonly, copy) NSString *MIMEType;
@property (readonly) long long expectedContentLength;
@property (readonly, copy) NSString *textEncodingName;
@property (readonly, copy) NSString *suggestedFilename;
@end

TQ_PUBLIC_CLASS
@interface NSHTTPURLResponse : NSURLResponse {
@package
    NSInteger _tq_status;
    NSDictionary *_tq_fields;
}
- (instancetype)initWithURL:(NSURL *)url statusCode:(NSInteger)statusCode HTTPVersion:(NSString *)HTTPVersion headerFields:(NSDictionary<NSString *, NSString *> *)headerFields;
@property (readonly) NSInteger statusCode;
@property (readonly, copy) NSDictionary *allHeaderFields;
- (NSString *)valueForHTTPHeaderField:(NSString *)field;
+ (NSString *)localizedStringForStatusCode:(NSInteger)statusCode;
@end

@interface NSURLResponse (NSCoding) <NSSecureCoding>
@end

#endif
