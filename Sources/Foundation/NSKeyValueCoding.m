/* SPDX-License-Identifier: BSD-2-Clause */
/* Key-value coding (docs/lld/key-value.md §1, §2). */
#include "TqKeyValue.h"

#include <math.h>
#include <objc/message.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#include "TqInternal.h"

NSExceptionName const NSUndefinedKeyException = @"NSUnknownKeyException";
NSKeyValueOperator const NSAverageKeyValueOperator = @"avg";
NSKeyValueOperator const NSCountKeyValueOperator = @"count";
NSKeyValueOperator const NSDistinctUnionOfArraysKeyValueOperator = @"distinctUnionOfArrays";
NSKeyValueOperator const NSDistinctUnionOfObjectsKeyValueOperator = @"distinctUnionOfObjects";
NSKeyValueOperator const NSDistinctUnionOfSetsKeyValueOperator = @"distinctUnionOfSets";
NSKeyValueOperator const NSMaximumKeyValueOperator = @"max";
NSKeyValueOperator const NSMinimumKeyValueOperator = @"min";
NSKeyValueOperator const NSSumKeyValueOperator = @"sum";
NSKeyValueOperator const NSUnionOfArraysKeyValueOperator = @"unionOfArrays";
NSKeyValueOperator const NSUnionOfObjectsKeyValueOperator = @"unionOfObjects";
NSKeyValueOperator const NSUnionOfSetsKeyValueOperator = @"unionOfSets";

/* ---- How a class has a key */

bool TqKeyNamed(char *name, size_t size, const char *format, NSString *key) {
    const char *text = [key UTF8String];
    size_t length = 0;
    if (!text || !*text)
        return false;
    for (const char *at = format; *at; at++) {
        if (*at != '%') {
            if (length + 1 >= size)
                return false;
            name[length++] = *at;
            continue;
        }
        size_t held = strlen(text);
        if (length + held >= size)
            return false;
        memcpy(name + length, text, held);
        if (*++at == 'K' && name[length] >= 'a' && name[length] <= 'z')
            name[length] -= 'a' - 'A';
        length += held;
    }
    name[length] = 0;
    return true;
}

SEL TqKeySelector(Class class, const char *format, NSString *key) {
    char name[512];
    if (!TqKeyNamed(name, sizeof name, format, key))
        return NULL;
    SEL selector = sel_registerName(name);
    return class_getInstanceMethod(class, selector) ? selector : NULL;
}

/* A value of this type can be an object. */
static bool is_known(char type) { return type && strchr("@b#cCBsSiIlLqQfd{", type); }

/* A method of so many arguments whose value, the result or the last argument, can be an object. */
static bool find_method(Class class, const char *format, NSString *key, unsigned arguments, TqAccess *access) {
    char name[512];
    if (!TqKeyNamed(name, sizeof name, format, key))
        return false;
    SEL selector = sel_registerName(name);
    Method method = class_getInstanceMethod(class, selector);
    const char *types = method ? method_getTypeEncoding(method) : NULL, *fault;
    const TqCallShape *shape = types ? TqCallShapeFor(types, &fault) : NULL;
    if (!shape || shape->count != arguments + 2)
        return false;
    const TqCallPart *value = &shape->parts[arguments ? arguments + 2 : 0];
    if (!is_known(value->kind) && !(value->kind == 'v' && !arguments))
        return false;
    *access = (TqAccess){.kind = TqAccessMethod, .selector = selector, .shape = shape, .type = value->kind, .encoding = value->type, .size = value->size};
    return true;
}

/* The encoding of a field has the names of a structure's members. */
static char *without_names(const char *type) {
    char *plain = strdup(type), *to = plain;
    for (const char *at = type; plain && *at; at++) {
        if (*at == '"') {
            const char *end = strchr(at + 1, '"');
            if (!end)
                break;
            at = end;
        } else
            *to++ = *at;
    }
    if (plain)
        *to = 0;
    return plain;
}

/* Whether who writes the field has to count its object. If the runtime knows how the field is declared, as in a class
   compiled with automatic counting, object_setIvar does what is right. */
