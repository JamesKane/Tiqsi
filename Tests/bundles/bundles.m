/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/bundles.md */
#include "../Harness/tq.h"

#include <CoreFoundation/CoreFoundation.h>
#import <Foundation/Foundation.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#ifdef __APPLE__
#define CODE_FOLDER @"MacOS"
#elif defined(__FreeBSD__)
#define CODE_FOLDER @"FreeBSD"
#else
#define CODE_FOLDER @"Linux"
#endif

static const char *text(id object) { return object ? [[object description] UTF8String] : "-"; }
static const char *joined(NSArray *list) { return list ? [[list componentsJoinedByString:@" "] UTF8String] : "-"; }

static void put(NSString *path, NSString *contents) {
    EXPECT([[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                                     withIntermediateDirectories:YES
                                                      attributes:nil
                                                           error:NULL]);
    EXPECT([contents writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:NULL]);
}
static void put_info(NSString *folder, NSDictionary *more) {
    NSMutableDictionary *info = [NSMutableDictionary dictionaryWithDictionary:@{
        @"CFBundleIdentifier" : @"org.tiqsi.fixture",
        @"CFBundleName" : @"Fixture",
        @"CFBundleExecutable" : @"Code",
        @"CFBundlePackageType" : @"APPL",
        @"CFBundleSignature" : @"ABCD",
        @"CFBundleVersion" : @"1.2.3b4",
        @"CFBundleDevelopmentRegion" : @"en"
    }];
    [info addEntriesFromDictionary:more];
    put([folder stringByAppendingPathComponent:@"x"], @"");
    EXPECT([info writeToFile:[folder stringByAppendingPathComponent:@"Info.plist"] atomically:NO]);
}
/* My.app in the test's own folder, which is the working folder too. */
static NSBundle *application(void) {
    chdir(tq_scratch());
    put_info(@"My.app/Contents", @{});
    NSString *resources = @"My.app/Contents/Resources";
#define RESOURCE(PATH, CONTENTS) put([resources stringByAppendingPathComponent:PATH], CONTENTS)
    RESOURCE(@"a.txt", @"");
    RESOURCE(@"b.txt", @"");
    RESOURCE(@"plain", @"");
    RESOURCE(@"sub/s.txt", @"");
    RESOURCE(@"en.lproj/a.txt", @"");
    RESOURCE(@"en.lproj/l.txt", @"");
    RESOURCE(@"en.lproj/sub/t.txt", @"");
    RESOURCE(@"fr.lproj/l.txt", @"");
    RESOURCE(@"fr.lproj/f.txt", @"");
    RESOURCE(@"Base.lproj/base.txt", @"");
    RESOURCE(@"en.lproj/Localizable.strings", @"\"hello\" = \"Hello\"; \"empty\" = \"\";");
    RESOURCE(@"en.lproj/Other.strings", @"k = other;");
    RESOURCE(@"en.lproj/InfoPlist.strings", @"CFBundleName = \"In English\";");
    RESOURCE(@"fr.lproj/Localizable.strings", @"\"hello\" = \"Bonjour\";");
    RESOURCE(@"Base.lproj/Localizable.strings", @"\"base\" = \"B\";");
    return [NSBundle bundleWithPath:[@(tq_scratch()) stringByAppendingPathComponent:@"My.app"]];
}
/* The path after that of the bundle. */
static const char *inside(NSBundle *bundle, NSString *path) {
    NSString *top = [[bundle bundlePath] stringByAppendingString:@"/"];
    return !path ? "-" : [path hasPrefix:top] ? [[path substringFromIndex:[top length]] UTF8String] : [path UTF8String];
}

TEST(places, "-[NSBundle resourcePath]") {
    NSBundle *bundle = application();
    EXPECT(bundle != nil);
    EXPECT_CSTR(text([[bundle bundlePath] lastPathComponent]), "My.app");
    EXPECT_CSTR(inside(bundle, [bundle resourcePath]), "Contents/Resources");
    EXPECT_CSTR(inside(bundle, [bundle privateFrameworksPath]), "Contents/Frameworks");
    EXPECT_CSTR(inside(bundle, [bundle sharedFrameworksPath]), "Contents/SharedFrameworks");
    EXPECT_CSTR(inside(bundle, [bundle sharedSupportPath]), "Contents/SharedSupport");
    EXPECT_CSTR(inside(bundle, [bundle builtInPlugInsPath]), "Contents/PlugIns");
    EXPECT_CSTR(text([[bundle resourceURL] relativeString]), "Contents/Resources/");
    EXPECT_CSTR(text([[bundle resourceURL] baseURL]), text([bundle bundleURL]));
    EXPECT([[bundle bundleURL] hasDirectoryPath]);
    EXPECT_PTR([bundle executablePath], NULL);
    put([@"My.app/Contents" stringByAppendingPathComponent:[CODE_FOLDER stringByAppendingPathComponent:@"Code"]], @"no code");
    bundle = application();
    EXPECT_CSTR(text([[bundle executablePath] lastPathComponent]), "Code");
    EXPECT_CSTR(text([[bundle pathForAuxiliaryExecutable:@"Code"] lastPathComponent]), "Code");
    EXPECT_PTR([bundle pathForAuxiliaryExecutable:@"none"], NULL);
}

TEST(layouts, "+[NSBundle bundleWithPath:]") {
    chdir(tq_scratch());
    put_info(@"F.framework/Versions/A/Resources", @{@"CFBundleIdentifier" : @"org.tiqsi.f"});
    put(@"F.framework/Versions/A/Resources/r.txt", @"");
    put(@"F.framework/Versions/A/Code", @"");
    symlink("A", "F.framework/Versions/Current");
    symlink("Versions/Current/Resources", "F.framework/Resources");
    symlink("Versions/Current/Code", "F.framework/Code");
    put_info(@"Flat.bundle", @{@"CFBundleIdentifier" : @"org.tiqsi.flat"});
    put(@"Flat.bundle/r.txt", @"");
    put(@"plain/r.txt", @"");
    static const struct {
        const char *path, *resource, *identifier, *code;
    } rows[] = {{"F.framework", "Resources/r.txt", "org.tiqsi.f", "Code"},
                {"F.framework/Versions/A", "Resources/r.txt", "org.tiqsi.f", "Code"},
                {"Flat.bundle", "r.txt", "org.tiqsi.flat", "-"},
                {"plain", "r.txt", "-", "-"}};
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++) {
        tq_note("bundle %s", rows[i].path);
        NSBundle *bundle = [NSBundle bundleWithPath:@(rows[i].path)];
        EXPECT_CSTR(inside(bundle, [bundle pathForResource:@"r" ofType:@"txt"]), rows[i].resource);
        EXPECT_CSTR(text([bundle bundleIdentifier]), rows[i].identifier);
        EXPECT_CSTR(inside(bundle, [bundle executablePath]), rows[i].code);
    }
    NSString *nothing = nil;
    NSURL *no_url = nil;
    EXPECT_PTR([NSBundle bundleWithPath:@"none"], NULL);
    EXPECT_PTR([NSBundle bundleWithPath:@"plain/r.txt"], NULL);
    EXPECT_PTR([NSBundle bundleWithPath:nothing], NULL);
    EXPECT_CSTR(text([CAUGHT([NSBundle bundleWithURL:no_url]) name]), "NSInvalidArgumentException");
}

