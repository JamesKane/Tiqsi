/* SPDX-License-Identifier: BSD-2-Clause */
/* What scripting adds to every object, and programs use without a script. */
#import <Foundation/NSObjectScripting.h>
#import <Foundation/NSString.h>

@interface NSObject (TqComparable)
- (NSComparisonResult)compare:(id)other;
@end

@implementation NSObject (NSClassName)
- (NSString *)className { return NSStringFromClass([self class]); }
@end

@implementation NSObject (NSComparisonMethods)
- (BOOL)isEqualTo:(id)object { return [self isEqual:object]; }
- (BOOL)isNotEqualTo:(id)object { return ![self isEqual:object]; }
- (BOOL)isLessThan:(id)object { return [self compare:object] == NSOrderedAscending; }
- (BOOL)isLessThanOrEqualTo:(id)object { return [self compare:object] != NSOrderedDescending; }
- (BOOL)isGreaterThan:(id)object { return [self compare:object] == NSOrderedDescending; }
- (BOOL)isGreaterThanOrEqualTo:(id)object { return [self compare:object] != NSOrderedAscending; }
@end
