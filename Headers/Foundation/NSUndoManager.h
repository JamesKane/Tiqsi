/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSUNDOMANAGER_H
#define FOUNDATION_NSUNDOMANAGER_H

#import <Foundation/NSNotification.h>
#import <Foundation/NSObject.h>
#import <Foundation/NSRunLoop.h>

@class NSArray<ObjectType>, NSMutableArray<ObjectType>, NSString;

static const NSUInteger NSUndoCloseGroupingRunLoopOrdering = 350000;

FOUNDATION_EXPORT NSString *const NSUndoManagerGroupIsDiscardableKey;

TQ_PUBLIC_CLASS
@interface NSUndoManager : NSObject {
@private
    NSMutableArray *_tq_undo, *_tq_redo;
    id _tq_open;
    NSArray *_tq_modes;
    NSUInteger _tq_levels;
    NSInteger _tq_disabled;
    BOOL _tq_by_event, _tq_undoing, _tq_redoing, _tq_scheduled;
}
- (void)beginUndoGrouping;
- (void)endUndoGrouping;
@property (readonly) NSInteger groupingLevel;
- (void)disableUndoRegistration;
- (void)enableUndoRegistration;
@property (readonly, getter=isUndoRegistrationEnabled) BOOL undoRegistrationEnabled;
@property BOOL groupsByEvent;
@property NSUInteger levelsOfUndo;
@property (copy) NSArray<NSRunLoopMode> *runLoopModes;
- (void)undo;
- (void)redo;
- (void)undoNestedGroup;
@property (readonly) BOOL canUndo;
@property (readonly) BOOL canRedo;
@property (readonly) NSUInteger undoCount;
@property (readonly) NSUInteger redoCount;
@property (readonly, getter=isUndoing) BOOL undoing;
@property (readonly, getter=isRedoing) BOOL redoing;
- (void)removeAllActions;
- (void)removeAllActionsWithTarget:(id)target;
- (void)registerUndoWithTarget:(id)target selector:(SEL)selector object:(id)anObject;
- (id)prepareWithInvocationTarget:(id)target;
- (void)registerUndoWithTarget:(id)target handler:(void (^)(id target))undoHandler;
- (void)setActionIsDiscardable:(BOOL)discardable;
@property (readonly) BOOL undoActionIsDiscardable;
@property (readonly) BOOL redoActionIsDiscardable;
@property (readonly, copy) NSString *undoActionName;
@property (readonly, copy) NSString *redoActionName;
- (void)setActionName:(NSString *)actionName;
@property (readonly, copy) NSString *undoMenuItemTitle;
@property (readonly, copy) NSString *redoMenuItemTitle;
- (NSString *)undoMenuTitleForUndoActionName:(NSString *)actionName;
- (NSString *)redoMenuTitleForUndoActionName:(NSString *)actionName;
@end

FOUNDATION_EXPORT NSNotificationName const NSUndoManagerCheckpointNotification;
FOUNDATION_EXPORT NSNotificationName const NSUndoManagerWillUndoChangeNotification;
FOUNDATION_EXPORT NSNotificationName const NSUndoManagerWillRedoChangeNotification;
FOUNDATION_EXPORT NSNotificationName const NSUndoManagerDidUndoChangeNotification;
FOUNDATION_EXPORT NSNotificationName const NSUndoManagerDidRedoChangeNotification;
FOUNDATION_EXPORT NSNotificationName const NSUndoManagerDidOpenUndoGroupNotification;
FOUNDATION_EXPORT NSNotificationName const NSUndoManagerWillCloseUndoGroupNotification;
FOUNDATION_EXPORT NSNotificationName const NSUndoManagerDidCloseUndoGroupNotification;

#endif
