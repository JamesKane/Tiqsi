/* SPDX-License-Identifier: BSD-2-Clause */
/* Paths as strings (docs/lld/string-storage.md §11). */
#include "forms.h"

#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

static NSString *text(const char *bytes) { return bytes ? [NSString stringWithUTF8String:bytes] : nil; }
#define EXPECT_PATH(path, expected)                                                                 \
    do {                                                                                            \
        NSString *tq_path = (path);                                                                 \
        EXPECT_CSTR(tq_path ? [tq_path UTF8String] : "(nil)", (expected) ? (expected) : "(nil)");   \
    } while (0)

TEST(path_parts, "-[NSString lastPathComponent]") {
    static const struct { const char *path, *last, *extension, *without_last, *without_extension, *x, *e; int absolute; } rows[] = {
    {"", "", "", "", "", "x", NULL, 0},
    {"/", "/", "", "/", "/", "/x", NULL, 1},
    {"//", "/", "", "/", "/", "/x", NULL, 1},
    {"a", "a", "", "", "a", "a/x", "a.e", 0},
    {"a/", "a", "", "", "a", "a/x", "a.e", 0},
    {"/a", "a", "", "/", "/a", "/a/x", "/a.e", 1},
    {"/a/b", "b", "", "/a", "/a/b", "/a/b/x", "/a/b.e", 1},
    {"/a/b/", "b", "", "/a", "/a/b", "/a/b/x", "/a/b.e", 1},
    {"a/b", "b", "", "a", "a/b", "a/b/x", "a/b.e", 0},
    {"a//b", "b", "", "a", "a/b", "a/b/x", "a/b.e", 0},
    {"//a//b//", "b", "", "/a", "/a/b", "/a/b/x", "/a/b.e", 1},
    {"/a/b.c", "b.c", "c", "/a", "/a/b", "/a/b.c/x", "/a/b.c.e", 1},
    {"b.", "b.", "", "", "b.", "b./x", "b..e", 0},
    {"/a/.b", ".b", "", "/a", "/a/.b", "/a/.b/x", "/a/.b.e", 1},
    {".hidden", ".hidden", "", "", ".hidden", ".hidden/x", ".hidden.e", 0},
    {".hidden.txt", ".hidden.txt", "txt", "", ".hidden", ".hidden.txt/x", ".hidden.txt.e", 0},
    {"a.tar.gz", "a.tar.gz", "gz", "", "a.tar", "a.tar.gz/x", "a.tar.gz.e", 0},
    {"a.tar gz", "a.tar gz", "", "", "a.tar gz", "a.tar gz/x", "a.tar gz.e", 0},
    {"a.b/c", "c", "", "a.b", "a.b/c", "a.b/c/x", "a.b/c.e", 0},
    {"/a.b/", "a.b", "b", "/", "/a", "/a.b/x", "/a.b.e", 1},
    {"..", "..", "", "", "..", "../x", "...e", 0},
    {"a/..", "..", "", "a", "a/..", "a/../x", "a/...e", 0},
    {"/.x/", ".x", "", "/", "/.x", "/.x/x", "/.x.e", 1},
    {"a.b.", "a.b.", "", "", "a.b.", "a.b./x", "a.b..e", 0},
    {"/a/b.c/", "b.c", "c", "/a", "/a/b", "/a/b.c/x", "/a/b.c.e", 1},
    {"///a", "a", "", "/", "/a", "/a/x", "/a.e", 1},
    {"a. b", "a. b", "", "", "a. b", "a. b/x", "a. b.e", 0},
    {"x.é", "x.é", "é", "", "x", "x.é/x", "x.é.e", 0},
    {"a/.", ".", "", "a", "a/.", "a/./x", "a/..e", 0},
    {"~/x.y", "x.y", "y", "~", "~/x", "~/x.y/x", "~/x.y.e", 1},
    };
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++)
        EACH_FORM(s, text(rows[i].path)) {
            tq_note("%s, form %d", rows[i].path, form);
            EXPECT_PATH([s lastPathComponent], rows[i].last);
            EXPECT_PATH([s pathExtension], rows[i].extension);
            EXPECT_PATH([s stringByDeletingLastPathComponent], rows[i].without_last);
            EXPECT_PATH([s stringByDeletingPathExtension], rows[i].without_extension);
            EXPECT_PATH([s stringByAppendingPathComponent:@"x"], rows[i].x);
            EXPECT_PATH([s stringByAppendingPathExtension:@"e"], rows[i].e);
            EXPECT_INT([s isAbsolutePath], rows[i].absolute);
        }
}

