/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/files.md §3 */
#import <Foundation/FoundationErrors.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSData.h>
#import <Foundation/NSDate.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSError.h>
#import <Foundation/NSException.h>
#import <Foundation/NSFileManager.h>
#import <Foundation/NSSet.h>
#import <Foundation/NSString.h>
#import <Foundation/NSURL.h>
#import <Foundation/NSValue.h>

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <limits.h>
#include <objc/message.h>
#include <pwd.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/param.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <unistd.h>
#ifdef __linux__
#include <mntent.h>
#else
#include <sys/mount.h>
#include <sys/ucred.h>
#endif

#include "TqAttributes.h"
#include "TqFiles.h"
#include "TqFolders.h"
#include "TqRuntime.h"
#include "TqTrash.h"

#define NAME(CONSTANT) NSString *const CONSTANT = @ #CONSTANT;
NAME(NSFileType)
NAME(NSFileTypeDirectory)
NAME(NSFileTypeRegular)
NAME(NSFileTypeSymbolicLink)
NAME(NSFileTypeSocket)
NAME(NSFileTypeCharacterSpecial)
NAME(NSFileTypeBlockSpecial)
NAME(NSFileTypeUnknown)
NAME(NSFileSize)
NAME(NSFileModificationDate)
NAME(NSFileReferenceCount)
NAME(NSFileDeviceIdentifier)
NAME(NSFileOwnerAccountName)
NAME(NSFileGroupOwnerAccountName)
NAME(NSFilePosixPermissions)
NAME(NSFileSystemNumber)
NAME(NSFileSystemFileNumber)
NAME(NSFileExtensionHidden)
NAME(NSFileHFSCreatorCode)
NAME(NSFileHFSTypeCode)
NAME(NSFileImmutable)
NAME(NSFileAppendOnly)
NAME(NSFileCreationDate)
NAME(NSFileOwnerAccountID)
NAME(NSFileGroupOwnerAccountID)
NAME(NSFileBusy)
NAME(NSFileProtectionKey)
NAME(NSFileProtectionNone)
NAME(NSFileProtectionComplete)
NAME(NSFileProtectionCompleteUnlessOpen)
NAME(NSFileProtectionCompleteUntilFirstUserAuthentication)
NAME(NSFileSystemSize)
NAME(NSFileSystemFreeSize)
NAME(NSFileSystemNodes)
NAME(NSFileSystemFreeNodes)
NAME(NSUbiquityIdentityDidChangeNotification)

#ifdef __APPLE__
#define MODIFIED(FOUND) (FOUND).st_mtimespec
#else
#define MODIFIED(FOUND) (FOUND).st_mtim
#endif

/* ---- Paths and errors */

/* The system's bytes of a path. A string that is no path is a missing file. */
#define BYTES(NAME, PATH)                                                                           \
    char NAME[PATH_MAX];                                                                            \
    if (!TqFilePath((CFStringRef)(PATH), NAME))                                                     \
        *NAME = 0;

static NSString *string(const char *bytes) { return [(NSString *)CFStringCreateWithFileSystemRepresentation(NULL, bytes) autorelease]; }
static NSURL *url_of(NSString *path) { return [path length] ? [NSURL fileURLWithPath:path isDirectory:NO] : nil; }
static NSError *error_of(int number, bool writes, NSString *path) {
    return [(NSError *)TqFileErrorCreate(number, writes, (CFStringRef)path, (CFURLRef)url_of(path)) autorelease];
}
static BOOL fail(NSError **error, int number, bool writes, NSString *path) {
    if (error)
        *error = error_of(number, writes, path);
    return NO;
}
static NSString *join(NSString *folder, NSString *name) { return [folder length] ? [folder stringByAppendingPathComponent:name] : name; }
static bool is_dot(const char *name) { return name[0] == '.' && (!name[1] || (name[1] == '.' && !name[2])); }

/* The names in a folder, or nil and errno. */
static NSMutableArray *names_in(const char *folder) {
    DIR *open = opendir(folder);
    if (!open)
        return nil;
    NSMutableArray *names = [NSMutableArray array];
    for (struct dirent *entry; (entry = readdir(open));)
        if (!is_dot(entry->d_name))
            [names addObject:string(entry->d_name)];
    closedir(open);
    return names;
}

/* ---- Attributes */

static NSString *type_of(mode_t mode) {
    switch (mode & S_IFMT) {
    case S_IFDIR:
        return NSFileTypeDirectory;
    case S_IFREG:
        return NSFileTypeRegular;
    case S_IFLNK:
        return NSFileTypeSymbolicLink;
    case S_IFSOCK:
        return NSFileTypeSocket;
    case S_IFCHR:
        return NSFileTypeCharacterSpecial;
    case S_IFBLK:
        return NSFileTypeBlockSpecial;
    }
    return NSFileTypeUnknown;
}
static NSNumber *whole(unsigned long long value) { return [NSNumber numberWithUnsignedLongLong:value]; }

static NSString *account(uid_t number, bool group) {
    char room[4096];
    if (group) {
        struct group entry, *found = NULL;
        return getgrgid_r(number, &entry, room, sizeof room, &found) == 0 && found ? [NSString stringWithUTF8String:found->gr_name] : nil;
    }
    struct passwd entry, *found = NULL;
    return getpwuid_r(number, &entry, room, sizeof room, &found) == 0 && found ? [NSString stringWithUTF8String:found->pw_name] : nil;
}
/* The number of a name, or -1. */
static long account_number(NSString *name, bool group) {
    char room[4096];
    const char *bytes = [name UTF8String];
    if (!bytes)
        return -1;
    if (group) {
        struct group entry, *found = NULL;
        return getgrnam_r(bytes, &entry, room, sizeof room, &found) == 0 && found ? (long)found->gr_gid : -1;
    }
    struct passwd entry, *found = NULL;
    return getpwnam_r(bytes, &entry, room, sizeof room, &found) == 0 && found ? (long)found->pw_uid : -1;
}