static bool is_counted(Class class, Ivar field) {
#ifdef __APPLE__
    while (class && class_getInstanceVariable(class_getSuperclass(class), ivar_getName(field)) == field)
        class = class_getSuperclass(class);
    return !class_getIvarLayout(class) && !class_getWeakIvarLayout(class);
#else
    /* libobjc2 does not say it, but its object_setIvar only looks at the field: it is seen what that does. */
    (void)class;
    id object = [[NSObject alloc] init];
    char *memory = calloc(1, (size_t)ivar_getOffset(field) + sizeof(id));
    id *place = (id *)(void *)(memory + ivar_getOffset(field));
    object_setIvar((id)(void *)memory, field, object);
    bool counted = [object retainCount] == 1 && *place == object;
    object_setIvar((id)(void *)memory, field, nil);
    free(memory);
    [object release];
    return counted;
#endif
}

static bool find_field(Class class, NSString *key, TqAccess *access) {
    static const char *const formats[] = {"_%k", "_is%K", "%k", "is%K"};
    if (![(id)class accessInstanceVariablesDirectly])
        return false;
    for (size_t i = 0; i < sizeof formats / sizeof *formats; i++) {
        char name[512];
        Ivar field = TqKeyNamed(name, sizeof name, formats[i], key) ? class_getInstanceVariable(class, name) : NULL;
        const char *type = field ? ivar_getTypeEncoding(field) : NULL;
        while (type && *type && strchr("rA", *type))
            type++;
        if (!type || *type == 'b' || !is_known(*type)) /* here it is a field of bits */
            continue;
        NSUInteger size;
        *access = (TqAccess){.kind = TqAccessField, .type = type[0] == '@' && type[1] == '?' ? 'b' : type[0], .field = field,
                             .offset = ivar_getOffset(field), .encoding = without_names(type), .counted = is_counted(class, field)};
        NSGetSizeAndAlignment(access->encoding, &size, NULL);
        access->size = size;
        return true;
    }
    return false;
}

static bool find_reading(Class class, NSString *key, TqAccess *access) {
    static const char *const formats[] = {"get%K", "%k", "is%K", "_get%K", "_%k"};
    for (size_t i = 0; i < sizeof formats / sizeof *formats; i++)
        if (find_method(class, formats[i], key, 0, access))
            return true;
    if (TqKeySelector(class, "countOf%K", key)) {
        if (TqKeySelector(class, "objectIn%KAtIndex:", key) || TqKeySelector(class, "%kAtIndexes:", key)) {
            *access = (TqAccess){.kind = TqAccessArray};
            return true;
        }
        if (TqKeySelector(class, "enumeratorOf%K", key) && TqKeySelector(class, "memberOf%K:", key)) {
            *access = (TqAccess){.kind = TqAccessSet};
            return true;
        }
    }
    return find_field(class, key, access);
}

static bool find_writing(Class class, NSString *key, TqAccess *access) {
    static const char *const formats[] = {"set%K:", "_set%K:", "setIs%K:"};
    for (size_t i = 0; i < sizeof formats / sizeof *formats; i++)
        if (find_method(class, formats[i], key, 1, access))
            return true;
    return find_field(class, key, access);
}

typedef struct Known {
    Class class;
    NSString *key;
    bool writes;
    TqAccess access;
    struct Known *next;
} Known;
static Known *known[1024];
static pthread_rwlock_t lock = PTHREAD_RWLOCK_INITIALIZER;

