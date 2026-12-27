/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/files.md */
#include "../Harness/tq.h"

#include <CoreFoundation/CoreFoundation.h>
#import <Foundation/Foundation.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#pragma clang diagnostic ignored "-Wdeprecated-declarations" /* programs still call them */

#define DATA(TEXT) [NSData dataWithBytes:(TEXT) length:sizeof(TEXT) - 1]
static const char *text(id object) { return object ? [[object description] UTF8String] : "-"; }
static void put(NSString *path, NSData *data) { EXPECT([data writeToFile:path atomically:NO]); }
static mode_t mode_of(const char *path) {
    struct stat found;
    return lstat(path, &found) ? 0 : found.st_mode;
}

TEST(data_read, "+[NSData dataWithContentsOfFile:options:error:]") {
    chdir(tq_scratch());
    put(@"f", DATA("hey"));
    mkdir("folder", 0755);
    EXPECT([[NSData dataWithContentsOfFile:@"f"] isEqual:DATA("hey")]);
    EXPECT([[NSData dataWithContentsOfURL:[NSURL fileURLWithPath:@"f"]] isEqual:DATA("hey")]);
    NSMutableData *own = [NSMutableData dataWithContentsOfFile:@"f"];
    [own appendData:DATA("!")];
    EXPECT([own isEqual:DATA("hey!")]);
    static const struct {
        const char *path;
        NSInteger code;
    } none[] = {{"none", NSFileReadNoSuchFileError}, {"folder", NSFileReadUnknownError}, {"f/x", NSFileReadUnknownError}, {"", NSFileReadInvalidFileNameError}};
    for (size_t i = 0; i < sizeof none / sizeof *none; i++) {
        NSError *error = nil;
        tq_note("path %s", none[i].path);
        EXPECT_PTR([NSData dataWithContentsOfFile:[NSString stringWithUTF8String:none[i].path] options:0 error:&error], NULL);
        EXPECT_INT([error code], none[i].code);
    }
    NSError *error = nil;
    [NSData dataWithContentsOfFile:@"none" options:0 error:&error];
    EXPECT_CSTR(text([[error userInfo] objectForKey:NSFilePathErrorKey]), "none");
    EXPECT_CSTR(text([[[error userInfo] objectForKey:NSUnderlyingErrorKey] domain]), "NSPOSIXErrorDomain");
    EXPECT_PTR([NSData dataWithContentsOfURL:[NSURL URLWithString:@"foo://x"] options:0 error:&error], NULL);
    EXPECT_INT([error code], NSFileReadUnknownError);
    NSString *nothing = nil;
    EXPECT_CSTR(text([CAUGHT([NSData dataWithContentsOfFile:nothing options:0 error:NULL]) name]), "NSInvalidArgumentException");
}

TEST(data_written, "-[NSData writeToFile:options:error:]") {
    chdir(tq_scratch());
    umask(022);
    mkdir("folder", 0755);
    NSError *error = nil;
#define FAILS(PATH, OPTIONS, CODE) EXPECT(![DATA("x") writeToFile:PATH options:OPTIONS error:&error] && [error code] == CODE)
    FAILS(@"none/x", 0, NSFileNoSuchFileError);
    FAILS(@"none/x", NSDataWritingAtomic, NSFileNoSuchFileError);
    FAILS(@"folder", 0, NSFileWriteUnknownError);
    FAILS(@"folder", NSDataWritingAtomic, NSFileWriteUnknownError);
    FAILS(@"", 0, NSFileNoSuchFileError);
    EXPECT([DATA("x") writeToFile:@"new" options:NSDataWritingWithoutOverwriting error:NULL]);
    FAILS(@"new", NSDataWritingWithoutOverwriting, NSFileWriteFileExistsError);
    EXPECT_UINT(mode_of("new"), S_IFREG | 0644);
    chmod("new", 0755);
    EXPECT([DATA("yy") writeToFile:@"new" options:NSDataWritingAtomic error:NULL]);
    EXPECT_UINT(mode_of("new"), S_IFREG | 0755); /* a file that is replaced keeps its mode */
    symlink("new", "link");
    EXPECT([DATA("z") writeToFile:@"link" options:0 error:NULL]);
    EXPECT(S_ISLNK(mode_of("link")) && [[NSData dataWithContentsOfFile:@"new"] isEqual:DATA("z")]);
    EXPECT([DATA("w") writeToFile:@"link" options:NSDataWritingAtomic error:NULL]);
    EXPECT(S_ISREG(mode_of("link")) && [[NSData dataWithContentsOfFile:@"new"] isEqual:DATA("z")]);
    EXPECT(![DATA("x") writeToURL:[NSURL URLWithString:@"http://h/"] options:0 error:&error] && [error code] == NSFileWriteUnsupportedSchemeError);
    EXPECT(CAUGHT([DATA("x") writeToFile:@"both" options:NSDataWritingAtomic | NSDataWritingWithoutOverwriting error:NULL]));
}

