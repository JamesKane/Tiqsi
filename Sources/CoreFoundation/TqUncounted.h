/* SPDX-License-Identifier: BSD-2-Clause */
/* The methods of a class whose instances are never counted and never end: the compiler's constants, and
   static objects of ours (docs/lld/instances.md §4). For the inside of an @implementation. */
#ifndef TQ_UNCOUNTED_H
#define TQ_UNCOUNTED_H

/* The Apple-ABI runtime asks the last two of a class that counts for itself. */
#define TQ_NEVER_COUNTED                                                                            \
    - (instancetype)retain { return self; }                                                         \
    - (oneway void)release { }                                                                      \
    - (instancetype)autorelease { return self; }                                                    \
    - (NSUInteger)retainCount { return NSUIntegerMax; }                                             \
    - (BOOL)allowsWeakReference { return YES; }                                                     \
    - (BOOL)retainWeakReference { return YES; }

#endif