static const TqAccess *access_for(Class class, NSString *key, bool writes) {
    Known **place = &known[(((uintptr_t)class >> 4) + [key hash] * 31 + writes) % 1024];
    pthread_rwlock_rdlock(&lock);
    Known *found = __atomic_load_n(place, __ATOMIC_ACQUIRE);
    pthread_rwlock_unlock(&lock);
    /* What is in the list stays there and does not change, so the key's own methods are called without the lock. */
    for (Known *each = found; each; each = each->next)
        if (each->class == class && each->writes == writes && [each->key isEqualToString:key])
            return &each->access;
    TqAccess access;
    if (!(writes ? find_writing : find_reading)(class, key, &access))
        return NULL;
    Known *made = malloc(sizeof *made);
    if (!made)
        TqFail("no memory for a key of a class");
    *made = (Known){class, [key copy], writes, access, NULL};
    pthread_rwlock_wrlock(&lock);
    made->next = *place;
    __atomic_store_n(place, made, __ATOMIC_RELEASE); /* two threads may each add it, and both serve */
    pthread_rwlock_unlock(&lock);
    return &made->access;
}
const TqAccess *TqReading(Class class, NSString *key) { return access_for(class, key, false); }
const TqAccess *TqWriting(Class class, NSString *key) { return access_for(class, key, true); }

/* ---- Values and objects */

static id boxed(const TqAccess *access, const void *bytes) {
#define AS(type) (*(const type *)bytes)
    switch (access->type) {
    case '@': case 'b': case '#': return AS(id);
    case 'c': return [NSNumber numberWithChar:AS(char)];
    case 'C': return [NSNumber numberWithUnsignedChar:AS(unsigned char)];
    case 'B': return [NSNumber numberWithBool:AS(bool)];
    case 's': return [NSNumber numberWithShort:AS(short)];
    case 'S': return [NSNumber numberWithUnsignedShort:AS(unsigned short)];
    case 'i': case 'l': return [NSNumber numberWithInt:AS(int)];
    case 'I': case 'L': return [NSNumber numberWithUnsignedInt:AS(unsigned)];
    case 'q': return [NSNumber numberWithLongLong:AS(long long)];
    case 'Q': return [NSNumber numberWithUnsignedLongLong:AS(unsigned long long)];
    case 'f': return [NSNumber numberWithFloat:AS(float)];
    case 'd': return [NSNumber numberWithDouble:AS(double)];
    case '{': return [NSValue valueWithBytes:bytes objCType:access->encoding];
    default: return nil;
    }
#undef AS
}

/* bytes has room for access->size, and is aligned for anything. */
static void unboxed(const TqAccess *access, id value, void *bytes) {
#define AS(type) (*(type *)bytes)
    switch (access->type) {
    case '@': case 'b': case '#': AS(id) = value; break;
    case 'c': AS(char) = [value charValue]; break;
    case 'C': AS(unsigned char) = [value unsignedCharValue]; break;
    case 'B': AS(bool) = [value boolValue]; break;
    case 's': AS(short) = [value shortValue]; break;
    case 'S': AS(unsigned short) = [value unsignedShortValue]; break;
    case 'i': case 'l': AS(int) = [value intValue]; break;
    case 'I': case 'L': AS(unsigned) = [value unsignedIntValue]; break;
    case 'q': AS(long long) = [value longLongValue]; break;
    case 'Q': AS(unsigned long long) = [value unsignedLongLongValue]; break;
    case 'f': AS(float) = [value floatValue]; break;
    case 'd': AS(double) = [value doubleValue]; break;
    default: {
        /* A smaller value than what is asked for leaves zeros, and of a larger one the beginning is taken. */
        NSUInteger size;
        NSGetSizeAndAlignment([(NSValue *)value objCType], &size, NULL);
        memset(bytes, 0, access->size);
        if (size >= access->size) {
            char held[size + 1];
            [(NSValue *)value getValue:held];
            memcpy(bytes, held, access->size);
        }
    }
    }
#undef AS
}

void TqWrite(id object, Class class, const TqAccess *access, id value, NSString *key) {
    bool is_object = access->type == '@' || access->type == 'b' || access->type == '#';
    if (!value && !is_object) {
        [object setNilValueForKey:key];
        return;
    }
    if (access->kind == TqAccessField) {
        char *place = (char *)(void *)object + access->offset;
        if (access->type == '#' || !is_object) {
            __attribute__((aligned(16))) char bytes[access->size + 1];
            unboxed(access, value, bytes);
            memcpy(place, bytes, access->size);
            return;
        }
        if (access->counted) {
            id old = *(id *)(void *)place;
            *(id *)(void *)place = [value retain];
            [old release];
        } else
            object_setIvar(object, access->field, value);
        return;
    }
    __attribute__((aligned(16))) char bytes[access->size + 16];
    char ignored[access->shape->parts[0].size + 16];
    unboxed(access, value, bytes);
    SEL selector = access->selector;
    void *arguments[] = {&object, &selector, bytes};
    TqCallMake(access->shape, (void (*)(void))(void *)class_getMethodImplementation(class, selector), ignored, arguments);
}

