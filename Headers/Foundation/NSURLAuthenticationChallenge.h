/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSURLAUTHENTICATIONCHALLENGE_H
#define FOUNDATION_NSURLAUTHENTICATIONCHALLENGE_H

#import <Foundation/NSObject.h>

@class NSError, NSURLAuthenticationChallenge, NSURLCredential, NSURLProtectionSpace, NSURLResponse;

@protocol NSURLAuthenticationChallengeSender <NSObject>
- (void)useCredential:(NSURLCredential *)credential forAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge;
- (void)continueWithoutCredentialForAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge;
- (void)cancelAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge;
@optional
- (void)performDefaultHandlingForAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge;
- (void)rejectProtectionSpaceAndContinueWithChallenge:(NSURLAuthenticationChallenge *)challenge;
@end

TQ_PUBLIC_CLASS
@interface NSURLAuthenticationChallenge : NSObject {
@private
    NSURLProtectionSpace *_tq_space;
    NSURLCredential *_tq_proposed;
    NSInteger _tq_failures;
    NSURLResponse *_tq_response;
    NSError *_tq_error;
    id<NSURLAuthenticationChallengeSender> _tq_sender;
}
- (instancetype)initWithProtectionSpace:(NSURLProtectionSpace *)space proposedCredential:(NSURLCredential *)credential previousFailureCount:(NSInteger)previousFailureCount failureResponse:(NSURLResponse *)response error:(NSError *)error sender:(id<NSURLAuthenticationChallengeSender>)sender;
- (instancetype)initWithAuthenticationChallenge:(NSURLAuthenticationChallenge *)challenge sender:(id<NSURLAuthenticationChallengeSender>)sender;
@property (readonly, copy) NSURLProtectionSpace *protectionSpace;
@property (readonly, copy) NSURLCredential *proposedCredential;
@property (readonly) NSInteger previousFailureCount;
@property (readonly, copy) NSURLResponse *failureResponse;
@property (readonly, copy) NSError *error;
@property (readonly, retain) id<NSURLAuthenticationChallengeSender> sender;
@end

@interface NSURLAuthenticationChallenge (NSCoding) <NSSecureCoding>
@end

#endif
