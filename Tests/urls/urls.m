/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/urls.md */
#include "../Harness/tq.h"

#include <CoreFoundation/CoreFoundation.h>
#import <Foundation/Foundation.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#pragma clang diagnostic ignored "-Wdeprecated-declarations" /* programs still call them */

#define STRING(TEXT) [NSString stringWithUTF8String:(TEXT)]
#define URL(TEXT) [NSURL URLWithString:STRING(TEXT)]
static const char *text(id object) { return object ? [[object description] UTF8String] : "-"; }

#define SHOWN(OBJECT) STRING(text(OBJECT))

/* absoluteString, scheme, user, password, host, port, path, query, fragment, resourceSpecifier */
static const struct {
    const char *url, *parts;
} parts[] = {
    {"http://user:pw@www.example.com:8080/a/b.html;p?q=1&r#frag", "http://user:pw@www.example.com:8080/a/b.html;p?q=1&r#frag http user pw www.example.com 8080 /a/b.html;p q=1&r frag //user:pw@www.example.com:8080/a/b.html;p?q=1&r#frag"},
    {"http://a", "http://a http - - a -  - - //a"},
    {"http://a/", "http://a/ http - - a - / - - //a/"},
    {"http://a/b//c", "http://a/b//c http - - a - /b//c - - //a/b//c"},
    {"HTTP://A.com/B/", "HTTP://A.com/B/ HTTP - - A.com - /B - - //A.com/B/"},
    {"mailto:joe@x.com", "mailto:joe@x.com mailto - - - - - - - joe@x.com"},
    {"file:///a/b%20c/", "file:///a/b%20c/ file - - - - /a/b c - - /a/b%20c/"},
    {"file://localhost/a", "file://localhost/a file - - localhost - /a - - //localhost/a"},
    {"file:/a/b", "file:/a/b file - - - - /a/b - - /a/b"},
    {"/a/b", "/a/b - - - - - /a/b - - /a/b"},
    {"a/b", "a/b - - - - - a/b - - a/b"},
    {"", " - - - - - - - - "},
    {"?q", "?q - - - - - - q - ?q"},
    {"#f", "#f - - - - - - - f #f"},
    {"//h/p", "//h/p - - - h - /p - - //h/p"},
    {"http://h?q#f", "http://h?q#f http - - h -  q f //h?q#f"},
    {"http://[::1]:80/a", "http://[::1]:80/a http - - ::1 80 /a - - //[::1]:80/a"},
    {"http://h:/x", "http://h:/x http - - h - /x - - //h:/x"},
    {"http://h:abc/x", "nil"},
    {"http://a:b:80/", "nil"},
    {"1http://a", "1http://a - - - - - 1http://a - - 1http://a"},
    {":a", ":a  - - - - - - - a"},
    {"a:b:c", "a:b:c a - - - - - - - b:c"},
    {"http:/a", "http:/a http - - - - /a - - /a"},
    {"http://u@h", "http://u@h http u - h -  - - //u@h"},
    {"http://u:@h", "http://u:@h http u  h -  - - //u:@h"},
    {"http://@h", "http://@h http  - h -  - - //@h"},
    {"http://", "http:// http - - - - - - - -"},
    {"file:///", "file:/// file - - - - / - - /"},
    {"http://a%20b/c", "http://a%20b/c http - - a b - /c - - //a%20b/c"},
    {"http://h//", "http://h// http - - h - / - - //h//"},
    {"http://h/%41%2F%e9", "http://h/%41%2F%e9 http - - h - - - - //h/%41%2F%e9"},
    {"data:text/plain,hi%20x", "data:text/plain,hi%20x data - - - - - - - text/plain,hi%20x"},
    {"a b", "a%20b - - - - - a b - - a%20b"},
    {"http://h/é", "http://h/%C3%A9 http - - h - /é - - //h/%C3%A9"},
    {"http://h/%zz%20 x", "http://h/%25zz%20%20x http - - h - /%zz  x - - //h/%25zz%20%20x"},
    {"http://h/<>\"{}|\\^`[]", "http://h/%3C%3E%22%7B%7D%7C%5C%5E%60%5B%5D http - - h - /<>\"{}|\\^`[] - - //h/%3C%3E%22%7B%7D%7C%5C%5E%60%5B%5D"},
    {"http://é.com/", "http://xn--9ca.com/ http - - xn--9ca.com - / - - //xn--9ca.com/"},
    {"http://EXÄMPLE.com", "http://xn--exmple-cua.com http - - xn--exmple-cua.com -  - - //xn--exmple-cua.com"},
    {"http://stra\u00dfe.de", "http://xn--strae-oqa.de http - - xn--strae-oqa.de -  - - //xn--strae-oqa.de"},
    {"http://\uff41\uff42\u3002com", "http://ab.com http - - ab.com -  - - //ab.com"},
    {"http://日本.jp/x", "http://xn--wgv71a.jp/x http - - xn--wgv71a.jp - /x - - //xn--wgv71a.jp/x"},
    {"http://h/a?b?c#d#e", "http://h/a?b?c#d%23e http - - h - /a b?c d%23e //h/a?b?c#d%23e"},
    {"http://h/a[b]?c[d]#e[f]", "http://h/a%5Bb%5D?c%5Bd%5D#e%5Bf%5D http - - h - /a[b] c%5Bd%5D e%5Bf%5D //h/a%5Bb%5D?c%5Bd%5D#e%5Bf%5D"},
    {"http://a:b@c@d/", "http://a:b%40c@d/ http a b%40c d - / - - //a:b%40c@d/"},
    {"http://[::1/", "nil"},
    {"http://a b/", "nil"},
    {"ht tp://x", "nil"},
    {"é:b", "nil"},
    {"a:é", "a:%C3%A9 a - - - - - - - %C3%A9"},
    {"%", "%25 - - - - - % - - %25"},
};
TEST(parts_of_a_table, "+[NSURL URLWithString:]") {
    for (size_t i = 0; i < sizeof parts / sizeof *parts; i++) {
        NSURL *url = URL(parts[i].url);
        NSString *seen = !url ? @"nil" : [@[
            SHOWN([url absoluteString]), SHOWN([url scheme]), SHOWN([url user]), SHOWN([url password]), SHOWN([url host]), SHOWN([url port]),
            SHOWN([url path]), SHOWN([url query]), SHOWN([url fragment]), SHOWN([url resourceSpecifier])
        ] componentsJoinedByString:@" "];
        tq_note("row %zu: %s", i, parts[i].url);
        EXPECT_CSTR([seen UTF8String], parts[i].parts);
    }
}