static NSDictionary *attributes_of(const char *path, const struct stat *found) {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
#define PUT(KEY, VALUE)                                                                             \
    do {                                                                                            \
        id value = VALUE;                                                                           \
        if (value)                                                                                  \
            [result setObject:value forKey:KEY];                                                    \
    } while (0)
    PUT(NSFileType, type_of(found->st_mode));
    PUT(NSFileSize, whole((unsigned long long)found->st_size));
    PUT(NSFileModificationDate,
        [NSDate dateWithTimeIntervalSince1970:(double)MODIFIED(*found).tv_sec + (double)MODIFIED(*found).tv_nsec / 1e9]);
    PUT(NSFilePosixPermissions, [NSNumber numberWithInt:found->st_mode & 07777]);
    PUT(NSFileReferenceCount, whole(found->st_nlink));
    PUT(NSFileOwnerAccountID, whole(found->st_uid));
    PUT(NSFileGroupOwnerAccountID, whole(found->st_gid));
    PUT(NSFileOwnerAccountName, account(found->st_uid, false));
    PUT(NSFileGroupOwnerAccountName, account(found->st_gid, true));
    PUT(NSFileSystemNumber, whole((unsigned long long)found->st_dev));
    PUT(NSFileSystemFileNumber, whole(found->st_ino));
    PUT(NSFileExtensionHidden, @NO);
#ifdef __linux__
    PUT(NSFileImmutable, @NO);
    PUT(NSFileAppendOnly, @NO);
#else
    PUT(NSFileImmutable, [NSNumber numberWithBool:(found->st_flags & (UF_IMMUTABLE | SF_IMMUTABLE)) != 0]);
    PUT(NSFileAppendOnly, [NSNumber numberWithBool:(found->st_flags & (UF_APPEND | SF_APPEND)) != 0]);
#endif
    if (S_ISCHR(found->st_mode) || S_ISBLK(found->st_mode)) {
        PUT(NSFileDeviceIdentifier, whole((unsigned long long)found->st_rdev));
        return result;
    }
    id created = nil;
    [[NSURL fileURLWithFileSystemRepresentation:path isDirectory:NO relativeToURL:nil] getResourceValue:&created
                                                                                                 forKey:NSURLCreationDateKey
                                                                                                  error:NULL];
    PUT(NSFileCreationDate, created);
    if (S_ISREG(found->st_mode)) {
        unsigned char codes[32];
        bool said = TqAttributeGet(path, "com.apple.FinderInfo", codes, sizeof codes) == sizeof codes;
#define CODE(AT) (said ? (OSType)codes[AT] << 24 | (OSType)codes[AT + 1] << 16 | (OSType)codes[AT + 2] << 8 | codes[AT + 3] : 0)
        PUT(NSFileHFSTypeCode, [NSNumber numberWithUnsignedInt:CODE(0)]);
        PUT(NSFileHFSCreatorCode, [NSNumber numberWithUnsignedInt:CODE(4)]);
    }
#undef PUT
    return result;
}

/* 0, or errno. */
static int set_attributes(const char *path, NSDictionary *attributes) {
    NSNumber *owner = [attributes objectForKey:NSFileOwnerAccountID], *group = [attributes objectForKey:NSFileGroupOwnerAccountID];
    long uid = owner ? [owner longValue] : account_number([attributes objectForKey:NSFileOwnerAccountName], false);
    long gid = group ? [group longValue] : account_number([attributes objectForKey:NSFileGroupOwnerAccountName], true);
    if ((uid >= 0 || gid >= 0) && lchown(path, uid >= 0 ? (uid_t)uid : (uid_t)-1, gid >= 0 ? (gid_t)gid : (gid_t)-1))
        return errno;
    NSNumber *mode = [attributes objectForKey:NSFilePosixPermissions];
    if (mode && chmod(path, [mode unsignedShortValue] & 07777))
        return errno;
    NSURL *url = [NSURL fileURLWithFileSystemRepresentation:path isDirectory:NO relativeToURL:nil];
    static NSString *const dates[] = {@"NSFileCreationDate", @"NSFileModificationDate"};
    for (int i = 0; i < 2; i++) {
        NSDate *date = [attributes objectForKey:dates[i]];
        NSError *error = nil;
        if (date && ![url setResourceValue:date forKey:i ? NSURLContentModificationDateKey : NSURLCreationDateKey error:&error])
            return (int)[[[error userInfo] objectForKey:NSUnderlyingErrorKey] code];
    }
#ifndef __linux__
    NSNumber *immutable = [attributes objectForKey:NSFileImmutable], *appends = [attributes objectForKey:NSFileAppendOnly];
    struct stat found;
    if (immutable || appends) {
        if (lstat(path, &found))
            return errno;
        unsigned flags = found.st_flags;
        if (immutable)
            flags = [immutable boolValue] ? flags | UF_IMMUTABLE : flags & ~(unsigned)UF_IMMUTABLE;
        if (appends)
            flags = [appends boolValue] ? flags | UF_APPEND : flags & ~(unsigned)UF_APPEND;
        if (flags != found.st_flags && lchflags(path, flags))
            return errno;
    }
#endif
    return 0;
}

/* ---- Trees: copy, link, move, remove. Each step asks the delegate. */

typedef enum { TqCopy, TqMove, TqLink, TqRemove } TqDeed;
typedef struct {
    NSFileManager *manager;
    id delegate;
    TqDeed deed;
    NSError **error;
} Work;

static bool ask(const Work *work, NSString *from, NSString *to) {
    static const char *const names[][2] = {{"fileManager:shouldCopyItemAtURL:toURL:", "fileManager:shouldCopyItemAtPath:toPath:"},
                                           {"fileManager:shouldMoveItemAtURL:toURL:", "fileManager:shouldMoveItemAtPath:toPath:"},
                                           {"fileManager:shouldLinkItemAtURL:toURL:", "fileManager:shouldLinkItemAtPath:toPath:"},
                                           {"fileManager:shouldRemoveItemAtURL:", "fileManager:shouldRemoveItemAtPath:"}};
    for (int i = 0; work->delegate && i < 2; i++) {
        SEL selector = sel_registerName(names[work->deed][i]);
        if (![work->delegate respondsToSelector:selector])
            continue;
        id a = i ? from : (id)url_of(from), b = i ? to : (id)url_of(to);
        return work->deed == TqRemove ? TQ_SEND(BOOL, id, id)(work->delegate, selector, work->manager, a)
                                      : TQ_SEND(BOOL, id, id, id)(work->delegate, selector, work->manager, a, b);
    }
    return true;
}
/* Whether to go on after an error, which is told if not. path is where it was. */
static bool goes_on(const Work *work, int number, bool writes, NSString *path, NSString *from, NSString *to) {
    static const char *const names[][2] = {
        {"fileManager:shouldProceedAfterError:copyingItemAtURL:toURL:", "fileManager:shouldProceedAfterError:copyingItemAtPath:toPath:"},
        {"fileManager:shouldProceedAfterError:movingItemAtURL:toURL:", "fileManager:shouldProceedAfterError:movingItemAtPath:toPath:"},
        {"fileManager:shouldProceedAfterError:linkingItemAtURL:toURL:", "fileManager:shouldProceedAfterError:linkingItemAtPath:toPath:"},
        {"fileManager:shouldProceedAfterError:removingItemAtURL:", "fileManager:shouldProceedAfterError:removingItemAtPath:"}};
    NSError *error = error_of(number, writes, path);
    for (int i = 0; work->delegate && i < 2; i++) {
        SEL selector = sel_registerName(names[work->deed][i]);
        if (![work->delegate respondsToSelector:selector])
            continue;
        id a = i ? from : (id)url_of(from), b = i ? to : (id)url_of(to);
        BOOL yes = work->deed == TqRemove
                       ? TQ_SEND(BOOL, id, id, id)(work->delegate, selector, work->manager, error, a)
                       : TQ_SEND(BOOL, id, id, id, id)(work->delegate, selector, work->manager, error, a, b);
        if (yes)
            return true;
        break;
    }
    if (work->error)
        *work->error = error;
    return false;
}

