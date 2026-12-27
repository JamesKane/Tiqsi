/* SPDX-License-Identifier: BSD-2-Clause */
#import <Foundation/NSArray.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSPathUtilities.h>
#import <Foundation/NSProcessInfo.h>
#import <Foundation/NSString.h>
#import <Foundation/NSUUID.h>

#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

#include "TqSystem.h"

NSNotificationName const NSProcessInfoThermalStateDidChangeNotification = @"NSProcessInfoThermalStateDidChangeNotification";
NSNotificationName const NSProcessInfoPowerStateDidChangeNotification = @"NSProcessInfoPowerStateDidChangeNotification";

#ifdef __APPLE__
extern char **environ;
#define ENVIRONMENT environ
#else /* the program has it, and no library: a linker that wants every name must not look for it */
extern char **environ __attribute__((weak));
#define ENVIRONMENT (&environ ? environ : NULL)
#endif

/* What it is given for is not acted on: nothing here ends a process or puts the system to sleep. */
@interface TqActivity : NSObject
@end
@implementation TqActivity
@end

@implementation NSProcessInfo
+ (NSProcessInfo *)processInfo {
    static _Atomic(id) shared;
    id found = atomic_load(&shared), none = nil;
    if (found)
        return found;
    found = [[self alloc] init];
    if (atomic_compare_exchange_strong(&shared, &none, found))
        return found;
    [found release];
    return none;
}
- (void)dealloc {
    [_tq_name release];
    [super dealloc];
}

- (NSDictionary *)environment {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    for (char **each = ENVIRONMENT; each && *each; each++) {
        const char *equal = strchr(*each, '=');
        if (!equal)
            continue;
        NSString *key = [[NSString alloc] initWithBytes:*each length:(NSUInteger)(equal - *each) encoding:NSUTF8StringEncoding];
        NSString *value = [NSString stringWithUTF8String:equal + 1];
        if (key && value && ![result objectForKey:key])
            [result setObject:value forKey:key];
        [key release];
    }
    return result;
}
- (NSArray *)arguments {
    static _Atomic(CFArrayRef) known; /* a program may write over them */
    CFArrayRef list = atomic_load(&known), none = NULL;
    if (!list) {
        list = TqArgumentsCopy();
        if (!atomic_compare_exchange_strong(&known, &none, list)) {
            CFRelease(list);
            list = none;
        }
    }
    return (NSArray *)list;
}
- (NSString *)hostName {
    char name[256];
    if (gethostname(name, sizeof name) || !*name)
        return @"localhost";
    name[sizeof name - 1] = 0;
    return [NSString stringWithUTF8String:name];
}
- (NSString *)processName {
    @synchronized(self) {
        if (!_tq_name)
            _tq_name = (NSString *)TqProcessNameCopy();
        return [[_tq_name retain] autorelease];
    }
}
- (void)setProcessName:(NSString *)name {
    if (!name)
        return;
    @synchronized(self) {
        [_tq_name autorelease];
        _tq_name = [name copy];
    }
}
- (int)processIdentifier { return getpid(); }
- (NSString *)globallyUniqueString {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC, &now);
    return [NSString stringWithFormat:@"%@-%d-%016llX", [[NSUUID UUID] UUIDString], getpid(),
                                      (unsigned long long)now.tv_sec * 1000000000ULL + (unsigned long long)now.tv_nsec];
}

- (NSUInteger)operatingSystem { return NSMACHOperatingSystem; }
- (NSString *)operatingSystemName { return @"NSMACHOperatingSystem"; }
static NSDictionary *version(void) { return [(NSDictionary *)_CFCopySystemVersionDictionary() autorelease]; }
- (NSString *)operatingSystemVersionString {
    NSDictionary *known = version();
    return [NSString stringWithFormat:@"Version %@ (Build %@)", [known objectForKey:(NSString *)_kCFSystemVersionProductVersionKey],
                                      [known objectForKey:(NSString *)_kCFSystemVersionBuildVersionKey]];
}
- (NSOperatingSystemVersion)operatingSystemVersion {
    NSArray *parts = [[version() objectForKey:(NSString *)_kCFSystemVersionProductVersionKey] componentsSeparatedByString:@"."];
    NSInteger numbers[3] = {0};
    for (NSUInteger i = 0; i < 3 && i < [parts count]; i++)
        numbers[i] = [[parts objectAtIndex:i] integerValue];
    return (NSOperatingSystemVersion){numbers[0], numbers[1], numbers[2]};
}
- (BOOL)isOperatingSystemAtLeastVersion:(NSOperatingSystemVersion)asked {
    NSOperatingSystemVersion own = [self operatingSystemVersion];
    if (own.majorVersion != asked.majorVersion)
        return own.majorVersion > asked.majorVersion;
    if (own.minorVersion != asked.minorVersion)
        return own.minorVersion > asked.minorVersion;
    return own.patchVersion >= asked.patchVersion;
}
- (NSUInteger)processorCount { return (NSUInteger)sysconf(_SC_NPROCESSORS_CONF); }
- (NSUInteger)activeProcessorCount { return (NSUInteger)sysconf(_SC_NPROCESSORS_ONLN); }
- (unsigned long long)physicalMemory { return (unsigned long long)sysconf(_SC_PHYS_PAGES) * (unsigned long long)sysconf(_SC_PAGESIZE); }
- (NSTimeInterval)systemUptime {
    struct timespec now;
#ifdef CLOCK_UPTIME_RAW
    clock_gettime(CLOCK_UPTIME_RAW, &now); /* without the time that a Mac slept */
#else
    clock_gettime(CLOCK_MONOTONIC, &now);
#endif
    return (double)now.tv_sec + (double)now.tv_nsec / 1e9;
}

- (void)disableSuddenTermination {}
- (void)enableSuddenTermination {}
- (void)disableAutomaticTermination:(NSString *)reason { (void)reason; }
- (void)enableAutomaticTermination:(NSString *)reason { (void)reason; }
- (BOOL)automaticTerminationSupportEnabled { return _tq_ends_by_itself; }
- (void)setAutomaticTerminationSupportEnabled:(BOOL)on { _tq_ends_by_itself = on; }
@end

@implementation NSProcessInfo (NSProcessInfoActivity)
- (id<NSObject>)beginActivityWithOptions:(NSActivityOptions)options reason:(NSString *)reason {
    (void)options, (void)reason;
    return [[[TqActivity alloc] init] autorelease];
}
- (void)endActivity:(id<NSObject>)activity { (void)activity; }
- (void)performActivityWithOptions:(NSActivityOptions)options reason:(NSString *)reason usingBlock:(void (^)(void))block {
    (void)options, (void)reason;
    block();
}
@end

@implementation NSProcessInfo (NSUserInformation)
- (NSString *)userName { return NSUserName(); }
- (NSString *)fullUserName { return NSFullUserName(); }
@end

@implementation NSProcessInfo (NSProcessInfoThermalState)
- (NSProcessInfoThermalState)thermalState { return NSProcessInfoThermalStateNominal; }
@end
@implementation NSProcessInfo (NSProcessInfoPowerState)
- (BOOL)isLowPowerModeEnabled { return NO; }
@end
@implementation NSProcessInfo (NSProcessInfoPlatform)
- (BOOL)isMacCatalystApp { return NO; }
- (BOOL)isiOSAppOnMac { return NO; }
@end