TEST(path_appended, "-[NSString stringByAppendingPathComponent:]") {
    static const struct { const char *path, *part, *whole; } rows[] = {
    {"", "", ""},
    {"/", "", "/"},
    {"/a", "", "/a"},
    {"", "/", "/"},
    {"/", "/", "/"},
    {"/a", "/", "/a"},
    {"", "/b/", "/b"},
    {"/", "/b/", "/b"},
    {"/a", "/b/", "/a/b"},
    {"", "b//c", "b/c"},
    {"/", "b//c", "/b/c"},
    {"/a", "b//c", "/a/b/c"},
    {"", "b/", "b"},
    {"/", "b/", "/b"},
    {"/a", "b/", "/a/b"},
    {"", ".", "."},
    {"/", ".", "/."},
    {"/a", ".", "/a/."},
    };
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++)
        EXPECT_PATH([text(rows[i].path) stringByAppendingPathComponent:text(rows[i].part)], rows[i].whole);
    static const struct { const char *extension, *whole; } extensions[] = {
    {"", "a"},
    {".e", "a..e"},
    {"e.f", "a.e.f"},
    {"a/b", NULL},
    {"e ", NULL},
    {" ", NULL}, {"e f", NULL},
    };
    for (size_t i = 0; i < sizeof extensions / sizeof *extensions; i++)
        EXPECT_PATH([@"a" stringByAppendingPathExtension:text(extensions[i].extension)], extensions[i].whole);
    NSString *none = nil;
    EXPECT([[CAUGHT([@"a" stringByAppendingPathExtension:none]) name] isEqualToString:NSInvalidArgumentException]);
}

TEST(path_standard, "-[NSString stringByStandardizingPath]") {
    static const struct { const char *path, *standard; } rows[] = {
    {"", ""},
    {"/", "/"},
    {"a/../b", "a/../b"},
    {"/a/../b", "/b"},
    {"/a/./b/../c//d", "/a/c/d"},
    {"/a/..", "/"},
    {"/..", "/"},
    {"/../a", "/a"},
    {"/a/b/", "/a/b"},
    {"a//b/", "a/b"},
    {"./a", "a"},
    {"a/.", "a"},
    {"~nosuch/x", "~nosuch/x"},
    {"/a/../../b", "/b"},
    {"//a", "/a"},
    {"/.", "/."},
    {".", "."}, {"./", "."}, {"/./", "/."}, {"/a/.", "/a"}, {"a/./.", "a"}, {"/./a", "/a"}, {"/../..", "/"}, {"..", ".."},
    {"../a", "../a"}, {"a/b/..", "a/b/.."}, {"/a//./b/", "/a/b"},
    };
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++) {
        tq_note("%s", rows[i].path);
        EXPECT_PATH([text(rows[i].path) stringByStandardizingPath], rows[i].standard);
    }
    EXPECT_PATH([@"/." stringByResolvingSymlinksInPath], "/");
}

TEST(path_links, "-[NSString stringByResolvingSymlinksInPath]") {
    char folder[1024];
    snprintf(folder, sizeof folder, "%s/tqt-links.XXXXXX", getenv("TMPDIR"));
    int before = open(".", O_RDONLY);
    REQUIRE(before >= 0 && mkdtemp(folder) && chdir(folder) == 0);
    REQUIRE(mkdir("real", 0700) == 0 && mkdir("real/in", 0700) == 0);
    REQUIRE(symlink("real", "ln") == 0 && symlink("loop", "loop") == 0 && symlink("/usr/bin", "abs") == 0);
    NSString *given = text(folder), *base = [given stringByResolvingSymlinksInPath];
    static const struct { const char *path, *resolved, *standard; } rows[] = {
        {"ln", "real", "ln"}, {"ln/in", "real/in", "ln/in"}, {"ln/in/..", "real", "real"}, {"real/./in", "real/in", "real/in"}};
    for (size_t i = 0; i < sizeof rows / sizeof *rows; i++) {
        NSString *path = [base stringByAppendingPathComponent:text(rows[i].path)];
        EXPECT_PATH([path stringByResolvingSymlinksInPath], [[base stringByAppendingPathComponent:text(rows[i].resolved)] UTF8String]);
        EXPECT_PATH([path stringByStandardizingPath], [[base stringByAppendingPathComponent:text(rows[i].standard)] UTF8String]);
    }
    static const char *const same[] = {"loop", "loop/x", "ln/no"};
    for (size_t i = 0; i < sizeof same / sizeof *same; i++) {
        NSString *path = [given stringByAppendingPathComponent:text(same[i])];
        EXPECT_PATH([path stringByResolvingSymlinksInPath], [path UTF8String]);
    }
    EXPECT_PATH([[given stringByAppendingPathComponent:@"ln/../q"] stringByStandardizingPath],
                [[given stringByAppendingPathComponent:@"q"] UTF8String]);
    EXPECT_PATH([@"ln" stringByResolvingSymlinksInPath], "ln");
    EXPECT_PATH([@"abs" stringByResolvingSymlinksInPath], "/usr/bin");
    unlink("ln"), unlink("loop"), unlink("abs"), rmdir("real/in"), rmdir("real");
    EXPECT(fchdir(before) == 0 && rmdir(folder) == 0);
    close(before);
}

