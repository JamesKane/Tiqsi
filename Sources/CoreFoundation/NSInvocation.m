/* SPDX-License-Identifier: BSD-2-Clause */
/* Signatures, invocations, and messages that no method answers (docs/lld/forwarding.md). */
#import <Foundation/NSInvocation.h>
#import <Foundation/NSMethodSignature.h>

#include <objc/message.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "TqCall.h"
#include "TqRuntime.h"
#include "TqUncounted.h"

#define SHAPE ((const TqCallShape *)_tq_shape)

/* One for each shape, for ever. */
@implementation NSMethodSignature
TQ_NEVER_COUNTED

static NSMethodSignature *signature_of(TqCallShape *shape) {
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    pthread_mutex_lock(&lock);
    if (!shape->signature) {
        NSMethodSignature *made = class_createInstance([NSMethodSignature class], 0);
        made->_tq_shape = shape;
        shape->signature = made;
    }
    pthread_mutex_unlock(&lock);
    return (id)shape->signature;
}

+ (NSMethodSignature *)signatureWithObjCTypes:(const char *)types {
    const char *fault = NULL;
    TqCallShape *shape = types ? TqCallShapeFor(types, &fault) : NULL;
    if (fault)
        TqRaise(TqInvalidArgument, "+[NSMethodSignature signatureWithObjCTypes:]: unsupported type encoding spec '%c' at '%s' in '%s'",
                *fault, fault, types);
    return shape ? signature_of(shape) : nil;
}
- (NSUInteger)numberOfArguments { return SHAPE->count; }
- (NSUInteger)frameLength { return SHAPE->frame; }
- (BOOL)isOneway { return strchr(SHAPE->parts[0].type, 'V') != NULL; }
- (const char *)methodReturnType { return SHAPE->parts[0].type; }
- (NSUInteger)methodReturnLength { return SHAPE->parts[0].size; }
- (const char *)getArgumentTypeAtIndex:(NSUInteger)index {
    if (index >= SHAPE->count)
        TqRaise(TqInvalidArgument, "-[NSMethodSignature getArgumentTypeAtIndex:]: index (%lu) out of bounds [0, %d]", index,
                (int)SHAPE->count - 1);
    return SHAPE->parts[index + 1].type;
}
@end

/* ---- */

@implementation NSInvocation
#define PLACE(index) ((char *)_tq_block + SHAPE->parts[(index) + 1].place)

static id taken(const TqCallPart *part, const void *place) {
    void *value;
    memcpy(&value, place, sizeof value);
    if (part->kind == '*')
        return (id)(void *)(value ? strdup(value) : NULL);
    return part->kind == 'b' ? [(id)value copy] : [(id)value retain];
}
static bool is_held(const TqCallPart *part) { return part->kind == '@' || part->kind == 'b' || part->kind == '*'; }
static void let_go(const TqCallPart *part, const void *place) {
    void *value;
    memcpy(&value, place, sizeof value);
    if (part->kind == '*')
        free(value);
    else
        [(id)value release];
}

static void free_held(char **held) { free(*held); }

static NSInvocation *make(const TqCallShape *shape) {
    NSInvocation *made = class_createInstance([NSInvocation class], 0);
    made->_tq_shape = shape;
    made->_tq_block = calloc(1, shape->block + 16);
    return made;
}

+ (NSInvocation *)invocationWithMethodSignature:(NSMethodSignature *)signature {
    if (!signature)
        TqRaise(TqInvalidArgument, "+[NSInvocation _invocationWithMethodSignature:frame:]: method signature argument cannot be nil");
    const char *fault;
    /* By its types, since a program may have a class of its own for signatures. */
    char *types;
    size_t length = 0;
    FILE *text = open_memstream(&types, &length);
    fputs([signature methodReturnType], text);
    for (NSUInteger i = 0, count = [signature numberOfArguments]; i < count; i++)
        fputs([signature getArgumentTypeAtIndex:i], text);
    fclose(text);
    TqCallShape *shape = TqCallShapeFor(types, &fault);
    free(types);
    if (!shape)
        TqRaise(TqInvalidArgument, "+[NSInvocation invocationWithMethodSignature:]: the signature has a type that is unknown");
    return [make(shape) autorelease];
}
- (void)dealloc {
    if (_tq_shape)
        for (unsigned i = 0; i <= SHAPE->count; i++)
            if ((i ? _tq_retained : _tq_holds_result) && is_held(&SHAPE->parts[i]))
                let_go(&SHAPE->parts[i], (char *)_tq_block + SHAPE->parts[i].place);
    free(_tq_block);
    [super dealloc];
}

