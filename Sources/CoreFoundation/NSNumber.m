/* SPDX-License-Identifier: BSD-2-Clause */
#import <Foundation/NSValue.h>

#include "TqNumbers.h"
#include "TqRuntime.h"
#include "TqUncounted.h"

/* The one instance that +[NSNumber alloc] gives. Its init methods give a number in its place. */
@interface TqNumberPlaceholder : NSNumber
@end

@interface TqBoolean : NSNumber
@end

static bool is_placeholder(id object) {
    return object_getClass(object) == [TqNumberPlaceholder class];
}

/* The type c is a signed one, as on a Mac, also where the C compiler's char is not (docs/lld/instances.md §6).
   An init method of NSNumber is a program's subclass's to override. */
static void check_placeholder(id self, SEL selector) {
    if (!is_placeholder(self))
        TqRaise(TqInvalidArgument, "*** initialization method -%s cannot be sent to an abstract object of class %s: "
                "Create a concrete instance!", sel_getName(selector), object_getClassName(self));
}

/* A program's subclass gives objCType and getValue:, as documented, and the rest is built on them. */
TqNumberValue TqSendNumberValue(CFTypeRef number) {
    NSNumber *object = (NSNumber *)number;
    const char *type = [object objCType];
    union { signed char c; unsigned char C; short s; unsigned short S; int i; unsigned I; long long q; float f; double d;
            unsigned char other[64]; } bytes = {0};
    size_t size, alignment;
    if (!TqEncodingSize(type, &size, &alignment) || size > sizeof bytes)
        TqRaise(TqInvalidArgument, "-[%s objCType]: '%s' is no type of a number", object_getClassName(object), type);
    [object getValue:&bytes];
    switch (type[0]) {
    case 'c': return (TqNumberValue){.type = 'c', .integer = bytes.c};
    case 'B':
    case 'C': return (TqNumberValue){.type = type[0] == 'B' ? 'c' : 's', .integer = bytes.C};
    case 's': return (TqNumberValue){.type = 's', .integer = bytes.s};
    case 'S': return (TqNumberValue){.type = 'i', .integer = bytes.S};
    case 'i': return (TqNumberValue){.type = 'i', .integer = bytes.i};
    case 'I': return (TqNumberValue){.type = 'I', .integer = bytes.I};
    case 'l':
    case 'q': return (TqNumberValue){.type = 'q', .integer = bytes.q};
    case 'L':
    case 'Q': return (TqNumberValue){.type = 'Q', .integer = bytes.q};
    case 'f': return (TqNumberValue){.type = 'f', .real = bytes.f};
    case 'd': return (TqNumberValue){.type = 'd', .real = bytes.d};
    }
    TqRaise(TqInvalidArgument, "-[%s objCType]: '%s' is no type of a number", object_getClassName(object), type);
}

@implementation NSNumber

+ (instancetype)allocWithZone:(NSZone *)zone {
    return self == [NSNumber class] ? (id)&TqNumberPlaceholderObject : [super allocWithZone:zone];
}

- (CFTypeID)tq_typeID {
    return TqTypeNumber;
}

- (NSNumber *)initWithChar:(char)value {
    check_placeholder(self, _cmd);
    return (id)TqNumberCreate(NULL, (TqNumberValue){.type = 'c', .integer = (signed char)value});
}
+ (NSNumber *)numberWithChar:(char)value { return [[[self alloc] initWithChar:value] autorelease]; }

- (NSNumber *)initWithUnsignedChar:(unsigned char)value {
    check_placeholder(self, _cmd);
    return (id)TqNumberCreate(NULL, (TqNumberValue){.type = 's', .integer = value});
}
+ (NSNumber *)numberWithUnsignedChar:(unsigned char)value { return [[[self alloc] initWithUnsignedChar:value] autorelease]; }

- (NSNumber *)initWithShort:(short)value {
    check_placeholder(self, _cmd);
    return (id)TqNumberCreate(NULL, (TqNumberValue){.type = 's', .integer = value});
}
+ (NSNumber *)numberWithShort:(short)value { return [[[self alloc] initWithShort:value] autorelease]; }

