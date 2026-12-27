/* SPDX-License-Identifier: BSD-2-Clause */
/* NSNotificationCenter and the local CFNotificationCenter, which are one table (docs/lld/errors-and-notices.md §2). */
#include <CoreFoundation/CFNotificationCenter.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSException.h>
#import <Foundation/NSNotification.h>
#import <Foundation/NSString.h>

#include <objc/message.h>
#include <pthread.h>

#include "TqCollections.h"
#include "TqRuntime.h"

/* ---- NSNotification */

@interface NSConcreteNotification : NSNotification {
    NSString *_name;
    id _object;
    NSDictionary *_info;
}
@end

@implementation NSNotification
@dynamic name, object, userInfo;
+ (instancetype)allocWithZone:(NSZone *)zone {
    return [self == [NSNotification class] ? [NSConcreteNotification class] : self tq_allocPlain:zone];
}
+ (id)tq_allocPlain:(NSZone *)zone { return [super allocWithZone:zone]; }
- (instancetype)init { return [super init]; }
- (instancetype)initWithName:(NSNotificationName)name object:(id)object userInfo:(NSDictionary *)info {
    (void)name, (void)object, (void)info;
    TqRaise(TqInvalidArgument, "*** initialization method -%s cannot be sent to an abstract object of class %s: Create a concrete "
            "instance!", sel_getName(_cmd), object_getClassName(self));
}
+ (instancetype)notificationWithName:(NSNotificationName)name object:(id)object {
    return [[[self alloc] initWithName:name object:object userInfo:nil] autorelease];
}
+ (instancetype)notificationWithName:(NSNotificationName)name object:(id)object userInfo:(NSDictionary *)info {
    return [[[self alloc] initWithName:name object:object userInfo:info] autorelease];
}
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}
- (BOOL)isEqual:(id)other {
    if (self == other)
        return YES;
    if (![other isKindOfClass:[NSNotification class]])
        return NO;
    id mine[] = {[self name], [self object], [self userInfo]}, theirs[] = {[other name], [other object], [other userInfo]};
    for (int i = 0; i < 3; i++)
        if (mine[i] != theirs[i] && ![mine[i] isEqual:theirs[i]])
            return NO;
    return YES;
}
- (NSUInteger)hash { return [[self name] hash]; }
- (NSString *)description {
    NSMutableString *text = [NSMutableString stringWithFormat:@"%s %p {name = %@", object_getClassName(self), (void *)self, [self name]];
    if ([self object])
        [text appendFormat:@"; object = %@", [self object]];
    if ([self userInfo])
        [text appendFormat:@"; userInfo = %@", [self userInfo]];
    [text appendString:@"}"];
    return text;
}
@end

@implementation NSConcreteNotification
- (instancetype)init {
    TqRaise((CFStringRef)NSGenericException, "*** -[%s init]: should never be used", object_getClassName(self));
}
- (instancetype)initWithName:(NSNotificationName)name object:(id)object userInfo:(NSDictionary *)info {
    self = [super init];
    _name = [name copy];
    _object = [object retain];
    _info = [info retain];
    return self;
}
- (void)dealloc {
    [_name release];
    [_object release];
    [_info release];
    [super dealloc];
}
- (NSNotificationName)name { return _name; }
- (id)object { return _object; }
- (NSDictionary *)userInfo { return _info; }
@end

/* ---- The table */

typedef enum { TqBySelector, TqByFunction, TqByBlock } TqHow;

/* One registration. It is what addObserverForName:… answers, too. */
@interface TqObserver : NSObject {
@public
    unsigned long order;       /* the later it was added, the higher */
    const void *observer;      /* to compare with only */
    id weak;                   /* the same, TqBySelector */
    const void *object;        /* to compare with only */
    NSString *name;
    TqHow how;
    union {
        SEL selector;
        CFNotificationCallback function;
        void (^block)(NSNotification *);
    } call;
    bool removed;
}
@end
@implementation TqObserver
- (void)dealloc {
    if (how == TqBySelector)
        objc_destroyWeak(&weak);
    if (how == TqByBlock)
        [call.block release];
    [name release];
    [super dealloc];
}
@end