/* Under http://a/b/c/d;p?q: the absolute URL and the own path. */
static const struct {
    const char *url, *absolute, *path;
} relative[] = {
    {"g:h", "g:h", "-"},
    {"g", "http://a/b/c/g", "g"},
    {"./g", "http://a/b/c/g", "./g"},
    {"g/", "http://a/b/c/g/", "g"},
    {"/g", "http://a/g", "/g"},
    {"//g", "http://g", ""},
    {"?y", "http://a/b/c/d;p?y", "-"},
    {"g?y", "http://a/b/c/g?y", "g"},
    {"#s", "http://a/b/c/d;p?q#s", "-"},
    {"g#s", "http://a/b/c/g#s", "g"},
    {";x", "http://a/b/c/;x", ";x"},
    {"", "http://a/b/c/d;p?q", "-"},
    {".", "http://a/b/c/", "."},
    {"./", "http://a/b/c/", "."},
    {"..", "http://a/b/", ".."},
    {"../", "http://a/b/", ".."},
    {"../g", "http://a/b/g", "../g"},
    {"../..", "http://a/", "../.."},
    {"../../g", "http://a/g", "../../g"},
    {"../../../g", "http://a/../g", "../../../g"},
    {"/./g", "http://a/./g", "/./g"},
    {"/../g", "http://a/../g", "/../g"},
    {"g.", "http://a/b/c/g.", "g."},
    {"..g", "http://a/b/c/..g", "..g"},
    {"./../g", "http://a/b/g", "./../g"},
    {"./g/.", "http://a/b/c/g/", "./g/."},
    {"g/../h", "http://a/b/c/h", "g/../h"},
    {"g;x=1/./y", "http://a/b/c/g;x=1/y", "g;x=1/./y"},
    {"g?y/../x", "http://a/b/c/g?y/../x", "g"},
    {"http:g", "http:g", "-"},
};
TEST(relative_ones, "+[NSURL URLWithString:relativeToURL:]") {
    NSURL *base = URL("http://a/b/c/d;p?q");
    for (size_t i = 0; i < sizeof relative / sizeof *relative; i++) {
        NSURL *url = [NSURL URLWithString:STRING(relative[i].url) relativeToURL:base];
        tq_note("row %zu: %s", i, relative[i].url);
        EXPECT_CSTR(text([url absoluteString]), relative[i].absolute);
        EXPECT_CSTR(text([url relativePath]), relative[i].path);
        EXPECT_CSTR(text([url relativeString]), relative[i].url);
    }
    NSURL *far = [NSURL URLWithString:@"g" relativeToURL:[NSURL URLWithString:@"k/l" relativeToURL:URL("http://h/x/y")]];
    EXPECT_CSTR(text([far baseURL]), "http://h/x/k/l");
    EXPECT_CSTR(text([NSURL URLWithString:@"g" relativeToURL:URL("http://h")].absoluteString), "http://h/g");
    EXPECT_CSTR(text([NSURL URLWithString:@"b" relativeToURL:URL("http://h/")]), "b -- http://h/");
}

