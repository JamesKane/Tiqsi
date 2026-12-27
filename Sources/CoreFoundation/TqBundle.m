/* SPDX-License-Identifier: BSD-2-Clause */
/* The record of a bundle (docs/lld/bundles.md). */
#import <Foundation/FoundationErrors.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSData.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSError.h>
#import <Foundation/NSNull.h>
#import <Foundation/NSPathUtilities.h>
#import <Foundation/NSString.h>
#import <Foundation/NSURL.h>
#import <Foundation/NSValue.h>

#include <dirent.h>
#include <dlfcn.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#ifdef __APPLE__
#include <mach-o/dyld.h>
#include <mach-o/getsect.h>
#include <mach-o/ldsyms.h>
#include <sys/attr.h>
#endif

#include "TqBundle.h"
#include "TqText.h"
#include "TqFiles.h"
#include "TqPropertyList.h"
#include "TqRuntime.h"
#include "TqSystem.h"

#ifdef __APPLE__
#define EXECUTABLES @"MacOS"
#elif defined(__FreeBSD__)
#define EXECUTABLES @"FreeBSD"
#else
#define EXECUTABLES @"Linux"
#endif

struct TqBundle {
    struct TqBundle *next;
    char *real; /* the path without links, which is its key */
    NSString *path;
    NSURL *url;
    TqLayout layout;
    bool is_main;
    int shares;      /* under the lock, as the next three */
    id objects[2];   /* weak */
    void *handle;
    bool was_loaded; /* a share is held for good */
    _Atomic(CFDictionaryRef) info, local_info;
    pthread_mutex_t tables_lock;
    NSMutableDictionary *tables; /* of strings, by the path of the file; NSNull for none */
};

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static TqBundle *bundles;
void (*TqBundleDidLoad)(TqBundle *bundle);

/* ---- Files */

static bool folder_exists(NSString *path) {
    char bytes[PATH_MAX];
    struct stat file;
    return TqFilePath((CFStringRef)path, bytes) && stat(bytes, &file) == 0 && S_ISDIR(file.st_mode);
}
/* A file or a folder of exactly this name (§4). */
static bool exists(NSString *path) {
    char bytes[PATH_MAX];
    struct stat file;
    if (!TqFilePath((CFStringRef)path, bytes) || stat(bytes, &file))
        return false;
#ifdef __APPLE__
    struct {
        uint32_t length;
        attrreference_t name;
        char room[1024];
    } __attribute__((aligned(4), packed)) found;
    struct attrlist list = {.bitmapcount = ATTR_BIT_MAP_COUNT, .commonattr = ATTR_CMN_NAME};
    if (getattrlist(bytes, &list, &found, sizeof found, FSOPT_NOFOLLOW) == 0) {
        const char *slash = strrchr(bytes, '/'), *name = (const char *)&found.name + found.name.attr_dataoffset;
        /* names that differ in more than their case are one name in two forms of Unicode */
        return !strcasecmp(slash ? slash + 1 : bytes, name) ? !strcmp(slash ? slash + 1 : bytes, name) : true;
    }
#endif
    return true;
}
static bool code_exists(NSString *path) {
    char bytes[PATH_MAX];
    struct stat file;
    if (!TqFilePath((CFStringRef)path, bytes))
        return false;
    if (stat(bytes, &file) == 0)
        return S_ISREG(file.st_mode);
#ifdef __APPLE__
    return _dyld_shared_cache_contains_path(bytes); /* the libraries of a Mac are nowhere else */
#else
    return false;
#endif
}
static NSArray *names_in(NSString *path) {
    char bytes[PATH_MAX];
    DIR *folder = TqFilePath((CFStringRef)path, bytes) ? opendir(bytes) : NULL;
    if (!folder)
        return nil;
    NSMutableArray *names = [NSMutableArray array];
    for (struct dirent *each; (each = readdir(folder));) {
        NSString *name = each->d_name[0] == '.' ? nil : [NSString stringWithUTF8String:each->d_name];
        if (name)
            [names addObject:name];
    }
    closedir(folder);
    return [names sortedArrayUsingSelector:@selector(compare:)];
}
static id list_at(NSString *path) {
    char bytes[PATH_MAX];
    CFDataRef data = TqFilePath((CFStringRef)path, bytes) ? TqFileCopyData(bytes) : NULL;
    id list = data ? [TqListRead((NSData *)data, kCFPropertyListImmutable, NULL, NULL) autorelease] : nil;
    if (data)
        CFRelease(data);
    return [list isKindOfClass:[NSDictionary class]] ? list : nil;
}

