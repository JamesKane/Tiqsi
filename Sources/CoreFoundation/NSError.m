/* SPDX-License-Identifier: BSD-2-Clause */
/* NSError and CFError (docs/lld/errors-and-notices.md §1). */
#include <CoreFoundation/CFError.h>
#import <Foundation/FoundationErrors.h>
#import <Foundation/NSArray.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSError.h>
#import <Foundation/NSString.h>

#include <pthread.h>
#include <stdio.h>
#include <string.h>
#ifdef __APPLE__
#include <mach/mach_error.h>
#endif

#include "TqInternal.h"
#include "TqRuntime.h"

/* One constant under Foundation's name and CoreFoundation's. */
#define TEXT(NAME, TYPE, CF_NAME, CF_TYPE, VALUE)                                                   \
    TYPE const NAME = @VALUE;                                                                       \
    const CF_TYPE CF_NAME = CFSTR(VALUE)
TEXT(NSCocoaErrorDomain, NSErrorDomain, kCFErrorDomainCocoa, CFErrorDomain, "NSCocoaErrorDomain");
TEXT(NSPOSIXErrorDomain, NSErrorDomain, kCFErrorDomainPOSIX, CFErrorDomain, "NSPOSIXErrorDomain");
TEXT(NSOSStatusErrorDomain, NSErrorDomain, kCFErrorDomainOSStatus, CFErrorDomain, "NSOSStatusErrorDomain");
TEXT(NSMachErrorDomain, NSErrorDomain, kCFErrorDomainMach, CFErrorDomain, "NSMachErrorDomain");
TEXT(NSUnderlyingErrorKey, NSErrorUserInfoKey, kCFErrorUnderlyingErrorKey, CFStringRef, "NSUnderlyingError");
TEXT(NSLocalizedDescriptionKey, NSErrorUserInfoKey, kCFErrorLocalizedDescriptionKey, CFStringRef, "NSLocalizedDescription");
TEXT(NSLocalizedFailureReasonErrorKey, NSErrorUserInfoKey, kCFErrorLocalizedFailureReasonKey, CFStringRef, "NSLocalizedFailureReason");
TEXT(NSLocalizedFailureErrorKey, NSErrorUserInfoKey, kCFErrorLocalizedFailureKey, CFStringRef, "NSLocalizedFailure");
TEXT(NSLocalizedRecoverySuggestionErrorKey, NSErrorUserInfoKey, kCFErrorLocalizedRecoverySuggestionKey, CFStringRef,
     "NSLocalizedRecoverySuggestion");
TEXT(NSURLErrorKey, NSErrorUserInfoKey, kCFErrorURLKey, CFStringRef, "NSURL");
TEXT(NSFilePathErrorKey, NSErrorUserInfoKey, kCFErrorFilePathKey, CFStringRef, "NSFilePath");
const CFStringRef kCFErrorDescriptionKey = CFSTR("NSDescription");
NSErrorUserInfoKey const NSMultipleUnderlyingErrorsKey = @"NSMultipleUnderlyingErrorsKey";
NSErrorUserInfoKey const NSLocalizedRecoveryOptionsErrorKey = @"NSLocalizedRecoveryOptions";
NSErrorUserInfoKey const NSRecoveryAttempterErrorKey = @"NSRecoveryAttempter";
NSErrorUserInfoKey const NSHelpAnchorErrorKey = @"NSHelpAnchor";
NSErrorUserInfoKey const NSDebugDescriptionErrorKey = @"NSDebugDescription";

/* ---- What the library says of its own errors. The sentences are ours. */

/* NSURL's. */
@interface NSObject (TqPath)
- (NSString *)path;
@end

typedef struct {
    short code;
    const char *failed; /* "The file “x” couldn’t be opened", or a whole sentence if there is no reason */
    const char *reason; /* after "because" and, with a capital, by itself */
} TqCocoaText;