/* The bytes; what the encoding is found to be, 0 if it is not, and what they say; and what they say in UTF-8, ASCII and UTF-16. */
TEST(strings_read, "+[NSString stringWithContentsOfFile:usedEncoding:error:]") {
    chdir(tq_scratch());
    put(@"wide", DATA("\xFF\xFE" "a\0"));
    put(@"marked", DATA("\xEF\xBB\xBF" "a"));
    put(@"latin", DATA("a\xE9"));
    put(@"plain", DATA("hey!"));
    NSStringEncoding used = 0;
    NSError *error = nil;
#define USED(PATH) [NSString stringWithContentsOfFile:PATH usedEncoding:&used error:&error]
#define AS(PATH, ENCODING) [NSString stringWithContentsOfFile:PATH encoding:ENCODING error:&error]
    EXPECT_CSTR(text(USED(@"wide")), "a");
    EXPECT_UINT(used, NSUnicodeStringEncoding);
    EXPECT_CSTR(text(USED(@"marked")), "a");
    EXPECT_UINT(used, NSUTF8StringEncoding);
    EXPECT_CSTR(text(USED(@"plain")), "hey!");
    EXPECT_PTR(USED(@"latin"), NULL);
    EXPECT_INT([error code], NSFileReadUnknownStringEncodingError);
    EXPECT_PTR(USED(@"none"), NULL);
    EXPECT_INT([error code], NSFileReadNoSuchFileError);
    EXPECT_CSTR(text(AS(@"wide", NSUnicodeStringEncoding)), "a");
    EXPECT_CSTR(text(AS(@"marked", NSUTF8StringEncoding)), "a");
    EXPECT_CSTR(text(AS(@"latin", NSASCIIStringEncoding)), "a\xC3\xA9");
    EXPECT_CSTR(text(AS(@"latin", NSISOLatin1StringEncoding)), "a\xC3\xA9");
    EXPECT_PTR(AS(@"latin", NSUTF8StringEncoding), NULL);
    EXPECT_INT([error code], NSFileReadInapplicableStringEncodingError);
    EXPECT_UINT([[[error userInfo] objectForKey:NSStringEncodingErrorKey] unsignedLongValue], NSUTF8StringEncoding);
    EXPECT_CSTR(text([NSString stringWithContentsOfFile:@"latin"]), "a\xC3\x88"); /* Mac Roman, where nothing else is known */
}

TEST(strings_written, "-[NSString writeToFile:atomically:encoding:error:]") {
    chdir(tq_scratch());
    NSError *error = nil;
    NSStringEncoding used = 0;
    EXPECT([@"\u00E9" writeToFile:@"wide" atomically:YES encoding:NSUnicodeStringEncoding error:NULL]);
    EXPECT([[NSData dataWithContentsOfFile:@"wide"] isEqual:DATA("\xFF\xFE\xE9\0")]);
    EXPECT([@"\u00E9" writeToFile:@"latin" atomically:YES encoding:NSISOLatin1StringEncoding error:NULL]);
    EXPECT([[NSData dataWithContentsOfFile:@"latin"] isEqual:DATA("\xE9")]);
    EXPECT_CSTR(text(USED(@"latin")), "\xC3\xA9"); /* the file says its encoding */
    EXPECT_UINT(used, NSISOLatin1StringEncoding);
    EXPECT(![@"\u00E9" writeToFile:@"ascii" atomically:YES encoding:NSASCIIStringEncoding error:&error]);
    EXPECT_INT([error code], NSFileWriteInapplicableStringEncodingError);
    EXPECT(access("ascii", F_OK) != 0);
    EXPECT(![@"a" writeToFile:@"none/x" atomically:YES encoding:NSUTF8StringEncoding error:&error] && [error code] == NSFileNoSuchFileError);
}

TEST(containers, "+[NSDictionary dictionaryWithContentsOfFile:]") {
    chdir(tq_scratch());
    NSError *error = nil;
    id list = @{@"a" : @1};
    EXPECT([list writeToFile:@"d" atomically:YES] && [@[@1] writeToFile:@"a" atomically:YES]);
    EXPECT([[NSDictionary dictionaryWithContentsOfFile:@"d"] isEqual:list] && [[NSArray arrayWithContentsOfFile:@"a"] isEqual:@[@1]]);
    EXPECT_BYTES([[NSData dataWithContentsOfFile:@"d"] bytes], 5, "<?xml", 5);
    EXPECT_PTR([NSArray arrayWithContentsOfFile:@"d"], NULL);
    EXPECT(![@{@"a" : [NSNull null]} writeToFile:@"bad" atomically:YES] && access("bad", F_OK) != 0);
    EXPECT(![@{@"a" : [NSNull null]} writeToURL:[NSURL fileURLWithPath:@"bad"] error:&error] && [error code] == NSPropertyListWriteStreamError);
    EXPECT_PTR([NSDictionary dictionaryWithContentsOfURL:[NSURL fileURLWithPath:@"a"] error:&error], NULL);
    EXPECT_INT([error code], NSFileReadCorruptFileError);
    EXPECT_PTR([NSDictionary dictionaryWithContentsOfURL:[NSURL fileURLWithPath:@"none"] error:&error], NULL);
    EXPECT_INT([error code], NSFileReadNoSuchFileError);
    NSMutableArray *own = [NSMutableArray arrayWithContentsOfFile:@"a"];
    [own addObject:@2];
    EXPECT([own isEqual:(@[@1, @2])]);
}