static void copy_extended_attributes(const char *from, const char *to) {
    size_t size = 0;
    char *names = TqAttributeNames(from, &size);
    for (size_t at = 0; names && at < size; at += strlen(names + at) + 1) {
        ssize_t length = TqAttributeGet(from, names + at, NULL, 0);
        void *value = length >= 0 ? malloc((size_t)length + 1) : NULL;
        if (value && TqAttributeGet(from, names + at, value, (size_t)length) == length)
            TqAttributeSet(to, names + at, value, (size_t)length);
        free(value);
    }
    free(names);
}
static void copy_times(const char *to, const struct stat *found) {
#ifdef __APPLE__
    struct timespec times[2] = {found->st_atimespec, found->st_mtimespec};
#else
    struct timespec times[2] = {found->st_atim, found->st_mtim};
#endif
    utimensat(AT_FDCWD, to, times, AT_SYMLINK_NOFOLLOW);
}
/* 0, or errno. */
static int copy_file(const char *from, const char *to, const struct stat *found) {
    int in = open(from, O_RDONLY | O_CLOEXEC);
    if (in < 0)
        return errno;
    int out = open(to, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600), error = 0;
    if (out < 0) {
        error = errno;
        close(in);
        return error;
    }
    size_t size = 1 << 17;
    char *room = malloc(size);
    for (ssize_t count; !error && (count = read(in, room, size));) {
        if (count < 0) {
            error = errno == EINTR ? 0 : errno;
            continue;
        }
        for (ssize_t done = 0; !error && done < count;) {
            ssize_t put = write(out, room + done, (size_t)(count - done));
            if (put >= 0)
                done += put;
            else if (errno != EINTR)
                error = errno;
        }
    }
    free(room);
    close(in);
    if (!error)
        copy_extended_attributes(from, to);
    if (!error && fchmod(out, found->st_mode & 07777))
        error = errno;
    if (close(out) && !error)
        error = errno;
    if (error)
        unlink(to);
    else
        copy_times(to, found);
    return error;
}

/* False if the work is to stop. */
static bool copy_tree(const Work *work, NSString *from, NSString *to) {
    BYTES(source, from)
    BYTES(goal, to)
    struct stat found;
    if (lstat(source, &found))
        return goes_on(work, errno, false, from, from, to);
    int error = 0;
    if (S_ISDIR(found.st_mode)) {
        if (mkdir(goal, (found.st_mode & 07777) | 0700))
            return goes_on(work, errno, true, to, from, to);
        NSArray *names = names_in(source);
        if (!names && !goes_on(work, errno, false, from, from, to))
            return false;
        for (NSString *name in names) {
            @autoreleasepool {
                NSString *a = join(from, name), *b = join(to, name);
                if (ask(work, a, b) && !copy_tree(work, a, b)) {
                    if (work->error)
                        [*work->error retain];
                    goto stop;
                }
            }
        }
        if (work->deed != TqLink)
            copy_extended_attributes(source, goal);
        chmod(goal, found.st_mode & 07777);
        copy_times(goal, &found);
        return true;
    stop:
        if (work->error)
            [*work->error autorelease];
        return false;
    }
    if (work->deed == TqLink) {
        error = linkat(AT_FDCWD, source, AT_FDCWD, goal, 0) ? errno : 0;
    } else if (S_ISLNK(found.st_mode)) {
        char target[PATH_MAX];
        ssize_t length = readlink(source, target, sizeof target - 1);
        if (length >= 0)
            target[length] = 0;
        error = length < 0 || symlink(target, goal) ? errno : 0;
        if (!error)
            copy_times(goal, &found);
    } else if (S_ISREG(found.st_mode)) {
        error = copy_file(source, goal, &found);
    } else if (S_ISFIFO(found.st_mode)) {
        error = mkfifo(goal, found.st_mode & 07777) ? errno : 0;
    } else if (S_ISSOCK(found.st_mode)) {
        error = ENOTSUP;
    } else {
        error = mknod(goal, found.st_mode, found.st_rdev) ? errno : 0;
    }
    return !error || goes_on(work, error, true, to, from, to);
}

static bool remove_tree(const Work *work, NSString *path) {
    BYTES(bytes, path)
    struct stat found;
    if (!ask(work, path, nil))
        return true;
    if (lstat(bytes, &found))
        return goes_on(work, errno, true, path, path, nil);
    if (S_ISDIR(found.st_mode)) {
        for (NSString *name in names_in(bytes)) {
            @autoreleasepool {
                if (!remove_tree(work, join(path, name))) {
                    if (work->error)
                        [*work->error retain];
                    goto stop;
                }
            }
        }
        return rmdir(bytes) == 0 || goes_on(work, errno, true, path, path, nil);
    stop:
        if (work->error)
            [*work->error autorelease];
        return false;
    }
    return unlink(bytes) == 0 || goes_on(work, errno, true, path, path, nil);
}

static bool is_inside(NSString *to, const char *source) {
    char real[PATH_MAX], above[PATH_MAX];
    struct stat found;
    BYTES(goal, [to stringByDeletingLastPathComponent])
    if (stat(source, &found) || !S_ISDIR(found.st_mode) || !realpath(source, real) || !realpath(*goal ? goal : ".", above))
        return false;
    size_t length = strlen(real);
    return !strncmp(real, above, length) && (!above[length] || above[length] == '/');
}

static bool move_tree(const Work *work, NSString *from, NSString *to) {
    BYTES(source, from)
    BYTES(goal, to)
    struct stat own, other;
    if (lstat(source, &own))
        return goes_on(work, errno, true, from, from, to);
    if (lstat(goal, &other) == 0 && (own.st_dev != other.st_dev || own.st_ino != other.st_ino || own.st_nlink > 1) && strcmp(source, goal))
        return goes_on(work, EEXIST, true, to, from, to);
    if (rename(source, goal) == 0)
        return true;
    if (errno != EXDEV)
        return goes_on(work, errno, true, to, from, to);
    /* To another volume: a copy, and then the source goes. */
    Work copy = {.manager = work->manager, .deed = TqCopy, .error = work->error}, removing = copy;
    removing.deed = TqRemove;
    if (copy_tree(&copy, from, to))
        return remove_tree(&removing, from);
    removing.error = NULL;
    remove_tree(&removing, to);
    return false;
}

/* ---- Enumerators */

@implementation NSDirectoryEnumerator
/* One by one, since what is asked of it is about the last. */
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state objects:(id __unsafe_unretained[])buffer count:(NSUInteger)room {
    return [super countByEnumeratingWithState:state objects:buffer count:room ? 1 : 0];
}
- (NSDictionary *)fileAttributes { return nil; }
- (NSDictionary *)directoryAttributes { return nil; }
- (BOOL)isEnumeratingDirectoryPostOrder { return NO; }
- (void)skipDescendents { [self skipDescendants]; }
- (void)skipDescendants {}
- (NSUInteger)level { return 0; }
- (id)nextObject { return nil; }
@end

typedef struct {
    DIR *folder;
    size_t length; /* of the path of the folder, within the path */
} Level;

