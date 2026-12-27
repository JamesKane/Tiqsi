/* SPDX-License-Identifier: BSD-2-Clause */
/* NSURL (docs/lld/urls.md). */
#import <Foundation/NSArray.h>
#import <Foundation/NSData.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSError.h>
#import <Foundation/NSString.h>
#import <Foundation/NSURL.h>
#import <Foundation/NSValue.h>

#include <limits.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "TqRuntime.h"
#include "TqText.h"
#include "TqURL.h"

#define SELF ((CFURLRef)self)
#define URL TqURLOf((CFURLRef)self)
#define GIVE(VALUE) [(id)(VALUE) autorelease]

@implementation NSURL

/* The text is taken. */
static id finish(NSURL *self, char *text, NSURL *base) {
    if (!text) {
        [self release];
        return nil;
    }
    self = [self init];
    if (self) {
        TqURLEndBody(self->_tq_url);
        self->_tq_url = TqURLMakeBody(text, (CFURLRef)base);
    }
    return self;
}
static char *check(NSString *string, TqURLRule rule) {
    char *bytes = string ? TqCopyCString((CFStringRef)string, kCFStringEncodingUTF8) : NULL;
    char *text = bytes ? TqURLCheck(bytes, (long)strlen(bytes), rule) : NULL;
    free(bytes);
    return text;
}

- (instancetype)init {
    self = [super init];
    if (self && !_tq_url)
        _tq_url = TqURLMakeBody(TqConcat(0), NULL);
    return self;
}
- (void)dealloc {
    TqURLEndBody(_tq_url);
    [super dealloc];
}
- (CFTypeID)tq_typeID { return TqTypeURL; }
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}

- (instancetype)initWithString:(NSString *)string { return finish(self, check(string, TqURLRepaired), nil); }
- (instancetype)initWithString:(NSString *)string relativeToURL:(NSURL *)base { return finish(self, check(string, TqURLRepaired), base); }
- (instancetype)initWithString:(NSString *)string encodingInvalidCharacters:(BOOL)repairs {
    return finish(self, check(string, repairs ? TqURLRepaired : TqURLStrict), nil);
}
+ (instancetype)URLWithString:(NSString *)string { return [[[self alloc] initWithString:string] autorelease]; }
+ (instancetype)URLWithString:(NSString *)string relativeToURL:(NSURL *)base {
    return [[[self alloc] initWithString:string relativeToURL:base] autorelease];
}
+ (instancetype)URLWithString:(NSString *)string encodingInvalidCharacters:(BOOL)repairs {
    return [[[self alloc] initWithString:string encodingInvalidCharacters:repairs] autorelease];
}
- (instancetype)initWithDataRepresentation:(NSData *)data relativeToURL:(NSURL *)base {
    return finish(self, TqURLCheck([data bytes], (long)[data length], TqURLRepaired), base);
}
+ (NSURL *)URLWithDataRepresentation:(NSData *)data relativeToURL:(NSURL *)base {
    return [[[self alloc] initWithDataRepresentation:data relativeToURL:base] autorelease];
}
- (instancetype)initAbsoluteURLWithDataRepresentation:(NSData *)data relativeToURL:(NSURL *)base {
    CFURLRef url = CFURLCreateAbsoluteURLWithBytes(NULL, [data bytes], (CFIndex)[data length], kCFStringEncodingUTF8, (CFURLRef)base, true);
    char *text = url ? TqConcat(1, TqURLOf(url)->text, -1L) : NULL;
    if (url)
        CFRelease(url);
    return finish(self, text, nil);
}
+ (NSURL *)absoluteURLWithDataRepresentation:(NSData *)data relativeToURL:(NSURL *)base {
    return [[[self alloc] initAbsoluteURLWithDataRepresentation:data relativeToURL:base] autorelease];
}
- (instancetype)initWithScheme:(NSString *)scheme host:(NSString *)host path:(NSString *)path {
    char *bytes = path ? TqCopyCString((CFStringRef)path, kCFStringEncodingUTF8) : NULL;
    char *escaped = bytes ? TqURLEscapePath(bytes) : NULL;
    NSMutableString *text = [NSMutableString string];
    if (scheme)
        [text appendFormat:@"%@:", scheme];
    if (host)
        [text appendFormat:@"//%@", host];
    if (escaped)
        [text appendString:[NSString stringWithUTF8String:escaped]];
    free(bytes);
    free(escaped);
    return finish(self, check(text, TqURLRepaired), nil);
}

/* ---- Files */

