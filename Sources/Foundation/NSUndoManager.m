/* SPDX-License-Identifier: BSD-2-Clause */
/* Undo and redo (docs/designs/dynamic.md §6). Which notices are posted, and in what order, is observed on a Mac. */
#import <Foundation/Foundation.h>
#include <objc/message.h>

#include "TqRuntime.h"

NSString *const NSUndoManagerGroupIsDiscardableKey = @"NSUndoManagerGroupIsDiscardableKey";
NSNotificationName const NSUndoManagerCheckpointNotification = @"NSUndoManagerCheckpointNotification";
NSNotificationName const NSUndoManagerWillUndoChangeNotification = @"NSUndoManagerWillUndoChangeNotification";
NSNotificationName const NSUndoManagerWillRedoChangeNotification = @"NSUndoManagerWillRedoChangeNotification";
NSNotificationName const NSUndoManagerDidUndoChangeNotification = @"NSUndoManagerDidUndoChangeNotification";
NSNotificationName const NSUndoManagerDidRedoChangeNotification = @"NSUndoManagerDidRedoChangeNotification";
NSNotificationName const NSUndoManagerDidOpenUndoGroupNotification = @"NSUndoManagerDidOpenUndoGroupNotification";
NSNotificationName const NSUndoManagerWillCloseUndoGroupNotification = @"NSUndoManagerWillCloseUndoGroupNotification";
NSNotificationName const NSUndoManagerDidCloseUndoGroupNotification = @"NSUndoManagerDidCloseUndoGroupNotification";

/* ---- What is undone */

@interface TqUndoAction : NSObject {
@public
    id target;         /* a weak reference: a target may end before its actions */
    const void *which; /* the same, only to compare */
    SEL selector;
    id object;
    NSInvocation *invocation;
    void (^handler)(id target);
}
@end
@implementation TqUndoAction
- (instancetype)initWithTarget:(id)the_target {
    if ((self = [super init])) {
        objc_initWeak(&target, the_target);
        which = the_target;
    }
    return self;
}
- (void)dealloc {
    objc_destroyWeak(&target);
    [object release];
    [invocation release];
    [handler release];
    [super dealloc];
}
- (void)perform {
    id there = objc_loadWeak(&target);
    if (handler)
        handler(there);
    else if (invocation)
        [invocation invokeWithTarget:there];
    else if (there && selector)
        TQ_SEND(void, id)(there, selector, object);
}
@end

@interface TqUndoGroup : NSObject {
@public
    TqUndoGroup *parent;     /* not retained, and nil for the outermost */
    NSMutableArray *actions; /* and groups */
    NSString *name;          /* of an outermost one */
    bool named;              /* by the program, so it is kept without an action */
    bool discardable;
}
@end
@implementation TqUndoGroup
- (instancetype)init {
    if ((self = [super init]))
        actions = [[NSMutableArray alloc] init];
    return self;
}
- (void)dealloc {
    [actions release];
    [name release];
    [super dealloc];
}
- (void)perform {
    for (id each in [actions reverseObjectEnumerator])
        [each perform];
}
/* Without the actions of that target, and without the groups that this leaves empty. */
- (void)removeTarget:(const void *)target {
    for (NSUInteger i = [actions count]; i-- > 0;) {
        id each = [actions objectAtIndex:i];
        bool goes;
        if ([each isKindOfClass:[TqUndoGroup class]]) {
            [each removeTarget:target];
            goes = ![((TqUndoGroup *)each)->actions count];
        } else
            goes = ((TqUndoAction *)each)->which == target;
        if (goes)
            [actions removeObjectAtIndex:i];
    }
}
- (NSUInteger)countOfGroups {
    NSUInteger count = 0;
    for (id each in actions)
        count += [each isKindOfClass:[TqUndoGroup class]];
    return count;
}
@end

static TqUndoGroup *outermost(TqUndoGroup *group) {
    while (group && group->parent)
        group = group->parent;
    return group;
}

/* ---- What prepareWithInvocationTarget: answers */

@interface NSUndoManager (TqUndo)
- (void)tq_add:(TqUndoAction *)action;
@end

@interface TqUndoProxy : NSProxy {
@public
    NSUndoManager *manager;
    id target; /* not retained: the message follows at once */
}
@end
@implementation TqUndoProxy
- (void)dealloc {
    [manager release];
    [super dealloc];
}
- (NSMethodSignature *)methodSignatureForSelector:(SEL)selector {
    NSMethodSignature *signature = [target methodSignatureForSelector:selector];
    if (!signature)
        [NSException raise:NSInvalidArgumentException format:@"*** -[NSProxy doesNotRecognizeSelector:%s] called!", sel_getName(selector)];
    return signature;
}
- (void)forwardInvocation:(NSInvocation *)invocation {
    if (![manager isUndoRegistrationEnabled])
        return;
    [invocation setTarget:nil]; /* so that it is not retained */
    [invocation retainArguments];
    TqUndoAction *action = [[[TqUndoAction alloc] initWithTarget:target] autorelease];
    action->invocation = [invocation retain];
    [manager tq_add:action];
}
@end

