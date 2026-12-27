/* SPDX-License-Identifier: BSD-2-Clause */
/* The value of a number, whatever holds it (docs/lld/instances.md §6). */
#ifndef TQ_NUMBERS_H
#define TQ_NUMBERS_H

#include "TqInternal.h"

typedef struct {
    char type; /* its encoding: c s i q f d, and I L Q for an unsigned one */
    union {
        int64_t integer; /* an unsigned one in the same bits */
        double real;
    };
} TqNumberValue;

static inline bool TqIsReal(TqNumberValue value) {
    return value.type == 'f' || value.type == 'd';
}

/* Above the range of int64_t. */
static inline bool TqIsLarge(TqNumberValue value) {
    return (value.type == 'Q' || value.type == 'L') && value.integer < 0;
}

/* False if the number's class is not one of ours. */
bool TqNumberGetOwnValue(CFTypeRef number, TqNumberValue *value);
/* Any number, a program's own by its methods. */
TqNumberValue TqNumberGet(CFTypeRef number);
TqNumberValue TqSendNumberValue(CFTypeRef number);

int64_t TqAsInt64(TqNumberValue value);
uint64_t TqAsUInt64(TqNumberValue value);
double TqAsDouble(TqNumberValue value);
int TqCompareNumbers(TqNumberValue a, TqNumberValue b);
CFHashCode TqHashNumber(TqNumberValue value);

/* Of one of the types c s i q Q f d. */
CFNumberRef TqNumberCreate(CFAllocatorRef allocator, TqNumberValue value);
CFNumberRef TqNumberCreateUnsigned(uint64_t value);

/* The one instance that +alloc of NSNumber and of NSValue gives. Its init methods give another object in
   its place. */
extern const TqInstance TqNumberPlaceholderObject, TqValuePlaceholderObject;

/* The bytes and the alignment of a value with this encoding. False if it is none that has a size. */
bool TqEncodingSize(const char *type, size_t *size, size_t *alignment);
/* The place after the first type of several, or NULL. */
const char *TqEncodingEnd(const char *type, size_t *size, size_t *alignment);

#endif
