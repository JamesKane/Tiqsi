/* SPDX-License-Identifier: BSD-2-Clause */
#include <math.h>
#include <string.h>

#include "TqConstants.h"
#include "TqNumbers.h"
#include "TqRuntime.h"

TQ_DECLARE_CLASS(TqNumber);
TQ_DECLARE_CLASS(TqBoolean);
TQ_DECLARE_CLASS(NSConstantIntegerNumber);
TQ_DECLARE_CLASS(NSConstantFloatNumber);
TQ_DECLARE_CLASS(NSConstantDoubleNumber);

typedef struct {
    TqInstance base;
    TqNumberValue value;
} TqNumberLayout;

/* The Mach-O compiler refers to the two objects themselves (docs/lld/constants.md §5). */
struct __CFBoolean {
    TqInstance base;
};
CF_EXPORT const struct __CFBoolean __kCFBooleanTrue, __kCFBooleanFalse;
const struct __CFBoolean __kCFBooleanTrue = {{TQ_CLASS_ADDRESS(TqBoolean), TqTypeBoolean}};
const struct __CFBoolean __kCFBooleanFalse = {{TQ_CLASS_ADDRESS(TqBoolean), TqTypeBoolean}};
const CFBooleanRef kCFBooleanTrue = &__kCFBooleanTrue;
const CFBooleanRef kCFBooleanFalse = &__kCFBooleanFalse;

TQ_DECLARE_CLASS(TqNumberPlaceholder);
TQ_DECLARE_CLASS(TqValuePlaceholder);
const TqInstance TqNumberPlaceholderObject = {TQ_CLASS_ADDRESS(TqNumberPlaceholder), TqTypeNumber};
const TqInstance TqValuePlaceholderObject = {TQ_CLASS_ADDRESS(TqValuePlaceholder), TqTypeObject};

/* ---- Values */

bool TqNumberGetOwnValue(CFTypeRef number, TqNumberValue *value) {
    void *class = object_getClass((id)number);
    if (class == TQ_CLASS_ADDRESS(TqNumber)) {
        *value = ((const TqNumberLayout *)number)->value;
    } else if (class == TQ_CLASS_ADDRESS(TqBoolean)) {
        *value = (TqNumberValue){.type = 'c', .integer = number == (CFTypeRef)&__kCFBooleanTrue};
    } else if (class == TQ_CLASS_ADDRESS(NSConstantIntegerNumber)) {
        const TqConstantIntegerLayout *layout = number;
        *value = (TqNumberValue){.type = layout->type[0], .integer = layout->value};
    } else if (class == TQ_CLASS_ADDRESS(NSConstantDoubleNumber)) {
        *value = (TqNumberValue){.type = 'd', .real = ((const TqConstantDoubleLayout *)number)->value};
    } else if (class == TQ_CLASS_ADDRESS(NSConstantFloatNumber)) {
        *value = (TqNumberValue){.type = 'f', .real = ((const TqConstantFloatLayout *)number)->value};
    } else {
        return false;
    }
    return true;
}

TqNumberValue TqNumberGet(CFTypeRef number) {
    TqNumberValue value;
    return TqNumberGetOwnValue(number, &value) ? value : TqSendNumberValue(number);
}

/* What does not fit, and what is no number, becomes what the processor's conversion makes of it, as on a
   Mac. C leaves it undefined. */
static int64_t real_to_int64(double real) {
    if (real >= -0x1p63 && real < 0x1p63)
        return (int64_t)real;
#ifdef __aarch64__
    return isnan(real) ? 0 : real < 0 ? INT64_MIN : INT64_MAX;
#else
    return INT64_MIN;
#endif
}

int64_t TqAsInt64(TqNumberValue value) {
    return TqIsReal(value) ? real_to_int64(value.real) : value.integer;
}

uint64_t TqAsUInt64(TqNumberValue value) {
    if (TqIsReal(value) && value.real >= 0x1p63)
        return value.real < 0x1p64 ? (uint64_t)value.real : UINT64_MAX;
    return (uint64_t)TqAsInt64(value);
}

double TqAsDouble(TqNumberValue value) {
    if (TqIsReal(value))
        return value.real;
    return TqIsLarge(value) ? (double)(uint64_t)value.integer : (double)value.integer;
}

/* One that is no number is equal to itself, below zero and all above it, and above all below zero. */
int TqCompareNumbers(TqNumberValue a, TqNumberValue b) {
    if (!TqIsReal(a) && !TqIsReal(b)) {
        if (TqIsLarge(a) != TqIsLarge(b))
            return TqIsLarge(a) ? 1 : -1;
        return (a.integer > b.integer) - (a.integer < b.integer);
    }
    double x = TqAsDouble(a), y = TqAsDouble(b);
    if (isnan(x))
        return isnan(y) ? 0 : y < 0 ? 1 : -1;
    if (isnan(y))
        return x < 0 ? -1 : 1;
    return (x > y) - (x < y);
}