/* ---- */

@implementation NSUndoManager

- (instancetype)init {
    if ((self = [super init])) {
        _tq_undo = [[NSMutableArray alloc] init];
        _tq_redo = [[NSMutableArray alloc] init];
        _tq_modes = [[NSArray alloc] initWithObjects:NSDefaultRunLoopMode, nil];
        _tq_by_event = YES;
    }
    return self;
}
- (void)dealloc {
    [_tq_undo release];
    [_tq_redo release];
    [_tq_modes release];
    [super dealloc];
}

static void post(NSUndoManager *self, NSString *name) { [[NSNotificationCenter defaultCenter] postNotificationName:name object:self]; }

static void invalid(NSUndoManager *self, const char *where, NSString *what) {
    [NSException raise:NSInternalInconsistencyException format:@"%s: NSUndoManager %p is in invalid state, %@", where, (void *)self, what];
}

/* A group in the open one, or else on that list. */
- (TqUndoGroup *)tq_open:(NSMutableArray *)list {
    TqUndoGroup *group = [[[TqUndoGroup alloc] init] autorelease];
    group->parent = _tq_open;
    if (!_tq_open)
        [list addObject:group];
    else
        [((TqUndoGroup *)_tq_open)->actions addObject:group];
    _tq_open = group;
    return group;
}

/* Closes the open group, which stays in what it is in unless it is to be removed. */
- (void)tq_closeRemoving:(BOOL)removes from:(NSMutableArray *)list {
    TqUndoGroup *group = [[_tq_open retain] autorelease];
    _tq_open = group->parent;
    group->parent = nil;
    if (removes && ![group->actions count] && !group->named)
        [_tq_open ? ((TqUndoGroup *)_tq_open)->actions : list removeObjectIdenticalTo:group];
    else if (_tq_open && !_tq_undoing && !_tq_redoing)
        [_tq_redo removeAllObjects]; /* it is one more thing done */
    if (!_tq_open)
        [self tq_trim];
}
- (void)tq_trim {
    NSUInteger open = _tq_open ? 1 : 0;
    while (_tq_levels && [_tq_undo count] > _tq_levels + open)
        [_tq_undo removeObjectAtIndex:0];
    while (_tq_levels && [_tq_redo count] > _tq_levels)
        [_tq_redo removeObjectAtIndex:0];
}

- (void)tq_schedule {
    _tq_scheduled = YES;
    [[NSRunLoop currentRunLoop] performSelector:@selector(tq_endEvent) target:self argument:nil order:NSUndoCloseGroupingRunLoopOrdering modes:_tq_modes];
}
- (void)tq_beginEvent {
    [self tq_open:_tq_undo];
    if (!_tq_scheduled)
        [self tq_schedule];
    post(self, NSUndoManagerDidOpenUndoGroupNotification);
}
- (void)tq_endEvent {
    _tq_scheduled = NO;
    if (_tq_open && _tq_by_event)
        [self tq_endRemoving:YES];
}
- (void)tq_endRemoving:(BOOL)removes {
    post(self, NSUndoManagerCheckpointNotification);
    TqUndoGroup *group = [[_tq_open retain] autorelease];
    if (!group) {
        invalid(self, "_endUndoGroupRemovingIfEmpty:", @"endUndoGrouping called with no matching begin\n");
        return;
    }
    post(self, NSUndoManagerWillCloseUndoGroupNotification);
    [self tq_closeRemoving:removes from:_tq_undo];
    NSDictionary *info = group->discardable ? [NSDictionary dictionaryWithObject:[NSNumber numberWithBool:YES] forKey:NSUndoManagerGroupIsDiscardableKey] : nil;
    [[NSNotificationCenter defaultCenter] postNotificationName:NSUndoManagerDidCloseUndoGroupNotification object:self userInfo:info];
}

- (void)beginUndoGrouping {
    if (!_tq_open && _tq_by_event)
        [self tq_beginEvent];
    post(self, NSUndoManagerCheckpointNotification);
    [self tq_open:_tq_undo];
    post(self, NSUndoManagerDidOpenUndoGroupNotification);
}
- (void)endUndoGrouping { [self tq_endRemoving:NO]; }

- (NSInteger)groupingLevel {
    NSInteger level = 0;
    for (TqUndoGroup *each = _tq_open; each; each = each->parent)
        level++;
    return level;
}