TEST(one_object, "-[NSBundle initWithPath:]") {
    NSBundle *bundle = application();
    EXPECT_PTR([NSBundle bundleWithPath:[bundle bundlePath]], bundle);
    EXPECT_PTR([NSBundle bundleWithPath:[[bundle bundlePath] stringByAppendingString:@"/"]], bundle);
    EXPECT_PTR([[[NSBundle alloc] initWithPath:[bundle bundlePath]] autorelease], bundle);
    EXPECT([[NSBundle allBundles] containsObject:bundle]);
    EXPECT_PTR([NSBundle mainBundle], [NSBundle mainBundle]);
    EXPECT([[NSBundle mainBundle] isLoaded] && [[[NSBundle mainBundle] executablePath] hasSuffix:@"/bundles"]);
    EXPECT_PTR([NSBundle bundleWithIdentifier:@"org.tiqsi.none"], NULL);
}

TEST(information, "-[NSBundle objectForInfoDictionaryKey:]") {
    NSBundle *bundle = application();
    EXPECT_CSTR(text([bundle objectForInfoDictionaryKey:@"CFBundleName"]), "In English");
    EXPECT_CSTR(text([[bundle infoDictionary] objectForKey:@"CFBundleName"]), "Fixture");
    EXPECT_CSTR(text([[bundle localizedInfoDictionary] objectForKey:@"CFBundleName"]), "In English");
    EXPECT_CSTR(text([bundle developmentLocalization]), "en");
    CFBundleRef other = CFBundleCreate(NULL, (CFURLRef)[bundle bundleURL]);
    UInt32 type = 0, creator = 0;
    CFBundleGetPackageInfo(other, &type, &creator);
    EXPECT_UINT(type, 0x4150504c);
    EXPECT_UINT(creator, 0x41424344);
    EXPECT(CFEqual(CFBundleGetIdentifier(other), CFSTR("org.tiqsi.fixture")));
    EXPECT_UINT(CFGetTypeID(other), CFBundleGetTypeID());
    CFRelease(other);
    static const struct {
        const char *text;
        UInt32 number;
    } versions[] = {{"1.2.3", 0x01238000}, {"1.2.3b4", 0x01236004}, {"10", 0x10008000}, {"1.0d5", 0x01002005}, {"1.2.3.4", 0}, {"abc", 0}, {"1.10.2", 0}};
    for (size_t i = 0; i < sizeof versions / sizeof *versions; i++) {
        NSString *path = [NSString stringWithFormat:@"v%zu.bundle", i];
        put_info(path, @{@"CFBundleVersion" : @(versions[i].text)});
        other = CFBundleCreate(NULL, (CFURLRef)[NSURL fileURLWithPath:path]);
        tq_note("version %s", versions[i].text);
        EXPECT_UINT(CFBundleGetVersionNumber(other), versions[i].number);
        CFRelease(other);
    }
}

