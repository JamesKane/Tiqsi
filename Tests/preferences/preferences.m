/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/preferences.md. Each domain is the path of a file in the test's own folder, so that no test touches the
   preferences of the person who runs it. */
#include "../Harness/tq.h"

#include <CoreFoundation/CoreFoundation.h>
#import <Foundation/Foundation.h>
#include <stdlib.h>
#include <string.h>

static const char *text(id object) { return object ? [[object description] UTF8String] : "-"; }
static NSString *domain(NSString *name) { return [@(tq_scratch()) stringByAppendingPathComponent:name]; }
static NSUserDefaults *defaults(NSString *name) { return [[[NSUserDefaults alloc] initWithSuiteName:domain(name)] autorelease]; }

TEST(values, "-[NSUserDefaults objectForKey:]") {
    NSUserDefaults *own = defaults(@"values");
    [own setInteger:12 forKey:@"i"];
    [own setBool:YES forKey:@"b"];
    [own setDouble:1.5 forKey:@"d"];
    NSDictionary *more = @{
        @"s" : @"str", @"s12" : @"12abc", @"yes" : @"yes", @"true" : @"True", @"one" : @"1", @"Y" : @"Y", @"no" : @"NO", @"space" : @" 7",
        @"real" : @"3.5e1x", @"list" : @[ @"a", @1 ], @"texts" : @[ @"a", @"b" ], @"table" : @{@"k" : @1},
        @"data" : [NSData dataWithBytes:"x" length:1], @"date" : [NSDate dateWithTimeIntervalSinceReferenceDate:1000]
    };
    for (NSString *key in more)
        [own setObject:[more objectForKey:key] forKey:key];
    static const struct {
        const char *key, *string;
        NSInteger integer;
        BOOL truth;
        double real;
        BOOL list, texts, table, data;
    } rows[] = {
        {"i", "12", 12, YES, 12, NO, NO, NO, NO},     {"b", "1", 1, YES, 1, NO, NO, NO, NO},        {"d", "1.5", 1, YES, 1.5, NO, NO, NO, NO},
        {"s", "str", 0, NO, 0, NO, NO, NO, NO},       {"s12", "12abc", 0, NO, 12, NO, NO, NO, NO},  {"yes", "yes", 0, YES, 0, NO, NO, NO, NO},
        {"true", "True", 0, YES, 0, NO, NO, NO, NO},  {"one", "1", 1, YES, 1, NO, NO, NO, NO},      {"Y", "Y", 0, NO, 0, NO, NO, NO, NO},
        {"no", "NO", 0, NO, 0, NO, NO, NO, NO},       {"space", " 7", 7, NO, 7, NO, NO, NO, NO},    {"real", "3.5e1x", 0, NO, 35, NO, NO, NO, NO},
        {"list", "-", 0, NO, 0, YES, NO, NO, NO},     {"texts", "-", 0, NO, 0, YES, YES, NO, NO},   {"table", "-", 0, NO, 0, NO, NO, YES, NO},
        {"data", "-", 0, NO, 0, NO, NO, NO, YES},     {"date", "-", 0, NO, 0, NO, NO, NO, NO},      {"none", "-", 0, NO, 0, NO, NO, NO, NO},
    };
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++) {
        NSString *key = @(rows[i].key);
        tq_note("key %s", rows[i].key);
        EXPECT_CSTR(text([own stringForKey:key]), rows[i].string);
        EXPECT_INT([own integerForKey:key], rows[i].integer);
        EXPECT_INT([own boolForKey:key], rows[i].truth);
        EXPECT_REAL([own doubleForKey:key], rows[i].real, 0);
        EXPECT_REAL([own floatForKey:key], rows[i].real, 0);
        EXPECT([own arrayForKey:key] != nil == rows[i].list && [own stringArrayForKey:key] != nil == rows[i].texts);
        EXPECT([own dictionaryForKey:key] != nil == rows[i].table && [own dataForKey:key] != nil == rows[i].data);
    }
    [own removeObjectForKey:@"i"];
    EXPECT_PTR([own objectForKey:@"i"], NULL);
    NSMutableArray *list = [NSMutableArray arrayWithObject:@1];
    [own setObject:list forKey:@"copy"];
    [list addObject:@2];
    EXPECT_UINT([[own arrayForKey:@"copy"] count], 1);
}

