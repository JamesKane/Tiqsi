/* SPDX-License-Identifier: BSD-2-Clause */
/* Written by tools/by-name/make from tools/by-name/table.tsv. */
#include "TqByName.h"

TQ_NAMED CFStringRef const kCFUserNotificationAlertHeaderKey = CFSTR("AlertHeader");
TQ_NAMED CFStringRef const kCFUserNotificationAlertMessageKey = CFSTR("AlertMessage");
TQ_NAMED CFStringRef const kCFUserNotificationDefaultButtonTitleKey = CFSTR("DefaultButtonTitle");

TQ_NAMED const void *CFDateFormatterCreate(CFAllocatorRef a, CFLocaleRef b, CFIndex c, CFIndex d) {
    static bool said;
    TqMissing("CFDateFormatterCreate", &said);
    return 0;
}

TQ_NAMED CFStringRef CFDateFormatterCreateStringWithAbsoluteTime(CFAllocatorRef a, const void *b, CFAbsoluteTime c) {
    static bool said;
    TqMissing("CFDateFormatterCreateStringWithAbsoluteTime", &said);
    return 0;
}

TQ_NAMED CFRunLoopSourceRef CFMachPortCreateRunLoopSource(CFAllocatorRef a, void *b, CFIndex c) {
    static bool said;
    TqMissing("CFMachPortCreateRunLoopSource", &said);
    return 0;
}

TQ_NAMED void CFMachPortInvalidate(void *a) {
    static bool said;
    TqMissing("CFMachPortInvalidate", &said);
}

TQ_NAMED void *CFMessagePortCreateLocal(CFAllocatorRef a, CFStringRef b, void *c, void *d, Boolean *e) {
    static bool said;
    TqMissing("CFMessagePortCreateLocal", &said);
    return 0;
}

TQ_NAMED void *CFMessagePortCreateRemote(CFAllocatorRef a, CFStringRef b) {
    return NULL;
}

TQ_NAMED CFRunLoopSourceRef CFMessagePortCreateRunLoopSource(CFAllocatorRef a, void *b, CFIndex c) {
    static bool said;
    TqMissing("CFMessagePortCreateRunLoopSource", &said);
    return 0;
}

TQ_NAMED void CFMessagePortInvalidate(void *a) {
    static bool said;
    TqMissing("CFMessagePortInvalidate", &said);
}

TQ_NAMED Boolean CFMessagePortIsValid(void *a) {
    static bool said;
    TqMissing("CFMessagePortIsValid", &said);
    return 0;
}

TQ_NAMED SInt32 CFMessagePortSendRequest(void *a, SInt32 b, CFDataRef c, CFTimeInterval d, CFTimeInterval e, CFStringRef f, CFDataRef *g) {
    static bool said;
    TqMissing("CFMessagePortSendRequest", &said);
    return -3;
}

TQ_NAMED void CFMessagePortSetInvalidationCallBack(void *a, void *b) {
    static bool said;
    TqMissing("CFMessagePortSetInvalidationCallBack", &said);
}

TQ_NAMED CFNotificationCenterRef CFNotificationCenterGetDarwinNotifyCenter(void) {
    static bool said;
    TqMissing("CFNotificationCenterGetDarwinNotifyCenter", &said);
    return TqCenterOfItsOwn(0);
}

TQ_NAMED CFNotificationCenterRef CFNotificationCenterGetDistributedCenter(void) {
    static bool said;
    TqMissing("CFNotificationCenterGetDistributedCenter", &said);
    return TqCenterOfItsOwn(1);
}

TQ_NAMED void *CFUserNotificationCreate(CFAllocatorRef a, CFTimeInterval b, CFOptionFlags c, SInt32 *d, CFDictionaryRef e) {
    static bool said;
    TqMissing("CFUserNotificationCreate", &said);
    return (d ? (void)(*d = -1) : (void)0, NULL);
}

TQ_NAMED SInt32 CFUserNotificationDisplayAlert(CFTimeInterval a, CFOptionFlags b, CFURLRef c, CFURLRef d, CFURLRef e, CFStringRef f, CFStringRef g, CFStringRef h, CFStringRef i, CFStringRef j, CFOptionFlags *k) {
    static bool said;
    TqMissing("CFUserNotificationDisplayAlert", &said);
    return -1;
}

TQ_NAMED SInt32 CFUserNotificationReceiveResponse(void *a, CFTimeInterval b, CFOptionFlags *c) {
    static bool said;
    TqMissing("CFUserNotificationReceiveResponse", &said);
    return -1;
}

TQ_PUBLIC_CLASS @interface NSInvocation : NSObject
@end
@implementation NSInvocation
+ (id)invocationWithMethodSignature:(id)a {
    static bool said;
    TqMissing("+[NSInvocation invocationWithMethodSignature:]", &said);
    return 0;
}
- (void)getArgument:(void *)a atIndex:(NSInteger)b {
    static bool said;
    TqMissing("-[NSInvocation getArgument:atIndex:]", &said);
}
- (void)getReturnValue:(void *)a {
    static bool said;
    TqMissing("-[NSInvocation getReturnValue:]", &said);
}
- (void)invoke {
    static bool said;
    TqMissing("-[NSInvocation invoke]", &said);
}
- (void)invokeWithTarget:(id)a {
    static bool said;
    TqMissing("-[NSInvocation invokeWithTarget:]", &said);
}
- (id)methodSignature {
    static bool said;
    TqMissing("-[NSInvocation methodSignature]", &said);
    return 0;
}
- (void)retainArguments {
    static bool said;
    TqMissing("-[NSInvocation retainArguments]", &said);
}
- (SEL)selector {
    static bool said;
    TqMissing("-[NSInvocation selector]", &said);
    return 0;
}
- (void)setArgument:(void *)a atIndex:(NSInteger)b {
    static bool said;
    TqMissing("-[NSInvocation setArgument:atIndex:]", &said);
}
- (void)setSelector:(SEL)a {
    static bool said;
    TqMissing("-[NSInvocation setSelector:]", &said);
}
- (void)setTarget:(id)a {
    static bool said;
    TqMissing("-[NSInvocation setTarget:]", &said);
}
- (id)target {
    static bool said;
    TqMissing("-[NSInvocation target]", &said);
    return 0;
}
@end
