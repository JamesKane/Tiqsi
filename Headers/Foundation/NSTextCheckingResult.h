/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSTEXTCHECKINGRESULT_H
#define FOUNDATION_NSTEXTCHECKINGRESULT_H

#import <Foundation/NSObject.h>
#import <Foundation/NSRange.h>

@class NSRegularExpression, NSString;

typedef NS_OPTIONS(uint64_t, NSTextCheckingType) {
    NSTextCheckingTypeOrthography = 1ULL << 0,
    NSTextCheckingTypeSpelling = 1ULL << 1,
    NSTextCheckingTypeGrammar = 1ULL << 2,
    NSTextCheckingTypeDate = 1ULL << 3,
    NSTextCheckingTypeAddress = 1ULL << 4,
    NSTextCheckingTypeLink = 1ULL << 5,
    NSTextCheckingTypeQuote = 1ULL << 6,
    NSTextCheckingTypeDash = 1ULL << 7,
    NSTextCheckingTypeReplacement = 1ULL << 8,
    NSTextCheckingTypeCorrection = 1ULL << 9,
    NSTextCheckingTypeRegularExpression = 1ULL << 10,
    NSTextCheckingTypePhoneNumber = 1ULL << 11,
    NSTextCheckingTypeTransitInformation = 1ULL << 12
};

/* What a search found. Only those of regular expressions are made here. */
TQ_PUBLIC_CLASS
@interface NSTextCheckingResult : NSObject <NSCopying>
@property (readonly) NSTextCheckingType resultType;
@property (readonly) NSRange range;
@end

@interface NSTextCheckingResult (NSTextCheckingResultOptional)
@property (readonly, copy) NSRegularExpression *regularExpression;
@property (readonly) NSUInteger numberOfRanges;
- (NSRange)rangeAtIndex:(NSUInteger)idx;
- (NSRange)rangeWithName:(NSString *)name;
- (NSTextCheckingResult *)resultByAdjustingRangesWithOffset:(NSInteger)offset;
@end

@interface NSTextCheckingResult (NSTextCheckingResultCreation)
+ (NSTextCheckingResult *)regularExpressionCheckingResultWithRanges:(NSRangePointer)ranges count:(NSUInteger)count
                                                  regularExpression:(NSRegularExpression *)regularExpression;
@end

@interface NSTextCheckingResult (NSCoding) <NSSecureCoding>
@end

#endif
