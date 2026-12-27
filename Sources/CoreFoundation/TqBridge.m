/* SPDX-License-Identifier: BSD-2-Clause */
/* The messages that CoreFoundation's functions stand for (docs/designs/libraries.md §4). */
#import <Foundation/NSString.h>

#include "TqInternal.h"

CFIndex TqSendLength(CFTypeRef string) {
    return (CFIndex)[(NSString *)string length];
}

UniChar TqSendCharacterAtIndex(CFTypeRef string, CFIndex index) {
    return [(NSString *)string characterAtIndex:(NSUInteger)index];
}
