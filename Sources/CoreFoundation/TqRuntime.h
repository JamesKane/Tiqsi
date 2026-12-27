/* SPDX-License-Identifier: BSD-2-Clause */
/* What the two builds do differently, and the one file that names a runtime or an object format
   (docs/requirements/binary-interface.md §1). */
#ifndef TQ_RUNTIME_H
#define TQ_RUNTIME_H

#include <objc/runtime.h>

/* A class by its symbol, for C and for static objects: no message, and one comparison
   (docs/lld/instances.md §2). Not for a file that has the class's own @implementation. */
#ifdef __APPLE__
#define TQ_CLASS_SYMBOL(NAME) "_OBJC_CLASS_$_" #NAME
#else
#define TQ_CLASS_SYMBOL(NAME) "._OBJC_CLASS_" #NAME
#endif
#define TQ_DECLARE_CLASS(NAME) extern char TqClass_##NAME[] __asm__(TQ_CLASS_SYMBOL(NAME))
#define TQ_CLASS_ADDRESS(NAME) ((void *)TqClass_##NAME)
#define TQ_IS(object, NAME) ((void *)object_getClass((id)(object)) == TQ_CLASS_ADDRESS(NAME))

#ifdef __APPLE__

#include <objc/objc-exception.h>

#define TQ_DEFINES_NSOBJECT 0
#define TQ_HAS_PACKED_STRINGS 0

/* Exported by libobjc and part of its interface with every compiled program. */
extern id objc_retain(id object);
extern void objc_release(id object);
extern id objc_autorelease(id object);
extern id objc_loadWeak(id *place);
extern id objc_loadWeakRetained(id *place);
extern id objc_initWeak(id *place, id object);
extern id objc_storeWeak(id *place, id object);
extern void objc_destroyWeak(id *place);
extern void objc_moveWeak(id *to, id *from);
extern void *objc_autoreleasePoolPush(void);
extern void objc_autoreleasePoolPop(void *pool);

/* An object can be built in memory of ours (docs/lld/instances.md §3). */
#define TQ_PLACES_INSTANCES 1

#else

#define TQ_PLACES_INSTANCES 0

#include <objc/hooks.h>
#include <objc/objc-arc.h>
#include <objc/objc-exception.h>

#define TQ_DEFINES_NSOBJECT 1

/* The compiler packs an ASCII string of up to eight characters into the pointer, with this tag
   (docs/lld/constants.md §2.1). */
#define TQ_HAS_PACKED_STRINGS 1
#define TQ_PACKED_STRING_TAG 4

#endif

/* objc_msgSend as the function that the method is: its result, and its arguments after the selector. */
#define TQ_SEND(RESULT, ...) ((RESULT (*)(id, SEL __VA_OPT__(, ) __VA_ARGS__))(void *)objc_msgSend)

#endif
