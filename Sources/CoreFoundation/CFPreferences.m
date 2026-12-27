/* SPDX-License-Identifier: BSD-2-Clause */
/* Preferences (docs/lld/preferences.md). */
#import <Foundation/NSArray.h>
#import <Foundation/NSData.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSNull.h>
#import <Foundation/NSString.h>

#include <CoreFoundation/CFBundle.h>
#include <dispatch/dispatch.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#include "TqFiles.h"
#include "TqFolders.h"
#include "TqPreferences.h"
#include "TqPropertyList.h"
#include "TqSystem.h"

const CFStringRef kCFPreferencesAnyApplication = CFSTR("kCFPreferencesAnyApplication");
const CFStringRef kCFPreferencesCurrentApplication = CFSTR("kCFPreferencesCurrentApplication");
const CFStringRef kCFPreferencesAnyHost = CFSTR("kCFPreferencesAnyHost");
const CFStringRef kCFPreferencesCurrentHost = CFSTR("kCFPreferencesCurrentHost");
const CFStringRef kCFPreferencesAnyUser = CFSTR("kCFPreferencesAnyUser");
const CFStringRef kCFPreferencesCurrentUser = CFSTR("kCFPreferencesCurrentUser");

/* ---- One file (§2). All of it under the lock. */

typedef struct Domain {
    struct Domain *next;
    char *path;
    NSDictionary *held;           /* what the file had; nil if there is no file */
    NSMutableDictionary *changes; /* NSNull for a key that was removed */
    bool replaces;                /* the changes are all that the file will have */
    struct timespec modified;
    off_t size;
    ino_t number;
    int64_t asked; /* when the date was asked for, in nanoseconds */
} Domain;

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static Domain *domains;
static bool write_is_due;
static NSMutableDictionary *suites; /* lists of names, by application */
static NSDictionary *arguments, *registered;

enum { NOT_ASKED_AGAIN = 100000000 };

static int64_t now(void) {
    struct timespec time;
    clock_gettime(CLOCK_MONOTONIC, &time);
    return time.tv_sec * INT64_C(1000000000) + time.tv_nsec;
}

/* Reads the file if it is not the one that was read last. */
static void look(Domain *domain, bool surely) {
    int64_t time = now();
    if (!surely && domain->asked && time - domain->asked < NOT_ASKED_AGAIN)
        return;
    domain->asked = time;
    struct stat file;
    if (stat(domain->path, &file)) {
        [domain->held release];
        domain->held = nil;
        domain->number = 0;
        return;
    }
#ifdef __APPLE__
    struct timespec modified = file.st_mtimespec;
#else
    struct timespec modified = file.st_mtim;
#endif
    if (domain->held && file.st_ino == domain->number && file.st_size == domain->size && modified.tv_sec == domain->modified.tv_sec &&
        modified.tv_nsec == domain->modified.tv_nsec)
        return;
    domain->number = file.st_ino;
    domain->size = file.st_size;
    domain->modified = modified;
    CFDataRef data = TqFileCopyData(domain->path);
    id list = data && CFDataGetLength(data) ? TqListRead((NSData *)data, kCFPropertyListImmutable, NULL, NULL) : nil;
    if (data)
        CFRelease(data);
    [domain->held release];
    if ([list isKindOfClass:[NSDictionary class]]) {
        domain->held = list;
    } else {
        [list release];
        domain->held = [[NSDictionary alloc] init];
    }
}

static id value_of(Domain *domain, id key) {
    id value = [domain->changes objectForKey:key];
    if (value)
        return value == [NSNull null] ? nil : value;
    return domain->replaces ? nil : [domain->held objectForKey:key];
}

/* The file's contents with the changes, or nil if there is neither. */
static NSDictionary *whole(Domain *domain) {
    if (!domain->changes)
        return domain->held;
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    if (domain->held && !domain->replaces)
        [result addEntriesFromDictionary:domain->held];
    for (id key in domain->changes) {
        id value = [domain->changes objectForKey:key];
        if (value == [NSNull null])
            [result removeObjectForKey:key];
        else
            [result setObject:value forKey:key];
    }
    return result;
}

static bool make_folder(char *path, mode_t mode) {
    if (mkdir(path, mode) == 0 || errno == EEXIST)
        return true;
    char *slash = strrchr(path, '/');
    if (errno != ENOENT || !slash || slash == path)
        return false;
    *slash = 0;
    bool made = make_folder(path, mode);
    *slash = '/';
    return made && (mkdir(path, mode) == 0 || errno == EEXIST);
}