/* ---- The table (§1) */

static TqLayout layout_of(NSString *path) {
    if (folder_exists([path stringByAppendingPathComponent:@"Contents"]))
        return TqLayoutNew;
    return folder_exists([path stringByAppendingPathComponent:@"Resources"]) ? TqLayoutOld : TqLayoutFlat;
}

static TqBundle *open_folder(NSString *path, bool is_main) {
    char bytes[PATH_MAX], real[PATH_MAX];
    struct stat file;
    if (![path length] || !TqFilePath((CFStringRef)path, bytes) || !realpath(bytes, real) || stat(real, &file) || !S_ISDIR(file.st_mode))
        return NULL;
    pthread_mutex_lock(&lock);
    TqBundle *found = bundles;
    while (found && strcmp(found->real, real))
        found = found->next;
    if (found)
        found->shares++;
    pthread_mutex_unlock(&lock);
    if (found)
        return found;

    TqBundle *new = calloc(1, sizeof *new);
    if (!new)
        TqFail("no memory for a bundle");
    new->real = strdup(real);
    new->url = [[[NSURL fileURLWithPath:path isDirectory:YES] absoluteURL] retain];
    new->path = [[new->url path] copy];
    new->layout = layout_of(path);
    new->shares = 1;
    new->is_main = is_main;
    pthread_mutex_init(&new->tables_lock, NULL);

    pthread_mutex_lock(&lock);
    for (found = bundles; found && strcmp(found->real, real);)
        found = found->next;
    if (found) {
        found->shares++;
    } else {
        new->next = bundles;
        bundles = new;
    }
    pthread_mutex_unlock(&lock);
    if (!found)
        return new;
    [new->path release];
    [new->url release];
    free(new->real);
    free(new);
    return found;
}
TqBundle *TqBundleOpen(NSString *path) {
    @autoreleasepool {
        return open_folder(path, false);
    }
}
void TqBundleClose(TqBundle *bundle) {
    if (!bundle)
        return;
    pthread_mutex_lock(&lock);
    bool last = --bundle->shares == 0;
    if (last) {
        TqBundle **at = &bundles;
        while (*at != bundle)
            at = &(*at)->next;
        *at = bundle->next;
    }
    pthread_mutex_unlock(&lock);
    if (!last)
        return;
    objc_destroyWeak(&bundle->objects[0]);
    objc_destroyWeak(&bundle->objects[1]);
    if (bundle->info)
        CFRelease(bundle->info);
    if (bundle->local_info)
        CFRelease(bundle->local_info);
    [bundle->tables release];
    [bundle->path release];
    [bundle->url release];
    pthread_mutex_destroy(&bundle->tables_lock);
    free(bundle->real);
    free(bundle);
}
id TqBundleClaim(TqBundle *bundle, TqBundleObject kind, id fresh) {
    pthread_mutex_lock(&lock);
    id object = objc_loadWeakRetained(&bundle->objects[kind]);
    if (object)
        bundle->shares--; /* the object has one */
    else
        objc_storeWeak(&bundle->objects[kind], object = [fresh retain]);
    pthread_mutex_unlock(&lock);
    return object;
}

/* ---- Folders and files of a bundle (§2) */

static bool is_executables_folder(NSString *name) {
    return [name isEqualToString:EXECUTABLES] || [name isEqualToString:@"MacOS"];
}
/* The folder of the bundle that has its executable at this path, if there is such a bundle. */
static NSString *folder_for_executable(NSString *path) {
    NSString *folder = [path stringByDeletingLastPathComponent], *above = [folder stringByDeletingLastPathComponent];
    if (is_executables_folder([folder lastPathComponent]) && [[above lastPathComponent] isEqualToString:@"Contents"])
        return [above stringByDeletingLastPathComponent];
    if ([[above lastPathComponent] isEqualToString:@"Versions"])
        return [above stringByDeletingLastPathComponent];
    return folder;
}