TEST(urls, "-[NSUserDefaults setURL:forKey:]") {
    NSUserDefaults *own = defaults(@"urls");
    [own setURL:[NSURL URLWithString:@"http://h/a?q"] forKey:@"u"];
    [own setURL:[NSURL fileURLWithPath:@"/usr/lib"] forKey:@"f"];
    [own setURL:[NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@"zz"]] forKey:@"h"];
    [own setObject:@1 forKey:@"n"];
    EXPECT_CSTR(text([own URLForKey:@"u"]), "http://h/a?q");
    EXPECT([[own objectForKey:@"u"] isKindOfClass:[NSData class]]);
    EXPECT_CSTR(text([own objectForKey:@"f"]), "/usr/lib");
    EXPECT_CSTR(text([own URLForKey:@"f"]), "file:///usr/lib/");
    EXPECT_CSTR(text([own objectForKey:@"h"]), "~/zz");
    EXPECT_CSTR(text([[own URLForKey:@"h"] lastPathComponent]), "zz");
    EXPECT_PTR([own URLForKey:@"n"], NULL);
}

TEST(what_is_no_value, "-[NSUserDefaults setObject:forKey:]") {
    NSUserDefaults *own = defaults(@"wrong");
    [[NSUserDefaults standardUserDefaults] objectForKey:@"x"]; /* before that a Mac ends the process, and raises nothing */
    NSObject *object = [[[NSObject alloc] init] autorelease];
    EXPECT_CSTR(text([CAUGHT([own setObject:object forKey:@"x"]) name]), "NSInvalidArgumentException");
    EXPECT_CSTR(text([CAUGHT([own setObject:[NSArray arrayWithObject:object] forKey:@"x"]) name]), "NSInvalidArgumentException");
    EXPECT_CSTR(text([CAUGHT([own setObject:[NSDictionary dictionaryWithObject:@"a" forKey:@1] forKey:@"x"]) name]), "NSInvalidArgumentException");
    EXPECT_PTR([own objectForKey:@"x"], NULL);
}

TEST(notices, "NSUserDefaultsDidChangeNotification") {
    NSUserDefaults *own = defaults(@"notices");
    __block int count = 0;
    id observer = [[NSNotificationCenter defaultCenter] addObserverForName:NSUserDefaultsDidChangeNotification
                                                                    object:nil
                                                                     queue:nil
                                                                usingBlock:^(NSNotification *notice) { count += [notice object] == own; }];
    [own setObject:@"a" forKey:@"k"];
    [own setObject:@"a" forKey:@"k"];
    [own removeObjectForKey:@"k"];
    EXPECT_INT(count, 3);
    [[NSNotificationCenter defaultCenter] removeObserver:observer];
}

TEST(search_list, "-[NSUserDefaults addSuiteNamed:]") {
    NSUserDefaults *own = defaults(@"own"), *other = defaults(@"other");
    [own setObject:@"own" forKey:@"tqt.both"];
    [other setObject:@"other" forKey:@"tqt.both"];
    [other setObject:@"other" forKey:@"tqt.other"];
    EXPECT_PTR([own objectForKey:@"tqt.other"], NULL);
    [own addSuiteNamed:domain(@"other")];
    EXPECT_CSTR(text([own objectForKey:@"tqt.other"]), "other");
    EXPECT_CSTR(text([own objectForKey:@"tqt.both"]), "own");
    [own removeSuiteNamed:domain(@"other")];
    EXPECT_PTR([own objectForKey:@"tqt.other"], NULL);

    [own registerDefaults:@{@"tqt.both" : @"registered", @"tqt.registered" : @"r"}];
    EXPECT_CSTR(text([own objectForKey:@"tqt.both"]), "own");
    EXPECT_CSTR(text([other objectForKey:@"tqt.registered"]), "r");
    EXPECT_CSTR(text([[own dictionaryRepresentation] objectForKey:@"tqt.both"]), "own");
    EXPECT_CSTR(text([[own dictionaryRepresentation] objectForKey:@"tqt.registered"]), "r");
    EXPECT_CSTR(text([[own volatileDomainForName:NSRegistrationDomain] objectForKey:@"tqt.both"]), "registered");
    [own setVolatileDomain:@{@"tqt.volatile" : @1} forName:@"tqt"];
    EXPECT_UINT([[own volatileDomainForName:@"tqt"] count], 1);
    EXPECT_PTR([own objectForKey:@"tqt.volatile"], NULL);
    [own removeVolatileDomainForName:@"tqt"];
    EXPECT_UINT([[own volatileDomainForName:@"tqt"] count], 0);
    EXPECT_PTR([NSUserDefaults standardUserDefaults], [NSUserDefaults standardUserDefaults]);
    EXPECT_PTR([[NSUserDefaults alloc] initWithSuiteName:NSGlobalDomain], NULL);
}

