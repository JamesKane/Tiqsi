/* SPDX-License-Identifier: BSD-2-Clause */
/* NSBundle over the record (docs/lld/bundles.md). */
#import <Foundation/NSArray.h>
#import <Foundation/NSBundle.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSError.h>
#import <Foundation/NSException.h>
#import <Foundation/NSPathUtilities.h>
#import <Foundation/NSString.h>
#import <Foundation/NSURL.h>
#import <Foundation/NSValue.h>
#include <objc/runtime.h>

#include "TqBundle.h"

NSNotificationName const NSBundleDidLoadNotification = @"NSBundleDidLoadNotification";
NSString *const NSLoadedClasses = @"NSLoadedClasses";

#define RECORD ((TqBundle *)_tq_record)

@implementation NSBundle

/* The share is taken. */
+ (id)tq_bundleFor:(TqBundle *)record {
    if (!record)
        return nil;
    NSBundle *fresh = [[self alloc] init], *result = TqBundleClaim(record, TqObjectNS, fresh);
    if (result == fresh)
        fresh->_tq_record = record;
    [fresh release];
    return [result autorelease];
}
static void did_load(TqBundle *record) {
    @autoreleasepool {
        TqBundle *own = TqBundleOpen(TqBundlePath(record));
        NSBundle *bundle = [NSBundle tq_bundleFor:own];
        if (bundle)
            [[NSNotificationCenter defaultCenter] postNotificationName:NSBundleDidLoadNotification
                                                                object:bundle
                                                              userInfo:@{NSLoadedClasses : TqBundleClasses(record)}];
    }
}
+ (void)load { TqBundleDidLoad = did_load; }

+ (NSBundle *)mainBundle {
    static _Atomic(id) main;
    id known = main;
    if (!known) {
        known = [[NSBundle tq_bundleFor:TqBundleOpenMain()] retain]; /* for good */
        main = known;
    }
    return known;
}
- (instancetype)initWithPath:(NSString *)path {
    TqBundle *record = path ? TqBundleOpen(path) : NULL;
    if (!record) {
        [self release];
        return nil;
    }
    self = [super init];
    NSBundle *result = TqBundleClaim(record, TqObjectNS, self);
    if (result == self)
        _tq_record = record;
    [self release];
    return result;
}
- (instancetype)initWithURL:(NSURL *)url {
    if (!url) {
        [self release];
        [NSException raise:NSInvalidArgumentException format:@"*** -[NSBundle initWithURL:]: nil URL argument"];
    }
    return [self initWithPath:[url isFileURL] ? [url path] : nil];
}
+ (instancetype)bundleWithPath:(NSString *)path { return [[[self alloc] initWithPath:path] autorelease]; }
+ (instancetype)bundleWithURL:(NSURL *)url { return [[[self alloc] initWithURL:url] autorelease]; }
+ (NSBundle *)bundleForClass:(Class)class { return [NSBundle tq_bundleFor:TqBundleOpenForClass(class)]; }
+ (NSBundle *)bundleWithIdentifier:(NSString *)identifier { return [NSBundle tq_bundleFor:TqBundleOpenNamed(identifier)]; }
static NSArray *all(bool frameworks) {
    NSMutableArray *result = [NSMutableArray array];
    for (NSValue *each in TqBundlesOpenAll(frameworks))
        [result addObject:[NSBundle tq_bundleFor:[each pointerValue]]];
    return result;
}
+ (NSArray *)allBundles { return all(false); }
+ (NSArray *)allFrameworks { return all(true); }
- (void)dealloc {
    TqBundleClose(RECORD);
    [super dealloc];
}
- (NSString *)description {
    return [NSString stringWithFormat:@"NSBundle <%@> (%s)", [self bundlePath], [self isLoaded] ? "loaded" : "not yet loaded"];
}

/* ---- Code */

