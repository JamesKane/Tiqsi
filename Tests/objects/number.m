/* SPDX-License-Identifier: BSD-2-Clause */
/* NSNumber, CFNumber and CFBoolean (docs/lld/instances.md §6). Made numbers only, unless a case says so: the
   compiler's own are another class on Mach-O. */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>
#include <limits.h>
#include <math.h>

#define N(KIND, value) [NSNumber numberWith##KIND:(value)]

TEST(type_of_each, "-[NSValue objCType]") {
    EXPECT_CSTR([N(Char, 1) objCType], "c");
    EXPECT_CSTR([N(UnsignedChar, 200) objCType], "s");
    EXPECT_CSTR([N(Short, 1) objCType], "s");
    EXPECT_CSTR([N(UnsignedShort, 1) objCType], "i");
    EXPECT_CSTR([N(Int, 1) objCType], "i");
    EXPECT_CSTR([N(UnsignedInt, 1) objCType], "q");
    EXPECT_CSTR([N(Long, 1) objCType], "q");
    EXPECT_CSTR([N(UnsignedLong, 1) objCType], "q");
    EXPECT_CSTR([N(UnsignedLong, ULONG_MAX) objCType], "Q");
    EXPECT_CSTR([N(LongLong, 1) objCType], "q");
    EXPECT_CSTR([N(UnsignedLongLong, LLONG_MAX) objCType], "q");
    EXPECT_CSTR([N(UnsignedLongLong, 1ull << 63) objCType], "Q");
    EXPECT_CSTR([N(Integer, 1) objCType], "q");
    EXPECT_CSTR([N(UnsignedInteger, 1) objCType], "q");
    EXPECT_CSTR([N(Float, 1) objCType], "f");
    EXPECT_CSTR([N(Double, 1) objCType], "d");
    EXPECT_CSTR([N(Bool, YES) objCType], "c");
}

TEST(integer_as_each, "-[NSNumber intValue]") {
    NSNumber *number = N(LongLong, 0x1000101C8LL);
    EXPECT_INT([number charValue], (char)0xC8);
    EXPECT_UINT([number unsignedCharValue], 0xC8);
    EXPECT_INT([number shortValue], 0x01C8);
    EXPECT_UINT([number unsignedShortValue], 0x01C8);
    EXPECT_INT([number intValue], 0x101C8);
    EXPECT_UINT([number unsignedIntValue], 0x101C8);
    EXPECT_INT([number longValue], 0x1000101C8LL);
    EXPECT_INT([number longLongValue], 0x1000101C8LL);
    EXPECT_INT([number integerValue], 0x1000101C8LL);
    EXPECT_REAL([number doubleValue], 4295033288.0, 0);
    EXPECT([number boolValue]);
    EXPECT([N(LongLong, 0x100000000LL) boolValue]);
    EXPECT(![N(Int, 0) boolValue]);
    EXPECT_UINT([N(Int, -1) unsignedLongLongValue], ULLONG_MAX);
    EXPECT_INT([N(UnsignedLongLong, ULLONG_MAX) longLongValue], -1);
    EXPECT_REAL([N(UnsignedLongLong, ULLONG_MAX) doubleValue], 0x1p64, 0);
}

TEST(real_as_each, "-[NSNumber doubleValue]") {
    EXPECT_INT([N(Double, -1.9) intValue], -1);
    EXPECT_UINT([N(Double, -1.9) unsignedIntValue], UINT_MAX);
    EXPECT_INT([N(Double, 300.5) charValue], 44);
    EXPECT_INT([N(Double, 3e9) intValue], -1294967296);
    EXPECT_UINT([N(Double, 1e19) unsignedLongLongValue], 10000000000000000000u);
    EXPECT([N(Double, 0.5) boolValue]);
    EXPECT(![N(Double, 0) boolValue]);
    EXPECT_REAL([N(Float, 1.5f) doubleValue], 1.5, 0);
    EXPECT_REAL([N(Double, 0.1) floatValue], 0.1f, 0);
    EXPECT(isnan([N(Double, NAN) doubleValue]));
}

