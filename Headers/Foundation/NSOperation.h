/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSOPERATION_H
#define FOUNDATION_NSOPERATION_H

#include <dispatch/dispatch.h>

#import <Foundation/NSException.h>
#import <Foundation/NSObject.h>
#import <Foundation/NSProgress.h>
#import <Foundation/NSThread.h>

@class NSArray<ObjectType>, NSInvocation, NSMethodSignature, NSString;

typedef NS_ENUM(NSInteger, NSOperationQueuePriority) {
    NSOperationQueuePriorityVeryLow = -8,
    NSOperationQueuePriorityLow = -4,
    NSOperationQueuePriorityNormal = 0,
    NSOperationQueuePriorityHigh = 4,
    NSOperationQueuePriorityVeryHigh = 8
};

TQ_PUBLIC_CLASS
@interface NSOperation : NSObject {
@private
    void *_tq_state;
}
- (void)start;
- (void)main;
@property (readonly, getter=isCancelled) BOOL cancelled;
- (void)cancel;
@property (readonly, getter=isExecuting) BOOL executing;
@property (readonly, getter=isFinished) BOOL finished;
@property (readonly, getter=isConcurrent) BOOL concurrent;
@property (readonly, getter=isAsynchronous) BOOL asynchronous;
@property (readonly, getter=isReady) BOOL ready;
- (void)addDependency:(NSOperation *)op;
- (void)removeDependency:(NSOperation *)op;
@property (readonly, copy) NSArray<NSOperation *> *dependencies;
@property NSOperationQueuePriority queuePriority;
@property (copy) void (^completionBlock)(void);
- (void)waitUntilFinished;
@property double threadPriority;
@property NSQualityOfService qualityOfService;
@property (copy) NSString *name;
@end

TQ_PUBLIC_CLASS
@interface NSBlockOperation : NSOperation {
@private
    id _tq_blocks;
}
+ (instancetype)blockOperationWithBlock:(void (^)(void))block;
- (void)addExecutionBlock:(void (^)(void))block;
@property (readonly, copy) NSArray<void (^)(void)> *executionBlocks;
@end

TQ_PUBLIC_CLASS
@interface NSInvocationOperation : NSOperation {
@private
    NSInvocation *_tq_invocation;
    id _tq_result;
    NSException *_tq_raised;
}
- (instancetype)initWithTarget:(id)target selector:(SEL)sel object:(id)arg;
- (instancetype)initWithInvocation:(NSInvocation *)inv;
@property (readonly, retain) NSInvocation *invocation;
@property (readonly, retain) id result;
@end

FOUNDATION_EXPORT NSExceptionName const NSInvocationOperationVoidResultException;
FOUNDATION_EXPORT NSExceptionName const NSInvocationOperationCancelledException;

enum { NSOperationQueueDefaultMaxConcurrentOperationCount = -1 };

TQ_PUBLIC_CLASS
@interface NSOperationQueue : NSObject <NSProgressReporting> {
@package
    void *_tq_state;
}
@property (class, readonly, strong) NSOperationQueue *currentQueue;
@property (class, readonly, strong) NSOperationQueue *mainQueue;
- (void)addOperation:(NSOperation *)op;
- (void)addOperations:(NSArray<NSOperation *> *)ops waitUntilFinished:(BOOL)wait;
- (void)addOperationWithBlock:(void (^)(void))block;
- (void)addBarrierBlock:(void (^)(void))barrier;
@property (readonly, strong) NSProgress *progress;
@property (readonly, copy) NSArray<__kindof NSOperation *> *operations;
@property (readonly) NSUInteger operationCount;
@property NSInteger maxConcurrentOperationCount;
@property (getter=isSuspended) BOOL suspended;
@property (copy) NSString *name;
@property NSQualityOfService qualityOfService;
@property (assign) dispatch_queue_t underlyingQueue;
- (void)cancelAllOperations;
- (void)waitUntilAllOperationsAreFinished;
@end

#endif