- (void)disableUndoRegistration { _tq_disabled++; }
- (void)enableUndoRegistration {
    if (!_tq_disabled)
        invalid(self, "enableUndoRegistration", @"enableUndoRegistration may only be invoked with matching call to disableUndoRegistration\n");
    _tq_disabled--;
}
- (BOOL)isUndoRegistrationEnabled { return !_tq_disabled; }

- (BOOL)groupsByEvent { return _tq_by_event; }
- (void)setGroupsByEvent:(BOOL)groups { _tq_by_event = groups; }
- (NSUInteger)levelsOfUndo { return _tq_levels; }
- (void)setLevelsOfUndo:(NSUInteger)levels {
    _tq_levels = levels;
    [self tq_trim];
}
- (NSArray *)runLoopModes { return [[_tq_modes retain] autorelease]; }
- (void)setRunLoopModes:(NSArray *)modes {
    [_tq_modes autorelease];
    _tq_modes = [modes copy];
    if (_tq_scheduled) {
        [[NSRunLoop currentRunLoop] cancelPerformSelector:@selector(tq_endEvent) target:self argument:nil];
        [self tq_schedule];
    }
}

/* ---- */

/* Performs the last group of a list, with a new one open for what is registered meanwhile. */
- (void)tq_performLastOf:(NSMutableArray *)list into:(NSMutableArray *)other undoes:(BOOL)undoes {
    TqUndoGroup *group = [[[list lastObject] retain] autorelease], *before = _tq_open;
    TqUndoGroup *named = undoes && before ? outermost(before) : group;
    if (undoes)
        _tq_open = nil; /* it does not lie in what is open */
    TqUndoGroup *reverse = [self tq_open:other], *outer = outermost(reverse);
    if (outer->name != named->name) {
        [outer->name release];
        outer->name = [named->name copy];
    }
    if (!undoes)
        outer->named = named->named;
    outer->discardable = group->discardable;
    [group perform];
    post(self, NSUndoManagerCheckpointNotification);
    if (!undoes)
        post(self, NSUndoManagerCheckpointNotification);
    [group retain];
    [list removeObjectIdenticalTo:group];
    if (!_tq_open) { /* the program has removed everything */
        [group release];
        invalid(self, "_endUndoGroupRemovingIfEmpty:", @"endUndoGrouping called with no matching begin\n");
        return;
    }
    [self tq_closeRemoving:YES from:other];
    [group release];
    if (undoes)
        _tq_open = before;
}

- (void)undo {
    post(self, NSUndoManagerCheckpointNotification);
    NSInteger level = [self groupingLevel];
    if (level == 1 && _tq_by_event && !_tq_undoing && !_tq_redoing)
        [self tq_endRemoving:YES];
    else if (level)
        invalid(self, "undo", @"undo was called with too many nested undo groups");
    [self undoNestedGroup];
}

- (void)undoNestedGroup {
    post(self, NSUndoManagerCheckpointNotification);
    TqUndoGroup *open = _tq_open;
    NSMutableArray *list = open ? open->actions : _tq_undo;
    if (open && ![[list lastObject] isKindOfClass:[TqUndoGroup class]])
        invalid(self, "undoNestedGroup", @"call endUndoGrouping before calling this method\n");
    if (![list count])
        return;
    _tq_undoing = YES;
    post(self, NSUndoManagerWillUndoChangeNotification);
    [self tq_performLastOf:[[list retain] autorelease] into:_tq_redo undoes:YES];
    post(self, NSUndoManagerDidUndoChangeNotification);
    _tq_undoing = NO;
}

- (void)redo {
    post(self, NSUndoManagerCheckpointNotification);
    if (_tq_undoing || _tq_redoing)
        invalid(self, "__redoCommonDoSingle:", @"do not invoke this method while undoing\n");
    if (![_tq_redo count])
        return;
    _tq_redoing = YES;
    post(self, NSUndoManagerWillRedoChangeNotification);
    [self tq_performLastOf:_tq_redo into:_tq_undo undoes:NO];
    post(self, NSUndoManagerDidRedoChangeNotification);
    _tq_redoing = NO;
}

- (BOOL)canUndo { return [_tq_undo count] > 0; }
- (BOOL)canRedo {
    post(self, NSUndoManagerCheckpointNotification);
    return [_tq_redo count] > 0;
}
- (NSUInteger)undoCount {
    if (_tq_undoing)
        return [_tq_undo count] ? [_tq_undo count] - 1 : 0;
    return _tq_open ? [_tq_open countOfGroups] : [_tq_undo count];
}
- (NSUInteger)redoCount {
    if (_tq_undoing)
        return [_tq_open countOfGroups];
    return _tq_redoing ? [_tq_redo count] - 1 : [_tq_redo count];
}
- (BOOL)isUndoing { return _tq_undoing; }
- (BOOL)isRedoing { return _tq_redoing; }

