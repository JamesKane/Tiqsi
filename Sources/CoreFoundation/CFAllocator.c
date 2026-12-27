/* SPDX-License-Identifier: BSD-2-Clause */
#include <stdlib.h>

#include "TqInternal.h"
#include "TqRuntime.h"

typedef struct {
    TqInstance base;
    CFAllocatorContext context;
} TqAllocator;

TQ_DECLARE_CLASS(TqMadeAllocator);
TQ_DECLARE_CLASS(TqStaticAllocator);

static void *system_allocate(CFIndex size, CFOptionFlags hint, void *info) {
    (void)hint, (void)info;
    return malloc((size_t)size);
}

static void *system_reallocate(void *memory, CFIndex size, CFOptionFlags hint, void *info) {
    (void)hint, (void)info;
    return realloc(memory, (size_t)size);
}

static void system_deallocate(void *memory, void *info) {
    (void)info;
    free(memory);
}

#define SYSTEM                                                                                      \
    {{TQ_CLASS_ADDRESS(TqStaticAllocator), TqTypeAllocator},                                        \
     {.allocate = system_allocate, .reallocate = system_reallocate, .deallocate = system_deallocate}}

static TqAllocator system_default = SYSTEM, with_malloc = SYSTEM, with_malloc_zone = SYSTEM;
/* It allocates nothing and frees nothing. */
static TqAllocator null = {{TQ_CLASS_ADDRESS(TqStaticAllocator), TqTypeAllocator}, {0}};

const CFAllocatorRef kCFAllocatorDefault = NULL;
const CFAllocatorRef kCFAllocatorSystemDefault = (CFAllocatorRef)&system_default;
const CFAllocatorRef kCFAllocatorMalloc = (CFAllocatorRef)&with_malloc;
const CFAllocatorRef kCFAllocatorMallocZone = (CFAllocatorRef)&with_malloc_zone;
const CFAllocatorRef kCFAllocatorNull = (CFAllocatorRef)&null;

CFAllocatorRef CFAllocatorGetDefault(void) {
    return kCFAllocatorSystemDefault;
}

CFAllocatorRef CFAllocatorCreate(CFAllocatorRef allocator, CFAllocatorContext *context) {
    TqAllocator *made = TqCreate(allocator, TQ_CLASS_ADDRESS(TqMadeAllocator), TqTypeAllocator, sizeof *made);
    if (!made)
        return NULL;
    made->context = *context;
    if (context->retain)
        made->context.info = (void *)context->retain(context->info);
    return (CFAllocatorRef)made;
}

/* The dealloc of TqMadeAllocator. */
void TqAllocatorEnd(void *object) {
    CFAllocatorContext context = ((TqAllocator *)object)->context;
    TqDestroy(object);
    if (context.release)
        context.release(context.info);
}

bool TqAllocatorIsStatic(CFAllocatorRef allocator) {
    return !allocator || TQ_IS(allocator, TqStaticAllocator);
}

static const CFAllocatorContext *context_of(CFAllocatorRef allocator) {
    return &((const TqAllocator *)(allocator ? allocator : kCFAllocatorSystemDefault))->context;
}

void *TqAllocate(CFAllocatorRef allocator, size_t size) {
    const CFAllocatorContext *context = context_of(allocator);
    return context->allocate && size ? context->allocate((CFIndex)size, 0, context->info) : NULL;
}

void TqDeallocate(CFAllocatorRef allocator, void *memory) {
    const CFAllocatorContext *context = context_of(allocator);
    if (context->deallocate && memory)
        context->deallocate(memory, context->info);
}

void *TqAllocatorInfo(CFAllocatorRef allocator) {
    return context_of(allocator)->info;
}

CFTypeID CFAllocatorGetTypeID(void) {
    return TqTypeAllocator;
}

void *CFAllocatorAllocate(CFAllocatorRef allocator, CFIndex size, CFOptionFlags hint) {
    const CFAllocatorContext *context = context_of(allocator);
    return context->allocate && size > 0 ? context->allocate(size, hint, context->info) : NULL;
}

/* As documented, with no memory it allocates, and with no size it frees. */
void *CFAllocatorReallocate(CFAllocatorRef allocator, void *memory, CFIndex size, CFOptionFlags hint) {
    const CFAllocatorContext *context = context_of(allocator);
    if (!memory)
        return CFAllocatorAllocate(allocator, size, hint);
    if (size <= 0) {
        TqDeallocate(allocator, memory);
        return NULL;
    }
    return context->reallocate ? context->reallocate(memory, size, hint, context->info) : NULL;
}

void CFAllocatorDeallocate(CFAllocatorRef allocator, void *memory) {
    TqDeallocate(allocator, memory);
}