/* §3. False if the changes could not be written. */
static bool save(Domain *domain) {
    if (!domain->changes)
        return true;
    char folder[PATH_MAX];
    snprintf(folder, sizeof folder, "%s", domain->path);
    *strrchr(folder, '/') = 0;
    if (!make_folder(folder, 0700))
        return false;
    int held = open(*folder ? folder : "/", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (held < 0)
        return false;
    while (flock(held, LOCK_EX) && errno == EINTR)
        ;
    bool saved = false;
    @autoreleasepool {
        look(domain, true);
        NSData *data = TqListWriteBinary(whole(domain));
        /* a new file takes its mode from this one, which stands for an empty domain */
        int new = open(domain->path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
        if (new >= 0)
            close(new);
        saved = data && TqFileWrite(domain->path, [data bytes], [data length], TqWriteAtomic) == 0;
        if (saved) {
            [domain->changes release];
            domain->changes = nil;
            domain->replaces = false;
            look(domain, true);
        }
    }
    close(held);
    return saved;
}

static bool save_all(void) {
    bool saved = true;
    for (Domain *each = domains; each; each = each->next)
        saved &= save(each);
    return saved;
}
static void save_later(void *unused) {
    (void)unused;
    pthread_mutex_lock(&lock);
    write_is_due = false;
    save_all();
    pthread_mutex_unlock(&lock);
}
static void save_at_exit(void) { save_later(NULL); }

static void change(Domain *domain, id key, id value) {
    if (!domain->changes)
        domain->changes = [[NSMutableDictionary alloc] init];
    if (key)
        [domain->changes setObject:value ? value : [NSNull null] forKey:key];
    if (write_is_due)
        return;
    static bool registered_exit;
    if (!registered_exit)
        atexit(save_at_exit);
    registered_exit = write_is_due = true;
    dispatch_after_f(dispatch_time(DISPATCH_TIME_NOW, NOT_ASKED_AGAIN), dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), NULL, save_later);
}

/* ---- Names (§1). Before the lock is taken, since the main bundle may be asked. */

static NSString *program(void) {
    static _Atomic(CFStringRef) name;
    CFStringRef known = name, none = NULL;
    if (!known) {
        CFBundleRef bundle = CFBundleGetMainBundle();
        known = bundle ? CFBundleGetIdentifier(bundle) : NULL;
        known = known ? CFStringCreateCopy(NULL, known) : TqProcessNameCopy();
        if (!atomic_compare_exchange_strong(&name, &none, known)) {
            CFRelease(known);
            known = none;
        }
    }
    return (NSString *)known;
}
static NSString *name_of(CFStringRef application) {
    return CFEqual(application, kCFPreferencesCurrentApplication) ? program() : (NSString *)application;
}

static Domain *domain_of(NSString *name, bool any_user, bool this_host) {
    if ([name isEqualToString:(NSString *)kCFPreferencesAnyApplication] || [name isEqualToString:@"NSGlobalDomain"])
        name = @".GlobalPreferences";
    char path[PATH_MAX];
    @autoreleasepool {
        NSString *file = [name hasSuffix:@".plist"] ? [name substringToIndex:[name length] - 6] : name;
        NSString *folder = @"";
        if (![name hasPrefix:@"/"])
            folder = [[(id)TqPreferencesFolderCopy(any_user) autorelease] stringByAppendingString:this_host ? @"/ByHost/" : @"/"];
        if (this_host)
            file = [file stringByAppendingFormat:@".%@", [(id)TqHostNumberCopy() autorelease]];
        else if (any_user && [name hasPrefix:@"/"])
            file = [file stringByAppendingString:@".any"]; /* a path is one user's */
        if (!TqFilePath((CFStringRef)[NSString stringWithFormat:@"%@%@.plist", folder, file], path))
            strcpy(path, "/nonexistent/domain.plist");
    }
    for (Domain *each = domains; each; each = each->next)
        if (!strcmp(each->path, path))
            return each;
    Domain *domain = calloc(1, sizeof *domain);
    if (!domain || !(domain->path = strdup(path)))
        TqFail("no memory for preferences");
    domain->next = domains;
    return domains = domain;
}

/* ---- The search list (§4) */

typedef struct Search {
    struct Search *next;
    NSString *name;
    int count;
    Domain **domains;
} Search;
static Search *searches;

static Search *search_of(NSString *name) {
    for (Search *each = searches; each; each = each->next)
        if ([each->name isEqualToString:name])
            return each;
    NSArray *more = [suites objectForKey:name];
    Search *search = calloc(1, sizeof *search);
    if (!search || !(search->domains = calloc(8 + 2 * [more count], sizeof(Domain *))))
        TqFail("no memory for preferences");
    NSString *any = (NSString *)kCFPreferencesAnyApplication;
#define ADD(NAME, ANY_USER)                                                                         \
    do {                                                                                            \
        search->domains[search->count++] = domain_of(NAME, ANY_USER, true);                         \
        search->domains[search->count++] = domain_of(NAME, ANY_USER, false);                        \
    } while (0)
    ADD(name, false);
    for (NSString *suite in more)
        ADD(suite, false);
    ADD(any, false);
    ADD(name, true);
    ADD(any, true);
    search->name = [name copy];
    search->next = searches;
    return searches = search;
}

static void change_suites(CFStringRef application, CFStringRef suite, bool add) {
    if (!application || !suite)
        return;
    NSString *name = name_of(application), *other = name_of(suite);
    pthread_mutex_lock(&lock);
    if (!suites)
        suites = [[NSMutableDictionary alloc] init];
    NSMutableArray *list = [suites objectForKey:name];
    if (!list) {
        list = [[NSMutableArray alloc] init];
        [suites setObject:list forKey:name];
        [list release];
    }
    [list removeObject:other];
    if (add)
        [list addObject:other];
    for (Search **each = &searches; *each; each = &(*each)->next)
        if ([(*each)->name isEqualToString:name]) {
            Search *old = *each;
            *each = old->next;
            [old->name release];
            free(old->domains);
            free(old);
            break;
        }
    pthread_mutex_unlock(&lock);
}
void CFPreferencesAddSuitePreferencesToApp(CFStringRef application, CFStringRef suite) { change_suites(application, suite, true); }
void CFPreferencesRemoveSuitePreferencesFromApp(CFStringRef application, CFStringRef suite) { change_suites(application, suite, false); }

/* An argument's value: a property list if it looks like one, and nil if it is damaged. */
static id argument_value(NSString *text) {
    unichar first = [text length] ? [text characterAtIndex:0] : 0;
    if (!first || first > 127 || !strchr("({<\"", (int)first))
        return text;
    return [TqListRead([text dataUsingEncoding:NSUTF8StringEncoding], kCFPropertyListImmutable, NULL, NULL) autorelease];
}
static NSDictionary *read_arguments(void) {
    NSMutableDictionary *result = [[NSMutableDictionary alloc] init];
    @autoreleasepool {
        NSArray *list = [(id)TqArgumentsCopy() autorelease];
        for (NSUInteger i = 1; i + 1 < [list count]; i++) {
            NSString *name = [list objectAtIndex:i], *text = [list objectAtIndex:i + 1];
            if (![name hasPrefix:@"-"] || [text hasPrefix:@"-"])
                continue;
            i++;
            id value = argument_value(text);
            if (value)
                [result setObject:value forKey:[name substringFromIndex:1]];
        }
    }
    return result;
}
/* Under the lock. */
static NSDictionary *the_arguments(void) {
    if (!arguments)
        arguments = read_arguments();
    return arguments;
}

CFDictionaryRef TqArgumentDomainCopy(void) {
    pthread_mutex_lock(&lock);
    CFDictionaryRef result = (CFDictionaryRef)[the_arguments() retain];
    pthread_mutex_unlock(&lock);
    return result;
}
static void replace(NSDictionary **place, NSDictionary *new) {
    pthread_mutex_lock(&lock);
    NSDictionary *old = *place;
    *place = new;
    pthread_mutex_unlock(&lock);
    [old release];
}
void TqArgumentDomainSet(CFDictionaryRef domain) { replace(&arguments, [(NSDictionary *)domain copy]); }
CFDictionaryRef TqRegisteredCopy(void) {
    pthread_mutex_lock(&lock);
    NSDictionary *result = registered ? [registered retain] : [[NSDictionary alloc] init];
    pthread_mutex_unlock(&lock);
    return (CFDictionaryRef)result;
}
void TqRegisteredSet(CFDictionaryRef domain) { replace(&registered, [(NSDictionary *)domain copy]); }
void TqRegister(CFDictionaryRef more) {
    pthread_mutex_lock(&lock);
    NSMutableDictionary *all = registered ? [registered mutableCopy] : [[NSMutableDictionary alloc] init];
    [all addEntriesFromDictionary:(NSDictionary *)more];
    [registered release];
    registered = all;
    pthread_mutex_unlock(&lock);
}

CFPropertyListRef CFPreferencesCopyAppValue(CFStringRef key, CFStringRef application) {
    if (!key || !application)
        return NULL;
    NSString *name = name_of(application);
    pthread_mutex_lock(&lock);
    id value = [the_arguments() objectForKey:(id)key];
    if (!value) {
        Search *search = search_of(name);
        for (int i = 0; !value && i < search->count; i++) {
            look(search->domains[i], false);
            value = value_of(search->domains[i], (id)key);
        }
    }
    if (!value)
        value = [registered objectForKey:(id)key];
    [value retain];
    pthread_mutex_unlock(&lock);
    return (CFPropertyListRef)value;
}
CFDictionaryRef TqPreferencesCopyAll(CFStringRef application) {
    NSString *name = name_of(application);
    NSMutableDictionary *result = [[NSMutableDictionary alloc] init];
    pthread_mutex_lock(&lock);
    @autoreleasepool {
        if (registered)
            [result addEntriesFromDictionary:registered];
        Search *search = search_of(name);
        for (int i = search->count - 1; i >= 0; i--) {
            look(search->domains[i], false);
            NSDictionary *some = whole(search->domains[i]);
            if (some)
                [result addEntriesFromDictionary:some];
        }
        [result addEntriesFromDictionary:the_arguments()];
    }
    pthread_mutex_unlock(&lock);
    return (CFDictionaryRef)result;
}

/* ---- Values of a kind (§5) */

bool TqTextIsBoolean(CFStringRef text, bool *value) {
    char bytes[8];
    if (!CFStringGetCString(text, bytes, sizeof bytes, kCFStringEncodingASCII))
        return false;
    *value = !strcasecmp(bytes, "yes") || !strcasecmp(bytes, "true") || !strcmp(bytes, "1");
    return *value || !strcasecmp(bytes, "no") || !strcasecmp(bytes, "false") || !strcmp(bytes, "0");
}
bool TqTextIsInteger(CFStringRef text, CFIndex *value) {
    char bytes[64], *end;
    if (!CFStringGetCString(text, bytes, sizeof bytes, kCFStringEncodingASCII) || !*bytes)
        return false;
    errno = 0;
    *value = strtol(bytes, &end, 10);
    return !*end && !errno;
}

Boolean CFPreferencesGetAppBooleanValue(CFStringRef key, CFStringRef application, Boolean *valid) {
    CFPropertyListRef value = CFPreferencesCopyAppValue(key, application);
    CFTypeID type = value ? CFGetTypeID(value) : 0;
    bool result = false, good = false;
    CFIndex number = 0;
    if (type && type == CFStringGetTypeID()) {
        good = TqTextIsBoolean(value, &result);
    } else if (type && type == CFBooleanGetTypeID()) {
        result = CFBooleanGetValue(value);
        good = true;
    } else if (type && type == CFNumberGetTypeID()) {
        good = CFNumberGetValue(value, kCFNumberCFIndexType, &number);
        result = number != 0;
    }
    if (value)
        CFRelease(value);
    if (valid)
        *valid = good;
    return result;
}
CFIndex CFPreferencesGetAppIntegerValue(CFStringRef key, CFStringRef application, Boolean *valid) {
    CFPropertyListRef value = CFPreferencesCopyAppValue(key, application);
    CFTypeID type = value ? CFGetTypeID(value) : 0;
    CFIndex result = 0;
    bool good = false;
    if (type && type == CFStringGetTypeID()) {
        good = TqTextIsInteger(value, &result);
        if (!good)
            result = 0;
    } else if (type && type == CFBooleanGetTypeID()) {
        result = CFBooleanGetValue(value);
        good = true;
    } else if (type && type == CFNumberGetTypeID()) {
        good = CFNumberGetValue(value, kCFNumberCFIndexType, &result);
    }
    if (value)
        CFRelease(value);
    if (valid)
        *valid = good;
    return result;
}
/* There are no managed preferences. */
Boolean CFPreferencesAppValueIsForced(CFStringRef key, CFStringRef application) {
    (void)key;
    (void)application;
    return false;
}

/* ---- One domain */

/* The lock is held between the two. */
static Domain *enter(CFStringRef application, CFStringRef user, CFStringRef computer) {
    NSString *name = name_of(application);
    pthread_mutex_lock(&lock);
    Domain *domain = domain_of(name, CFEqual(user, kCFPreferencesAnyUser), !CFEqual(computer, kCFPreferencesAnyHost));
    look(domain, false);
    return domain;
}
static void leave(void) { pthread_mutex_unlock(&lock); }

/* A copy that nothing changes, which the caller releases. nil if it is no property list. */
static id fixed(CFPropertyListRef value) {
    return value ? (id)CFPropertyListCreateDeepCopy(NULL, value, kCFPropertyListImmutable) : nil;
}

CFPropertyListRef CFPreferencesCopyValue(CFStringRef key, CFStringRef application, CFStringRef user, CFStringRef computer) {
    id value = [value_of(enter(application, user, computer), (id)key) retain];
    leave();
    return (CFPropertyListRef)value;
}
CFDictionaryRef CFPreferencesCopyMultiple(CFArrayRef keys, CFStringRef application, CFStringRef user, CFStringRef computer) {
    NSMutableDictionary *result = [[NSMutableDictionary alloc] init];
    Domain *domain = enter(application, user, computer);
    @autoreleasepool {
        if (!keys && whole(domain))
            [result addEntriesFromDictionary:whole(domain)];
        for (id key in (NSArray *)keys) {
            id value = value_of(domain, key);
            if (value)
                [result setObject:value forKey:key];
        }
    }
    leave();
    return (CFDictionaryRef)result;
}
void CFPreferencesSetValue(CFStringRef key, CFPropertyListRef value, CFStringRef application, CFStringRef user, CFStringRef computer) {
    id copy = fixed(value);
    if (!key || (value && !copy))
        return;
    change(enter(application, user, computer), (id)key, copy);
    leave();
    [copy release];
}
void CFPreferencesSetAppValue(CFStringRef key, CFPropertyListRef value, CFStringRef application) {
    CFPreferencesSetValue(key, value, application, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
}
void CFPreferencesSetMultiple(CFDictionaryRef set, CFArrayRef removed, CFStringRef application, CFStringRef user, CFStringRef computer) {
    NSDictionary *copy = fixed(set);
    Domain *domain = enter(application, user, computer);
    for (id key in (NSArray *)removed)
        change(domain, key, nil);
    for (id key in copy)
        change(domain, key, [copy objectForKey:key]);
    leave();
    [copy release];
}
CFArrayRef CFPreferencesCopyKeyList(CFStringRef application, CFStringRef user, CFStringRef computer) {
    NSArray *keys;
    Domain *domain = enter(application, user, computer);
    @autoreleasepool {
        keys = [[whole(domain) allKeys] copy];
    }
    leave();
    if (![keys count]) {
        [keys release];
        return NULL;
    }
    return (CFArrayRef)keys;
}
Boolean CFPreferencesSynchronize(CFStringRef application, CFStringRef user, CFStringRef computer) {
    Domain *domain = enter(application, user, computer);
    look(domain, true);
    bool saved = save(domain);
    leave();
    return saved;
}
Boolean CFPreferencesAppSynchronize(CFStringRef application) {
    NSString *name = name_of(application);
    pthread_mutex_lock(&lock);
    Search *search = search_of(name);
    bool saved = true;
    for (int i = 0; i < search->count; i++) {
        look(search->domains[i], true);
        saved &= save(search->domains[i]);
    }
    leave();
    return saved;
}

CFDictionaryRef TqPreferencesCopyDomain(CFStringRef application) {
    NSDictionary *result;
    Domain *domain = enter(application, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    @autoreleasepool {
        result = [whole(domain) copy];
    }
    leave();
    return (CFDictionaryRef)result;
}
void TqPreferencesReplaceDomain(CFStringRef application, CFDictionaryRef contents) {
    NSDictionary *copy = fixed(contents);
    Domain *domain = enter(application, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    [domain->changes release];
    domain->changes = nil;
    domain->replaces = true;
    change(domain, nil, nil);
    for (id key in copy)
        change(domain, key, [copy objectForKey:key]);
    leave();
    [copy release];
}