static const TqCocoaText cocoa_texts[] = {
    {NSFileNoSuchFileError, "found", "it doesn’t exist"},
    {NSFileLockingError, "locked", NULL},
    {NSFileReadUnknownError, "opened", NULL},
    {NSFileReadNoPermissionError, "opened", "you don’t have permission to view it"},
    {NSFileReadInvalidFileNameError, "opened", "its name is invalid"},
    {NSFileReadCorruptFileError, "opened", "it isn’t in the correct format"},
    {NSFileReadNoSuchFileError, "opened", "it doesn’t exist"},
    {NSFileReadInapplicableStringEncodingError, "opened", "its text isn’t in the text encoding asked for"},
    {NSFileReadUnsupportedSchemeError, "opened", "this type of URL isn’t supported"},
    {NSFileReadTooLargeError, "opened", "it is too large"},
    {NSFileReadUnknownStringEncodingError, "opened", "its text encoding couldn’t be determined"},
    {NSFileWriteUnknownError, "saved", NULL},
    {NSFileWriteNoPermissionError, "saved", "you don’t have permission"},
    {NSFileWriteInvalidFileNameError, "saved", "its name is invalid"},
    {NSFileWriteFileExistsError, "saved", "there is already a file with this name"},
    {NSFileWriteInapplicableStringEncodingError, "saved", "the text encoding asked for can’t hold its text"},
    {NSFileWriteUnsupportedSchemeError, "saved", "this type of URL isn’t supported"},
    {NSFileWriteOutOfSpaceError, "saved", "there isn’t enough space"},
    {NSFileWriteVolumeReadOnlyError, "saved", "the volume is read only"},
    {NSKeyValueValidationError, "The value is invalid.", NULL},
    {NSFormattingError, "The value is invalid.", NULL},
    {NSUserCancelledError, "The operation was cancelled.", NULL},
    {NSFeatureUnsupportedError, "The operation isn’t supported.", NULL},
    {NSPropertyListReadCorruptError, "The data isn’t in the correct format.", NULL},
    {NSPropertyListReadUnknownVersionError, "The data is in a format of an unknown version.", NULL},
    {NSPropertyListReadStreamError, "The source of the data couldn’t be read.", NULL},
    {NSPropertyListWriteStreamError, "The data couldn’t be written to its destination.", NULL},
    {NSPropertyListWriteInvalidError, "The data can’t be written in this format.", NULL},
    {NSCoderReadCorruptError, "The data isn’t in the correct format.", NULL},
    {NSCoderValueNotFoundError, "The data is missing.", NULL},
    {NSCoderInvalidValueError, "The data can’t be written in this format.", NULL},
};

static const TqCocoaText *cocoa_text(NSError *error) {
    if ([[error domain] isEqualToString:NSCocoaErrorDomain])
        for (size_t i = 0; i < sizeof cocoa_texts / sizeof *cocoa_texts; i++)
            if (cocoa_texts[i].code == [error code])
                return &cocoa_texts[i];
    return NULL;
}
static bool is_sentence(const TqCocoaText *text) { return *text->failed >= 'A' && *text->failed <= 'Z'; }

static NSString *cocoa_description(NSError *error) {
    const TqCocoaText *text = cocoa_text(error);
    if (!text)
        return nil;
    NSString *value = [error code] == NSFormattingError ? [[error userInfo] objectForKey:@"NSInvalidValue"] : nil;
    if (value)
        return [NSString stringWithFormat:@"The value “%@” is invalid.", value];
    if (is_sentence(text))
        return [NSString stringWithUTF8String:text->failed];
    NSString *path = [[error userInfo] objectForKey:NSFilePathErrorKey];
    if (!path)
        path = [[[error userInfo] objectForKey:NSURLErrorKey] path];
    NSMutableString *result = [NSMutableString stringWithString:@"The file "];
    if ([path length]) {
        NSRange slash = [path rangeOfString:@"/" options:NSBackwardsSearch];
        [result appendFormat:@"“%@” ", slash.length ? [path substringFromIndex:NSMaxRange(slash)] : path];
    }
    [result appendFormat:@"couldn’t be %@", [NSString stringWithUTF8String:text->failed]];
    if (text->reason)
        [result appendFormat:@" because %@", [NSString stringWithUTF8String:text->reason]];
    [result appendString:@"."];
    return result;
}

/* What the system calls the error. known says whether it does. */
static NSString *system_text(NSError *error, bool *known) {
    NSString *domain = [error domain];
    *known = false;
    if ([domain isEqualToString:NSPOSIXErrorDomain]) {
        char text[128];
#ifdef __linux__
        extern int __xpg_strerror_r(int, char *, size_t); /* what strerror_r is elsewhere */
        *known = __xpg_strerror_r((int)[error code], text, sizeof text) == 0;
#else
        *known = strerror_r((int)[error code], text, sizeof text) == 0;
#endif
        return [NSString stringWithUTF8String:text];
    }
#ifdef __APPLE__
    if ([domain isEqualToString:NSMachErrorDomain])
        return [NSString stringWithUTF8String:mach_error_string((mach_error_t)[error code])];
#endif
    return nil;
}

/* ---- Providers */

