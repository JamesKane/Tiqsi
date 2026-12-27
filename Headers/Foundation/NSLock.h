/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSLOCK_H
#define FOUNDATION_NSLOCK_H

#include <pthread.h>
#import <Foundation/NSObject.h>

@class NSDate, NSString;

@protocol NSLocking
- (void)lock;
- (void)unlock;
@end

/* What the four classes have in common. */
typedef struct {
    pthread_mutex_t mutex;
    pthread_cond_t changed;
    pthread_t owner;
    long depth; /* how often the owner has it */
    long condition;
    NSString *name;
} TqLockState;

TQ_PUBLIC_CLASS
@interface NSLock : NSObject <NSLocking> {
@private
    TqLockState _state;
}
- (BOOL)tryLock;
- (BOOL)lockBeforeDate:(NSDate *)limit;
@property (copy) NSString *name;
@end

TQ_PUBLIC_CLASS
@interface NSConditionLock : NSObject <NSLocking> {
@private
    TqLockState _state;
}
- (instancetype)initWithCondition:(NSInteger)condition;
@property (readonly) NSInteger condition;
- (void)lockWhenCondition:(NSInteger)condition;
- (BOOL)tryLock;
- (BOOL)tryLockWhenCondition:(NSInteger)condition;
- (void)unlockWithCondition:(NSInteger)condition;
- (BOOL)lockBeforeDate:(NSDate *)limit;
- (BOOL)lockWhenCondition:(NSInteger)condition beforeDate:(NSDate *)limit;
@property (copy) NSString *name;
@end

TQ_PUBLIC_CLASS
@interface NSRecursiveLock : NSObject <NSLocking> {
@private
    TqLockState _state;
}
- (BOOL)tryLock;
- (BOOL)lockBeforeDate:(NSDate *)limit;
@property (copy) NSString *name;
@end

TQ_PUBLIC_CLASS
@interface NSCondition : NSObject <NSLocking> {
@private
    TqLockState _state;
}
- (void)wait;
- (BOOL)waitUntilDate:(NSDate *)limit;
- (void)signal;
- (void)broadcast;
@property (copy) NSString *name;
@end

#endif