typedef struct {
    TqInstance base;
    pthread_mutex_t lock;
    unsigned long added;
    NSMutableDictionary *named; /* a name's observers, in an array each */
    NSMutableArray *any;        /* those for every name */
} TqCenter;

@interface TqNotificationCenter : NSObject
@end
@implementation TqNotificationCenter
- (CFTypeID)tq_typeID { return TqTypeNotificationCenter; }
- (void)dealloc {
    TqCenter *center = (TqCenter *)(void *)self;
    [center->named release];
    [center->any release];
    pthread_mutex_destroy(&center->lock);
    TqDestroy(self);
    return;
    [super dealloc]; /* not reached: TqDestroy has ended the object */
}
- (NSString *)description { return [NSString stringWithFormat:@"<CFNotificationCenter %p [%p]>", (void *)self, (const void *)kCFAllocatorSystemDefault]; }
@end

static TqCenter *create_center(void) {
    TqCenter *center = TqCreate(NULL, [TqNotificationCenter class], TqTypeNotificationCenter, sizeof *center);
    if (!center || pthread_mutex_init(&center->lock, NULL))
        TqFail("no memory for a notification center");
    center->named = [[NSMutableDictionary alloc] init];
    center->any = [[NSMutableArray alloc] init];
    return center;
}

/* Those that no one can call any more. */
static bool is_dead(TqObserver *each) {
    if (each->how != TqBySelector)
        return false;
    id observer = objc_loadWeakRetained(&each->weak);
    if (!observer)
        return true;
    [observer autorelease];
    return false;
}

static TqObserver *make(NSString *name, const void *object, TqHow how) {
    TqObserver *made = [[TqObserver alloc] init];
    made->how = how;
    made->name = [name copy];
    made->object = object;
    return made;
}
/* Takes over the caller's reference. */
static void put(TqCenter *center, TqObserver *made) {
    TQ_ROOM(dead, 8);
    CFIndex count = 0;
    pthread_mutex_lock(&center->lock);
    NSMutableArray *list = made->name ? [center->named objectForKey:made->name] : center->any;
    if (!list) {
        list = [[NSMutableArray alloc] init];
        [center->named setObject:list forKey:made->name];
        [list release];
    }
    /* A list does not grow by observers that are gone: a few from its end are looked at with each new one. */
    for (NSUInteger i = [list count]; i-- > 0 && count < 8 && [list count] - i <= 16;) {
        TqObserver *each = [list objectAtIndex:i];
        if (is_dead(each)) {
            dead[count++] = [each retain];
            [list removeObjectAtIndex:i];
        }
    }
    made->order = ++center->added;
    [list addObject:made];
    pthread_mutex_unlock(&center->lock);
    [made release];
    while (count-- > 0)
        [(id)dead[count] release];
}

/* NULL stands for every observer, name or object. */
static void remove_from(NSMutableArray *list, const void *observer, const void *object, NSMutableArray *gone) {
    for (NSUInteger i = [list count]; i-- > 0;) {
        TqObserver *each = [list objectAtIndex:i];
        bool same = each->how == TqByBlock ? (const void *)each == observer : each->observer == observer;
        if (!same || (object && each->object != object))
            continue;
        __atomic_store_n(&each->removed, true, __ATOMIC_RELEASE);
        [gone addObject:each];
        [list removeObjectAtIndex:i];
    }
}
static void take_out(TqCenter *center, const void *observer, NSString *name, const void *object) {
    NSMutableArray *gone = [[NSMutableArray alloc] init]; /* let go outside the lock */
    pthread_mutex_lock(&center->lock);
    if (name) {
        NSMutableArray *list = [center->named objectForKey:name];
        remove_from(list, observer, object, gone);
        if (list && ![list count])
            [center->named removeObjectForKey:name];
    } else {
        remove_from(center->any, observer, object, gone);
        NSArray *names = [[center->named allKeys] retain];
        for (NSUInteger i = 0; i < [names count]; i++) {
            NSMutableArray *list = [center->named objectForKey:[names objectAtIndex:i]];
            remove_from(list, observer, object, gone);
            if (![list count])
                [center->named removeObjectForKey:[names objectAtIndex:i]];
        }
        [names release];
    }
    pthread_mutex_unlock(&center->lock);
    [gone release];
}