/* URLByAppendingPathComponent: "x y", the same as a folder: "z", URLByDeletingLastPathComponent, URLByAppendingPathExtension: "e",
   URLByDeletingPathExtension, standardizedURL */
static const struct {
    const char *url, *changed[6];
} edits[] = {
    {"http://h", {"http://h/x%20y", "http://h/z/", "http://h", "http://h", "http://h", "http://h"}},
    {"http://h/", {"http://h/x%20y", "http://h/z/", "http://h/../", "http://h/.e", "http://h/", "http://h/"}},
    {"http://h/a", {"http://h/a/x%20y", "http://h/a/z/", "http://h/", "http://h/a.e", "http://h/a", "http://h/a"}},
    {"http://h/a/", {"http://h/a/x%20y", "http://h/a/z/", "http://h/", "http://h/a.e/", "http://h/a/", "http://h/a/"}},
    {"http://h/a.b?q#f", {"http://h/a.b/x%20y?q#f", "http://h/a.b/z/?q#f", "http://h/?q#f", "http://h/a.b.e?q#f", "http://h/a?q#f", "http://h/a.b?q#f"}},
    {"http://h/a/b.c/", {"http://h/a/b.c/x%20y", "http://h/a/b.c/z/", "http://h/a/", "http://h/a/b.c.e/", "http://h/a/b/", "http://h/a/b.c/"}},
    {"a/b", {"a/b/x%20y", "a/b/z/", "a/", "a/b.e", "a/b", "a/b"}},
    {"a", {"a/x%20y", "a/z/", "./", "a.e", "a", "a"}},
    {"http://h/a//", {"http://h/a//x%20y", "http://h/a//z/", "http://h/a//../", "http://h/a/.e/", "http://h/a//", "http://h/a//"}},
    {"http://h/..", {"http://h/../x%20y", "http://h/../z/", "http://h/../../", "http://h/...e", "http://h/..", "http://h/"}},
    {"mailto:x", {"-", "-", "-", "-", "-", "mailto:x"}},
};
TEST(other_paths, "-[NSURL URLByAppendingPathComponent:]") {
    for (size_t i = 0; i < sizeof edits / sizeof *edits; i++) {
        NSURL *url = URL(edits[i].url);
        const char *const *changed = edits[i].changed;
        tq_note("row %zu: %s", i, edits[i].url);
        EXPECT_CSTR(text([url URLByAppendingPathComponent:@"x y"]), changed[0]);
        EXPECT_CSTR(text([url URLByAppendingPathComponent:@"z" isDirectory:YES]), changed[1]);
        EXPECT_CSTR(text([url URLByDeletingLastPathComponent]), changed[2]);
        EXPECT_CSTR(text([url URLByAppendingPathExtension:@"e"]), changed[3]);
        EXPECT_CSTR(text([url URLByDeletingPathExtension]), changed[4]);
        EXPECT_CSTR(text([url standardizedURL]), changed[5]);
    }
    NSURL *url = [NSURL URLWithString:@"b?q" relativeToURL:URL("http://h/x/y")];
    EXPECT_CSTR(text([url URLByAppendingPathComponent:@"z"]), "b/z?q -- http://h/x/y");
    EXPECT_CSTR(text([[URL("http://h/a/b.c/") pathComponents] componentsJoinedByString:@"|"]), "/|a|b.c");
    EXPECT_CSTR(text([URL("http://h/a/b.c/") lastPathComponent]), "b.c");
    EXPECT_CSTR(text([URL("http://h/a/b.c/") pathExtension]), "c");
}

