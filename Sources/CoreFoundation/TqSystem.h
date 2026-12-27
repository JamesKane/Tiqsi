/* SPDX-License-Identifier: BSD-2-Clause */
/* What system this is, and what started this process: a part of the seam between systems
   (docs/requirements/binary-interface.md §8). */
#ifndef TQ_SYSTEM_H
#define TQ_SYSTEM_H

#include "TqInternal.h"

/* The caller releases each. */
TQ_SHARED CFArrayRef TqArgumentsCopy(void);
TQ_SHARED CFStringRef TqProcessNameCopy(void);
/* The path of the file that this process runs, or NULL. */
TQ_SHARED CFStringRef TqExecutablePathCopy(void);
/* What tells this computer from others: a UUID, or what stands for one. */
CFStringRef TqHostNumberCopy(void);
CF_EXPORT CFDictionaryRef _CFCopySystemVersionDictionary(void);
CF_EXPORT const CFStringRef _kCFSystemVersionProductNameKey, _kCFSystemVersionProductVersionKey, _kCFSystemVersionProductVersionExtraKey,
    _kCFSystemVersionBuildVersionKey;


#ifdef __APPLE__
extern char **environ;
#define TqEnvironment environ
#else /* the program has it, and no library: a linker that wants every name must not look for it */
extern char **environ __attribute__((weak));
#define TqEnvironment (&environ ? environ : NULL)
#endif

#endif
