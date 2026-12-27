/* SPDX-License-Identifier: BSD-2-Clause */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>
#include <string.h>

typedef struct {
    int first;
    double second;
    struct { char c; short s[3]; } inner;
} Mixed;

TEST(structure, "+[NSValue valueWithBytes:objCType:]") {
    Mixed mixed, copy;
    memset(&mixed, 0, sizeof mixed);
    memset(&copy, 1, sizeof copy);
    mixed.first = 1, mixed.second = 2.5, mixed.inner.s[2] = 7;
    NSValue *value = [NSValue valueWithBytes:&mixed objCType:@encode(Mixed)];
    [value getValue:&copy size:sizeof copy];
    EXPECT_BYTES(&copy, sizeof copy, &mixed, sizeof mixed);
    EXPECT_CSTR([value objCType], @encode(Mixed));
    EXPECT([value isEqual:[NSValue valueWithBytes:&mixed objCType:@encode(Mixed)]]);
    EXPECT_UINT([value hash], [[NSValue valueWithBytes:&mixed objCType:@encode(Mixed)] hash]);
    mixed.first = 2;
    EXPECT(![value isEqual:[NSValue valueWithBytes:&mixed objCType:@encode(Mixed)]]);
    EXPECT(CAUGHT([value getValue:&copy size:3]) != nil);
}

TEST(sizes, "-[NSValue getValue:size:]") {
    char bytes[64] = {0};
#define SIZE(...)                                                                                   \
    do {                                                                                            \
        typedef __VA_ARGS__ it;                                                                     \
        NSValue *value = [NSValue valueWithBytes:bytes objCType:@encode(it)];                       \
        EXPECT(CAUGHT([value getValue:bytes size:sizeof(it)]) == nil);                              \
        EXPECT(CAUGHT([value getValue:bytes size:sizeof(it) + 1]) != nil);                          \
    } while (0)
    SIZE(char);
    SIZE(const char *);
    SIZE(id);
    SIZE(union { char c; double d; });
    SIZE(struct { char c; struct { short s; long l; } x; char d; });
    SIZE(struct { void *p; const struct { int i; } *q; char c; });
    SIZE(struct { int a[3]; char b[5]; });
    SIZE(struct { void (*f)(int); BOOL b; });
#undef SIZE
}

TEST(range, "-[NSValue rangeValue]") {
    NSValue *value = [NSValue valueWithRange:NSMakeRange(3, 4)];
    EXPECT(NSEqualRanges([value rangeValue], NSMakeRange(3, 4)));
    EXPECT_CSTR([value objCType], @encode(NSRange));
}

TEST(pointer, "-[NSValue pointerValue]") {
    int target;
    EXPECT_PTR([[NSValue valueWithPointer:&target] pointerValue], &target);
    EXPECT_CSTR([[NSValue valueWithPointer:&target] objCType], "^v");
    NSObject *object = [[NSObject alloc] init];
    EXPECT_PTR([[NSValue valueWithNonretainedObject:object] nonretainedObjectValue], object);
    EXPECT_UINT([object retainCount], 1);
    [object release];
}

TEST(value_is_no_number, "-[NSObject isKindOfClass:]") {
    int five = 5;
    NSValue *value = [NSValue valueWithBytes:&five objCType:@encode(int)];
    EXPECT(![value isKindOfClass:[NSNumber class]]);
    EXPECT(![[NSNumber numberWithInt:5] isEqual:value]);
}

TEST(null, "+[NSNull null]") {
    EXPECT_PTR([NSNull null], kCFNull);
    EXPECT_PTR([[NSNull alloc] init], kCFNull);
    EXPECT_PTR([[NSNull null] copy], kCFNull);
    EXPECT_UINT(CFGetTypeID(kCFNull), CFNullGetTypeID());
    CFRelease(kCFNull);
    CFRelease(kCFNull);
    EXPECT_PTR(CFRetain(kCFNull), kCFNull);
    EXPECT(!CFEqual(kCFNull, kCFBooleanFalse));
}