- (void)removeAllActions {
    _tq_open = nil;
    _tq_undoing = _tq_redoing = NO;
    [_tq_undo removeAllObjects];
    [_tq_redo removeAllObjects];
}
- (void)removeAllActionsWithTarget:(id)target {
    for (NSMutableArray *list in [NSArray arrayWithObjects:_tq_undo, _tq_redo, nil])
        for (NSUInteger i = [list count]; i-- > 0;) {
            TqUndoGroup *group = [list objectAtIndex:i];
            /* What is open is needed, though it is empty. */
            bool is_open = outermost(_tq_open) == group;
            if (is_open) {
                for (TqUndoGroup *each = _tq_open; each; each = each->parent)
                    for (NSUInteger k = [each->actions count]; k-- > 0;) {
                        id action = [each->actions objectAtIndex:k];
                        if ([action isKindOfClass:[TqUndoAction class]] && ((TqUndoAction *)action)->which == target)
                            [each->actions removeObjectAtIndex:k];
                    }
                continue;
            }
            [group removeTarget:target];
            if (![group->actions count])
                [list removeObjectAtIndex:i];
        }
}

/* ---- */

- (void)tq_add:(TqUndoAction *)action {
    if (!_tq_open && _tq_by_event)
        [self tq_beginEvent];
    if (!_tq_open)
        invalid(self, "_registerUndoObject:", @"must begin a group before registering undo\n");
    if (!_tq_undoing && !_tq_redoing)
        [_tq_redo removeAllObjects];
    [((TqUndoGroup *)_tq_open)->actions addObject:action];
}

- (void)registerUndoWithTarget:(id)target selector:(SEL)selector object:(id)object {
    if (_tq_disabled)
        return;
    TqUndoAction *action = [[[TqUndoAction alloc] initWithTarget:target] autorelease];
    action->selector = selector;
    action->object = [object retain];
    [self tq_add:action];
}
- (void)registerUndoWithTarget:(id)target handler:(void (^)(id))handler {
    if (_tq_disabled)
        return;
    TqUndoAction *action = [[[TqUndoAction alloc] initWithTarget:target] autorelease];
    action->handler = [handler copy];
    [self tq_add:action];
}
- (id)prepareWithInvocationTarget:(id)target {
    TqUndoProxy *proxy = [[TqUndoProxy alloc] autorelease];
    proxy->manager = [self retain];
    proxy->target = target;
    return proxy;
}

/* ---- */

/* The outermost open group, which has the name, or nil if nothing is to be registered. */
- (TqUndoGroup *)tq_named {
    if (_tq_disabled)
        return nil;
    if (!_tq_open && _tq_by_event)
        [self tq_beginEvent];
    if (!_tq_open)
        invalid(self, "_setGroupIdentifier:", @"must begin a group before registering undo\n");
    return outermost(_tq_open);
}
- (void)setActionName:(NSString *)name {
    TqUndoGroup *group = [self tq_named];
    if (!group)
        return;
    [group->name autorelease];
    group->name = [name copy];
    group->named = true;
}
- (void)setActionIsDiscardable:(BOOL)discardable {
    [self tq_named];
    if (!_tq_disabled)
        for (TqUndoGroup *each = _tq_open; each; each = each->parent)
            each->discardable = discardable;
}

static NSString *name_of(NSArray *list) {
    TqUndoGroup *group = [list lastObject];
    return group && group->name ? [[group->name retain] autorelease] : @"";
}
static BOOL is_discardable(NSArray *list) {
    TqUndoGroup *group = [list lastObject];
    return group && group->discardable;
}
static NSString *title(NSString *verb, NSString *name) { return [name length] ? [NSString stringWithFormat:@"%@ %@", verb, name] : verb; }
- (NSString *)undoActionName { return name_of(_tq_undo); }
- (NSString *)redoActionName { return name_of(_tq_redo); }
- (BOOL)undoActionIsDiscardable { return is_discardable(_tq_undo); }
- (BOOL)redoActionIsDiscardable { return is_discardable(_tq_redo); }
- (NSString *)undoMenuItemTitle { return title(@"Undo", name_of(_tq_undo)); }
- (NSString *)redoMenuItemTitle {
    [self canRedo]; /* for its notice */
    return title(@"Redo", name_of(_tq_redo));
}
- (NSString *)undoMenuTitleForUndoActionName:(NSString *)name { return [NSString stringWithFormat:@"Undo %@", name]; }
- (NSString *)redoMenuTitleForUndoActionName:(NSString *)name { return [NSString stringWithFormat:@"Redo %@", name]; }

@end