static id file(NSURL *self, SEL _cmd, NSString *path, TqFolderness folder, NSURL *base) {
    if (!path) {
        [self autorelease];
        TqRaise(TqInvalidArgument, "*** -[%s %s]: nil string parameter", object_getClassName(self), sel_getName(_cmd));
    }
    CFURLRef under = (CFURLRef)base;
    char *text = TqURLTextOfPath((CFStringRef)path, folder, &under);
    return finish(self, text, (NSURL *)under);
}
- (instancetype)initFileURLWithPath:(NSString *)path isDirectory:(BOOL)folder relativeToURL:(NSURL *)base {
    return file(self, _cmd, path, folder ? TqIsFolder : TqIsNoFolder, base);
}
- (instancetype)initFileURLWithPath:(NSString *)path relativeToURL:(NSURL *)base { return file(self, _cmd, path, TqAskTheDisk, base); }
- (instancetype)initFileURLWithPath:(NSString *)path isDirectory:(BOOL)folder {
    return file(self, _cmd, path, folder ? TqIsFolder : TqIsNoFolder, nil);
}
- (instancetype)initFileURLWithPath:(NSString *)path { return file(self, _cmd, path, TqAskTheDisk, nil); }
+ (NSURL *)fileURLWithPath:(NSString *)path isDirectory:(BOOL)folder relativeToURL:(NSURL *)base {
    return [[[self alloc] initFileURLWithPath:path isDirectory:folder relativeToURL:base] autorelease];
}
+ (NSURL *)fileURLWithPath:(NSString *)path relativeToURL:(NSURL *)base {
    return [[[self alloc] initFileURLWithPath:path relativeToURL:base] autorelease];
}
+ (NSURL *)fileURLWithPath:(NSString *)path isDirectory:(BOOL)folder {
    return [[[self alloc] initFileURLWithPath:path isDirectory:folder] autorelease];
}
+ (NSURL *)fileURLWithPath:(NSString *)path { return [[[self alloc] initFileURLWithPath:path] autorelease]; }
- (instancetype)initFileURLWithFileSystemRepresentation:(const char *)path isDirectory:(BOOL)folder relativeToURL:(NSURL *)base {
    CFURLRef under = (CFURLRef)base;
    char *text = TqURLTextOfBytes(path, folder ? TqIsFolder : TqIsNoFolder, &under);
    return finish(self, text, (NSURL *)under);
}
+ (NSURL *)fileURLWithFileSystemRepresentation:(const char *)path isDirectory:(BOOL)folder relativeToURL:(NSURL *)base {
    return [[[self alloc] initFileURLWithFileSystemRepresentation:path isDirectory:folder relativeToURL:base] autorelease];
}
- (BOOL)getFileSystemRepresentation:(char *)buffer maxLength:(NSUInteger)size {
    return CFURLGetFileSystemRepresentation(SELF, true, (UInt8 *)buffer, (CFIndex)size);
}
- (const char *)fileSystemRepresentation {
    char path[PATH_MAX];
    if (![self getFileSystemRepresentation:path maxLength:sizeof path])
        return NULL;
    return TqAutoreleasedBytes(TqConcat(1, path, -1L));
}
- (BOOL)isFileURL { return TqURLIsFile(SELF); }
- (BOOL)isFileReferenceURL { return NO; }
- (NSURL *)fileReferenceURL { return GIVE(CFURLCreateFileReferenceURL(NULL, SELF, NULL)); }
- (NSURL *)filePathURL { return GIVE(CFURLCreateFilePathURL(NULL, SELF, NULL)); }

/* ---- Parts */

- (NSData *)dataRepresentation { return [NSData dataWithBytes:URL->text length:(NSUInteger)URL->length]; }
- (NSURL *)absoluteURL { return GIVE(TqURLCopyAbsolute(SELF)); }
- (NSString *)absoluteString { return (NSString *)TqURLOf((CFURLRef)[self absoluteURL])->string; }
- (NSString *)relativeString { return (NSString *)URL->string; }
- (NSURL *)baseURL { return (NSURL *)URL->base; }
- (NSString *)scheme { return GIVE(CFURLCopyScheme(SELF)); }
- (NSString *)resourceSpecifier {
    const TqURL *url = URL;
    long from = url->parts.scheme.start >= 0 ? url->parts.scheme.length + 1 : 0;
    if (from && url->parts.authority.start >= 0 && !url->parts.authority.length)
        from += 2;
    if (from && from == url->length)
        return nil;
    return GIVE(TqStringCreateASCII(url->text + from, (size_t)(url->length - from)));
}
- (NSString *)host { return GIVE(CFURLCopyHostName(SELF)); }
- (NSNumber *)port {
    SInt32 port = CFURLGetPortNumber(SELF);
    return port < 0 ? nil : [NSNumber numberWithInt:port];
}
- (NSString *)user { return GIVE(CFURLCopyUserName(SELF)); }
- (NSString *)password { /* as it stands, unlike the user and the host */
    CFURLRef url = TqURLCopyAbsolute(SELF);
    CFRange range = CFURLGetByteRangeForComponent(url, kCFURLComponentPassword, NULL);
    NSString *text = range.location >= 0 ? [(id)CFURLGetString(url) substringWithRange:NSMakeRange((NSUInteger)range.location, (NSUInteger)range.length)] : nil;
    CFRelease(url);
    return text;
}
- (NSString *)path { return GIVE(CFURLCopyFileSystemPath((CFURLRef)[self absoluteURL], kCFURLPOSIXPathStyle)); }
- (NSString *)relativePath { return GIVE(CFURLCopyFileSystemPath(SELF, kCFURLPOSIXPathStyle)); }
- (BOOL)hasDirectoryPath { return CFURLHasDirectoryPath(SELF); }
- (NSString *)fragment { return GIVE(CFURLCopyFragment(SELF, NULL)); }
- (NSString *)parameterString { return nil; }
- (NSString *)query { return GIVE(CFURLCopyQueryString(SELF, NULL)); }
- (NSURL *)standardizedURL { return GIVE(TqURLCreate(NULL, TqURLStandardize(URL->text, &URL->parts), URL->base)); }

