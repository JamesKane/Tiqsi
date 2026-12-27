/* SPDX-License-Identifier: BSD-2-Clause */
/* Resource values and bookmarks (docs/lld/urls.md §6, §7). */
#include <CoreFoundation/CFPropertyList.h>
#import <Foundation/FoundationErrors.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSData.h>
#import <Foundation/NSDate.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSError.h>
#import <Foundation/NSString.h>
#import <Foundation/NSURL.h>
#import <Foundation/NSValue.h>

#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/statvfs.h>
#include <unistd.h>
#ifdef __APPLE__
#include <sys/attr.h>
#endif
#ifndef __linux__
#include <sys/param.h>
#include <sys/mount.h>
#endif

#include "TqAttributes.h"
#include "TqText.h"
#include "TqFiles.h"

/* ---- What one call knows */

typedef struct {
    NSURL *url; /* absolute */
    const char *path;
    struct stat own; /* of the link, if it is one */
} File;

static NSNumber *truth(bool value) { return [NSNumber numberWithBool:value]; }
static NSString *text(const char *bytes) { return [(NSString *)CFStringCreateWithFileSystemRepresentation(NULL, bytes) autorelease]; }
static NSDate *date(struct timespec time) {
    return [NSDate dateWithTimeIntervalSince1970:(double)time.tv_sec + (double)time.tv_nsec / 1e9];
}
#ifdef __APPLE__
#define ACCESSED(FOUND) (FOUND).st_atimespec
#define MODIFIED(FOUND) (FOUND).st_mtimespec
#define CHANGED(FOUND) (FOUND).st_ctimespec
#else
#define ACCESSED(FOUND) (FOUND).st_atim
#define MODIFIED(FOUND) (FOUND).st_mtim
#define CHANGED(FOUND) (FOUND).st_ctim
#endif

/* ---- Of a file */