TqBundle *TqBundleOpenMain(void) {
    static _Atomic(TqBundle *) main;
    TqBundle *known = main, *none = NULL;
    if (!known) {
        @autoreleasepool {
            NSString *path = [(id)TqExecutablePathCopy() autorelease];
            known = open_folder(path ? folder_for_executable(path) : @"/", true);
            if (!known)
                known = open_folder(@"/", true);
        }
        known->is_main = true;
        if (!atomic_compare_exchange_strong(&main, &none, known)) {
            TqBundleClose(known);
            known = none;
        }
    }
    pthread_mutex_lock(&lock);
    known->shares++;
    pthread_mutex_unlock(&lock);
    return known;
}

NSString *TqBundlePath(TqBundle *bundle) { return bundle->path; }
NSURL *TqBundleURL(TqBundle *bundle) { return bundle->url; }

NSURL *TqBundlePlace(TqBundle *bundle, TqPlace place) {
    static NSString *const names[] = {
        [TqSupport] = @"", [TqResources] = @"Resources", [TqExecutables] = EXECUTABLES,     [TqFrameworks] = @"Frameworks",
        [TqSharedFrameworks] = @"SharedFrameworks",      [TqSharedSupport] = @"SharedSupport", [TqPlugIns] = @"PlugIns",
    };
    NSString *name = names[place];
    if (bundle->layout == TqLayoutNew)
        name = [@"Contents" stringByAppendingPathComponent:name];
    else if (place == TqExecutables || (place == TqResources && bundle->layout == TqLayoutFlat))
        name = @"";
    else if (place == TqSupport && bundle->layout == TqLayoutOld)
        name = @"Resources";
    return [name length] ? [NSURL fileURLWithPath:name isDirectory:YES relativeToURL:bundle->url] : bundle->url;
}
NSString *TqBundleReceipt(TqBundle *bundle) { return bundle->layout == TqLayoutNew ? @"Contents/_MASReceipt/receipt" : nil; }

static NSString *place_path(TqBundle *bundle, TqPlace place) { return [TqBundlePlace(bundle, place) path]; }

NSString *TqBundleExecutable(TqBundle *bundle) {
    if (bundle->is_main)
        return [(id)TqExecutablePathCopy() autorelease];
    NSString *name = [TqBundleInfo(bundle) objectForKey:(id)kCFBundleExecutableKey];
    if (![name isKindOfClass:[NSString class]] || ![name length])
        name = [[bundle->path lastPathComponent] stringByDeletingPathExtension];
    return TqBundleAuxiliary(bundle, name);
}
NSString *TqBundleAuxiliary(TqBundle *bundle, NSString *name) {
    if (![name length])
        return nil;
    NSString *path = [place_path(bundle, TqExecutables) stringByAppendingPathComponent:name];
    return code_exists(path) ? path : nil;
}

/* ---- The dictionary */

uint32_t TqVersionNumber(NSString *text) {
    char bytes[32];
    if (![text isKindOfClass:[NSString class]] || !CFStringGetCString((CFStringRef)text, bytes, sizeof bytes, kCFStringEncodingASCII))
        return 0;
    unsigned parts[3] = {0, 0, 0}, stage = 0x80, build = 0;
    char *at = bytes;
    for (int i = 0; i < 3; i++) {
        char *end;
        if (*at < '0' || *at > '9')
            return 0;
        unsigned long value = strtoul(at, &end, 10);
        if (value > (i ? 9 : 99))
            return 0;
        parts[i] = (unsigned)value;
        at = end;
        if (*at != '.')
            break;
        if (i < 2)
            at++;
    }
    if (*at) {
        stage = *at == 'd' ? 0x20 : *at == 'a' ? 0x40 : *at == 'b' ? 0x60 : 0;
        char *end = at;
        unsigned long value = at[1] >= '0' && at[1] <= '9' ? strtoul(at + 1, &end, 10) : 256;
        if (!stage || value > 255 || *end)
            return 0;
        build = (unsigned)value;
    }
    return (parts[0] / 10 << 4 | parts[0] % 10) << 24 | parts[1] << 20 | parts[2] << 16 | stage << 8 | build;
}

