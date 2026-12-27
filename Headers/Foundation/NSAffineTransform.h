/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSAFFINETRANSFORM_H
#define FOUNDATION_NSAFFINETRANSFORM_H

#import <Foundation/NSGeometry.h>
#import <Foundation/NSObject.h>

typedef struct {
    CGFloat m11, m12, m21, m22;
    CGFloat tX, tY;
} NSAffineTransformStruct;

TQ_PUBLIC_CLASS
@interface NSAffineTransform : NSObject <NSCopying, NSSecureCoding> {
  @package
    NSAffineTransformStruct _transformStruct;
}
+ (NSAffineTransform *)transform;
- (instancetype)initWithTransform:(NSAffineTransform *)transform;
- (instancetype)init;
- (void)translateXBy:(CGFloat)deltaX yBy:(CGFloat)deltaY;
- (void)rotateByDegrees:(CGFloat)angle;
- (void)rotateByRadians:(CGFloat)angle;
- (void)scaleBy:(CGFloat)scale;
- (void)scaleXBy:(CGFloat)scaleX yBy:(CGFloat)scaleY;
- (void)invert;
- (void)appendTransform:(NSAffineTransform *)transform;
- (void)prependTransform:(NSAffineTransform *)transform;
- (NSPoint)transformPoint:(NSPoint)aPoint;
- (NSSize)transformSize:(NSSize)aSize;
@property NSAffineTransformStruct transformStruct;
@end

#endif