TEST(equal_ones, "-[NSURL isEqual:]") {
    NSURL *url = URL("http://h/b"), *under = [NSURL URLWithString:@"b" relativeToURL:URL("http://h/")];
    EXPECT([url isEqual:URL("http://h/b")] && [url hash] == [URL("http://h/b") hash]);
    EXPECT(![url isEqual:URL("http://H/b")] && ![url isEqual:under] && [url isEqual:[under absoluteURL]]);
    EXPECT_PTR([url copy], url);
    [url release];
    EXPECT_UINT(CFGetTypeID((CFTypeRef)url), CFURLGetTypeID());
}

/* ---- The functions */

static const char *taken(CFTypeRef made) { return text([(id)made autorelease]); }
TEST(strict_text, "CFURLCreateWithString") {
    static const char *const refused[] = {"a b", "http://h/%zz", "http://h/\"", "#a#b", "http://h/\xC3\xA9", "http://u[@h/"};
    for (size_t i = 0; i < sizeof refused / sizeof *refused; i++)
        EXPECT_PTR(CFURLCreateWithString(NULL, (CFStringRef)STRING(refused[i]), NULL), NULL);
    EXPECT_CSTR(taken(CFURLCreateWithString(NULL, CFSTR("http://h/a[b]"), NULL)), "http://h/a%5Bb%5D");
    EXPECT_CSTR(taken(CFURLCreateWithString(NULL, CFSTR("http://h:abc/x"), NULL)), "http://h:abc/x");
    EXPECT_CSTR(taken(CFURLCreateWithBytes(NULL, (const UInt8 *)"a\xE9 b", 4, kCFStringEncodingISOLatin1, NULL)), "a%C3%A9%20b");
    CFURLRef base = (CFURLRef)URL("http://h/x");
    EXPECT_CSTR(taken(CFURLCreateAbsoluteURLWithBytes(NULL, (const UInt8 *)"../g", 4, kCFStringEncodingUTF8, base, true)), "http://h/g");
    EXPECT_CSTR(taken(CFURLCreateAbsoluteURLWithBytes(NULL, (const UInt8 *)"../g", 4, kCFStringEncodingUTF8, base, false)), "http://h/../g");
    EXPECT_PTR([NSURL URLWithString:@"a b" encodingInvalidCharacters:NO], NULL);
}

TEST(parts_by_functions, "CFURLCopyPath") {
    CFURLRef url = (CFURLRef)URL("http://u:p@h:8/a%20b/c;d?q%20#f%20");
    EXPECT_CSTR(taken(CFURLCopyNetLocation(url)), "u:p@h:8");
    EXPECT_CSTR(taken(CFURLCopyPath(url)), "/a%20b/c;d");
    Boolean absolute;
    EXPECT_CSTR(taken(CFURLCopyStrictPath(url, &absolute)), "a%20b/c;d");
    EXPECT(absolute);
    EXPECT_CSTR(taken(CFURLCopyResourceSpecifier(url)), "?q%20#f%20");
    EXPECT_CSTR(taken(CFURLCopyQueryString(url, NULL)), "q%20");
    EXPECT_CSTR(taken(CFURLCopyQueryString(url, CFSTR(""))), "q ");
    EXPECT_CSTR(taken(CFURLCopyFragment(url, CFSTR(" "))), "f%20");
    EXPECT_INT(CFURLGetPortNumber(url), 8);
    EXPECT_CSTR(taken(CFURLCopyPassword((CFURLRef)URL("http://a:b%40@c/"))), "b@");
    EXPECT_INT(CFURLGetPortNumber((CFURLRef)URL("http://h/")), -1);
    EXPECT_CSTR(taken(CFURLCopyFileSystemPath(url, kCFURLPOSIXPathStyle)), "/a b/c;d");
    EXPECT(CFURLCanBeDecomposed(url) && !CFURLCanBeDecomposed((CFURLRef)URL("mailto:x")));
    EXPECT(CFURLHasDirectoryPath((CFURLRef)URL("http://h/a/..")) && !CFURLHasDirectoryPath(url));
    UInt8 bytes[80];
    CFIndex length = CFURLGetBytes(url, NULL, 0);
    EXPECT_INT(CFURLGetBytes(url, bytes, sizeof bytes), length);
    EXPECT_BYTES(bytes, (size_t)length, "http://u:p@h:8/a%20b/c;d?q%20#f%20", strlen("http://u:p@h:8/a%20b/c;d?q%20#f%20"));
}