static id name(const File *file) { return [file->url lastPathComponent]; }
static id is_regular(const File *file) { return truth(S_ISREG(file->own.st_mode)); }
static id is_directory(const File *file) { return truth(S_ISDIR(file->own.st_mode)); }
static id is_link(const File *file) { return truth(S_ISLNK(file->own.st_mode)); }
static bool has_extension(const File *file, NSString *const *list, size_t count) {
    NSString *extension = [[file->url pathExtension] lowercaseString];
    for (size_t i = 0; S_ISDIR(file->own.st_mode) && i < count; i++)
        if ([extension isEqualToString:list[i]])
            return true;
    return false;
}
static id is_package(const File *file) {
    static NSString *const packages[] = {@"app", @"bundle", @"plugin", @"kext", @"xpc", @"appex", @"rtfd", @"pkg", @"mpkg", @"prefpane",
                                         @"qlgenerator", @"mdimporter", @"saver", @"component", @"wdgt", @"photoslibrary", @"xcodeproj"};
    return truth(has_extension(file, packages, sizeof packages / sizeof *packages));
}
static id is_application(const File *file) {
    static NSString *const applications[] = {@"app"};
    return truth(has_extension(file, applications, 1));
}
#ifdef __linux__
static uint32_t flags(const struct stat *own) {
    (void)own;
    return 0;
}
enum { SF_IMMUTABLE = 1, UF_IMMUTABLE = 2, UF_HIDDEN = 4 };
#else
static uint32_t flags(const struct stat *own) { return own->st_flags; }
#endif
static id is_system_locked(const File *file) { return truth(flags(&file->own) & SF_IMMUTABLE); }
static id is_locked(const File *file) { return truth(flags(&file->own) & UF_IMMUTABLE); }
static id is_hidden(const File *file) { return truth([name(file) hasPrefix:@"."] || flags(&file->own) & UF_HIDDEN); }
static id no(const File *file) {
    (void)file;
    return truth(false);
}
static id yes(const File *file) {
    (void)file;
    return truth(true);
}
static id created(const File *file) {
#ifdef __linux__
    struct statx found;
    if (statx(AT_FDCWD, file->path, AT_SYMLINK_NOFOLLOW, STATX_BTIME, &found) || !(found.stx_mask & STATX_BTIME))
        return nil;
    return date((struct timespec){.tv_sec = found.stx_btime.tv_sec, .tv_nsec = found.stx_btime.tv_nsec});
#elif defined(__APPLE__)
    return date(file->own.st_birthtimespec);
#else
    return date(file->own.st_birthtim);
#endif
}
static id accessed(const File *file) { return date(ACCESSED(file->own)); }
static id modified(const File *file) { return date(MODIFIED(file->own)); }
static id changed(const File *file) { return date(CHANGED(file->own)); }
static id links(const File *file) { return [NSNumber numberWithUnsignedLong:file->own.st_nlink]; }
static id parent(const File *file) {
    if (!strcmp(file->path, "/"))
        return nil;
    return [NSURL fileURLWithPath:[[file->url URLByDeletingLastPathComponent] path] isDirectory:YES];
}
static id identifier(const File *file) {
    uint64_t numbers[2] = {(uint64_t)file->own.st_dev, (uint64_t)file->own.st_ino};
    return [NSData dataWithBytes:numbers length:sizeof numbers];
}
static id volume_identifier(const File *file) {
    uint64_t number = (uint64_t)file->own.st_dev;
    return [NSData dataWithBytes:&number length:sizeof number];
}
static id block_size(const File *file) { return [NSNumber numberWithLong:(long)file->own.st_blksize]; }
static id is_readable(const File *file) { return truth(access(file->path, R_OK) == 0); }
static id is_writable(const File *file) { return truth(access(file->path, W_OK) == 0); }
static id is_executable(const File *file) { return truth(access(file->path, X_OK) == 0); }
static id path(const File *file) { return [file->url path]; }
static id canonical(const File *file) {
    char real[PATH_MAX];
    return realpath(file->path, real) ? text(real) : nil;
}
static id type(const File *file) {
    switch (file->own.st_mode & S_IFMT) {
    case S_IFREG: return NSURLFileResourceTypeRegular;
    case S_IFDIR: return NSURLFileResourceTypeDirectory;
    case S_IFLNK: return NSURLFileResourceTypeSymbolicLink;
    case S_IFIFO: return NSURLFileResourceTypeNamedPipe;
    case S_IFSOCK: return NSURLFileResourceTypeSocket;
    case S_IFCHR: return NSURLFileResourceTypeCharacterSpecial;
    case S_IFBLK: return NSURLFileResourceTypeBlockSpecial;
    default: return NSURLFileResourceTypeUnknown;
    }
}
static id size(const File *file) { return S_ISDIR(file->own.st_mode) ? nil : [NSNumber numberWithLongLong:file->own.st_size]; }
static id room(const File *file) { return S_ISDIR(file->own.st_mode) ? nil : [NSNumber numberWithLongLong:file->own.st_blocks * 512]; }
#define NOT_BACKED_UP "com.apple.metadata:com_apple_backup_excludeItem"
static id is_not_backed_up(const File *file) { return truth(TqAttributeGet(file->path, NOT_BACKED_UP, NULL, 0) >= 0); }

/* ---- Of its volume */