- (NSNumber *)initWithUnsignedShort:(unsigned short)value {
    check_placeholder(self, _cmd);
    return (id)TqNumberCreate(NULL, (TqNumberValue){.type = 'i', .integer = value});
}
+ (NSNumber *)numberWithUnsignedShort:(unsigned short)value { return [[[self alloc] initWithUnsignedShort:value] autorelease]; }

- (NSNumber *)initWithInt:(int)value {
    check_placeholder(self, _cmd);
    return (id)TqNumberCreate(NULL, (TqNumberValue){.type = 'i', .integer = value});
}
+ (NSNumber *)numberWithInt:(int)value { return [[[self alloc] initWithInt:value] autorelease]; }

- (NSNumber *)initWithUnsignedInt:(unsigned int)value {
    check_placeholder(self, _cmd);
    return (id)TqNumberCreate(NULL, (TqNumberValue){.type = 'q', .integer = value});
}
+ (NSNumber *)numberWithUnsignedInt:(unsigned int)value { return [[[self alloc] initWithUnsignedInt:value] autorelease]; }

- (NSNumber *)initWithLong:(long)value {
    check_placeholder(self, _cmd);
    return (id)TqNumberCreate(NULL, (TqNumberValue){.type = 'q', .integer = value});
}
+ (NSNumber *)numberWithLong:(long)value { return [[[self alloc] initWithLong:value] autorelease]; }

- (NSNumber *)initWithUnsignedLong:(unsigned long)value {
    check_placeholder(self, _cmd);
    return (id)TqNumberCreateUnsigned(value);
}
+ (NSNumber *)numberWithUnsignedLong:(unsigned long)value { return [[[self alloc] initWithUnsignedLong:value] autorelease]; }

- (NSNumber *)initWithLongLong:(long long)value {
    check_placeholder(self, _cmd);
    return (id)TqNumberCreate(NULL, (TqNumberValue){.type = 'q', .integer = value});
}
+ (NSNumber *)numberWithLongLong:(long long)value { return [[[self alloc] initWithLongLong:value] autorelease]; }

- (NSNumber *)initWithUnsignedLongLong:(unsigned long long)value {
    check_placeholder(self, _cmd);
    return (id)TqNumberCreateUnsigned(value);
}
+ (NSNumber *)numberWithUnsignedLongLong:(unsigned long long)value { return [[[self alloc] initWithUnsignedLongLong:value] autorelease]; }

- (NSNumber *)initWithFloat:(float)value {
    check_placeholder(self, _cmd);
    return (id)TqNumberCreate(NULL, (TqNumberValue){.type = 'f', .real = value});
}
+ (NSNumber *)numberWithFloat:(float)value { return [[[self alloc] initWithFloat:value] autorelease]; }

- (NSNumber *)initWithDouble:(double)value {
    check_placeholder(self, _cmd);
    return (id)TqNumberCreate(NULL, (TqNumberValue){.type = 'd', .real = value});
}
+ (NSNumber *)numberWithDouble:(double)value { return [[[self alloc] initWithDouble:value] autorelease]; }

- (NSNumber *)initWithBool:(BOOL)value {
    check_placeholder(self, _cmd);
    return (id)(value ? kCFBooleanTrue : kCFBooleanFalse);
}
+ (NSNumber *)numberWithBool:(BOOL)value { return [[[self alloc] initWithBool:value] autorelease]; }

- (NSNumber *)initWithInteger:(NSInteger)value {
    check_placeholder(self, _cmd);
    return (id)TqNumberCreate(NULL, (TqNumberValue){.type = 'q', .integer = value});
}
+ (NSNumber *)numberWithInteger:(NSInteger)value { return [[[self alloc] initWithInteger:value] autorelease]; }

- (NSNumber *)initWithUnsignedInteger:(NSUInteger)value {
    check_placeholder(self, _cmd);
    return (id)TqNumberCreateUnsigned(value);
}
+ (NSNumber *)numberWithUnsignedInteger:(NSUInteger)value { return [[[self alloc] initWithUnsignedInteger:value] autorelease]; }

