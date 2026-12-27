/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/local-ports.md. */
#include "../Fixtures/story.h"

#include <CoreFoundation/CFMachPort.h>
#include <CoreFoundation/CFMessagePort.h>
#include <CoreFoundation/CFUserNotification.h>
#include <dispatch/dispatch.h>
#include <stdlib.h>
#include <unistd.h>

static CFDataRef bytes(const char *text) { return (CFDataRef)[NSData dataWithBytes:text length:strlen(text)]; }
static NSString *text_of(CFDataRef data) { return data ? [[[NSString alloc] initWithData:(NSData *)data encoding:NSUTF8StringEncoding] autorelease] : nil; }
static CFStringRef a_name(const char *of) { return (CFStringRef)[NSString stringWithFormat:@"tqt.%d.%s", getpid(), of]; }
static CFDataRef answers(CFMessagePortRef port, SInt32 number, CFDataRef data, void *info) {
    (void)port;
    say(@"%d '%@' %s", (int)number, text_of(data), (char *)info);
    return number == 9 ? NULL : (CFDataRef)[[[@"re:" stringByAppendingString:text_of(data)] dataUsingEncoding:NSUTF8StringEncoding] retain];
}
static const void *keeps(const void *info) {
    say(@"retain");
    return info;
}
static void lets_go(const void *info) { say(@"release %s", (const char *)info); }
static void over(CFMessagePortRef port, void *info) { say(@"invalid %d %s", CFMessagePortIsValid(port), info ? (char *)info : "-"); }
static NSString *send(CFMessagePortRef remote, SInt32 number, const char *text, CFTimeInterval wait) {
    CFDataRef reply = NULL;
    SInt32 result = CFMessagePortSendRequest(remote, number, bytes(text), 0.5, wait, kCFRunLoopDefaultMode, &reply);
    NSString *line = [NSString stringWithFormat:@"%d %@", (int)result, text_of(reply)];
    if (reply)
        CFRelease(reply);
    return line;
}

TEST(within_a_process, "CFMessagePortSendRequest") {
    CFStringRef name = a_name("self");
    CFMessagePortContext context = {0, "info", keeps, lets_go, NULL};
    Boolean kept = 9;
    say(@"none %d", CFMessagePortCreateRemote(NULL, name) != NULL);
    CFMessagePortRef local = CFMessagePortCreateLocal(NULL, name, answers, &context, &kept);
    say(@"%d %d %d %d", kept, CFMessagePortIsValid(local), CFMessagePortIsRemote(local), CFEqual(CFMessagePortGetName(local), name));
    CFMessagePortRef again = CFMessagePortCreateLocal(NULL, name, answers, &context, &kept);
    say(@"same %d %d", again == local, kept);
    CFRelease(again);
    CFMessagePortSetInvalidationCallBack(local, over);
    CFRunLoopSourceRef source = CFMessagePortCreateRunLoopSource(NULL, local, 0);
    CFRunLoopAddSource(CFRunLoopGetCurrent(), source, kCFRunLoopDefaultMode);
    CFMessagePortRef remote = CFMessagePortCreateRemote(NULL, name), same = CFMessagePortCreateRemote(NULL, name);
    say(@"remote %d same %d", CFMessagePortIsRemote(remote), remote == same);
    CFRelease(same);
    say(@"%@", send(remote, 5, "hello", 0.5));
    say(@"%@", send(remote, 9, "", 0.5));
    say(@"oneway %d", (int)CFMessagePortSendRequest(remote, 6, NULL, 0.5, 0, NULL, NULL));
    say(@"%@", send(remote, 7, "after", 0.5)); /* in order */
    CFMessagePortInvalidate(local);
    say(@"%d %d %d", CFMessagePortIsValid(local), CFRunLoopSourceIsValid(source), CFMessagePortIsValid(remote));
    say(@"%@", send(remote, 1, "", 0.01));
    CFMessagePortSetInvalidationCallBack(local, over);
    CFRelease(source);
    CFRelease(local);
    CFRelease(remote);
    SAYS("none 0\nretain\n0 1 0 1\nsame 1 1\nremote 1 same 1\nretain\n5 'hello' info\nrelease info\n0 re:hello\nretain\n9 '' info\nrelease info\n0 \noneway 0\nretain\n6 '' info\nrelease info\nretain\n7 'after' info\nrelease info\n0 re:after\ninvalid 0 info\nrelease info\n0 0 0\n-3 (null)\ninvalid 0 -", told());
}