static id read_key(id object, const TqAccess *access, NSString *key) {
    switch (access->kind) {
    case TqAccessArray: return TqKeyValueArray(object, key);
    case TqAccessSet: return TqKeyValueSet(object, key);
    case TqAccessField:
        if (access->type == '@' || access->type == 'b')
            return object_getIvar(object, access->field);
        return boxed(access, (char *)(void *)object + access->offset);
    case TqAccessMethod: break;
    }
    if (access->type == '@' || access->type == 'b' || access->type == '#')
        return TQ_SEND(id)(object, access->selector);
    __attribute__((aligned(16))) char bytes[access->size + 16];
    SEL selector = access->selector;
    void *arguments[] = {&object, &selector};
    TqCallMake(access->shape, (void (*)(void))(void *)class_getMethodImplementation(object_getClass(object), selector), bytes, arguments);
    return boxed(access, bytes);
}

/* ---- */

static NSString *place_of(id object) { return [NSString stringWithFormat:@"<%@ %p>", [object class], (void *)object]; }

static void undefined(id object, NSString *key, const char *message) {
    NSDictionary *info = [NSDictionary dictionaryWithObjectsAndKeys:object, @"NSTargetObjectUserInfoKey", key, @"NSUnknownUserInfoKey", nil];
    [[NSException exceptionWithName:NSUndefinedKeyException
                             reason:[NSString stringWithFormat:@"[%@ %s]: this class is not key value coding-compliant for the key %@.",
                                                               place_of(object), message, key]
                           userInfo:info] raise];
}

/* The first key of a path, and in rest what comes after the dot, or nil. */
static NSString *first_key(NSString *path, NSString **rest) {
    NSRange dot = [path rangeOfString:@"." options:NSLiteralSearch];
    if (!path || dot.location == NSNotFound) {
        *rest = nil;
        return path;
    }
    *rest = [path substringFromIndex:dot.location + 1];
    return [path substringToIndex:dot.location];
}

@implementation NSObject (NSKeyValueCoding)

+ (BOOL)accessInstanceVariablesDirectly { return YES; }

- (id)valueForKey:(NSString *)key {
    if (!key)
        [NSException raise:NSInvalidArgumentException format:@"*** -[%@ valueForKey:]: attempt to retrieve a value for a nil key", [self class]];
    const TqAccess *access = TqReading(object_getClass(self), key);
    return access ? read_key(self, access, key) : [self valueForUndefinedKey:key];
}

- (void)setValue:(id)value forKey:(NSString *)key {
    if (!key)
        [NSException raise:NSInvalidArgumentException format:@"*** -[%@ setValue:forKey:]: attempt to set a value for a nil key", [self class]];
    const TqAccess *access = TqWriting(object_getClass(self), key);
    if (!access) {
        [self setValue:value forUndefinedKey:key];
        return;
    }
    bool announces = access->kind == TqAccessField && TqAnnounces(self, key);
    if (announces)
        [self willChangeValueForKey:key];
    TqWrite(self, object_getClass(self), access, value, key);
    if (announces)
        [self didChangeValueForKey:key];
}

- (id)valueForKeyPath:(NSString *)path {
    NSString *rest, *key = first_key(path, &rest);
    id value = [self valueForKey:key];
    return rest ? [value valueForKeyPath:rest] : value;
}
- (void)setValue:(id)value forKeyPath:(NSString *)path {
    NSString *rest, *key = first_key(path, &rest);
    if (rest)
        [[self valueForKey:key] setValue:value forKeyPath:rest];
    else
        [self setValue:value forKey:key];
}

