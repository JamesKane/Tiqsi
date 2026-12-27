/* SPDX-License-Identifier: BSD-2-Clause */
/* The four locks: one structure, a mutex that is held for moments and a condition to wait on. So each has a deadline
   on every system, and says what is wrong when it is unlocked without being locked. */
#import <Foundation/NSDate.h>
#import <Foundation/NSLock.h>
#import <Foundation/NSString.h>

#include <math.h>

#include "TqInternal.h"

static void begin(TqLockState *lock) {
    pthread_condattr_t attributes;
    pthread_condattr_init(&attributes);
#ifndef __APPLE__
    pthread_condattr_setclock(&attributes, CLOCK_MONOTONIC);
#endif
    pthread_mutex_init(&lock->mutex, NULL);
    pthread_cond_init(&lock->changed, &attributes);
    pthread_condattr_destroy(&attributes);
}
static void end(TqLockState *lock) {
    pthread_mutex_destroy(&lock->mutex);
    pthread_cond_destroy(&lock->changed);
    [lock->name release];
}

/* The mutex is held. False if the date has passed. nil is for ever. */
static bool pause_until(TqLockState *lock, NSDate *limit) {
    double left = limit ? [limit timeIntervalSinceNow] : INFINITY;
    if (isnan(left) || left <= 0)
        return false;
    if (left > 1e8) {
        pthread_cond_wait(&lock->changed, &lock->mutex);
        return true;
    }
    struct timespec time = {(time_t)left, (long)((left - floor(left)) * 1e9)};
#ifdef __APPLE__
    pthread_cond_timedwait_relative_np(&lock->changed, &lock->mutex, &time);
#else
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    time.tv_sec += now.tv_sec + (time.tv_nsec + now.tv_nsec) / 1000000000;
    time.tv_nsec = (time.tv_nsec + now.tv_nsec) % 1000000000;
    pthread_cond_timedwait(&lock->changed, &lock->mutex, &time);
#endif
    return true;
}

/* wanted is a condition that the lock must have, or NULL. */
static bool take(TqLockState *lock, bool recursive, const NSInteger *wanted, bool waits, NSDate *limit) {
    pthread_mutex_lock(&lock->mutex);
    bool mine;
    for (;;) {
        mine = !lock->depth || (recursive && pthread_equal(lock->owner, pthread_self()));
        mine = mine && (!wanted || *wanted == lock->condition);
        if (mine || !waits || !pause_until(lock, limit))
            break;
    }
    if (mine) {
        lock->depth++;
        lock->owner = pthread_self();
    }
    pthread_mutex_unlock(&lock->mutex);
    return mine;
}
static void give(id object, SEL selector, TqLockState *lock, const NSInteger *condition) {
    pthread_mutex_lock(&lock->mutex);
    bool held = lock->depth > 0;
    if (held && --lock->depth == 0) {
        if (condition)
            lock->condition = *condition;
        /* With conditions the one that is woken may be another than the one that can go on. */
        condition || [object isKindOfClass:[NSConditionLock class]] ? pthread_cond_broadcast(&lock->changed)
                                                                     : pthread_cond_signal(&lock->changed);
    }
    pthread_mutex_unlock(&lock->mutex);
    if (!held)
        NSLog(@"*** -[%s %s]: lock (%@) unlocked when not locked", object_getClassName(object), sel_getName(selector), object);
}

static void set_name(TqLockState *lock, NSString *name) {
    NSString *copy = [name copy];
    pthread_mutex_lock(&lock->mutex);
    NSString *old = lock->name;
    lock->name = copy;
    pthread_mutex_unlock(&lock->mutex);
    [old release];
}
static NSString *get_name(TqLockState *lock) {
    pthread_mutex_lock(&lock->mutex);
    NSString *name = [lock->name retain];
    pthread_mutex_unlock(&lock->mutex);
    return [name autorelease];
}
static NSString *quoted(TqLockState *lock) {
    NSString *name = get_name(lock);
    return name ? [NSString stringWithFormat:@"'%@'", name] : @"nil";
}

#define COMMON                                                                                      \
    - (void)dealloc {                                                                               \
        end(&_state);                                                                               \
        [super dealloc];                                                                            \
    }                                                                                               \
    - (NSString *)name { return get_name(&_state); }                                                \
    - (void)setName:(NSString *)name { set_name(&_state, name); }

