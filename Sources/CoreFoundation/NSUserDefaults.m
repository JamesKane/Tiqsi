/* SPDX-License-Identifier: BSD-2-Clause */
/* The defaults of a program (docs/lld/preferences.md). */
#import <Foundation/NSArray.h>
#import <Foundation/NSData.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSException.h>
#import <Foundation/NSKeyValueObserving.h>
#import <Foundation/NSPathUtilities.h>
#import <Foundation/NSPropertyList.h>
#import <Foundation/NSString.h>
#import <Foundation/NSURL.h>
#import <Foundation/NSUserDefaults.h>
#import <Foundation/NSValue.h>

#include "TqFolders.h"
#include "TqPreferences.h"
#include "TqPropertyList.h"

NSString *const NSGlobalDomain = @"NSGlobalDomain";
NSString *const NSArgumentDomain = @"NSArgumentDomain";
NSString *const NSRegistrationDomain = @"NSRegistrationDomain";
NSNotificationName const NSUserDefaultsDidChangeNotification = @"NSUserDefaultsDidChangeNotification";

/* ---- URLs that are no files' (§5): the archive that NSKeyedArchiver makes of one NSURL */

static NSData *archive_of(NSURL *url) {
    id reference[5];
    for (uint32_t i = 0; i < 5; i++)
        reference[i] = [TqArchiveReferenceMake(i) autorelease];
    NSURL *base = [url baseURL];
    NSMutableArray *objects = [NSMutableArray arrayWithObject:@"$null"];
    [objects addObject:@{@"$class" : reference[3], @"NS.base" : reference[base ? 4 : 0], @"NS.relative" : reference[2]}];
    [objects addObject:[url relativeString]];
    [objects addObject:@{@"$classname" : @"NSURL", @"$classes" : @[ @"NSURL", @"NSObject" ]}];
    if (base) {
        [objects addObject:@{@"$class" : reference[3], @"NS.base" : reference[0], @"NS.relative" : [TqArchiveReferenceMake(5) autorelease]}];
        [objects addObject:[base absoluteString]];
    }
    return TqListWriteBinary(@{@"$version" : @100000, @"$archiver" : @"NSKeyedArchiver", @"$top" : @{@"root" : reference[1]}, @"$objects" : objects});
}

static id referred(NSArray *objects, id reference, Class kind) {
    uint32_t index;
    if (!TqArchiveReferenceIs(reference, &index) || !index || index >= [objects count])
        return nil;
    id object = [objects objectAtIndex:index];
    return [object isKindOfClass:kind] ? object : nil;
}
static id member(id dictionary, NSString *key, Class kind) {
    id value = [dictionary isKindOfClass:[NSDictionary class]] ? [dictionary objectForKey:key] : nil;
    return !kind || [value isKindOfClass:kind] ? value : nil;
}
static NSURL *url_in(NSData *data) {
    id list = [TqListRead(data, kCFPropertyListImmutable, NULL, NULL) autorelease];
    NSArray *objects = member(list, @"$objects", [NSArray class]);
    NSDictionary *url = referred(objects, member(member(list, @"$top", nil), @"root", nil), [NSDictionary class]);
    NSString *text = referred(objects, [url objectForKey:@"NS.relative"], [NSString class]);
    if (!text)
        return nil;
    NSDictionary *base = referred(objects, [url objectForKey:@"NS.base"], [NSDictionary class]);
    NSString *base_text = referred(objects, [base objectForKey:@"NS.relative"], [NSString class]);
    return [NSURL URLWithString:text relativeToURL:base_text ? [NSURL URLWithString:base_text] : nil];
}

/* ---- */

@implementation NSUserDefaults

static NSUserDefaults *standard;
static NSMutableDictionary *volatiles; /* those that the program made; both under the lock of the class */

static CFStringRef domain_named(NSString *name) {
    return [name isEqualToString:NSGlobalDomain] ? kCFPreferencesAnyApplication : (CFStringRef)name;
}

+ (NSUserDefaults *)standardUserDefaults {
    @synchronized([NSUserDefaults class]) {
        if (!standard)
            standard = [[self alloc] init];
        return [[standard retain] autorelease];
    }
}
+ (void)resetStandardUserDefaults {
    @synchronized([NSUserDefaults class]) {
        [standard synchronize];
        [standard release];
        standard = nil;
    }
}

- (instancetype)init { return [self initWithSuiteName:nil]; }
- (instancetype)initWithSuiteName:(NSString *)name {
    self = [super init];
    if ([name isEqualToString:NSGlobalDomain]) {
        NSLog(@"NSGlobalDomain is no suite: every object of NSUserDefaults has it.");
        [self release];
        return nil;
    }
    if (self)
        _tq_name = [name ? name : (NSString *)kCFPreferencesCurrentApplication copy];
    return self;
}
- (id)initWithUser:(NSString *)user {
    if ([user isEqualToString:[(NSString *)TqUserCopy(NULL, TqUserName) autorelease]])
        return [self init];
    [self release];
    return nil;
}
- (void)dealloc {
    [_tq_name release];
    [super dealloc];
}

