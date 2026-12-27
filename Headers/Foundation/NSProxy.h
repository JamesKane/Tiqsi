/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSPROXY_H
#define FOUNDATION_NSPROXY_H

#import <Foundation/NSObject.h>

@class NSInvocation, NSMethodSignature;

TQ_PUBLIC_CLASS
__attribute__((objc_root_class))
@interface NSProxy <NSObject> {
@package
    Class isa;
}
+ (id)alloc;
+ (id)allocWithZone:(NSZone *)zone;
+ (Class)class;
- (void)forwardInvocation:(NSInvocation *)invocation;
- (NSMethodSignature *)methodSignatureForSelector:(SEL)sel;
- (void)dealloc;
@property (readonly, copy) NSString *description;
@property (readonly, copy) NSString *debugDescription;
+ (BOOL)respondsToSelector:(SEL)aSelector;
- (BOOL)allowsWeakReference;
- (BOOL)retainWeakReference;
@end

#endif
