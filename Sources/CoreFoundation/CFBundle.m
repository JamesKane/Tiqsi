/* SPDX-License-Identifier: BSD-2-Clause */
/* CFBundle over the record (docs/lld/bundles.md). */
#import <Foundation/NSArray.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSError.h>
#import <Foundation/NSPathUtilities.h>
#import <Foundation/NSString.h>
#import <Foundation/NSURL.h>
#import <Foundation/NSValue.h>

#include <pthread.h>

#include "TqBundle.h"
#include "TqRuntime.h"

const CFStringRef kCFBundleInfoDictionaryVersionKey = CFSTR("CFBundleInfoDictionaryVersion");
const CFStringRef kCFBundleExecutableKey = CFSTR("CFBundleExecutable");
const CFStringRef kCFBundleIdentifierKey = CFSTR("CFBundleIdentifier");
const CFStringRef kCFBundleVersionKey = CFSTR("CFBundleVersion");
const CFStringRef kCFBundleDevelopmentRegionKey = CFSTR("CFBundleDevelopmentRegion");
const CFStringRef kCFBundleNameKey = CFSTR("CFBundleName");
const CFStringRef kCFBundleLocalizationsKey = CFSTR("CFBundleLocalizations");
CF_EXPORT const CFStringRef _kCFBundleNumericVersionKey;
const CFStringRef _kCFBundleNumericVersionKey = CFSTR("CFBundleNumericVersion");

@interface TqCFBundle : NSObject {
  @public
    TqBundle *record;
}
@end
@implementation TqCFBundle
- (CFTypeID)tq_typeID { return TqTypeBundle; }
- (void)dealloc {
    TqBundleClose(record);
    [super dealloc];
}
- (NSString *)description {
    return [NSString stringWithFormat:@"CFBundle %p <%@> (%s)", (void *)self, TqBundlePath(record), TqBundleIsLoaded(record) ? "executable, loaded" : "not loaded"];
}
@end

#define RECORD(BUNDLE) (((TqCFBundle *)(BUNDLE))->record)
/* What a function named Copy returns for an autoreleased object. */
#define COPY(...) ({ id result_; @autoreleasepool { result_ = [(__VA_ARGS__) retain]; } (void *)result_; })

/* The caller releases it. The share is taken. */
static CFBundleRef object_for(TqBundle *record) {
    if (!record)
        return NULL;
    TqCFBundle *fresh = [[TqCFBundle alloc] init], *result = TqBundleClaim(record, TqObjectCF, fresh);
    if (result == fresh)
        fresh->record = record;
    [fresh release];
    return (CFBundleRef)result;
}

CFTypeID CFBundleGetTypeID(void) { return TqTypeBundle; }

CFBundleRef CFBundleCreate(CFAllocatorRef allocator, CFURLRef url) {
    (void)allocator;
    @autoreleasepool {
        return url && [(NSURL *)url isFileURL] ? object_for(TqBundleOpen([(NSURL *)url path])) : NULL;
    }
}
/* What a function named Get returns is never released. */
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static CFBundleRef for_good(CFBundleRef bundle) {
    static CFMutableSetRef kept;
    if (!bundle)
        return NULL;
    pthread_mutex_lock(&lock);
    if (!kept)
        kept = CFSetCreateMutable(NULL, 0, &kCFTypeSetCallBacks);
    CFSetAddValue(kept, bundle);
    pthread_mutex_unlock(&lock);
    CFRelease(bundle);
    return bundle;
}
CFBundleRef CFBundleGetMainBundle(void) {
    static _Atomic(CFBundleRef) main;
    CFBundleRef known = main;
    if (!known)
        main = known = for_good(object_for(TqBundleOpenMain()));
    return known;
}
CFBundleRef CFBundleGetBundleWithIdentifier(CFStringRef identifier) { return for_good(object_for(TqBundleOpenNamed((NSString *)identifier))); }