/* What was made first stays. */
static NSDictionary *keep(_Atomic(CFDictionaryRef) *place, NSDictionary *made) {
    CFDictionaryRef none = NULL, new = (CFDictionaryRef)[made copy];
    if (atomic_compare_exchange_strong(place, &none, new))
        return (NSDictionary *)new;
    CFRelease(new);
    return (NSDictionary *)none;
}

NSDictionary *TqBundleInfo(TqBundle *bundle) {
    if (bundle->info)
        return (NSDictionary *)bundle->info;
    @autoreleasepool {
        NSDictionary *read = list_at([place_path(bundle, TqSupport) stringByAppendingPathComponent:@"Info.plist"]);
#ifdef __APPLE__
        if (!read && bundle->is_main) {
            const struct mach_header *head = _dyld_get_image_header(0);
            unsigned long length = 0;
            const uint8_t *bytes = head ? getsectiondata((const struct mach_header_64 *)head, "__TEXT", "__info_plist", &length) : NULL;
            NSData *data = bytes ? [NSData dataWithBytes:bytes length:length] : nil;
            id list = data ? [TqListRead(data, kCFPropertyListImmutable, NULL, NULL) autorelease] : nil;
            read = [list isKindOfClass:[NSDictionary class]] ? list : nil;
        }
#endif
        NSMutableDictionary *info = [NSMutableDictionary dictionary];
        if (read)
            [info addEntriesFromDictionary:read];
        id version = [info objectForKey:(id)kCFBundleVersionKey];
        if (version)
            [info setObject:[NSNumber numberWithUnsignedInt:TqVersionNumber(version)] forKey:@"CFBundleNumericVersion"];
        return keep(&bundle->info, info);
    }
}

/* ---- Languages (§3) */

NSArray *TqBundleLocalizations(TqBundle *bundle) {
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *name in names_in(place_path(bundle, TqResources)))
        if ([[name pathExtension] isEqualToString:@"lproj"])
            [result addObject:[name stringByDeletingPathExtension]];
    id more = [TqBundleInfo(bundle) objectForKey:(id)kCFBundleLocalizationsKey];
    if ([more isKindOfClass:[NSArray class]])
        for (id name in more)
            if ([name isKindOfClass:[NSString class]] && ![result containsObject:name])
                [result addObject:name];
    id own = [TqBundleInfo(bundle) objectForKey:(id)kCFBundleDevelopmentRegionKey];
    if (![result count] && [own isKindOfClass:[NSString class]])
        [result addObject:own];
    return result;
}
NSArray *TqBundleLanguages(TqBundle *bundle) {
    NSString *own = [TqBundleInfo(bundle) objectForKey:(id)kCFBundleDevelopmentRegionKey];
    if (![own isKindOfClass:[NSString class]])
        own = nil;
    NSMutableArray *existing = [[TqBundleLocalizations(bundle) mutableCopy] autorelease];
    [existing removeObject:@"Base"];
    if (![existing count])
        return [NSArray arrayWithObject:own ? own : @"en"];
    NSArray *preferred = [(id)TqLanguagesCopyPreferred() autorelease];
    return [(id)TqLanguagesMatch((CFArrayRef)existing, (CFArrayRef)preferred, (CFStringRef)own) autorelease];
}

/* ---- Resources (§4) */

static NSArray *resource_folders(TqBundle *bundle, NSString *within, NSString *language) {
    NSString *top = place_path(bundle, TqResources);
    NSMutableArray *result = [NSMutableArray arrayWithObject:top];
    NSArray *languages = language ? [NSArray arrayWithObject:language] : [TqBundleLanguages(bundle) arrayByAddingObject:@"Base"];
    for (NSString *each in languages)
        [result addObject:[top stringByAppendingPathComponent:[each stringByAppendingString:@".lproj"]]];
    if ([within length])
        for (NSUInteger i = 0; i < [result count]; i++)
            [result replaceObjectAtIndex:i withObject:[[result objectAtIndex:i] stringByAppendingPathComponent:within]];
    return result;
}

