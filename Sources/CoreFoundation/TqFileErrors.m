/* SPDX-License-Identifier: BSD-2-Clause */
/* Cocoa's errors for the system's (docs/lld/urls.md §6). */
#import <Foundation/FoundationErrors.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSError.h>
#import <Foundation/NSString.h>
#import <Foundation/NSURL.h>

#include <errno.h>

#include "TqURL.h"

static NSMutableDictionary *place(CFStringRef path, CFURLRef url) {
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    if (path)
        [info setObject:(NSString *)path forKey:NSFilePathErrorKey];
    if (url)
        [info setObject:(NSURL *)url forKey:NSURLErrorKey];
    return info;
}

CFErrorRef TqCocoaErrorCreate(CFIndex code, CFStringRef path, CFURLRef url) {
    return (CFErrorRef)[[NSError alloc] initWithDomain:NSCocoaErrorDomain code:code userInfo:place(path, url)];
}

CFErrorRef TqFileErrorCreate(int error, bool writing, CFStringRef path, CFURLRef url) {
    static const struct {
        short error, reading, writing;
    } codes[] = {
        {ENOENT, NSFileReadNoSuchFileError, NSFileNoSuchFileError},
        {ENOTDIR, NSFileReadUnknownError, NSFileWriteUnknownError},
        {EACCES, NSFileReadNoPermissionError, NSFileWriteNoPermissionError},
        {EPERM, NSFileReadNoPermissionError, NSFileWriteNoPermissionError},
        {ENAMETOOLONG, NSFileReadInvalidFileNameError, NSFileWriteInvalidFileNameError},
        {EFBIG, NSFileReadTooLargeError, NSFileWriteUnknownError},
        {EEXIST, NSFileReadUnknownError, NSFileWriteFileExistsError},
        {ENOSPC, NSFileReadUnknownError, NSFileWriteOutOfSpaceError},
        {EDQUOT, NSFileReadUnknownError, NSFileWriteOutOfSpaceError},
        {EROFS, NSFileReadUnknownError, NSFileWriteVolumeReadOnlyError},
    };
    NSInteger code = writing ? NSFileWriteUnknownError : NSFileReadUnknownError;
    for (size_t i = 0; i < sizeof codes / sizeof *codes; i++)
        if (codes[i].error == error)
            code = writing ? codes[i].writing : codes[i].reading;
    NSMutableDictionary *info = place(path, url);
    [info setObject:[NSError errorWithDomain:NSPOSIXErrorDomain code:error userInfo:nil] forKey:NSUnderlyingErrorKey];
    return (CFErrorRef)[[NSError alloc] initWithDomain:NSCocoaErrorDomain code:code userInfo:info];
}
