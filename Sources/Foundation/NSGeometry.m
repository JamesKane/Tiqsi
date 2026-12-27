/* SPDX-License-Identifier: BSD-2-Clause */
#import <Foundation/NSGeometry.h>
#import <Foundation/NSString.h>

#include <math.h>
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

const NSPoint NSZeroPoint = {0, 0};
const NSSize NSZeroSize = {0, 0};
const NSRect NSZeroRect = {{0, 0}, {0, 0}};
const NSEdgeInsets NSEdgeInsetsZero = {0, 0, 0, 0};

BOOL NSEqualPoints(NSPoint a, NSPoint b) { return a.x == b.x && a.y == b.y; }
BOOL NSEqualSizes(NSSize a, NSSize b) { return a.width == b.width && a.height == b.height; }
BOOL NSEqualRects(NSRect a, NSRect b) { return NSEqualPoints(a.origin, b.origin) && NSEqualSizes(a.size, b.size); }
BOOL NSIsEmptyRect(NSRect rect) { return rect.size.width <= 0 || rect.size.height <= 0; }

NSRect NSInsetRect(NSRect rect, CGFloat dx, CGFloat dy) {
    return NSMakeRect(rect.origin.x + dx, rect.origin.y + dy, rect.size.width - 2 * dx, rect.size.height - 2 * dy);
}

NSRect NSOffsetRect(NSRect rect, CGFloat dx, CGFloat dy) {
    return NSMakeRect(rect.origin.x + dx, rect.origin.y + dy, rect.size.width, rect.size.height);
}

NSRect NSIntegralRect(NSRect rect) {
    if (NSIsEmptyRect(rect))
        return NSZeroRect;
    CGFloat x = floor(NSMinX(rect)), y = floor(NSMinY(rect));
    return NSMakeRect(x, y, ceil(NSMaxX(rect)) - x, ceil(NSMaxY(rect)) - y);
}

NSRect NSUnionRect(NSRect a, NSRect b) {
    if (NSIsEmptyRect(a))
        return NSIsEmptyRect(b) ? NSZeroRect : b;
    if (NSIsEmptyRect(b))
        return a;
    CGFloat x = fmin(NSMinX(a), NSMinX(b)), y = fmin(NSMinY(a), NSMinY(b));
    return NSMakeRect(x, y, fmax(NSMaxX(a), NSMaxX(b)) - x, fmax(NSMaxY(a), NSMaxY(b)) - y);
}

NSRect NSIntersectionRect(NSRect a, NSRect b) {
    CGFloat x = fmax(NSMinX(a), NSMinX(b)), y = fmax(NSMinY(a), NSMinY(b));
    NSRect both = NSMakeRect(x, y, fmin(NSMaxX(a), NSMaxX(b)) - x, fmin(NSMaxY(a), NSMaxY(b)) - y);
    return NSIsEmptyRect(a) || NSIsEmptyRect(b) || NSIsEmptyRect(both) ? NSZeroRect : both;
}

BOOL NSIntersectsRect(NSRect a, NSRect b) {
    return !NSIsEmptyRect(a) && !NSIsEmptyRect(b) && NSMinX(a) < NSMaxX(b) && NSMinX(b) < NSMaxX(a)
        && NSMinY(a) < NSMaxY(b) && NSMinY(b) < NSMaxY(a);
}

BOOL NSContainsRect(NSRect a, NSRect b) {
    return !NSIsEmptyRect(b) && NSMinX(a) <= NSMinX(b) && NSMinY(a) <= NSMinY(b) && NSMaxX(a) >= NSMaxX(b)
        && NSMaxY(a) >= NSMaxY(b);
}

BOOL NSPointInRect(NSPoint point, NSRect rect) { return NSMouseInRect(point, rect, YES); }

/* Not flipped, y grows upwards, and the edge that belongs to the rectangle is the upper one. */
BOOL NSMouseInRect(NSPoint point, NSRect rect, BOOL flipped) {
    if (point.x < NSMinX(rect) || point.x >= NSMaxX(rect))
        return NO;
    return flipped ? point.y >= NSMinY(rect) && point.y < NSMaxY(rect) : point.y > NSMinY(rect) && point.y <= NSMaxY(rect);
}

