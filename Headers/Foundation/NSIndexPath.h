/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSINDEXPATH_H
#define FOUNDATION_NSINDEXPATH_H

#import <Foundation/NSObject.h>
#import <Foundation/NSRange.h>

TQ_PUBLIC_CLASS
@interface NSIndexPath : NSObject <NSCopying> {
@private
    NSUInteger *_indexes;
    NSUInteger _length;
}
+ (instancetype)indexPathWithIndex:(NSUInteger)index;
+ (instancetype)indexPathWithIndexes:(const NSUInteger [])indexes length:(NSUInteger)length;
- (instancetype)initWithIndexes:(const NSUInteger [])indexes length:(NSUInteger)length;
- (instancetype)initWithIndex:(NSUInteger)index;
- (NSIndexPath *)indexPathByAddingIndex:(NSUInteger)index;
- (NSIndexPath *)indexPathByRemovingLastIndex;
- (NSUInteger)indexAtPosition:(NSUInteger)position;
@property (readonly) NSUInteger length;
- (void)getIndexes:(NSUInteger *)indexes range:(NSRange)positionRange;
- (void)getIndexes:(NSUInteger *)indexes;
- (NSComparisonResult)compare:(NSIndexPath *)otherObject;
@end

@interface NSIndexPath (NSCoding) <NSSecureCoding>
@end

#endif