/* ---- The manager */

#define MANAGER [NSFileManager defaultManager]
#define SORTED(LIST) text([[(LIST) sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@" "])
/* The code of the error of a call that must fail. */
#define CODE(...) (error = nil, (__VA_ARGS__) ? 0 : [error code])

/* d with f, .h, the folder x with g in it, and l, a link to x. */
static void tree(void) {
    chdir(tq_scratch());
    umask(022);
    EXPECT([MANAGER createDirectoryAtPath:@"d/x" withIntermediateDirectories:YES attributes:nil error:NULL]);
    put(@"d/f", DATA("hey"));
    put(@"d/.h", DATA(""));
    put(@"d/x/g", DATA("g"));
    symlink("x", "d/l");
}

TEST(folders_made, "-[NSFileManager createDirectoryAtPath:withIntermediateDirectories:attributes:error:]") {
    tree();
    NSError *error = nil;
#define MAKE(PATH, ALL) CODE([MANAGER createDirectoryAtPath:PATH withIntermediateDirectories:ALL attributes:nil error:&error])
    EXPECT_INT(MAKE(@"new", NO), 0);
    EXPECT_INT(MAKE(@"new", NO), NSFileWriteFileExistsError);
    EXPECT_INT(MAKE(@"new", YES), 0);
    EXPECT_INT(MAKE(@"a/b", NO), NSFileNoSuchFileError);
    EXPECT_INT(MAKE(@"d/f", YES), NSFileWriteFileExistsError);
    EXPECT_INT(MAKE(@"d/f/x", YES), NSFileWriteUnknownError);
    EXPECT_INT(MAKE(@"", YES), NSFileNoSuchFileError);
    EXPECT([MANAGER createDirectoryAtPath:@"p/q" withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions : @0700} error:NULL]);
    EXPECT_UINT(mode_of("p/q") & 07777, 0700);
    EXPECT_INT(CODE([MANAGER createDirectoryAtURL:[NSURL URLWithString:@"http://h/a"] withIntermediateDirectories:YES attributes:nil error:&error]),
               NSFileWriteUnsupportedSchemeError);
}

TEST(folders_read, "-[NSFileManager contentsOfDirectoryAtPath:error:]") {
    tree();
    NSError *error = nil;
    EXPECT_CSTR(SORTED([MANAGER contentsOfDirectoryAtPath:@"d" error:NULL]), ".h f l x");
    EXPECT_CSTR(SORTED([MANAGER subpathsOfDirectoryAtPath:@"d" error:NULL]), ".h f l x x/g");
    EXPECT_INT(CODE([MANAGER contentsOfDirectoryAtPath:@"none" error:&error]), NSFileReadNoSuchFileError);
    EXPECT_INT(CODE([MANAGER contentsOfDirectoryAtPath:@"d/f" error:&error]), NSFileReadUnknownError);
    EXPECT_INT(CODE([MANAGER subpathsOfDirectoryAtPath:@"none" error:&error]), NSFileReadNoSuchFileError);
    EXPECT_PTR([MANAGER subpathsAtPath:@"none"], NULL);
    NSArray *urls = [MANAGER contentsOfDirectoryAtURL:[NSURL fileURLWithPath:@"d"]
                           includingPropertiesForKeys:nil
                                              options:NSDirectoryEnumerationSkipsHiddenFiles
                                                error:NULL];
    NSMutableArray *names = [NSMutableArray array];
    for (NSURL *url in urls)
        [names addObject:[url lastPathComponent]];
    EXPECT_CSTR(SORTED(names), "f l x");
    for (NSURL *url in urls)
        EXPECT([url baseURL] == nil && [url hasDirectoryPath] == [[url lastPathComponent] isEqual:@"x"]);
}