typedef id (^TqProvider)(NSError *, NSErrorUserInfoKey);
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static NSMutableDictionary *providers;

static TqProvider provider_of(NSString *domain) {
    pthread_mutex_lock(&lock);
    TqProvider provider = [[providers objectForKey:domain] retain];
    pthread_mutex_unlock(&lock);
    return [provider autorelease];
}

/* What the user info has, or else the domain's provider. */
static id value_for(NSError *error, NSString *key) {
    id value = [[error userInfo] objectForKey:key];
    if (value)
        return value;
    TqProvider provider = provider_of([error domain]);
    return provider ? provider(error, key) : nil;
}

@implementation NSError {
    NSString *_domain;
    NSInteger _code;
    NSDictionary *_userInfo;
}

- (instancetype)init { return [self initWithDomain:nil code:0 userInfo:nil]; }
- (instancetype)initWithDomain:(NSErrorDomain)domain code:(NSInteger)code userInfo:(NSDictionary *)info {
    if (!domain)
        TqRaise(TqInvalidArgument, "Invalid domain=nil in -[%s %s]", object_getClassName(self), sel_getName(_cmd));
    self = [super init];
    if (self) {
        _domain = [domain copy];
        _code = code;
        _userInfo = [info copy];
    }
    return self;
}
- (void)dealloc {
    [_domain release];
    [_userInfo release];
    [super dealloc];
}
+ (instancetype)errorWithDomain:(NSErrorDomain)domain code:(NSInteger)code userInfo:(NSDictionary *)info {
    return [[[self alloc] initWithDomain:domain code:code userInfo:info] autorelease];
}
- (CFTypeID)tq_typeID { return TqTypeError; }
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}

- (NSErrorDomain)domain { return _domain; }
- (NSInteger)code { return _code; }
- (NSDictionary *)userInfo { return _userInfo ? _userInfo : [NSDictionary dictionary]; }

- (NSString *)localizedFailureReason {
    NSString *reason = value_for(self, NSLocalizedFailureReasonErrorKey);
    if (reason)
        return reason;
    const TqCocoaText *text = cocoa_text(self);
    if (text && !is_sentence(text) && text->reason) {
        NSString *lower = [NSString stringWithUTF8String:text->reason];
        return [NSString stringWithFormat:@"%@%@.", [[lower substringToIndex:1] uppercaseString], [lower substringFromIndex:1]];
    }
    bool known;
    reason = system_text(self, &known);
    return known ? reason : nil;
}

- (NSString *)localizedDescription {
    NSString *text = value_for(self, NSLocalizedDescriptionKey);
    if (text)
        return text;
    NSString *failure = value_for(self, NSLocalizedFailureErrorKey), *reason = nil;
    if (failure) {
        reason = [self localizedFailureReason];
        return reason ? [NSString stringWithFormat:@"%@ %@", failure, reason] : failure;
    }
    text = cocoa_description(self);
    if (text)
        return text;
    reason = [self localizedFailureReason];
    if (reason)
        return [NSString stringWithFormat:@"The operation couldn’t be completed. %@", reason];

    NSString *domain = [self domain], *name = domain;
    static NSString *const names[][2] = {{@"NSCocoaErrorDomain", @"Cocoa"}, {@"NSPOSIXErrorDomain", @"POSIX"},
                                         {@"NSOSStatusErrorDomain", @"OSStatus"}, {@"NSMachErrorDomain", @"Mach"}};
    for (size_t i = 0; i < sizeof names / sizeof *names; i++)
        if ([domain isEqualToString:names[i][0]])
            name = names[i][1];
    bool known;
    NSString *what = value_for(self, (NSString *)kCFErrorDescriptionKey);
    if (!what)
        what = system_text(self, &known);
    return what ? [NSString stringWithFormat:@"The operation couldn’t be completed. (%@ error %ld - %@)", name, [self code], what]
                : [NSString stringWithFormat:@"The operation couldn’t be completed. (%@ error %ld.)", name, [self code]];
}

- (NSString *)localizedRecoverySuggestion { return value_for(self, NSLocalizedRecoverySuggestionErrorKey); }
- (NSArray *)localizedRecoveryOptions { return value_for(self, NSLocalizedRecoveryOptionsErrorKey); }
- (id)recoveryAttempter { return value_for(self, NSRecoveryAttempterErrorKey); }
- (NSString *)helpAnchor { return value_for(self, NSHelpAnchorErrorKey); }
- (NSArray *)underlyingErrors {
    NSMutableArray *errors = [NSMutableArray array];
    id one = value_for(self, NSUnderlyingErrorKey);
    if (one)
        [errors addObject:one];
    [errors addObjectsFromArray:value_for(self, NSMultipleUnderlyingErrorsKey)];
    return errors;
}

