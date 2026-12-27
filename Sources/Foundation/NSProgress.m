/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/operations.md §4 */
#include <math.h>
#include <pthread.h>
#include <stdlib.h>

#import <Foundation/Foundation.h>

#include "TqInternal.h"
#include "TqRuntime.h"

#define SAME(NAME) NSString *const NAME = @ #NAME
SAME(NSProgressEstimatedTimeRemainingKey);
SAME(NSProgressThroughputKey);
SAME(NSProgressKindFile);
SAME(NSProgressFileOperationKindKey);
SAME(NSProgressFileOperationKindDownloading);
SAME(NSProgressFileOperationKindDecompressingAfterDownloading);
SAME(NSProgressFileOperationKindReceiving);
SAME(NSProgressFileOperationKindCopying);
SAME(NSProgressFileOperationKindUploading);
SAME(NSProgressFileOperationKindDuplicating);
SAME(NSProgressFileURLKey);
SAME(NSProgressFileTotalCountKey);
SAME(NSProgressFileCompletedCountKey);
SAME(NSProgressFileAnimationImageKey);
SAME(NSProgressFileAnimationImageOriginalRectKey);
SAME(NSProgressFileIconKey);

typedef struct Node {
    NSProgress *self;     /* not retained */
    id weak;              /* the same, for who comes from below and holds nothing */
    struct Node *parent;  /* which holds this one until it is finished */
    struct Node *children, *next;
    int64_t portion;      /* of the parent's total */
    int64_t total, completed;
    bool cancellable, pausable, cancelled, paused;
    NSMutableDictionary *info;
    NSString *kind, *description, *additional;
    void (^handlers[3])(void); /* on cancelling, pausing, resuming */
} Node;
#define OWN ((Node *)_tq_node)

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER; /* of all trees */

/* Which progress is current in a thread, over which other, and for how many units. */
typedef struct Current {
    struct Current *below;
    NSProgress *progress; /* retained */
    int64_t pending;
    bool taken;
} Current;
static pthread_key_t current;
static pthread_once_t once = PTHREAD_ONCE_INIT;
static void begin(void) { pthread_key_create(&current, NULL); }
static Current *top(void) {
    pthread_once(&once, begin);
    return pthread_getspecific(current);
}

/* ---- Under the lock */

static bool is_indeterminate(const Node *node) { return node->completed < 0 || node->total < 0 || (!node->completed && !node->total); }
static bool is_finished(const Node *node) { return !is_indeterminate(node) && node->completed >= node->total; }
static double fraction_of(const Node *node) {
    if (node->total < 0 || node->completed < 0)
        return 0;
    if (!node->total)
        return node->completed ? 1 : 0;
    double done = (double)node->completed;
    for (const Node *each = node->children; each; each = each->next)
        done += fraction_of(each) * (double)each->portion;
    return done / (double)node->total;
}
static void take_out(Node *child) {
    for (Node **place = &child->parent->children; *place; place = &(*place)->next)
        if (*place == child) {
            *place = child->next;
            break;
        }
    child->parent = child->next = NULL;
}

/* Changes a node by the block, and announces that and what follows from it for the node and all above it. If it moves nothing, the
   fractions stay as they are. */
static void change_with(NSProgress *self, NSString *key, bool moves, void (^what)(Node *node)) {
    NSMutableArray *path = [NSMutableArray array];
    Node *node = self->_tq_node;
    pthread_mutex_lock(&lock);
    for (Node *each = moves ? node : NULL; each; each = each->parent) {
        NSProgress *held = objc_loadWeakRetained(&each->weak);
        if (!held)
            break;
        [path addObject:held];
        [held release];
    }
    bool finished = is_finished(node), indeterminate = is_indeterminate(node);
    pthread_mutex_unlock(&lock);
    if (key)
        [self willChangeValueForKey:key];
    for (NSProgress *each in path) {
        [each willChangeValueForKey:@"localizedDescription"];
        [each willChangeValueForKey:@"localizedAdditionalDescription"];
        [each willChangeValueForKey:@"fractionCompleted"];
    }
    pthread_mutex_lock(&lock);
    what(node);
    bool now_finished = is_finished(node), now_indeterminate = is_indeterminate(node);
    pthread_mutex_unlock(&lock);
    if (now_finished != finished) { /* a mark that is announced after it is set: the old value is only its opposite */
        [self willChangeValueForKey:@"finished"];
        [self didChangeValueForKey:@"finished"];
    }
    if (now_indeterminate != indeterminate) {
        [self willChangeValueForKey:@"indeterminate"];
        [self didChangeValueForKey:@"indeterminate"];
    }
    for (NSProgress *each in path) {
        [each didChangeValueForKey:@"fractionCompleted"];
        [each didChangeValueForKey:@"localizedAdditionalDescription"];
        [each didChangeValueForKey:@"localizedDescription"];
    }
    if (key)
        [self didChangeValueForKey:key];
    if (!now_finished)
        return;
    /* It leaves its parent, whose units it was. */
    pthread_mutex_lock(&lock);
    NSProgress *upper = node->parent ? objc_loadWeakRetained(&node->parent->weak) : nil;
    int64_t portion = node->portion;
    pthread_mutex_unlock(&lock);
    if (upper) {
        change_with(upper, @"completedUnitCount", false, ^(Node *parent) {
            if (node->parent == parent) {
                take_out(node);
                parent->completed += portion;
                [node->self autorelease]; /* as a child it was held */
            }
        });
        [upper release];
    }
}

