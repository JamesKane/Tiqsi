/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSPATHUTILITIES_H
#define FOUNDATION_NSPATHUTILITIES_H

#import <Foundation/NSArray.h>
#import <Foundation/NSString.h>

@interface NSString (NSStringPathExtensions)
@property (getter=isAbsolutePath, readonly) BOOL absolutePath;
@property (readonly, copy) NSArray<NSString *> *pathComponents;
+ (NSString *)pathWithComponents:(NSArray<NSString *> *)components;
- (NSArray<NSString *> *)stringsByAppendingPaths:(NSArray<NSString *> *)paths;
@property (readonly, copy) NSString *lastPathComponent;
@property (readonly, copy) NSString *stringByDeletingLastPathComponent;
- (NSString *)stringByAppendingPathComponent:(NSString *)str;
@property (readonly, copy) NSString *pathExtension;
@property (readonly, copy) NSString *stringByDeletingPathExtension;
/* nil for an extension or a path that cannot have it. */
- (NSString *)stringByAppendingPathExtension:(NSString *)str;
@property (readonly, copy) NSString *stringByAbbreviatingWithTildeInPath;
@property (readonly, copy) NSString *stringByExpandingTildeInPath;
@property (readonly, copy) NSString *stringByStandardizingPath;
@property (readonly, copy) NSString *stringByResolvingSymlinksInPath;
@end

@interface NSString (TqFileSystemRepresentation)
@property (readonly) const char *fileSystemRepresentation __attribute__((objc_returns_inner_pointer));
- (BOOL)getFileSystemRepresentation:(char *)cname maxLength:(NSUInteger)max;
@end

@interface NSArray<ObjectType> (NSArrayPathExtensions)
- (NSArray<NSString *> *)pathsMatchingExtensions:(NSArray<NSString *> *)filterTypes;
@end

typedef NS_ENUM(NSUInteger, NSSearchPathDirectory) {
    NSApplicationDirectory = 1,
    NSDemoApplicationDirectory,
    NSDeveloperApplicationDirectory,
    NSAdminApplicationDirectory,
    NSLibraryDirectory,
    NSDeveloperDirectory,
    NSUserDirectory,
    NSDocumentationDirectory,
    NSDocumentDirectory,
    NSCoreServiceDirectory,
    NSAutosavedInformationDirectory,
    NSDesktopDirectory,
    NSCachesDirectory,
    NSApplicationSupportDirectory,
    NSDownloadsDirectory,
    NSInputMethodsDirectory,
    NSMoviesDirectory,
    NSMusicDirectory,
    NSPicturesDirectory,
    NSPrinterDescriptionDirectory,
    NSSharedPublicDirectory,
    NSPreferencePanesDirectory,
    NSApplicationScriptsDirectory,
    NSItemReplacementDirectory = 99,
    NSAllApplicationsDirectory = 100,
    NSAllLibrariesDirectory = 101,
    NSTrashDirectory = 102
};
typedef NS_OPTIONS(NSUInteger, NSSearchPathDomainMask) {
    NSUserDomainMask = 1,
    NSLocalDomainMask = 2,
    NSNetworkDomainMask = 4,
    NSSystemDomainMask = 8,
    NSAllDomainsMask = 0x0ffff
};
FOUNDATION_EXPORT NSArray<NSString *> *NSSearchPathForDirectoriesInDomains(NSSearchPathDirectory directory, NSSearchPathDomainMask domainMask,
                                                                           BOOL expandTilde);

FOUNDATION_EXPORT NSString *NSUserName(void);
FOUNDATION_EXPORT NSString *NSFullUserName(void);
FOUNDATION_EXPORT NSString *NSHomeDirectory(void);
FOUNDATION_EXPORT NSString *NSHomeDirectoryForUser(NSString *userName);
FOUNDATION_EXPORT NSString *NSTemporaryDirectory(void);

#endif