void NSDivideRect(NSRect rect, NSRect *slice, NSRect *rest, CGFloat amount, NSRectEdge edge) {
    NSRect ignored;
    if (!slice)
        slice = &ignored;
    if (!rest)
        rest = &ignored;
    if (NSIsEmptyRect(rect)) {
        *slice = *rest = rect;
        return;
    }
    bool across = edge == NSRectEdgeMinX || edge == NSRectEdgeMaxX;
    CGFloat all = across ? rect.size.width : rect.size.height;
    if (amount > all)
        amount = all;
    NSRect cut = rect, left = rect;
    if (across) {
        cut.size.width = amount;
        left.size.width = all - amount;
        *(edge == NSRectEdgeMinX ? &left : &cut) = NSOffsetRect(edge == NSRectEdgeMinX ? left : cut,
                                                                edge == NSRectEdgeMinX ? amount : all - amount, 0);
    } else {
        cut.size.height = amount;
        left.size.height = all - amount;
        *(edge == NSRectEdgeMinY ? &left : &cut) = NSOffsetRect(edge == NSRectEdgeMinY ? left : cut, 0,
                                                                edge == NSRectEdgeMinY ? amount : all - amount);
    }
    *slice = cut;
    *rest = left;
}

/* ---- As text */

NSString *NSStringFromPoint(NSPoint point) { return [NSString stringWithFormat:@"{%.17g, %.17g}", point.x, point.y]; }
NSString *NSStringFromSize(NSSize size) { return [NSString stringWithFormat:@"{%.17g, %.17g}", size.width, size.height]; }
NSString *NSStringFromRect(NSRect rect) {
    return [NSString stringWithFormat:@"{{%.17g, %.17g}, {%.17g, %.17g}}", rect.origin.x, rect.origin.y, rect.size.width,
                                      rect.size.height];
}

/* The numbers in a text, whatever stands between them. Those that are missing are 0. */
static void read_numbers(NSString *text, CGFloat *numbers, int count) {
    const char *at = [text UTF8String];
    memset(numbers, 0, (size_t)count * sizeof *numbers);
    while (at && *at && count) {
        const char *digit = at + (*at == '-' || *at == '+');
        digit += *digit == '.';
        if (*digit < '0' || *digit > '9') {
            at++;
            continue;
        }
        char *end;
        *numbers++ = strtod(at, &end);
        at = end;
        count--;
    }
}

NSPoint NSPointFromString(NSString *text) {
    CGFloat n[2];
    read_numbers(text, n, 2);
    return NSMakePoint(n[0], n[1]);
}
NSSize NSSizeFromString(NSString *text) {
    CGFloat n[2];
    read_numbers(text, n, 2);
    return NSMakeSize(n[0], n[1]);
}
NSRect NSRectFromString(NSString *text) {
    CGFloat n[4];
    read_numbers(text, n, 4);
    return NSMakeRect(n[0], n[1], n[2], n[3]);
}

@implementation NSValue (NSValueGeometryExtensions)
+ (NSValue *)valueWithEdgeInsets:(NSEdgeInsets)insets { return [NSValue valueWithBytes:&insets objCType:@encode(NSEdgeInsets)]; }
- (NSEdgeInsets)edgeInsetsValue {
    NSEdgeInsets insets = NSEdgeInsetsZero;
    if (!strcmp([self objCType], @encode(NSEdgeInsets)))
        [self getValue:&insets];
    return insets;
}
+ (NSValue *)valueWithPoint:(NSPoint)point { return [NSValue valueWithBytes:&point objCType:@encode(NSPoint)]; }
+ (NSValue *)valueWithSize:(NSSize)size { return [NSValue valueWithBytes:&size objCType:@encode(NSSize)]; }
+ (NSValue *)valueWithRect:(NSRect)rect { return [NSValue valueWithBytes:&rect objCType:@encode(NSRect)]; }

- (void)tq_getGeometry:(void *)result size:(NSUInteger)size {
    NSUInteger held;
    NSGetSizeAndAlignment([self objCType], &held, NULL);
    if (held == size)
        [self getValue:result];
}
- (NSPoint)pointValue {
    NSPoint point = NSZeroPoint;
    [self tq_getGeometry:&point size:sizeof point];
    return point;
}
- (NSSize)sizeValue {
    NSSize size = NSZeroSize;
    [self tq_getGeometry:&size size:sizeof size];
    return size;
}
- (NSRect)rectValue {
    NSRect rect = NSZeroRect;
    [self tq_getGeometry:&rect size:sizeof rect];
    return rect;
}
@end