static void change(NSProgress *self, NSString *key, void (^what)(Node *node)) { change_with(self, key, true, what); }

static void call_later(void (^handler)(void)) {
    if (handler)
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), handler);
}

@implementation NSProgress

+ (NSProgress *)currentProgress {
    Current *here = top();
    return here ? [[here->progress retain] autorelease] : nil;
}
+ (NSProgress *)discreteProgressWithTotalUnitCount:(int64_t)count {
    NSProgress *made = [[[self alloc] initWithParent:nil userInfo:nil] autorelease];
    [made setTotalUnitCount:count];
    return made;
}
+ (NSProgress *)progressWithTotalUnitCount:(int64_t)count {
    NSProgress *made = [self discreteProgressWithTotalUnitCount:count];
    Current *here = top();
    if (here && !here->taken) {
        here->taken = true;
        [here->progress addChild:made withPendingUnitCount:here->pending];
    }
    return made;
}
+ (NSProgress *)progressWithTotalUnitCount:(int64_t)count parent:(NSProgress *)parent pendingUnitCount:(int64_t)portion {
    NSProgress *made = [self discreteProgressWithTotalUnitCount:count];
    [parent addChild:made withPendingUnitCount:portion];
    return made;
}

- (instancetype)init { return [self initWithParent:nil userInfo:nil]; }
- (instancetype)initWithParent:(NSProgress *)parent userInfo:(NSDictionary *)info {
    if (parent && (!top() || top()->progress != parent))
        TqRaise(TqInvalidArgument, "*** -[%s initWithParent:userInfo:]: the parent is not the current progress of this thread", class_getName([self class]));
    if (!(self = [super init]))
        return nil;
    Node *own = calloc(1, sizeof *own);
    own->self = self;
    objc_initWeak(&own->weak, self);
    own->cancellable = true;
    own->info = info ? [info mutableCopy] : [[NSMutableDictionary alloc] init];
    _tq_node = own;
    Current *here = top();
    if (parent && !here->taken) {
        here->taken = true;
        [parent addChild:self withPendingUnitCount:here->pending];
    }
    return self;
}
- (void)dealloc {
    if (OWN) {
        pthread_mutex_lock(&lock);
        Node *children = OWN->children;
        OWN->children = NULL;
        for (Node *each = children; each; each = each->next)
            each->parent = NULL;
        pthread_mutex_unlock(&lock);
        while (children) {
            Node *next = children->next;
            children->next = NULL;
            [children->self release];
            children = next;
        }
        objc_destroyWeak(&OWN->weak);
        [OWN->info release];
        [OWN->kind release];
        [OWN->description release];
        [OWN->additional release];
        for (int i = 0; i < 3; i++)
            [OWN->handlers[i] release];
        free(OWN);
    }
    [super dealloc];
}
+ (BOOL)automaticallyNotifiesObserversForKey:(NSString *)key {
    (void)key;
    return NO;
}

/* ---- The tree */