- (char)charValue { return (char)TqAsInt64(TqNumberGet(self)); }
- (unsigned char)unsignedCharValue { return (unsigned char)TqAsInt64(TqNumberGet(self)); }
- (short)shortValue { return (short)TqAsInt64(TqNumberGet(self)); }
- (unsigned short)unsignedShortValue { return (unsigned short)TqAsInt64(TqNumberGet(self)); }
- (int)intValue { return (int)TqAsInt64(TqNumberGet(self)); }
- (unsigned int)unsignedIntValue { return (unsigned int)TqAsInt64(TqNumberGet(self)); }
- (long)longValue { return TqAsInt64(TqNumberGet(self)); }
- (unsigned long)unsignedLongValue { return TqAsUInt64(TqNumberGet(self)); }
- (long long)longLongValue { return TqAsInt64(TqNumberGet(self)); }
- (unsigned long long)unsignedLongLongValue { return TqAsUInt64(TqNumberGet(self)); }
- (float)floatValue { return (float)TqAsDouble(TqNumberGet(self)); }
- (double)doubleValue { return TqAsDouble(TqNumberGet(self)); }
- (BOOL)boolValue { return CFBooleanGetValue((CFBooleanRef)self); }
- (NSInteger)integerValue { return TqAsInt64(TqNumberGet(self)); }
- (NSUInteger)unsignedIntegerValue { return TqAsUInt64(TqNumberGet(self)); }

- (const char *)objCType {
    TqNumberValue value;
    if (TqNumberGetOwnValue(self, &value))
        switch (value.type) {
        case 'c': return "c";
        case 's': return "s";
        case 'i': return "i";
        case 'I': return "I";
        case 'q': return "q";
        case 'L': return "L";
        case 'Q': return "Q";
        case 'f': return "f";
        case 'd': return "d";
        }
    return [super objCType];
}

- (void)getValue:(void *)pointer {
    TqNumberValue value;
    if (!TqNumberGetOwnValue(self, &value)) {
        [super getValue:pointer];
        return;
    }
    switch (value.type) {
    case 'c': *(char *)pointer = (char)value.integer; break;
    case 's': *(short *)pointer = (short)value.integer; break;
    case 'i':
    case 'I': *(int *)pointer = (int)value.integer; break;
    case 'f': *(float *)pointer = (float)value.real; break;
    case 'd': *(double *)pointer = value.real; break;
    default: *(int64_t *)pointer = value.integer; break;
    }
}

- (NSComparisonResult)compare:(NSNumber *)otherNumber {
    if (!otherNumber)
        TqRaise(TqInvalidArgument, "*** -[%s compare:]: nil argument", object_getClassName(self));
    return (NSComparisonResult)TqCompareNumbers(TqNumberGet(self), TqNumberGet(otherNumber));
}

- (BOOL)isEqualToNumber:(NSNumber *)number {
    return [self compare:number] == NSOrderedSame;
}

- (BOOL)isEqual:(id)object {
    return self == object || (object && [object isKindOfClass:[NSNumber class]] && [self isEqualToNumber:object]);
}

- (NSUInteger)hash {
    return TqHashNumber(TqNumberGet(self));
}

@end

@implementation TqNumberPlaceholder
- (instancetype)init { return nil; }
TQ_NEVER_COUNTED
@end

@implementation TqBoolean
- (CFTypeID)tq_typeID { return TqTypeBoolean; }
TQ_NEVER_COUNTED
@end

@interface TqNumber : NSNumber
@end

@implementation TqNumber
- (void)dealloc {
    TqDestroy(self);
    return;
    [super dealloc]; /* not reached: TqDestroy has ended the object */
}
@end

/* ---- The compiler's constants (docs/lld/constants.md §2). None declares a field. */

@interface TqConstantNumber : NSNumber
@end

@implementation TqConstantNumber
+ (instancetype)allocWithZone:(NSZone *)zone {
    (void)zone;
    TqFail("+[%s alloc]: the class has only the compiler's instances", class_getName(self));
}
TQ_NEVER_COUNTED
@end

TQ_PUBLIC_CLASS
@interface NSConstantIntegerNumber : TqConstantNumber
@end
@implementation NSConstantIntegerNumber
@end

TQ_PUBLIC_CLASS
@interface NSConstantFloatNumber : TqConstantNumber
@end
@implementation NSConstantFloatNumber
@end

TQ_PUBLIC_CLASS
@interface NSConstantDoubleNumber : TqConstantNumber
@end
@implementation NSConstantDoubleNumber
@end
