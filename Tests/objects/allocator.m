/* SPDX-License-Identifier: BSD-2-Clause */
/* A program's allocator (docs/lld/instances.md §3). */
#include "../Harness/tq.h"

#import <Foundation/Foundation.h>
#include <stdlib.h>

typedef struct {
    int allocated, freed, retained, released;
} Calls;

static const void *retain_info(const void *info) { ((Calls *)info)->retained++; return info; }
static void release_info(const void *info) { ((Calls *)info)->released++; }
static void *allocate(CFIndex size, CFOptionFlags hint, void *info) {
    (void)hint;
    ((Calls *)info)->allocated++;
    return malloc((size_t)size);
}
static void deallocate(void *memory, void *info) {
    ((Calls *)info)->freed++;
    free(memory);
}

static CFAllocatorRef make(Calls *calls) {
    CFAllocatorContext context = {.info = calls, .retain = retain_info, .release = release_info,
                                  .allocate = allocate, .deallocate = deallocate};
    return CFAllocatorCreate(NULL, &context);
}

/* It fits in no pointer. */
static const double not_packed = 1.2345678901234e200;

extern id objc_initWeak(id *location, id object);
extern id objc_loadWeak(id *location);
extern void objc_destroyWeak(id *location);

TEST(object_of_a_programs, "CFNumberCreate") {
    Calls calls = {0};
    CFAllocatorRef allocator = make(&calls);
    EXPECT_INT(calls.retained, 1);
    CFNumberRef number = CFNumberCreate(allocator, kCFNumberDoubleType, &not_packed);
    CFRelease(allocator); /* the number holds it */
    EXPECT_INT(calls.released, 0);
    CFRetain(number);
    CFRelease(number);
    EXPECT_REAL([(NSNumber *)number doubleValue], not_packed, 0);
    id weak;
    objc_initWeak(&weak, (id)number);
    @autoreleasepool { EXPECT_PTR(objc_loadWeak(&weak), number); }
    CFRelease(number);
    EXPECT_PTR(objc_loadWeak(&weak), NULL);
    objc_destroyWeak(&weak);
    EXPECT_INT(calls.released, 1);
}

TEST(memory_of_a_programs, "CFNumberCreate", LEFT_OUT(TQ_ELF, SEAM)) {
    Calls calls = {0};
    CFAllocatorRef allocator = make(&calls);
    CFNumberRef number = CFNumberCreate(allocator, kCFNumberDoubleType, &not_packed);
    EXPECT_INT(calls.allocated, 1);
    EXPECT_INT(calls.freed, 0);
    CFRelease(number);
    EXPECT_INT(calls.freed, 1);
    CFRelease(allocator);
}

TEST(defaults, "CFAllocatorGetDefault") {
    EXPECT(kCFAllocatorDefault == NULL);
    EXPECT_PTR(CFAllocatorGetDefault(), kCFAllocatorSystemDefault);
    CFNumberRef number = CFNumberCreate(kCFAllocatorMalloc, kCFNumberDoubleType, &not_packed);
    EXPECT_REAL([(NSNumber *)number doubleValue], not_packed, 0);
    CFRelease(number);
}

TEST(collectable, "CFMakeCollectable") {
    EXPECT_PTR(CFMakeCollectable(NULL), NULL);
    EXPECT_PTR(CFMakeCollectable(kCFNull), kCFNull);
}