TEST(path_home, "-[NSString stringByExpandingTildeInPath]") {
    const char *home = [NSHomeDirectory() UTF8String];
    EXPECT_PATH([@"~" stringByExpandingTildeInPath], home);
    EXPECT_PATH([@"~//a/" stringByExpandingTildeInPath], [[NSHomeDirectory() stringByAppendingString:@"/a"] UTF8String]);
    EXPECT_PATH([@"a~" stringByExpandingTildeInPath], "a~");
    EXPECT_PATH([@"~tqt-nobody/x" stringByExpandingTildeInPath], "~tqt-nobody/x");
    EXPECT_PATH([@"~root" stringByExpandingTildeInPath], [NSHomeDirectoryForUser(@"root") UTF8String]);
    EXPECT_PATH([NSHomeDirectory() stringByAbbreviatingWithTildeInPath], "~");
    EXPECT_PATH([[NSHomeDirectory() stringByAppendingString:@"//a/"] stringByAbbreviatingWithTildeInPath], "~/a");
    NSString *other = [NSHomeDirectory() stringByAppendingString:@"x"];
    EXPECT_PATH([other stringByAbbreviatingWithTildeInPath], [other UTF8String]);
    EXPECT_PATH(NSHomeDirectoryForUser(@"tqt-nobody"), (const char *)NULL);
    EXPECT([NSUserName() length] > 0);
    EXPECT(NSFullUserName() != nil);
    EXPECT([NSTemporaryDirectory() hasPrefix:@"/"] && [NSTemporaryDirectory() hasSuffix:@"/"]);
    setenv("CFFIXED_USER_HOME", "/yy", 1);
    EXPECT_PATH([@"~/a" stringByExpandingTildeInPath], "/yy/a");
}

TEST(path_bytes, "-[NSString fileSystemRepresentation]") {
    EACH_FORM(s, @"/a/b") {
        char bytes[8];
        EXPECT_CSTR([s fileSystemRepresentation], "/a/b");
        EXPECT([s getFileSystemRepresentation:bytes maxLength:5]);
        EXPECT_CSTR(bytes, "/a/b");
        EXPECT(![s getFileSystemRepresentation:bytes maxLength:4]);
    }
    /* These are the same on every system: no form of a name changes them. */
    static const char *const kept[] = {"\xE2\x84\xAB", "\xEF\xA4\x80", "\xE2\x89\xA0", "\xF0\x9F\x98\x80"};
    for (size_t i = 0; i < sizeof kept / sizeof *kept; i++)
        EXPECT_CSTR([text(kept[i]) fileSystemRepresentation], kept[i]);
    unichar half = 0xD83D, zero[] = {'a', 0, 'b'};
    NSString *const bad[] = {@"", [NSString stringWithCharacters:&half length:1], [NSString stringWithCharacters:zero length:3]};
    for (size_t i = 0; i < sizeof bad / sizeof *bad; i++) {
        char bytes[8];
        EXPECT([[CAUGHT([bad[i] fileSystemRepresentation]) name] isEqualToString:NSInvalidArgumentException]);
        EXPECT(![bad[i] getFileSystemRepresentation:bytes maxLength:8]);
    }
}