- (BOOL)isEqual:(id)object {
    if (self == object)
        return YES;
    return [object isKindOfClass:[NSError class]] && [object code] == [self code] && [[object domain] isEqualToString:[self domain]]
        && [[object userInfo] isEqualToDictionary:[self userInfo]];
}
- (NSUInteger)hash { return [[self domain] hash] + (NSUInteger)[self code]; }

- (NSString *)description {
    NSString *what = value_for(self, NSDebugDescriptionErrorKey);
    bool known;
    if (!what)
        what = value_for(self, (NSString *)kCFErrorDescriptionKey);
    if (!what)
        what = value_for(self, NSLocalizedDescriptionKey);
    if (!what)
        what = value_for(self, NSLocalizedFailureReasonErrorKey);
    if (!what)
        what = cocoa_description(self);
    if (!what)
        what = system_text(self, &known);
    NSMutableString *text = [NSMutableString stringWithFormat:@"Error Domain=%@ Code=%ld \"%@\"", [self domain], [self code], what];
    NSDictionary *info = [self userInfo];
    if (![info count])
        return text;
    [text appendString:@" UserInfo={"];
    const char *between = "";
    id under = [info objectForKey:NSUnderlyingErrorKey];
    if (under) {
        [text appendFormat:@"%@=%p {%@}", NSUnderlyingErrorKey, (void *)under, under];
        between = ", ";
    }
    for (NSString *key in info) {
        if (under && [key isEqual:NSUnderlyingErrorKey])
            continue;
        [text appendFormat:@"%s%@=%@", between, key, [info objectForKey:key]];
        between = ", ";
    }
    [text appendString:@"}"];
    return text;
}

+ (void)setUserInfoValueProviderForDomain:(NSErrorDomain)domain provider:(id (^)(NSError *, NSErrorUserInfoKey))provider {
    TqProvider copy = [provider copy];
    pthread_mutex_lock(&lock);
    if (!providers)
        providers = [[NSMutableDictionary alloc] init];
    TqProvider old = [[providers objectForKey:domain] retain];
    if (copy)
        [providers setObject:copy forKey:domain];
    else
        [providers removeObjectForKey:domain];
    pthread_mutex_unlock(&lock);
    [old release];
    [copy release];
}
+ (id (^)(NSError *, NSErrorUserInfoKey))userInfoValueProviderForDomain:(NSErrorDomain)domain { return provider_of(domain); }

@end

/* ---- CFError */

#define ERROR(E) ((NSError *)(E))

CFTypeID CFErrorGetTypeID(void) { return TqTypeError; }
CFErrorRef CFErrorCreate(CFAllocatorRef allocator, CFErrorDomain domain, CFIndex code, CFDictionaryRef info) {
    (void)allocator;
    return (CFErrorRef)[[NSError alloc] initWithDomain:(NSString *)domain code:code userInfo:(NSDictionary *)info];
}
CFErrorRef CFErrorCreateWithUserInfoKeysAndValues(CFAllocatorRef allocator, CFErrorDomain domain, CFIndex code, const void *const *keys,
                                                  const void *const *values, CFIndex count) {
    NSDictionary *info = [[NSDictionary alloc] initWithObjects:(const id *)values forKeys:(const id *)keys count:(NSUInteger)count];
    CFErrorRef error = CFErrorCreate(allocator, domain, code, (CFDictionaryRef)info);
    [info release];
    return error;
}
CFErrorDomain CFErrorGetDomain(CFErrorRef error) { return (CFErrorDomain)[ERROR(error) domain]; }
CFIndex CFErrorGetCode(CFErrorRef error) { return [ERROR(error) code]; }
CFDictionaryRef CFErrorCopyUserInfo(CFErrorRef error) { return (CFDictionaryRef)[[ERROR(error) userInfo] retain]; }
CFStringRef CFErrorCopyDescription(CFErrorRef error) { return (CFStringRef)[[ERROR(error) localizedDescription] copy]; }
CFStringRef CFErrorCopyFailureReason(CFErrorRef error) { return (CFStringRef)[[ERROR(error) localizedFailureReason] copy]; }
CFStringRef CFErrorCopyRecoverySuggestion(CFErrorRef error) { return (CFStringRef)[[ERROR(error) localizedRecoverySuggestion] copy]; }