- (BOOL)isLoaded { return TqBundleIsLoaded(RECORD); }
- (BOOL)load { return [self loadAndReturnError:NULL]; }
- (BOOL)loadAndReturnError:(NSError **)error { return TqBundleLoad(RECORD, error); }
- (BOOL)preflightAndReturnError:(NSError **)error { return TqBundleCheck(RECORD, error); }
- (BOOL)unload {
    if (![self isLoaded])
        return NO;
    TqBundleUnload(RECORD);
    return ![self isLoaded];
}
- (Class)classNamed:(NSString *)name {
    if (!name || ![self load])
        return Nil;
    Class class = objc_getClass([name UTF8String]);
    return class && [NSBundle bundleForClass:class] == self ? class : Nil;
}
- (Class)principalClass {
    if (![self load])
        return Nil;
    NSString *name = [self objectForInfoDictionaryKey:@"NSPrincipalClass"];
    if (![name isKindOfClass:[NSString class]])
        name = [TqBundleClasses(RECORD) firstObject];
    return name ? objc_getClass([name UTF8String]) : Nil;
}
- (NSArray *)executableArchitectures { return [(id)CFBundleCopyExecutableArchitecturesForURL((CFURLRef)[self executableURL]) autorelease]; }

/* ---- Places */

static NSURL *file(NSString *path) { return path ? [NSURL fileURLWithPath:path] : nil; }
- (NSString *)bundlePath { return TqBundlePath(RECORD); }
- (NSURL *)bundleURL { return TqBundleURL(RECORD); }
- (NSURL *)resourceURL { return TqBundlePlace(RECORD, TqResources); }
- (NSURL *)privateFrameworksURL { return TqBundlePlace(RECORD, TqFrameworks); }
- (NSURL *)sharedFrameworksURL { return TqBundlePlace(RECORD, TqSharedFrameworks); }
- (NSURL *)sharedSupportURL { return TqBundlePlace(RECORD, TqSharedSupport); }
- (NSURL *)builtInPlugInsURL { return TqBundlePlace(RECORD, TqPlugIns); }
- (NSString *)resourcePath { return [[self resourceURL] path]; }
- (NSString *)privateFrameworksPath { return [[self privateFrameworksURL] path]; }
- (NSString *)sharedFrameworksPath { return [[self sharedFrameworksURL] path]; }
- (NSString *)sharedSupportPath { return [[self sharedSupportURL] path]; }
- (NSString *)builtInPlugInsPath { return [[self builtInPlugInsURL] path]; }
- (NSString *)executablePath { return TqBundleExecutable(RECORD); }
- (NSURL *)executableURL { return file([self executablePath]); }
- (NSString *)pathForAuxiliaryExecutable:(NSString *)name { return TqBundleAuxiliary(RECORD, name); }
- (NSURL *)URLForAuxiliaryExecutable:(NSString *)name { return file([self pathForAuxiliaryExecutable:name]); }
- (NSURL *)appStoreReceiptURL {
    NSString *path = TqBundleReceipt(RECORD);
    return path ? [NSURL fileURLWithPath:path isDirectory:NO relativeToURL:[self bundleURL]] : nil;
}

/* ---- Resources */