TEST(order, "-[NSNumber compare:]") {
    EXPECT_INT([N(Int, 1) compare:N(Int, 2)], NSOrderedAscending);
    EXPECT_INT([N(Double, 1.5) compare:N(Int, 1)], NSOrderedDescending);
    EXPECT_INT([N(Double, 1) compare:N(Char, 1)], NSOrderedSame);
    EXPECT_INT([N(UnsignedLongLong, ULLONG_MAX) compare:N(LongLong, -1)], NSOrderedDescending);
    EXPECT_INT([N(Double, -0.0) compare:N(Int, 0)], NSOrderedSame);
    EXPECT_INT([N(Double, INFINITY) compare:N(UnsignedLongLong, ULLONG_MAX)], NSOrderedDescending);
    /* An integer meets a real number as one. */
    EXPECT_INT([N(LongLong, 9007199254740993) compare:N(Double, 9007199254740992.0)], NSOrderedSame);
}

TEST(order_of_nan, "-[NSNumber compare:]") {
    NSNumber *nan = N(Double, NAN);
    EXPECT_INT([nan compare:N(Double, NAN)], NSOrderedSame);
    EXPECT_INT([nan compare:N(Int, 1)], NSOrderedAscending);
    EXPECT_INT([nan compare:N(Int, 0)], NSOrderedAscending);
    EXPECT_INT([nan compare:N(Int, -1)], NSOrderedDescending);
    EXPECT_INT([N(Int, 1) compare:nan], NSOrderedDescending);
    EXPECT_INT([N(Int, 0) compare:nan], NSOrderedDescending);
}

TEST(compare_with_nil, "-[NSNumber compare:]") {
    NSNumber *none = nil;
    EXPECT(CAUGHT([N(Int, 1) compare:none]) != nil);
}

TEST(equality, "-[NSNumber isEqual:]") {
    EXPECT([N(Int, 1) isEqual:N(Double, 1)]);
    EXPECT([N(Int, 1) isEqual:N(Bool, YES)]);
    EXPECT([N(Bool, YES) isEqual:N(Int, 1)]);
    EXPECT([N(Double, NAN) isEqual:N(Double, NAN)]);
    EXPECT(![N(UnsignedLongLong, ULLONG_MAX) isEqual:N(LongLong, -1)]);
    EXPECT(![N(Int, 1) isEqual:nil]);
    EXPECT(![N(Int, 1) isEqual:@"1"]);
    EXPECT(CFEqual((CFTypeRef)N(Int, 7), (CFTypeRef)N(LongLong, 7)));
    EXPECT(!CFEqual((CFTypeRef)N(Int, 7), (CFTypeRef)N(LongLong, 8)));
}

TEST(hash_of_equals, "-[NSObject hash]") {
    EXPECT_UINT([N(Int, 1) hash], [N(Double, 1) hash]);
    EXPECT_UINT([N(Int, 1) hash], [N(Bool, YES) hash]);
    EXPECT_UINT([N(Int, 0) hash], [N(Double, -0.0) hash]);
    EXPECT_UINT([N(Char, -5) hash], [N(LongLong, -5) hash]);
    EXPECT_UINT(CFHash((CFTypeRef)N(Int, 9)), [N(Int, 9) hash]);
    EXPECT([N(Int, 1) hash] != [N(Int, 2) hash]);
}