/* Equal numbers of different types have one hash. */
CFHashCode TqHashNumber(TqNumberValue value) {
    uint64_t bits;
    if (!TqIsReal(value))
        bits = (uint64_t)value.integer;
    else if (value.real >= -0x1p63 && value.real < 0x1p64 && value.real == trunc(value.real))
        bits = TqAsUInt64(value);
    else
        memcpy(&bits, &value.real, sizeof bits);
    return bits * 0x9E3779B97F4A7C15u;
}

/* ---- Booleans */

CFTypeID CFBooleanGetTypeID(void) {
    return TqTypeBoolean;
}

Boolean CFBooleanGetValue(CFBooleanRef boolean) {
    if (boolean == kCFBooleanTrue || boolean == kCFBooleanFalse)
        return boolean == kCFBooleanTrue;
    TqNumberValue value = TqNumberGet(boolean);
    return TqIsReal(value) ? value.real != 0 : value.integer != 0;
}

/* ---- Numbers */

CFTypeID CFNumberGetTypeID(void) {
    return TqTypeNumber;
}

CFNumberRef TqNumberCreate(CFAllocatorRef allocator, TqNumberValue value) {
    TqNumberLayout *number = TqCreate(allocator, TQ_CLASS_ADDRESS(TqNumber), TqTypeNumber, sizeof *number);
    if (number)
        number->value = value;
    return (CFNumberRef)number;
}

CFNumberRef TqNumberCreateUnsigned(uint64_t value) {
    return TqNumberCreate(NULL, (TqNumberValue){.type = value > INT64_MAX ? 'Q' : 'q', .integer = (int64_t)value});
}

/* The encoding of a type, or 0. */
static char encoding_of(CFNumberType type) {
    static const char encodings[] = {0,   'c', 's', 'i', 'q', 'f', 'd', 'c', 's',
                                     'i', 'q', 'q', 'f', 'd', 'q', 'q', 'd'};
    return type > 0 && type <= kCFNumberMaxType ? encodings[type] : 0;
}

CFNumberRef CFNumberCreate(CFAllocatorRef allocator, CFNumberType type, const void *pointer) {
    TqNumberValue value = {.type = encoding_of(type)};
    switch (value.type) {
    case 'c': value.integer = *(const int8_t *)pointer; break;
    case 's': value.integer = *(const int16_t *)pointer; break;
    case 'i': value.integer = *(const int32_t *)pointer; break;
    case 'q': value.integer = *(const int64_t *)pointer; break;
    case 'f': value.real = *(const float *)pointer; break;
    case 'd': value.real = *(const double *)pointer; break;
    default: TqFail("CFNumberCreate() of the type %ld", type);
    }
    return TqNumberCreate(allocator, value);
}

CFNumberType CFNumberGetType(CFNumberRef number) {
    TqNumberValue value = TqNumberGet(number);
    /* A number of ours answers a type of fixed size, and another the C type that it names. */
    bool ours = TQ_IS(number, TqNumber);
    switch (value.type) {
    case 'c': return ours ? kCFNumberSInt8Type : kCFNumberCharType;
    case 's': return ours ? kCFNumberSInt16Type : kCFNumberShortType;
    case 'i': return ours ? kCFNumberSInt32Type : kCFNumberIntType;
    case 'I': return kCFNumberIntType;
    case 'q': return ours ? kCFNumberSInt64Type : kCFNumberLongLongType;
    case 'f': return ours ? kCFNumberFloat32Type : kCFNumberFloatType;
    case 'd': return ours ? kCFNumberFloat64Type : kCFNumberDoubleType;
    default: return kCFNumberSInt64Type;
    }
}

Boolean CFNumberIsFloatType(CFNumberRef number) {
    return TqIsReal(TqNumberGet(number));
}

/* Whether a number of ours keeps its value in the type asked for. A Mac says so of an integer in every
   integer type. */
static bool is_kept(TqNumberValue value, char type) {
    if (type != 'f' && type != 'd')
        return !TqIsReal(value) || value.real == trunc(value.real);
    if (!TqIsReal(value))
        return !TqIsLarge(value);
    return type == 'd' || isnan(value.real) || (double)(float)value.real == value.real;
}

Boolean CFNumberGetValue(CFNumberRef number, CFNumberType type, void *pointer) {
    TqNumberValue value = TqNumberGet(number);
    char wanted = encoding_of(type);
    switch (wanted) {
    case 'c': *(int8_t *)pointer = (int8_t)TqAsInt64(value); break;
    case 's': *(int16_t *)pointer = (int16_t)TqAsInt64(value); break;
    case 'i': *(int32_t *)pointer = (int32_t)TqAsInt64(value); break;
    case 'q': *(int64_t *)pointer = TqAsInt64(value); break;
    case 'f': *(float *)pointer = (float)TqAsDouble(value); break;
    case 'd': *(double *)pointer = TqAsDouble(value); break;
    default: TqFail("CFNumberGetValue() of the type %ld", type);
    }
    return !TQ_IS(number, TqNumber) || is_kept(value, wanted);
}

CFComparisonResult CFNumberCompare(CFNumberRef number, CFNumberRef other, void *context) {
    (void)context;
    return (CFComparisonResult)TqCompareNumbers(TqNumberGet(number), TqNumberGet(other));
}