- (void)becomeCurrentWithPendingUnitCount:(int64_t)count {
    for (Current *each = top(); each; each = each->below)
        if (each->progress == self)
            TqRaise(TqInvalidArgument, "*** -[%s becomeCurrentWithPendingUnitCount:]: NSProgress object is already current on this thread %s",
                    class_getName([self class]), [[[NSThread currentThread] description] UTF8String]);
    Current *made = calloc(1, sizeof *made);
    *made = (Current){.below = top(), .progress = [self retain], .pending = count};
    pthread_setspecific(current, made);
}
- (void)resignCurrent {
    Current *here = top();
    if (!here || here->progress != self)
        TqRaise(TqInvalidArgument, "*** -[%s resignCurrent]: NSProgress was not the current progress on this thread %s", class_getName([self class]),
                [[[NSThread currentThread] description] UTF8String]);
    pthread_setspecific(current, here->below);
    int64_t pending = here->pending;
    bool taken = here->taken;
    free(here);
    if (!taken && pending)
        change(self, @"completedUnitCount", ^(Node *node) { node->completed += pending; });
    [self release];
}
- (void)performAsCurrentWithPendingUnitCount:(int64_t)count usingBlock:(void (^)(void))work {
    [self becomeCurrentWithPendingUnitCount:count];
    @try {
        work();
    } @catch (id raised) {
        [self resignCurrent];
        @throw raised;
    }
    [self resignCurrent];
}
- (void)addChild:(NSProgress *)child withPendingUnitCount:(int64_t)portion {
    if (!child)
        return;
    Node *under = child->_tq_node;
    NSProgress *parent = nil;
    __block bool cancelled = false, paused = false;
    pthread_mutex_lock(&lock);
    if (under->parent)
        parent = under->parent->self; /* for its address alone */
    for (Node *each = OWN; each && !parent; each = each->parent)
        if (each == under)
            parent = child; /* it would be above itself */
    pthread_mutex_unlock(&lock);
    if (parent)
        TqRaise(TqInvalidArgument, "*** -[%s addChild:withPendingUnitCount:]: NSProgress %p was already the child of another progress %p",
                class_getName([self class]), (void *)child, (void *)parent);
    [child retain];
    change(self, nil, ^(Node *node) {
        under->parent = node;
        under->portion = portion;
        under->next = node->children, node->children = under;
        cancelled = node->cancelled, paused = node->paused;
    });
    if ([child isFinished])
        change(child, nil, ^(Node *node) { (void)node; });
    if (cancelled)
        [child cancel];
    if (paused)
        [child pause];
}

/* ---- Counts */

#define READ(TYPE, EXPRESSION)                                                                      \
    pthread_mutex_lock(&lock);                                                                      \
    TYPE value = EXPRESSION;                                                                        \
    pthread_mutex_unlock(&lock);                                                                    \
    return value
- (int64_t)totalUnitCount { READ(int64_t, OWN->total); }
- (int64_t)completedUnitCount { READ(int64_t, OWN->completed); }
- (void)setTotalUnitCount:(int64_t)count { change(self, @"totalUnitCount", ^(Node *node) { node->total = count; }); }
- (void)setCompletedUnitCount:(int64_t)count { change(self, @"completedUnitCount", ^(Node *node) { node->completed = count; }); }
- (double)fractionCompleted { READ(double, fraction_of(OWN)); }
- (BOOL)isIndeterminate { READ(BOOL, is_indeterminate(OWN)); }
- (BOOL)isFinished { READ(BOOL, is_finished(OWN)); }
- (BOOL)isOld { return NO; }

/* ---- Cancelling and pausing */

- (BOOL)isCancellable { READ(BOOL, OWN->cancellable); }
- (BOOL)isPausable { READ(BOOL, OWN->pausable); }
- (BOOL)isCancelled { READ(BOOL, OWN->cancelled); }
- (BOOL)isPaused { READ(BOOL, OWN->paused); }
- (void)tq_set:(NSString *)key at:(bool *)place to:(bool)value {
    [self willChangeValueForKey:key];
    pthread_mutex_lock(&lock);
    *place = value;
    pthread_mutex_unlock(&lock);
    [self didChangeValueForKey:key];
}
- (void)setCancellable:(BOOL)value { [self tq_set:@"cancellable" at:&OWN->cancellable to:value]; }
- (void)setPausable:(BOOL)value { [self tq_set:@"pausable" at:&OWN->pausable to:value]; }

enum { OnCancel, OnPause, OnResume };
- (void)tq_mark:(bool *)place to:(bool)value key:(NSString *)key handler:(int)which selector:(SEL)selector {
    NSMutableArray *children = [NSMutableArray array];
    pthread_mutex_lock(&lock);
    bool same = *place == value;
    void (^handler)(void) = same ? nil : [OWN->handlers[which] retain];
    for (Node *each = OWN->children; each; each = each->next)
        [children addObject:each->self]; /* which this one holds */
    pthread_mutex_unlock(&lock);
    if (same)
        return;
    [self tq_set:key at:place to:value];
    call_later(handler);
    [handler release];
    [children makeObjectsPerformSelector:selector];
}
- (void)cancel { [self tq_mark:&OWN->cancelled to:true key:@"cancelled" handler:OnCancel selector:_cmd]; }
- (void)pause { [self tq_mark:&OWN->paused to:true key:@"paused" handler:OnPause selector:_cmd]; }
- (void)resume { [self tq_mark:&OWN->paused to:false key:@"paused" handler:OnResume selector:_cmd]; }

