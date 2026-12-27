/* SPDX-License-Identifier: BSD-2-Clause */
/* What coding, its proxies and observing use of each other (docs/lld/key-value.md). */
#ifndef TQ_KEY_VALUE_H
#define TQ_KEY_VALUE_H

#import <Foundation/Foundation.h>
#include <stdbool.h>

#include "TqCall.h"
#include "TqRuntime.h"

typedef enum { TqAccessMethod = 1, TqAccessField, TqAccessArray, TqAccessSet } TqAccessKind;

/* How a class reads or writes a key. Kept for ever. */
typedef struct {
    TqAccessKind kind;
    SEL selector;
    const TqCallShape *shape; /* of the method */
    char type;                /* the kind of the value, as in TqCallPart */
    const char *encoding;     /* of the value, without the names of a structure's fields */
    size_t size;
    ptrdiff_t offset; /* of the field */
    Ivar field;
    bool counted; /* the runtime does not count the field's object, so we do */
} TqAccess;

const TqAccess *TqReading(Class class, NSString *key);
const TqAccess *TqWriting(Class class, NSString *key);

/* A selector with the key, its first letter large where the format has %K, in the class, or NULL. The format is
   as "insertObject:in%KAtIndex:", and %k is the key as it is. */
SEL TqKeySelector(Class class, const char *format, NSString *key);
bool TqKeyNamed(char *name, size_t size, const char *format, NSString *key);

/* Writes by an implementation of this class of the object, and tells nobody. */
void TqWrite(id object, Class class, const TqAccess *access, id value, NSString *key);

NSArray *TqKeyValueArray(id object, NSString *key);
NSSet *TqKeyValueSet(id object, NSString *key);

/* The object's class without the one that observing has made. */
Class TqOriginalClass(id object);
/* Whether a change of the key is to be announced by who makes it. */
bool TqAnnounces(id object, NSString *key);

#endif
