/* SPDX-License-Identifier: BSD-2-Clause */
/* Calls made, and caught, by a method's type encoding (docs/lld/forwarding.md §1). */
#ifndef TQ_CALL_H
#define TQ_CALL_H

#include <stdbool.h>
#include <stddef.h>

#include "TqInternal.h"

typedef struct {
    const char *type; /* with its qualifiers, without its place in a frame */
    size_t size;
    size_t place; /* in the block of an invocation */
    char kind;    /* the first character after the qualifiers, and 'b' for a block */
} TqCallPart;

/* Kept for ever, and one for each list of types. */
typedef struct TqCallShape {
    unsigned count; /* of the arguments: parts 1 to count. Part 0 is the result */
    TqCallPart *parts;
    size_t block; /* the size of all parts, each at its place */
    size_t frame;
    void *prepared;         /* NULL if libffi cannot call this */
    struct TqCallShape *next;
    const char *types;
    const void *signature;  /* the NSMethodSignature, once there is one */
    void (*forwarder)(void); /* what a message with no method is sent to */
} TqCallShape;

/* NULL, with the place that cannot be read, if there is one. */
TQ_SHARED TqCallShape *TqCallShapeFor(const char *types, const char **fault);
/* The result has the size of part 0. False if this cannot be called. */
TQ_SHARED bool TqCallMake(const TqCallShape *shape, void (*function)(void), void *result, void **arguments);

typedef void (*TqCallHandler)(const TqCallShape *shape, const void *context, void *result, void **arguments);
/* A function of that shape, for ever. NULL if there can be none. */
TQ_SHARED void (*TqCallCatch(const TqCallShape *shape, TqCallHandler handler, const void *context))(void);

/* The function for a message that the receiver has no method for, or an exception. */
void (*TqForwarderFor(void *receiver, const void *selector))(void);

#endif
