/* SPDX-License-Identifier: BSD-2-Clause */
/* Names, ranges, geometry, allocators and what else has no class. */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>
#include <math.h>
#include <objc/runtime.h>
#include <stdlib.h>

#define TEXT(object) [(object) UTF8String]

TEST(names, "NSStringFromClass") {
    EXPECT_CSTR(TEXT(NSStringFromClass([NSObject class])), "NSObject");
    EXPECT_PTR(NSClassFromString(@"NSObject"), [NSObject class]);
    EXPECT_PTR(NSClassFromString(@"TqtNone"), Nil);
    Class no_class = Nil;
    SEL no_selector = NULL;
    EXPECT_PTR(NSStringFromClass(no_class), nil);
    EXPECT_CSTR(TEXT(NSStringFromSelector(@selector(isEqual:))), "isEqual:");
    EXPECT(sel_isEqual(NSSelectorFromString(@"isEqual:"), @selector(isEqual:)));
    EXPECT_PTR(NSStringFromSelector(no_selector), nil);
    EXPECT_CSTR(TEXT(NSStringFromProtocol(@protocol(NSCopying))), "NSCopying");
    EXPECT_PTR(NSProtocolFromString(@"NSCopying"), @protocol(NSCopying));
    NSUInteger size, alignment;
    EXPECT_CSTR(NSGetSizeAndAlignment("{x=ic}d", &size, &alignment), "d");
    EXPECT_UINT(size, 8);
    EXPECT_UINT(alignment, 4);
}

TEST(ranges, "NSStringFromRange") {
    EXPECT_CSTR(TEXT(NSStringFromRange(NSMakeRange(1, 2))), "{1, 2}");
    static const struct { NSString *text; NSRange range; } rows[] = {
        {@"{3, 4}", {3, 4}}, {@"3", {3, 0}}, {@"x 3 y 4 5", {3, 4}}, {@"", {0, 0}}};
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++)
        EXPECT(NSEqualRanges(NSRangeFromString(rows[i].text), rows[i].range));
    EXPECT(NSEqualRanges(NSUnionRange(NSMakeRange(1, 2), NSMakeRange(5, 2)), NSMakeRange(1, 6)));
    EXPECT(NSEqualRanges(NSIntersectionRange(NSMakeRange(1, 5), NSMakeRange(4, 5)), NSMakeRange(4, 2)));
    EXPECT(NSEqualRanges(NSIntersectionRange(NSMakeRange(1, 2), NSMakeRange(3, 2)), NSMakeRange(0, 0)));
}

#define R NSMakeRect
#define EXPECT_RECT(a, b) EXPECT_CSTR(TEXT(NSStringFromRect(a)), TEXT(NSStringFromRect(b)))

TEST(rectangles, "NSIntersectionRect") {
    EXPECT_RECT(NSInsetRect(R(0, 0, 10, 10), 2, 3), R(2, 3, 6, 4));
    EXPECT_RECT(NSOffsetRect(R(0, 0, 4, 4), 1, 2), R(1, 2, 4, 4));
    EXPECT_RECT(NSIntegralRect(R(-0.5, -0.5, 1.2, 1)), R(-1, -1, 2, 2));
    EXPECT_RECT(NSIntegralRect(R(0.5, 1.5, 0, 1)), NSZeroRect);
    EXPECT_RECT(NSUnionRect(R(0, 0, 1, 1), R(5, 5, 1, 1)), R(0, 0, 6, 6));
    EXPECT_RECT(NSUnionRect(R(0, 0, 0, 1), R(5, 5, 1, 1)), R(5, 5, 1, 1));
    EXPECT_RECT(NSIntersectionRect(R(0, 0, 4, 4), R(2, 2, 4, 4)), R(2, 2, 2, 2));
    EXPECT_RECT(NSIntersectionRect(R(0, 0, 4, 4), R(4, 0, 4, 4)), NSZeroRect);
    EXPECT(NSIsEmptyRect(R(0, 0, -1, 1)) && NSIsEmptyRect(NSZeroRect) && !NSIsEmptyRect(R(0, 0, 1, 1)));
    EXPECT(NSPointInRect(NSMakePoint(0, 0), R(0, 0, 1, 1)) && !NSPointInRect(NSMakePoint(0, 1), R(0, 0, 1, 1)));
    EXPECT(!NSMouseInRect(NSMakePoint(0, 0), R(0, 0, 1, 1), NO) && NSMouseInRect(NSMakePoint(0, 1), R(0, 0, 1, 1), NO));
    EXPECT(NSMouseInRect(NSMakePoint(0, 0), R(0, 0, 1, 1), YES) && !NSMouseInRect(NSMakePoint(0, 1), R(0, 0, 1, 1), YES));
    EXPECT(NSContainsRect(R(0, 0, 4, 4), R(0, 0, 4, 4)) && !NSContainsRect(R(0, 0, 4, 4), R(1, 1, 0, 1)));
    EXPECT(NSIntersectsRect(R(0, 0, 4, 4), R(1, 1, 1, 1)) && !NSIntersectsRect(R(0, 0, 4, 4), R(4, 0, 4, 4)));
    EXPECT(NSEqualRects(R(0, 0, 1, 2), R(0, 0, 1, 2)) && !NSEqualRects(R(0, 0, 1, 2), R(0, 0, 1, 3)));
    EXPECT(NSEqualPoints(NSZeroPoint, NSMakePoint(0, 0)) && NSEqualSizes(NSZeroSize, NSMakeSize(0, 0)));
    static const struct { double amount; NSRectEdge edge; NSRect slice, rest; } rows[] = {
        {3, NSMinXEdge, {{0, 0}, {3, 10}}, {{3, 0}, {7, 10}}}, {3, NSMinYEdge, {{0, 0}, {10, 3}}, {{0, 3}, {10, 7}}},
        {3, NSMaxXEdge, {{7, 0}, {3, 10}}, {{0, 0}, {7, 10}}}, {3, NSMaxYEdge, {{0, 7}, {10, 3}}, {{0, 0}, {10, 7}}},
        {11, NSMinXEdge, {{0, 0}, {10, 10}}, {{10, 0}, {0, 10}}}, {11, NSMaxYEdge, {{0, 0}, {10, 10}}, {{0, 0}, {10, 0}}}};
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++) {
        NSRect slice, rest;
        NSDivideRect(R(0, 0, 10, 10), &slice, &rest, rows[i].amount, rows[i].edge);
        EXPECT_RECT(slice, rows[i].slice);
        EXPECT_RECT(rest, rows[i].rest);
    }
}