@interface TqDirectoryEnumerator : NSDirectoryEnumerator {
  @public
    NSURL *_url; /* if it gives URLs */
    NSUInteger _options;
    BOOL (^_handler)(NSURL *, NSError *);
    char _path[PATH_MAX]; /* of the last that was given */
    size_t _top;          /* the length of the top folder's path */
    Level *_levels;
    size_t _count, _room;
    bool _enters, _post, _over; /* the last is a folder to look into; is given again after it; an error ended this */
    struct stat _found;
}
@end
@implementation TqDirectoryEnumerator
static bool enter(TqDirectoryEnumerator *self) {
    DIR *folder = opendir(self->_path);
    if (!folder)
        return false;
    if (self->_count == self->_room)
        self->_levels = realloc(self->_levels, (self->_room = self->_room * 2 + 4) * sizeof *self->_levels);
    self->_levels[self->_count++] = (Level){folder, strlen(self->_path)};
    return true;
}
- (void)dealloc {
    while (_count)
        closedir(_levels[--_count].folder);
    free(_levels);
    [_url release];
    [_handler release];
    [super dealloc];
}
static id given(TqDirectoryEnumerator *self) {
    if (!self->_url)
        return string(self->_path + self->_top + 1);
    bool folder = S_ISDIR(self->_found.st_mode);
    bool relative = self->_options & NSDirectoryEnumerationProducesRelativePathURLs;
    const char *path = relative ? self->_path + self->_top + (self->_path[self->_top] == '/') : self->_path;
    return [NSURL fileURLWithFileSystemRepresentation:path isDirectory:folder relativeToURL:relative ? self->_url : nil];
}
static bool complain(TqDirectoryEnumerator *self) {
    int number = errno;
    if (!self->_handler)
        return self->_url != nil || self->_count > 0;
    NSString *path = string(self->_path);
    return self->_handler([NSURL fileURLWithPath:path], error_of(number, false, path));
}
static bool is_a_package(const char *path) {
    id answer = nil;
    [[NSURL fileURLWithFileSystemRepresentation:path isDirectory:YES relativeToURL:nil] getResourceValue:&answer
                                                                                                 forKey:NSURLIsPackageKey
                                                                                                  error:NULL];
    return [answer boolValue];
}
- (id)nextObject {
    if (_over)
        return nil;
    _post = false;
    if (_enters) {
        _enters = false;
        if (!enter(self) && !complain(self))
            _over = true;
    }
    while (_count && !_over) {
        Level *level = &_levels[_count - 1];
        struct dirent *entry = readdir(level->folder);
        if (!entry) {
            _path[level->length] = 0;
            closedir(level->folder);
            _count--;
            if (!_count || !(_options & NSDirectoryEnumerationIncludesDirectoriesPostOrder))
                continue;
            _post = true;
            lstat(_path, &_found);
            return given(self);
        }
        if (is_dot(entry->d_name) || (_options & NSDirectoryEnumerationSkipsHiddenFiles && *entry->d_name == '.'))
            continue;
        bool slash = level->length && _path[level->length - 1] == '/';
        if (level->length + !slash + strlen(entry->d_name) >= sizeof _path)
            continue;
        snprintf(_path + level->length, sizeof _path - level->length, "%s%s", slash ? "" : "/", entry->d_name);
        if (lstat(_path, &_found))
            continue; /* it has just gone */
#ifndef __linux__
        if (_options & NSDirectoryEnumerationSkipsHiddenFiles && _found.st_flags & UF_HIDDEN)
            continue;
#endif
        _enters = S_ISDIR(_found.st_mode) && !(_options & NSDirectoryEnumerationSkipsSubdirectoryDescendants) &&
                  !(_options & NSDirectoryEnumerationSkipsPackageDescendants && is_a_package(_path));
        return given(self);
    }
    return nil;
}
- (NSDictionary *)fileAttributes { return attributes_of(_path, &_found); }
- (NSDictionary *)directoryAttributes {
    char top[PATH_MAX];
    struct stat found;
    memcpy(top, _path, _top);
    top[_top] = 0;
    return stat(top, &found) ? nil : attributes_of(top, &found);
}
- (BOOL)isEnumeratingDirectoryPostOrder { return _post; }
- (void)skipDescendants {
    if (_enters) {
        _enters = false;
    } else if (_count > 1 && !_post) { /* the last is a file: the rest of its folder is passed over */
        closedir(_levels[--_count].folder);
    }
}
- (NSUInteger)level { return _count; }
@end

static TqDirectoryEnumerator *enumerate(NSString *path, NSURL *url, NSUInteger options, BOOL (^handler)(NSURL *, NSError *)) {
    TqDirectoryEnumerator *made = [[[TqDirectoryEnumerator alloc] init] autorelease];
    BYTES(bytes, path)
    struct stat found;
    strcpy(made->_path, bytes);
    made->_top = strlen(bytes);
    while (made->_top > 1 && made->_path[made->_top - 1] == '/')
        made->_path[--made->_top] = 0;
    made->_url = [url retain];
    made->_options = options;
    made->_handler = [handler copy];
    if (stat(bytes, &found)) {
        if (!url)
            return nil;
        complain(made);
    } else if (S_ISDIR(found.st_mode) && !enter(made)) {
        complain(made);
    }
    if (made->_top == 1 && made->_path[0] == '/')
        made->_top = 0; /* so that what follows it has no slash */
    return made;
}

/* ---- The manager */

static NSString *path_of(NSURL *url, bool writes, NSError **error) {
    if ([url isFileURL] && [url path])
        return [url path];
    if (error)
        *error = [(NSError *)TqCocoaErrorCreate(writes ? NSFileWriteUnsupportedSchemeError : NSFileReadUnsupportedSchemeError, NULL,
                                                (CFURLRef)url) autorelease];
    return nil;
}

@implementation NSFileManager
+ (NSFileManager *)defaultManager {
    static _Atomic(id) shared;
    id found = atomic_load(&shared), none = nil;
    if (found)
        return found;
    found = [[NSFileManager alloc] init];
    if (atomic_compare_exchange_strong(&shared, &none, found))
        return found;
    [found release];
    return none;
}
- (id<NSFileManagerDelegate>)delegate { return _tq_delegate; }
- (void)setDelegate:(id<NSFileManagerDelegate>)delegate { _tq_delegate = delegate; }

/* ---- Folders */