/* The notification is made when the first one needs it. */
static void post(TqCenter *center, NSString *name, const void *object, NSDictionary *info, NSNotification *notification) {
    NSMutableArray *called = [[[NSMutableArray alloc] init] autorelease];
    pthread_mutex_lock(&center->lock);
    NSMutableArray *lists[2] = {name ? [center->named objectForKey:name] : nil, center->any};
    NSUInteger places[2] = {0, 0}, counts[2] = {[lists[0] count], [lists[1] count]};
    while (places[0] < counts[0] || places[1] < counts[1]) {
        TqObserver *next[2];
        for (int i = 0; i < 2; i++)
            next[i] = places[i] < counts[i] ? [lists[i] objectAtIndex:places[i]] : nil;
        int which = !next[0] || (next[1] && next[1]->order < next[0]->order);
        places[which]++;
        if (!next[which]->object || next[which]->object == object)
            [called addObject:next[which]];
    }
    pthread_mutex_unlock(&center->lock);

    for (NSUInteger i = 0; i < [called count]; i++) {
        TqObserver *each = [called objectAtIndex:i];
        if (__atomic_load_n(&each->removed, __ATOMIC_ACQUIRE))
            continue;
        if (each->how == TqByFunction) {
            each->call.function((CFNotificationCenterRef)center, (void *)(uintptr_t)each->observer, (CFStringRef)name, object,
                                (CFDictionaryRef)info);
            continue;
        }
        if (!notification)
            notification = [NSNotification notificationWithName:name object:(id)object userInfo:info];
        if (each->how == TqByBlock) {
            each->call.block(notification);
            continue;
        }
        id observer = [objc_loadWeakRetained(&each->weak) autorelease];
        if (observer)
            TQ_SEND(void, id)(observer, each->call.selector, notification);
    }
}

/* ---- CFNotificationCenter */

#define CENTER(C) ((TqCenter *)(void *)(C))

CFTypeID CFNotificationCenterGetTypeID(void) { return TqTypeNotificationCenter; }

static TqCenter *local_center;
static void make_local(void) { local_center = create_center(); }
CFNotificationCenterRef CFNotificationCenterGetLocalCenter(void) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, make_local);
    return (CFNotificationCenterRef)local_center;
}

CFNotificationCenterRef TqCenterOfItsOwn(int which) {
    static CFNotificationCenterRef centers[2];
    CFNotificationCenterRef center = __atomic_load_n(&centers[which], __ATOMIC_ACQUIRE);
    if (!center) {
        CFNotificationCenterRef made = (CFNotificationCenterRef)create_center();
        if (__atomic_compare_exchange_n(&centers[which], &center, made, false, __ATOMIC_ACQ_REL, __ATOMIC_ACQUIRE))
            return made;
        CFRelease(made);
    }
    return center;
}