TEST(geometry_as_text, "NSRectFromString") {
    EXPECT_CSTR(TEXT(NSStringFromPoint(NSMakePoint(1, 2.5))), "{1, 2.5}");
    EXPECT_CSTR(TEXT(NSStringFromSize(NSMakeSize(0.1, 1e30))), "{0.10000000000000001, 1e+30}");
    EXPECT_CSTR(TEXT(NSStringFromRect(R(1, 2, 3, 4))), "{{1, 2}, {3, 4}}");
    EXPECT_RECT(NSRectFromString(@"{{1, 2}, {3.5, -4}}"), R(1, 2, 3.5, -4));
    EXPECT_RECT(NSRectFromString(@"1e2,.5,-.5,+3"), R(100, 0.5, -0.5, 3));
    EXPECT_RECT(NSRectFromString(@"1 2 3"), R(1, 2, 3, 0));
    EXPECT(NSEqualPoints(NSPointFromString(@"{1,2}"), NSMakePoint(1, 2)));
    EXPECT(NSEqualSizes([[NSValue valueWithSize:NSMakeSize(1, 2)] sizeValue], NSMakeSize(1, 2)));
    EXPECT(NSEqualPoints([[NSValue valueWithPoint:NSMakePoint(1, 2)] pointValue], NSMakePoint(1, 2)));
    EXPECT_RECT([[NSValue valueWithRect:R(1, 2, 3, 4)] rectValue], R(1, 2, 3, 4));
}

TEST(allocating, "CFAllocatorAllocate") {
    char *memory = CFAllocatorAllocate(NULL, 10, 0);
    REQUIRE(memory);
    memory[9] = 'x';
    memory = CFAllocatorReallocate(NULL, memory, 1000, 0);
    REQUIRE(memory);
    EXPECT_INT(memory[9], 'x');
    CFAllocatorDeallocate(NULL, memory);
    EXPECT_PTR(CFAllocatorAllocate(kCFAllocatorNull, 10, 0), NULL);
    EXPECT_UINT(CFGetTypeID(kCFAllocatorSystemDefault), CFAllocatorGetTypeID());
    CFTypeRef object = CFDataCreateMutable(NULL, 0);
    EXPECT_PTR(CFGetAllocator(object), kCFAllocatorSystemDefault);
    CFRetain(object);
    EXPECT_INT(CFGetRetainCount(object), 2);
    CFRelease(object);
    EXPECT_INT(CFGetRetainCount(object), 1);
    CFRelease(object);
}

TEST(exception_names, "NSInvalidArgumentException") {
    static NSString *const *const names[] = {&NSGenericException, &NSRangeException, &NSInvalidArgumentException, &NSMallocException,
        &NSInternalInconsistencyException, &NSObjectInaccessibleException, &NSObjectNotAvailableException,
        &NSDestinationInvalidException, &NSStringEncodingErrorKey};
    static const char *const texts[] = {"NSGenericException", "NSRangeException", "NSInvalidArgumentException", "NSMallocException",
        "NSInternalInconsistencyException", "NSObjectInaccessibleException", "NSObjectNotAvailableException",
        "NSDestinationInvalidException", "NSStringEncoding"};
    for (size_t i = 0; i < sizeof names / sizeof *names; i++)
        EXPECT_CSTR(TEXT(*names[i]), texts[i]);
}

TEST(class_name, "-[NSObject className]") {
    NSObject *object = [[[NSObject alloc] init] autorelease];
    EXPECT_CSTR(object.className.UTF8String, "NSObject");
    EXPECT([object isEqualTo:object] && [object isNotEqualTo:@1]);
    EXPECT([@1 isLessThan:@2] && ![@1 isGreaterThan:@1] && [@1 isLessThanOrEqualTo:@1] && [@2 isGreaterThanOrEqualTo:@1]);
}
