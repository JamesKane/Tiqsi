/* SPDX-License-Identifier: BSD-2-Clause */
/* The layouts that the compilers fix (docs/lld/constants.md §2). They never change. */
#ifndef TQ_CONSTANTS_H
#define TQ_CONSTANTS_H

#include <stddef.h>
#include <stdint.h>

/* CFSTR() in both builds, and @"" on Mach-O. */
typedef struct {
    void *isa;
    uint32_t flags;
    const void *characters;
    int64_t length;
} TqCFConstantStringLayout;

enum { TqCFConstantStringIsUnits = 0x10 };

/* @"" on libobjc2, if it is not packed. */
typedef struct {
    void *isa;
    uint32_t flags;
    uint32_t length;
    uint32_t size;
    uint32_t hash;
    const void *characters;
} TqRuntimeConstantStringLayout;

enum { TqRuntimeConstantStringForm = 3, TqRuntimeConstantStringASCII = 0, TqRuntimeConstantStringUnits = 2 };

/* @1, @1.5f and @2.5 on Mach-O. */
typedef struct {
    void *isa;
    const char *type;
    int64_t value;
} TqConstantIntegerLayout;

typedef struct {
    void *isa;
    float value;
} TqConstantFloatLayout;

typedef struct {
    void *isa;
    double value;
} TqConstantDoubleLayout;

/* @[…] and @{…} of constants on Mach-O. */
typedef struct {
    void *isa;
    uint64_t count;
    const void *objects; /* an array of id */
} TqConstantArrayLayout;

typedef struct {
    void *isa;
    uint64_t options;
    uint64_t count;
    const void *keys;
    const void *objects;
} TqConstantDictionaryLayout;

enum { TqConstantDictionaryIsSorted = 1 };

_Static_assert(sizeof(void *) == 8, "64-bit systems only");
_Static_assert(offsetof(TqCFConstantStringLayout, characters) == 16, "fixed by the compiler");
_Static_assert(offsetof(TqCFConstantStringLayout, length) == 24, "fixed by the compiler");
_Static_assert(offsetof(TqRuntimeConstantStringLayout, characters) == 24, "fixed by the compiler");

#endif