/* The compiler's own number, which on Mach-O is laid out in the program. */
TEST(constants, "a number constant") {
    EXPECT([@7 isEqual:N(Int, 7)]);
    EXPECT([N(Int, 7) isEqual:@7]);
    EXPECT_UINT([@7 hash], [N(Int, 7) hash]);
    EXPECT_CSTR([@7 objCType], "i");
    EXPECT_CSTR([@7LL objCType], "q");
    EXPECT_CSTR([@2.5 objCType], "d");
    EXPECT_CSTR([@2.5f objCType], "f");
    EXPECT_REAL([@2.5 doubleValue], 2.5, 0);
    EXPECT_REAL([@2.5f doubleValue], 2.5, 0);
    EXPECT_INT([@-3 intValue], -3);
    EXPECT_UINT([@4294967295u longLongValue], 4294967295u);
    EXPECT_UINT([@18446744073709551615ull unsignedLongLongValue], ULLONG_MAX);
    EXPECT([@18446744073709551615ull compare:@-1] == NSOrderedDescending);
    EXPECT_UINT(CFGetTypeID((CFTypeRef)@7), CFNumberGetTypeID());
    int value = 0;
    EXPECT(CFNumberGetValue((CFNumberRef)@7, kCFNumberIntType, &value));
    EXPECT_INT(value, 7);
}

/* Elsewhere each literal is an ordinary number. */
TEST(constants_are_not_counted, "CFRelease", LEFT_OUT(TQ_ELF, NOT_LAID_OUT)) {
    NSNumber *const numbers[] = {@7, @2.5, @2.5f};
    for (int which = 0; which < 3; which++) {
        for (int i = 0; i < 100; i++)
            CFRelease((CFTypeRef)numbers[which]);
        EXPECT_PTR([numbers[which] retain], numbers[which]);
    }
    EXPECT_INT([numbers[1] intValue], 2);
}

/* Elsewhere the compiler calls a method for the literal, and which one is its choice. */
TEST(type_of_unsigned_constants, "-[NSValue objCType]", LEFT_OUT(TQ_ELF, NOT_LAID_OUT)) {
    EXPECT_CSTR([@'a' objCType], "c");
    EXPECT_CSTR([@7u objCType], "I");
    EXPECT_CSTR([@7ul objCType], "Q");
}

TEST(booleans, "CFBooleanGetValue") {
    EXPECT_PTR(N(Bool, YES), kCFBooleanTrue);
    EXPECT_PTR(N(Bool, NO), kCFBooleanFalse);
    EXPECT_PTR(@YES, kCFBooleanTrue);
    EXPECT_PTR([[NSNumber alloc] initWithBool:NO], kCFBooleanFalse);
    EXPECT(CFBooleanGetValue(kCFBooleanTrue));
    EXPECT(!CFBooleanGetValue(kCFBooleanFalse));
    EXPECT_UINT(CFGetTypeID(kCFBooleanTrue), CFBooleanGetTypeID());
    EXPECT(CFBooleanGetTypeID() != CFNumberGetTypeID());
    EXPECT([@YES isKindOfClass:[NSNumber class]]);
    EXPECT_INT([@YES intValue], 1);
}

TEST(cf_create, "CFNumberCreate") {
    double real = 5.5;
    float single = 5.5f;
    long integer = 5;
    struct { CFNumberType asked; const void *pointer; CFNumberType answered; const char *encoding; } const each[] = {
        {kCFNumberSInt8Type, &integer, kCFNumberSInt8Type, "c"},
        {kCFNumberSInt16Type, &integer, kCFNumberSInt16Type, "s"},
        {kCFNumberIntType, &integer, kCFNumberSInt32Type, "i"},
        {kCFNumberLongType, &integer, kCFNumberSInt64Type, "q"},
        {kCFNumberCFIndexType, &integer, kCFNumberSInt64Type, "q"},
        {kCFNumberNSIntegerType, &integer, kCFNumberSInt64Type, "q"},
        {kCFNumberFloatType, &single, kCFNumberFloat32Type, "f"},
        {kCFNumberDoubleType, &real, kCFNumberFloat64Type, "d"},
        {kCFNumberCGFloatType, &real, kCFNumberFloat64Type, "d"},
    };
    for (size_t i = 0; i < sizeof each / sizeof *each; i++) {
        CFNumberRef number = CFNumberCreate(NULL, each[i].asked, each[i].pointer);
        EXPECT_INT(CFNumberGetType(number), each[i].answered);
        EXPECT_CSTR([(NSNumber *)number objCType], each[i].encoding);
        EXPECT_INT([(NSNumber *)number intValue], 5);
        EXPECT_INT(CFNumberIsFloatType(number), each[i].answered >= kCFNumberFloat32Type);
        EXPECT_UINT(CFGetTypeID(number), CFNumberGetTypeID());
        CFRelease(number);
    }
}