typedef struct {
    char root[PATH_MAX];
    bool local;
} Volume;
static Volume volume(const File *file) {
    Volume result = {"/", true};
#ifdef __linux__
    /* The highest folder that has the same device. */
    struct stat here, above;
    char at[PATH_MAX];
    if (!realpath(file->path, at) || stat(at, &here))
        return result;
    while (at[1]) {
        char *slash = strrchr(at, '/'), kept = slash == at ? slash[1] : *slash;
        char *cut = slash == at ? slash + 1 : slash;
        *cut = 0;
        if (stat(at, &above) || above.st_dev != here.st_dev) {
            *cut = kept;
            break;
        }
    }
    strcpy(result.root, at);
#else
    struct statfs found;
    if (statfs(file->path, &found) == 0) {
        strlcpy(result.root, found.f_mntonname, sizeof result.root);
        result.local = found.f_flags & MNT_LOCAL;
    }
#ifdef __APPLE__
    if (!strcmp(result.root, "/System/Volumes/Data")) /* shown as one with the root */
        strcpy(result.root, "/");
#endif
#endif
    return result;
}
static id volume_url(const File *file) { return [NSURL fileURLWithPath:text(volume(file).root) isDirectory:YES]; }
static id is_volume(const File *file) {
    char real[PATH_MAX];
    return truth(realpath(file->path, real) && !strcmp(real, volume(file).root));
}
static id is_local(const File *file) { return truth(volume(file).local); }
static id volume_name(const File *file) {
    Volume found = volume(file);
#ifdef __APPLE__
    struct {
        uint32_t length;
        attrreference_t name;
        char room[1024];
    } __attribute__((packed, aligned(4))) answer;
    struct attrlist asked = {.bitmapcount = ATTR_BIT_MAP_COUNT, .volattr = ATTR_VOL_INFO | ATTR_VOL_NAME};
    if (getattrlist(found.root, &asked, &answer, sizeof answer, 0) == 0)
        return text((char *)&answer.name + answer.name.attr_dataoffset);
#endif
    return found.root[1] ? text(strrchr(found.root, '/') + 1) : @"/";
}
static id volume_number(const File *file, bool all) {
    struct statvfs found;
    if (statvfs(file->path, &found))
        return nil;
    unsigned long long blocks = all ? found.f_blocks : found.f_bavail;
    return [NSNumber numberWithUnsignedLongLong:blocks * found.f_frsize];
}
static id capacity(const File *file) { return volume_number(file, true); }
static id available(const File *file) { return volume_number(file, false); }
static id is_read_only(const File *file) {
    struct statvfs found;
    return truth(statvfs(file->path, &found) == 0 && found.f_flag & ST_RDONLY);
}

typedef id (*Get)(const File *);
static Get getter(CFStringRef key) {
    static const struct {
        const CFStringRef key;
        Get get;
    } table[] = {
        {CFSTR("NSURLNameKey"), name},
        {CFSTR("NSURLLocalizedNameKey"), name},
        {CFSTR("NSURLIsRegularFileKey"), is_regular},
        {CFSTR("NSURLIsDirectoryKey"), is_directory},
        {CFSTR("NSURLIsSymbolicLinkKey"), is_link},
        {CFSTR("NSURLIsAliasFileKey"), is_link},
        {CFSTR("NSURLIsPackageKey"), is_package},
        {CFSTR("_NSURLIsApplicationKey"), is_application},
        {CFSTR("NSURLIsSystemImmutableKey"), is_system_locked},
        {CFSTR("NSURLIsUserImmutableKey"), is_locked},
        {CFSTR("NSURLIsHiddenKey"), is_hidden},
        {CFSTR("NSURLHasHiddenExtensionKey"), no},
        {CFSTR("NSURLCreationDateKey"), created},
        {CFSTR("NSURLContentAccessDateKey"), accessed},
        {CFSTR("NSURLContentModificationDateKey"), modified},
        {CFSTR("NSURLAttributeModificationDateKey"), changed},
        {CFSTR("NSURLLinkCountKey"), links},
        {CFSTR("NSURLParentDirectoryURLKey"), parent},
        {CFSTR("NSURLFileResourceIdentifierKey"), identifier},
        {CFSTR("NSURLVolumeIdentifierKey"), volume_identifier},
        {CFSTR("NSURLPreferredIOBlockSizeKey"), block_size},
        {CFSTR("NSURLIsReadableKey"), is_readable},
        {CFSTR("NSURLIsWritableKey"), is_writable},
        {CFSTR("NSURLIsExecutableKey"), is_executable},
        {CFSTR("NSURLIsExcludedFromBackupKey"), is_not_backed_up},
        {CFSTR("_NSURLPathKey"), path},
        {CFSTR("NSURLCanonicalPathKey"), canonical},
        {CFSTR("NSURLIsMountTriggerKey"), no},
        {CFSTR("NSURLFileResourceTypeKey"), type},
        {CFSTR("NSURLFileSizeKey"), size},
        {CFSTR("NSURLTotalFileSizeKey"), size},
        {CFSTR("NSURLFileAllocatedSizeKey"), room},
        {CFSTR("NSURLTotalFileAllocatedSizeKey"), room},
        {CFSTR("NSURLIsVolumeKey"), is_volume},
        {CFSTR("NSURLVolumeURLKey"), volume_url},
        {CFSTR("NSURLVolumeNameKey"), volume_name},
        {CFSTR("NSURLVolumeLocalizedNameKey"), volume_name},
        {CFSTR("NSURLVolumeTotalCapacityKey"), capacity},
        {CFSTR("NSURLVolumeAvailableCapacityKey"), available},
        {CFSTR("NSURLVolumeIsLocalKey"), is_local},
        {CFSTR("NSURLVolumeIsRemovableKey"), no},
        {CFSTR("NSURLVolumeIsEjectableKey"), no},
        {CFSTR("NSURLVolumeIsInternalKey"), is_local},
        {CFSTR("NSURLVolumeIsReadOnlyKey"), is_read_only},
        {CFSTR("NSURLVolumeIsBrowsableKey"), yes},
        {CFSTR("NSURLVolumeSupportsRenamingKey"), yes},
        {CFSTR("NSURLVolumeSupportsSymbolicLinksKey"), yes},
        {CFSTR("NSURLVolumeSupportsHardLinksKey"), yes},
        {CFSTR("NSURLVolumeSupportsCasePreservedNamesKey"), yes},
    };
    for (size_t i = 0; i < sizeof table / sizeof *table; i++)
        if (CFEqual(key, table[i].key))
            return table[i].get;
    return NULL;
}