TEST(resources, "-[NSBundle pathForResource:ofType:inDirectory:forLocalization:]") {
    NSBundle *bundle = application();
    static const struct {
        const char *name, *type, *within, *language, *found;
    } rows[] = {
        {"a", "txt", NULL, NULL, "a.txt"}, /* that of no language first */
        {"b", ".txt", NULL, NULL, "b.txt"},
        {"b.txt", NULL, NULL, NULL, "b.txt"},
        {"b.txt", "", NULL, NULL, "b.txt"},
        {"b", NULL, NULL, NULL, "-"},
        {"B", "txt", NULL, NULL, "-"},
        {"l", "txt", NULL, NULL, "en.lproj/l.txt"},
        {"f", "txt", NULL, NULL, "-"},
        {"base", "txt", NULL, NULL, "Base.lproj/base.txt"},
        {"s", "txt", NULL, NULL, "-"},
        {"s", "txt", "sub", NULL, "sub/s.txt"},
        {"t", "txt", "sub", NULL, "en.lproj/sub/t.txt"},
        {"sub/s", "txt", NULL, NULL, "sub/s.txt"},
        {"plain", NULL, NULL, NULL, "plain"},
        {"sub", NULL, NULL, NULL, "sub"},
        {"en", "lproj", NULL, NULL, "en.lproj"},
        {"f", "txt", NULL, "fr", "fr.lproj/f.txt"},
        {"l", "txt", NULL, "fr", "fr.lproj/l.txt"},
        {"b", "txt", NULL, "fr", "b.txt"},
        {"l", "txt", NULL, "French", "-"},
        {NULL, NULL, NULL, NULL, "-"},
    };
#define STRING(CHARACTERS) ((CHARACTERS) ? [NSString stringWithUTF8String:CHARACTERS] : nil)
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++) {
        NSString *within = STRING(rows[i].within), *type = STRING(rows[i].type), *name = STRING(rows[i].name);
        NSString *path = rows[i].language ? [bundle pathForResource:name ofType:type inDirectory:within forLocalization:@(rows[i].language)]
                                          : [bundle pathForResource:name ofType:type inDirectory:within];
        const char *found = inside(bundle, path);
        tq_note("row %zu", i);
        EXPECT_CSTR(strncmp(found, "Contents/Resources/", 19) ? found : found + 19, rows[i].found);
    }
    NSMutableArray *names = [NSMutableArray array];
    for (NSString *path in [bundle pathsForResourcesOfType:@"txt" inDirectory:nil])
        [names addObject:[path lastPathComponent]];
    EXPECT_CSTR(joined([names sortedArrayUsingSelector:@selector(compare:)]), "a.txt a.txt b.txt base.txt l.txt");
    EXPECT_UINT([[bundle pathsForResourcesOfType:@"txt" inDirectory:nil forLocalization:@"fr"] count], 4);
    EXPECT_UINT([[bundle pathsForResourcesOfType:@"none" inDirectory:nil] count], 0);
    EXPECT_CSTR(text([[[bundle URLsForResourcesWithExtension:@"txt" subdirectory:@"sub" localization:@"fr"] lastObject] relativeString]), "s.txt");
    EXPECT([[bundle URLForResource:@"sub" withExtension:nil] hasDirectoryPath]);
    EXPECT_CSTR(text([[NSBundle pathForResource:@"a" ofType:@"txt" inDirectory:[bundle resourcePath]] lastPathComponent]), "a.txt");
}

