/* SPDX-License-Identifier: BSD-2-Clause */
/* Making and ending the objects of CoreFoundation (docs/lld/instances.md §3, §4). */
#include <string.h>

#include "TqInternal.h"
#include "TqRuntime.h"

#if TQ_PLACES_INSTANCES

/* In the memory of a program's allocator, before the object. */
typedef struct {
    CFAllocatorRef allocator;
    uint64_t unused; /* objects are aligned to 16 bytes */
} TqPrefix;

static void *place(CFAllocatorRef allocator, Class class, size_t size) {
    TqPrefix *prefix = TqAllocate(allocator, sizeof(TqPrefix) + size);
    if (!prefix)
        return NULL;
    memset(prefix, 0, sizeof(TqPrefix) + size);
    prefix->allocator = CFRetain(allocator);
    return objc_constructInstance(class, prefix + 1);
}

static void end(void *object) {
    TqPrefix *prefix = (TqPrefix *)object - 1;
    CFAllocatorRef allocator = prefix->allocator;
    objc_destructInstance((id)object);
    TqDeallocate(allocator, prefix);
    CFRelease(allocator);
}

#else

/* The runtime allocates every object, and we remember the allocator beside it. */
static const char allocator_key;

static void *place(CFAllocatorRef allocator, Class class, size_t size) {
    id object = class_createInstance(class, size - class_getInstanceSize(class));
    if (object)
        objc_setAssociatedObject(object, &allocator_key, (id)CFRetain(allocator), OBJC_ASSOCIATION_ASSIGN);
    return object;
}

static void end(void *object) {
    CFAllocatorRef allocator = (CFAllocatorRef)objc_getAssociatedObject((id)object, &allocator_key);
    object_dispose((id)object);
    CFRelease(allocator);
}

#endif

void *TqCreate(CFAllocatorRef allocator, void *class, CFTypeID type, size_t size) {
    bool is_static = TqAllocatorIsStatic(allocator);
    if (allocator == kCFAllocatorNull)
        return NULL;
    TqInstance *object = is_static ? class_createInstance(class, size - class_getInstanceSize(class))
                                   : place(allocator, class, size);
    if (object)
        object->info = type | (is_static ? 0 : TqInstanceHasAllocator);
    return object;
}

void TqDestroy(void *object) {
    if (((TqInstance *)object)->info & TqInstanceHasAllocator)
        end(object);
    else
        object_dispose((id)object);
}

/* Whether TqCreate made it is told by the name of its class: names that begin with Tq and a capital are ours
   (docs/lld/instances.md §2). */
CFAllocatorRef TqAllocatorOf(const void *object) {
    if (!object)
        return kCFAllocatorSystemDefault;
    const char *name = class_getName(object_getClass((id)object));
    bool made = strncmp(name, "Tq", 2) == 0 && name[2] >= 'A' && name[2] <= 'Z' && strcmp(name, "TqPackedString") != 0;
    if (!made || !(((const TqInstance *)object)->info & TqInstanceHasAllocator))
        return kCFAllocatorSystemDefault;
#if TQ_PLACES_INSTANCES
    return ((const TqPrefix *)object - 1)->allocator;
#else
    return (CFAllocatorRef)objc_getAssociatedObject((id)object, &allocator_key);
#endif
}
