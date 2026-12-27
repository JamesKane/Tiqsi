/* SPDX-License-Identifier: BSD-2-Clause */
/* NSNotification, NSNotificationCenter and the local CFNotificationCenter. */
#include "../Harness/tq.h"

#include <CoreFoundation/CoreFoundation.h>
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <string.h>

#define NAME_OF(...) ([[(NSException *)CAUGHT(__VA_ARGS__) name] UTF8String])

static NSMutableString *said;
#define SAYS(TEXT, ...)                                                                             \
    do {                                                                                            \
        said = [NSMutableString string];                                                            \
        __VA_ARGS__;                                                                                \
        EXPECT_CSTR([said UTF8String], TEXT);                                                       \
    } while (0)

@interface TqtListener : NSObject {
@public
    const char *_name;
}
@end
@implementation TqtListener
- (void)got:(NSNotification *)notice { [said appendFormat:@"%s:%@:%@ ", _name, [notice name], [notice object]]; }
@end
static TqtListener *listener(const char *name) {
    TqtListener *made = [[[TqtListener alloc] init] autorelease];
    made->_name = name;
    return made;
}

TEST(notification, "+[NSNotification notificationWithName:object:userInfo:]") {
    NSNotification *notice = [NSNotification notificationWithName:@"n" object:@"o" userInfo:@{@"a": @1}];
    EXPECT_CSTR([[notice name] UTF8String], "n");
    EXPECT([[notice object] isEqual:@"o"]);
    EXPECT([[notice userInfo] isEqual:@{@"a": @1}]);
    EXPECT([notice isEqual:[NSNotification notificationWithName:@"n" object:@"o" userInfo:@{@"a": @1}]]);
    EXPECT(![notice isEqual:[NSNotification notificationWithName:@"n" object:@"o"]]);
    EXPECT_PTR([[notice copy] autorelease], notice);
    EXPECT([[notice description] hasSuffix:@" {name = n; object = o; userInfo = {\n    a = 1;\n}}"]);
    EXPECT_CSTR(NAME_OF((void)[[NSNotification alloc] init]), "NSGenericException");
}

TEST(posting, "-[NSNotificationCenter addObserver:selector:name:object:]") {
    NSNotificationCenter *center = [[[NSNotificationCenter alloc] init] autorelease];
    TqtListener *a = listener("a"), *b = listener("b"), *c = listener("c");
    NSString *object = @"o", *none = nil;
    [center addObserver:a selector:@selector(got:) name:@"n" object:nil];
    [center addObserver:b selector:@selector(got:) name:nil object:nil];
    [center addObserver:c selector:@selector(got:) name:@"n" object:object];
    [center addObserver:a selector:@selector(got:) name:nil object:object];
    SAYS("a:n:o b:n:o c:n:o a:n:o ", [center postNotificationName:@"n" object:object]);
    SAYS("a:n:(null) b:n:(null) ", [center postNotificationName:@"n" object:nil]);
    SAYS("b:m:(null) ", [center postNotificationName:@"m" object:nil]);
    SAYS("a:n:x b:n:x ", [center postNotification:[NSNotification notificationWithName:@"n" object:@"x"]]);
    [center removeObserver:a name:@"n" object:nil];
    SAYS("b:n:o c:n:o a:n:o ", [center postNotificationName:@"n" object:object]);
    [center removeObserver:c name:@"n" object:@"another"];
    [center removeObserver:a];
    SAYS("b:n:o c:n:o ", [center postNotificationName:@"n" object:object]);
    [center removeObserver:c];
    [center removeObserver:b];
    SAYS("", [center postNotificationName:@"n" object:object]);
    /* Added twice, it is called twice. */
    [center addObserver:a selector:@selector(got:) name:@"n" object:nil];
    [center addObserver:a selector:@selector(got:) name:@"n" object:nil];
    SAYS("a:n:(null) a:n:(null) ", [center postNotificationName:@"n" object:nil]);
    EXPECT_PTR(CAUGHT([center removeObserver:none]), NULL);
    NSNotification *nothing = nil;
    EXPECT_CSTR(NAME_OF([center postNotification:nothing]), "NSInvalidArgumentException");
}

