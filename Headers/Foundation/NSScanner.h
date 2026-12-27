/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSSCANNER_H
#define FOUNDATION_NSSCANNER_H

#import <Foundation/NSObject.h>

@class NSCharacterSet, NSString;

TQ_PUBLIC_CLASS
@interface NSScanner : NSObject <NSCopying> {
@private
    NSString *_tq_string;
    NSCharacterSet *_tq_skipped;
    id _tq_locale;
    NSUInteger _tq_place;
    BOOL _tq_exact;
}
- (instancetype)initWithString:(NSString *)string;
@property (readonly, copy) NSString *string;
@property NSUInteger scanLocation;
@property (copy) NSCharacterSet *charactersToBeSkipped;
@property BOOL caseSensitive;
@property (retain) id locale;
@end

@interface NSScanner (NSExtendedScanner)
+ (instancetype)scannerWithString:(NSString *)string;
+ (id)localizedScannerWithString:(NSString *)string;
@property (getter=isAtEnd, readonly) BOOL atEnd;
/* Each has read nothing if it answers NO. A result may be NULL. */
- (BOOL)scanInt:(int *)result;
- (BOOL)scanInteger:(NSInteger *)result;
- (BOOL)scanLongLong:(long long *)result;
- (BOOL)scanUnsignedLongLong:(unsigned long long *)result;
- (BOOL)scanFloat:(float *)result;
- (BOOL)scanDouble:(double *)result;
- (BOOL)scanHexInt:(unsigned *)result;
- (BOOL)scanHexLongLong:(unsigned long long *)result;
- (BOOL)scanHexFloat:(float *)result;
- (BOOL)scanHexDouble:(double *)result;
- (BOOL)scanString:(NSString *)string intoString:(NSString **)result;
- (BOOL)scanCharactersFromSet:(NSCharacterSet *)set intoString:(NSString **)result;
- (BOOL)scanUpToString:(NSString *)string intoString:(NSString **)result;
- (BOOL)scanUpToCharactersFromSet:(NSCharacterSet *)set intoString:(NSString **)result;
@end

#endif