- (void)tq_setHandler:(int)which to:(void (^)(void))block now:(const bool *)mark {
    block = [block copy];
    pthread_mutex_lock(&lock);
    id old = OWN->handlers[which];
    OWN->handlers[which] = block;
    bool now = mark && *mark;
    pthread_mutex_unlock(&lock);
    [old release];
    if (now)
        call_later(block);
}
- (void)setCancellationHandler:(void (^)(void))block { [self tq_setHandler:OnCancel to:block now:&OWN->cancelled]; }
- (void)setPausingHandler:(void (^)(void))block { [self tq_setHandler:OnPause to:block now:&OWN->paused]; }
- (void)setResumingHandler:(void (^)(void))block { [self tq_setHandler:OnResume to:block now:NULL]; }
#define OBJECT(PLACE)                                                                               \
    pthread_mutex_lock(&lock);                                                                      \
    id value = [PLACE retain];                                                                      \
    pthread_mutex_unlock(&lock);                                                                    \
    return [value autorelease]
- (void (^)(void))cancellationHandler { OBJECT(OWN->handlers[OnCancel]); }
- (void (^)(void))pausingHandler { OBJECT(OWN->handlers[OnPause]); }
- (void (^)(void))resumingHandler { OBJECT(OWN->handlers[OnResume]); }

/* ---- What it is of */

- (NSDictionary *)userInfo {
    pthread_mutex_lock(&lock);
    NSDictionary *info = [OWN->info copy];
    pthread_mutex_unlock(&lock);
    return [info autorelease];
}
- (void)setUserInfoObject:(id)object forKey:(NSProgressUserInfoKey)key {
    static NSString *const announced[] = {@"userInfo", @"localizedDescription", @"localizedAdditionalDescription"};
    for (int i = 0; i < 3; i++)
        [self willChangeValueForKey:announced[i]];
    pthread_mutex_lock(&lock);
    id old = [[OWN->info objectForKey:key] retain];
    if (object)
        [OWN->info setObject:object forKey:key];
    else
        [OWN->info removeObjectForKey:key];
    pthread_mutex_unlock(&lock);
    [old release];
    for (int i = 2; i >= 0; i--)
        [self didChangeValueForKey:announced[i]];
}
- (id)tq_infoFor:(NSString *)key { OBJECT([OWN->info objectForKey:key]); }
#define INFO(TYPE, GETTER, SETTER, KEY)                                                             \
    -(TYPE *)GETTER { return [self tq_infoFor:KEY]; }                                               \
    -(void)SETTER : (TYPE *)value { [self setUserInfoObject:value forKey:KEY]; }
INFO(NSNumber, estimatedTimeRemaining, setEstimatedTimeRemaining, NSProgressEstimatedTimeRemainingKey)
INFO(NSNumber, throughput, setThroughput, NSProgressThroughputKey)
INFO(NSString, fileOperationKind, setFileOperationKind, NSProgressFileOperationKindKey)
INFO(NSURL, fileURL, setFileURL, NSProgressFileURLKey)
INFO(NSNumber, fileTotalCount, setFileTotalCount, NSProgressFileTotalCountKey)
INFO(NSNumber, fileCompletedCount, setFileCompletedCount, NSProgressFileCompletedCountKey)

- (void)tq_set:(NSString *)key text:(NSString **)place to:(NSString *)value {
    value = [value copy];
    [self willChangeValueForKey:key];
    pthread_mutex_lock(&lock);
    NSString *old = *place;
    *place = value;
    pthread_mutex_unlock(&lock);
    [self didChangeValueForKey:key];
    [old release];
}
- (NSProgressKind)kind { OBJECT(OWN->kind); }
- (void)setKind:(NSProgressKind)kind {
    [self willChangeValueForKey:@"localizedDescription"];
    [self tq_set:@"kind" text:&OWN->kind to:kind];
    [self didChangeValueForKey:@"localizedDescription"];
}
- (void)setLocalizedDescription:(NSString *)text { [self tq_set:@"localizedDescription" text:&OWN->description to:text]; }
- (void)setLocalizedAdditionalDescription:(NSString *)text { [self tq_set:@"localizedAdditionalDescription" text:&OWN->additional to:text]; }