- (BOOL)isEqual:(id)other {
    if (self == other)
        return YES;
    if (![other isKindOfClass:[NSURL class]])
        return NO;
    const TqURL *a = URL, *b = TqURLOf((CFURLRef)other);
    return a->length == b->length && !memcmp(a->text, b->text, (size_t)a->length) && !a->base == !b->base && (!a->base || CFEqual(a->base, b->base));
}
- (NSUInteger)hash { return CFHash(URL->string); }
- (NSString *)description {
    const TqURL *url = URL;
    return url->base ? [NSString stringWithFormat:@"%@ -- %@", url->string, url->base] : (NSString *)url->string;
}

/* ---- Values */

- (BOOL)checkResourceIsReachableAndReturnError:(NSError **)error {
    CFErrorRef made = NULL;
    BOOL good = CFURLResourceIsReachable(SELF, error ? &made : NULL);
    if (error && !good)
        *error = GIVE(made);
    return good;
}
- (BOOL)getResourceValue:(id *)value forKey:(NSURLResourceKey)key error:(NSError **)error {
    CFTypeRef found = NULL;
    CFErrorRef made = NULL;
    BOOL good = TqURLCopyValue(SELF, (CFStringRef)key, &found, error ? &made : NULL);
    if (value && good)
        *value = GIVE(found);
    if (error && !good)
        *error = GIVE(made);
    return good;
}
- (NSDictionary *)resourceValuesForKeys:(NSArray *)keys error:(NSError **)error {
    NSMutableDictionary *values = [NSMutableDictionary dictionaryWithCapacity:[keys count]];
    for (NSString *key in keys) {
        id value = nil;
        if (![self getResourceValue:&value forKey:key error:error])
            return nil;
        if (value)
            [values setObject:value forKey:key];
    }
    return values;
}
- (BOOL)setResourceValue:(id)value forKey:(NSURLResourceKey)key error:(NSError **)error {
    CFErrorRef made = NULL;
    BOOL good = TqURLSetValue(SELF, (CFStringRef)key, (CFTypeRef)value, error ? &made : NULL);
    if (error && !good)
        *error = GIVE(made);
    return good;
}
- (BOOL)setResourceValues:(NSDictionary *)values error:(NSError **)error {
    for (NSString *key in values)
        if (![self setResourceValue:[values objectForKey:key] forKey:key error:error])
            return NO;
    return YES;
}
- (void)removeCachedResourceValueForKey:(NSURLResourceKey)key { TqURLForget(SELF, (CFStringRef)key); }
- (void)removeAllCachedResourceValues { TqURLForget(SELF, NULL); }
- (void)setTemporaryResourceValue:(id)value forKey:(NSURLResourceKey)key { TqURLRemember(SELF, (CFStringRef)key, (CFTypeRef)value); }

/* ---- Bookmarks */

