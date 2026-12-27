/* SPDX-License-Identifier: BSD-2-Clause */
/* The root class of objects that stand for others (docs/lld/forwarding.md §4). */
#import <Foundation/NSProxy.h>
#import <Foundation/NSString.h>

#include "TqInternal.h"
#include "TqRuntime.h"

#ifdef __APPLE__
/* What NSObject's own methods are, for another root class. */
extern id _objc_rootRetain(id object);
extern void _objc_rootRelease(id object);
extern id _objc_rootAutorelease(id object);
extern uintptr_t _objc_rootRetainCount(id object);
extern bool _objc_rootTryRetain(id object);
extern bool _objc_rootIsDeallocating(id object);
#endif

/* What the protocol NSObject has and this class has not is forwarded, as any other message. */
#pragma clang diagnostic ignored "-Wprotocol"
#pragma clang diagnostic ignored "-Wincomplete-implementation"

@implementation NSProxy

+ (id)alloc { return [self allocWithZone:NULL]; }
+ (id)allocWithZone:(NSZone *)zone {
    (void)zone;
    return class_createInstance(self, 0);
}
+ (Class)class { return self; }
+ (Class)superclass { return class_getSuperclass(self); }
+ (id)self { return self; }
+ (void)initialize { }
+ (BOOL)respondsToSelector:(SEL)selector { return selector && class_respondsToSelector(object_getClass(self), selector); }
+ (BOOL)instancesRespondToSelector:(SEL)selector { return selector && class_respondsToSelector(self, selector); }
+ (BOOL)conformsToProtocol:(Protocol *)protocol { return [NSObject conformsToProtocol:protocol] || class_conformsToProtocol(self, protocol); }
+ (BOOL)isEqual:(id)object { return self == object; }
+ (NSUInteger)hash { return (NSUInteger)self; }
+ (id)retain { return self; }
+ (oneway void)release { }
+ (id)autorelease { return self; }
+ (NSUInteger)retainCount { return NSUIntegerMax; }
+ (NSString *)description { return [NSString stringWithUTF8String:class_getName(self)]; }
+ (NSMethodSignature *)methodSignatureForSelector:(SEL)selector {
    (void)selector;
    return nil;
}
+ (void)doesNotRecognizeSelector:(SEL)selector {
    TqRaise(TqInvalidArgument, "*** +[%s %s]: unrecognized selector sent to class %p", class_getName(self), sel_getName(selector), (void *)self);
}

- (void)dealloc { object_dispose(self); }
#ifdef __APPLE__
- (instancetype)retain { return _objc_rootRetain(self); }
- (oneway void)release { _objc_rootRelease(self); }
- (instancetype)autorelease { return _objc_rootAutorelease(self); }
- (NSUInteger)retainCount { return _objc_rootRetainCount(self); }
- (BOOL)allowsWeakReference { return !_objc_rootIsDeallocating(self); }
- (BOOL)retainWeakReference { return _objc_rootTryRetain(self); }
#else
/* As NSObject on libobjc2 (docs/lld/nsobject.md §2). */
- (void)_ARCCompliantRetainRelease { }
- (instancetype)retain { return objc_retain_fast_np(self); }
- (oneway void)release { objc_release_fast_np(self); }
- (instancetype)autorelease { return objc_autorelease(self); }
- (NSUInteger)retainCount { return object_getRetainCount_np(self); }
- (BOOL)allowsWeakReference { return YES; }
- (BOOL)retainWeakReference { return YES; }
#endif

- (Class)class { return object_getClass(self); }
- (Class)superclass { return class_getSuperclass(object_getClass(self)); }
- (instancetype)self { return self; }
- (BOOL)isProxy { return YES; }
- (NSZone *)zone { return NULL; }
- (BOOL)isEqual:(id)object { return self == object; }
- (NSUInteger)hash { return (NSUInteger)self; }
- (NSString *)description { return [NSString stringWithFormat:@"<%s: %p>", object_getClassName(self), (void *)self]; }
- (NSString *)debugDescription { return [self description]; }

- (void)forwardInvocation:(NSInvocation *)invocation {
    (void)invocation;
    TqRaise(TqInvalidArgument, "*** -[NSProxy forwardInvocation:] called!");
}
- (NSMethodSignature *)methodSignatureForSelector:(SEL)selector {
    (void)selector;
    TqRaise(TqInvalidArgument, "*** -[NSProxy methodSignatureForSelector:] called!");
}
- (void)doesNotRecognizeSelector:(SEL)selector {
    TqRaise(TqInvalidArgument, "*** -[NSProxy doesNotRecognizeSelector:%s] called!", sel_getName(selector));
}

@end