TEST(strings, "-[NSBundle localizedStringForKey:value:table:]") {
    NSBundle *bundle = application();
    NSString *nothing = nil;
#define LOOK(KEY, VALUE, TABLE) text([bundle localizedStringForKey:KEY value:VALUE table:TABLE])
    EXPECT_CSTR(LOOK(@"hello", nil, nil), "Hello");
    EXPECT_CSTR(LOOK(@"hello", @"v", @""), "Hello");
    EXPECT_CSTR(LOOK(@"none", nil, nil), "none");
    EXPECT_CSTR(LOOK(@"none", @"", nil), "none");
    EXPECT_CSTR(LOOK(@"none", @"v", nil), "v");
    EXPECT_CSTR(LOOK(@"base", @"v", nil), "v");
    EXPECT_CSTR(LOOK(@"empty", @"v", nil), "");
    EXPECT_CSTR(LOOK(nothing, @"v", nil), "v");
    EXPECT_CSTR(LOOK(nothing, nil, nil), "");
    EXPECT_CSTR(LOOK(@"k", nil, @"Other"), "other");
    EXPECT_CSTR(LOOK(@"k", nil, @"Missing"), "k");
    EXPECT_CSTR(text(NSLocalizedString(@"not there", @"")), "not there");
}

/* An entry whose format has the variable a, and perhaps b. */
static NSDictionary *plural(NSString *format, NSDictionary *a, NSDictionary *b) {
    NSMutableDictionary *entry = [NSMutableDictionary dictionaryWithObject:format forKey:@"NSStringLocalizedFormatKey"];
    if (a)
        [entry setObject:a forKey:@"a"];
    if (b)
        [entry setObject:b forKey:@"b"];
    return entry;
}
static NSDictionary *variable(NSString *type, NSDictionary *words) {
    NSMutableDictionary *all = [NSMutableDictionary dictionaryWithDictionary:words];
    [all addEntriesFromDictionary:@{@"NSStringFormatSpecTypeKey": @"NSStringPluralRuleType", @"NSStringFormatValueTypeKey": type}];
    return all;
}
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wformat-nonliteral"
#pragma clang diagnostic ignored "-Wformat-security"
TEST(plurals, "-[NSBundle localizedStringForKey:value:table:] of a .stringsdict") {
    NSBundle *bundle = application();
    NSDictionary *files = variable(@"d", @{@"zero": @"no files", @"one": @"%d file", @"few": @"%d few files", @"other": @"%d files"});
    NSDictionary *folders = variable(@"ld", @{@"one": @"a folder", @"other": @"%ld folders"});
    NSDictionary *entries = @{
        @"files": plural(@"%#@a@", files, nil),
        @"two": plural(@"%#@a@ in %#@b@.", files, folders),
        @"turned": plural(@"%2$#@b@ with %1$#@a@", files, folders),
        @"mixed": plural(@"%@ has %#@a@ and %@ %d%%", files, nil),
        @"within": plural(@"%#@a@", variable(@"d", @{@"one": @"one", @"other": @"%1$d in %2$#@b@"}), folders),
        @"next": plural(@"%#@a@ %d", variable(@"d", @{@"one": @"one", @"other": @"<%d %d>"}), nil),
        @"real": plural(@"%#@a@", variable(@"f", @{@"one": @"%.1f mile", @"other": @"%.1f miles"}), nil),
        @"object": plural(@"%#@a@", variable(@"@", @{@"one": @"%@ mile", @"other": @"%@ miles"}), nil),
        @"no word": plural(@"%#@a@", variable(@"d", @{@"one": @"one"}), nil),
        @"no type": plural(@"%#@a@", variable(@"", @{@"other": @"x"}), nil),
        @"unknown": plural(@"%#@c@ and %d", files, nil),
        @"text": @"only text",
        @"hello": @"before the strings",
        @"no format": @{@"a": files},
        @"a number": @5,
    };
    EXPECT([entries writeToFile:[[bundle resourcePath] stringByAppendingPathComponent:@"en.lproj/Localizable.stringsdict"] atomically:NO]);
    NSLocale *english = [NSLocale localeWithLocaleIdentifier:@"en_US"], *russian = [NSLocale localeWithLocaleIdentifier:@"ru_RU"];
#define FIND(KEY) [bundle localizedStringForKey:KEY value:nil table:nil]
#define PLURAL(LOCALE, KEY, ...) text([[[NSString alloc] initWithFormat:FIND(KEY) locale:LOCALE, __VA_ARGS__] autorelease])
    EXPECT_CSTR(text(FIND(@"files")), "%#@a@");
    EXPECT_CSTR(PLURAL(english, @"files", 0), "no files");
    EXPECT_CSTR(PLURAL(english, @"files", 1), "1 file");
    EXPECT_CSTR(PLURAL(english, @"files", 2), "2 files");
    EXPECT_CSTR(PLURAL(english, @"files", -1), "-1 file");
    EXPECT_CSTR(PLURAL(russian, @"files", 2), "2 few files");
    EXPECT_CSTR(PLURAL(russian, @"files", 21), "21 file");
    EXPECT_CSTR(PLURAL(russian, @"files", 5), "5 files");
    EXPECT_CSTR(PLURAL(english, @"two", 1, 2L), "1 file in 2 folders.");
    EXPECT_CSTR(PLURAL(english, @"turned", 3, 1L), "a folder with 3 files");
    EXPECT_CSTR(PLURAL(english, @"mixed", @"A", 1, @"B", 7), "A has 1 file and B 7%");
    EXPECT_CSTR(PLURAL(english, @"within", 3, 2L), "3 in 2 folders");
    EXPECT_CSTR(PLURAL(english, @"next", 2, 7), "<2 7> 7");
    EXPECT_CSTR(PLURAL(english, @"real", 1.0), "1.0 mile");
    EXPECT_CSTR(PLURAL(english, @"real", 1.5), "1.5 miles");
    EXPECT_CSTR(PLURAL(english, @"object", @1), "1 mile");
    EXPECT_CSTR(PLURAL(english, @"object", @"z"), "(null)");
    EXPECT_CSTR(PLURAL(english, @"no word", 1), "one");
    EXPECT_CSTR(PLURAL(english, @"no word", 2), "(null)");
    EXPECT_CSTR(PLURAL(english, @"no type", 2), "(null)");
    EXPECT_CSTR(PLURAL(english, @"unknown", 2), "%#@c@ and 2");
    EXPECT_CSTR(text(FIND(@"text")), "only text");
    EXPECT_CSTR(text(FIND(@"hello")), "before the strings");
    EXPECT_CSTR(text(FIND(@"empty")), "");
    EXPECT_CSTR(text([@"a " stringByAppendingFormat:FIND(@"files"), 0]), "a no files");
    /* The rules are the string's and not its text's. */
    NSString *copy = [[FIND(@"files") copy] autorelease], *other = [NSString stringWithUTF8String:"%#@a@ %@"];
    EXPECT_CSTR(text([NSString stringWithFormat:copy, 0]), "no files");
    EXPECT_CSTR(text([NSString stringWithFormat:other, @"x"]), "%#@a@ x");
    for (NSString *key in @[@"no format", @"a number"]) {
        BOOL raised = NO;
        @try {
            FIND(key);
        } @catch (NSException *exception) {
            raised = [[exception name] isEqual:NSInvalidArgumentException];
        }
        EXPECT(raised);
    }
}
#pragma clang diagnostic pop