- (BOOL)validateValue:(id *)value forKey:(NSString *)key error:(NSError **)error {
    if (!key)
        [NSException raise:NSInvalidArgumentException format:@"*** -[%@ validateValue:forKey:error:]: attempt to validate a value for a nil key", [self class]];
    SEL selector = TqKeySelector(object_getClass(self), "validate%K:error:", key);
    return selector ? TQ_SEND(BOOL, id *, NSError **)(self, selector, value, error) : YES;
}
- (BOOL)validateValue:(id *)value forKeyPath:(NSString *)path error:(NSError **)error {
    NSString *rest, *key = first_key(path, &rest);
    if (!rest)
        return [self validateValue:value forKey:key error:error];
    id next = [self valueForKey:key];
    return next ? [next validateValue:value forKeyPath:rest error:error] : YES;
}

- (id)valueForUndefinedKey:(NSString *)key {
    undefined(self, key, "valueForUndefinedKey:");
    return nil;
}
- (void)setValue:(id)value forUndefinedKey:(NSString *)key {
    (void)value;
    undefined(self, key, "setValue:forUndefinedKey:");
}
- (void)setNilValueForKey:(NSString *)key {
    [NSException raise:NSInvalidArgumentException format:@"[%@ setNilValueForKey]: could not set nil as the value for the key %@.", place_of(self), key];
}

- (NSDictionary *)dictionaryWithValuesForKeys:(NSArray *)keys {
    NSMutableDictionary *values = [NSMutableDictionary dictionary];
    for (NSString *key in keys) {
        id value = [self valueForKey:key];
        [values setObject:value ? value : [NSNull null] forKey:key];
    }
    return values;
}
- (void)setValuesForKeysWithDictionary:(NSDictionary *)values {
    for (NSString *key in values) {
        id value = [values objectForKey:key];
        [self setValue:value == [NSNull null] ? nil : value forKey:key];
    }
}

/* mutable…ValueForKey: is in TqKeyValueProxies.m. */
#define PATH(KIND, NAME)                                                                            \
    -(KIND *)NAME##ForKeyPath : (NSString *)path {                                                  \
        NSString *rest, *key = first_key(path, &rest);                                              \
        return rest ? [[self valueForKey:key] NAME##ForKeyPath:rest] : [self NAME##ForKey:key];     \
    }
PATH(NSMutableArray, mutableArrayValue)
PATH(NSMutableOrderedSet, mutableOrderedSetValue)
PATH(NSMutableSet, mutableSetValue)

@end

/* ---- Collections (§2) */

typedef enum { AnArray, ASet, AnOrderedSet } Collection;

static id operated(id collection, Collection kind, NSString *path, id (^plain)(NSString *key)) {
    if (![path hasPrefix:@"@"]) {
        NSString *rest, *key = first_key(path, &rest);
        id value = [collection valueForKey:key];
        return rest ? [value valueForKeyPath:rest] : value;
    }
    NSString *rest, *operator = first_key([path substringFromIndex:1], &rest);
    if (!rest)
        return plain(operator);
#define IS(NAME) [operator isEqualToString:NS##NAME##KeyValueOperator]
    if (IS(Count))
        return [NSNumber numberWithUnsignedInteger:[(NSArray *)collection count]];
    bool sums = IS(Sum), averages = IS(Average), most = IS(Maximum), least = IS(Minimum);
    if (sums || averages) {
        double sum = 0;
        for (id each in collection)
            sum += [[each valueForKeyPath:rest] doubleValue];
        NSUInteger count = [(NSArray *)collection count];
        return sums ? [NSNumber numberWithDouble:sum] : count ? [NSNumber numberWithDouble:sum / (double)count] : nil;
    }
    if (most || least) {
        id best = nil;
        for (id each in collection) {
            id value = [each valueForKeyPath:rest];
            if (value && (!best || [(NSNumber *)best compare:value] == (most ? NSOrderedAscending : NSOrderedDescending)))
                best = value;
        }
        return best;
    }
    bool of_arrays = IS(UnionOfArrays) || IS(DistinctUnionOfArrays), of_sets = IS(UnionOfSets) || IS(DistinctUnionOfSets);
    bool distinct = IS(DistinctUnionOfObjects) || IS(DistinctUnionOfArrays) || IS(DistinctUnionOfSets);
    if (kind == AnOrderedSet || !(of_arrays || of_sets || distinct || IS(UnionOfObjects)) || (kind == ASet && !distinct))
        [NSException raise:NSInvalidArgumentException format:@"[%@ valueForKeyPath:]: this class does not implement the %@ operation.", place_of(collection), operator];
#undef IS
    id joined = distinct ? (id)[NSMutableSet set] : (id)[NSMutableArray array];
    for (id each in collection) {
        id value = [each valueForKeyPath:rest];
        if (!value)
            continue;
        if (!of_arrays && !of_sets) {
            [joined addObject:value];
            continue;
        }
        if (of_sets && distinct && ![value isKindOfClass:[NSSet class]])
            [NSException raise:NSInvalidArgumentException format:@"*** -[NSMutableSet unionSet:]: set argument is not an NSSet"];
        for (id one in value)
            [joined addObject:one];
    }
    return distinct && kind == AnArray ? [joined allObjects] : joined;
}