TEST(nobody_answers, "kCFMessagePortReceiveTimeout") {
    CFMessagePortRef local = CFMessagePortCreateLocal(NULL, a_name("mute"), answers, NULL, NULL), remote = CFMessagePortCreateRemote(NULL, a_name("mute"));
    SAYS("-2 (null)", send(remote, 1, "x", 0.01));
    CFMessagePortInvalidate(local);
    CFRelease(local);
    CFRelease(remote);
}

TEST(large_message_between_threads, "CFMessagePortSetDispatchQueue") {
    CFStringRef name = a_name("large");
    CFMessagePortRef local = CFMessagePortCreateLocal(NULL, name, answers, NULL, NULL);
    dispatch_queue_t queue = dispatch_queue_create("tqt", NULL);
    CFMessagePortSetDispatchQueue(local, queue);
    CFMessagePortRef remote = CFMessagePortCreateRemote(NULL, name);
    char *text = malloc(3000001);
    memset(text, 'a', 3000000);
    text[3000000] = 0;
    CFDataRef reply = NULL;
    EXPECT_INT(CFMessagePortSendRequest(remote, 3, bytes(text), 0.5, 0.9, kCFRunLoopDefaultMode, &reply), 0);
    EXPECT_INT(reply ? CFDataGetLength(reply) : 0, 3000003);
    if (reply)
        CFRelease(reply);
    free(text);
    CFMessagePortInvalidate(local);
    CFRelease(local);
    CFRelease(remote);
    dispatch_release(queue);
    told();
}

TEST(names, "CFMessagePortSetName") {
    CFMessagePortRef port = CFMessagePortCreateLocal(NULL, NULL, answers, NULL, NULL);
    say(@"%d %d", CFMessagePortGetName(port) != NULL, CFMessagePortCreateRunLoopSource(NULL, port, 0) != NULL);
    say(@"%d", CFMessagePortSetName(port, a_name("later")));
    CFMessagePortRef remote = CFMessagePortCreateRemote(NULL, a_name("later"));
    say(@"%d %d", remote != NULL, CFMessagePortCreateRunLoopSource(NULL, remote, 0) != NULL);
    say(@"%d %d", CFMessagePortSetName(remote, a_name("x")), CFMessagePortSetName(port, a_name("y")));
    CFMessagePortInvalidate(port);
    SAYS("0 1\n1\n1 0\n0 0", told());
}

/* The case runs itself again with a name in its environment, and that process is the client. */
TEST(between_processes, "CFMessagePortCreateRemote") {
    const char *given = getenv("TQT_PORT");
    if (given) {
        CFMessagePortRef remote = CFMessagePortCreateRemote(NULL, (CFStringRef)[NSString stringWithUTF8String:given]);
        CFDataRef reply = NULL;
        _exit(remote && !CFMessagePortSendRequest(remote, 4, bytes("child"), 0.5, 0.5, kCFRunLoopDefaultMode, &reply) && [text_of(reply) isEqualToString:@"re:child"] ? 7 : 8);
    }
    CFMessagePortRef local = CFMessagePortCreateLocal(NULL, a_name("child"), answers, NULL, NULL);
    CFRunLoopSourceRef source = CFMessagePortCreateRunLoopSource(NULL, local, 0);
    CFRunLoopAddSource(CFRunLoopGetCurrent(), source, kCFRunLoopDefaultMode);
    NSArray *arguments = [[NSProcessInfo processInfo] arguments];
    NSTask *task = [[[NSTask alloc] init] autorelease];
    NSMutableDictionary *environment = [[[[NSProcessInfo processInfo] environment] mutableCopy] autorelease];
    [environment setObject:(id)a_name("child") forKey:@"TQT_PORT"];
    [task setEnvironment:environment];
    [task setLaunchPath:[arguments objectAtIndex:0]];
    [task setArguments:[arguments subarrayWithRange:NSMakeRange(1, [arguments count] - 1)]];
    [task launch];
    for (int i = 0; i < 90 && [task isRunning]; i++)
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.01, true);
    EXPECT(![task isRunning]);
    if (![task isRunning])
        EXPECT_INT([task terminationStatus], 7);
    CFMessagePortInvalidate(local);
    CFRelease(source);
    CFRelease(local);
    SAYS("4 'child' (null)", told());
}

