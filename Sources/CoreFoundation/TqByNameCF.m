/* SPDX-License-Identifier: BSD-2-Clause */
/* Written by tools/by-name/make from tools/by-name/table.tsv. */
#include "TqByName.h"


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