#define SETS_EACH                                                                                   \
    -(void)setValue : (id)value forKey : (NSString *)key {                                          \
        for (id each in self)                                                                       \
            [each setValue:value forKey:key];                                                       \
    }
#define OPERATES(KIND)                                                                              \
    -(id)valueForKeyPath : (NSString *)path {                                                       \
        return operated(self, KIND, path, ^id(NSString *key) { return [super valueForKey:key]; });  \
    }

/* "@count" as a key is the collection's own. */
#define OWN_KEY                                                                                     \
    if ([key hasPrefix:@"@"])                                                                       \
        return [super valueForKey:[key substringFromIndex:1]];

@implementation NSArray (NSKeyValueCoding)
- (id)valueForKey:(NSString *)key {
    OWN_KEY
    NSMutableArray *values = [NSMutableArray arrayWithCapacity:[self count]];
    for (id each in self) {
        id value = [each valueForKey:key];
        [values addObject:value ? value : [NSNull null]];
    }
    return values;
}
SETS_EACH
OPERATES(AnArray)
@end

@implementation NSSet (NSKeyValueCoding)
- (id)valueForKey:(NSString *)key {
    OWN_KEY
    NSMutableSet *values = [NSMutableSet set];
    for (id each in self) {
        id value = [each valueForKey:key];
        if (value)
            [values addObject:value];
    }
    return values;
}
SETS_EACH
OPERATES(ASet)
@end

@implementation NSOrderedSet (NSKeyValueCoding)
- (id)valueForKey:(NSString *)key {
    OWN_KEY
    NSMutableOrderedSet *values = [NSMutableOrderedSet orderedSet];
    for (id each in self) {
        id value = [each valueForKey:key];
        if (value)
            [values addObject:value];
    }
    return values;
}
SETS_EACH
OPERATES(AnOrderedSet)
@end

@implementation NSDictionary (NSKeyValueCoding)
- (id)valueForKey:(NSString *)key {
    if (!key)
        return nil;
    OWN_KEY
    return [self objectForKey:key];
}
/* A key with a dot in it, if there is one, comes before the path. */
- (id)valueForKeyPath:(NSString *)path {
    id value = path && ![path hasPrefix:@"@"] ? [self objectForKey:path] : nil;
    return value ? value : [super valueForKeyPath:path];
}
@end

@implementation NSMutableDictionary (NSKeyValueCoding)
- (void)setValue:(id)value forKey:(NSString *)key {
    if (value)
        [self setObject:value forKey:key];
    else
        [self removeObjectForKey:key];
}
@end

@implementation NSNull (TqKeyValueCoding)
- (id)valueForKey:(NSString *)key {
    (void)key;
    return self;
}
@end

@implementation NSUserDefaults (TqKeyValueCoding)
- (id)valueForKey:(NSString *)key { return [self objectForKey:key]; }
- (void)setValue:(id)value forKey:(NSString *)key { [self setObject:value forKey:key]; }
@end
