/* SPDX-License-Identifier: BSD-2-Clause */
/* The methods of data, strings, arrays and dictionaries that read and write files. */
#include <CoreFoundation/CFPropertyList.h>
#import <Foundation/FoundationErrors.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSData.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSError.h>
#import <Foundation/NSException.h>
#import <Foundation/NSString.h>
#import <Foundation/NSURL.h>
#import <Foundation/NSValue.h>

#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "TqAttributes.h"
#include "TqFiles.h"
#include "TqRuntime.h"
#include "TqText.h"

/* ---- The system */

bool TqFilePath(CFStringRef path, char bytes[PATH_MAX]) {
    return path && CFStringGetFileSystemRepresentation(path, bytes, PATH_MAX);
}

CFDataRef TqFileCopyData(const char *path) {
    int file = open(path, O_RDONLY | O_CLOEXEC);
    if (file < 0)
        return NULL;
    struct stat found;
    size_t length = 0, size = fstat(file, &found) == 0 && found.st_size > 0 ? (size_t)found.st_size + 1 : 4096;
    char *bytes = malloc(size);
    ssize_t count = bytes ? 1 : -1;
    /* What the system says of the length is a guess: a file may grow, and some have none. */
    while (count > 0) {
        if (length == size) {
            char *more = realloc(bytes, size *= 2);
            if (!more) {
                errno = ENOMEM;
                count = -1;
                break;
            }
            bytes = more;
        }
        count = read(file, bytes + length, size - length);
        if (count < 0 && errno == EINTR)
            count = 1;
        else if (count > 0)
            length += (size_t)count;
    }
    int error = errno;
    close(file);
    errno = error;
    if (count < 0) {
        free(bytes);
        return NULL;
    }
    return CFDataCreateWithBytesNoCopy(NULL, (UInt8 *)bytes, (CFIndex)length, kCFAllocatorMalloc);
}

static int write_all(int file, const char *bytes, size_t length) {
    while (length) {
        ssize_t count = write(file, bytes, length);
        if (count < 0 && errno != EINTR)
            return errno;
        if (count > 0)
            bytes += count, length -= (size_t)count;
    }
    return 0;
}

int TqFileWrite(const char *path, const void *bytes, size_t length, TqWriting how) {
    if (how != TqWriteAtomic) {
        int file = open(path, O_WRONLY | O_CREAT | O_CLOEXEC | (how == TqWriteNew ? O_EXCL : O_TRUNC), 0666);
        if (file < 0)
            return errno;
        int error = write_all(file, bytes, length);
        if (close(file) && !error)
            error = errno;
        return error;
    }
    char beside[PATH_MAX];
    const char *slash = strrchr(path, '/');
    int folder = slash ? (int)(slash + 1 - path) : 0, file = -1;
    static _Atomic unsigned number;
    if (!*path)
        return ENOENT;
    for (int tries = 0; file < 0 && tries < 100; tries++) {
        if (snprintf(beside, sizeof beside, "%.*s.tiqsi-%ld-%u", folder, path, (long)getpid(), number++) >= (int)sizeof beside)
            return ENAMETOOLONG;
        file = open(beside, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0666);
        if (file < 0 && errno != EEXIST)
            return errno;
    }
    if (file < 0)
        return EEXIST;
    struct stat old;
    if (stat(path, &old) == 0 && S_ISREG(old.st_mode))
        fchmod(file, old.st_mode & 07777);
    int error = write_all(file, bytes, length);
    if (close(file) && !error)
        error = errno;
    if (!error && rename(beside, path))
        error = errno;
    if (error)
        unlink(beside);
    return error;
}

/* ---- Errors */