/* ---- Values */

- (id)objectForKey:(NSString *)key { return [(id)CFPreferencesCopyAppValue((CFStringRef)key, (CFStringRef)_tq_name) autorelease]; }

/* It announces its changes itself, and only those of a value that is there now. */
+ (BOOL)automaticallyNotifiesObserversForKey:(NSString *)key {
    (void)key;
    return NO;
}
- (bool)tq_announces:(NSString *)key as:(id)value {
    if (![self respondsToSelector:@selector(observationInfo)] || ![self observationInfo]) /* it is Foundation's */
        return false;
    id now = [self objectForKey:key];
    return now != value && ![now isEqual:value];
}
- (void)tq_changed { [[NSNotificationCenter defaultCenter] postNotificationName:NSUserDefaultsDidChangeNotification object:self]; }
- (void)setObject:(id)value forKey:(NSString *)key {
    if (!key)
        return;
    if (value && !CFPropertyListIsValid((CFPropertyListRef)value, kCFPropertyListBinaryFormat_v1_0))
        [NSException raise:NSInvalidArgumentException format:@"Attempt to insert non-property list object %@ for key %@", value, key];
    bool announces = [self tq_announces:key as:value];
    if (announces)
        [self willChangeValueForKey:key];
    CFPreferencesSetAppValue((CFStringRef)key, (CFPropertyListRef)value, (CFStringRef)_tq_name);
    if (announces)
        [self didChangeValueForKey:key];
    [self tq_changed];
}
- (void)removeObjectForKey:(NSString *)key { [self setObject:nil forKey:key]; }

- (id)tq_objectForKey:(NSString *)key ofClass:(Class)class {
    id value = [self objectForKey:key];
    return [value isKindOfClass:class] ? value : nil;
}
- (NSArray *)arrayForKey:(NSString *)key { return [self tq_objectForKey:key ofClass:[NSArray class]]; }
- (NSDictionary *)dictionaryForKey:(NSString *)key { return [self tq_objectForKey:key ofClass:[NSDictionary class]]; }
- (NSData *)dataForKey:(NSString *)key { return [self tq_objectForKey:key ofClass:[NSData class]]; }
- (NSString *)stringForKey:(NSString *)key {
    id value = [self objectForKey:key];
    return [value isKindOfClass:[NSNumber class]] ? [value stringValue] : [value isKindOfClass:[NSString class]] ? value : nil;
}
- (NSArray *)stringArrayForKey:(NSString *)key {
    NSArray *list = [self arrayForKey:key];
    for (id each in list)
        if (![each isKindOfClass:[NSString class]])
            return nil;
    return list;
}
- (NSInteger)integerForKey:(NSString *)key {
    id value = [self objectForKey:key];
    CFIndex number;
    if ([value isKindOfClass:[NSString class]])
        return TqTextIsInteger((CFStringRef)value, &number) ? number : 0;
    return [value isKindOfClass:[NSNumber class]] ? [value integerValue] : 0;
}
- (BOOL)boolForKey:(NSString *)key {
    id value = [self objectForKey:key];
    bool answer;
    if ([value isKindOfClass:[NSString class]])
        return TqTextIsBoolean((CFStringRef)value, &answer) && answer;
    return [value isKindOfClass:[NSNumber class]] ? [value boolValue] : NO;
}
- (double)doubleForKey:(NSString *)key {
    id value = [self objectForKey:key];
    return [value isKindOfClass:[NSNumber class]] || [value isKindOfClass:[NSString class]] ? [value doubleValue] : 0;
}
- (float)floatForKey:(NSString *)key {
    id value = [self objectForKey:key];
    return [value isKindOfClass:[NSNumber class]] || [value isKindOfClass:[NSString class]] ? [value floatValue] : 0;
}
- (NSURL *)URLForKey:(NSString *)key {
    id value = [self objectForKey:key];
    if ([value isKindOfClass:[NSData class]])
        return url_in(value);
    return [value isKindOfClass:[NSString class]] && [value length] ? [NSURL fileURLWithPath:[value stringByExpandingTildeInPath]] : nil;
}

- (void)setInteger:(NSInteger)value forKey:(NSString *)key { [self setObject:[NSNumber numberWithInteger:value] forKey:key]; }
- (void)setFloat:(float)value forKey:(NSString *)key { [self setObject:[NSNumber numberWithFloat:value] forKey:key]; }
- (void)setDouble:(double)value forKey:(NSString *)key { [self setObject:[NSNumber numberWithDouble:value] forKey:key]; }
- (void)setBool:(BOOL)value forKey:(NSString *)key { [self setObject:[NSNumber numberWithBool:value] forKey:key]; }
- (void)setURL:(NSURL *)url forKey:(NSString *)key {
    [self setObject:!url ? nil : [url isFileURL] ? (id)[[url path] stringByAbbreviatingWithTildeInPath] : (id)archive_of(url) forKey:key];
}