- (NSMethodSignature *)methodSignature { return _tq_shape ? signature_of((TqCallShape *)_tq_shape) : nil; }
- (BOOL)argumentsRetained { return _tq_retained; }
- (void)retainArguments {
    if (_tq_retained || !_tq_shape)
        return;
    _tq_retained = YES;
    for (unsigned i = 1; i <= SHAPE->count; i++) {
        void *place = (char *)_tq_block + SHAPE->parts[i].place;
        if (is_held(&SHAPE->parts[i])) {
            id value = taken(&SHAPE->parts[i], place);
            memcpy(place, &value, sizeof value);
        }
    }
}

- (const TqCallPart *)tq_partAt:(NSInteger)index address:(const void *)address for:(SEL)selector {
    NSInteger count = _tq_shape ? (NSInteger)SHAPE->count : -1;
    if (index < -1 || index >= count)
        TqRaise(TqInvalidArgument, "-[NSInvocation %s]: index (%ld) out of bounds [-1, %ld]", sel_getName(selector), (long)index, (long)count - 1);
    if (!address)
        TqRaise(TqInvalidArgument, "-[NSInvocation %s]: NULL address argument", sel_getName(selector));
    return &SHAPE->parts[index + 1];
}
- (void)getArgument:(void *)place atIndex:(NSInteger)index {
    const TqCallPart *part = [self tq_partAt:index address:place for:_cmd];
    memcpy(place, PLACE(index), part->size);
}
- (void)setArgument:(void *)place atIndex:(NSInteger)index {
    const TqCallPart *part = [self tq_partAt:index address:place for:_cmd];
    if (_tq_retained && is_held(part)) {
        id value = taken(part, place);
        if (index >= 0 || _tq_holds_result)
            let_go(part, PLACE(index));
        memcpy(PLACE(index), &value, sizeof value);
        if (index < 0)
            _tq_holds_result = YES;
    } else
        memcpy(PLACE(index), place, part->size);
}
- (void)getReturnValue:(void *)place { [self getArgument:place atIndex:-1]; }
- (void)setReturnValue:(void *)place { [self setArgument:place atIndex:-1]; }

- (id)target {
    id target = nil;
    if (_tq_shape && SHAPE->count)
        memcpy(&target, PLACE(0), sizeof target);
    return target;
}
- (void)setTarget:(id)target { [self setArgument:&target atIndex:0]; }
- (SEL)selector {
    SEL selector = NULL;
    if (_tq_shape && SHAPE->count > 1)
        memcpy(&selector, PLACE(1), sizeof selector);
    return selector;
}
- (void)setSelector:(SEL)selector { [self setArgument:&selector atIndex:1]; }

- (void)invoke {
    id target = [self target];
    SEL selector = [self selector];
    if (!target)
        return;
    if (!selector) {
        [target doesNotRecognizeSelector:selector];
        return;
    }
    const TqCallPart *result = &SHAPE->parts[0];
    void *arguments[SHAPE->count];
    for (unsigned i = 0; i < SHAPE->count; i++)
        arguments[i] = PLACE((NSInteger)i);
#if defined(__APPLE__) && defined(__x86_64__)
    IMP function = strchr(result->type, '{') && result->size > 16 ? class_getMethodImplementation_stret(object_getClass(target), selector)
                                                                  : class_getMethodImplementation(object_getClass(target), selector);
#elif defined(__APPLE__)
    IMP function = class_getMethodImplementation(object_getClass(target), selector);
#else
    /* The runtime may put another receiver in the place of the first (docs/lld/forwarding.md §3). */
    id receiver = target;
    IMP function = objc_msg_lookup2(&receiver, selector);
    if (receiver != target)
        arguments[0] = &receiver;
#endif
    char *value = calloc(1, result->size + 16);
    char *held __attribute__((cleanup(free_held), unused)) = value;
    if (!TqCallMake(_tq_shape, (void (*)(void))function, value, arguments))
        TqRaise(TqInvalidArgument, "-[NSInvocation invoke]: -[%s %s] has a type that cannot be passed", object_getClassName(target), sel_getName(selector));
    if (_tq_retained && is_held(result))
        [self setReturnValue:value];
    else
        memcpy(PLACE(-1), value, result->size);
}
- (void)invokeWithTarget:(id)target {
    [self setTarget:target];
    [self invoke];
}

/* ---- §3 */