/* A count of bytes as a person reads it. */
static NSString *size_text(long long bytes) {
    if (llabs(bytes) < 1000)
        return bytes == 1 ? @"1 byte" : bytes ? [NSString stringWithFormat:@"%lld bytes", bytes] : @"Zero KB";
    static const char *const units[] = {"KB", "MB", "GB", "TB", "PB", "EB"};
    double value = (double)bytes / 1000;
    int unit = 0;
    while (fabs(value) >= 999.5 && unit < 5)
        value /= 1000, unit++;
    int places = unit == 0 ? 0 : unit == 1 ? 1 : 2;
    return [NSString stringWithFormat:@"%.*f %s", places, value, units[unit]];
}
static NSString *time_text(double seconds) {
    static const struct { long length; const char *name; } units[] = {{86400, "day"}, {3600, "hour"}, {60, "minute"}, {1, "second"}};
    long left = lround(fmax(seconds, 0));
    NSMutableArray *parts = [NSMutableArray array];
    for (int i = 0; i < 4; i++) {
        long count = left / units[i].length;
        left %= units[i].length;
        if (count && [parts count] < 2)
            [parts addObject:[NSString stringWithFormat:@"%ld %s%s", count, units[i].name, count == 1 ? "" : "s"]];
    }
    return [parts count] ? [parts componentsJoinedByString:@", "] : @"0 seconds";
}
- (NSString *)localizedDescription {
    pthread_mutex_lock(&lock);
    NSString *set = [OWN->description retain];
    bool is_file = [OWN->kind isEqualToString:NSProgressKindFile], plain = !OWN->total || is_indeterminate(OWN);
    double fraction = fraction_of(OWN);
    pthread_mutex_unlock(&lock);
    if (set)
        return [set autorelease];
    if (!is_file)
        return plain ? @"" : [NSString stringWithFormat:@"%.0f%% completed", floor(fraction * 100 + 1e-9)];
    NSString *kind = [self fileOperationKind], *verb = @"Processing";
    NSDictionary *verbs = @{
        NSProgressFileOperationKindDownloading : @"Downloading",
        NSProgressFileOperationKindDecompressingAfterDownloading : @"Decompressing",
        NSProgressFileOperationKindReceiving : @"Receiving",
        NSProgressFileOperationKindCopying : @"Copying",
        NSProgressFileOperationKindUploading : @"Uploading",
        NSProgressFileOperationKindDuplicating : @"Duplicating"
    };
    if (kind && [verbs objectForKey:kind])
        verb = [verbs objectForKey:kind];
    NSNumber *count = [self fileTotalCount];
    NSString *name = [[self fileURL] lastPathComponent];
    if (count && [count integerValue] != 1)
        return [NSString stringWithFormat:@"%@ %@ files…", verb, count];
    return name ? [NSString stringWithFormat:@"%@ “%@”…", verb, name] : [NSString stringWithFormat:@"%@ files…", verb];
}
- (NSString *)localizedAdditionalDescription {
    pthread_mutex_lock(&lock);
    NSString *set = [OWN->additional retain];
    bool is_file = [OWN->kind isEqualToString:NSProgressKindFile], plain = !OWN->total || is_indeterminate(OWN);
    long long done = OWN->completed, total = OWN->total;
    pthread_mutex_unlock(&lock);
    if (set)
        return [set autorelease];
    if (plain)
        return @"";
    NSMutableString *text = is_file ? [NSMutableString stringWithFormat:@"%@ of %@", size_text(done), size_text(total)]
                                    : [NSMutableString stringWithFormat:@"%lld of %lld", done, total];
    if (is_file && [self throughput])
        [text appendFormat:@" (%@/s)", size_text([[self throughput] longLongValue])];
    if ([self estimatedTimeRemaining])
        [text appendFormat:@" — About %@ remaining", time_text([[self estimatedTimeRemaining] doubleValue])];
    return text;
}

/* No service carries progress from one process to another. */
- (void)publish {}
- (void)unpublish {}
+ (id)addSubscriberForFileURL:(NSURL *)url withPublishingHandler:(NSProgressPublishingHandler)handler {
    (void)url, (void)handler;
    return [[[NSObject alloc] init] autorelease];
}
+ (void)removeSubscriber:(id)subscriber { (void)subscriber; }

- (NSString *)description {
    pthread_mutex_lock(&lock);
    const Node *up = OWN->parent;
    long long done = OWN->completed, total = OWN->total, portion = up ? OWN->portion : 0;
    double fraction = fraction_of(OWN);
    const void *parent = up ? up->self : NULL;
    pthread_mutex_unlock(&lock);
    return [NSString stringWithFormat:@"<%s: %p> : Parent: 0x%lx (portion: %lld) / Fraction completed: %.4f / Completed: %lld of %lld  ",
                                      class_getName([self class]), (void *)self, (unsigned long)parent, portion, fraction, done, total];
}

@end