static void tell(NSError **error, CFErrorRef made) {
    if (error)
        *error = [(NSError *)made autorelease];
    else
        CFRelease(made);
}
static void tell_encoding(NSError **error, NSInteger code, NSString *path, NSStringEncoding encoding) {
    NSMutableDictionary *info = [NSMutableDictionary dictionaryWithObject:path forKey:NSFilePathErrorKey];
    if (encoding)
        [info setObject:[NSNumber numberWithUnsignedLong:encoding] forKey:@"NSStringEncoding"];
    if (error)
        *error = [NSError errorWithDomain:NSCocoaErrorDomain code:code userInfo:info];
}
NSString *TqPathOfURL(NSURL *url, bool writing, NSError **error) {
    if ([url isFileURL] && [url path])
        return [url path];
    tell(error, TqCocoaErrorCreate(writing ? NSFileWriteUnsupportedSchemeError : NSFileReadUnknownError, NULL, (CFURLRef)url));
    return nil;
}
/* The caller releases it. */
static NSData *copy_file(NSString *path, NSError **error) {
    char bytes[PATH_MAX];
    if (![path length] || !TqFilePath((CFStringRef)path, bytes)) {
        tell(error, TqCocoaErrorCreate(NSFileReadInvalidFileNameError, NULL, NULL));
        return nil;
    }
    NSData *data = (NSData *)TqFileCopyData(bytes);
    if (!data && error)
        tell(error, TqFileErrorCreate(errno, false, (CFStringRef)path, (CFURLRef)[NSURL fileURLWithPath:path isDirectory:NO]));
    return data;
}
static BOOL write_file(NSString *path, NSData *data, TqWriting how, NSError **error) {
    char bytes[PATH_MAX];
    int failure = TqFilePath((CFStringRef)path, bytes) ? TqFileWrite(bytes, [data bytes], [data length], how) : ENAMETOOLONG;
    if (failure && error)
        tell(error, TqFileErrorCreate(failure, true, (CFStringRef)path, (CFURLRef)[NSURL fileURLWithPath:path isDirectory:NO]));
    return !failure;
}

/* ---- Data */

static void check(id self, SEL _cmd, id path) {
    if (!path)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: nil file argument", object_getClassName(self), sel_getName(_cmd));
}

@implementation NSData (TqFiles)
- (instancetype)initWithContentsOfFile:(NSString *)path options:(NSDataReadingOptions)options error:(NSError **)error {
    (void)options; /* whether to map it is a hint */
    check(self, _cmd, path);
    NSData *data = copy_file(path, error);
    if (!data) {
        [self release];
        return nil;
    }
    self = [self initWithData:data];
    [data release];
    return self;
}
- (instancetype)initWithContentsOfURL:(NSURL *)url options:(NSDataReadingOptions)options error:(NSError **)error {
    check(self, _cmd, url);
    NSString *path = TqPathOfURL(url, false, error);
    if (path)
        return [self initWithContentsOfFile:path options:options error:error];
    [self release];
    return nil;
}
- (instancetype)initWithContentsOfFile:(NSString *)path {
    if (path)
        return [self initWithContentsOfFile:path options:0 error:NULL];
    [self release];
    return nil;
}
- (instancetype)initWithContentsOfURL:(NSURL *)url { return [self initWithContentsOfURL:url options:0 error:NULL]; }
- (id)initWithContentsOfMappedFile:(NSString *)path { return [self initWithContentsOfFile:path]; }
+ (instancetype)dataWithContentsOfFile:(NSString *)path options:(NSDataReadingOptions)options error:(NSError **)error {
    return [[[self alloc] initWithContentsOfFile:path options:options error:error] autorelease];
}
+ (instancetype)dataWithContentsOfURL:(NSURL *)url options:(NSDataReadingOptions)options error:(NSError **)error {
    return [[[self alloc] initWithContentsOfURL:url options:options error:error] autorelease];
}
+ (instancetype)dataWithContentsOfFile:(NSString *)path { return [[[self alloc] initWithContentsOfFile:path] autorelease]; }
+ (instancetype)dataWithContentsOfURL:(NSURL *)url { return [[[self alloc] initWithContentsOfURL:url] autorelease]; }
+ (id)dataWithContentsOfMappedFile:(NSString *)path { return [self dataWithContentsOfFile:path]; }

