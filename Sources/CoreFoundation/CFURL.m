/* SPDX-License-Identifier: BSD-2-Clause */
/* URLs as objects, and CFURL's functions (docs/lld/urls.md). */
#import <Foundation/NSURL.h>

#include <ctype.h>
#include <errno.h>
#include <limits.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <unistd.h>

#include "TqRuntime.h"
#include "TqText.h"
#include "TqURL.h"

TQ_DECLARE_CLASS(NSURL);

/* ---- Objects */

typedef struct {
    void *isa;
    TqURL *body;
} TqURLObject;

const TqURL *TqURLOf(CFURLRef url) { return ((const TqURLObject *)url)->body; }

TqURL *TqURLMakeBody(char *text, CFURLRef base) {
    TqURL *url = calloc(1, sizeof *url);
    if (!url)
        TqFail("no memory for a URL");
    url->text = text;
    url->length = (long)strlen(text);
    TqURLSplit(text, url->length, &url->parts);
    url->string = TqStringCreateASCII(text, (size_t)url->length);
    if (base && url->parts.scheme.start < 0)
        url->base = TqURLCopyAbsolute(base);
    return url;
}
void TqURLEndBody(TqURL *url) {
    if (!url)
        return;
    CFRelease(url->string);
    if (url->base)
        CFRelease(url->base);
    if (url->values)
        CFRelease(url->values);
    free(url->text);
    free(url);
}
CFURLRef TqURLCreate(void *class, char *text, CFURLRef base) {
    if (!text)
        return NULL;
    TqURLObject *object = (void *)class_createInstance(class ? class : TQ_CLASS_ADDRESS(NSURL), 0);
    if (!object)
        TqFail("no memory for a URL");
    object->body = TqURLMakeBody(text, base);
    return (CFURLRef)object;
}

CFURLRef TqURLCopyAbsolute(CFURLRef any) {
    const TqURL *url = TqURLOf(any);
    if (!url || !url->base)
        return CFRetain(any);
    const TqURL *base = TqURLOf(url->base);
    return TqURLCreate(NULL, TqURLResolve(url->text, &url->parts, base->text, &base->parts, false), NULL);
}