TEST(languages, "+[NSBundle preferredLocalizationsFromArray:forPreferences:]") {
    static const struct {
        const char *exist, *preferred, *result;
    } rows[] = {
        {"en fr zh-Hans zh-Hant pt-BR pt-PT de en-GB Spanish", "fr", "fr"},
        {"en fr zh-Hans zh-Hant pt-BR pt-PT de en-GB Spanish", "fr-CA", "fr"},
        {"en fr zh-Hans zh-Hant pt-BR pt-PT de en-GB Spanish", "ja", "en"},
        {"en fr zh-Hans zh-Hant pt-BR pt-PT de en-GB Spanish", "ja de fr", "de"},
        {"en fr zh-Hans zh-Hant pt-BR pt-PT de en-GB Spanish", "zh", "zh-Hans"},
        {"en fr zh-Hans zh-Hant pt-BR pt-PT de en-GB Spanish", "zh-TW", "zh-Hant"},
        {"en fr zh-Hans zh-Hant pt-BR pt-PT de en-GB Spanish", "zh-Hans-US", "zh-Hans"},
        {"en fr zh-Hans zh-Hant pt-BR pt-PT de en-GB Spanish", "pt", "pt-BR"},
        {"en fr zh-Hans zh-Hant pt-BR pt-PT de en-GB Spanish", "pt-AO", "pt-PT"},
        {"en fr zh-Hans zh-Hant pt-BR pt-PT de en-GB Spanish", "en-AU", "en-GB en"},
        {"en fr zh-Hans zh-Hant pt-BR pt-PT de en-GB Spanish", "en-US", "en"},
        {"en fr zh-Hans zh-Hant pt-BR pt-PT de en-GB Spanish", "es-MX", "Spanish"},
        {"en fr zh-Hans zh-Hant pt-BR pt-PT de en-GB Spanish", "de_CH", "de"},
        {"en fr fr-CA", "fr-CA", "fr-CA fr"},
        {"en es es-419 es-ES", "es-AR", "es-419 es"},
        {"en es es-419 es-ES", "es-ES", "es-ES es"},
        {"de zh-Hans-CN zh-Hant-HK zh-Hant-TW", "zh-MO", "zh-Hant-HK zh-Hant-TW"},
        {"de zh_CN zh_TW", "zh-HK", "zh_TW"},
        {"de no iw", "nn", "no"},
        {"de no iw", "he", "iw"},
        {"en sr sr-Latn", "sr-Latn", "sr-Latn"},
        {"de en-001 en", "en-IN", "en-001 en"},
        {"de es-MX", "es-ES", "es-MX"},
        {"ja fr", "de", "ja"},
        {"Base fr", "de", "Base"},
    };
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++) {
        tq_note("row %zu, %s", i, rows[i].preferred);
        EXPECT_CSTR(joined([NSBundle preferredLocalizationsFromArray:[@(rows[i].exist) componentsSeparatedByString:@" "]
                                                      forPreferences:[@(rows[i].preferred) componentsSeparatedByString:@" "]]),
                    rows[i].result);
    }
    EXPECT_CSTR(joined([NSBundle preferredLocalizationsFromArray:@[] forPreferences:@[ @"fr" ]]), "en");
    NSBundle *bundle = application();
    EXPECT_CSTR(joined([[bundle localizations] sortedArrayUsingSelector:@selector(compare:)]), "Base en fr");
    EXPECT_CSTR(joined([bundle preferredLocalizations]), "en");
}

