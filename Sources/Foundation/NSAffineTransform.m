/* SPDX-License-Identifier: BSD-2-Clause */
/* A matrix of two by three, for points as rows (docs/lld/formatters.md §8). */
#import <Foundation/Foundation.h>

#include <math.h>
#include <string.h>

#include "TqArchive.h"

/* First a, then b. */
static NSAffineTransformStruct product(NSAffineTransformStruct a, NSAffineTransformStruct b) {
    return (NSAffineTransformStruct){a.m11 * b.m11 + a.m12 * b.m21,         a.m11 * b.m12 + a.m12 * b.m22,        a.m21 * b.m11 + a.m22 * b.m21,
                                     a.m21 * b.m12 + a.m22 * b.m22,         a.tX * b.m11 + a.tY * b.m21 + b.tX,   a.tX * b.m12 + a.tY * b.m22 + b.tY};
}
static const NSAffineTransformStruct same = {1, 0, 0, 1, 0, 0};

@implementation NSAffineTransform

+ (NSAffineTransform *)transform { return [[[self alloc] init] autorelease]; }
- (instancetype)init {
    if ((self = [super init]))
        _transformStruct = same;
    return self;
}
- (instancetype)initWithTransform:(NSAffineTransform *)transform {
    if ((self = [self init]) && transform)
        _transformStruct = [transform transformStruct];
    return self;
}
- (id)copyWithZone:(NSZone *)zone { return [[[self class] allocWithZone:zone] initWithTransform:self]; }
- (BOOL)isEqual:(id)other {
    if (![other isKindOfClass:[NSAffineTransform class]])
        return NO;
    NSAffineTransformStruct a = _transformStruct, b = [other transformStruct];
    return a.m11 == b.m11 && a.m12 == b.m12 && a.m21 == b.m21 && a.m22 == b.m22 && a.tX == b.tX && a.tY == b.tY;
}
- (NSUInteger)hash { return (NSUInteger)(long)fmod(_transformStruct.m11 * 31 + _transformStruct.m22 * 17 + _transformStruct.tX + _transformStruct.tY * 7, 1e9); }

- (NSAffineTransformStruct)transformStruct { return _transformStruct; }
- (void)setTransformStruct:(NSAffineTransformStruct)transform { _transformStruct = transform; }

#define BEFORE(...) _transformStruct = product((NSAffineTransformStruct){__VA_ARGS__}, _transformStruct)
- (void)translateXBy:(CGFloat)x yBy:(CGFloat)y { BEFORE(1, 0, 0, 1, x, y); }
- (void)rotateByRadians:(CGFloat)angle { BEFORE(cos(angle), sin(angle), -sin(angle), cos(angle), 0, 0); }
- (void)rotateByDegrees:(CGFloat)angle { [self rotateByRadians:angle * M_PI / 180]; }
- (void)scaleBy:(CGFloat)scale { BEFORE(scale, 0, 0, scale, 0, 0); }
- (void)scaleXBy:(CGFloat)x yBy:(CGFloat)y { BEFORE(x, 0, 0, y, 0, 0); }
- (void)appendTransform:(NSAffineTransform *)transform {
    if (transform)
        _transformStruct = product(_transformStruct, [transform transformStruct]);
}
- (void)prependTransform:(NSAffineTransform *)transform {
    if (transform)
        _transformStruct = product([transform transformStruct], _transformStruct);
}
- (void)invert {
    NSAffineTransformStruct t = _transformStruct;
    CGFloat size = t.m11 * t.m22 - t.m12 * t.m21;
    if (size == 0 || !isfinite(size))
        TqRaise((CFStringRef)NSGenericException, "the transform has no inverse");
    _transformStruct = (NSAffineTransformStruct){t.m22 / size,  -t.m12 / size, -t.m21 / size, t.m11 / size, (t.m21 * t.tY - t.m22 * t.tX) / size,
                                                 (t.m12 * t.tX - t.m11 * t.tY) / size};
}

- (NSPoint)transformPoint:(NSPoint)point {
    NSAffineTransformStruct t = _transformStruct;
    return NSMakePoint(point.x * t.m11 + point.y * t.m21 + t.tX, point.x * t.m12 + point.y * t.m22 + t.tY);
}
- (NSSize)transformSize:(NSSize)size {
    NSAffineTransformStruct t = _transformStruct;
    return NSMakeSize(size.width * t.m11 + size.height * t.m21, size.width * t.m12 + size.height * t.m22);
}

/* Six floats, the most significant byte first. */
+ (BOOL)supportsSecureCoding { return YES; }
/* Numbers of four bytes, the greatest first: nothing for what changes nothing, 1 and the move, 2 and the scales, the scales and the move, or all six
   (docs/lld/formatters.md §8). */
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSAffineTransformStruct t = _transformStruct;
    bool turned = t.m12 != 0 || t.m21 != 0, scaled = t.m11 != 1 || t.m22 != 1, moved = t.tX != 0 || t.tY != 0;
    if (!turned && !scaled && !moved)
        return;
    CGFloat all[6] = {t.m11, t.m12, t.m21, t.m22, t.tX, t.tY}, both[4] = {t.m11, t.m22, t.tX, t.tY};
    const CGFloat *parts = turned ? all : scaled ? both : both + 2;
    int count = turned ? 6 : scaled && moved ? 4 : 2;
    uint8_t bytes[24];
    size_t used = 0;
    if (count == 2)
        bytes[used++] = scaled ? 2 : 1;
    for (int i = 0; i < count; i++) {
        float part = (float)parts[i];
        uint32_t bits;
        memcpy(&bits, &part, 4);
        for (int k = 0; k < 4; k++)
            bytes[used++] = (uint8_t)(bits >> (24 - 8 * k));
    }
    [coder encodeBytes:bytes length:used forKey:@"NSTransformStruct"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    if (!(self = [self init]))
        return nil;
    NSUInteger length = 0;
    const uint8_t *bytes = [coder decodeBytesForKey:@"NSTransformStruct" returnedLength:&length];
    if (!length)
        return self;
    bool one_kind = length == 9 && (bytes[0] == 1 || bytes[0] == 2);
    if (!one_kind && length != 16 && length != 24) {
        [self release];
        return TqDamaged(coder, @"a transform is of no known length");
    }
    CGFloat parts[6];
    for (NSUInteger i = 0; i < length / 4; i++) {
        uint32_t bits = 0;
        for (NSUInteger k = 0; k < 4; k++)
            bits = bits << 8 | bytes[one_kind + i * 4 + k];
        float part;
        memcpy(&part, &bits, 4);
        parts[i] = part;
    }
    NSAffineTransformStruct t = {1, 0, 0, 1, 0, 0};
    if (length == 24)
        t = (NSAffineTransformStruct){parts[0], parts[1], parts[2], parts[3], parts[4], parts[5]};
    else if (one_kind && bytes[0] == 1)
        t.tX = parts[0], t.tY = parts[1];
    else {
        t.m11 = parts[0], t.m22 = parts[1];
        if (length == 16)
            t.tX = parts[2], t.tY = parts[3];
    }
    _transformStruct = t;
    return self;
}

@end