TEST(domains, "-[NSUserDefaults persistentDomainForName:]") {
    NSUserDefaults *own = defaults(@"domains");
    EXPECT_PTR([own persistentDomainForName:domain(@"none")], NULL);
    [own setPersistentDomain:@{@"p" : @1, @"q" : @2} forName:domain(@"domains")];
    EXPECT_INT([own integerForKey:@"p"], 1);
    [own removeObjectForKey:@"p"];
    EXPECT([[own persistentDomainForName:domain(@"domains")] isEqual:@{@"q" : @2}]);
    [own setPersistentDomain:@{@"r" : @3} forName:domain(@"domains")];
    EXPECT([[own persistentDomainForName:domain(@"domains")] isEqual:@{@"r" : @3}]);
    [own removePersistentDomainForName:domain(@"domains")];
    EXPECT_PTR([own objectForKey:@"r"], NULL);
}

TEST(core_functions, "CFPreferencesCopyAppValue") {
    CFStringRef name = (CFStringRef)domain(@"cf");
    NSUserDefaults *own = defaults(@"cf");
    CFPreferencesSetAppValue(CFSTR("s"), CFSTR("12abc"), name);
    CFPreferencesSetAppValue(CFSTR("n"), (CFTypeRef) @12, name);
    CFPreferencesSetAppValue(CFSTR("d"), (CFTypeRef) @1.5, name);
    CFPreferencesSetAppValue(CFSTR("no"), CFSTR("no"), name);
    CFPreferencesSetAppValue(CFSTR("one"), CFSTR("1"), name);
    EXPECT_CSTR(text([own objectForKey:@"s"]), "12abc");
    static const struct {
        const char *key;
        CFIndex integer;
        Boolean is_integer, truth, is_truth;
    } rows[] = {{"n", 12, 1, 1, 1}, {"s", 0, 0, 0, 0}, {"one", 1, 1, 1, 1}, {"no", 0, 0, 0, 1}, {"none", 0, 0, 0, 0}};
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++) {
        Boolean valid = 9;
        tq_note("key %s", rows[i].key);
        EXPECT_INT(CFPreferencesGetAppIntegerValue((CFStringRef) @(rows[i].key), name, &valid), rows[i].integer);
        EXPECT_INT(valid, rows[i].is_integer);
        EXPECT_INT(CFPreferencesGetAppBooleanValue((CFStringRef) @(rows[i].key), name, &valid), rows[i].truth);
        EXPECT_INT(valid, rows[i].is_truth);
    }
    CFPreferencesSetMultiple((CFDictionaryRef) @{@"m" : @1}, (CFArrayRef) @[ @"s", @"d", @"no", @"one" ], name, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    NSArray *keys = [(NSArray *)CFPreferencesCopyKeyList(name, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) autorelease];
    EXPECT_CSTR([[[keys sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "] UTF8String], "m n");
    NSDictionary *some = [(NSDictionary *)CFPreferencesCopyMultiple((CFArrayRef) @[ @"m", @"x" ], name, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) autorelease];
    EXPECT([some isEqual:@{@"m" : @1}]);
    EXPECT(CFPreferencesAppSynchronize(name) && !CFPreferencesAppValueIsForced(CFSTR("m"), name));
    CFPropertyListRef value = CFPreferencesCopyValue(CFSTR("n"), name, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    EXPECT([(id)value isEqual:@12]);
    CFRelease(value);
}

CHILD(second) {
    @autoreleasepool {
        NSUserDefaults *own = [[[NSUserDefaults alloc] initWithSuiteName:argc > 0 ? @(argv[0]) : nil] autorelease];
        if (![[own objectForKey:@"k"] isEqual:@"from the first"])
            return 1;
        [own setObject:@"from the second" forKey:@"answer"];
        return [own synchronize] ? 0 : 2;
    }
}
TEST(two_processes, "-[NSUserDefaults synchronize]") {
    NSString *name = domain(@"shared");
    NSUserDefaults *own = defaults(@"shared");
    [own setObject:@"from the first" forKey:@"k"];
    EXPECT([own synchronize]);
    [own setObject:@1 forKey:@"mine"];
    tq_process second = tq_child("second", [name UTF8String], NULL);
    EXPECT_INT(tq_finish(&second), 0);
    EXPECT([own synchronize]);
    EXPECT_CSTR(text([own objectForKey:@"answer"]), "from the second");
    EXPECT_CSTR(text([own objectForKey:@"mine"]), "1");
}
