/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSRANGE_H
#define FOUNDATION_NSRANGE_H

#import <Foundation/NSValue.h>

typedef struct _NSRange {
    NSUInteger location;
    NSUInteger length;
} NSRange;

typedef NSRange *NSRangePointer;

static inline NSRange NSMakeRange(NSUInteger loc, NSUInteger len) {
    return (NSRange){loc, len};
}

static inline NSUInteger NSMaxRange(NSRange range) {
    return range.location + range.length;
}

static inline BOOL NSLocationInRange(NSUInteger loc, NSRange range) {
    return loc >= range.location && loc - range.location < range.length;
}

static inline BOOL NSEqualRanges(NSRange range1, NSRange range2) {
    return range1.location == range2.location && range1.length == range2.length;
}

@class NSString;
FOUNDATION_EXPORT NSRange NSUnionRange(NSRange range1, NSRange range2);
FOUNDATION_EXPORT NSRange NSIntersectionRange(NSRange range1, NSRange range2);
FOUNDATION_EXPORT NSString *NSStringFromRange(NSRange range);
FOUNDATION_EXPORT NSRange NSRangeFromString(NSString *aString);

@interface NSValue (NSValueRangeExtensions)
+ (NSValue *)valueWithRange:(NSRange)range;
@property (readonly) NSRange rangeValue;
@end

#endif
