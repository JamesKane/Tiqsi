/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/designs/dynamic.md §6. */
#include "../Fixtures/story.h"


/* A document whose one change is its text, undone by the change back. */
@interface Document : NSObject
@property (assign) NSUndoManager *manager;
@property (copy) NSString *text;
@end
@implementation Document
- (void)dealloc {
    [_text release];
    [super dealloc];
}
- (void)change:(NSString *)text {
    [[_manager prepareWithInvocationTarget:self] change:_text];
    self.text = text;
}
- (void)put:(NSString *)text {
    [_manager registerUndoWithTarget:self selector:@selector(put:) object:_text];
    self.text = text;
}
- (void)frame:(NSRect)frame number:(int)number {
    say(@"%@ %d", NSStringFromRect(frame), number);
    [[_manager prepareWithInvocationTarget:self] frame:frame number:number + 1];
}
@end

static NSUndoManager *manager(void) { return [[[NSUndoManager alloc] init] autorelease]; }
static Document *document(NSUndoManager *of) {
    Document *made = [[[Document alloc] init] autorelease];
    made.manager = of;
    made.text = @"";
    return made;
}
static void end_event(void) { CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0, true); }
static void state(NSUndoManager *of) {
    say(@"level %ld can %d %d doing %d %d '%@' '%@' '%@' '%@' count %lu %lu", (long)[of groupingLevel], [of canUndo], [of canRedo], [of isUndoing], [of isRedoing],
        [of undoActionName], [of redoActionName], [of undoMenuItemTitle], [of redoMenuItemTitle], (unsigned long)[of undoCount], (unsigned long)[of redoCount]);
}

TEST(events, "-[NSUndoManager groupsByEvent]") {
    NSUndoManager *undo = manager();
    Document *text = document(undo);
    state(undo);
    [text change:@"a"];
    [text put:@"ab"];
    state(undo);
    end_event();
    [text change:@"abc"];
    [undo undo];
    say(@"%@", text.text);
    [undo undo];
    say(@"%@", text.text);
    state(undo);
    [undo redo];
    say(@"%@", text.text);
    [undo undo];
    [undo undo];
    [text change:@"new"];
    state(undo);
    [undo beginUndoGrouping];
    [text change:@"explicit"];
    end_event();
    state(undo);
    [undo endUndoGrouping];
    state(undo);
    SAYS("level 0 can 0 0 doing 0 0 '' '' 'Undo' 'Redo' count 0 0\nlevel 1 can 1 0 doing 0 0 '' '' 'Undo' 'Redo' count 0 0\nab\n\nlevel 0 can 0 1 doing 0 0 '' '' 'Undo' 'Redo' count 0 2\nab\nlevel 1 can 1 0 doing 0 0 '' '' 'Undo' 'Redo' count 0 0\nlevel 1 can 1 0 doing 0 0 '' '' 'Undo' 'Redo' count 1 0\nlevel 0 can 1 0 doing 0 0 '' '' 'Undo' 'Redo' count 1 0", told());
}

TEST(groups, "-[NSUndoManager beginUndoGrouping]") {
    NSUndoManager *undo = manager();
    Document *text = document(undo);
    [undo setGroupsByEvent:NO];
    [undo beginUndoGrouping];
    [text change:@"1"];
    [undo setActionName:@"outer"];
    [undo beginUndoGrouping];
    [text change:@"2"];
    [undo endUndoGrouping];
    state(undo);
    [undo undoNestedGroup];
    say(@"%@", text.text);
    state(undo);
    TRY([undo undoNestedGroup]);
    [undo endUndoGrouping];
    [undo undo];
    say(@"'%@'", text.text);
    state(undo);
    [undo redo];
    say(@"%@", text.text);
    [undo removeAllActions];
    [undo beginUndoGrouping];
    [undo endUndoGrouping];
    state(undo);
    [undo undo];
    state(undo);
    SAYS("level 1 can 1 0 doing 0 0 'outer' '' 'Undo outer' 'Redo' count 1 0\n1\nlevel 1 can 1 1 doing 0 0 'outer' 'outer' 'Undo outer' 'Redo outer' count 0 1\nNSInternalInconsistencyException: undoNestedGroup: NSUndoManager PTR is in invalid state, call endUndoGrouping before calling this method \n''\nlevel 0 can 0 1 doing 0 0 '' 'outer' 'Undo' 'Redo outer' count 0 2\n1\nlevel 0 can 1 0 doing 0 0 '' '' 'Undo' 'Redo' count 1 0\nlevel 0 can 0 0 doing 0 0 '' '' 'Undo' 'Redo' count 0 0", told());
}