TEST(hosts, "NSHost") {
    NSHost *host = [NSHost hostWithName:@"localhost"], *address = [NSHost hostWithAddress:@"127.0.0.1"];
    say(@"%d %d", [[host names] containsObject:@"localhost"], [[host addresses] containsObject:@"127.0.0.1"]);
    say(@"%@ %@", [address address], [address addresses]);
    say(@"%d", [host isEqualToHost:address]);
    say(@"%@ %lu", [[NSHost hostWithAddress:@"zz"] address], (unsigned long)[[[NSHost hostWithName:nil] addresses] count]);
    SAYS("1 1\n127.0.0.1 ( \"127.0.0.1\" )\n1\n(null) 0", told());
}

#ifdef __APPLE__
#include <mach/mach.h>
static void got(CFMachPortRef port, void *message, CFIndex size, void *info) {
    (void)port;
    say(@"message %d %ld %s", (int)((mach_msg_header_t *)message)->msgh_id, (long)size, (char *)info);
}
static void mach_over(CFMachPortRef port, void *info) { say(@"invalid %d %s", CFMachPortIsValid(port), (char *)info); }
#else
static void got(CFMachPortRef port, void *message, CFIndex size, void *info) { (void)port, (void)message, (void)size, (void)info; }
#endif
TEST(mach_ports, "CFMachPortCreate") {
    CFMachPortContext context = {0, "info", NULL, NULL, NULL};
    Boolean kept = 9;
    CFMachPortRef port = CFMachPortCreate(NULL, got, &context, &kept);
#ifdef __APPLE__
    CFMachPortRef same = CFMachPortCreateWithPort(NULL, CFMachPortGetPort(port), got, &context, &kept);
    say(@"%d %d", same == port, kept);
    CFMachPortSetInvalidationCallBack(port, mach_over);
    CFRunLoopSourceRef source = CFMachPortCreateRunLoopSource(NULL, port, 0);
    CFRunLoopAddSource(CFRunLoopGetCurrent(), source, kCFRunLoopDefaultMode);
    mach_msg_header_t message = {MACH_MSGH_BITS(MACH_MSG_TYPE_COPY_SEND, 0), sizeof message, CFMachPortGetPort(port), 0, 0, 77};
    say(@"sent %d", mach_msg_send(&message));
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.5, true);
    CFMachPortInvalidate(port);
    say(@"%d %d", CFMachPortIsValid(port), CFRunLoopSourceIsValid(source));
    SAYS("1 1\nsent 0\nmessage 77 24 info\ninvalid 0 info\n0 0", told());
#else
    EXPECT(!port && kept);
#endif
}

TEST(keys_of_alerts, "kCFUserNotificationAlertHeaderKey") {
    say(@"%@ %@ %@ %@", (id)kCFUserNotificationAlertHeaderKey, (id)kCFUserNotificationAlertMessageKey, (id)kCFUserNotificationDefaultButtonTitleKey, (id)kCFUserNotificationTextFieldTitlesKey);
    SAYS("AlertHeader AlertMessage DefaultButtonTitle TextFieldTitles", told());
    EXPECT_UINT(CFUserNotificationPopUpSelection(2) | CFUserNotificationSecureTextField(1) | CFUserNotificationCheckBoxChecked(0), 0x2020100);
}