static NSURL *plug_in(NSDictionary *more) {
    chdir(tq_scratch());
    put_info(@"P.bundle/Contents", more);
    NSString *code = [@"P.bundle/Contents" stringByAppendingPathComponent:CODE_FOLDER];
    mkdir([code fileSystemRepresentation], 0755);
    EXPECT([[NSFileManager defaultManager] copyItemAtPath:@TQ_PLUGIN toPath:[code stringByAppendingPathComponent:@"Code"] error:NULL]);
    return [NSURL fileURLWithPath:@"P.bundle"];
}

TEST(code, "-[NSBundle loadAndReturnError:]") {
    NSBundle *bundle = [NSBundle bundleWithURL:plug_in(@{@"NSPrincipalClass" : @"TqtPlug"})];
    NSMutableArray *seen = [NSMutableArray array];
    id observer = [[NSNotificationCenter defaultCenter] addObserverForName:NSBundleDidLoadNotification
                                                                    object:nil
                                                                     queue:nil
                                                                usingBlock:^(NSNotification *notice) {
                                                                    [seen addObjectsFromArray:[[notice userInfo] objectForKey:NSLoadedClasses]];
                                                                }];
    NSError *error = nil;
    EXPECT(![bundle isLoaded] && [bundle preflightAndReturnError:NULL] && !NSClassFromString(@"TqtPlug"));
    EXPECT_UINT([[bundle executableArchitectures] count], 1);
    EXPECT([bundle loadAndReturnError:&error]);
    EXPECT([bundle isLoaded] && [bundle load]);
    [[NSNotificationCenter defaultCenter] removeObserver:observer];
    EXPECT_CSTR(joined(seen), "TqtPlug");
    EXPECT_PTR([bundle principalClass], NSClassFromString(@"TqtPlug"));
    EXPECT_PTR([bundle classNamed:@"TqtNone"], NULL);
    EXPECT_PTR([bundle classNamed:@"NSString"], NULL);
    EXPECT_CSTR(text([[[NSBundle bundleForClass:[bundle principalClass]] bundlePath] lastPathComponent]), "P.bundle");

    CFBundleRef other = CFBundleCreate(NULL, (CFURLRef)[bundle bundleURL]);
    int (*number)(void) = (int (*)(void))CFBundleGetFunctionPointerForName(other, CFSTR("tqt_number"));
    int *data = CFBundleGetDataPointerForName(other, CFSTR("tqt_data"));
    EXPECT(number && number() == 42);
    EXPECT(data && *data == 7);
    EXPECT_PTR(CFBundleGetFunctionPointerForName(other, CFSTR("tqt_none")), NULL);
    EXPECT(CFBundleIsExecutableLoaded(other));
    CFRelease(other);
}