- (BOOL)writeToFile:(NSString *)path options:(NSDataWritingOptions)options error:(NSError **)error {
    check(self, _cmd, path);
    if (options & NSDataWritingAtomic && options & NSDataWritingWithoutOverwriting)
        TqRaise(TqInvalidArgument, "*** -[%s %s]: a file cannot be replaced and not be overwritten", object_getClassName(self), sel_getName(_cmd));
    return write_file(path, self, options & NSDataWritingAtomic ? TqWriteAtomic : options & NSDataWritingWithoutOverwriting ? TqWriteNew : TqWriteInPlace,
                      error);
}
- (BOOL)writeToURL:(NSURL *)url options:(NSDataWritingOptions)options error:(NSError **)error {
    NSString *path = TqPathOfURL(url, true, error);
    return path && [self writeToFile:path options:options error:error];
}
- (BOOL)writeToFile:(NSString *)path atomically:(BOOL)atomic {
    return path && [self writeToFile:path options:atomic ? NSDataWritingAtomic : 0 error:NULL];
}
- (BOOL)writeToURL:(NSURL *)url atomically:(BOOL)atomic { return [self writeToURL:url options:atomic ? NSDataWritingAtomic : 0 error:NULL]; }
@end

/* ---- Strings */

#define ENCODING_ATTRIBUTE "com.apple.TextEncoding" /* the name, a semicolon and the number of CoreFoundation */

static NSString *decode(NSData *data, NSStringEncoding encoding) {
    const uint8_t *bytes = [data bytes];
    NSUInteger length = [data length], mark = encoding == NSUTF8StringEncoding && length >= 3 && !memcmp(bytes, "\xEF\xBB\xBF", 3) ? 3 : 0;
    return [(NSString *)CFStringCreateWithBytes(NULL, bytes + mark, (CFIndex)(length - mark), TqEncodingFromNS(encoding), true) autorelease];
}
/* By the mark, by what the file says, or UTF-8 if it is that. 0 if none is known. */
static NSStringEncoding guess(NSString *path, NSData *data) {
    const uint8_t *bytes = [data bytes];
    NSUInteger length = [data length];
    if (length >= 4 && (!memcmp(bytes, "\xFF\xFE\0\0", 4) || !memcmp(bytes, "\0\0\xFE\xFF", 4)))
        return NSUTF32StringEncoding;
    if (length >= 2 && (!memcmp(bytes, "\xFF\xFE", 2) || !memcmp(bytes, "\xFE\xFF", 2)))
        return NSUnicodeStringEncoding;
    char where[PATH_MAX], said[128];
    ssize_t count = TqFilePath((CFStringRef)path, where) ? TqAttributeGet(where, ENCODING_ATTRIBUTE, said, sizeof said - 1) : -1;
    if (count > 0 && count < (ssize_t)sizeof said) {
        said[count] = 0;
        const char *number = strchr(said, ';');
        CFStringEncoding encoding = number ? (CFStringEncoding)strtoul(number + 1, NULL, 10) : kCFStringEncodingInvalidId;
        if (number && CFStringIsEncodingAvailable(encoding))
            return CFStringConvertEncodingToNSStringEncoding(encoding);
    }
    return decode(data, NSUTF8StringEncoding) ? NSUTF8StringEncoding : 0;
}

/* What the string is made of, or nil. */
static NSString *read_string(NSString *path, NSStringEncoding *encoding, bool given, NSError **error) {
    NSData *data = [copy_file(path, error) autorelease];
    if (!data)
        return nil;
    if (!given && !(*encoding = guess(path, data))) {
        tell_encoding(error, NSFileReadUnknownStringEncodingError, path, 0);
        return nil;
    }
    NSString *text = decode(data, *encoding);
    if (!text)
        tell_encoding(error, NSFileReadInapplicableStringEncodingError, path, *encoding);
    return text;
}