static void forward_message(const TqCallShape *shape, const void *context, void *result, void **arguments) {
    (void)context;
    NSInvocation *made = make(shape);
    for (unsigned i = 1; i <= shape->count; i++)
        memcpy((char *)made->_tq_block + shape->parts[i].place, arguments[i - 1], shape->parts[i].size);
    [made autorelease];
    [[made target] forwardInvocation:made];
    memcpy(result, made->_tq_block, shape->parts[0].size);
}

static bool answers(id object, SEL selector) { return class_respondsToSelector(object_getClass(object), selector); }

void (*TqForwarderFor(void *object, const void *message))(void) {
    id receiver = object;
    SEL selector = (SEL)message;
    NSMethodSignature *signature = answers(receiver, @selector(methodSignatureForSelector:)) ? [receiver methodSignatureForSelector:selector] : nil;
    if (!signature) {
        if (answers(receiver, @selector(doesNotRecognizeSelector:)))
            [receiver doesNotRecognizeSelector:selector];
        TqFail("%s has no method for %s", object_getClassName(receiver), sel_getName(selector));
    }
    TqCallShape *shape = object_getClass(signature) == [NSMethodSignature class] ? (TqCallShape *)signature->_tq_shape
        : (TqCallShape *)[NSInvocation invocationWithMethodSignature:signature]->_tq_shape;
    void (*known)(void) = __atomic_load_n(&shape->forwarder, __ATOMIC_ACQUIRE);
    if (known)
        return known;
    known = TqCallCatch(shape, forward_message, NULL);
    if (!known)
        TqRaise(TqInvalidArgument, "-[%s %s] has a type that cannot be forwarded", object_getClassName(receiver), sel_getName(selector));
    __atomic_store_n(&shape->forwarder, known, __ATOMIC_RELEASE); /* two threads may each make one, and both serve */
    return known;
}
@end

#ifdef __APPLE__
extern void TqForwardEntry(void);
#ifdef __x86_64__
extern void TqForwardStructureEntry(void);
extern void objc_msgSend_stret(void);
#endif

/* Called by TqForward.S: where the message goes on, and to whom. */
__attribute__((used, visibility("hidden"))) void *TqForwardTo(id receiver, SEL selector, id *other, bool structure) {
    *other = receiver;
    id target = answers(receiver, @selector(forwardingTargetForSelector:)) ? [receiver forwardingTargetForSelector:selector] : nil;
    if (!target || target == receiver)
        return (void *)TqForwarderFor(receiver, selector);
    *other = target;
#ifdef __x86_64__
    if (structure)
        return (void *)objc_msgSend_stret;
#endif
    (void)structure;
    return (void *)objc_msgSend;
}

void TqSetForwarding(void) {
#ifdef __x86_64__
    objc_setForwardHandler((void *)TqForwardEntry, (void *)TqForwardStructureEntry);
#else
    objc_setForwardHandler((void *)TqForwardEntry, (void *)TqForwardEntry);
#endif
}

#else

static id other_receiver(id receiver, SEL selector) {
    if (!receiver || !answers(receiver, @selector(forwardingTargetForSelector:)))
        return nil;
    id target = [receiver forwardingTargetForSelector:selector];
    return target == receiver ? nil : target;
}
/* For a class alone, with no receiver, the runtime asks too. */
static id not_recognized(id receiver, SEL selector) {
    [receiver doesNotRecognizeSelector:selector];
    return nil;
}
static IMP forwarder(id receiver, SEL selector) {
    return receiver ? (IMP)TqForwarderFor(receiver, selector) : (IMP)not_recognized;
}

void TqSetForwarding(void) {
    objc_proxy_lookup = other_receiver;
    __objc_msg_forward2 = forwarder;
}

#endif

#pragma clang diagnostic ignored "-Wobjc-protocol-method-implementation"

@implementation NSObject (TqForwarding)

static NSMethodSignature *signature_in(Class class, SEL selector) {
    Method method = selector ? class_getInstanceMethod(class, selector) : NULL;
    const char *types = method ? method_getTypeEncoding(method) : NULL;
    return types ? [NSMethodSignature signatureWithObjCTypes:types] : nil;
}
- (NSMethodSignature *)methodSignatureForSelector:(SEL)selector { return signature_in(object_getClass(self), selector); }
+ (NSMethodSignature *)methodSignatureForSelector:(SEL)selector { return signature_in(object_getClass(self), selector); }
+ (NSMethodSignature *)instanceMethodSignatureForSelector:(SEL)selector { return signature_in(self, selector); }
- (void)forwardInvocation:(NSInvocation *)invocation { [self doesNotRecognizeSelector:[invocation selector]]; }
+ (void)forwardInvocation:(NSInvocation *)invocation { [self doesNotRecognizeSelector:[invocation selector]]; }

@end
