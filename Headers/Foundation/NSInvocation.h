/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSINVOCATION_H
#define FOUNDATION_NSINVOCATION_H

#import <Foundation/NSObject.h>

@class NSMethodSignature;

TQ_PUBLIC_CLASS
@interface NSInvocation : NSObject {
@private
    const void *_tq_shape;
    void *_tq_block;
    BOOL _tq_retained, _tq_holds_result;
}
+ (NSInvocation *)invocationWithMethodSignature:(NSMethodSignature *)sig;
@property (readonly, retain) NSMethodSignature *methodSignature;
- (void)retainArguments;
@property (readonly) BOOL argumentsRetained;
@property (assign) id target;
@property SEL selector;
- (void)getReturnValue:(void *)retLoc;
- (void)setReturnValue:(void *)retLoc;
- (void)getArgument:(void *)argumentLocation atIndex:(NSInteger)idx;
- (void)setArgument:(void *)argumentLocation atIndex:(NSInteger)idx;
- (void)invoke;
- (void)invokeWithTarget:(id)target;
@end

#endif