TEST(errors, "an undo manager in the wrong state") {
    NSUndoManager *undo = manager();
    Document *text = document(undo);
    [undo setGroupsByEvent:NO];
    TRY([text change:@"x"]);
    TRY([undo setActionName:@"x"]);
    TRY([undo endUndoGrouping]);
    TRY([undo enableUndoRegistration]);
    [undo beginUndoGrouping];
    TRY([undo undo]);
    [undo setGroupsByEvent:YES];
    [undo removeAllActions];
    TRY([[undo prepareWithInvocationTarget:text] count]);
    [undo registerUndoWithTarget:text handler:^(id target) {
        (void)target;
        TRY([undo undo]);
        TRY([undo redo]);
    }];
    [undo undo];
    [undo undo];
    [undo redo];
    SAYS("NSInternalInconsistencyException: _registerUndoObject:: NSUndoManager PTR is in invalid state, must begin a group before registering undo \nNSInternalInconsistencyException: _setGroupIdentifier:: NSUndoManager PTR is in invalid state, must begin a group before registering undo \nNSInternalInconsistencyException: _endUndoGroupRemovingIfEmpty:: NSUndoManager PTR is in invalid state, endUndoGrouping called with no matching begin \nNSInternalInconsistencyException: enableUndoRegistration: NSUndoManager PTR is in invalid state, enableUndoRegistration may only be invoked with matching call to disableUndoRegistration \nNSInternalInconsistencyException: undo: NSUndoManager PTR is in invalid state, undo was called with too many nested undo groups\nNSInvalidArgumentException: *** -[NSProxy doesNotRecognizeSelector:count] called!\nNSInternalInconsistencyException: undo: NSUndoManager PTR is in invalid state, undo was called with too many nested undo groups\nNSInternalInconsistencyException: __redoCommonDoSingle:: NSUndoManager PTR is in invalid state, do not invoke this method while undoing ", told());
}

TEST(names, "-[NSUndoManager setActionName:]") {
    NSUndoManager *undo = manager();
    Document *text = document(undo);
    [text change:@"a"];
    [undo setActionName:@"Typing"];
    state(undo);
    [undo undo];
    state(undo);
    [undo redo];
    state(undo);
    say(@"'%@' '%@' '%@'", [undo undoMenuTitleForUndoActionName:@"Paste"], [undo redoMenuTitleForUndoActionName:@"Paste"], [undo undoMenuTitleForUndoActionName:@""]);
    [undo removeAllActions];
    [undo registerUndoWithTarget:text handler:^(id target) {
        state(undo);
        [undo registerUndoWithTarget:target handler:^(id again) {
            (void)again;
            state(undo);
        }];
        [undo setActionName:@"Restore"];
    }];
    [undo setActionName:@"Delete"];
    [undo undo];
    state(undo);
    [undo redo];
    state(undo);
    [text change:@"b"];
    [undo setActionIsDiscardable:YES];
    say(@"%d %d", [undo undoActionIsDiscardable], [undo redoActionIsDiscardable]);
    [undo undo];
    say(@"%d %d", [undo undoActionIsDiscardable], [undo redoActionIsDiscardable]);
    SAYS("level 1 can 1 0 doing 0 0 'Typing' '' 'Undo Typing' 'Redo' count 0 0\nlevel 0 can 0 1 doing 0 0 '' 'Typing' 'Undo' 'Redo Typing' count 0 1\nlevel 0 can 1 0 doing 0 0 'Typing' '' 'Undo Typing' 'Redo' count 1 0\n'Undo Paste' 'Redo Paste' 'Undo '\nlevel 1 can 1 1 doing 1 0 'Delete' 'Delete' 'Undo Delete' 'Redo Delete' count 0 0\nlevel 0 can 0 1 doing 0 0 '' 'Restore' 'Undo' 'Redo Restore' count 0 1\nlevel 1 can 1 1 doing 0 1 'Restore' 'Restore' 'Undo Restore' 'Redo Restore' count 0 0\nlevel 0 can 1 0 doing 0 0 'Restore' '' 'Undo Restore' 'Redo' count 1 0\n1 0\n0 1", told());
}