/* ---- Asking */

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER; /* of the values that programs set */

static bool find(CFURLRef url, File *file, char bytes[PATH_MAX], CFErrorRef *error) {
    file->url = [(NSURL *)url absoluteURL];
    file->path = bytes;
    if (!TqURLGetPath(url, bytes, PATH_MAX))
        errno = EINVAL;
    else if (lstat(bytes, &file->own) == 0)
        return true;
    if (error)
        *error = TqFileErrorCreate(errno, false, (CFStringRef)[file->url path], url);
    return false;
}

bool TqURLCopyValue(CFURLRef url, CFStringRef key, CFTypeRef *value, CFErrorRef *error) {
    *value = NULL;
    pthread_mutex_lock(&lock);
    CFTypeRef set = TqURLOf(url)->values ? CFDictionaryGetValue(TqURLOf(url)->values, key) : NULL;
    if (set)
        *value = CFRetain(set);
    pthread_mutex_unlock(&lock);
    if (set || !TqURLIsFile(url))
        return true;
    File file;
    char bytes[PATH_MAX];
    if (!find(url, &file, bytes, error))
        return false;
    Get get = getter(key);
    if (get)
        *value = (CFTypeRef)[get(&file) retain];
    return true;
}
void TqURLRemember(CFURLRef url, CFStringRef key, CFTypeRef value) {
    TqURL *body = (TqURL *)(uintptr_t)TqURLOf(url);
    pthread_mutex_lock(&lock);
    if (!body->values)
        body->values = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    if (value)
        CFDictionarySetValue(body->values, key, value);
    else
        CFDictionaryRemoveValue(body->values, key);
    pthread_mutex_unlock(&lock);
}
void TqURLForget(CFURLRef url, CFStringRef key) {
    pthread_mutex_lock(&lock);
    CFMutableDictionaryRef values = TqURLOf(url)->values;
    if (values && key)
        CFDictionaryRemoveValue(values, key);
    else if (values)
        CFDictionaryRemoveAllValues(values);
    pthread_mutex_unlock(&lock);
}