static CFMutableArrayRef list_of(bool frameworks) {
    CFMutableArrayRef list = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    @autoreleasepool {
        for (NSValue *each in TqBundlesOpenAll(frameworks)) {
            CFBundleRef bundle = object_for([each pointerValue]);
            CFArrayAppendValue(list, bundle);
            CFRelease(bundle);
        }
    }
    return list;
}
CFArrayRef CFBundleGetAllBundles(void) {
    CFMutableArrayRef list = list_of(false), more = list_of(true);
    CFArrayAppendArray(list, more, CFRangeMake(0, CFArrayGetCount(more)));
    CFRelease(more);
    return CFAutorelease(list);
}
CFArrayRef CFBundleCreateBundlesFromDirectory(CFAllocatorRef allocator, CFURLRef folder, CFStringRef type) {
    CFMutableArrayRef list = CFArrayCreateMutable(allocator, 0, &kCFTypeArrayCallBacks);
    CFArrayRef found = CFBundleCopyResourceURLsOfTypeInDirectory(folder, type, NULL);
    for (CFIndex i = 0; found && i < CFArrayGetCount(found); i++) {
        CFBundleRef bundle = CFBundleCreate(allocator, CFArrayGetValueAtIndex(found, i));
        if (bundle) {
            CFArrayAppendValue(list, bundle);
            CFRelease(bundle);
        }
    }
    if (found)
        CFRelease(found);
    return list;
}

/* ---- What it says of itself */

CFDictionaryRef CFBundleGetInfoDictionary(CFBundleRef bundle) { return (CFDictionaryRef)TqBundleInfo(RECORD(bundle)); }
CFDictionaryRef CFBundleGetLocalInfoDictionary(CFBundleRef bundle) { return (CFDictionaryRef)TqBundleLocalInfo(RECORD(bundle)); }
CFTypeRef CFBundleGetValueForInfoDictionaryKey(CFBundleRef bundle, CFStringRef key) {
    id local = [TqBundleLocalInfo(RECORD(bundle)) objectForKey:(id)key];
    return (CFTypeRef)(local ? local : [TqBundleInfo(RECORD(bundle)) objectForKey:(id)key]);
}
static CFStringRef text(CFBundleRef bundle, CFStringRef key) {
    id value = [TqBundleInfo(RECORD(bundle)) objectForKey:(id)key];
    return [value isKindOfClass:[NSString class]] ? (CFStringRef)value : NULL;
}
CFStringRef CFBundleGetIdentifier(CFBundleRef bundle) { return text(bundle, kCFBundleIdentifierKey); }
CFStringRef CFBundleGetDevelopmentRegion(CFBundleRef bundle) { return text(bundle, kCFBundleDevelopmentRegionKey); }
UInt32 CFBundleGetVersionNumber(CFBundleRef bundle) {
    return [[TqBundleInfo(RECORD(bundle)) objectForKey:(id)_kCFBundleNumericVersionKey] unsignedIntValue];
}

static UInt32 code_of(id value) {
    uint8_t bytes[4];
    if (![value isKindOfClass:[NSString class]] || [value length] != 4 ||
        CFStringGetBytes((CFStringRef)value, CFRangeMake(0, 4), kCFStringEncodingMacRoman, 0, false, bytes, 4, NULL) != 4)
        return 0x3f3f3f3f; /* ???? */
    return (UInt32)bytes[0] << 24 | (UInt32)bytes[1] << 16 | (UInt32)bytes[2] << 8 | bytes[3];
}
static bool package(TqBundle *record, UInt32 *type, UInt32 *creator) {
    NSDictionary *info = TqBundleInfo(record);
    id kind = [info objectForKey:@"CFBundlePackageType"];
    NSString *extension = [TqBundlePath(record) pathExtension];
    if (type)
        *type = kind                                       ? code_of(kind)
                : [extension isEqualToString:@"app"]       ? 0x4150504c  /* APPL */
                : [extension isEqualToString:@"framework"] ? 0x464d574b  /* FMWK */
                                                           : 0x424e444c; /* BNDL */
    if (creator)
        *creator = code_of([info objectForKey:@"CFBundleSignature"]);
    return kind != nil;
}
void CFBundleGetPackageInfo(CFBundleRef bundle, UInt32 *type, UInt32 *creator) {
    @autoreleasepool {
        package(RECORD(bundle), type, creator);
    }
}

/* ---- Where its parts are */

CFURLRef CFBundleCopyBundleURL(CFBundleRef bundle) { return CFRetain(TqBundleURL(RECORD(bundle))); }
#define PLACE(NAME, PART)                                                                           \
    CFURLRef CFBundleCopy##NAME##URL(CFBundleRef bundle) { return COPY(TqBundlePlace(RECORD(bundle), PART)); }
PLACE(SupportFilesDirectory, TqSupport)
PLACE(ResourcesDirectory, TqResources)
PLACE(PrivateFrameworks, TqFrameworks)
PLACE(SharedFrameworks, TqSharedFrameworks)
PLACE(SharedSupport, TqSharedSupport)
PLACE(BuiltInPlugIns, TqPlugIns)