TEST(levels, "-[NSUndoManager setLevelsOfUndo:]") {
    NSUndoManager *undo = manager();
    Document *text = document(undo);
    [undo setLevelsOfUndo:2];
    for (NSString *each in @[ @"a", @"b", @"c", @"d" ]) {
        [text change:each];
        end_event();
    }
    state(undo);
    [undo undo];
    [undo undo];
    say(@"%@ %d", text.text, [undo canUndo]);
    [undo removeAllActions];
    [undo setLevelsOfUndo:0];
    for (NSString *each in @[ @"a", @"b", @"c" ]) {
        [text change:each];
        end_event();
    }
    [undo setLevelsOfUndo:1];
    state(undo);
    SAYS("level 0 can 1 0 doing 0 0 '' '' 'Undo' 'Redo' count 2 0\nb 0\nlevel 0 can 1 0 doing 0 0 '' '' 'Undo' 'Redo' count 1 0", told());
}

TEST(registration, "-[NSUndoManager disableUndoRegistration]") {
    NSUndoManager *undo = manager();
    Document *text = document(undo);
    [undo disableUndoRegistration];
    [undo disableUndoRegistration];
    [text change:@"hidden"];
    [undo enableUndoRegistration];
    say(@"%d", [undo isUndoRegistrationEnabled]);
    [text put:@"hidden"];
    [undo setActionName:@"hidden"];
    [undo enableUndoRegistration];
    state(undo);
    [text change:@"seen"];
    [undo undo];
    [undo disableUndoRegistration];
    [text change:@"kept"];
    [undo enableUndoRegistration];
    say(@"%d", [undo canRedo]);
    [text change:@"seen"];
    say(@"%d", [undo canRedo]);
    SAYS("0\nlevel 0 can 0 0 doing 0 0 '' '' 'Undo' 'Redo' count 0 0\n1\n0", told());
}

TEST(targets, "-[NSUndoManager removeAllActionsWithTarget:]") {
    NSUndoManager *undo = manager();
    Document *one = document(undo), *two = document(undo);
    [one change:@"1"];
    end_event();
    [two change:@"2"];
    end_event();
    [undo removeAllActionsWithTarget:one];
    state(undo);
    [undo undo];
    say(@"'%@' '%@' %d", one.text, two.text, [undo canUndo]);
    [two change:@"3"];
    [undo removeAllActions];
    state(undo);
    NSObject *object = [[NSObject alloc] init], *target = [[NSObject alloc] init];
    @autoreleasepool {
        [undo registerUndoWithTarget:target selector:@selector(isEqual:) object:object];
    }
    EXPECT_UINT([target retainCount], 1);
    EXPECT_UINT([object retainCount], 2);
    @autoreleasepool {
        [undo removeAllActions];
    }
    EXPECT_UINT([object retainCount], 1);
    [target release];
    id volatile nobody = nil;
    [object release];
    [undo registerUndoWithTarget:nobody selector:@selector(put:) object:nil];
    [undo undo];
    [one frame:NSMakeRect(1, 2, 3, 4) number:1];
    [undo undo];
    [undo redo];
    SAYS("level 0 can 1 0 doing 0 0 '' '' 'Undo' 'Redo' count 1 0\n'1' '' 0\nlevel 0 can 0 0 doing 0 0 '' '' 'Undo' 'Redo' count 0 0\n{{1, 2}, {3, 4}} 1\n{{1, 2}, {3, 4}} 2\n{{1, 2}, {3, 4}} 3", told());
}

