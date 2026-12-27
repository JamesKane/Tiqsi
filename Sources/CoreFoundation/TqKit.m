/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/kit-interface.md §3, §4 */
#include <Kit/TiqsiKit.h>
#import <Foundation/NSString.h>

#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "TqInternal.h"
#include "TqRuntime.h"

_Static_assert(sizeof(TqKitObject) == sizeof(TqInstance), "one structure under two names");

/* The class of every kit's object without a face, and the methods of those with one. */
@interface TqKitInstance : NSObject
@end

typedef struct {
    TqKitType type;
    void *class; /* NULL until the first instance is made */
} TqEntry;

enum { TqBlockSize = 64, TqBlocks = (TqTypeEnd - TqTypeFirstOfKits) / TqBlockSize };

/* A block never moves, and an entry is whole before its type is given out: so reading takes no lock. */
static TqEntry *blocks[TqBlocks];
static CFTypeID count;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

static TqEntry *entry_of(CFTypeID type) {
    CFTypeID index = type - TqTypeFirstOfKits;
    return &blocks[index / TqBlockSize][index % TqBlockSize];
}

static CFTypeID type_of(const void *object) {
    return ((const TqInstance *)object)->info & 0xFFFF;
}

static CFTypeID refuse(const char *name, const char *why) {
    fprintf(stderr, "Tiqsi: TqKitRegister() of %s: %s\n", name ? name : "a type", why);
    return 0;
}

CFTypeID TqKitRegister(const TqKitType *type) {
    TqKitType known = {0};
    if (type->size < offsetof(TqKitType, finalize))
        return refuse(NULL, "its size is too small");
    memcpy(&known, type, type->size < sizeof known ? type->size : sizeof known);
    if (!known.name || !*known.name)
        return refuse(NULL, "it has no name");
    if (known.instance_size < sizeof(TqKitObject))
        return refuse(known.name, "an instance is smaller than TqKitObject");

    const char *why = NULL;
    CFTypeID made = 0;
    pthread_mutex_lock(&lock);
    for (CFTypeID i = 0; i < count && !why; i++)
        if (strcmp(entry_of(TqTypeFirstOfKits + i)->type.name, known.name) == 0)
            why = "the name is registered";
    if (!why && count == TqTypeEnd - TqTypeFirstOfKits)
        why = "there are too many types";
    TqEntry **block = &blocks[count / TqBlockSize];
    if (!why && !*block && !(*block = calloc(TqBlockSize, sizeof **block)))
        why = "there is no memory";
    if (!why) {
        made = TqTypeFirstOfKits + count++;
        entry_of(made)->type = known;
    }
    pthread_mutex_unlock(&lock);
    return why ? refuse(known.name, why) : made;
}

const char *TqKitTypeName(CFTypeID type) {
    if (type < TqTypeFirstOfKits || type - TqTypeFirstOfKits >= __atomic_load_n(&count, __ATOMIC_ACQUIRE))
        return NULL;
    return entry_of(type)->type.name;
}

/* A subclass of the face with the methods of TqKitInstance. */
static Class make_class(const TqKitType *type, Class face) {
    if (class_getInstanceSize(face) != sizeof(void *))
        TqFail("the class %s is the face of %s, and it or a class above it declares a field", type->face, type->name);
    char name[256];
    snprintf(name, sizeof name, "TqKit_%s", type->name);
    Class class = objc_allocateClassPair(face, name, 0);
    if (!class)
        TqFail("the class %s cannot be made", name);
    unsigned int methods;
    Method *list = class_copyMethodList([TqKitInstance class], &methods);
    for (unsigned int i = 0; i < methods; i++)
        class_addMethod(class, method_getName(list[i]), method_getImplementation(list[i]),
                        method_getTypeEncoding(list[i]));
    free(list);
    objc_registerClassPair(class);
    return class;
}

/* The face is looked up once, when the first instance is made. The lookup runs with no lock held, since a
   runtime may call out from it. */
static Class class_of(TqEntry *entry) {
    void *class = __atomic_load_n(&entry->class, __ATOMIC_ACQUIRE);
    if (class)
        return (Class)class;
    Class plain = [TqKitInstance class];
    Class face = entry->type.face ? objc_getClass(entry->type.face) : Nil;
    [face class]; /* the class has had its +initialize before the lock is taken */
    pthread_mutex_lock(&lock);
    class = entry->class;
    if (!class) {
        class = face ? make_class(&entry->type, face) : plain;
        __atomic_store_n(&entry->class, class, __ATOMIC_RELEASE);
    }
    pthread_mutex_unlock(&lock);
    return (Class)class;
}

void *TqKitCreate(CFAllocatorRef allocator, CFTypeID type, size_t extra) {
    if (type < TqTypeFirstOfKits || type - TqTypeFirstOfKits >= __atomic_load_n(&count, __ATOMIC_ACQUIRE))
        TqFail("TqKitCreate() of the type %lu, which no kit has registered", type);
    TqEntry *entry = entry_of(type);
    size_t size;
    if (__builtin_add_overflow(entry->type.instance_size, extra, &size))
        return NULL;
    return TqCreate(allocator, class_of(entry), type, size);
}

@implementation TqKitInstance

- (CFTypeID)tq_typeID {
    return type_of(self);
}

- (BOOL)isEqual:(id)object {
    if (self == object)
        return YES;
    const TqKitType *type = &entry_of(type_of(self))->type;
    return object && type->equal && CFGetTypeID((CFTypeRef)object) == type_of(self) && type->equal(self, object);
}

- (NSUInteger)hash {
    const TqKitType *type = &entry_of(type_of(self))->type;
    return type->hash ? type->hash(self) : (NSUInteger)self >> 4;
}

- (NSString *)description {
    const TqKitType *type = &entry_of(type_of(self))->type;
    if (type->copy_description)
        return [(NSString *)type->copy_description(self) autorelease];
    return [NSString stringWithFormat:@"<%s %p>", type->name, (void *)self];
}

- (void)dealloc {
    const TqKitType *type = &entry_of(type_of(self))->type;
    if (type->finalize)
        type->finalize(self);
    TqDestroy(self);
    return;
    [super dealloc]; /* not reached: TqDestroy has ended the object */
}

@end
