/* SPDX-License-Identifier: BSD-2-Clause */
/* NSRunLoop, and what is performed on it (docs/lld/run-loop.md §6). */
#import <Foundation/Foundation.h>

#include "trace.h"

#include <unistd.h>

static NSString *const mode = @"TqtPerforms";

static bool ends;
@interface TqtSays : NSObject
@end
@implementation TqtSays
- (void)say:(NSString *)what { say([what UTF8String]); }
- (void)where:(id)unused {
    (void)unused;
    say([NSThread isMainThread] ? "main" : "other");
}
- (void)end:(NSString *)what { say([what UTF8String]), ends = true; }
- (void)throws:(id)unused {
    (void)unused;
    [NSException raise:@"TqtName" format:@"why"];
}
@end

static BOOL turn(void) { return [[NSRunLoop currentRunLoop] runMode:mode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.005]]; }

TEST(loop_objects, "-[NSRunLoop runMode:beforeDate:]") {
    NSRunLoop *loop = [NSRunLoop currentRunLoop];
    EXPECT_PTR(loop, [NSRunLoop mainRunLoop]);
    EXPECT_PTR([loop getCFRunLoop], CFRunLoopGetMain());
    EXPECT_PTR([loop currentMode], NULL);
    EXPECT_PTR([loop limitDateForMode:@"TqtNever"], NULL);
    EXPECT(![loop runMode:@"TqtNever" beforeDate:[NSDate distantFuture]]);
    EXPECT([NSDefaultRunLoopMode isEqualToString:(NSString *)kCFRunLoopDefaultMode]);
    EXPECT([NSRunLoopCommonModes isEqualToString:(NSString *)kCFRunLoopCommonModes]);
    NSTimer *timer = [NSTimer timerWithTimeInterval:5 repeats:NO block:^(NSTimer *each) { (void)each; }];
    [loop addTimer:timer forMode:mode];
    EXPECT_REAL([[loop limitDateForMode:mode] timeIntervalSinceNow], 5, 0.5);
    [timer invalidate];
    __block NSString *seen = nil;
    [loop performInModes:@[mode] block:^{ seen = [[loop currentMode] copy]; }];
    turn();
    EXPECT([seen isEqualToString:mode]);
    [seen release];
}

TEST(after_a_delay, "-[NSObject performSelector:withObject:afterDelay:inModes:]") {
    TqtSays *target = [[[TqtSays alloc] init] autorelease], *second = [[[TqtSays alloc] init] autorelease];
    trace[0] = 0;
    for (NSString *what in @[@"1", @"2", @"3"])
        [target performSelector:@selector(say:) withObject:what afterDelay:0 inModes:@[mode]];
    [second performSelector:@selector(say:) withObject:@"4" afterDelay:0 inModes:@[mode]];
    [NSObject cancelPreviousPerformRequestsWithTarget:target selector:@selector(say:) object:[NSMutableString stringWithString:@"2"]];
    turn();
    EXPECT_CSTR(trace, "134");
    [target performSelector:@selector(say:) withObject:@"5" afterDelay:0 inModes:@[mode]];
    [target performSelector:@selector(where:) withObject:nil afterDelay:0 inModes:@[mode]];
    [NSObject cancelPreviousPerformRequestsWithTarget:target];
    turn();
    EXPECT_CSTR(trace, "134");
}

TEST(ordered_performs, "-[NSRunLoop performSelector:target:argument:order:modes:]") {
    NSRunLoop *loop = [NSRunLoop currentRunLoop];
    TqtSays *target = [[[TqtSays alloc] init] autorelease];
    CFRunLoopSourceRef keeps = saying("S", 0); /* on a Mac these performs do not keep a mode from being empty */
    CFRunLoopAddSource(CFRunLoopGetCurrent(), keeps, (CFStringRef)mode);
    trace[0] = 0;
    [loop performSelector:@selector(say:) target:target argument:@"c" order:2 modes:@[mode]];
    [loop performSelector:@selector(say:) target:target argument:@"a" order:1 modes:@[mode]];
    [loop performSelector:@selector(say:) target:target argument:@"x" order:1 modes:@[mode]];
    [loop performSelector:@selector(say:) target:target argument:@"b" order:1 modes:@[mode]];
    [loop cancelPerformSelector:@selector(say:) target:target argument:@"x"];
    turn();
    EXPECT_CSTR(trace, "abc");
    [loop performSelector:@selector(say:) target:target argument:@"y" order:1 modes:@[mode]];
    [loop cancelPerformSelectorsWithTarget:target];
    turn();
    EXPECT_CSTR(trace, "abc");
    CFRunLoopSourceInvalidate(keeps);
    CFRelease(keeps);
}

TEST(on_the_main_thread, "-[NSObject performSelectorOnMainThread:withObject:waitUntilDone:modes:]") {
    TqtSays *target = [[[TqtSays alloc] init] autorelease];
    trace[0] = 0;
    [target performSelectorOnMainThread:@selector(say:) withObject:@"1" waitUntilDone:NO modes:@[mode]];
    [target performSelectorOnMainThread:@selector(say:) withObject:@"2" waitUntilDone:NO modes:@[mode]];
    [target performSelectorOnMainThread:@selector(say:) withObject:@"0" waitUntilDone:YES modes:@[mode]];
    EXPECT_CSTR(trace, "0");
    turn();
    EXPECT_CSTR(trace, "012"); /* both in one turn */
    /* An exception reaches whoever runs the loop. */
    [target performSelectorOnMainThread:@selector(throws:) withObject:nil waitUntilDone:NO modes:@[mode]];
    EXPECT([[CAUGHT(turn()) name] isEqualToString:@"TqtName"]);
    EXPECT_PTR([[NSRunLoop currentRunLoop] currentMode], NULL);
    [target performSelectorOnMainThread:@selector(say:) withObject:@"3" waitUntilDone:NO];
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.005]];
    EXPECT_CSTR(trace, "0123"); /* in the common modes */
}

TEST(on_another_thread, "-[NSObject performSelector:onThread:withObject:waitUntilDone:]") {
    TqtSays *target = [[[TqtSays alloc] init] autorelease];
    trace[0] = 0;
    NSThread *thread = [[NSThread alloc] initWithBlock:^{
        while (!ends && [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.2]])
            ;
    }];
    [target performSelector:@selector(say:) onThread:thread withObject:@"before " waitUntilDone:NO];
    [thread start];
    [target performSelector:@selector(where:) onThread:thread withObject:nil waitUntilDone:YES];
    EXPECT_CSTR(trace, "before other");
    [target performSelector:@selector(end:) onThread:thread withObject:@"!" waitUntilDone:YES];
    EXPECT_CSTR(trace, "before other!");
    [thread release];
}

/* Each call of the program has a pool of its own. */
static int pools_ended;
@interface TqtEnds : NSObject
@end
@implementation TqtEnds
- (void)dealloc {
    pools_ended++;
    [super dealloc];
}
@end
TEST(pools_of_a_loop, "CFRunLoopRunInMode") {
    __block int seen = -1;
    CFRunLoopRef loop = CFRunLoopGetCurrent();
    pools_ended = 0;
    CFRunLoopPerformBlock(loop, mode, ^{ [[[TqtEnds alloc] init] autorelease]; });
    CFRunLoopPerformBlock(loop, mode, ^{ seen = pools_ended; });
    CFRunLoopRunInMode((CFStringRef)mode, 0, false);
    EXPECT_INT(seen, 1);
}