TEST(notices, "NSUndoManagerCheckpointNotification") {
    NSUndoManager *undo = manager();
    Document *text = document(undo);
    NSMutableArray *watchers = [NSMutableArray array];
    for (NSString *name in @[
             NSUndoManagerCheckpointNotification, NSUndoManagerWillUndoChangeNotification, NSUndoManagerDidUndoChangeNotification,
             NSUndoManagerWillRedoChangeNotification, NSUndoManagerDidRedoChangeNotification, NSUndoManagerDidOpenUndoGroupNotification,
             NSUndoManagerWillCloseUndoGroupNotification, NSUndoManagerDidCloseUndoGroupNotification
         ])
        [watchers addObject:[[NSNotificationCenter defaultCenter] addObserverForName:name
                                                                              object:undo
                                                                               queue:nil
                                                                          usingBlock:^(NSNotification *notice) {
                                                                              say(@"%@ %ld %d%d %@", [notice name], (long)[undo groupingLevel], [undo isUndoing], [undo isRedoing],
                                                                                  [[notice userInfo] objectForKey:NSUndoManagerGroupIsDiscardableKey]);
                                                                          }]];
    say(@"-- change");
    [text change:@"a"];
    say(@"-- event");
    end_event();
    say(@"-- undo");
    [undo undo];
    say(@"-- redo");
    [undo redo];
    say(@"-- change, undo");
    [text change:@"b"];
    [undo undo];
    say(@"-- group");
    [undo beginUndoGrouping];
    [undo setActionIsDiscardable:YES];
    [undo endUndoGrouping];
    end_event();
    say(@"-- questions");
    [undo canUndo], [undo canRedo], [undo undoMenuItemTitle], [undo redoMenuItemTitle];
    say(@"-- nothing left");
    [undo removeAllActions];
    [undo undo];
    [undo redo];
    for (id watcher in watchers)
        [[NSNotificationCenter defaultCenter] removeObserver:watcher];
    SAYS("-- change\nNSUndoManagerDidOpenUndoGroupNotification 1 00 (null)\n-- event\nNSUndoManagerCheckpointNotification 1 00 (null)\nNSUndoManagerWillCloseUndoGroupNotification 1 00 (null)\nNSUndoManagerDidCloseUndoGroupNotification 0 00 (null)\n-- undo\nNSUndoManagerCheckpointNotification 0 00 (null)\nNSUndoManagerCheckpointNotification 0 00 (null)\nNSUndoManagerWillUndoChangeNotification 0 10 (null)\nNSUndoManagerCheckpointNotification 1 10 (null)\nNSUndoManagerDidUndoChangeNotification 0 10 (null)\n-- redo\nNSUndoManagerCheckpointNotification 0 00 (null)\nNSUndoManagerWillRedoChangeNotification 0 01 (null)\nNSUndoManagerCheckpointNotification 1 01 (null)\nNSUndoManagerCheckpointNotification 1 01 (null)\nNSUndoManagerDidRedoChangeNotification 0 01 (null)\n-- change, undo\nNSUndoManagerDidOpenUndoGroupNotification 1 00 (null)\nNSUndoManagerCheckpointNotification 1 00 (null)\nNSUndoManagerCheckpointNotification 1 00 (null)\nNSUndoManagerWillCloseUndoGroupNotification 1 00 (null)\nNSUndoManagerDidCloseUndoGroupNotification 0 00 (null)\nNSUndoManagerCheckpointNotification 0 00 (null)\nNSUndoManagerWillUndoChangeNotification 0 10 (null)\nNSUndoManagerCheckpointNotification 1 10 (null)\nNSUndoManagerDidUndoChangeNotification 0 10 (null)\n-- group\nNSUndoManagerDidOpenUndoGroupNotification 1 00 (null)\nNSUndoManagerCheckpointNotification 1 00 (null)\nNSUndoManagerDidOpenUndoGroupNotification 2 00 (null)\nNSUndoManagerCheckpointNotification 2 00 (null)\nNSUndoManagerWillCloseUndoGroupNotification 2 00 (null)\nNSUndoManagerDidCloseUndoGroupNotification 1 00 1\nNSUndoManagerCheckpointNotification 1 00 (null)\nNSUndoManagerWillCloseUndoGroupNotification 1 00 (null)\nNSUndoManagerDidCloseUndoGroupNotification 0 00 1\n-- questions\nNSUndoManagerCheckpointNotification 0 00 (null)\nNSUndoManagerCheckpointNotification 0 00 (null)\n-- nothing left\nNSUndoManagerCheckpointNotification 0 00 (null)\nNSUndoManagerCheckpointNotification 0 00 (null)\nNSUndoManagerCheckpointNotification 0 00 (null)", told());
}