- (NSData *)bookmarkDataWithOptions:(NSURLBookmarkCreationOptions)options includingResourceValuesForKeys:(NSArray *)keys
                      relativeToURL:(NSURL *)relative error:(NSError **)error {
    CFErrorRef made = NULL;
    NSData *data = GIVE(CFURLCreateBookmarkData(NULL, SELF, (CFURLBookmarkCreationOptions)options, (CFArrayRef)keys, (CFURLRef)relative, error ? &made : NULL));
    if (error && !data)
        *error = GIVE(made);
    return data;
}
- (instancetype)initByResolvingBookmarkData:(NSData *)data options:(NSURLBookmarkResolutionOptions)options relativeToURL:(NSURL *)relative
                        bookmarkDataIsStale:(BOOL *)stale error:(NSError **)error {
    CFErrorRef made = NULL;
    Boolean is_stale = false;
    CFURLRef url = CFURLCreateByResolvingBookmarkData(NULL, (CFDataRef)data, (CFURLBookmarkResolutionOptions)options, (CFURLRef)relative, NULL, &is_stale, error ? &made : NULL);
    if (stale)
        *stale = is_stale;
    if (error && !url)
        *error = GIVE(made);
    char *text = url ? TqConcat(1, TqURLOf(url)->text, -1L) : NULL;
    if (url)
        CFRelease(url);
    return finish(self, text, nil);
}
+ (instancetype)URLByResolvingBookmarkData:(NSData *)data options:(NSURLBookmarkResolutionOptions)options relativeToURL:(NSURL *)relative
                       bookmarkDataIsStale:(BOOL *)stale error:(NSError **)error {
    return [[[self alloc] initByResolvingBookmarkData:data options:options relativeToURL:relative bookmarkDataIsStale:stale error:error] autorelease];
}
- (BOOL)startAccessingSecurityScopedResource { return CFURLStartAccessingSecurityScopedResource(SELF); }
- (void)stopAccessingSecurityScopedResource {}

@end

/* The methods of paths, which are the Foundation library's. */
@protocol TqPaths
- (NSString *)stringByStandardizingPath;
- (NSString *)stringByResolvingSymlinksInPath;
@end

@implementation NSURL (NSURLPathUtilities)

/* Another text under the same base. */
static NSURL *changed(NSURL *self, char *text) { return GIVE(TqURLCreate(NULL, text, URL->base)); }

+ (NSURL *)fileURLWithPathComponents:(NSArray *)parts {
    NSMutableString *path = [NSMutableString string];
    for (NSString *part in parts) {
        if ([path length] && ![path hasSuffix:@"/"])
            [path appendString:@"/"];
        [path appendString:part];
    }
    return [self fileURLWithPath:path];
}
- (NSArray *)pathComponents {
    NSString *path = [self path];
    if (!path)
        return nil;
    NSMutableArray *parts = [NSMutableArray array];
    if ([path hasPrefix:@"/"])
        [parts addObject:@"/"];
    for (NSString *part in [path componentsSeparatedByString:@"/"])
        if ([part length])
            [parts addObject:part];
    return parts;
}
- (NSString *)lastPathComponent { return GIVE(CFURLCopyLastPathComponent((CFURLRef)[self absoluteURL])); }
- (NSString *)pathExtension {
    if (![self path])
        return nil;
    NSString *extension = GIVE(CFURLCopyPathExtension((CFURLRef)[self absoluteURL]));
    return extension ? extension : @"";
}
- (NSURL *)URLByAppendingPathComponent:(NSString *)part {
    TQ_CHECK_NIL(part);
    char path[PATH_MAX];
    if (!TqURLIsFile(SELF))
        return changed(self, TqURLTextAppending(URL, (CFStringRef)part, TqAskTheDisk));
    NSURL *url = changed(self, TqURLTextAppending(URL, (CFStringRef)part, TqIsNoFolder));
    struct stat found;
    if (url && TqURLGetPath((CFURLRef)url, path, sizeof path) && stat(path, &found) == 0 && S_ISDIR(found.st_mode))
        return changed(self, TqURLTextAppending(URL, (CFStringRef)part, TqIsFolder));
    return url;
}
- (NSURL *)URLByAppendingPathComponent:(NSString *)part isDirectory:(BOOL)folder {
    TQ_CHECK_NIL(part);
    return changed(self, TqURLTextAppending(URL, (CFStringRef)part, folder ? TqIsFolder : TqIsNoFolder));
}
- (NSURL *)URLByDeletingLastPathComponent { return GIVE(CFURLCreateCopyDeletingLastPathComponent(NULL, SELF)); }
- (NSURL *)URLByAppendingPathExtension:(NSString *)extension {
    TQ_CHECK_NIL(extension);
    return GIVE(CFURLCreateCopyAppendingPathExtension(NULL, SELF, (CFStringRef)extension));
}
- (NSURL *)URLByDeletingPathExtension { return GIVE(CFURLCreateCopyDeletingPathExtension(NULL, SELF)); }

- (NSURL *)URLByStandardizingPath {
    return TqURLIsFile(SELF) ? [NSURL fileURLWithPath:[(id<TqPaths>)[self path] stringByStandardizingPath]] : self;
}
- (NSURL *)URLByResolvingSymlinksInPath {
    return TqURLIsFile(SELF) ? [NSURL fileURLWithPath:[(id<TqPaths>)[self path] stringByResolvingSymlinksInPath]] : self;
}

@end