static NSArray *urls(NSArray *paths) {
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *path in paths)
        [result addObject:[NSURL fileURLWithPath:[path lastPathComponent]
                                   relativeToURL:[NSURL fileURLWithPath:[path stringByDeletingLastPathComponent] isDirectory:YES]]];
    return result;
}
- (NSString *)pathForResource:(NSString *)name ofType:(NSString *)type inDirectory:(NSString *)within forLocalization:(NSString *)language {
    return [TqBundleFind(RECORD, name, type, within, language, true) lastObject];
}
- (NSString *)pathForResource:(NSString *)name ofType:(NSString *)type inDirectory:(NSString *)within {
    return [self pathForResource:name ofType:type inDirectory:within forLocalization:nil];
}
- (NSString *)pathForResource:(NSString *)name ofType:(NSString *)type { return [self pathForResource:name ofType:type inDirectory:nil]; }
- (NSArray *)pathsForResourcesOfType:(NSString *)type inDirectory:(NSString *)within forLocalization:(NSString *)language {
    return TqBundleFind(RECORD, nil, type, within, language, false);
}
- (NSArray *)pathsForResourcesOfType:(NSString *)type inDirectory:(NSString *)within {
    return [self pathsForResourcesOfType:type inDirectory:within forLocalization:nil];
}
- (NSURL *)URLForResource:(NSString *)name withExtension:(NSString *)type subdirectory:(NSString *)within localization:(NSString *)language {
    return file([self pathForResource:name ofType:type inDirectory:within forLocalization:language]);
}
- (NSURL *)URLForResource:(NSString *)name withExtension:(NSString *)type subdirectory:(NSString *)within {
    return file([self pathForResource:name ofType:type inDirectory:within]);
}
- (NSURL *)URLForResource:(NSString *)name withExtension:(NSString *)type { return file([self pathForResource:name ofType:type]); }
- (NSArray *)URLsForResourcesWithExtension:(NSString *)type subdirectory:(NSString *)within localization:(NSString *)language {
    return urls([self pathsForResourcesOfType:type inDirectory:within forLocalization:language]);
}
- (NSArray *)URLsForResourcesWithExtension:(NSString *)type subdirectory:(NSString *)within {
    return urls([self pathsForResourcesOfType:type inDirectory:within]);
}
+ (NSString *)pathForResource:(NSString *)name ofType:(NSString *)type inDirectory:(NSString *)path {
    return [[NSBundle bundleWithPath:path] pathForResource:name ofType:type];
}
+ (NSArray *)pathsForResourcesOfType:(NSString *)type inDirectory:(NSString *)path {
    NSBundle *bundle = [NSBundle bundleWithPath:path];
    return bundle ? [bundle pathsForResourcesOfType:type inDirectory:nil] : [NSArray array];
}
+ (NSURL *)URLForResource:(NSString *)name withExtension:(NSString *)type subdirectory:(NSString *)within inBundleWithURL:(NSURL *)url {
    return [[NSBundle bundleWithURL:url] URLForResource:name withExtension:type subdirectory:within];
}
+ (NSArray *)URLsForResourcesWithExtension:(NSString *)type subdirectory:(NSString *)within inBundleWithURL:(NSURL *)url {
    return [[NSBundle bundleWithURL:url] URLsForResourcesWithExtension:type subdirectory:within];
}

- (NSString *)localizedStringForKey:(NSString *)key value:(NSString *)value table:(NSString *)table { return TqBundleString(RECORD, key, value, table); }

/* ---- The dictionary and the languages */

- (NSDictionary *)infoDictionary { return TqBundleInfo(RECORD); }
- (NSDictionary *)localizedInfoDictionary { return TqBundleLocalInfo(RECORD); }
- (id)objectForInfoDictionaryKey:(NSString *)key {
    id local = [[self localizedInfoDictionary] objectForKey:key];
    return local ? local : [[self infoDictionary] objectForKey:key];
}
static NSString *text(NSBundle *bundle, NSString *key) {
    id value = [[bundle infoDictionary] objectForKey:key];
    return [value isKindOfClass:[NSString class]] ? value : nil;
}
- (NSString *)bundleIdentifier { return text(self, @"CFBundleIdentifier"); }
- (NSString *)developmentLocalization { return text(self, @"CFBundleDevelopmentRegion"); }
- (NSArray *)localizations { return TqBundleLocalizations(RECORD); }
- (NSArray *)preferredLocalizations { return TqBundleLanguages(RECORD); }
+ (NSArray *)preferredLocalizationsFromArray:(NSArray *)existing forPreferences:(NSArray *)preferred {
    NSArray *result = existing ? [(id)CFBundleCopyLocalizationsForPreferences((CFArrayRef)existing, (CFArrayRef)preferred) autorelease] : nil;
    return [result count] ? result : [NSArray arrayWithObject:@"en"];
}
+ (NSArray *)preferredLocalizationsFromArray:(NSArray *)existing { return [self preferredLocalizationsFromArray:existing forPreferences:nil]; }
@end