TEST(enumerators, "-[NSFileManager enumeratorAtPath:]") {
    tree();
    NSMutableArray *seen = [NSMutableArray array];
    NSDirectoryEnumerator *each = [MANAGER enumeratorAtPath:@"d"];
    for (NSString *path in each)
        [seen addObject:[NSString stringWithFormat:@"%@:%lu:%@", path, (unsigned long)[each level], [[[each fileAttributes] fileType] substringFromIndex:10]]];
    EXPECT_CSTR(SORTED(seen), ".h:1:Regular f:1:Regular l:1:SymbolicLink x/g:2:Regular x:1:Directory");
    seen = [NSMutableArray array];
    each = [MANAGER enumeratorAtPath:@"d"];
    for (NSString *path in each) {
        [seen addObject:path];
        if ([path isEqual:@"x"])
            [each skipDescendants];
    }
    EXPECT_CSTR(SORTED(seen), ".h f l x");
    EXPECT_PTR([MANAGER enumeratorAtPath:@"none"], NULL);
    EXPECT_UINT([[[MANAGER enumeratorAtPath:@"d/f"] allObjects] count], 0);

    /* on the way out too: a folder, what is in it, the folder */
    NSURL *top = [NSURL fileURLWithPath:@"d"];
    each = [MANAGER enumeratorAtURL:top includingPropertiesForKeys:nil options:NSDirectoryEnumerationIncludesDirectoriesPostOrder errorHandler:nil];
    seen = [NSMutableArray array];
    for (NSURL *url in each)
        if ([@[@"x", @"g"] containsObject:[url lastPathComponent]])
            [seen addObject:[NSString stringWithFormat:@"%@%lu%s", [url lastPathComponent], (unsigned long)[each level],
                                                       [each isEnumeratingDirectoryPostOrder] ? "!" : ""]];
    EXPECT_CSTR([[seen componentsJoinedByString:@" "] UTF8String], "x1 g2 x1!");
    each = [MANAGER enumeratorAtURL:top includingPropertiesForKeys:nil options:NSDirectoryEnumerationProducesRelativePathURLs errorHandler:nil];
    seen = [NSMutableArray array];
    for (NSURL *url in each)
        [seen addObject:[url relativeString]];
    EXPECT_CSTR(SORTED(seen), ".h f l x/ x/g");
    __block NSInteger code = 0;
    each = [MANAGER enumeratorAtURL:[NSURL fileURLWithPath:@"none"] includingPropertiesForKeys:nil options:0 errorHandler:^BOOL(NSURL *url, NSError *error) {
        code = [url isFileURL] ? [error code] : -1;
        return YES;
    }];
    EXPECT_PTR([each nextObject], NULL);
    EXPECT_INT(code, NSFileReadNoSuchFileError);
}

TEST(attributes, "-[NSFileManager attributesOfItemAtPath:error:]") {
    tree();
    NSError *error = nil;
    NSDictionary *found = [MANAGER attributesOfItemAtPath:@"d/f" error:NULL];
    EXPECT([[found fileType] isEqual:NSFileTypeRegular] && [found fileSize] == 3 && [found filePosixPermissions] == 0644);
    EXPECT_UINT([[found fileOwnerAccountID] unsignedIntValue], getuid());
    EXPECT([[found objectForKey:NSFileReferenceCount] isEqual:@1] && ![found fileIsImmutable]);
    EXPECT([[[MANAGER attributesOfItemAtPath:@"d" error:NULL] fileType] isEqual:NSFileTypeDirectory]);
    EXPECT([[[MANAGER attributesOfItemAtPath:@"d/l" error:NULL] fileType] isEqual:NSFileTypeSymbolicLink]);
    EXPECT([[[MANAGER attributesOfItemAtPath:@"/dev/null" error:NULL] fileType] isEqual:NSFileTypeCharacterSpecial]);
    EXPECT_INT(CODE([MANAGER attributesOfItemAtPath:@"none" error:&error]), NSFileReadNoSuchFileError);
    EXPECT_PTR([@{} fileType], NULL);

    NSDate *date = [NSDate dateWithTimeIntervalSinceReferenceDate:1000.25];
    EXPECT([MANAGER setAttributes:@{NSFilePosixPermissions : @0600, NSFileModificationDate : date, @"other" : @1} ofItemAtPath:@"d/f" error:NULL]);
    found = [MANAGER attributesOfItemAtPath:@"d/f" error:NULL];
    EXPECT_UINT([found filePosixPermissions], 0600);
    EXPECT_REAL([[found fileModificationDate] timeIntervalSinceDate:date], 0, 0.001);
    EXPECT_INT(CODE([MANAGER setAttributes:@{NSFilePosixPermissions : @0600} ofItemAtPath:@"none" error:&error]), NSFileNoSuchFileError);

    found = [MANAGER attributesOfFileSystemForPath:@"d" error:NULL];
    EXPECT([[found objectForKey:NSFileSystemSize] unsignedLongLongValue] >= [[found objectForKey:NSFileSystemFreeSize] unsignedLongLongValue]);
    EXPECT_INT(CODE([MANAGER attributesOfFileSystemForPath:@"none" error:&error]), NSFileReadNoSuchFileError);
}

TEST(copies, "-[NSFileManager copyItemAtPath:toPath:error:]") {
    tree();
    NSError *error = nil;
    NSDate *date = [NSDate dateWithTimeIntervalSinceReferenceDate:1000];
    [MANAGER setAttributes:@{NSFilePosixPermissions : @0640, NSFileModificationDate : date} ofItemAtPath:@"d/f" error:NULL];
#define COPY(FROM, TO) CODE([MANAGER copyItemAtPath:FROM toPath:TO error:&error])
    EXPECT_INT(COPY(@"d", @"e"), 0);
    EXPECT_CSTR(SORTED([MANAGER subpathsAtPath:@"e"]), ".h f l x x/g");
    EXPECT([MANAGER contentsEqualAtPath:@"d" andPath:@"e"]);
    EXPECT(S_ISLNK(mode_of("e/l")));
    EXPECT_UINT(mode_of("e/f") & 07777, 0640);
    EXPECT_REAL([[[MANAGER attributesOfItemAtPath:@"e/f" error:NULL] fileModificationDate] timeIntervalSinceDate:date], 0, 0.001);
    EXPECT_INT(COPY(@"d/f", @"e/f"), NSFileWriteFileExistsError);
    EXPECT_INT(COPY(@"d/f", @"d/f"), NSFileWriteFileExistsError);
    EXPECT_INT(COPY(@"none", @"n"), NSFileReadNoSuchFileError);
    EXPECT_INT(COPY(@"d/f", @"none/n"), NSFileNoSuchFileError);
    put(@"e/x/g", DATA("other"));
    EXPECT(![MANAGER contentsEqualAtPath:@"d" andPath:@"e"] && ![MANAGER contentsEqualAtPath:@"none" andPath:@"none"]);
}