TEST(gone, "-[NSNotificationCenter addObserver:selector:name:object:]") {
    NSNotificationCenter *center = [[[NSNotificationCenter alloc] init] autorelease];
    @autoreleasepool {
        [center addObserver:listener("a") selector:@selector(got:) name:@"n" object:nil];
        SAYS("a:n:(null) ", [center postNotificationName:@"n" object:nil]);
    }
    SAYS("", [center postNotificationName:@"n" object:nil]);
}

TEST(meanwhile, "-[NSNotificationCenter addObserverForName:object:queue:usingBlock:]") {
    NSNotificationCenter *center = [[[NSNotificationCenter alloc] init] autorelease];
    __block id second = nil;
    id first = [center addObserverForName:@"n" object:nil queue:nil usingBlock:^(NSNotification *notice) {
        (void)notice;
        [said appendString:@"1 "];
        if (!second)
            return;
        [center removeObserver:second];
        second = nil;
        [center addObserverForName:@"n" object:nil queue:nil usingBlock:^(NSNotification *later) {
            (void)later;
            [said appendString:@"3 "];
        }];
    }];
    second = [center addObserverForName:@"n" object:nil queue:nil usingBlock:^(NSNotification *notice) {
        (void)notice;
        [said appendString:@"2 "];
    }];
    SAYS("1 ", [center postNotificationName:@"n" object:nil]);
    SAYS("1 3 ", [center postNotificationName:@"n" object:nil]);
    [center removeObserver:first];
    SAYS("3 ", [center postNotificationName:@"n" object:nil]);
    void (^none)(NSNotification *) = nil;
    EXPECT_CSTR(NAME_OF([center addObserverForName:@"n" object:nil queue:nil usingBlock:none]), "NSInvalidArgumentException");
}

static void called(CFNotificationCenterRef center, void *observer, CFNotificationName name, const void *object, CFDictionaryRef info) {
    EXPECT_PTR(center, CFNotificationCenterGetLocalCenter());
    [said appendFormat:@"%s:%@:%s:%d ", (char *)observer, (NSString *)name, object ? (const char *)object : "0",
                       info ? (int)CFDictionaryGetCount(info) : -1];
}

TEST(one_table, "CFNotificationCenterGetLocalCenter") {
    CFNotificationCenterRef local = CFNotificationCenterGetLocalCenter();
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    EXPECT_UINT(CFGetTypeID(local), CFNotificationCenterGetTypeID());
    TqtListener *a = listener("a");
    [center addObserver:a selector:@selector(got:) name:@"tqt" object:nil];
    CFNotificationCenterAddObserver(local, "c", called, CFSTR("tqt"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    SAYS("a:tqt:(null) c:tqt:0:1 ", CFNotificationCenterPostNotification(local, CFSTR("tqt"), NULL, (CFDictionaryRef)@{@"k": @1}, true));
    SAYS("a:tqt:(null) c:tqt:0:-1 ", [center postNotificationName:@"tqt" object:nil]);
    [center removeObserver:a];
    /* No observer of Foundation's: the object is any pointer. */
    CFNotificationCenterAddObserver(local, "d", called, CFSTR("tqt"), "raw", CFNotificationSuspensionBehaviorDeliverImmediately);
    const char *raw = "raw";
    CFNotificationCenterAddObserver(local, "e", called, CFSTR("tqt"), raw, CFNotificationSuspensionBehaviorDeliverImmediately);
    CFNotificationCenterRemoveObserver(local, "c", CFSTR("tqt"), NULL);
    CFNotificationCenterRemoveEveryObserver(local, "d");
    SAYS("e:tqt:raw:-1 ", CFNotificationCenterPostNotification(local, CFSTR("tqt"), raw, NULL, true));
    CFNotificationCenterRemoveObserver(local, "e", CFSTR("tqt"), raw);
    SAYS("", CFNotificationCenterPostNotification(local, CFSTR("tqt"), raw, NULL, true));
}
