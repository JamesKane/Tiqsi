/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSMETHODSIGNATURE_H
#define FOUNDATION_NSMETHODSIGNATURE_H

#import <Foundation/NSObject.h>

TQ_PUBLIC_CLASS
@interface NSMethodSignature : NSObject {
@package
    const void *_tq_shape;
}
+ (NSMethodSignature *)signatureWithObjCTypes:(const char *)types;
@property (readonly) NSUInteger numberOfArguments;
- (const char *)getArgumentTypeAtIndex:(NSUInteger)idx;
@property (readonly) NSUInteger frameLength;
- (BOOL)isOneway;
@property (readonly) const char *methodReturnType;
@property (readonly) NSUInteger methodReturnLength;
@end

#endif