TEST(moves, "-[NSFileManager moveItemAtPath:toPath:error:]") {
    tree();
    NSError *error = nil;
#define MOVE(FROM, TO) CODE([MANAGER moveItemAtPath:FROM toPath:TO error:&error])
    EXPECT_INT(MOVE(@"d/x", @"y"), 0);
    EXPECT([MANAGER fileExistsAtPath:@"y/g"] && ![MANAGER fileExistsAtPath:@"d/x"]);
    EXPECT_INT(MOVE(@"d/f", @"d/.h"), NSFileWriteFileExistsError);
    EXPECT_INT(MOVE(@"none", @"n"), NSFileNoSuchFileError);
    EXPECT_INT(MOVE(@"d/f", @"none/n"), NSFileNoSuchFileError);
    EXPECT_INT(MOVE(@"d", @"d/in"), NSFileWriteUnknownError);
    EXPECT_INT(CODE([MANAGER moveItemAtURL:[NSURL fileURLWithPath:@"d/f"] toURL:[NSURL fileURLWithPath:@"F"] error:&error]), 0);
    EXPECT_INT(MOVE(@"F", @"f"), 0); /* only the case differs */
}

TEST(links, "-[NSFileManager createSymbolicLinkAtPath:withDestinationPath:error:]") {
    tree();
    NSError *error = nil;
    EXPECT_INT(CODE([MANAGER createSymbolicLinkAtPath:@"s" withDestinationPath:@"nowhere" error:&error]), 0);
    EXPECT_CSTR(text([MANAGER destinationOfSymbolicLinkAtPath:@"s" error:NULL]), "nowhere");
    EXPECT(![MANAGER fileExistsAtPath:@"s"]);
    EXPECT_INT(CODE([MANAGER createSymbolicLinkAtPath:@"s" withDestinationPath:@"nowhere" error:&error]), NSFileWriteFileExistsError);
    EXPECT_INT(CODE([MANAGER destinationOfSymbolicLinkAtPath:@"d/f" error:&error]), NSFileReadUnknownError);
    EXPECT_INT(CODE([MANAGER linkItemAtPath:@"d" toPath:@"e" error:&error]), 0);
    EXPECT([[[MANAGER attributesOfItemAtPath:@"e/x/g" error:NULL] objectForKey:NSFileReferenceCount] isEqual:@2]);
}

TEST(removals, "-[NSFileManager removeItemAtPath:error:]") {
    tree();
    NSError *error = nil;
    EXPECT_INT(CODE([MANAGER removeItemAtPath:@"d/l" error:&error]), 0);
    EXPECT([MANAGER fileExistsAtPath:@"d/x/g"]); /* the link went, and not what it names */
    EXPECT_INT(CODE([MANAGER removeItemAtPath:@"d" error:&error]), 0);
    EXPECT(![MANAGER fileExistsAtPath:@"d"]);
    EXPECT_INT(CODE([MANAGER removeItemAtPath:@"d" error:&error]), NSFileNoSuchFileError);
    EXPECT_INT(CODE([MANAGER removeItemAtPath:@"" error:&error]), NSFileNoSuchFileError);
}

@interface TqtJudge : NSObject <NSFileManagerDelegate> {
  @public
    NSMutableArray *said;
}
@end
@implementation TqtJudge
- (BOOL)fileManager:(NSFileManager *)manager shouldCopyItemAtPath:(NSString *)from toPath:(NSString *)to {
    [said addObject:[NSString stringWithFormat:@"copy %@ %@", from, to]];
    return ![from hasSuffix:@".h"];
}
- (BOOL)fileManager:(NSFileManager *)manager shouldRemoveItemAtURL:(NSURL *)url {
    [said addObject:[@"remove " stringByAppendingString:[url lastPathComponent]]];
    return ![[url lastPathComponent] isEqual:@"g"];
}
- (BOOL)fileManager:(NSFileManager *)manager shouldProceedAfterError:(NSError *)error removingItemAtURL:(NSURL *)url {
    [said addObject:[@"failed " stringByAppendingString:[url lastPathComponent]]];
    return YES;
}
@end
TEST(delegate_of_a_manager, "-[NSFileManager setDelegate:]") {
    tree();
    NSFileManager *manager = [[[NSFileManager alloc] init] autorelease];
    TqtJudge *judge = [[[TqtJudge alloc] init] autorelease];
    judge->said = [NSMutableArray array];
    [manager setDelegate:judge];
    EXPECT([manager copyItemAtPath:@"d" toPath:@"e" error:NULL]);
    EXPECT_CSTR(SORTED(judge->said), "copy d e copy d/.h e/.h copy d/f e/f copy d/l e/l copy d/x e/x copy d/x/g e/x/g");
    EXPECT_CSTR(SORTED([manager subpathsAtPath:@"e"]), "f l x x/g");
    judge->said = [NSMutableArray array];
    EXPECT([manager removeItemAtURL:[NSURL fileURLWithPath:@"e/x"] error:NULL]);
    EXPECT_CSTR([[judge->said componentsJoinedByString:@" "] UTF8String], "remove x remove g failed x");
    EXPECT([manager fileExistsAtPath:@"e/x/g"]);
}