NSArray *TqBundleFind(TqBundle *bundle, NSString *name, NSString *extension, NSString *within, NSString *language, bool first) {
    if ([extension hasPrefix:@"."])
        extension = [extension substringFromIndex:1];
    if (![extension length])
        extension = nil;
    NSMutableArray *result = [NSMutableArray array];
    if (first && ![name length] && !extension)
        return result;
    NSString *file = extension ? [NSString stringWithFormat:@"%@.%@", name, extension] : name;
    NSString *ending = [@"." stringByAppendingString:extension ? extension : @""];
    for (NSString *folder in resource_folders(bundle, within, language)) {
        if ([name length]) {
            NSString *path = [folder stringByAppendingPathComponent:file];
            if (exists(path))
                [result addObject:path];
        } else {
            for (NSString *each in names_in(folder))
                if (!extension || [each hasSuffix:ending])
                    [result addObject:[folder stringByAppendingPathComponent:each]];
        }
        if (first && [result count])
            break;
    }
    return result;
}

static NSDictionary *table_at(TqBundle *bundle, NSString *path) {
    pthread_mutex_lock(&bundle->tables_lock);
    id table = [[[bundle->tables objectForKey:path] retain] autorelease];
    pthread_mutex_unlock(&bundle->tables_lock);
    if (!table) {
        table = list_at(path);
        if (!table)
            table = [NSNull null];
        pthread_mutex_lock(&bundle->tables_lock);
        if (!bundle->tables)
            bundle->tables = [[NSMutableDictionary alloc] init];
        [bundle->tables setObject:table forKey:path];
        pthread_mutex_unlock(&bundle->tables_lock);
    }
    return table == [NSNull null] ? nil : table;
}
NSString *TqBundleString(TqBundle *bundle, NSString *key, NSString *value, NSString *table) {
    NSString *file = [[table length] ? table : @"Localizable" stringByAppendingString:@".strings"];
    if (key)
        for (NSString *folder in resource_folders(bundle, nil, nil)) {
            /* A file of words that follow numbers goes before the strings beside it. */
            NSDictionary *rules = table_at(bundle, [folder stringByAppendingPathComponent:[file stringByAppendingString:@"dict"]]);
            id entry = [rules objectForKey:key];
            if ([entry isKindOfClass:[NSString class]])
                return entry;
            if (entry && ![entry isKindOfClass:[NSDictionary class]])
                TqRaise(TqInvalidArgument, "an entry of a .stringsdict is neither a text nor a dictionary");
            if (entry)
                return [(id)TqCreatePluralFormat((CFDictionaryRef)entry) autorelease];
            NSDictionary *strings = table_at(bundle, [folder stringByAppendingPathComponent:file]);
            id found = [strings objectForKey:key];
            if ([found isKindOfClass:[NSString class]])
                return found;
            if (strings)
                break; /* the first table decides */
        }
    return [value length] ? value : key ? key : value ? value : @"";
}
NSDictionary *TqBundleLocalInfo(TqBundle *bundle) {
    if (bundle->local_info)
        return (NSDictionary *)bundle->local_info;
    @autoreleasepool {
        for (NSString *folder in resource_folders(bundle, nil, nil)) {
            NSDictionary *found = list_at([folder stringByAppendingPathComponent:@"InfoPlist.strings"]);
            if (found)
                return keep(&bundle->local_info, found);
        }
        return nil;
    }
}

/* ---- Code (§5) */

