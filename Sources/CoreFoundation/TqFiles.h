/* SPDX-License-Identifier: BSD-2-Clause */
/* Whole files, read and written. Paths are the system's bytes. */
#ifndef TQ_FILES_H
#define TQ_FILES_H

#include "TqURL.h"

/* NULL and errno. The caller releases it. */
TQ_SHARED CFDataRef TqFileCopyData(const char *path);
/* 0, or errno. If atomic, the file is replaced whole and keeps its permissions; if it must be new, EEXIST. */
typedef enum { TqWriteInPlace, TqWriteAtomic, TqWriteNew } TqWriting;
TQ_SHARED int TqFileWrite(const char *path, const void *bytes, size_t length, TqWriting how);
/* False for a string that is no path. */
TQ_SHARED bool TqFilePath(CFStringRef path, char bytes[PATH_MAX]);

#ifdef __OBJC__
@class NSString, NSURL, NSError;
/* The path of a file's URL, or nil and an error of Cocoa's. */
TQ_SHARED NSString *TqPathOfURL(NSURL *url, bool writing, NSError **error);
#endif

#endif
