/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSEXCEPTION_H
#define FOUNDATION_NSEXCEPTION_H

#import <Foundation/NSString.h>

@class NSArray<ObjectType>, NSDictionary, NSNumber;

typedef NSString *NSExceptionName;

FOUNDATION_EXPORT NSExceptionName const NSGenericException;
FOUNDATION_EXPORT NSExceptionName const NSRangeException;
FOUNDATION_EXPORT NSExceptionName const NSInvalidArgumentException;
FOUNDATION_EXPORT NSExceptionName const NSMallocException;
FOUNDATION_EXPORT NSExceptionName const NSObjectInaccessibleException;
FOUNDATION_EXPORT NSExceptionName const NSObjectNotAvailableException;
FOUNDATION_EXPORT NSExceptionName const NSDestinationInvalidException;
FOUNDATION_EXPORT NSExceptionName const NSInternalInconsistencyException;
FOUNDATION_EXPORT NSExceptionName const NSParseErrorException;

TQ_PUBLIC_CLASS
__attribute__((objc_exception))
@interface NSException : NSObject <NSCopying>
+ (NSException *)exceptionWithName:(NSExceptionName)name reason:(NSString *)reason userInfo:(NSDictionary *)userInfo;
- (instancetype)initWithName:(NSExceptionName)aName reason:(NSString *)aReason userInfo:(NSDictionary *)aUserInfo;
@property (readonly, copy) NSExceptionName name;
@property (readonly, copy) NSString *reason;
@property (readonly, copy) NSDictionary *userInfo;
@property (readonly, copy) NSArray<NSNumber *> *callStackReturnAddresses;
@property (readonly, copy) NSArray<NSString *> *callStackSymbols;
- (void)raise;
@end

@interface NSException (NSExceptionRaisingConveniences)
+ (void)raise:(NSExceptionName)name format:(NSString *)format, ... __attribute__((format(__NSString__, 2, 3)));
+ (void)raise:(NSExceptionName)name format:(NSString *)format arguments:(va_list)argList __attribute__((format(__NSString__, 2, 0)));
@end

typedef void NSUncaughtExceptionHandler(NSException *exception);
FOUNDATION_EXPORT NSUncaughtExceptionHandler *NSGetUncaughtExceptionHandler(void);
FOUNDATION_EXPORT void NSSetUncaughtExceptionHandler(NSUncaughtExceptionHandler *handler);

FOUNDATION_EXPORT NSString *const NSAssertionHandlerKey;

TQ_PUBLIC_CLASS
@interface NSAssertionHandler : NSObject
@property (class, readonly, retain) NSAssertionHandler *currentHandler;
- (void)handleFailureInMethod:(SEL)selector object:(id)object file:(NSString *)fileName lineNumber:(NSInteger)line description:(NSString *)format, ... __attribute__((format(__NSString__, 5, 6)));
- (void)handleFailureInFunction:(NSString *)functionName file:(NSString *)fileName lineNumber:(NSInteger)line description:(NSString *)format, ... __attribute__((format(__NSString__, 4, 5)));
@end

#ifndef NS_BLOCK_ASSERTIONS
#define NSAssert(CONDITION, ...)                                                                    \
    do {                                                                                            \
        if (__builtin_expect(!(CONDITION), 0))                                                      \
            [[NSAssertionHandler currentHandler] handleFailureInMethod:_cmd object:self file:@__FILE__ \
                                                            lineNumber:__LINE__ description:__VA_ARGS__]; \
    } while (0)
#define NSCAssert(CONDITION, ...)                                                                   \
    do {                                                                                            \
        if (__builtin_expect(!(CONDITION), 0))                                                      \
            [[NSAssertionHandler currentHandler] handleFailureInFunction:[NSString stringWithUTF8String:__func__] \
                                                                    file:@__FILE__                  \
                                                              lineNumber:__LINE__ description:__VA_ARGS__]; \
    } while (0)
#else
#define NSAssert(CONDITION, ...) ((void)0)
#define NSCAssert(CONDITION, ...) ((void)0)
#endif
#define NSAssert1 NSAssert
#define NSAssert2 NSAssert
#define NSAssert3 NSAssert
#define NSAssert4 NSAssert
#define NSAssert5 NSAssert
#define NSCAssert1 NSCAssert
#define NSCAssert2 NSCAssert
#define NSCAssert3 NSCAssert
#define NSCAssert4 NSCAssert
#define NSCAssert5 NSCAssert
#define NSParameterAssert(CONDITION) NSAssert((CONDITION), @"Invalid parameter not satisfying: %@", @#CONDITION)
#define NSCParameterAssert(CONDITION) NSCAssert((CONDITION), @"Invalid parameter not satisfying: %@", @#CONDITION)

@interface NSException (NSCoding) <NSSecureCoding>
@end

#endif