static NSURL *file_url(NSString *path) { return path ? [NSURL fileURLWithPath:path] : nil; }
CFURLRef CFBundleCopyExecutableURL(CFBundleRef bundle) { return COPY(file_url(TqBundleExecutable(RECORD(bundle)))); }
CFURLRef CFBundleCopyAuxiliaryExecutableURL(CFBundleRef bundle, CFStringRef name) {
    return COPY(file_url(TqBundleAuxiliary(RECORD(bundle), (NSString *)name)));
}

/* ---- Resources */

/* Those of one folder are relative to it, as on a Mac. */
static NSArray *urls(NSArray *paths) {
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *path in paths) {
        NSURL *folder = [NSURL fileURLWithPath:[path stringByDeletingLastPathComponent] isDirectory:YES];
        [result addObject:[NSURL fileURLWithPath:[path lastPathComponent] relativeToURL:folder]];
    }
    return result;
}
#define FIND(RECORD, NAME, TYPE, WITHIN, LANGUAGE, FIRST)                                           \
    TqBundleFind(RECORD, (NSString *)(NAME), (NSString *)(TYPE), (NSString *)(WITHIN), (NSString *)(LANGUAGE), FIRST)

CFURLRef CFBundleCopyResourceURLForLocalization(CFBundleRef bundle, CFStringRef name, CFStringRef type, CFStringRef within, CFStringRef language) {
    return COPY(file_url([FIND(RECORD(bundle), name, type, within, language, true) lastObject]));
}
CFURLRef CFBundleCopyResourceURL(CFBundleRef bundle, CFStringRef name, CFStringRef type, CFStringRef within) {
    return CFBundleCopyResourceURLForLocalization(bundle, name, type, within, NULL);
}
CFArrayRef CFBundleCopyResourceURLsOfTypeForLocalization(CFBundleRef bundle, CFStringRef type, CFStringRef within, CFStringRef language) {
    return COPY(urls(FIND(RECORD(bundle), NULL, type, within, language, false)));
}
CFArrayRef CFBundleCopyResourceURLsOfType(CFBundleRef bundle, CFStringRef type, CFStringRef within) {
    return CFBundleCopyResourceURLsOfTypeForLocalization(bundle, type, within, NULL);
}
CFStringRef CFBundleCopyLocalizedString(CFBundleRef bundle, CFStringRef key, CFStringRef value, CFStringRef table) {
    return COPY(TqBundleString(RECORD(bundle), (NSString *)key, (NSString *)value, (NSString *)table));
}
CFArrayRef CFBundleCopyBundleLocalizations(CFBundleRef bundle) { return COPY(TqBundleLocalizations(RECORD(bundle))); }

CFArrayRef CFBundleCopyLocalizationsForPreferences(CFArrayRef existing, CFArrayRef preferred) {
    CFArrayRef own = preferred ? NULL : TqLanguagesCopyPreferred();
    CFArrayRef result = TqLanguagesMatch(existing, preferred ? preferred : own, NULL);
    if (own)
        CFRelease(own);
    return result;
}
CFArrayRef CFBundleCopyPreferredLocalizationsFromArray(CFArrayRef existing) { return CFBundleCopyLocalizationsForPreferences(existing, NULL); }

/* ---- Of a folder or a file */

#define WITH_FOLDER(URL, RESULT, ...)                                                               \
    RESULT result = 0;                                                                              \
    @autoreleasepool {                                                                              \
        TqBundle *record = URL ? TqBundleOpen([(NSURL *)(URL) path]) : NULL;                        \
        if (record)                                                                                 \
            result = __VA_ARGS__;                                                                   \
        TqBundleClose(record);                                                                      \
    }                                                                                               \
    return result