TEST(questions, "-[NSFileManager fileExistsAtPath:isDirectory:]") {
    tree();
    BOOL folder = NO;
    EXPECT([MANAGER fileExistsAtPath:@"d/l" isDirectory:&folder] && folder);
    EXPECT([MANAGER fileExistsAtPath:@"d/f" isDirectory:&folder] && !folder);
    NSString *nothing = nil;
    EXPECT(![MANAGER fileExistsAtPath:@"none"] && ![MANAGER fileExistsAtPath:@""] && ![MANAGER fileExistsAtPath:nothing]);
    EXPECT([MANAGER isReadableFileAtPath:@"d/f"] && [MANAGER isWritableFileAtPath:@"d/f"] && ![MANAGER isExecutableFileAtPath:@"d/f"]);
    EXPECT([MANAGER isExecutableFileAtPath:@"d"] && [MANAGER isDeletableFileAtPath:@"d/f"]);
    EXPECT([MANAGER changeCurrentDirectoryPath:@"d"] && ![MANAGER changeCurrentDirectoryPath:@"none"]);
    EXPECT_CSTR(text([[MANAGER currentDirectoryPath] lastPathComponent]), "d");
    EXPECT_CSTR(text([MANAGER displayNameAtPath:@"none/a.b"]), "a.b");
    EXPECT_CSTR([MANAGER fileSystemRepresentationWithPath:@"a b"], "a b");
    EXPECT_CSTR(text([MANAGER stringWithFileSystemRepresentation:"abc" length:2]), "ab");
    EXPECT(CAUGHT([MANAGER fileSystemRepresentationWithPath:@""]) && CAUGHT([MANAGER fileSystemRepresentationWithPath:nothing]));
}

TEST(files_made, "-[NSFileManager createFileAtPath:contents:attributes:]") {
    tree();
    EXPECT([MANAGER createFileAtPath:@"n" contents:nil attributes:@{NSFilePosixPermissions : @0700}]);
    EXPECT_UINT(mode_of("n"), S_IFREG | 0700);
    EXPECT([MANAGER createFileAtPath:@"d/f" contents:DATA("new") attributes:nil] && [[MANAGER contentsAtPath:@"d/f"] isEqual:DATA("new")]);
    EXPECT(![MANAGER createFileAtPath:@"none/n" contents:nil attributes:nil] && ![MANAGER createFileAtPath:@"d" contents:nil attributes:nil]);
    EXPECT_PTR([MANAGER contentsAtPath:@"none"], NULL);
}

TEST(replacing, "-[NSFileManager replaceItemAtURL:withItemAtURL:backupItemName:options:resultingItemURL:error:]") {
    tree();
    NSURL *old = [NSURL fileURLWithPath:@"d/f"], *new = [NSURL fileURLWithPath:@"n"], *result = nil;
    chmod("d/f", 0600);
    put(@"n", DATA("new"));
    EXPECT([MANAGER replaceItemAtURL:old withItemAtURL:new backupItemName:@"kept" options:0 resultingItemURL:&result error:NULL]);
    EXPECT_CSTR(text([result lastPathComponent]), "f");
    EXPECT([[MANAGER contentsAtPath:@"d/f"] isEqual:DATA("new")] && ![MANAGER fileExistsAtPath:@"n"] && ![MANAGER fileExistsAtPath:@"d/kept"]);
    EXPECT_UINT(mode_of("d/f") & 07777, 0600);
    put(@"n", DATA("newer"));
    EXPECT([MANAGER replaceItemAtURL:old
                       withItemAtURL:new
                      backupItemName:@"kept"
                             options:NSFileManagerItemReplacementWithoutDeletingBackupItem
                    resultingItemURL:NULL
                               error:NULL]);
    EXPECT([[MANAGER contentsAtPath:@"d/kept"] isEqual:DATA("new")] && [[MANAGER contentsAtPath:@"d/f"] isEqual:DATA("newer")]);
    NSError *error = nil;
    EXPECT(CODE([MANAGER replaceItemAtURL:old withItemAtURL:new backupItemName:nil options:0 resultingItemURL:NULL error:&error]) != 0);
}