static bool code_bytes(TqBundle *bundle, char bytes[PATH_MAX]) {
    return TqFilePath((CFStringRef)TqBundleExecutable(bundle), bytes);
}
static bool fail(NSError **error, TqBundle *bundle, NSInteger code, NSString *path, NSString *reason) {
    if (!error)
        return false;
    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    [info setObject:bundle->path forKey:@"NSBundlePath"];
    if (path)
        [info setObject:path forKey:NSFilePathErrorKey];
    [info setObject:[NSString stringWithFormat:@"The bundle “%@” cannot be loaded.", [bundle->path lastPathComponent]] forKey:NSLocalizedDescriptionKey];
    [info setObject:reason forKey:NSLocalizedFailureReasonErrorKey];
    *error = [NSError errorWithDomain:NSCocoaErrorDomain code:code userInfo:info];
    return false;
}

bool TqBundleIsLoaded(TqBundle *bundle) {
    char path[PATH_MAX];
    return bundle->is_main || bundle->handle || (code_bytes(bundle, path) && TqImageIsLoaded(path));
}
bool TqBundleCheck(TqBundle *bundle, NSError **error) {
    char bytes[PATH_MAX];
    if (bundle->is_main || bundle->handle)
        return true;
    if (!code_bytes(bundle, bytes))
        return fail(error, bundle, NSFileNoSuchFileError, nil, @"It has no executable.");
    if (TqImageIsLoaded(bytes))
        return true;
    NSString *path = TqBundleExecutable(bundle);
    int32_t list[16];
    int count = TqImageArchitectures(bytes, list, 16);
    if (count < 0)
        return fail(error, bundle, NSExecutableLoadError, path, @"Its executable is no file of code.");
    for (int i = 0; i < count; i++)
        if (list[i] == TqOwnArchitecture())
            return true;
    return fail(error, bundle, NSExecutableArchitectureMismatchError, path, @"Its executable is for other processors.");
}
bool TqBundleLoad(TqBundle *bundle, NSError **error) {
    if (bundle->is_main || bundle->handle)
        return true;
    char bytes[PATH_MAX];
    if (!TqBundleCheck(bundle, error))
        return false;
    code_bytes(bundle, bytes);
    bool before = TqImageIsLoaded(bytes);
    void *handle = dlopen(bytes, RTLD_LAZY | RTLD_LOCAL);
    if (!handle) {
        const char *reason = dlerror();
        NSString *text = [NSString stringWithUTF8String:reason ? reason : "dlopen failed"];
        return fail(error, bundle, NSExecutableLoadError, TqBundleExecutable(bundle), text ? text : @"dlopen failed");
    }
    pthread_mutex_lock(&lock);
    bool other = bundle->handle != NULL;
    if (!other) {
        bundle->handle = handle;
        if (!bundle->was_loaded)
            bundle->shares++;
        bundle->was_loaded = true;
    }
    pthread_mutex_unlock(&lock);
    if (other)
        dlclose(handle);
    else if (!before && TqBundleDidLoad)
        TqBundleDidLoad(bundle);
    return true;
}
void TqBundleUnload(TqBundle *bundle) {
    bool has_classes = [TqBundleClasses(bundle) count];
    pthread_mutex_lock(&lock);
    void *handle = bundle->handle;
    if (!has_classes)
        bundle->handle = NULL;
    pthread_mutex_unlock(&lock);
    if (handle && !has_classes)
        dlclose(handle);
}
void *TqBundleSymbol(TqBundle *bundle, NSString *name) {
    char bytes[1024];
    if (!name || !CFStringGetCString((CFStringRef)name, bytes, sizeof bytes, kCFStringEncodingUTF8))
        return NULL;
    if (bundle->is_main)
        return dlsym(RTLD_DEFAULT, bytes);
    return TqBundleLoad(bundle, NULL) ? dlsym(bundle->handle, bytes) : NULL;
}