TEST(ranges_of_parts, "CFURLGetByteRangeForComponent") {
    static const int expected[][4] = {{0, 4, 0, 7}, {7, 7, 4, 10}, {14, 6, 14, 7}, {21, 3, 20, 4}, {7, 1, 4, 5}, {9, 1, 8, 3},
        {7, 3, 4, 7}, {11, 1, 10, 3}, {13, 1, 12, 2}, {-1, 0, -1, 0}, {21, 1, 20, 3}, {23, 1, 22, 2}};
    for (int i = 0; i < 12; i++) {
        CFRange wide, part = CFURLGetByteRangeForComponent((CFURLRef)URL("http://u:p@h:8/a/b;c?q#f"), i + 1, &wide);
        tq_note("component %d", i + 1);
        EXPECT(part.location == expected[i][0] && part.length == expected[i][1]);
        EXPECT(wide.location == expected[i][2] && wide.length == expected[i][3]);
    }
}

TEST(escapes, "CFURLCreateStringByAddingPercentEscapes") {
    EXPECT_CSTR(taken(CFURLCreateStringByAddingPercentEscapes(NULL, CFSTR("a b/\u00E9?&%"), NULL, CFSTR("/&"), kCFStringEncodingUTF8)), "a%20b%2F%C3%A9?%26%25");
    EXPECT_CSTR(taken(CFURLCreateStringByReplacingPercentEscapes(NULL, CFSTR("a%20b%2F\u00E9%41"), CFSTR(""))), "a b/\xC3\xA9" "A");
    EXPECT_CSTR(taken(CFURLCreateStringByReplacingPercentEscapes(NULL, CFSTR("a%20b%2F%41"), CFSTR(" /"))), "a%20b%2FA");
    EXPECT_CSTR(taken(CFURLCreateStringByReplacingPercentEscapes(NULL, CFSTR("a%20"), NULL)), "a%20");
    EXPECT_PTR(CFURLCreateStringByReplacingPercentEscapes(NULL, CFSTR("a%zz"), CFSTR("")), NULL);
    EXPECT_PTR(CFURLCreateStringByReplacingPercentEscapes(NULL, CFSTR("%e9"), CFSTR("")), NULL);
}

/* ---- Files */

/* A folder with a file, a folder and a link, which is the working folder too. */
static NSString *place(void) {
    chdir(tq_scratch());
    [[@"hi\n" dataUsingEncoding:NSUTF8StringEncoding] writeToFile:@"f.txt" atomically:NO];
    mkdir("sub.app", 0755);
    symlink("f.txt", "ln");
    char here[1024];
    return STRING(getcwd(here, sizeof here));
}

TEST(urls_of_paths, "+[NSURL fileURLWithPath:]") {
    NSString *here = place();
    EXPECT_CSTR(text([NSURL fileURLWithPath:@"/a b/?#%;x&[n]:"]), "file:///a%20b/%3F%23%25%3Bx&%5Bn%5D:");
    EXPECT_CSTR(text([NSURL fileURLWithPath:@"/usr"]), "file:///usr/");
    EXPECT_CSTR(text([NSURL fileURLWithPath:@"/none/"]), "file:///none/");
    EXPECT_CSTR(text([NSURL fileURLWithPath:@"/usr/" isDirectory:NO]), "file:///usr");
    EXPECT_CSTR(text([NSURL fileURLWithPath:@"/a/../b/./c//d"]), "file:///a/../b/./c//d");
    EXPECT_PTR([NSURL fileURLWithPath:@""], NULL);
    NSURL *url = [NSURL fileURLWithPath:@"f.txt"];
    EXPECT_CSTR(text([url relativeString]), "f.txt");
    EXPECT_CSTR(text([[url baseURL] path]), [here UTF8String]);
    EXPECT_CSTR(text([url path]), text([here stringByAppendingPathComponent:@"f.txt"]));
    EXPECT_CSTR(text([[NSURL fileURLWithPath:@"sub.app"] relativeString]), "sub.app/");
    EXPECT_CSTR(text([[NSURL fileURLWithPath:@".."] relativeString]), "../");
    EXPECT_CSTR(text([[NSURL fileURLWithPath:@"a:b"] path]), text([here stringByAppendingPathComponent:@"a:b"]));
    EXPECT([[NSURL fileURLWithPath:here] URLByAppendingPathComponent:@"sub.app"].hasDirectoryPath);
    EXPECT(![[NSURL fileURLWithPath:here] URLByAppendingPathComponent:@"none"].hasDirectoryPath);
    EXPECT_CSTR(text([NSURL fileURLWithPath:@"x" isDirectory:NO relativeToURL:[NSURL fileURLWithPath:@"/q" isDirectory:YES]]), "x -- file:///q/");
    EXPECT([url isFileURL] && ![URL("http://h/") isFileURL] && strcmp([url fileSystemRepresentation], [[url path] UTF8String]) == 0);
    EXPECT_CSTR(text([[[NSURL fileURLWithPath:@"ln"] URLByResolvingSymlinksInPath] lastPathComponent]), "f.txt");
    NSString *nothing = nil;
    EXPECT_CSTR(text([CAUGHT([NSURL fileURLWithPath:nothing]) name]), "NSInvalidArgumentException");
    char bytes[8];
    EXPECT(![url getFileSystemRepresentation:bytes maxLength:sizeof bytes]);
}

