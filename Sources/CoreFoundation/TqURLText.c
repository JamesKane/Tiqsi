/* SPDX-License-Identifier: BSD-2-Clause */
/* The text of URLs, as bytes (docs/lld/urls.md §2 to §4). */
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>

#include "TqText.h"
#include "TqLocaleData.h"
#include "TqURL.h"

static bool is_letter(char c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'); }
static bool is_digit(char c) { return c >= '0' && c <= '9'; }
static int hex(char c) {
    return is_digit(c) ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : -1;
}
static bool one_of(char c, const char *set) { return c && strchr(set, c); }

/* ---- Parts */

static const TqPart no_part = {-1, 0};
static long find(const char *text, long from, long to, const char *set) {
    while (from < to && !one_of(text[from], set))
        from++;
    return from;
}

static long scheme_length(const char *text, long length) {
    if (length && text[0] == ':')
        return 0;
    if (!length || !is_letter(text[0]))
        return -1;
    for (long i = 1; i < length; i++) {
        if (text[i] == ':')
            return i;
        if (!is_letter(text[i]) && !is_digit(text[i]) && !one_of(text[i], "+-."))
            return -1;
    }
    return -1;
}

static void split_authority(const char *text, TqURLParts *parts) {
    long at = parts->authority.start, end = at + parts->authority.length;
    for (long i = end; i-- > at;)
        if (text[i] == '@') {
            long colon = find(text, at, i, ":");
            parts->user = (TqPart){at, colon - at};
            if (colon < i)
                parts->password = (TqPart){colon + 1, i - colon - 1};
            at = i + 1;
            break;
        }
    long colon;
    if (at < end && text[at] == '[') {
        long close = find(text, at, end, "]");
        parts->brackets = close < end;
        parts->host = (TqPart){at + 1, close - at - 1};
        colon = parts->brackets ? close + 1 : end;
    } else {
        for (colon = end; colon > at && is_digit(text[colon - 1]); colon--)
            ;
        colon = colon > at && text[colon - 1] == ':' ? colon - 1 : find(text, at, end, ":");
        parts->host = (TqPart){at, colon - at};
    }
    if (colon < end && text[colon] == ':')
        parts->port = (TqPart){colon + 1, end - colon - 1};
}

void TqURLSplit(const char *text, long length, TqURLParts *parts) {
    *parts = (TqURLParts){no_part, no_part, no_part, no_part, no_part, no_part, no_part, no_part, no_part, false, false};
    long at = 0, scheme = scheme_length(text, length);
    if (scheme >= 0) {
        parts->scheme = (TqPart){0, scheme};
        at = scheme + 1;
        parts->opaque = at >= length || text[at] != '/';
    }
    long number = find(text, at, length, "#");
    if (number < length)
        parts->fragment = (TqPart){number + 1, length - number - 1};
    long question = find(text, at, number, "?");
    if (question < number)
        parts->query = (TqPart){question + 1, number - question - 1};
    if (parts->opaque)
        return;
    if (question - at >= 2 && text[at] == '/' && text[at + 1] == '/') {
        long end = find(text, at + 2, question, "/");
        parts->authority = (TqPart){at + 2, end - at - 2};
        if (parts->authority.length)
            split_authority(text, parts);
        at = end;
    }
    parts->path = (TqPart){at, question - at};
}

/* ---- Checking */

typedef struct {
    char *bytes;
    long length, capacity;
} Text;

static void put(Text *text, const char *bytes, long count) {
    if (text->length + count + 1 > text->capacity) {
        text->capacity = (text->length + count + 1) * 2;
        text->bytes = realloc(text->bytes, (size_t)text->capacity);
        if (!text->bytes)
            TqFail("no memory for a URL");
    }
    if (count)
        memcpy(text->bytes + text->length, bytes, (size_t)count);
    text->length += count;
    text->bytes[text->length] = 0;
}
static void put_escape(Text *text, char byte) {
    static const char digits[] = "0123456789ABCDEF";
    char escape[3] = {'%', digits[(uint8_t)byte >> 4], digits[(uint8_t)byte & 15]};
    put(text, escape, 3);
}

#define UNRESERVED "-._~"
#define PATH_MARKS UNRESERVED "!$&'()*+,;=:@/"
static bool may_stand(char c, const char *marks) { return is_letter(c) || is_digit(c) || one_of(c, marks); }

/* The part, repaired. False if the rule does not allow what it needs. */
static bool put_part(Text *result, const char *text, TqPart part, const char *marks, TqURLRule rule) {
    for (long i = part.start, end = part.start + part.length; i < end; i++) {
        if (may_stand(text[i], marks) || (text[i] == '%' && i + 2 < end && hex(text[i + 1]) >= 0 && hex(text[i + 2]) >= 0))
            put(result, text + i, 1);
        else if (rule == TqURLRepaired || (rule == TqURLWithBrackets && one_of(text[i], "[]")))
            put_escape(result, text[i]);
        else
            return false;
    }
    return true;
}

/* What a host may have, once ICU has changed it: some characters become others that would end the host. */
static bool put_foreign_host(Text *result, const char *host, long length) {
    char plain[1024];
    int made = TqDataHostInASCII(host, length, plain, sizeof plain);
    for (int i = 0; i < made; i++)
        if (!may_stand(plain[i], UNRESERVED))
            return false;
    if (made <= 0)
        return false;
    put(result, plain, made);
    return true;
}

static bool put_authority(Text *result, const char *text, const TqURLParts *parts, TqURLRule rule) {
    const char *marks = UNRESERVED "!$&'()*+,;=";
    if (parts->user.start >= 0) {
        if (!put_part(result, text, parts->user, marks, rule == TqURLRepaired ? rule : TqURLStrict))
            return false;
        if (parts->password.start >= 0) {
            put(result, ":", 1);
            if (!put_part(result, text, parts->password, rule == TqURLWithBrackets ? UNRESERVED "!$&'()*+,;=:@" : marks, rule == TqURLRepaired ? rule : TqURLStrict))
                return false;
        }
        put(result, "@", 1);
    }
    const char *host = text + parts->host.start;
    long length = parts->host.length, end = parts->authority.start + parts->authority.length;
    if (rule == TqURLWithBrackets) { /* a function asks no more than that the characters are a URL's */
        TqPart rest = {parts->host.start - parts->brackets, end - parts->host.start + parts->brackets};
        return put_part(result, text, rest, UNRESERVED "!$&'()*+,;=:[]", TqURLStrict);
    }
    bool foreign = false;
    for (long i = 0; i < length; i++)
        foreign |= (uint8_t)host[i] >= 0x80;
    if (host > text && host[-1] == '[') {
        long after = parts->host.start + length + 1;
        if (!parts->brackets || foreign || (after < end && text[after] != ':'))
            return false;
        put(result, "[", 1);
        if (!put_part(result, text, parts->host, UNRESERVED "!$&'()*+,;=:", TqURLStrict))
            return false;
        put(result, "]", 1);
    } else if (foreign) {
        if (rule != TqURLRepaired || !put_foreign_host(result, host, length))
            return false;
    } else if (!put_part(result, text, parts->host, marks, TqURLStrict)) {
        return false;
    }
    if (parts->port.start >= 0) {
        put(result, ":", 1);
        for (long i = 0; i < parts->port.length; i++)
            if (!is_digit(text[parts->port.start + i]))
                return false;
        put(result, text + parts->port.start, parts->port.length);
    }
    return true;
}

char *TqURLCheck(const char *text, long length, TqURLRule rule) {
    TqURLParts parts;
    TqURLSplit(text, length, &parts);
    Text result = {NULL, 0, 0};
    put(&result, "", 0);
    bool good = memchr(text, 0, (size_t)length) == NULL;
    long at = 0;
    if (parts.scheme.start >= 0) {
        at = parts.scheme.length + 1;
        put(&result, text, at);
    } else { /* before a colon there may be nothing that a URL does not have */
        long colon = find(text, 0, length, ":/?#");
        for (long i = 0; colon < length && text[colon] == ':' && i < colon; i++)
            good = good && may_stand(text[i], PATH_MARKS "%");
    }
    if (parts.opaque) {
        long end = parts.query.start >= 0 ? parts.query.start - 1 : parts.fragment.start >= 0 ? parts.fragment.start - 1 : length;
        good = good && put_part(&result, text, (TqPart){at, end - at}, PATH_MARKS, rule);
    } else {
        if (parts.authority.start >= 0) {
            put(&result, "//", 2);
            good = good && (!parts.authority.length || put_authority(&result, text, &parts, rule));
        }
        good = good && put_part(&result, text, parts.path, PATH_MARKS, rule);
    }
    if (parts.query.start >= 0) {
        put(&result, "?", 1);
        good = good && put_part(&result, text, parts.query, PATH_MARKS "?", rule);
    }
    if (parts.fragment.start >= 0) {
        put(&result, "#", 1);
        good = good && put_part(&result, text, parts.fragment, PATH_MARKS "?", rule);
    }
    if (good)
        return result.bytes;
    free(result.bytes);
    return NULL;
}

/* ---- Changing */

char *TqConcat(int count, ...) {
    va_list arguments;
    va_start(arguments, count);
    Text result = {NULL, 0, 0};
    put(&result, "", 0);
    for (int i = 0; i < count; i++) {
        const char *bytes = va_arg(arguments, const char *);
        long length = va_arg(arguments, long);
        put(&result, bytes, length < 0 ? (long)strlen(bytes) : length);
    }
    va_end(arguments);
    return result.bytes;
}

/* In place; the new length. */
static long without_points(char *path, long length, bool drops_parents) {
    long root = length && path[0] == '/', to = root;
    long floor = root; /* what no .. takes back */
    for (long at = root; at < length;) {
        long end = at;
        while (end < length && path[end] != '/')
            end++;
        long size = end - at;
        bool slash = end < length;
        if (size == 1 && path[at] == '.') {
            /* nothing */
        } else if (size == 2 && path[at] == '.' && path[at + 1] == '.') {
            if (to > floor) {
                to--; /* its slash */
                while (to > floor && path[to - 1] != '/')
                    to--;
            } else if (!drops_parents) {
                memmove(path + to, path + at, (size_t)(size + slash));
                floor = to += size + slash;
            }
        } else {
            memmove(path + to, path + at, (size_t)(size + slash));
            to += size + slash;
        }
        at = end + 1;
    }
    path[to] = 0;
    return to;
}

char *TqURLWithPath(const char *text, const TqURLParts *parts, const char *path, long length) {
    return TqConcat(3, text, parts->path.start, path, length, text + parts->path.start + parts->path.length, -1L);
}
char *TqURLStandardize(const char *text, const TqURLParts *parts) {
    if (parts->opaque)
        return TqConcat(1, text, -1L);
    char *path = TqConcat(1, text + parts->path.start, parts->path.length);
    long length = without_points(path, parts->path.length, true);
    char *result = TqURLWithPath(text, parts, path, length);
    free(path);
    return result;
}

char *TqURLResolve(const char *text, const TqURLParts *parts, const char *base, const TqURLParts *bases, bool drops_parents) {
    if (parts->scheme.start >= 0)
        return TqConcat(1, text, -1L);
    long scheme = bases->scheme.start >= 0 ? bases->scheme.length + 1 : 0;
    if (bases->opaque || parts->authority.start >= 0)
        return TqConcat(2, base, scheme, text, -1L);
    const char *after = text + parts->path.length;
    if (!parts->path.length) {
        long end = bases->path.start + bases->path.length;
        if (parts->query.start < 0 && bases->query.start >= 0)
            end = bases->query.start + bases->query.length;
        return TqConcat(2, base, end, after, -1L);
    }
    if (text[0] == '/')
        return TqConcat(2, base, bases->path.start, text, -1L);
    const char *folder = base + bases->path.start;
    long kept = bases->path.length;
    while (kept && folder[kept - 1] != '/')
        kept--;
    bool slash = !bases->path.length && bases->authority.start >= 0;
    char *path = TqConcat(3, folder, kept, "/", (long)slash, text, parts->path.length);
    without_points(path, (long)strlen(path), drops_parents);
    char *result = TqConcat(3, base, bases->path.start, path, -1L, after, -1L);
    free(path);
    return result;
}

/* ---- Escapes */

CFStringRef TqURLDecode(const char *text, TqPart part) {
    if (part.start < 0)
        return NULL;
    char *bytes = malloc((size_t)part.length + 1);
    if (!bytes)
        TqFail("no memory for a part of a URL");
    long count = 0;
    for (long i = part.start, end = part.start + part.length; i < end; i++) {
        char c = text[i];
        if (c == '%' && i + 2 < end) {
            c = (char)(hex(text[i + 1]) << 4 | hex(text[i + 2]));
            i += 2;
        }
        if (!c)
            break;
        bytes[count++] = c;
    }
    CFStringRef result = CFStringCreateWithBytes(NULL, (const UInt8 *)bytes, count, kCFStringEncodingUTF8, false);
    free(bytes);
    return result;
}

char *TqURLEscapePath(const char *path) {
    Text result = {NULL, 0, 0};
    put(&result, "", 0);
    for (; *path; path++)
        if (*path != ';' && may_stand(*path, PATH_MARKS))
            put(&result, path, 1);
        else
            put_escape(&result, *path);
    return result.bytes;
}
