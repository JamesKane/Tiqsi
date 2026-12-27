/* SPDX-License-Identifier: BSD-2-Clause */
#import <Foundation/NSObject.h>

#include "TqInternal.h"
#include "TqRuntime.h"

#if TQ_DEFINES_NSOBJECT

@implementation NSObject

/* In TqDescribe.m. */
@dynamic description, debugDescription;

+ (instancetype)alloc { return [self allocWithZone:NULL]; }
+ (instancetype)allocWithZone:(NSZone *)zone {
    (void)zone;
    return class_createInstance(self, 0);
}
+ (instancetype)new { return [[self alloc] init]; }
- (instancetype)init { return self; }
- (void)dealloc { object_dispose(self); }

/* libobjc2 looks for this method, and then counts references itself without sending a message, in a
   class that does not override the counting. */
- (void)_ARCCompliantRetainRelease { }
- (instancetype)retain { return objc_retain_fast_np(self); }
- (oneway void)release { objc_release_fast_np(self); }
- (instancetype)autorelease { return objc_autorelease(self); }
- (NSUInteger)retainCount { return object_getRetainCount_np(self); }

+ (id)retain { return self; }
+ (oneway void)release { }
+ (id)autorelease { return self; }
+ (NSUInteger)retainCount { return NSUIntegerMax; }
- (BOOL)allowsWeakReference { return YES; }
- (BOOL)retainWeakReference { return YES; }
- (NSZone *)zone { return NULL; }

- (id)copy { return [(id<NSCopying>)self copyWithZone:NULL]; }
+ (id)copyWithZone:(NSZone *)zone { (void)zone; return self; }
+ (id)mutableCopyWithZone:(NSZone *)zone { (void)zone; return self; }
- (id)mutableCopy { return [(id<NSMutableCopying>)self mutableCopyWithZone:NULL]; }

- (BOOL)isEqual:(id)object { return self == object; }
- (NSUInteger)hash { return (NSUInteger)self; }
- (instancetype)self { return self; }
- (BOOL)isProxy { return NO; }

+ (Class)class { return self; }
- (Class)class { return object_getClass(self); }
+ (Class)superclass { return class_getSuperclass(self); }
- (Class)superclass { return class_getSuperclass(object_getClass(self)); }

- (BOOL)isMemberOfClass:(Class)aClass { return object_getClass(self) == aClass; }

- (BOOL)isKindOfClass:(Class)aClass {
    for (Class class = object_getClass(self); class; class = class_getSuperclass(class))
        if (class == aClass)
            return YES;
    return NO;
}

- (BOOL)respondsToSelector:(SEL)aSelector {
    return class_respondsToSelector(object_getClass(self), aSelector);
}

+ (BOOL)instancesRespondToSelector:(SEL)aSelector {
    return class_respondsToSelector(self, aSelector);
}

+ (BOOL)isSubclassOfClass:(Class)aClass {
    for (Class class = self; class; class = class_getSuperclass(class))
        if (class == aClass)
            return YES;
    return NO;
}

+ (BOOL)conformsToProtocol:(Protocol *)protocol {
    for (Class class = self; class; class = class_getSuperclass(class))
        if (class_conformsToProtocol(class, protocol))
            return YES;
    return NO;
}
- (BOOL)conformsToProtocol:(Protocol *)aProtocol { return [[self class] conformsToProtocol:aProtocol]; }

- (IMP)methodForSelector:(SEL)aSelector { return class_getMethodImplementation(object_getClass(self), aSelector); }
+ (IMP)instanceMethodForSelector:(SEL)aSelector { return class_getMethodImplementation(self, aSelector); }

- (id)performSelector:(SEL)aSelector {
    if (!aSelector)
        [self doesNotRecognizeSelector:aSelector];
    return ((id (*)(id, SEL))objc_msg_lookup(self, aSelector))(self, aSelector);
}

- (id)performSelector:(SEL)aSelector withObject:(id)object {
    if (!aSelector)
        [self doesNotRecognizeSelector:aSelector];
    return ((id (*)(id, SEL, id))objc_msg_lookup(self, aSelector))(self, aSelector, object);
}

- (id)performSelector:(SEL)aSelector withObject:(id)object1 withObject:(id)object2 {
    if (!aSelector)
        [self doesNotRecognizeSelector:aSelector];
    return ((id (*)(id, SEL, id, id))objc_msg_lookup(self, aSelector))(self, aSelector, object1, object2);
}

@end

/* Reading a weak reference to an object whose class counts for itself, as the constant classes and some
   programs' do: the runtime cannot know whether it is still alive, and asks. Without this hook it calls
   a null pointer. */
static id load_weak(id object) {
    return [object retainCount] > 0 && [object retainWeakReference] ? object : nil;
}

/* The runtime asks for a method to call, also for a class alone, with no receiver. Where there is one the
   exception is raised here: a method that returns a structure would have its arguments in other places. */
static id not_recognized(id receiver, SEL selector) {
    [receiver doesNotRecognizeSelector:selector];
    return nil;
}

static IMP forward(id receiver, SEL selector) {
    if (receiver)
        [receiver doesNotRecognizeSelector:selector];
    return (IMP)not_recognized;
}

void TqSetRuntimeHooks(void) {
    _objc_weak_load = load_weak;
    __objc_msg_forward2 = forward;
    TqSetExceptionHooks();
    TqCompleteBlocks();
}

#else

static void not_recognized(id receiver, SEL selector) {
    [receiver doesNotRecognizeSelector:selector];
}

/* For a method that returns a structure by a pointer, which comes first. */
static void not_recognized_stret(void *result, id receiver, SEL selector) {
    (void)result;
    [receiver doesNotRecognizeSelector:selector];
}

__attribute__((constructor)) void TqSetRuntimeHooks(void) {
    objc_setForwardHandler((void *)not_recognized, (void *)not_recognized_stret);
    TqSetExceptionHooks();
    TqCompleteBlocks();
}

#endif

@implementation NSObject (NSVersion)
+ (NSInteger)version { return class_getVersion(self); }
+ (void)setVersion:(NSInteger)version { class_setVersion(self, (int)version); }
@end

/* What is ours in both builds. On Mach-O it replaces the runtime's own methods (docs/lld/nsobject.md §1). */
#pragma clang diagnostic ignored "-Wobjc-protocol-method-implementation"

@implementation NSObject (TqCommon)

- (void)doesNotRecognizeSelector:(SEL)aSelector {
    TqRaise(TqInvalidArgument, "-[%s %s]: unrecognized selector sent to instance %p", object_getClassName(self),
            aSelector ? sel_getName(aSelector) : "(null selector)", (void *)self);
}

+ (void)doesNotRecognizeSelector:(SEL)aSelector {
    TqRaise(TqInvalidArgument, "+[%s %s]: unrecognized selector sent to class %p", class_getName(self),
            aSelector ? sel_getName(aSelector) : "(null selector)", (void *)self);
}

@end

@implementation NSObject (TqBridge)

- (CFTypeID)tq_typeID {
    return TqTypeObject;
}

@end

CFIndex TqSendRetainCount(CFTypeRef object) {
    return (CFIndex)[(NSObject *)object retainCount];
}

CFTypeID TqSendTypeID(CFTypeRef object) {
    return [(NSObject *)object tq_typeID];
}
