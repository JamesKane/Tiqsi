/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef TQ_NSOBJECTSCRIPTING_H
#define TQ_NSOBJECTSCRIPTING_H

#import <Foundation/NSObject.h>

@class NSString;

@interface NSObject (NSClassName)
@property (readonly, copy) NSString *className;
@end

@interface NSObject (NSComparisonMethods)
- (BOOL)isEqualTo:(id)object;
- (BOOL)isNotEqualTo:(id)object;
- (BOOL)isLessThan:(id)object;
- (BOOL)isLessThanOrEqualTo:(id)object;
- (BOOL)isGreaterThan:(id)object;
- (BOOL)isGreaterThanOrEqualTo:(id)object;
@end

#endif