TEST(relationships, "-[NSFileManager getRelationship:ofDirectoryAtURL:toItemAtURL:error:]") {
    tree();
    static const struct {
        const char *item;
        NSURLRelationship relation;
    } rows[] = {{"d/x/g", NSURLRelationshipContains}, {"d", NSURLRelationshipSame}, {".", NSURLRelationshipOther}};
    for (size_t i = 0; i < 3; i++) {
        NSURLRelationship seen = -1;
        NSURL *item = [NSURL fileURLWithPath:[NSString stringWithUTF8String:rows[i].item]];
        tq_note("item %s", rows[i].item);
        EXPECT([MANAGER getRelationship:&seen ofDirectoryAtURL:[NSURL fileURLWithPath:@"d"] toItemAtURL:item error:NULL]);
        EXPECT_INT(seen, rows[i].relation);
    }
}

TEST(search_paths, "NSSearchPathForDirectoriesInDomains") {
    NSError *error = nil;
    NSString *documents = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    EXPECT([documents isAbsolutePath]);
    EXPECT_UINT([NSSearchPathForDirectoriesInDomains(77, NSAllDomainsMask, YES) count], 0);
    EXPECT_UINT([NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSLocalDomainMask, YES) count], 0);
    EXPECT([NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSAllDomainsMask, YES) count] >= 3);
    EXPECT_CSTR(text([[[MANAGER URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask] firstObject] path]), [documents UTF8String]);
    EXPECT([[MANAGER URLForDirectory:NSCachesDirectory inDomain:NSUserDomainMask appropriateForURL:nil create:NO error:NULL] hasDirectoryPath]);
    EXPECT_INT(CODE([MANAGER URLForDirectory:77 inDomain:NSUserDomainMask appropriateForURL:nil create:NO error:&error]), NSFileReadUnknownError);
    chdir(tq_scratch());
    NSURL *place = [MANAGER URLForDirectory:NSItemReplacementDirectory inDomain:NSUserDomainMask appropriateForURL:[NSURL fileURLWithPath:@"."] create:YES error:NULL];
    BOOL folder = NO;
    EXPECT([MANAGER fileExistsAtPath:[place path] isDirectory:&folder] && folder && [MANAGER removeItemAtURL:place error:NULL]);
    EXPECT([[[MANAGER homeDirectoryForCurrentUser] path] isEqual:NSHomeDirectory()]);
    EXPECT_PTR([MANAGER homeDirectoryForUser:@"no such person"], NULL);
}

TEST(type_codes, "NSFileTypeForHFSTypeCode") {
    EXPECT_CSTR(text(NSFileTypeForHFSTypeCode(0x54455854)), "'TEXT'");
    EXPECT_CSTR(text(NSFileTypeForHFSTypeCode(0)), "''");
    EXPECT_UINT(NSHFSTypeCodeFromFileType(@"'TEXT'"), 0x54455854);
    EXPECT_UINT(NSHFSTypeCodeFromFileType(@"txt"), 0);
}

/* ---- Handles */

TEST(handles_of_files, "+[NSFileHandle fileHandleForReadingAtPath:]") {
    chdir(tq_scratch());
    put(@"h", DATA("hello world"));
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingAtPath:@"h"];
    EXPECT([[handle readDataOfLength:5] isEqual:DATA("hello")]);
    EXPECT_UINT([handle offsetInFile], 5);
    EXPECT([[handle availableData] isEqual:DATA(" world")]);
    EXPECT_UINT([[handle readDataToEndOfFile] length], 0);
    [handle seekToFileOffset:6];
    EXPECT([[handle readDataToEndOfFile] isEqual:DATA("world")]);
    EXPECT_UINT([handle seekToEndOfFile], 11);
    EXPECT_CSTR(text([CAUGHT([handle writeData:DATA("x")]) name]), "NSFileHandleOperationException");
    [handle closeFile];
    [handle closeFile];
    EXPECT(CAUGHT([handle readDataOfLength:1]) && CAUGHT([handle fileDescriptor]));

    handle = [NSFileHandle fileHandleForUpdatingAtPath:@"h"];
    NSError *error = nil;
    unsigned long long place = 0;
    EXPECT([handle seekToOffset:6 error:NULL] && [handle writeData:DATA("W") error:NULL] && [handle getOffset:&place error:NULL]);
    EXPECT_UINT(place, 7);
    EXPECT([handle truncateAtOffset:8 error:NULL] && [handle synchronizeAndReturnError:NULL] && [handle closeAndReturnError:NULL]);
    EXPECT([[NSData dataWithContentsOfFile:@"h"] isEqual:DATA("hello Wo")]);
    EXPECT_INT(CODE([handle readDataUpToLength:1 error:&error]), NSFileReadUnknownError);
    EXPECT_INT(CODE([handle writeData:DATA("x") error:&error]), NSFileWriteUnknownError);

    EXPECT_PTR([NSFileHandle fileHandleForReadingAtPath:@"none"], NULL);
    EXPECT_PTR([NSFileHandle fileHandleForWritingAtPath:@"."], NULL);
    EXPECT_INT(CODE([NSFileHandle fileHandleForReadingFromURL:[NSURL fileURLWithPath:@"none"] error:&error]), NSFileNoSuchFileError);
}