/* ---- Domains */

- (void)registerDefaults:(NSDictionary *)defaults {
    if (!defaults)
        return;
    NSMutableArray *announced = [NSMutableArray array];
    for (NSString *key in defaults)
        if ([self tq_announces:key as:[defaults objectForKey:key]] && ![self objectForKey:key])
            [announced addObject:key];
    for (NSString *key in announced)
        [self willChangeValueForKey:key];
    TqRegister((CFDictionaryRef)defaults);
    for (NSString *key in announced)
        [self didChangeValueForKey:key];
}
- (void)addSuiteNamed:(NSString *)name {
    if (name)
        CFPreferencesAddSuitePreferencesToApp((CFStringRef)_tq_name, domain_named(name));
}
- (void)removeSuiteNamed:(NSString *)name {
    if (name)
        CFPreferencesRemoveSuitePreferencesFromApp((CFStringRef)_tq_name, domain_named(name));
}
- (NSDictionary *)dictionaryRepresentation { return [(id)TqPreferencesCopyAll((CFStringRef)_tq_name) autorelease]; }

- (NSArray *)volatileDomainNames {
    NSMutableArray *names = [NSMutableArray arrayWithObject:NSArgumentDomain];
    if ([[self volatileDomainForName:NSRegistrationDomain] count])
        [names addObject:NSRegistrationDomain];
    @synchronized([NSUserDefaults class]) {
        [names addObjectsFromArray:[volatiles allKeys]];
    }
    return names;
}
- (NSDictionary *)volatileDomainForName:(NSString *)name {
    if ([name isEqualToString:NSArgumentDomain])
        return [(id)TqArgumentDomainCopy() autorelease];
    if ([name isEqualToString:NSRegistrationDomain])
        return [(id)TqRegisteredCopy() autorelease];
    @synchronized([NSUserDefaults class]) {
        NSDictionary *domain = name ? [volatiles objectForKey:name] : nil;
        return domain ? [[domain retain] autorelease] : [NSDictionary dictionary];
    }
}
- (void)setVolatileDomain:(NSDictionary *)domain forName:(NSString *)name {
    if (!name)
        return;
    NSDictionary *copy = [[(domain ? domain : [NSDictionary dictionary]) copy] autorelease];
    if ([name isEqualToString:NSArgumentDomain]) {
        TqArgumentDomainSet((CFDictionaryRef)copy);
    } else if ([name isEqualToString:NSRegistrationDomain]) {
        TqRegisteredSet((CFDictionaryRef)copy);
    } else {
        @synchronized([NSUserDefaults class]) {
            if (!volatiles)
                volatiles = [[NSMutableDictionary alloc] init];
            [volatiles setObject:copy forKey:name];
        }
    }
}
- (void)removeVolatileDomainForName:(NSString *)name {
    if ([name isEqualToString:NSArgumentDomain] || [name isEqualToString:NSRegistrationDomain]) {
        [self setVolatileDomain:nil forName:name];
        return;
    }
    @synchronized([NSUserDefaults class]) {
        if (name)
            [volatiles removeObjectForKey:name];
    }
}

- (NSArray *)persistentDomainNames { return [NSArray arrayWithObjects:_tq_name, NSGlobalDomain, nil]; }
- (NSDictionary *)persistentDomainForName:(NSString *)name {
    return name ? [(id)TqPreferencesCopyDomain(domain_named(name)) autorelease] : nil;
}
- (void)setPersistentDomain:(NSDictionary *)domain forName:(NSString *)name {
    if (domain && !CFPropertyListIsValid((CFPropertyListRef)domain, kCFPropertyListBinaryFormat_v1_0))
        [NSException raise:NSInvalidArgumentException format:@"Attempt to set a non-property-list object as an NSUserDefaults domain"];
    if (!name)
        return;
    TqPreferencesReplaceDomain(domain_named(name), (CFDictionaryRef)domain);
    [self tq_changed];
}
- (void)removePersistentDomainForName:(NSString *)name { [self setPersistentDomain:nil forName:name]; }

- (BOOL)synchronize { return CFPreferencesAppSynchronize((CFStringRef)_tq_name); }
- (BOOL)objectIsForcedForKey:(NSString *)key { return CFPreferencesAppValueIsForced((CFStringRef)key, (CFStringRef)_tq_name); }
- (BOOL)objectIsForcedForKey:(NSString *)key inDomain:(NSString *)name {
    return CFPreferencesAppValueIsForced((CFStringRef)key, domain_named(name));
}
@end