- (NSArray *)contentsOfDirectoryAtPath:(NSString *)path error:(NSError **)error {
    BYTES(bytes, path)
    NSArray *names = names_in(bytes);
    if (!names)
        fail(error, errno, false, path);
    return names;
}
- (NSArray *)contentsOfDirectoryAtURL:(NSURL *)url
           includingPropertiesForKeys:(NSArray *)keys
                              options:(NSDirectoryEnumerationOptions)options
                                error:(NSError **)error {
    (void)keys; /* they are read when they are asked for */
    NSString *path = path_of(url, false, error);
    if (!path)
        return nil;
    BYTES(bytes, path)
    DIR *open = opendir(bytes);
    if (!open) {
        fail(error, errno, false, path);
        return nil;
    }
    closedir(open);
    options &= ~(NSUInteger)NSDirectoryEnumerationIncludesDirectoriesPostOrder;
    return [enumerate(path, url, options | NSDirectoryEnumerationSkipsSubdirectoryDescendants, nil) allObjects];
}
- (NSDirectoryEnumerator *)enumeratorAtPath:(NSString *)path { return enumerate(path, nil, 0, nil); }
- (NSDirectoryEnumerator *)enumeratorAtURL:(NSURL *)url
                includingPropertiesForKeys:(NSArray *)keys
                                   options:(NSDirectoryEnumerationOptions)options
                              errorHandler:(BOOL (^)(NSURL *, NSError *))handler {
    (void)keys;
    NSString *path = path_of(url, false, NULL);
    return path ? enumerate(path, url, options, handler) : nil;
}
- (NSArray *)subpathsOfDirectoryAtPath:(NSString *)path error:(NSError **)error {
    NSArray *result = [enumerate(path, nil, 0, nil) allObjects];
    if (!result)
        fail(error, ENOENT, false, path);
    return result;
}
- (NSArray *)subpathsAtPath:(NSString *)path { return [self subpathsOfDirectoryAtPath:path error:NULL]; }

- (BOOL)createDirectoryAtPath:(NSString *)path
    withIntermediateDirectories:(BOOL)all
                     attributes:(NSDictionary *)attributes
                          error:(NSError **)error {
    BYTES(bytes, path)
    NSNumber *permissions = [attributes objectForKey:NSFilePosixPermissions];
    mode_t mode = permissions ? [permissions unsignedShortValue] & 07777 : 0777;
    struct stat found;
    int number = 0;
    if (all && stat(bytes, &found) == 0) {
        if (S_ISDIR(found.st_mode))
            return YES;
        return fail(error, EEXIST, true, path);
    }
    for (char *slash = bytes; all && *bytes && (slash = strchr(slash + 1, '/'));) {
        *slash = 0;
        if (slash[1] && mkdir(bytes, mode | 0300) && errno != EEXIST && errno != EROFS && errno != EACCES)
            number = errno;
        *slash = '/';
        if (number)
            return fail(error, number, true, path);
    }
    if (mkdir(bytes, mode) && !(all && errno == EEXIST && stat(bytes, &found) == 0 && S_ISDIR(found.st_mode)))
        return fail(error, errno, true, path);
    number = attributes ? set_attributes(bytes, attributes) : 0;
    return !number || fail(error, number, true, path);
}
- (BOOL)createDirectoryAtURL:(NSURL *)url
    withIntermediateDirectories:(BOOL)all
                     attributes:(NSDictionary *)attributes
                          error:(NSError **)error {
    NSString *path = path_of(url, true, error);
    return path && [self createDirectoryAtPath:path withIntermediateDirectories:all attributes:attributes error:error];
}

- (NSArray *)URLsForDirectory:(NSSearchPathDirectory)kind inDomains:(NSSearchPathDomainMask)domains {
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *path in NSSearchPathForDirectoriesInDomains(kind, domains, YES))
        [result addObject:[NSURL fileURLWithPath:path isDirectory:YES]];
    return result;
}
- (NSURL *)URLForDirectory:(NSSearchPathDirectory)kind
                  inDomain:(NSSearchPathDomainMask)domain
         appropriateForURL:(NSURL *)near
                    create:(BOOL)creates
                     error:(NSError **)error {
    NSURL *url = nil;
    if (kind == NSItemReplacementDirectory && near) {
        /* On the volume of the thing that is to be replaced, so that a rename will do. */
        NSURL *folder = [[self temporaryDirectory] URLByAppendingPathComponent:@"TemporaryItems" isDirectory:YES];
        BYTES(own, [folder path])
        BYTES(other, [near path])
        BYTES(above, [[near path] stringByDeletingLastPathComponent])
        struct stat a, b;
        mkdir(own, 0700);
        bool same = stat(own, &a) == 0 && (stat(other, &b) == 0 || stat(above, &b) == 0) && a.st_dev == b.st_dev;
        char place[PATH_MAX];
        if (snprintf(place, sizeof place, "%s/%sreplacement.XXXXXX", same ? own : above, same ? "" : ".") >= (int)sizeof place)
            errno = ENAMETOOLONG;
        else if (mkdtemp(place))
            return [NSURL fileURLWithPath:string(place) isDirectory:YES];
        fail(error, errno, true, [near path]);
        return nil;
    }
    for (NSUInteger each = 1; !url && each <= NSSystemDomainMask; each <<= 1)
        if (domain & each)
            url = [[self URLsForDirectory:kind inDomains:each] firstObject];
    if (!url && error)
        *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadUnknownError userInfo:nil];
    if (url && creates && ![self createDirectoryAtURL:url withIntermediateDirectories:YES attributes:nil error:error])
        return nil;
    return url;
}
- (BOOL)getRelationship:(NSURLRelationship *)answer ofDirectoryAtURL:(NSURL *)folder toItemAtURL:(NSURL *)item error:(NSError **)error {
    NSString *a = path_of(folder, false, error), *b = a ? path_of(item, false, error) : nil;
    if (!b)
        return NO;
    BYTES(first, a)
    BYTES(second, b)
    char outer[PATH_MAX], inner[PATH_MAX];
    if (!realpath(first, outer))
        return fail(error, errno, false, a);
    if (!realpath(second, inner))
        return fail(error, errno, false, b);
    size_t length = strcmp(outer, "/") ? strlen(outer) : 0;
    *answer = !strcmp(outer, inner)                                            ? NSURLRelationshipSame
              : !strncmp(outer, inner, length) && inner[length] == '/' ? NSURLRelationshipContains
                                                                               : NSURLRelationshipOther;
    return YES;
}
- (BOOL)getRelationship:(NSURLRelationship *)answer
            ofDirectory:(NSSearchPathDirectory)kind
               inDomain:(NSSearchPathDomainMask)domain
            toItemAtURL:(NSURL *)item
                  error:(NSError **)error {
    NSURL *folder = [self URLForDirectory:kind inDomain:domain ? domain : NSUserDomainMask appropriateForURL:nil create:NO error:error];
    return folder && [self getRelationship:answer ofDirectoryAtURL:folder toItemAtURL:item error:error];
}