TEST(bundles_of_classes, "+[NSBundle bundleForClass:]") {
    Class none = Nil;
    EXPECT_PTR([NSBundle bundleForClass:none], [NSBundle mainBundle]);
#ifdef __APPLE__
    EXPECT_CSTR(text([[NSBundle bundleForClass:[NSString class]] bundleIdentifier]), "com.apple.Foundation");
    EXPECT_CSTR(text([[NSBundle bundleForClass:[NSBundle class]] bundleIdentifier]), "com.apple.Foundation");
#else
    EXPECT_PTR([NSBundle bundleForClass:[NSString class]], [NSBundle bundleForClass:[NSBundle class]]);
#endif
}

TEST(code_that_is_none, "-[NSBundle preflightAndReturnError:]") {
    NSBundle *bundle = application();
    NSError *error = nil;
    EXPECT(![bundle loadAndReturnError:&error]);
    EXPECT_INT([error code], NSFileNoSuchFileError);
    EXPECT_CSTR(text([[[error userInfo] objectForKey:@"NSBundlePath"] lastPathComponent]), "My.app");
    put([@"My.app/Contents" stringByAppendingPathComponent:[CODE_FOLDER stringByAppendingPathComponent:@"Code"]], @"this is no code at all");
    bundle = application();
    EXPECT(![bundle load] && ![bundle preflightAndReturnError:&error] && [[error domain] isEqual:NSCocoaErrorDomain]);
}