static int by_address(const void *a, const void *b) {
    const char *x = *(void *const *)a, *y = *(void *const *)b;
    return x < y ? -1 : x > y;
}
NSArray *TqBundleClasses(TqBundle *bundle) {
    char path[PATH_MAX], own[PATH_MAX], other[PATH_MAX];
    NSMutableArray *names = [NSMutableArray array];
    if (!code_bytes(bundle, path) || !realpath(path, own))
        return names;
    unsigned count = 0, found = 0;
    Class *classes = objc_copyClassList(&count);
    void *known = NULL, *mine = NULL;
    for (unsigned i = 0; i < count; i++) { /* classes of one image are mostly together, so only a new image is compared */
        Dl_info info;
        if (!dladdr((void *)classes[i], &info) || !info.dli_fbase)
            continue;
        if (!mine && info.dli_fbase != known) {
            known = info.dli_fbase;
            if (TqImageOf((void *)classes[i], other) && !strcmp(own, other))
                mine = known;
        }
        if (mine && info.dli_fbase == mine)
            classes[found++] = classes[i];
    }
    if (found)
        qsort(classes, found, sizeof *classes, by_address);
    for (unsigned i = 0; i < found; i++)
        [names addObject:[NSString stringWithUTF8String:class_getName(classes[i])]];
    free(classes);
    return names;
}

/* The bundle that has its executable at this real path. */
static TqBundle *open_image(const char *path) {
    TqBundle *bundle = NULL;
    @autoreleasepool {
        char main[PATH_MAX], own[PATH_MAX];
        NSString *program = [(id)TqExecutablePathCopy() autorelease];
        if (program && TqFilePath((CFStringRef)program, main) && !strcmp(main, path))
            return TqBundleOpenMain();
        bundle = open_folder(folder_for_executable([NSString stringWithUTF8String:path]), false);
        NSString *executable = bundle && !bundle->is_main ? TqBundleExecutable(bundle) : nil;
        if (executable && TqFilePath((CFStringRef)executable, main)) {
            if (!realpath(main, own))
                strcpy(own, main);
            if (!strcmp(own, path) || (strrchr(path, '/') && strstr(path, "/Versions/") && !strcmp(strrchr(own, '/'), strrchr(path, '/'))))
                return bundle;
        }
    }
    TqBundleClose(bundle);
    return NULL;
}

TqBundle *TqBundleOpenForClass(Class class) {
    char path[PATH_MAX];
    for (; class; class = class_getSuperclass(class)) {
        if (!TqImageOf((void *)class, path)) /* made while running */
            continue;
        char *file = strrchr(path, '/');
        if (file && (!strcmp(file, "/CoreFoundation") || !strncmp(file, "/libTiqsiCoreFoundation.", 24))) {
            Class known = objc_getClass("NSBundle"); /* it must not show where a class is (docs/designs/libraries.md §2) */
            char other[PATH_MAX];
            if (known && TqImageOf((void *)known, other))
                strcpy(path, other);
        }
        TqBundle *bundle = open_image(path);
        return bundle ? bundle : TqBundleOpenMain();
    }
    return TqBundleOpenMain();
}

static bool is_framework(TqBundle *bundle) { return [[bundle->path pathExtension] isEqualToString:@"framework"]; }

static void open_framework(const char *path, void *list) {
    if (!strstr(path, ".framework/"))
        return;
    TqBundle *bundle = open_image(path);
    if (bundle)
        [(NSMutableArray *)list addObject:[NSValue valueWithPointer:bundle]];
}
NSArray *TqBundlesOpenAll(bool frameworks) {
    NSMutableArray *result = [NSMutableArray array];
    if (frameworks) {
        TqImagesEach(open_framework, result);
        return result;
    }
    [result addObject:[NSValue valueWithPointer:TqBundleOpenMain()]];
    pthread_mutex_lock(&lock);
    for (TqBundle *each = bundles; each; each = each->next) {
        if (each->is_main || is_framework(each))
            continue;
        each->shares++;
        [result addObject:[NSValue valueWithPointer:each]];
    }
    pthread_mutex_unlock(&lock);
    return result;
}
TqBundle *TqBundleOpenNamed(NSString *identifier) {
    TqBundle *found = NULL;
    if (!identifier)
        return NULL;
    @autoreleasepool {
        for (int frameworks = 0; !found && frameworks < 2; frameworks++)
            for (NSValue *each in TqBundlesOpenAll(frameworks)) {
                TqBundle *bundle = [each pointerValue];
                if (!found && [[TqBundleInfo(bundle) objectForKey:(id)kCFBundleIdentifierKey] isEqual:identifier])
                    found = bundle;
                else
                    TqBundleClose(bundle);
            }
    }
    return found;
}