TEST(cf_value_that_is_lost, "CFNumberGetValue") {
    int integer = 0;
    float single = 0;
    double real = 0;
    EXPECT(!CFNumberGetValue((CFNumberRef)N(Double, 1.5), kCFNumberIntType, &integer));
    EXPECT_INT(integer, 1);
    EXPECT(CFNumberGetValue((CFNumberRef)N(Double, 2), kCFNumberIntType, &integer));
    EXPECT_INT(integer, 2);
    EXPECT(!CFNumberGetValue((CFNumberRef)N(Double, 0.1), kCFNumberFloatType, &single));
    EXPECT(CFNumberGetValue((CFNumberRef)N(Double, 0.5), kCFNumberFloatType, &single));
    EXPECT_REAL(single, 0.5, 0);
    EXPECT(CFNumberGetValue((CFNumberRef)N(Int, 3), kCFNumberDoubleType, &real));
    EXPECT_REAL(real, 3, 0);
}

/* A program's own number, with the methods that Apple documents for one. */
@interface TqtNumber : NSNumber {
    int value;
}
- (instancetype)initWithIt:(int)it;
@end

@implementation TqtNumber
- (instancetype)initWithIt:(int)it {
    self = [super init];
    if (self)
        value = it;
    return self;
}
- (const char *)objCType { return @encode(int); }
- (void)getValue:(void *)result { *(int *)result = value; }
- (int)intValue { return value; }
- (long long)longLongValue { return value; }
- (double)doubleValue { return value; }
@end

TEST(subclass, "CFNumberGetValue") {
    TqtNumber *number = [[TqtNumber alloc] initWithIt:7];
    int value = 0;
    EXPECT(CFNumberGetValue((CFNumberRef)number, kCFNumberIntType, &value));
    EXPECT_INT(value, 7);
    EXPECT_UINT(CFGetTypeID((CFTypeRef)number), CFNumberGetTypeID());
    EXPECT_INT(CFNumberGetType((CFNumberRef)number), kCFNumberIntType);
    EXPECT(CFEqual((CFTypeRef)number, (CFTypeRef)N(Int, 7)));
    EXPECT(CFEqual((CFTypeRef)N(Int, 7), (CFTypeRef)number));
    EXPECT_INT([number compare:N(Int, 8)], NSOrderedAscending);
    EXPECT_UINT([number unsignedShortValue], 7);
    EXPECT([number boolValue]);
    EXPECT_UINT([number hash], [N(Int, 7) hash]);
    [number release];
}

TEST(subclass_without_init, "+[NSNumber numberWithInt:]") {
    NSException *thrown = CAUGHT([TqtNumber numberWithInt:4]);
    EXPECT([thrown isKindOfClass:[NSException class]]);
}

TEST(cf_order, "CFNumberCompare") {
    EXPECT_INT(CFNumberCompare((CFNumberRef)@1, (CFNumberRef)@1.5, NULL), kCFCompareLessThan);
    EXPECT_INT(CFNumberCompare((CFNumberRef)@2, (CFNumberRef)@2.0, NULL), kCFCompareEqualTo);
    EXPECT_INT(CFNumberCompare((CFNumberRef)@-1, (CFNumberRef)@-2, NULL), kCFCompareGreaterThan);
}