/* What the file has, without the number that a bundle adds. */
static CFDictionaryRef copy_info(TqBundle *record) {
    NSMutableDictionary *info = [TqBundleInfo(record) mutableCopy];
    [info removeObjectForKey:(id)_kCFBundleNumericVersionKey];
    return (CFDictionaryRef)info;
}
CFDictionaryRef CFBundleCopyInfoDictionaryInDirectory(CFURLRef url) { WITH_FOLDER(url, CFDictionaryRef, copy_info(record)); }
CFDictionaryRef CFBundleCopyInfoDictionaryForURL(CFURLRef url) { return CFBundleCopyInfoDictionaryInDirectory(url); }
Boolean CFBundleGetPackageInfoInDirectory(CFURLRef url, UInt32 *type, UInt32 *creator) { WITH_FOLDER(url, Boolean, package(record, type, creator)); }
CFURLRef CFBundleCopyResourceURLInDirectory(CFURLRef url, CFStringRef name, CFStringRef type, CFStringRef within) {
    WITH_FOLDER(url, CFURLRef, (CFURLRef)[file_url([FIND(record, name, type, within, NULL, true) lastObject]) retain]);
}
CFArrayRef CFBundleCopyResourceURLsOfTypeInDirectory(CFURLRef url, CFStringRef type, CFStringRef within) {
    WITH_FOLDER(url, CFArrayRef, (CFArrayRef)[urls(FIND(record, NULL, type, within, NULL, false)) retain]);
}
CFArrayRef CFBundleCopyLocalizationsForURL(CFURLRef url) { WITH_FOLDER(url, CFArrayRef, (CFArrayRef)[TqBundleLocalizations(record) retain]); }

static CFArrayRef architectures(NSString *path) {
    char bytes[PATH_MAX];
    int32_t list[16];
    int count = path && CFStringGetFileSystemRepresentation((CFStringRef)path, bytes, sizeof bytes) ? TqImageArchitectures(bytes, list, 16) : -1;
    if (count <= 0)
        return NULL;
    CFMutableArrayRef result = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    for (int i = 0; i < count; i++) {
        CFNumberRef number = CFNumberCreate(NULL, kCFNumberSInt32Type, &list[i]);
        CFArrayAppendValue(result, number);
        CFRelease(number);
    }
    return result;
}
CFArrayRef CFBundleCopyExecutableArchitecturesForURL(CFURLRef url) {
    @autoreleasepool {
        TqBundle *record = url ? TqBundleOpen([(NSURL *)url path]) : NULL;
        CFArrayRef result = architectures(record ? TqBundleExecutable(record) : [(NSURL *)url path]);
        TqBundleClose(record);
        return result;
    }
}
CFArrayRef CFBundleCopyExecutableArchitectures(CFBundleRef bundle) {
    @autoreleasepool {
        return architectures(TqBundleExecutable(RECORD(bundle)));
    }
}

/* ---- Code */

static Boolean with_error(CFErrorRef *error, bool (*work)(TqBundle *, NSError **), CFBundleRef bundle) {
    NSError *made = nil;
    bool done;
    @autoreleasepool {
        done = work(RECORD(bundle), error ? &made : NULL);
        [made retain];
    }
    if (error)
        *error = (CFErrorRef)made;
    return done;
}
Boolean CFBundlePreflightExecutable(CFBundleRef bundle, CFErrorRef *error) { return with_error(error, TqBundleCheck, bundle); }
Boolean CFBundleLoadExecutableAndReturnError(CFBundleRef bundle, CFErrorRef *error) { return with_error(error, TqBundleLoad, bundle); }
Boolean CFBundleLoadExecutable(CFBundleRef bundle) { return with_error(NULL, TqBundleLoad, bundle); }
Boolean CFBundleIsExecutableLoaded(CFBundleRef bundle) {
    @autoreleasepool {
        return TqBundleIsLoaded(RECORD(bundle));
    }
}
void CFBundleUnloadExecutable(CFBundleRef bundle) {
    @autoreleasepool {
        TqBundleUnload(RECORD(bundle));
    }
}
void *CFBundleGetFunctionPointerForName(CFBundleRef bundle, CFStringRef name) {
    @autoreleasepool {
        return TqBundleSymbol(RECORD(bundle), (NSString *)name);
    }
}
void *CFBundleGetDataPointerForName(CFBundleRef bundle, CFStringRef name) { return CFBundleGetFunctionPointerForName(bundle, name); }
void CFBundleGetFunctionPointersForNames(CFBundleRef bundle, CFArrayRef names, void *table[]) {
    for (CFIndex i = 0; i < CFArrayGetCount(names); i++)
        table[i] = CFBundleGetFunctionPointerForName(bundle, CFArrayGetValueAtIndex(names, i));
}
void CFBundleGetDataPointersForNames(CFBundleRef bundle, CFArrayRef names, void *table[]) { CFBundleGetFunctionPointersForNames(bundle, names, table); }

CFPlugInRef CFBundleGetPlugIn(CFBundleRef bundle) {
    return [[TqBundleInfo(RECORD(bundle)) objectForKey:@"CFPlugInFactories"] isKindOfClass:[NSDictionary class]] ? bundle : NULL;
}
