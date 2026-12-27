/* SPDX-License-Identifier: BSD-2-Clause */
#import <Foundation/NSObject.h>

#include "TqInternal.h"
#include "TqRuntime.h"

#if TQ_DEFINES_NSOBJECT

@implementation NSObject

+ (instancetype)alloc { return class_createInstance(self, 0); }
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

- (id)copy { return [(id<NSCopying>)self copyWithZone:NULL]; }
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

@end

/* Reading a weak reference to an object whose class counts for itself, as the constant classes and some
   programs' do: the runtime cannot know whether it is still alive, and asks. Without this hook it calls
   a null pointer. */
static id load_weak(id object) {
    return [object retainCount] > 0 ? object : nil;
}

void TqSetRuntimeHooks(void) {
    _objc_weak_load = load_weak;
}

#endif

@interface NSObject (TqBridge)
- (CFTypeID)tq_typeID;
@end

@implementation NSObject (TqBridge)

- (CFTypeID)tq_typeID {
    return TqTypeObject;
}

@end

CFTypeID TqSendTypeID(CFTypeRef object) {
    return [(NSObject *)object tq_typeID];
}