static struct timespec time_of(NSDate *given) {
    double seconds = [given timeIntervalSince1970], whole = __builtin_floor(seconds);
    return (struct timespec){(time_t)whole, (long)((seconds - whole) * 1e9)};
}
static int set_flag(const File *file, uint32_t flag, bool on) {
#ifdef __linux__
    (void)file, (void)flag, (void)on;
    errno = ENOTSUP;
    return -1;
#else
    uint32_t now = file->own.st_flags;
    return lchflags(file->path, on ? now | flag : now & ~flag);
#endif
}
/* Only a Mac has a call for it. FreeBSD moves the date back to one of modification that is before it; Linux keeps its own. */
static int set_creation(const File *file, const char *path, struct timespec time) {
#ifdef __APPLE__
    struct attrlist list = {.bitmapcount = ATTR_BIT_MAP_COUNT, .commonattr = ATTR_CMN_CRTIME};
    (void)file;
    return setattrlist(path, &list, &time, sizeof time, FSOPT_NOFOLLOW);
#else
    struct timespec times[2] = {{0, UTIME_OMIT}, time};
    if (utimensat(AT_FDCWD, path, times, AT_SYMLINK_NOFOLLOW))
        return -1;
    times[1] = MODIFIED(file->own);
    return utimensat(AT_FDCWD, path, times, AT_SYMLINK_NOFOLLOW);
#endif
}

bool TqURLSetValue(CFURLRef url, CFStringRef key, CFTypeRef value, CFErrorRef *error) {
    if (!TqURLIsFile(url))
        return true;
    File file;
    char bytes[PATH_MAX];
    if (!find(url, &file, bytes, error))
        return false;
    int result = 0;
    id given = (id)value;
    if (CFEqual(key, kCFURLNameKey)) {
        NSURL *to = [[file.url URLByDeletingLastPathComponent] URLByAppendingPathComponent:given isDirectory:NO];
        char name_bytes[PATH_MAX];
        struct stat there;
        if (!TqURLGetPath((CFURLRef)to, name_bytes, sizeof name_bytes)) {
            errno = ENAMETOOLONG;
            result = -1;
        } else if (lstat(name_bytes, &there) == 0 && (there.st_ino != file.own.st_ino || there.st_dev != file.own.st_dev)) {
            errno = EEXIST;
            result = -1;
        } else {
            result = rename(bytes, name_bytes);
        }
    } else if (CFEqual(key, kCFURLContentModificationDateKey) || CFEqual(key, kCFURLContentAccessDateKey)) {
        struct timespec times[2] = {{0, UTIME_OMIT}, {0, UTIME_OMIT}};
        times[CFEqual(key, kCFURLContentModificationDateKey)] = time_of(given);
        result = utimensat(AT_FDCWD, bytes, times, AT_SYMLINK_NOFOLLOW);
    } else if (CFEqual(key, kCFURLCreationDateKey)) {
        result = set_creation(&file, bytes, time_of(given));
    } else if (CFEqual(key, kCFURLIsHiddenKey)) {
        result = set_flag(&file, UF_HIDDEN, [given boolValue]);
    } else if (CFEqual(key, kCFURLIsUserImmutableKey)) {
        result = set_flag(&file, UF_IMMUTABLE, [given boolValue]);
    } else if (CFEqual(key, kCFURLIsExcludedFromBackupKey)) {
        /* A binary property list of the string that a Mac puts there. */
        static const char mark[] = "bplist00_\x10\x11"
                                   "com.apple.backupd\x08\0\0\0\0\0\0\x01\x01\0\0\0\0\0\0\0\x01\0\0\0\0\0\0\0\0\0\0\0\0\0\0\0\x1c";
        if ([given boolValue])
            result = TqAttributeSet(bytes, NOT_BACKED_UP, mark, sizeof mark - 1);
        else if (TqAttributeGet(bytes, NOT_BACKED_UP, NULL, 0) >= 0)
            result = TqAttributeRemove(bytes, NOT_BACKED_UP);
    }
    if (result && error)
        *error = TqFileErrorCreate(errno, true, (CFStringRef)[file.url path], url);
    return !result;
}

