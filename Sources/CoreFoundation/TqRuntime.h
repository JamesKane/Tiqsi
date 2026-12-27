/* SPDX-License-Identifier: BSD-2-Clause */
/* What the two builds do differently, and the one file that names a runtime or an object format
   (docs/requirements/binary-interface.md §1). */
#ifndef TQ_RUNTIME_H
#define TQ_RUNTIME_H

#include <objc/runtime.h>

#ifdef __APPLE__

#define TQ_DEFINES_NSOBJECT 0
#define TQ_HAS_PACKED_STRINGS 0

/* Exported by libobjc and part of its interface with every compiled program. */
extern id objc_retain(id object);
extern void objc_release(id object);

#else

#include <objc/hooks.h>
#include <objc/objc-arc.h>

#define TQ_DEFINES_NSOBJECT 1

/* The compiler packs an ASCII string of up to eight characters into the pointer, with this tag
   (docs/lld/constants.md §2.1). */
#define TQ_HAS_PACKED_STRINGS 1
#define TQ_PACKED_STRING_TAG 4

#endif

#endif