TEST(pipes, "+[NSPipe pipe]") {
    NSPipe *pipe = [NSPipe pipe];
    NSFileHandle *reader = [pipe fileHandleForReading], *writer = [pipe fileHandleForWriting];
    [writer writeData:DATA("one")];
    EXPECT([[reader availableData] isEqual:DATA("one")]);
    EXPECT(CAUGHT([reader offsetInFile]));
    [writer writeData:DATA("two")];
    [writer closeFile];
    EXPECT([[reader readDataToEndOfFile] isEqual:DATA("two")]);
    EXPECT_UINT([[reader availableData] length], 0);
    NSFileHandle *nowhere = [NSFileHandle fileHandleWithNullDevice];
    [nowhere writeData:DATA("x")];
    EXPECT_UINT([[nowhere readDataToEndOfFile] length], 0);
    EXPECT_INT([[NSFileHandle fileHandleWithStandardError] fileDescriptor], 2);
}

TEST(in_the_background, "-[NSFileHandle readInBackgroundAndNotify]") {
    NSPipe *pipe = [NSPipe pipe];
    NSFileHandle *reader = [pipe fileHandleForReading], *writer = [pipe fileHandleForWriting];
    NSMutableArray *seen = [NSMutableArray array];
    NSArray *names = @[NSFileHandleReadCompletionNotification, NSFileHandleDataAvailableNotification, NSFileHandleReadToEndOfFileCompletionNotification];
    NSMutableArray *observers = [NSMutableArray array];
    for (NSString *name in names)
        [observers addObject:[[NSNotificationCenter defaultCenter] addObserverForName:name object:reader queue:nil usingBlock:^(NSNotification *notice) {
            NSData *data = [[notice userInfo] objectForKey:NSFileHandleNotificationDataItem];
            [seen addObject:[NSString stringWithFormat:@"%lu%.*s", (unsigned long)[names indexOfObject:[notice name]], (int)[data length], data ? (const char *)[data bytes] : ""]];
            CFRunLoopStop(CFRunLoopGetCurrent());
        }]];
    [reader readInBackgroundAndNotify];
    [writer writeData:DATA("one")];
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.5, false);
    [reader waitForDataInBackgroundAndNotify];
    [writer writeData:DATA("two")];
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.5, false);
    [reader readToEndOfFileInBackgroundAndNotify];
    [writer closeFile];
    CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.5, false);
    EXPECT_CSTR([[seen componentsJoinedByString:@" "] UTF8String], "0one 1 2two");
    for (id observer in observers)
        [[NSNotificationCenter defaultCenter] removeObserver:observer];
}

TEST(handler_of_a_handle, "-[NSFileHandle setReadabilityHandler:]") {
    NSPipe *pipe = [NSPipe pipe];
    NSMutableData *seen = [NSMutableData data];
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [[pipe fileHandleForReading] setReadabilityHandler:^(NSFileHandle *handle) {
        NSData *data = [handle availableData];
        [seen appendData:data];
        if (![data length]) {
            [handle setReadabilityHandler:nil];
            dispatch_semaphore_signal(done);
        }
    }];
    [[pipe fileHandleForWriting] writeData:DATA("abc")];
    [[pipe fileHandleForWriting] closeFile];
    EXPECT_INT(dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC)), 0);
    EXPECT([seen isEqual:DATA("abc")] && [[pipe fileHandleForReading] readabilityHandler] == nil);
    dispatch_release(done);
}

/* ---- The process */

TEST(process, "+[NSProcessInfo processInfo]") {
    NSProcessInfo *process = [NSProcessInfo processInfo];
    EXPECT_PTR(process, [NSProcessInfo processInfo]);
    EXPECT_INT([process processIdentifier], getpid());
    EXPECT_CSTR(text([[[process arguments] firstObject] lastPathComponent]), [[process processName] UTF8String]);
    setenv("TQT_VALUE", "a=b", 1);
    EXPECT_CSTR(text([[process environment] objectForKey:@"TQT_VALUE"]), "a=b");
    NSOperatingSystemVersion version = [process operatingSystemVersion];
    EXPECT(version.majorVersion > 0 && [process isOperatingSystemAtLeastVersion:version]);
    version.patchVersion++;
    EXPECT(![process isOperatingSystemAtLeastVersion:version]);
    EXPECT([[process operatingSystemVersionString] hasPrefix:@"Version "]);
    EXPECT([process processorCount] >= [process activeProcessorCount] && [process activeProcessorCount] > 0 && [process physicalMemory] > 0);
    EXPECT([process systemUptime] > 0 && [[process hostName] length] > 0);
    EXPECT([[process globallyUniqueString] length] > 54); /* a UUID, the process and a number */
    EXPECT(![[process globallyUniqueString] isEqual:[process globallyUniqueString]]);
    __block int count = 0;
    [process performActivityWithOptions:NSActivityBackground reason:@"a test" usingBlock:^{ count++; }];
    id activity = [process beginActivityWithOptions:NSActivityUserInitiated reason:@"a test"];
    EXPECT(activity && count == 1);
    [process endActivity:activity];
    EXPECT_CSTR(text([process userName]), text(NSUserName()));
}