static id value(NSURL *url, NSString *key) {
    id found = nil;
    NSError *error = nil;
    EXPECT([url getResourceValue:&found forKey:key error:&error]);
    return found;
}
TEST(values, "-[NSURL getResourceValue:forKey:error:]") {
    place();
    NSURL *file = [NSURL fileURLWithPath:@"f.txt"], *folder = [NSURL fileURLWithPath:@"sub.app"], *link = [NSURL fileURLWithPath:@"ln"];
    EXPECT_CSTR(text(value(file, NSURLNameKey)), "f.txt");
    EXPECT_CSTR(text(value(file, NSURLFileSizeKey)), "3");
    EXPECT_PTR(value(folder, NSURLFileSizeKey), NULL);
    EXPECT([value(file, NSURLIsRegularFileKey) boolValue] && ![value(link, NSURLIsRegularFileKey) boolValue]);
    EXPECT([value(folder, NSURLIsDirectoryKey) boolValue] && ![value(file, NSURLIsDirectoryKey) boolValue]);
    EXPECT([value(folder, NSURLIsPackageKey) boolValue] && ![value(file, NSURLIsPackageKey) boolValue]);
    EXPECT([value(link, NSURLIsSymbolicLinkKey) boolValue] && [value(link, NSURLIsAliasFileKey) boolValue]);
    EXPECT([value(link, NSURLFileResourceTypeKey) isEqual:NSURLFileResourceTypeSymbolicLink]);
    EXPECT([value(file, NSURLIsReadableKey) boolValue] && [value(file, NSURLIsWritableKey) boolValue] && ![value(file, NSURLIsExecutableKey) boolValue]);
    EXPECT(![value(file, NSURLIsHiddenKey) boolValue] && [value(file, NSURLVolumeIsLocalKey) boolValue]);
    EXPECT([value(file, NSURLVolumeTotalCapacityKey) doubleValue] > [value(file, NSURLVolumeAvailableCapacityKey) doubleValue]);
    EXPECT([value(file, NSURLParentDirectoryURLKey) isEqual:[[file absoluteURL] URLByDeletingLastPathComponent]]);
    EXPECT_REAL([value(file, NSURLContentModificationDateKey) timeIntervalSinceNow], 0, 60);
    EXPECT_PTR(value(file, @"tqt"), NULL);
    EXPECT_PTR(value(URL("http://h/"), NSURLFileSizeKey), NULL);
    [file setTemporaryResourceValue:@"mine" forKey:@"tqt"];
    EXPECT_CSTR(text(value(file, @"tqt")), "mine");
    [file removeAllCachedResourceValues];
    EXPECT_PTR(value(file, @"tqt"), NULL);
    NSDictionary *several = [file resourceValuesForKeys:@[NSURLNameKey, NSURLFileSizeKey, @"tqt"] error:NULL];
    EXPECT([several isEqual:(@{NSURLNameKey : @"f.txt", NSURLFileSizeKey : @3})]);
}