- (NSArray *)mountedVolumeURLsIncludingResourceValuesForKeys:(NSArray *)keys options:(NSVolumeEnumerationOptions)options {
    (void)keys;
    NSMutableArray *result = [NSMutableArray array];
#ifdef __linux__
    FILE *table = setmntent("/proc/self/mounts", "r");
    char room[4096];
    for (struct mntent entry; table && getmntent_r(table, &entry, room, sizeof room);) {
        bool hidden = strncmp(entry.mnt_fsname, "/dev/", 5) && strcmp(entry.mnt_dir, "/");
        const char *path = entry.mnt_dir;
#else
    struct statfs *table = NULL;
    int count = getfsstat(NULL, 0, MNT_NOWAIT);
    table = count > 0 ? calloc((size_t)count, sizeof *table) : NULL;
    count = table ? getfsstat(table, (int)((size_t)count * sizeof *table), MNT_NOWAIT) : 0;
    for (int i = 0; i < count; i++) {
        const char *path = table[i].f_mntonname;
#ifdef __APPLE__
        bool hidden = table[i].f_flags & MNT_DONTBROWSE;
#else
        bool hidden = table[i].f_flags & MNT_IGNORE || !strcmp(table[i].f_fstypename, "devfs");
#endif
#endif
        if (!(options & NSVolumeEnumerationSkipHiddenVolumes && hidden))
            [result addObject:[NSURL fileURLWithPath:string(path) isDirectory:YES]];
    }
#ifdef __linux__
    if (table)
        endmntent(table);
#else
    free(table);
#endif
    return result;
}

/* ---- Attributes */

- (NSDictionary *)attributesOfItemAtPath:(NSString *)path error:(NSError **)error {
    BYTES(bytes, path)
    struct stat found;
    if (lstat(bytes, &found) == 0)
        return attributes_of(bytes, &found);
    fail(error, errno, false, path);
    return nil;
}
- (BOOL)setAttributes:(NSDictionary *)attributes ofItemAtPath:(NSString *)path error:(NSError **)error {
    BYTES(bytes, path)
    int number = set_attributes(bytes, attributes);
    return !number || fail(error, number, true, path);
}
- (NSDictionary *)attributesOfFileSystemForPath:(NSString *)path error:(NSError **)error {
    BYTES(bytes, path)
    struct statvfs found;
    struct stat own;
    if (statvfs(bytes, &found) || stat(bytes, &own)) {
        fail(error, errno, false, path);
        return nil;
    }
    return [NSDictionary dictionaryWithObjectsAndKeys:whole((unsigned long long)found.f_blocks * found.f_frsize), NSFileSystemSize,
                                                      whole((unsigned long long)found.f_bavail * found.f_frsize), NSFileSystemFreeSize,
                                                      whole(found.f_files), NSFileSystemNodes, whole(found.f_ffree), NSFileSystemFreeNodes,
                                                      whole((unsigned long long)own.st_dev), NSFileSystemNumber, nil];
}

/* ---- Links */

- (BOOL)createSymbolicLinkAtPath:(NSString *)path withDestinationPath:(NSString *)to error:(NSError **)error {
    BYTES(bytes, path)
    BYTES(goal, to)
    return symlink(goal, bytes) == 0 || fail(error, errno, true, path);
}
- (BOOL)createSymbolicLinkAtURL:(NSURL *)url withDestinationURL:(NSURL *)to error:(NSError **)error {
    NSString *path = path_of(url, true, error);
    /* a relative URL is a relative link */
    NSString *goal = path && path_of(to, true, error) ? [to baseURL] ? [to relativePath] : [to path] : nil;
    return goal && [self createSymbolicLinkAtPath:path withDestinationPath:goal error:error];
}
- (NSString *)destinationOfSymbolicLinkAtPath:(NSString *)path error:(NSError **)error {
    BYTES(bytes, path)
    char target[PATH_MAX];
    ssize_t length = readlink(bytes, target, sizeof target - 1);
    if (length < 0) {
        fail(error, errno, false, path);
        return nil;
    }
    target[length] = 0;
    return string(target);
}

/* ---- Trees */

static BOOL two(NSFileManager *self, TqDeed deed, NSString *from, NSString *to, NSError **error) {
    BYTES(source, from)
    struct stat found;
    Work work = {self, [self delegate], deed, error};
    if (deed != TqMove && lstat(source, &found))
        return fail(error, errno, false, from);
    if (!ask(&work, from, to))
        return YES;
    if (deed == TqMove)
        return move_tree(&work, from, to);
    if (is_inside(to, source)) /* a Mac goes on until the path is too long */
        return goes_on(&work, ENAMETOOLONG, true, to, from, to);
    return copy_tree(&work, from, to);
}
- (BOOL)copyItemAtPath:(NSString *)from toPath:(NSString *)to error:(NSError **)error { return two(self, TqCopy, from, to, error); }
- (BOOL)moveItemAtPath:(NSString *)from toPath:(NSString *)to error:(NSError **)error { return two(self, TqMove, from, to, error); }
- (BOOL)linkItemAtPath:(NSString *)from toPath:(NSString *)to error:(NSError **)error { return two(self, TqLink, from, to, error); }
- (BOOL)removeItemAtPath:(NSString *)path error:(NSError **)error {
    Work work = {self, [self delegate], TqRemove, error};
    return remove_tree(&work, path);
}
static BOOL two_urls(NSFileManager *self, TqDeed deed, NSURL *from, NSURL *to, NSError **error) {
    NSString *a = path_of(from, false, error), *b = a ? path_of(to, true, error) : nil;
    return b && two(self, deed, a, b, error);
}
- (BOOL)copyItemAtURL:(NSURL *)from toURL:(NSURL *)to error:(NSError **)error { return two_urls(self, TqCopy, from, to, error); }
- (BOOL)moveItemAtURL:(NSURL *)from toURL:(NSURL *)to error:(NSError **)error { return two_urls(self, TqMove, from, to, error); }
- (BOOL)linkItemAtURL:(NSURL *)from toURL:(NSURL *)to error:(NSError **)error { return two_urls(self, TqLink, from, to, error); }
- (BOOL)removeItemAtURL:(NSURL *)url error:(NSError **)error {
    NSString *path = path_of(url, true, error);
    return path && [self removeItemAtPath:path error:error];
}

- (BOOL)trashItemAtURL:(NSURL *)url resultingItemURL:(NSURL **)result error:(NSError **)error {
    NSString *path = path_of(url, true, error);
    if (!path)
        return NO;
    /* the folder may be reached by links, but the thing itself is not followed */
    BYTES(folder, [path stringByDeletingLastPathComponent])
    BYTES(name, [path lastPathComponent])
    char whole_path[PATH_MAX], place[PATH_MAX], note[PATH_MAX];
    struct stat found;
    if (!realpath(folder, whole_path))
        return fail(error, errno, true, path);
    if (strlen(whole_path) + strlen(name) + 2 > sizeof whole_path)
        return fail(error, ENAMETOOLONG, true, path);
    if (strcmp(whole_path, "/"))
        strcat(whole_path, "/");
    strcat(whole_path, name);
    if (!strcmp(name, "/"))
        return fail(error, EPERM, true, path);
    if (lstat(whole_path, &found))
        return fail(error, errno, true, path);
    CFStringRef home = TqHomeFolderCopy();
    BYTES(own, (NSString *)home)
    CFRelease(home);
    if (is_inside([string(own) stringByAppendingPathComponent:@"x"], whole_path)) /* the home, and what holds it, stay */
        return fail(error, EPERM, true, path);
    int number = TqTrashClaim(whole_path, place, note);
    if (number)
        return fail(error, number, true, path);
    Work work = {.manager = self, .deed = TqMove, .error = error};
    if (!move_tree(&work, string(whole_path), string(place))) {
        if (*note)
            unlink(note);
        return NO;
    }
    if (result)
        *result = [NSURL fileURLWithPath:string(place) isDirectory:S_ISDIR(found.st_mode)];
    return YES;
}

- (BOOL)replaceItemAtURL:(NSURL *)original
           withItemAtURL:(NSURL *)new
          backupItemName:(NSString *)backup
                 options:(NSFileManagerItemReplacementOptions)options
        resultingItemURL:(NSURL **)result
                   error:(NSError **)error {
    NSString *old_path = path_of(original, true, error), *new_path = old_path ? path_of(new, true, error) : nil;
    if (!new_path)
        return NO;
    BYTES(old_bytes, old_path)
    BYTES(new_bytes, new_path)
    struct stat was, is;
    if (lstat(new_bytes, &is))
        return fail(error, errno, true, new_path);
    bool exists = lstat(old_bytes, &was) == 0;
    NSString *name = backup ? backup : [NSString stringWithFormat:@".tiqsi-%d-%@", getpid(), [old_path lastPathComponent]];
    NSString *kept = join([old_path stringByDeletingLastPathComponent], name);
    BYTES(backup_bytes, kept)
    Work moving = {.manager = self, .deed = TqMove, .error = error}, removing = {.manager = self, .deed = TqRemove};
    if (exists) {
        if (!(options & NSFileManagerItemReplacementUsingNewMetadataOnly)) {
            chmod(new_bytes, was.st_mode & 07777);
            copy_extended_attributes(old_bytes, new_bytes);
        }
        /* of a plain file there is always one, the old or the new */
        bool linked = S_ISREG(was.st_mode) && S_ISREG(is.st_mode) && was.st_dev == is.st_dev && link(old_bytes, backup_bytes) == 0;
        if (linked ? rename(new_bytes, old_bytes) : rename(old_bytes, backup_bytes)) {
            int number = errno;
            if (linked)
                unlink(backup_bytes);
            return fail(error, number, true, old_path);
        }
        if (!linked && !move_tree(&moving, new_path, old_path)) {
            rename(backup_bytes, old_bytes);
            return NO;
        }
        if (!backup || !(options & NSFileManagerItemReplacementWithoutDeletingBackupItem))
            remove_tree(&removing, kept);
    } else if (!move_tree(&moving, new_path, old_path)) {
        return NO;
    }
    if (result)
        *result = [NSURL fileURLWithPath:old_path isDirectory:S_ISDIR(is.st_mode)];
    return YES;
}

/* ---- Questions */

- (BOOL)fileExistsAtPath:(NSString *)path isDirectory:(BOOL *)folder {
    BYTES(bytes, path)
    struct stat found;
    if (stat(bytes, &found))
        return NO;
    if (folder)
        *folder = S_ISDIR(found.st_mode);
    return YES;
}
- (BOOL)fileExistsAtPath:(NSString *)path { return [self fileExistsAtPath:path isDirectory:NULL]; }
static BOOL may(NSString *path, int how) {
    BYTES(bytes, path)
    return access(bytes, how) == 0;
}
- (BOOL)isReadableFileAtPath:(NSString *)path { return may(path, R_OK); }
- (BOOL)isWritableFileAtPath:(NSString *)path { return may(path, W_OK); }
- (BOOL)isExecutableFileAtPath:(NSString *)path { return may(path, X_OK); }
- (BOOL)isDeletableFileAtPath:(NSString *)path {
    BYTES(bytes, path)
    BYTES(above, [path stringByDeletingLastPathComponent])
    struct stat own, folder;
    const char *in = *above ? above : ".";
    if (access(in, W_OK | X_OK))
        return NO;
    if (lstat(bytes, &own) || stat(in, &folder))
        return *bytes != 0;
    return !(folder.st_mode & S_ISVTX) || own.st_uid == geteuid() || folder.st_uid == geteuid() || geteuid() == 0;
}
static BOOL equal_trees(const char *a, const char *b) {
    struct stat first, second;
    if (lstat(a, &first) || lstat(b, &second) || (first.st_mode & S_IFMT) != (second.st_mode & S_IFMT))
        return NO;
    if (first.st_dev == second.st_dev && first.st_ino == second.st_ino)
        return YES;
    char one[PATH_MAX], other[PATH_MAX];
    if (S_ISLNK(first.st_mode)) {
        ssize_t length = readlink(a, one, sizeof one);
        return length >= 0 && readlink(b, other, sizeof other) == length && !memcmp(one, other, (size_t)length);
    }
    if (S_ISREG(first.st_mode)) {
        if (first.st_size != second.st_size)
            return NO;
        FILE *left = fopen(a, "re"), *right = fopen(b, "re");
        BOOL same = left && right;
        for (size_t count = 1; same && count;) {
            count = fread(one, 1, sizeof one, left);
            same = fread(other, 1, sizeof other, right) == count && !memcmp(one, other, count);
        }
        if (left)
            fclose(left);
        if (right)
            fclose(right);
        return same;
    }
    if (!S_ISDIR(first.st_mode))
        return first.st_rdev == second.st_rdev;
    NSArray *names = names_in(a);
    if (!names || ![[NSSet setWithArray:names] isEqual:[NSSet setWithArray:names_in(b)]])
        return NO;
    for (NSString *name in names) {
        @autoreleasepool {
            BYTES(bytes, name)
            if (snprintf(one, sizeof one, "%s/%s", a, bytes) >= (int)sizeof one || snprintf(other, sizeof other, "%s/%s", b, bytes) >= (int)sizeof other ||
                !equal_trees(one, other))
                return NO;
        }
    }
    return YES;
}
- (BOOL)contentsEqualAtPath:(NSString *)a andPath:(NSString *)b {
    BYTES(first, a)
    BYTES(second, b)
    return equal_trees(first, second);
}

- (NSString *)currentDirectoryPath {
    char bytes[PATH_MAX];
    return getcwd(bytes, sizeof bytes) ? string(bytes) : @"";
}
- (BOOL)changeCurrentDirectoryPath:(NSString *)path {
    BYTES(bytes, path)
    return chdir(bytes) == 0;
}
- (NSString *)displayNameAtPath:(NSString *)path {
    id name = nil;
    [url_of(path) getResourceValue:&name forKey:NSURLLocalizedNameKey error:NULL];
    return name ? name : [path lastPathComponent];
}
- (NSArray *)componentsToDisplayForPath:(NSString *)path {
    if (![self fileExistsAtPath:path])
        return nil;
    NSMutableArray *result = [NSMutableArray array];
    NSString *whole_path = @"";
    for (NSString *part in [[path stringByStandardizingPath] pathComponents]) {
        whole_path = join(whole_path, part);
        [result addObject:[self displayNameAtPath:whole_path]];
    }
    return result;
}
- (const char *)fileSystemRepresentationWithPath:(NSString *)path {
    if (!path)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: nil path argument", object_getClassName(self), sel_getName(_cmd));
    return [path fileSystemRepresentation];
}
- (NSString *)stringWithFileSystemRepresentation:(const char *)bytes length:(NSUInteger)length {
    return [[[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding] autorelease];
}

/* ---- Contents */

- (NSData *)contentsAtPath:(NSString *)path { return [NSData dataWithContentsOfFile:path]; }
- (BOOL)createFileAtPath:(NSString *)path contents:(NSData *)data attributes:(NSDictionary *)attributes {
    BYTES(bytes, path)
    if (!*bytes || TqFileWrite(bytes, [data bytes], [data length], TqWriteInPlace))
        return NO;
    return !attributes || set_attributes(bytes, attributes) == 0;
}

- (NSURL *)containerURLForSecurityApplicationGroupIdentifier:(NSString *)group {
    NSURL *library = [[self URLsForDirectory:NSLibraryDirectory inDomains:NSUserDomainMask] firstObject];
    return [group length] ? [[library URLByAppendingPathComponent:@"Group Containers" isDirectory:YES] URLByAppendingPathComponent:group isDirectory:YES]
                          : nil;
}
@end

@implementation NSFileManager (NSUbiquity)
static BOOL no_cloud(NSURL *url, NSError **error) {
    if (error)
        *error = [(NSError *)TqCocoaErrorCreate(NSFeatureUnsupportedError, NULL, (CFURLRef)url) autorelease];
    return NO;
}
- (BOOL)isUbiquitousItemAtURL:(NSURL *)url {
    (void)url;
    return NO;
}
- (BOOL)setUbiquitous:(BOOL)on itemAtURL:(NSURL *)url destinationURL:(NSURL *)to error:(NSError **)error {
    (void)on, (void)to;
    return no_cloud(url, error);
}
- (BOOL)startDownloadingUbiquitousItemAtURL:(NSURL *)url error:(NSError **)error { return no_cloud(url, error); }
- (BOOL)evictUbiquitousItemAtURL:(NSURL *)url error:(NSError **)error { return no_cloud(url, error); }
- (NSURL *)URLForUbiquityContainerIdentifier:(NSString *)identifier {
    (void)identifier;
    return nil;
}
- (id<NSObject, NSCopying>)ubiquityIdentityToken { return nil; }
@end

@implementation NSFileManager (NSUserInformation)
- (NSURL *)homeDirectoryForCurrentUser { return [NSURL fileURLWithPath:NSHomeDirectory() isDirectory:YES]; }
- (NSURL *)temporaryDirectory { return [NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES]; }
- (NSURL *)homeDirectoryForUser:(NSString *)name {
    NSString *path = NSHomeDirectoryForUser(name);
    return path ? [NSURL fileURLWithPath:path isDirectory:YES] : nil;
}
@end

@implementation NSFileManager (TqOld)
- (NSDictionary *)fileAttributesAtPath:(NSString *)path traverseLink:(BOOL)follows {
    BYTES(bytes, path)
    struct stat found;
    return (follows ? stat(bytes, &found) : lstat(bytes, &found)) ? nil : attributes_of(bytes, &found);
}
- (BOOL)changeFileAttributes:(NSDictionary *)attributes atPath:(NSString *)path {
    return [self setAttributes:attributes ofItemAtPath:path error:NULL];
}
- (NSArray *)directoryContentsAtPath:(NSString *)path { return [self contentsOfDirectoryAtPath:path error:NULL]; }
- (NSDictionary *)fileSystemAttributesAtPath:(NSString *)path { return [self attributesOfFileSystemForPath:path error:NULL]; }
- (NSString *)pathContentOfSymbolicLinkAtPath:(NSString *)path { return [self destinationOfSymbolicLinkAtPath:path error:NULL]; }
- (BOOL)createSymbolicLinkAtPath:(NSString *)path pathContent:(NSString *)to {
    return [self createSymbolicLinkAtPath:path withDestinationPath:to error:NULL];
}
- (BOOL)createDirectoryAtPath:(NSString *)path attributes:(NSDictionary *)attributes {
    return [self createDirectoryAtPath:path withIntermediateDirectories:NO attributes:attributes error:NULL];
}
@end

@implementation NSDictionary (NSFileAttributes)
- (unsigned long long)fileSize { return [[self objectForKey:NSFileSize] unsignedLongLongValue]; }
- (NSDate *)fileModificationDate { return [self objectForKey:NSFileModificationDate]; }
- (NSString *)fileType { return [self objectForKey:NSFileType]; }
- (NSUInteger)filePosixPermissions { return [[self objectForKey:NSFilePosixPermissions] unsignedLongValue]; }
- (NSString *)fileOwnerAccountName { return [self objectForKey:NSFileOwnerAccountName]; }
- (NSString *)fileGroupOwnerAccountName { return [self objectForKey:NSFileGroupOwnerAccountName]; }
- (NSInteger)fileSystemNumber { return [[self objectForKey:NSFileSystemNumber] integerValue]; }
- (NSUInteger)fileSystemFileNumber { return [[self objectForKey:NSFileSystemFileNumber] unsignedLongValue]; }
- (BOOL)fileExtensionHidden { return [[self objectForKey:NSFileExtensionHidden] boolValue]; }
- (OSType)fileHFSCreatorCode { return [[self objectForKey:NSFileHFSCreatorCode] unsignedIntValue]; }
- (OSType)fileHFSTypeCode { return [[self objectForKey:NSFileHFSTypeCode] unsignedIntValue]; }
- (BOOL)fileIsImmutable { return [[self objectForKey:NSFileImmutable] boolValue]; }
- (BOOL)fileIsAppendOnly { return [[self objectForKey:NSFileAppendOnly] boolValue]; }
- (NSDate *)fileCreationDate { return [self objectForKey:NSFileCreationDate]; }
- (NSNumber *)fileOwnerAccountID { return [self objectForKey:NSFileOwnerAccountID]; }
- (NSNumber *)fileGroupOwnerAccountID { return [self objectForKey:NSFileGroupOwnerAccountID]; }
@end

NSString *NSFileTypeForHFSTypeCode(OSType code) {
    if (!code)
        return @"''";
    UniChar letters[6] = {'\''};
    char bytes[4] = {(char)(code >> 24), (char)(code >> 16), (char)(code >> 8), (char)code};
    CFStringRef text = CFStringCreateWithBytes(NULL, (const UInt8 *)bytes, 4, kCFStringEncodingMacRoman, false);
    CFStringGetCharacters(text, CFRangeMake(0, 4), letters + 1);
    CFRelease(text);
    letters[5] = '\'';
    return [NSString stringWithCharacters:letters length:6];
}
OSType NSHFSTypeCodeFromFileType(NSString *type) {
    UInt8 bytes[4];
    if ([type length] != 6 || ![type hasPrefix:@"'"] || ![type hasSuffix:@"'"] ||
        CFStringGetBytes((CFStringRef)type, CFRangeMake(1, 4), kCFStringEncodingMacRoman, 0, false, bytes, 4, NULL) != 4)
        return 0;
    return (OSType)bytes[0] << 24 | (OSType)bytes[1] << 16 | (OSType)bytes[2] << 8 | bytes[3];
}
NSString *NSHFSTypeOfFile(NSString *path) {
    NSDictionary *known = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
    return known ? NSFileTypeForHFSTypeCode([known fileHFSTypeCode]) : nil;
}