@implementation NSString (TqFiles)
static id with_text(NSString *self, NSString *text) {
    if (text)
        return [self initWithString:text];
    [self release];
    return nil;
}
- (instancetype)initWithContentsOfFile:(NSString *)path encoding:(NSStringEncoding)encoding error:(NSError **)error {
    check(self, _cmd, path);
    return with_text(self, read_string(path, &encoding, true, error));
}
- (instancetype)initWithContentsOfFile:(NSString *)path usedEncoding:(NSStringEncoding *)used error:(NSError **)error {
    check(self, _cmd, path);
    NSStringEncoding encoding = 0;
    NSString *text = read_string(path, &encoding, false, error);
    if (text && used)
        *used = encoding;
    return with_text(self, text);
}
- (instancetype)initWithContentsOfURL:(NSURL *)url encoding:(NSStringEncoding)encoding error:(NSError **)error {
    NSString *path = TqPathOfURL(url, false, error);
    return path ? [self initWithContentsOfFile:path encoding:encoding error:error] : with_text(self, nil);
}
- (instancetype)initWithContentsOfURL:(NSURL *)url usedEncoding:(NSStringEncoding *)used error:(NSError **)error {
    NSString *path = TqPathOfURL(url, false, error);
    return path ? [self initWithContentsOfFile:path usedEncoding:used error:error] : with_text(self, nil);
}
- (id)initWithContentsOfFile:(NSString *)path {
    NSData *data = path ? [copy_file(path, NULL) autorelease] : nil;
    NSStringEncoding encoding = data ? guess(path, data) : 0;
    return with_text(self, data ? decode(data, encoding ? encoding : [NSString defaultCStringEncoding]) : nil);
}
- (id)initWithContentsOfURL:(NSURL *)url { return [self initWithContentsOfFile:TqPathOfURL(url, false, NULL)]; }
+ (instancetype)stringWithContentsOfFile:(NSString *)path encoding:(NSStringEncoding)encoding error:(NSError **)error {
    return [[[self alloc] initWithContentsOfFile:path encoding:encoding error:error] autorelease];
}
+ (instancetype)stringWithContentsOfFile:(NSString *)path usedEncoding:(NSStringEncoding *)used error:(NSError **)error {
    return [[[self alloc] initWithContentsOfFile:path usedEncoding:used error:error] autorelease];
}
+ (instancetype)stringWithContentsOfURL:(NSURL *)url encoding:(NSStringEncoding)encoding error:(NSError **)error {
    return [[[self alloc] initWithContentsOfURL:url encoding:encoding error:error] autorelease];
}
+ (instancetype)stringWithContentsOfURL:(NSURL *)url usedEncoding:(NSStringEncoding *)used error:(NSError **)error {
    return [[[self alloc] initWithContentsOfURL:url usedEncoding:used error:error] autorelease];
}
+ (id)stringWithContentsOfFile:(NSString *)path { return [[[self alloc] initWithContentsOfFile:path] autorelease]; }
+ (id)stringWithContentsOfURL:(NSURL *)url { return [[[self alloc] initWithContentsOfURL:url] autorelease]; }

- (BOOL)writeToFile:(NSString *)path atomically:(BOOL)atomic encoding:(NSStringEncoding)encoding error:(NSError **)error {
    check(self, _cmd, path);
    NSData *data = [self dataUsingEncoding:encoding];
    if (!data) {
        tell_encoding(error, NSFileWriteInapplicableStringEncodingError, path, encoding);
        return NO;
    }
    if (!write_file(path, data, atomic ? TqWriteAtomic : TqWriteInPlace, error))
        return NO;
    CFStringEncoding known = TqEncodingFromNS(encoding);
    NSString *name = [(NSString *)CFStringConvertEncodingToIANACharSetName(known) lowercaseString];
    const char *said = name ? [[NSString stringWithFormat:@"%@;%u", name, (unsigned)known] UTF8String] : NULL;
    char where[PATH_MAX];
    if (said && TqFilePath((CFStringRef)path, where))
        TqAttributeSet(where, ENCODING_ATTRIBUTE, said, strlen(said)); /* a volume without attributes is no failure */
    return YES;
}
- (BOOL)writeToURL:(NSURL *)url atomically:(BOOL)atomic encoding:(NSStringEncoding)encoding error:(NSError **)error {
    NSString *path = TqPathOfURL(url, true, error);
    return path && [self writeToFile:path atomically:atomic encoding:encoding error:error];
}
- (BOOL)writeToFile:(NSString *)path atomically:(BOOL)atomic {
    NSStringEncoding encoding = [self canBeConvertedToEncoding:[NSString defaultCStringEncoding]] ? [NSString defaultCStringEncoding] : NSUnicodeStringEncoding;
    return path && [self writeToFile:path atomically:atomic encoding:encoding error:NULL];
}
- (BOOL)writeToURL:(NSURL *)url atomically:(BOOL)atomic { return [self writeToFile:TqPathOfURL(url, true, NULL) atomically:atomic]; }

/* ---- Property lists in strings */

