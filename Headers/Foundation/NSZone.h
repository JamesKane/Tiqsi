/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef TQ_NSZONE_H
#define TQ_NSZONE_H

#import <Foundation/NSObjCRuntime.h>

/* Whole pages, which are zero. */
FOUNDATION_EXPORT void *NSAllocateMemoryPages(NSUInteger bytes);
FOUNDATION_EXPORT void NSDeallocateMemoryPages(void *ptr, NSUInteger bytes);

#endif