static void *own_factory(CFAllocatorRef allocator, CFUUIDRef type) { return allocator == NULL && type ? (void *)"made" : NULL; }

TEST(plug_ins, "CFPlugInInstanceCreate") {
    CFUUIDRef factory = CFUUIDCreate(NULL), type = CFUUIDCreate(NULL), other = CFUUIDCreate(NULL);
    EXPECT(CFPlugInRegisterFactoryFunction(factory, own_factory) && CFPlugInRegisterPlugInType(factory, type));
    CFArrayRef found = CFPlugInFindFactoriesForPlugInType(type);
    EXPECT_INT(CFArrayGetCount(found), 1);
    EXPECT(CFEqual(CFArrayGetValueAtIndex(found, 0), factory));
    CFRelease(found);
    EXPECT_CSTR((const char *)CFPlugInInstanceCreate(NULL, factory, type), "made");
    EXPECT_PTR(CFPlugInInstanceCreate(NULL, factory, other), NULL);
    CFPlugInAddInstanceForFactory(factory);
    CFPlugInRemoveInstanceForFactory(factory);
    EXPECT(CFPlugInUnregisterFactory(factory));

    NSDictionary *info = @{
        @"CFPlugInFactories" : @{@"11111111-0000-0000-0000-000000000001" : @"tqt_factory"},
        @"CFPlugInTypes" : @{@"11111111-0000-0000-0000-000000000002" : @[ @"11111111-0000-0000-0000-000000000001" ]}
    };
    CFPlugInRef plug = CFPlugInCreate(NULL, (CFURLRef)plug_in(info));
    CFUUIDRef named = CFUUIDCreateFromString(NULL, CFSTR("11111111-0000-0000-0000-000000000001"));
    CFUUIDRef kind = CFUUIDCreateFromString(NULL, CFSTR("11111111-0000-0000-0000-000000000002"));
    EXPECT(plug && CFPlugInGetBundle(plug) != NULL);
    EXPECT_PTR(CFPlugInInstanceCreate(NULL, named, kind), kind);
    CFRelease(named);
    CFRelease(kind);
    CFRelease(factory);
    CFRelease(type);
    CFRelease(other);
}