TEST(values_of_nothing, "-[NSURL checkResourceIsReachableAndReturnError:]") {
    place();
    NSURL *none = [NSURL fileURLWithPath:@"none"];
    NSError *error = nil;
    id found = @"";
    EXPECT(![none getResourceValue:&found forKey:NSURLNameKey error:&error]);
    EXPECT_CSTR(text(found), ""); /* it is left as it was */
    EXPECT_INT([error code], NSFileReadNoSuchFileError);
    EXPECT([[error domain] isEqual:NSCocoaErrorDomain] && [[[error userInfo] objectForKey:NSUnderlyingErrorKey] code] == 2);
    EXPECT_CSTR(text([[error userInfo] objectForKey:NSFilePathErrorKey]), text([none path]));
    EXPECT(![none checkResourceIsReachableAndReturnError:NULL] && [[NSURL fileURLWithPath:@"f.txt"] checkResourceIsReachableAndReturnError:NULL]);
    EXPECT(![URL("http://h/") checkResourceIsReachableAndReturnError:&error]);
    EXPECT_INT([error code], NSFileReadUnsupportedSchemeError);
}

TEST(values_that_are_set, "-[NSURL setResourceValue:forKey:error:]") {
    place();
    [[NSData data] writeToFile:@"old" atomically:NO];
    NSURL *url = [NSURL fileURLWithPath:@"old"];
    NSDate *date = [NSDate dateWithTimeIntervalSinceReferenceDate:1000.5];
    EXPECT([url setResourceValue:date forKey:NSURLContentModificationDateKey error:NULL]);
    EXPECT_REAL([value([NSURL fileURLWithPath:@"old"], NSURLContentModificationDateKey) timeIntervalSinceDate:date], 0, 0.001);
    EXPECT([url setResourceValue:@"new" forKey:NSURLNameKey error:NULL]);
    EXPECT(access("new", F_OK) == 0 && access("old", F_OK) != 0);
    EXPECT([[NSURL fileURLWithPath:@"new"] setResourceValue:@5 forKey:NSURLFileSizeKey error:NULL]); /* and nothing is done */
}

TEST(bookmarks, "-[NSURL bookmarkDataWithOptions:includingResourceValuesForKeys:relativeToURL:error:]") {
    place();
    NSError *error = nil;
    BOOL stale = YES;
    NSURL *file = [NSURL fileURLWithPath:@"f.txt"];
    NSData *mark = [file bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil relativeToURL:nil error:&error];
    REQUIRE(mark);
    NSURL *found = [NSURL URLByResolvingBookmarkData:mark options:0 relativeToURL:nil bookmarkDataIsStale:&stale error:&error];
    EXPECT_CSTR(text([found lastPathComponent]), "f.txt");
    EXPECT(!stale);
    EXPECT_PTR([NSURL URLByResolvingBookmarkData:[@"abc" dataUsingEncoding:NSUTF8StringEncoding] options:0 relativeToURL:nil bookmarkDataIsStale:&stale error:&error], NULL);
    EXPECT_INT([error code], NSFileReadCorruptFileError);
    EXPECT_PTR([[NSURL fileURLWithPath:@"none"] bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil relativeToURL:nil error:&error], NULL);
    EXPECT_INT([error code], NSFileReadNoSuchFileError);
    EXPECT([file startAccessingSecurityScopedResource]);
    [file stopAccessingSecurityScopedResource];
}

TEST(old_functions, "CFURLCreateDataAndPropertiesFromResource") {
    place();
    CFURLRef file = (CFURLRef)[NSURL fileURLWithPath:@"f.txt"], none = (CFURLRef)[NSURL fileURLWithPath:@"none"];
    CFDataRef data = NULL;
    SInt32 code;
    EXPECT(CFURLCreateDataAndPropertiesFromResource(NULL, file, &data, NULL, NULL, &code));
    EXPECT([[(id)data autorelease] isEqual:[@"hi\n" dataUsingEncoding:NSUTF8StringEncoding]]);
    EXPECT_CSTR(taken(CFURLCreatePropertyFromResource(NULL, file, kCFURLFileLength, &code)), "3");
    EXPECT_CSTR(taken(CFURLCreatePropertyFromResource(NULL, none, kCFURLFileExists, &code)), "0");
    EXPECT_PTR(CFURLCreatePropertyFromResource(NULL, none, kCFURLFileLength, &code), NULL);
}