Boolean CFURLCopyResourcePropertyForKey(CFURLRef url, CFStringRef key, void *value, CFErrorRef *error) {
    CFTypeRef found;
    bool good = TqURLCopyValue(url, key, &found, error);
    if (value && good)
        *(CFTypeRef *)value = found;
    else if (found)
        CFRelease(found);
    return good;
}
CFDictionaryRef CFURLCopyResourcePropertiesForKeys(CFURLRef url, CFArrayRef keys, CFErrorRef *error) {
    NSError *made = nil;
    NSDictionary *values = [(NSURL *)url resourceValuesForKeys:(NSArray *)keys error:error ? &made : NULL];
    if (!values && error)
        *error = (CFErrorRef)[made retain];
    return (CFDictionaryRef)[values retain];
}
Boolean CFURLSetResourcePropertyForKey(CFURLRef url, CFStringRef key, CFTypeRef value, CFErrorRef *error) {
    return TqURLSetValue(url, key, value, error);
}
Boolean CFURLSetResourcePropertiesForKeys(CFURLRef url, CFDictionaryRef values, CFErrorRef *error) {
    for (NSString *key in (NSDictionary *)values)
        if (!TqURLSetValue(url, (CFStringRef)key, CFDictionaryGetValue(values, key), error))
            return false;
    return true;
}
void CFURLClearResourcePropertyCacheForKey(CFURLRef url, CFStringRef key) { TqURLForget(url, key); }
void CFURLClearResourcePropertyCache(CFURLRef url) { TqURLForget(url, NULL); }
void CFURLSetTemporaryResourcePropertyForKey(CFURLRef url, CFStringRef key, CFTypeRef value) { TqURLRemember(url, key, value); }

Boolean CFURLResourceIsReachable(CFURLRef url, CFErrorRef *error) {
    File file;
    char bytes[PATH_MAX];
    if (TqURLIsFile(url))
        return find(url, &file, bytes, error);
    if (error)
        *error = TqCocoaErrorCreate(262, NULL, NULL);
    return false;
}

/* ---- The old functions */

#define SAY(CODE) do { if (error) *error = (CODE); } while (0)

CFTypeRef CFURLCreatePropertyFromResource(CFAllocatorRef allocator, CFURLRef url, CFStringRef property, SInt32 *error) {
    (void)allocator;
    char bytes[PATH_MAX];
    struct stat found;
    if (!TqURLGetPath(url, bytes, sizeof bytes)) {
        SAY(kCFURLUnknownSchemeError);
        return NULL;
    }
    bool there = stat(bytes, &found) == 0;
    id value = nil;
    SAY(0);
    if (CFEqual(property, kCFURLFileExists))
        value = truth(there);
    else if (!there)
        SAY(kCFURLUnknownError);
    else if (CFEqual(property, kCFURLFileLength))
        value = [NSNumber numberWithLongLong:found.st_size];
    else if (CFEqual(property, kCFURLFileLastModificationTime))
        value = date(MODIFIED(found));
    else if (CFEqual(property, kCFURLFilePOSIXMode))
        value = [NSNumber numberWithInt:found.st_mode];
    else if (CFEqual(property, kCFURLFileOwnerID))
        value = [NSNumber numberWithInt:(int)found.st_uid];
    else
        SAY(kCFURLUnknownPropertyKeyError);
    return (CFTypeRef)[value retain];
}