@implementation NSLock
COMMON
- (instancetype)init {
    if ((self = [super init]))
        begin(&_state);
    return self;
}
- (void)lock { take(&_state, false, NULL, true, nil); }
- (BOOL)tryLock { return take(&_state, false, NULL, false, nil); }
- (BOOL)lockBeforeDate:(NSDate *)limit { return take(&_state, false, NULL, limit != nil, limit); }
- (void)unlock { give(self, _cmd, &_state, NULL); }
- (NSString *)description { return [NSString stringWithFormat:@"<%s: %p>{name = %@}", object_getClassName(self), (void *)self, quoted(&_state)]; }
@end

@implementation NSRecursiveLock
COMMON
- (instancetype)init {
    if ((self = [super init]))
        begin(&_state);
    return self;
}
- (void)lock { take(&_state, true, NULL, true, nil); }
- (BOOL)tryLock { return take(&_state, true, NULL, false, nil); }
- (BOOL)lockBeforeDate:(NSDate *)limit { return take(&_state, true, NULL, limit != nil, limit); }
- (void)unlock { give(self, _cmd, &_state, NULL); }
- (NSString *)description {
    return [NSString stringWithFormat:@"<%s: %p>{recursion count = %ld, name = %@}", object_getClassName(self), (void *)self, _state.depth,
                                      quoted(&_state)];
}
@end

@implementation NSConditionLock
COMMON
- (instancetype)init { return [self initWithCondition:0]; }
- (instancetype)initWithCondition:(NSInteger)condition {
    if ((self = [super init])) {
        begin(&_state);
        _state.condition = condition;
    }
    return self;
}
- (NSInteger)condition {
    pthread_mutex_lock(&_state.mutex);
    NSInteger condition = _state.condition;
    pthread_mutex_unlock(&_state.mutex);
    return condition;
}
- (void)lock { take(&_state, false, NULL, true, nil); }
- (void)lockWhenCondition:(NSInteger)condition { take(&_state, false, &condition, true, nil); }
- (BOOL)tryLock { return take(&_state, false, NULL, false, nil); }
- (BOOL)tryLockWhenCondition:(NSInteger)condition { return take(&_state, false, &condition, false, nil); }
- (BOOL)lockBeforeDate:(NSDate *)limit { return take(&_state, false, NULL, limit != nil, limit); }
- (BOOL)lockWhenCondition:(NSInteger)condition beforeDate:(NSDate *)limit { return take(&_state, false, &condition, limit != nil, limit); }
- (void)unlock { give(self, _cmd, &_state, NULL); }
- (void)unlockWithCondition:(NSInteger)condition { give(self, _cmd, &_state, &condition); }
- (NSString *)description {
    return [NSString stringWithFormat:@"<%s: %p>{condition = %ld, name = %@}", object_getClassName(self), (void *)self,
                                      (long)[self condition], quoted(&_state)];
}
@end

/* This one is the system's own pair: the program holds the mutex itself, so the name is under the object's own lock. */
@implementation NSCondition
- (void)dealloc {
    end(&_state);
    [super dealloc];
}
- (NSString *)name {
    @synchronized(self) {
        return [[_state.name retain] autorelease];
    }
}
- (void)setName:(NSString *)name {
    @synchronized(self) {
        NSString *old = _state.name;
        _state.name = [name copy];
        [old release];
    }
}
- (instancetype)init {
    if ((self = [super init]))
        begin(&_state);
    return self;
}
- (void)lock { pthread_mutex_lock(&_state.mutex); }
- (void)unlock { pthread_mutex_unlock(&_state.mutex); }
- (void)wait { pthread_cond_wait(&_state.changed, &_state.mutex); }
- (BOOL)waitUntilDate:(NSDate *)limit { return limit && pause_until(&_state, limit) && [limit timeIntervalSinceNow] > 0; }
- (void)signal { pthread_cond_signal(&_state.changed); }
- (void)broadcast { pthread_cond_broadcast(&_state.changed); }
- (NSString *)description { return [NSString stringWithFormat:@"<%s: %p>{name = %@}", object_getClassName(self), (void *)self,
                                      [self name] ? [NSString stringWithFormat:@"'%@'", [self name]] : @"nil"]; }
@end