/* The same URL without a base, for a question that the base may answer. */
#define ABSOLUTE(NAME, ANY)                                                                         \
    __attribute__((cleanup(let_go))) CFURLRef NAME##_held = TqURLCopyAbsolute(ANY);                 \
    const TqURL *NAME = TqURLOf(NAME##_held)
static void let_go(CFURLRef *held) { CFRelease(*held); }

bool TqURLIsFile(CFURLRef any) {
    ABSOLUTE(url, any);
    return url->parts.scheme.length == 4 && !strncasecmp(url->text, "file", 4);
}

static bool has_path(const TqURL *url) {
    return !url->parts.opaque && (url->parts.path.length > 0 || url->parts.authority.length > 0);
}

/* ---- Files */

/* On a Mac the names of folders end with a slash if there is such a folder. */
static bool is_folder(const char *path) {
    struct stat found;
    return stat(path, &found) == 0 && S_ISDIR(found.st_mode);
}

char *TqURLTextOfBytes(const char *given, TqFolderness folder, CFURLRef *base) {
    if (!*given)
        return NULL;
    char *path = TqConcat(2, given, -1L, "", 0L);
    size_t length = strlen(path);
    if (*path == '/') {
        *base = NULL;
    } else {
        while (length > 2 && path[0] == '.' && path[1] == '/' && path[2] != '/')
            memmove(path, path + 2, (length -= 2) + 1);
        if (folder == TqAskTheDisk)
            while (length > 1 && path[length - 1] == '/')
                path[--length] = 0;
    }
    bool ends = path[length - 1] == '/';
    if (folder == TqAskTheDisk) {
        if (*base) {
            char whole[PATH_MAX];
            ABSOLUTE(parent, *base);
            CFStringRef there = TqURLDecode(parent->text, parent->parts.path);
            if (there && CFStringGetFileSystemRepresentation(there, whole, PATH_MAX)) {
                char *slash = strrchr(whole, '/');
                char *joined = TqConcat(2, whole, slash ? (long)(slash + 1 - whole) : 0L, path, -1L);
                ends |= is_folder(joined);
                free(joined);
            }
            if (there)
                CFRelease(there);
        } else {
            ends |= is_folder(path);
        }
    } else if (folder == TqIsNoFolder) {
        while (length > 1 && path[length - 1] == '/')
            path[--length] = 0;
        ends = path[length - 1] == '/';
    } else {
        ends = true;
    }
    char *escaped = TqURLEscapePath(path);
    size_t first = strcspn(escaped, "/:"); /* a colon in the first name would make it a scheme */
    char *text = TqConcat(4, "file://", *path == '/' ? 7L : 0L, "./", escaped[first] == ':' ? 2L : 0L, escaped, -1L, "/", (long)(ends && path[length - 1] != '/'));
    free(escaped);
    if (*path != '/' && !*base) {
        char here[PATH_MAX];
        if (getcwd(here, sizeof here)) {
            CFURLRef none = NULL;
            *base = (CFURLRef)[(id)TqURLCreate(NULL, TqURLTextOfBytes(here, TqIsFolder, &none), NULL) autorelease];
        }
    }
    free(path);
    return text;
}

char *TqURLTextOfPath(CFStringRef path, TqFolderness folder, CFURLRef *base) {
    CFIndex size = CFStringGetMaximumSizeOfFileSystemRepresentation(path);
    char *bytes = malloc((size_t)size + 1);
    char *text = bytes && CFStringGetFileSystemRepresentation(path, bytes, size) ? TqURLTextOfBytes(bytes, folder, base) : NULL;
    free(bytes);
    return text;
}

static bool path_bytes(const TqURL *url, char *buffer, size_t size) {
    if (!has_path(url))
        return false;
    CFStringRef path = TqURLDecode(url->text, url->parts.path);
    if (!path)
        return false;
    bool fits = CFStringGetFileSystemRepresentation(path, buffer, (CFIndex)size);
    CFRelease(path);
    size_t length = fits ? strlen(buffer) : 0;
    if (length > 1 && buffer[length - 1] == '/')
        buffer[length - 1] = 0;
    return fits;
}
bool TqURLGetPath(CFURLRef any, char *path, size_t size) {
    ABSOLUTE(url, any);
    return url->parts.scheme.length == 4 && !strncasecmp(url->text, "file", 4) && path_bytes(url, path, size);
}

/* ---- Another path */

static char *with_path(const TqURL *url, const char *path) { return TqURLWithPath(url->text, &url->parts, path, (long)strlen(path)); }
static char *copy_path(const TqURL *url) { return TqConcat(1, url->text + url->parts.path.start, url->parts.path.length); }

static char *escaped_part(CFStringRef part) {
    CFIndex size = CFStringGetMaximumSizeForEncoding(CFStringGetLength(part), kCFStringEncodingUTF8) + 1;
    char *bytes = malloc((size_t)size), *escaped = NULL;
    if (bytes && CFStringGetCString(part, bytes, size, kCFStringEncodingUTF8))
        escaped = TqURLEscapePath(bytes);
    free(bytes);
    return escaped;
}

char *TqURLTextAppending(const TqURL *url, CFStringRef part, TqFolderness folder) {
    if (!has_path(url))
        return NULL;
    char *name = escaped_part(part);
    if (!name)
        return NULL;
    long before = url->parts.path.length, length = (long)strlen(name);
    bool slash = before && url->text[url->parts.path.start + before - 1] == '/';
    bool ends = length && name[length - 1] == '/';
    if (folder != TqAskTheDisk) {
        while (length && name[length - 1] == '/')
            length--;
        ends = folder == TqIsFolder;
    } else if (ends) {
        length--;
    }
    char *path = TqConcat(4, url->text + url->parts.path.start, before, "/", (long)(!slash && *name != '/'), name, length, "/", (long)ends);
    char *text = with_path(url, path);
    free(name);
    free(path);
    return text;
}

char *TqURLTextWithoutLast(const TqURL *url) {
    char *path = copy_path(url);
    long length = (long)strlen(path);
    if (!length) {
        free(path);
        return TqConcat(1, url->text, -1L);
    }
    bool slash = path[length - 1] == '/';
    long end = length - slash, start = end;
    while (start && path[start - 1] != '/')
        start--;
    long size = end - start;
    bool points = size == 0 || (size == 1 && path[start] == '.') || (size == 2 && path[start] == '.' && path[start + 1] == '.');
    char *changed = points ? TqConcat(3, path, length, "/", (long)!slash, "../", 3L) : start ? TqConcat(1, path, start) : TqConcat(1, "./", 2L);
    char *text = with_path(url, changed);
    free(path);
    free(changed);
    return text;
}

char *TqURLTextWithExtension(const TqURL *url, CFStringRef extension) {
    char *name = escaped_part(extension);
    long length = url->parts.path.length;
    if (!name || !length || strchr(name, '/')) {
        free(name);
        return TqConcat(1, url->text, -1L);
    }
    const char *path = url->text + url->parts.path.start;
    bool slash = length > 1 && path[length - 1] == '/';
    char *changed = TqConcat(4, path, length - slash, ".", (long)(*name != 0), name, -1L, "/", (long)slash);
    char *text = with_path(url, changed);
    free(name);
    free(changed);
    return text;
}

char *TqURLTextWithoutExtension(const TqURL *url) {
    const char *path = url->text + url->parts.path.start;
    long length = url->parts.path.length;
    bool slash = length > 1 && path[length - 1] == '/';
    long end = length - slash, point = end;
    while (point && path[point - 1] != '/' && path[point] != '.')
        point--;
    bool has = point < end - 1 && point > 0 && path[point] == '.' && path[point - 1] != '/' && !memmem(path + point, (size_t)(end - point), "%20", 3);
    char *changed = TqConcat(2, path, has ? point : end, "/", (long)slash);
    char *text = with_path(url, changed);
    free(changed);
    return text;
}

/* ---- The functions */

CFTypeID CFURLGetTypeID(void) { return TqTypeURL; }

static CFURLRef create_checked(const UInt8 *bytes, CFIndex length, TqURLRule rule, CFURLRef base) {
    return TqURLCreate(NULL, TqURLCheck((const char *)bytes, length, rule), base);
}
CFURLRef CFURLCreateWithString(CFAllocatorRef allocator, CFStringRef string, CFURLRef base) {
    (void)allocator;
    if (!string)
        return NULL;
    char *bytes = TqCopyCString(string, kCFStringEncodingUTF8);
    CFURLRef url = bytes ? create_checked((UInt8 *)bytes, (CFIndex)strlen(bytes), TqURLWithBrackets, base) : NULL;
    free(bytes);
    return url;
}
CFURLRef CFURLCreateWithBytes(CFAllocatorRef allocator, const UInt8 *bytes, CFIndex length, CFStringEncoding encoding, CFURLRef base) {
    CFStringRef string = CFStringCreateWithBytes(allocator, bytes, length, encoding, false);
    char *text = string ? TqCopyCString(string, kCFStringEncodingUTF8) : NULL;
    CFURLRef url = text ? create_checked((UInt8 *)text, (CFIndex)strlen(text), TqURLRepaired, base) : NULL;
    free(text);
    if (string)
        CFRelease(string);
    return url;
}
CFURLRef CFURLCreateAbsoluteURLWithBytes(CFAllocatorRef allocator, const UInt8 *bytes, CFIndex length, CFStringEncoding encoding,
                                         CFURLRef base, Boolean drops_parents) {
    CFURLRef url = CFURLCreateWithBytes(allocator, bytes, length, encoding, base);
    if (!url || !TqURLOf(url)->base)
        return url;
    const TqURL *own = TqURLOf(url), *under = TqURLOf(own->base);
    CFURLRef whole = TqURLCreate(NULL, TqURLResolve(own->text, &own->parts, under->text, &under->parts, drops_parents), NULL);
    CFRelease(url);
    return whole;
}
CFDataRef CFURLCreateData(CFAllocatorRef allocator, CFURLRef url, CFStringEncoding encoding, Boolean escapes) {
    (void)escapes; /* it is ASCII, with no white space */
    CFStringRef string = TqURLOf(url)->string;
    return CFStringCreateExternalRepresentation(allocator, string, encoding ? encoding : kCFStringEncodingUTF8, 0);
}

/* A path of the old style: a volume, and colons between the parts. */
static CFStringRef copy_from_colons(CFStringRef path) {
    CFArrayRef parts = CFStringCreateArrayBySeparatingStrings(NULL, path, CFSTR(":"));
    CFMutableStringRef result = CFStringCreateMutable(NULL, 0);
    CFStringRef volume = CFArrayGetValueAtIndex(parts, 0);
    if (CFStringGetLength(volume)) {
        CFStringRef folder = CFStringCreateWithFormat(NULL, NULL, CFSTR("/Volumes/%@"), volume);
        char bytes[PATH_MAX];
        struct stat found;
        if (CFStringGetFileSystemRepresentation(folder, bytes, sizeof bytes) && lstat(bytes, &found) == 0 && S_ISDIR(found.st_mode))
            CFStringAppend(result, folder);
        CFRelease(folder);
    }
    for (CFIndex i = 1; i < CFArrayGetCount(parts); i++) {
        if (i > 1 || CFStringGetLength(volume))
            CFStringAppend(result, CFSTR("/"));
        CFStringAppend(result, CFArrayGetValueAtIndex(parts, i));
    }
    CFRelease(parts);
    return result;
}
CFURLRef CFURLCreateWithFileSystemPathRelativeToBase(CFAllocatorRef allocator, CFStringRef path, CFURLPathStyle style, Boolean folder, CFURLRef base) {
    (void)allocator;
    if (!path || style == kCFURLWindowsPathStyle)
        return NULL;
    CFStringRef posix = style == kCFURLHFSPathStyle ? copy_from_colons(path) : CFRetain(path);
    char *text = TqURLTextOfPath(posix, folder ? TqIsFolder : TqIsNoFolder, &base);
    CFRelease(posix);
    return TqURLCreate(NULL, text, base);
}
CFURLRef CFURLCreateWithFileSystemPath(CFAllocatorRef allocator, CFStringRef path, CFURLPathStyle style, Boolean folder) {
    return CFURLCreateWithFileSystemPathRelativeToBase(allocator, path, style, folder, NULL);
}
CFURLRef CFURLCreateFromFileSystemRepresentationRelativeToBase(CFAllocatorRef allocator, const UInt8 *bytes, CFIndex length, Boolean folder, CFURLRef base) {
    (void)allocator;
    char *path = TqConcat(1, (const char *)bytes, (long)length);
    char *text = TqURLTextOfBytes(path, folder ? TqIsFolder : TqIsNoFolder, &base);
    free(path);
    return TqURLCreate(NULL, text, base);
}
CFURLRef CFURLCreateFromFileSystemRepresentation(CFAllocatorRef allocator, const UInt8 *bytes, CFIndex length, Boolean folder) {
    return CFURLCreateFromFileSystemRepresentationRelativeToBase(allocator, bytes, length, folder, NULL);
}
Boolean CFURLGetFileSystemRepresentation(CFURLRef any, Boolean resolves, UInt8 *buffer, CFIndex size) {
    if (!any || size <= 0)
        return false;
    ABSOLUTE(whole, any);
    char path[PATH_MAX];
    if (!path_bytes(resolves ? whole : TqURLOf(any), path, sizeof path) || strlen(path) >= (size_t)size)
        return false;
    strcpy((char *)buffer, path);
    return true;
}

CFURLRef CFURLCopyAbsoluteURL(CFURLRef url) { return TqURLCopyAbsolute(url); }
CFStringRef CFURLGetString(CFURLRef url) { return TqURLOf(url)->string; }
CFURLRef CFURLGetBaseURL(CFURLRef url) { return TqURLOf(url)->base; }
Boolean CFURLCanBeDecomposed(CFURLRef any) {
    ABSOLUTE(url, any);
    return !url->parts.opaque;
}

static CFStringRef copy_part(const TqURL *url, TqPart part) {
    return part.start < 0 ? NULL : TqStringCreateASCII(url->text + part.start, (size_t)part.length);
}
CFStringRef CFURLCopyScheme(CFURLRef any) {
    ABSOLUTE(url, any);
    return copy_part(url, url->parts.scheme);
}
CFStringRef CFURLCopyNetLocation(CFURLRef any) {
    ABSOLUTE(url, any);
    return url->parts.authority.length ? copy_part(url, url->parts.authority) : NULL;
}
CFStringRef CFURLCopyPath(CFURLRef any) {
    const TqURL *url = TqURLOf(any);
    return has_path(url) ? copy_part(url, url->parts.path) : NULL;
}
CFStringRef CFURLCopyStrictPath(CFURLRef any, Boolean *absolute) {
    const TqURL *url = TqURLOf(any);
    TqPart path = url->parts.path;
    bool slash = path.start >= 0 && path.length && url->text[path.start] == '/';
    if (absolute)
        *absolute = slash;
    return path.start >= 0 && path.length ? copy_part(url, (TqPart){path.start + slash, path.length - slash}) : NULL;
}
CFStringRef CFURLCopyResourceSpecifier(CFURLRef any) {
    const TqURL *url = TqURLOf(any);
    long from = url->parts.opaque ? url->parts.scheme.length + 1 : url->parts.path.start + url->parts.path.length;
    return url->parts.opaque || from < url->length ? copy_part(url, (TqPart){from, url->length - from}) : NULL;
}
CFStringRef CFURLCopyHostName(CFURLRef any) {
    ABSOLUTE(url, any);
    return url->parts.host.length ? TqURLDecode(url->text, url->parts.host) : NULL;
}
SInt32 CFURLGetPortNumber(CFURLRef any) {
    ABSOLUTE(url, any);
    if (!url->parts.port.length || url->parts.port.start < 0)
        return -1;
    long port = strtol(url->text + url->parts.port.start, NULL, 10);
    return port > INT_MAX ? -1 : (SInt32)port;
}
CFStringRef CFURLCopyUserName(CFURLRef any) {
    ABSOLUTE(url, any);
    return TqURLDecode(url->text, url->parts.user);
}
CFStringRef CFURLCopyPassword(CFURLRef any) {
    ABSOLUTE(url, any);
    return TqURLDecode(url->text, url->parts.password);
}

static CFStringRef copy_unescaped(const TqURL *url, TqPart part, CFStringRef left) {
    CFStringRef text = copy_part(url, part);
    if (!text || !left)
        return text;
    CFStringRef result = CFURLCreateStringByReplacingPercentEscapes(NULL, text, left);
    CFRelease(text);
    return result;
}
CFStringRef CFURLCopyParameterString(CFURLRef url, CFStringRef left) {
    (void)url, (void)left; /* a semicolon is of the path */
    return NULL;
}
CFStringRef CFURLCopyQueryString(CFURLRef any, CFStringRef left) {
    ABSOLUTE(url, any);
    return copy_unescaped(url, url->parts.query, left);
}
CFStringRef CFURLCopyFragment(CFURLRef any, CFStringRef left) {
    return copy_unescaped(TqURLOf(any), TqURLOf(any)->parts.fragment, left);
}

/* The own path, or the base's if there is none. */
static CFStringRef copy_shown_path(CFURLRef any) {
    ABSOLUTE(whole, any);
    const TqURL *url = has_path(TqURLOf(any)) ? TqURLOf(any) : whole;
    return has_path(url) ? TqURLDecode(url->text, url->parts.path) : NULL;
}
static CFStringRef copy_without_slash(CFStringRef path) {
    CFIndex length = path ? CFStringGetLength(path) : 0;
    if (length < 2 || CFStringGetCharacterAtIndex(path, length - 1) != '/')
        return path;
    CFStringRef shorter = CFStringCreateWithSubstring(NULL, path, CFRangeMake(0, length - 1));
    CFRelease(path);
    return shorter;
}
CFStringRef CFURLCopyFileSystemPath(CFURLRef any, CFURLPathStyle style) {
    const TqURL *url = TqURLOf(any);
    if (style == kCFURLWindowsPathStyle)
        return NULL;
    CFStringRef path = has_path(url) ? copy_without_slash(TqURLDecode(url->text, url->parts.path)) : NULL;
    if (!path || style == kCFURLPOSIXPathStyle)
        return path;
    CFMutableStringRef colons = CFStringCreateMutableCopy(NULL, 0, path);
    CFStringFindAndReplace(colons, CFSTR("/"), CFSTR(":"), CFRangeMake(0, CFStringGetLength(colons)), 0);
    CFTypeRef volume = NULL;
    if (CFStringHasPrefix(path, CFSTR("/")) && TqURLCopyValue(any, kCFURLVolumeNameKey, &volume, NULL) && volume) {
        CFStringInsert(colons, 0, volume);
        CFRelease(volume);
    }
    CFRelease(path);
    return colons;
}
Boolean CFURLHasDirectoryPath(CFURLRef any) {
    CFStringRef path = copy_shown_path(any);
    if (!path)
        return false;
    bool folder = CFStringHasSuffix(path, CFSTR("/")) || CFEqual(path, CFSTR(".")) || CFEqual(path, CFSTR("..")) ||
                  CFStringHasSuffix(path, CFSTR("/.")) || CFStringHasSuffix(path, CFSTR("/.."));
    CFRelease(path);
    return folder;
}
CFStringRef CFURLCopyLastPathComponent(CFURLRef any) {
    CFStringRef path = copy_without_slash(copy_shown_path(any));
    if (!path)
        return NULL;
    CFIndex length = CFStringGetLength(path);
    CFRange slash;
    if (length > 1 && CFStringFindWithOptions(path, CFSTR("/"), CFRangeMake(0, length), kCFCompareBackwards, &slash)) {
        CFStringRef last = CFStringCreateWithSubstring(NULL, path, CFRangeMake(slash.location + 1, length - slash.location - 1));
        CFRelease(path);
        return last;
    }
    return path;
}
CFStringRef CFURLCopyPathExtension(CFURLRef any) {
    CFStringRef name = CFURLCopyLastPathComponent(any);
    if (!name)
        return NULL;
    CFIndex length = CFStringGetLength(name);
    CFRange point;
    CFStringRef extension = NULL;
    if (CFStringFindWithOptions(name, CFSTR("."), CFRangeMake(0, length), kCFCompareBackwards, &point) && point.location > 0 &&
        point.location + 1 < length && !CFStringFindWithOptions(name, CFSTR(" "), CFRangeMake(point.location, length - point.location), 0, NULL))
        extension = CFStringCreateWithSubstring(NULL, name, CFRangeMake(point.location + 1, length - point.location - 1));
    CFRelease(name);
    return extension;
}

CFURLRef CFURLCreateCopyAppendingPathComponent(CFAllocatorRef allocator, CFURLRef url, CFStringRef part, Boolean folder) {
    (void)allocator;
    return TqURLCreate(NULL, TqURLTextAppending(TqURLOf(url), part, folder ? TqIsFolder : TqIsNoFolder), CFURLGetBaseURL(url));
}
#define CHANGED(NAME, TEXT)                                                                         \
    (void)allocator;                                                                                \
    const TqURL *NAME = TqURLOf(any);                                                               \
    return NAME->parts.opaque ? NULL : TqURLCreate(NULL, TEXT, NAME->base)
CFURLRef CFURLCreateCopyDeletingLastPathComponent(CFAllocatorRef allocator, CFURLRef any) { CHANGED(url, TqURLTextWithoutLast(url)); }
CFURLRef CFURLCreateCopyAppendingPathExtension(CFAllocatorRef allocator, CFURLRef any, CFStringRef extension) {
    CHANGED(url, TqURLTextWithExtension(url, extension));
}
CFURLRef CFURLCreateCopyDeletingPathExtension(CFAllocatorRef allocator, CFURLRef any) { CHANGED(url, TqURLTextWithoutExtension(url)); }

/* ---- Bytes */

CFIndex CFURLGetBytes(CFURLRef any, UInt8 *buffer, CFIndex size) {
    const TqURL *url = TqURLOf(any);
    if (!buffer)
        return url->length;
    if (size < url->length)
        return -1;
    memcpy(buffer, url->text, (size_t)url->length);
    return url->length;
}

/* With separators: from the end of the part before to the beginning of the next. */
CFRange CFURLGetByteRangeForComponent(CFURLRef any, CFURLComponentType component, CFRange *with_separators) {
    const TqURL *url = TqURLOf(any);
    const TqURLParts *parts = &url->parts;
    TqPart user_info = parts->user;
    if (parts->password.start >= 0)
        user_info.length = parts->password.start + parts->password.length - parts->user.start;
    long rest_at = parts->opaque ? parts->scheme.length + 1 : parts->path.start + parts->path.length;
    bool more = rest_at < url->length; /* after its question mark or number sign */
    TqPart rest = parts->opaque ? (TqPart){rest_at, url->length - rest_at} : more ? (TqPart){rest_at + 1, url->length - rest_at - 1} : (TqPart){-1, 0};
    TqPart authority = parts->authority, path = parts->path, none = {-1, 0};
    if (!authority.length)
        authority = none;
    if (!path.length)
        path = none;
    const TqPart all[] = {none, parts->scheme, authority, path, rest, parts->user, parts->password, user_info, parts->host, parts->port, none,
                          parts->query, parts->fragment};
    TqPart part = component >= 1 && component <= 12 ? all[component] : none;
    /* The simple parts, in the order of the text. */
    const TqPart order[] = {parts->scheme, parts->user, parts->password, parts->host, parts->port, path, parts->query, parts->fragment};
    CFRange wide = {kCFNotFound, 0};
    if (part.start >= 0) {
        long from = 0, to = url->length, end = part.start + part.length;
        for (size_t i = 0; i < sizeof order / sizeof *order; i++) {
            if (order[i].start < 0)
                continue;
            if (order[i].start + order[i].length <= part.start && order[i].start != part.start)
                from = order[i].start + order[i].length;
            if (order[i].start >= end && order[i].start != part.start && order[i].start < to)
                to = order[i].start;
        }
        if (component == kCFURLComponentResourceSpecifier)
            from = rest_at;
        wide = CFRangeMake(from, to - from);
    }
    if (with_separators)
        *with_separators = wide;
    return CFRangeMake(part.start, part.length);
}

/* ---- Escapes in strings */

static int hex(UniChar c) { return c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1; }
static bool has(CFStringRef set, UniChar c) {
    return set && CFStringFindWithOptions(set, (CFStringRef)[NSString stringWithCharacters:&c length:1], CFRangeMake(0, CFStringGetLength(set)), 0, NULL);
}

CFStringRef CFURLCreateStringByReplacingPercentEscapesUsingEncoding(CFAllocatorRef allocator, CFStringRef original, CFStringRef left, CFStringEncoding encoding) {
    if (!original)
        return NULL;
    if (!left)
        return CFStringCreateCopy(allocator, original);
    TqReader reader;
    TqReaderOpen(&reader, original);
    TQ_UNITS(text);
    UInt8 *bytes = malloc((size_t)reader.length / 3 + 1);
    CFStringRef result = NULL;
    for (CFIndex i = 0; i < reader.length;) {
        if (TqRead(&reader, i) != '%') {
            TqUnitsPutRange(&text, &reader, CFRangeMake(i++, 1));
            continue;
        }
        CFIndex count = 0, start = i;
        for (; i < reader.length && TqRead(&reader, i) == '%'; i += 3) {
            int high = i + 2 < reader.length ? hex(TqRead(&reader, i + 1)) : -1, low = high < 0 ? -1 : hex(TqRead(&reader, i + 2));
            if (low < 0)
                goto end;
            bytes[count++] = (UInt8)(high << 4 | low);
        }
        CFStringRef run = CFStringCreateWithBytes(NULL, bytes, count, encoding, false);
        if (!run)
            goto end;
        TqReader part;
        TqReaderOpen(&part, run);
        CFIndex escape = start;
        for (CFIndex j = 0; j < part.length; j++) {
            UniChar c = TqRead(&part, j);
            CFStringRef one = CFStringCreateWithCharacters(NULL, &c, 1);
            CFIndex size = 1;
            if (c >= 0x80 && !CFStringGetBytes(one, CFRangeMake(0, 1), encoding, 0, false, NULL, 0, &size))
                size = 2; /* half of a character of four bytes */
            CFRelease(one);
            if (has(left, c))
                TqUnitsPutRange(&text, &reader, CFRangeMake(escape, size * 3));
            else
                TqUnitsPutRange(&text, &part, CFRangeMake(j, 1));
            escape += size * 3;
        }
        CFRelease(run);
    }
    result = TqStringCreateText(allocator, &text);
end:
    free(bytes);
    return result;
}
CFStringRef CFURLCreateStringByReplacingPercentEscapes(CFAllocatorRef allocator, CFStringRef original, CFStringRef left) {
    return CFURLCreateStringByReplacingPercentEscapesUsingEncoding(allocator, original, left, kCFStringEncodingUTF8);
}
CFStringRef CFURLCreateStringByAddingPercentEscapes(CFAllocatorRef allocator, CFStringRef original, CFStringRef left, CFStringRef escaped, CFStringEncoding encoding) {
    if (!original)
        return NULL;
    TqReader reader;
    TqReaderOpen(&reader, original);
    TQ_UNITS(text);
    for (CFIndex i = 0; i < reader.length;) {
        int units;
        uint32_t c = TqReadCharacter(&reader, i, reader.length, &units);
        bool stands = c < 0x80 && c && (isalnum((int)c) || strchr("-_.!~*'();:@&=+$,/?", (int)c));
        UniChar unit = (UniChar)c;
        if ((stands && !has(escaped, unit)) || (units == 1 && has(left, unit))) {
            TqUnitsPut(&text, c);
        } else {
            UInt8 bytes[16];
            CFIndex size = 0;
            if (!CFStringGetBytes(original, CFRangeMake(i, units), encoding, 0, false, bytes, sizeof bytes, &size))
                return NULL;
            for (CFIndex j = 0; j < size; j++) {
                TqUnitsPut(&text, '%');
                TqUnitsPut(&text, (uint32_t)"0123456789ABCDEF"[bytes[j] >> 4]);
                TqUnitsPut(&text, (uint32_t)"0123456789ABCDEF"[bytes[j] & 15]);
            }
        }
        i += units;
    }
    return TqStringCreateText(allocator, &text);
}

/* ---- By number, which there is not (docs/lld/urls.md §5) */

Boolean CFURLIsFileReferenceURL(CFURLRef url) {
    (void)url;
    return false;
}
CFURLRef CFURLCreateFilePathURL(CFAllocatorRef allocator, CFURLRef url, CFErrorRef *error) {
    (void)allocator;
    if (TqURLIsFile(url))
        return TqURLCopyAbsolute(url);
    if (error)
        *error = TqCocoaErrorCreate(262, NULL, url);
    return NULL;
}
CFURLRef CFURLCreateFileReferenceURL(CFAllocatorRef allocator, CFURLRef url, CFErrorRef *error) {
    if (TqURLIsFile(url) && !CFURLResourceIsReachable(url, error))
        return NULL;
    return CFURLCreateFilePathURL(allocator, url, error);
}
Boolean CFURLStartAccessingSecurityScopedResource(CFURLRef url) { return TqURLIsFile(url); }
void CFURLStopAccessingSecurityScopedResource(CFURLRef url) { (void)url; }

/* ---- As a property list, which other programs of a Mac read: 15 stands for the text of a URL, and a CFURLPathStyle for a path */

enum { WHOLE_URL = 15 };
CF_EXPORT CFPropertyListRef _CFURLCopyPropertyListRepresentation(CFURLRef url);
CF_EXPORT CFURLRef _CFURLCreateFromPropertyListRepresentation(CFAllocatorRef allocator, CFPropertyListRef list);

CFPropertyListRef _CFURLCopyPropertyListRepresentation(CFURLRef url) {
    int whole = WHOLE_URL;
    CFMutableDictionaryRef list = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFNumberRef type = CFNumberCreate(NULL, kCFNumberIntType, &whole);
    CFDictionarySetValue(list, CFSTR("_CFURLString"), CFURLGetString(url));
    CFDictionarySetValue(list, CFSTR("_CFURLStringType"), type);
    CFURLRef base = CFURLGetBaseURL(url);
    if (base) {
        CFDictionarySetValue(list, CFSTR("_CFURLBaseURLString"), CFURLGetString(base));
        CFDictionarySetValue(list, CFSTR("_CFURLBaseStringType"), type);
    }
    CFRelease(type);
    return list;
}
static CFURLRef url_from(CFDictionaryRef list, CFStringRef text_key, CFStringRef type_key, CFURLRef base) {
    CFTypeRef text = CFDictionaryGetValue(list, text_key), number = CFDictionaryGetValue(list, type_key);
    CFIndex type;
    if (!text || CFGetTypeID(text) != CFStringGetTypeID() || !number || CFGetTypeID(number) != CFNumberGetTypeID() ||
        !CFNumberGetValue(number, kCFNumberCFIndexType, &type))
        return NULL;
    if (type == WHOLE_URL)
        return CFURLCreateWithString(NULL, text, base);
    return type >= kCFURLPOSIXPathStyle && type <= kCFURLWindowsPathStyle
               ? CFURLCreateWithFileSystemPathRelativeToBase(NULL, text, type, CFStringHasSuffix(text, CFSTR("/")), base)
               : NULL;
}
CFURLRef _CFURLCreateFromPropertyListRepresentation(CFAllocatorRef allocator, CFPropertyListRef list) {
    (void)allocator;
    if (!list || CFGetTypeID(list) != CFDictionaryGetTypeID())
        return NULL;
    CFURLRef base = NULL;
    if (CFDictionaryGetValue(list, CFSTR("_CFURLBaseURLString"))) {
        base = url_from(list, CFSTR("_CFURLBaseURLString"), CFSTR("_CFURLBaseStringType"), NULL);
        if (!base)
            return NULL;
    }
    CFURLRef url = url_from(list, CFSTR("_CFURLString"), CFSTR("_CFURLStringType"), base);
    if (base)
        CFRelease(base);
    return url;
}
