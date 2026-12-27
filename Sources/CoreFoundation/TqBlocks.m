/* SPDX-License-Identifier: BSD-2-Clause */
/* A block as an object (docs/lld/nsobject.md §7). The runtime has its classes, and we what it leaves out of them. */
#include "TqInternal.h"
#include "TqRuntime.h"

extern void *_Block_copy(const void *block);
extern void _Block_release(const void *block);
extern void *_NSConcreteStackBlock[];
#ifdef __APPLE__
extern void *_NSConcreteGlobalBlock[], *_NSConcreteMallocBlock[], *_NSConcreteAutoBlock[];
#else
extern BOOL objc_create_block_classes_as_subclasses_of(Class super);
#endif

static id copy(id self, SEL selector) {
    (void)selector;
    return _Block_copy(self);
}
static id copy_with_zone(id self, SEL selector, NSZone *zone) {
    (void)selector, (void)zone;
    return _Block_copy(self);
}

#ifndef __APPLE__
/* A block on the stack is not counted. */
static id retain(id self, SEL selector) {
    (void)selector;
    return (void *)object_getClass(self) == (void *)_NSConcreteStackBlock ? self : _Block_copy(self);
}
static void release(id self, SEL selector) {
    (void)selector;
    if ((void *)object_getClass(self) != (void *)_NSConcreteStackBlock)
        _Block_release(self);
}
#endif

static void add(Class class) {
    class_addMethod(class, @selector(copy), (IMP)(void *)copy, "@@:");
    class_addMethod(class, @selector(copyWithZone:), (IMP)(void *)copy_with_zone, "@@:^v");
}

/* class_addMethod leaves what the class has. */
void TqCompleteBlocks(void) {
#ifdef __APPLE__
    /* Four classes below NSObject, with no NSBlock over them. */
    void *classes[] = {_NSConcreteStackBlock, _NSConcreteGlobalBlock, _NSConcreteMallocBlock, _NSConcreteAutoBlock};
    for (int i = 0; i < 4; i++)
        add((Class)classes[i]);
#else
    objc_create_block_classes_as_subclasses_of([NSObject class]);
    Class class = objc_getClass("_NSBlock");
    class_addMethod(class, @selector(retain), (IMP)(void *)retain, "@@:");
    class_addMethod(class, @selector(release), (IMP)(void *)release, "v@:");
    add(class);
#endif
}
