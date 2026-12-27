/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/processes.md. */
#include "../Fixtures/story.h"

#include <signal.h>
#include <unistd.h>

static NSTask *shell(NSString *script) {
    NSTask *task = [[[NSTask alloc] init] autorelease];
    [task setLaunchPath:@"/bin/sh"];
    [task setArguments:@[@"-c", script]];
    return task;
}
static NSString *all_of(NSPipe *pipe) {
    NSString *all = [[[NSString alloc] initWithData:[[pipe fileHandleForReading] readDataToEndOfFile] encoding:NSUTF8StringEncoding] autorelease];
    return [all stringByTrimmingCharactersInSet:[NSCharacterSet newlineCharacterSet]];
}

TEST(output_and_status, "-[NSTask launch]") {
    NSTask *task = shell(@"echo out; echo \"$TQT\" >&2; pwd; exit 3");
    NSPipe *out = [NSPipe pipe], *errors = [NSPipe pipe];
    [task setStandardOutput:out];
    [task setStandardError:errors];
    [task setEnvironment:@{@"TQT": @"hello"}];
    [task setCurrentDirectoryPath:@"/"];
    say(@"running %d id %d", [task isRunning], [task processIdentifier]);
    TRY([task terminationStatus]);
    [task launch];
    say(@"id %d", [task processIdentifier] > 0);
    say(@"%@", all_of(out));
    say(@"%@", all_of(errors));
    [task waitUntilExit];
    say(@"running %d status %d reason %ld", [task isRunning], [task terminationStatus], (long)[task terminationReason]);
    TRY([task launch]);
    SAYS("running 0 id 0\nNSInvalidArgumentException: *** -[NSConcreteTask terminationStatus]: task not launched\nid 1\nout /\nhello\nrunning 0 status 3 reason 1\nNSInvalidArgumentException: task already launched", [[told() componentsSeparatedByString:@"] "] lastObject]);
    EXPECT_INT([task terminationStatus], 3);
}

TEST(input, "-[NSTask setStandardInput:]") {
    NSTask *task = shell(@"tr a-z A-Z");
    NSPipe *in = [NSPipe pipe], *out = [NSPipe pipe];
    [task setStandardInput:in];
    [task setStandardOutput:out];
    [task launch];
    [[in fileHandleForWriting] writeData:[@"some words" dataUsingEncoding:NSUTF8StringEncoding]];
    [[in fileHandleForWriting] closeFile];
    SAYS("SOME WORDS", all_of(out));
    [task waitUntilExit];
}

TEST(ended_by_a_signal, "-[NSTask terminate]") {
    NSTask *task = shell(@"echo ready; exec sleep 5");
    NSPipe *out = [NSPipe pipe];
    [task setStandardOutput:out];
    __block int status = -1;
    [task setTerminationHandler:^(NSTask *ended) { __atomic_store_n(&status, [ended terminationStatus], __ATOMIC_RELEASE); }];
    [task launch];
    [[out fileHandleForReading] availableData];
    [task terminate];
    for (int i = 0; i < 9000 && __atomic_load_n(&status, __ATOMIC_ACQUIRE) < 0; i++)
        usleep(100);
    EXPECT_INT(__atomic_load_n(&status, __ATOMIC_ACQUIRE), SIGTERM);
    EXPECT_INT([task terminationReason], NSTaskTerminationReasonUncaughtSignal);
}

TEST(notice_of_the_end, "NSTaskDidTerminateNotification") {
    NSTask *task = shell(@"exit 0");
    __block int notices = 0;
    id token = [[NSNotificationCenter defaultCenter] addObserverForName:NSTaskDidTerminateNotification object:task queue:nil usingBlock:^(NSNotification *notice) {
        (void)notice;
        notices++;
    }];
    [task launch];
    for (int i = 0; i < 90 && !notices; i++)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, true);
    EXPECT_INT(notices, 1);
    [[NSNotificationCenter defaultCenter] removeObserver:token];
}

TEST(no_program, "-[NSTask launchAndReturnError:]") {
    NSTask *task = [[[NSTask alloc] init] autorelease];
    NSError *error = nil;
    [task setExecutableURL:[NSURL fileURLWithPath:@"/nowhere/tqt"]];
    say(@"%d", [task launchAndReturnError:&error]);
    say(@"%@ %ld", [error domain], (long)[error code]);
    [task setExecutableURL:[NSURL fileURLWithPath:@"/bin/sh"]];
    [task setCurrentDirectoryPath:@"/nowhere"];
    [task setArguments:@[@"-c", @"exit 0"]];
    error = nil;
    say(@"%d", [task launchAndReturnError:&error]);
    say(@"%@ %ld", [error domain], (long)[error code]);
    SAYS("0\nNSCocoaErrorDomain 4\n0\nNSCocoaErrorDomain 4", told());
}

TEST(descriptors_stay_here, "-[NSTask launch] ") {
    int open_here = dup(1); /* it has no flag that closes it */
    NSTask *task = shell([NSString stringWithFormat:@"if (: >&%d) 2>/dev/null; then echo open; else echo closed; fi", open_here]);
    NSPipe *out = [NSPipe pipe];
    [task setStandardOutput:out];
    [task launch];
    SAYS("closed", all_of(out));
    [task waitUntilExit];
    close(open_here);
}