Boolean CFURLCreateDataAndPropertiesFromResource(CFAllocatorRef allocator, CFURLRef url, CFDataRef *data, CFDictionaryRef *properties,
                                                 CFArrayRef wanted, SInt32 *error) {
    char bytes[PATH_MAX];
    if (data)
        *data = NULL;
    if (properties)
        *properties = NULL;
    if (!TqURLGetPath(url, bytes, sizeof bytes)) {
        SAY(kCFURLUnknownSchemeError);
        return false;
    }
    NSData *read = data ? [(NSData *)TqFileCopyData(bytes) autorelease] : nil;
    if (data && !read) {
        SAY(errno == ENOENT ? kCFURLResourceNotFoundError : errno == EACCES ? kCFURLResourceAccessViolationError : kCFURLUnknownError);
        return false;
    }
    if (properties) {
        NSArray *keys = wanted ? (NSArray *)wanted
                               : @[(id)kCFURLFileExists, (id)kCFURLFileLength, (id)kCFURLFileLastModificationTime, (id)kCFURLFilePOSIXMode,
                                   (id)kCFURLFileOwnerID];
        NSMutableDictionary *values = [[NSMutableDictionary alloc] init];
        for (id key in keys) {
            id value = [(id)CFURLCreatePropertyFromResource(allocator, url, (CFStringRef)key, NULL) autorelease];
            if (value)
                [values setObject:value forKey:key];
        }
        *properties = (CFDictionaryRef)values;
    }
    if (data)
        *data = (CFDataRef)[read copy];
    SAY(0);
    return true;
}
Boolean CFURLWriteDataAndPropertiesToResource(CFURLRef url, CFDataRef data, CFDictionaryRef properties, SInt32 *error) {
    char bytes[PATH_MAX];
    if (!TqURLGetPath(url, bytes, sizeof bytes)) {
        SAY(kCFURLUnknownSchemeError);
        return false;
    }
    bool good = true;
    if (data) {
        errno = TqFileWrite(bytes, CFDataGetBytePtr(data), (size_t)CFDataGetLength(data), TqWriteInPlace);
        good = !errno;
    }
    NSNumber *mode = properties ? [(NSDictionary *)properties objectForKey:(id)kCFURLFilePOSIXMode] : nil;
    if (good && mode)
        good = chmod(bytes, (mode_t)[mode intValue] & 07777) == 0;
    SAY(good ? 0 : errno == EACCES ? kCFURLResourceAccessViolationError : kCFURLUnknownError);
    return good;
}
Boolean CFURLDestroyResource(CFURLRef url, SInt32 *error) {
    char bytes[PATH_MAX];
    struct stat found;
    if (!TqURLGetPath(url, bytes, sizeof bytes)) {
        SAY(kCFURLUnknownSchemeError);
        return false;
    }
    bool good = lstat(bytes, &found) == 0 && (S_ISDIR(found.st_mode) ? rmdir(bytes) : unlink(bytes)) == 0;
    SAY(good ? 0 : errno == ENOENT ? kCFURLResourceNotFoundError : errno == EACCES ? kCFURLResourceAccessViolationError : kCFURLUnknownError);
    return good;
}

/* ---- Bookmarks */

enum { BookmarkVersion = 1 };

/* From the folder to the file, or nil. */
static NSString *path_from(NSString *folder, NSString *to) {
    NSString *prefix = [folder hasSuffix:@"/"] ? folder : [folder stringByAppendingString:@"/"];
    return [to hasPrefix:prefix] ? [to substringFromIndex:[prefix length]] : nil;
}

CFDataRef CFURLCreateBookmarkData(CFAllocatorRef allocator, CFURLRef url, CFURLBookmarkCreationOptions options, CFArrayRef keys,
                                  CFURLRef relative, CFErrorRef *error) {
    (void)options;
    File file = {.url = [(NSURL *)url absoluteURL]};
    char bytes[PATH_MAX];
    NSMutableDictionary *mark = [NSMutableDictionary dictionary];
    [mark setObject:@(BookmarkVersion) forKey:@"TiqsiBookmark"];
    [mark setObject:[file.url absoluteString] forKey:@"URL"];
    if (TqURLIsFile(url)) {
        if (!find(url, &file, bytes, error))
            return NULL;
        [mark setObject:@((unsigned long long)file.own.st_ino) forKey:@"File"];
        [mark setObject:@((unsigned long long)file.own.st_dev) forKey:@"Volume"];
        NSString *inside = relative ? path_from([(NSURL *)relative path], [file.url path]) : nil;
        if (inside)
            [mark setObject:inside forKey:@"Path"];
        NSMutableDictionary *values = [NSMutableDictionary dictionary];
        for (NSString *key in (NSArray *)keys) {
            CFTypeRef value = NULL;
            if (TqURLCopyValue(url, (CFStringRef)key, &value, NULL) && value && CFPropertyListIsValid(value, kCFPropertyListBinaryFormat_v1_0))
                [values setObject:(id)value forKey:key];
            if (value)
                CFRelease(value);
        }
        if ([values count])
            [mark setObject:values forKey:@"Values"];
    }
    return CFPropertyListCreateData(allocator, mark, kCFPropertyListBinaryFormat_v1_0, 0, error);
}