- (id)propertyList {
    CFErrorRef error = NULL;
    NSData *data = [self dataUsingEncoding:NSUTF8StringEncoding];
    id list = [(id)CFPropertyListCreateWithData(NULL, (CFDataRef)data, 0, NULL, &error) autorelease];
    if (list)
        return list;
    [(NSError *)error autorelease];
    @throw [NSException exceptionWithName:NSParseErrorException reason:[[(NSError *)error userInfo] objectForKey:NSDebugDescriptionErrorKey] userInfo:nil];
}
- (NSDictionary *)propertyListFromStringsFileFormat {
    id list = [(id)CFPropertyListCreateWithData(NULL, (CFDataRef)[self dataUsingEncoding:NSUTF8StringEncoding], 0, NULL, NULL) autorelease];
    return [list isKindOfClass:[NSDictionary class]] ? list : nil;
}
@end

/* ---- Containers */

static id read_list(Class kind, NSString *path, NSError **error) {
    NSData *data = [copy_file(path, error) autorelease];
    if (!data)
        return nil;
    CFErrorRef made = NULL;
    id list = [(id)CFPropertyListCreateWithData(NULL, (CFDataRef)data, 0, NULL, &made) autorelease];
    if (made)
        CFRelease(made);
    if ([list isKindOfClass:kind])
        return list;
    if (error)
        *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFileReadCorruptFileError
                                 userInfo:@{NSDebugDescriptionErrorKey : [NSString stringWithFormat:@"%@ has no property list of this kind.", path]}];
    return nil;
}
static BOOL write_list(id list, NSString *path, TqWriting how, NSError **error) {
    CFErrorRef made = NULL;
    NSData *data = [(NSData *)CFPropertyListCreateData(NULL, (CFPropertyListRef)list, kCFPropertyListXMLFormat_v1_0, 0, error ? &made : NULL) autorelease];
    if (made)
        *error = [(NSError *)made autorelease];
    return data && write_file(path, data, how, error);
}

#define MAKER(KIND, INIT)                                                                  \
    static id INIT(id self, id given) {                                                              \
        if (given)                                                                                  \
            return [self initWith##KIND:given];                                                      \
        [self release];                                                                             \
        return nil;                                                                                 \
    }
MAKER(Array, array_from)
MAKER(Dictionary, dictionary_from)

#define OF_FILES(KIND, INIT, NAME)                                                                  \
    -(instancetype)initWithContentsOfURL:(NSURL *)url error:(NSError **)error {                     \
        NSString *path = TqPathOfURL(url, false, error);                                            \
        return INIT(self, path ? read_list([NS##KIND class], path, error) : nil);                   \
    }                                                                                               \
    -(instancetype)initWithContentsOfFile:(NSString *)path {                                        \
        return INIT(self, path ? read_list([NS##KIND class], path, NULL) : nil);                    \
    }                                                                                               \
    -(instancetype)initWithContentsOfURL:(NSURL *)url { return [self initWithContentsOfURL:url error:NULL]; } \
    +(instancetype)NAME##WithContentsOfFile:(NSString *)path { return [[[self alloc] initWithContentsOfFile:path] autorelease]; } \
    +(instancetype)NAME##WithContentsOfURL:(NSURL *)url { return [[[self alloc] initWithContentsOfURL:url] autorelease]; } \
    +(NS##KIND *)NAME##WithContentsOfURL:(NSURL *)url error:(NSError **)error {                     \
        return [[[self alloc] initWithContentsOfURL:url error:error] autorelease];                  \
    }                                                                                               \
    -(BOOL)writeToFile:(NSString *)path atomically:(BOOL)atomic {                                   \
        return path && write_list(self, path, atomic ? TqWriteAtomic : TqWriteInPlace, NULL);       \
    }                                                                                               \
    -(BOOL)writeToURL:(NSURL *)url atomically:(BOOL)atomic { return [self writeToFile:TqPathOfURL(url, true, NULL) atomically:atomic]; } \
    -(BOOL)writeToURL:(NSURL *)url error:(NSError **)error {                                        \
        NSString *path = TqPathOfURL(url, true, error);                                             \
        return path && write_list(self, path, TqWriteAtomic, error);                                \
    }

@implementation NSArray (TqFiles)
OF_FILES(Array, array_from, array)
@end

@implementation NSDictionary (TqFiles)
OF_FILES(Dictionary, dictionary_from, dictionary)
@end