/* Behaviour while suspended is for a center of another process. */
void CFNotificationCenterAddObserver(CFNotificationCenterRef center, const void *observer, CFNotificationCallback function,
                                     CFStringRef name, const void *object, CFNotificationSuspensionBehavior behavior) {
    (void)behavior;
    if (!function)
        return;
    TqObserver *made = make((NSString *)name, object, TqByFunction);
    made->observer = observer;
    made->call.function = function;
    put(CENTER(center), made);
}
void CFNotificationCenterRemoveObserver(CFNotificationCenterRef center, const void *observer, CFNotificationName name, const void *object) {
    take_out(CENTER(center), observer, (NSString *)name, object);
}
void CFNotificationCenterRemoveEveryObserver(CFNotificationCenterRef center, const void *observer) {
    take_out(CENTER(center), observer, nil, NULL);
}
void CFNotificationCenterPostNotificationWithOptions(CFNotificationCenterRef center, CFNotificationName name, const void *object,
                                                     CFDictionaryRef info, CFOptionFlags options) {
    (void)options;
    post(CENTER(center), (NSString *)name, object, (NSDictionary *)info, nil);
}
void CFNotificationCenterPostNotification(CFNotificationCenterRef center, CFNotificationName name, const void *object,
                                          CFDictionaryRef info, Boolean immediately) {
    (void)immediately;
    CFNotificationCenterPostNotificationWithOptions(center, name, object, info, 0);
}

/* ---- NSNotificationCenter */

@protocol TqQueue <NSObject>
- (void)addOperations:(NSArray *)operations waitUntilFinished:(BOOL)wait;
@end
@protocol TqBlockOperation
+ (id)blockOperationWithBlock:(void (^)(void))block;
@end

@implementation NSNotificationCenter

static NSNotificationCenter *default_center;
static void make_default(void) {
    default_center = [[NSNotificationCenter alloc] init];
    [(id)default_center->_center release];
    default_center->_center = CFNotificationCenterGetLocalCenter();
}
+ (NSNotificationCenter *)defaultCenter {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    pthread_once(&once, make_default);
    return default_center;
}
id TqCenterOver(Class class, CFNotificationCenterRef center) {
    static NSNotificationCenter *only;
    @synchronized([NSNotificationCenter class]) {
        if (!only) {
            only = [[class alloc] init];
            [(id)only->_center release];
            only->_center = center;
        }
    }
    return only;
}
- (instancetype)init {
    self = [super init];
    _center = create_center();
    return self;
}
- (void)dealloc {
    [(id)_center release];
    [super dealloc];
}

- (void)addObserver:(id)observer selector:(SEL)selector name:(NSNotificationName)name object:(id)object {
    if (!observer || !selector)
        return;
    TqObserver *made = make(name, object, TqBySelector);
    made->observer = observer;
    objc_initWeak(&made->weak, observer);
    made->call.selector = selector;
    put(_center, made);
}
- (id<NSObject>)addObserverForName:(NSNotificationName)name object:(id)object queue:(NSOperationQueue *)queue
                        usingBlock:(void (^)(NSNotification *))block {
    if (!block)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: Block cannot be nil", object_getClassName(self), sel_getName(_cmd));
    if (queue) { /* the queue is Foundation's, and is reached by its methods (docs/lld/operations.md §3) */
        void (^wanted)(NSNotification *) = [[block copy] autorelease];
        id<TqQueue> to = [[(id<TqQueue>)queue retain] autorelease];
        block = ^(NSNotification *notice) {
            id operation = [(Class<TqBlockOperation>)objc_getClass("NSBlockOperation") blockOperationWithBlock:^{ wanted(notice); }];
            [to addOperations:@[operation] waitUntilFinished:YES];
        };
    }
    TqObserver *made = make(name, object, TqByBlock);
    made->call.block = [block copy];
    [[made retain] autorelease];
    put(_center, made);
    return made;
}

- (void)postNotification:(NSNotification *)notification {
    if (!notification)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: notification is nil", object_getClassName(self), sel_getName(_cmd));
    post(_center, [notification name], [notification object], [notification userInfo], notification);
}
- (void)postNotificationName:(NSNotificationName)name object:(id)object userInfo:(NSDictionary *)info {
    post(_center, name, object, info, nil);
}
- (void)postNotificationName:(NSNotificationName)name object:(id)object {
    [self postNotificationName:name object:object userInfo:nil];
}

- (void)removeObserver:(id)observer { [self removeObserver:observer name:nil object:nil]; }
- (void)removeObserver:(id)observer name:(NSNotificationName)name object:(id)object {
    if (observer)
        take_out(_center, observer, name, object);
}

@end