static NSDictionary *read_mark(NSData *data) {
    NSDictionary *mark = [(id)CFPropertyListCreateWithData(NULL, (CFDataRef)data, 0, NULL, NULL) autorelease];
    if (![mark isKindOfClass:[NSDictionary class]] || ![[mark objectForKey:@"TiqsiBookmark"] isEqual:@(BookmarkVersion)] ||
        ![[mark objectForKey:@"URL"] isKindOfClass:[NSString class]])
        return nil;
    return mark;
}

CFURLRef CFURLCreateByResolvingBookmarkData(CFAllocatorRef allocator, CFDataRef data, CFURLBookmarkResolutionOptions options, CFURLRef relative,
                                            CFArrayRef keys, Boolean *stale, CFErrorRef *error) {
    (void)allocator, (void)options, (void)keys;
    if (stale)
        *stale = false;
    NSDictionary *mark = data ? read_mark((NSData *)data) : nil;
    NSURL *url = mark ? [NSURL URLWithString:[mark objectForKey:@"URL"]] : nil;
    if (!url) {
        if (error)
            *error = TqCocoaErrorCreate(259, NULL, NULL);
        return NULL;
    }
    if (![url isFileURL])
        return (CFURLRef)[url retain];
    File file;
    char bytes[PATH_MAX];
    NSString *inside = [mark objectForKey:@"Path"];
    bool there = find((CFURLRef)url, &file, bytes, NULL);
    if (!there && relative && [inside isKindOfClass:[NSString class]]) {
        NSURL *other = [(NSURL *)relative URLByAppendingPathComponent:inside];
        there = find((CFURLRef)other, &file, bytes, NULL);
        url = there ? [other absoluteURL] : url;
    }
    if (!there) {
        if (error)
            *error = TqCocoaErrorCreate(NSFileNoSuchFileError, (CFStringRef)[url path], NULL);
        return NULL;
    }
    if (stale)
        *stale = ![[mark objectForKey:@"File"] isEqual:@((unsigned long long)file.own.st_ino)];
    return (CFURLRef)[url retain];
}

@implementation NSURL (TqBookmarks)
+ (NSDictionary *)resourceValuesForKeys:(NSArray *)keys fromBookmarkData:(NSData *)data {
    NSDictionary *values = [read_mark(data) objectForKey:@"Values"];
    if (![values isKindOfClass:[NSDictionary class]])
        return nil;
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    for (NSString *key in keys)
        if ([values objectForKey:key])
            [result setObject:[values objectForKey:key] forKey:key];
    return result;
}
/* A file that holds a bookmark stands for the file it was made of. */
+ (BOOL)writeBookmarkData:(NSData *)data toURL:(NSURL *)file options:(NSURLBookmarkFileCreationOptions)options error:(NSError **)error {
    (void)options;
    return [data writeToURL:file options:NSDataWritingAtomic error:error];
}
+ (NSData *)bookmarkDataWithContentsOfURL:(NSURL *)file error:(NSError **)error {
    NSData *data = [NSData dataWithContentsOfURL:file options:0 error:error];
    if (!data || read_mark(data))
        return data;
    if (error)
        *error = [(NSError *)TqCocoaErrorCreate(259, (CFStringRef)[file path], (CFURLRef)file) autorelease];
    return nil;
}
/* A link is an alias too. */
+ (instancetype)URLByResolvingAliasFileAtURL:(NSURL *)url options:(NSURLBookmarkResolutionOptions)options error:(NSError **)error {
    NSNumber *is_an_alias = nil;
    if (![url getResourceValue:&is_an_alias forKey:NSURLIsAliasFileKey error:error])
        return nil;
    if ([is_an_alias boolValue])
        return [[url URLByResolvingSymlinksInPath] checkResourceIsReachableAndReturnError:error] ? [url URLByResolvingSymlinksInPath] : nil;
    NSNumber *length = nil;
    NSData *data = [url getResourceValue:&length forKey:NSURLFileSizeKey error:NULL] && length && [length longLongValue] < 1 << 20
                       ? [NSData dataWithContentsOfURL:url] : nil;
    return data && read_mark(data) ? [self URLByResolvingBookmarkData:data options:options relativeToURL:nil bookmarkDataIsStale:NULL error:error] : url;
}
@end
