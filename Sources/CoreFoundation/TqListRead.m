/* SPDX-License-Identifier: BSD-2-Clause */
/* Reading property lists: which form, XML and the old text (docs/lld/property-lists.md §1, §3, §4). */
#import <Foundation/NSArray.h>
#import <Foundation/NSData.h>
#import <Foundation/NSDate.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSError.h>
#import <Foundation/NSString.h>
#import <Foundation/NSValue.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>

#include "TqPropertyList.h"
#include "TqText.h"

void *TqListFail(TqListReader *reader, const char *format, ...) {
    if (!*reader->failure) {
        va_list arguments;
        va_start(arguments, format);
        vsnprintf(reader->failure, sizeof reader->failure, format, arguments);
        va_end(arguments);
    }
    return NULL;
}
static int line(const TqListReader *reader) {
    int count = 1;
    for (const uint8_t *at = reader->bytes; at < reader->at && at < reader->end; at++)
        count += *at == '\n';
    return count;
}
#define FAIL(FORMAT, ...) TqListFail(reader, "Line %d: " FORMAT, line(reader) __VA_OPT__(, ) __VA_ARGS__)

/* ---- Making objects */

#define MUTABLE_CONTAINERS (kCFPropertyListMutableContainers | kCFPropertyListMutableContainersAndLeaves)

id TqListString(const TqListReader *reader, const void *bytes, CFIndex length, CFStringEncoding encoding) {
    CFStringRef string = CFStringCreateWithBytes(NULL, bytes, length, encoding, false);
    if (!string || !(reader->options & kCFPropertyListMutableContainersAndLeaves))
        return (id)string;
    id copy = [(NSString *)string mutableCopy];
    CFRelease(string);
    return copy;
}
id TqListData(const TqListReader *reader, const void *bytes, CFIndex length) {
    Class class = reader->options & kCFPropertyListMutableContainersAndLeaves ? [NSMutableData class] : [NSData class];
    return [[class alloc] initWithBytes:bytes length:(NSUInteger)length];
}
id TqListDate(double seconds) { return [[NSDate alloc] initWithTimeIntervalSinceReferenceDate:seconds]; }
/* What was made is mutable, and the list takes it. */
id TqListArray(const TqListReader *reader, NSArray *made) {
    if (reader->options & MUTABLE_CONTAINERS)
        return made;
    id copy = [made copy];
    [made release];
    return copy;
}
id TqListDictionary(const TqListReader *reader, NSDictionary *made) {
    if (reader->options & MUTABLE_CONTAINERS)
        return made;
    id copy = [made copy];
    [made release];
    return copy;
}

/* ---- Dates */

/* Days since 1970-01-01, by eras of 400 years from the first of March. */
static int64_t days_of(int64_t year, int month, int day) {
    year += (month - 1) / 12;
    month = (month - 1) % 12 + 1;
    year -= month <= 2;
    int64_t era = (year >= 0 ? year : year - 399) / 400;
    int64_t of_era = year - era * 400, of_year = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1;
    return era * 146097 + of_era * 365 + of_era / 4 - of_era / 100 + of_year - 719468;
}
double TqSecondsOf(int64_t year, int month, int day, int hour, int minute, double second) {
    return (double)((days_of(year, month, day) - 11323) * 86400 + hour * 3600 + minute * 60) + second;
}
void TqDateOf(double seconds, int64_t *year, int *month, int *day, int *hour, int *minute, int *second) {
    double whole = __builtin_floor(seconds), days = __builtin_floor(whole / 86400);
    int rest = (int)(whole - days * 86400);
    *hour = rest / 3600, *minute = rest / 60 % 60, *second = rest % 60;
    int64_t z = (int64_t)days + 11323 + 719468;
    int64_t era = (z >= 0 ? z : z - 146096) / 146097, of_era = z - era * 146097;
    int64_t years = (of_era - of_era / 1460 + of_era / 36524 - of_era / 146096) / 365;
    int64_t of_year = of_era - (365 * years + years / 4 - years / 100), m = (5 * of_year + 2) / 153;
    *day = (int)(of_year - (153 * m + 2) / 5 + 1);
    *month = (int)(m < 10 ? m + 3 : m - 9);
    *year = years + era * 400 + (*month <= 2);
}

/* ---- XML */

static bool is_space(uint8_t c) { return c == ' ' || c == '\t' || c == '\n' || c == '\r'; }
static bool begins(const TqListReader *reader, const char *text) {
    size_t length = strlen(text);
    return (size_t)(reader->end - reader->at) >= length && !memcmp(reader->at, text, length);
}
static bool skip_past(TqListReader *reader, const char *text) {
    const uint8_t *found = memmem(reader->at, (size_t)(reader->end - reader->at), text, strlen(text));
    reader->at = found ? found + strlen(text) : reader->end;
    return found;
}
/* White space, comments, declarations and document types. */
static bool skip_misc(TqListReader *reader) {
    for (;;) {
        while (reader->at < reader->end && is_space(*reader->at))
            reader->at++;
        if (begins(reader, "<!--") ? !skip_past(reader, "-->") : begins(reader, "<?") ? !skip_past(reader, "?>") : false)
            return FAIL("a comment or an instruction has no end");
        if (begins(reader, "<!DOCTYPE")) {
            int depth = 0; /* of the brackets of an internal subset */
            for (uint8_t quote = 0;; reader->at++) {
                if (reader->at >= reader->end)
                    return FAIL("the document type has no end");
                uint8_t c = *reader->at;
                if (quote)
                    quote = c == quote ? 0 : quote;
                else if (c == '"' || c == '\'')
                    quote = c;
                else if (c == '[')
                    depth++;
                else if (c == ']')
                    depth--;
                else if (c == '>' && depth <= 0)
                    break;
            }
            reader->at++;
        } else if (!begins(reader, "<!--") && !begins(reader, "<?") && !(reader->at < reader->end && is_space(*reader->at))) {
            return true;
        }
    }
}

typedef struct {
    char name[8];
    bool empty; /* <name/> */
} Tag;

/* After it the reader is behind the tag. */
static bool read_tag(TqListReader *reader, Tag *tag) {
    if (reader->at >= reader->end)
        return FAIL("the data ends in the middle of the list");
    if (*reader->at != '<')
        return FAIL("character '%c' where a tag must be", *reader->at);
    const uint8_t *start = ++reader->at;
    while (reader->at < reader->end && !is_space(*reader->at) && *reader->at != '>' && *reader->at != '/')
        reader->at++;
    size_t length = (size_t)(reader->at - start);
    if (length == 0 || length >= sizeof tag->name)
        return FAIL("an unknown tag");
    memcpy(tag->name, start, length);
    tag->name[length] = 0;
    uint8_t quote = 0;
    for (; reader->at < reader->end && (quote || *reader->at != '>'); reader->at++)
        if (quote ? *reader->at == quote : *reader->at == '"' || *reader->at == '\'')
            quote = quote ? 0 : *reader->at;
    if (reader->at >= reader->end)
        return FAIL("the tag %s has no end", tag->name);
    tag->empty = reader->at[-1] == '/';
    reader->at++;
    return true;
}
static bool read_close(TqListReader *reader, const char *name) {
    char close[12];
    snprintf(close, sizeof close, "</%s", name);
    if (!begins(reader, close))
        return FAIL("no end of the element %s here", name);
    reader->at += strlen(close);
    while (reader->at < reader->end && is_space(*reader->at))
        reader->at++;
    if (reader->at >= reader->end || *reader->at != '>')
        return FAIL("no end of the element %s here", name);
    reader->at++;
    return true;
}

static size_t put_utf8(uint8_t *to, uint32_t c) {
    if (c < 0x80)
        return to[0] = (uint8_t)c, 1;
    if (c < 0x800)
        return to[0] = (uint8_t)(0xC0 | c >> 6), to[1] = (uint8_t)(0x80 | (c & 63)), 2;
    if (c < 0x10000)
        return to[0] = (uint8_t)(0xE0 | c >> 12), to[1] = (uint8_t)(0x80 | (c >> 6 & 63)), to[2] = (uint8_t)(0x80 | (c & 63)), 3;
    return to[0] = (uint8_t)(0xF0 | c >> 18), to[1] = (uint8_t)(0x80 | (c >> 12 & 63)), to[2] = (uint8_t)(0x80 | (c >> 6 & 63)),
           to[3] = (uint8_t)(0x80 | (c & 63)), 4;
}

/* The character of an escape, which is at least as long as its UTF-8. */
static bool read_entity(TqListReader *reader, uint8_t **to) {
    static const struct {
        const char *name;
        char c;
    } names[] = {{"&amp;", '&'}, {"&lt;", '<'}, {"&gt;", '>'}, {"&quot;", '"'}, {"&apos;", '\''}};
    for (size_t i = 0; i < sizeof names / sizeof *names; i++)
        if (begins(reader, names[i].name)) {
            *(*to)++ = (uint8_t)names[i].c;
            reader->at += strlen(names[i].name);
            return true;
        }
    if (!begins(reader, "&#"))
        return FAIL("an unknown escape");
    reader->at += 2;
    unsigned base = 10;
    if (reader->at < reader->end && *reader->at == 'x')
        base = 16, reader->at++;
    uint32_t c = 0;
    int digits = 0;
    for (; reader->at < reader->end && *reader->at != ';'; reader->at++, digits++) {
        uint8_t d = *reader->at;
        unsigned value = d >= '0' && d <= '9' ? d - '0' : (d | 32) >= 'a' && (d | 32) <= 'f' ? (unsigned)(d | 32) - 'a' + 10 : 99;
        if (value >= base || (c = c * base + value) > 0x10FFFF)
            return FAIL("an escape that is no character");
    }
    if (!digits || reader->at >= reader->end || (c >= 0xD800 && c < 0xE000))
        return FAIL("an escape that is no character");
    reader->at++;
    *to += put_utf8(*to, c);
    return true;
}

static id read_xml_string(TqListReader *reader, const Tag *tag) {
    if (tag->empty)
        return TqListString(reader, "", 0, kCFStringEncodingUTF8);
    const uint8_t *close = memmem(reader->at, (size_t)(reader->end - reader->at), "</", 2);
    size_t room = (size_t)((close ? close : reader->end) - reader->at);
    if (close && !memchr(reader->at, '<', room) && !memchr(reader->at, '&', room)) {
        id whole = TqListString(reader, reader->at, (CFIndex)room, kCFStringEncodingUTF8);
        reader->at = close;
        return whole;
    }
    uint8_t *text = malloc((size_t)(reader->end - reader->at) + 1), *to = text;
    if (!text)
        TqFail("no memory for a string of a property list");
    bool good = true;
    while (good && reader->at < reader->end) {
        if (*reader->at == '&') {
            good = read_entity(reader, &to);
        } else if (begins(reader, "<![CDATA[")) {
            const uint8_t *from = reader->at + 9;
            good = skip_past(reader, "]]>") || FAIL("a CDATA section has no end");
            size_t length = good ? (size_t)(reader->at - 3 - from) : 0;
            memcpy(to, from, length);
            to += length;
        } else if (*reader->at == '<') {
            break;
        } else {
            *to++ = *reader->at++;
        }
    }
    id string = good ? TqListString(reader, text, to - text, kCFStringEncodingUTF8) : nil;
    free(text);
    return string;
}

/* The characters up to the next tag. */
static size_t read_text(TqListReader *reader, char *text, size_t size) {
    size_t length = 0;
    for (; reader->at < reader->end && *reader->at != '<'; reader->at++) {
        if (length + 1 < size)
            text[length] = (char)*reader->at;
        length++;
    }
    text[length < size ? length : size - 1] = 0;
    return length;
}

static id read_integer(TqListReader *reader) {
    char text[64];
    size_t length = read_text(reader, text, sizeof text);
    const char *at = text;
    bool negative = *at == '-';
    if (*at == '-' || *at == '+')
        at++;
    unsigned base = 10;
    if (at[0] == '0' && (at[1] | 32) == 'x')
        base = 16, at += 2;
    if (!*at || length >= sizeof text)
        return FAIL("an integer without digits, or with too many");
    uint64_t value = 0;
    for (; *at; at++) {
        unsigned digit = *at >= '0' && *at <= '9' ? (unsigned)(*at - '0') : (*at | 32) >= 'a' && (*at | 32) <= 'f' ? (unsigned)(*at | 32) - 'a' + 10 : 99;
        if (digit >= base)
            return FAIL("character '%c' in an integer", *at);
        if (__builtin_mul_overflow(value, base, &value) || __builtin_add_overflow(value, digit, &value))
            return FAIL("an integer that is too great");
    }
    if (negative && value > (uint64_t)INT64_MAX + 1)
        return FAIL("an integer that is too small");
    if (!negative && value > INT64_MAX)
        return [[NSNumber alloc] initWithUnsignedLongLong:value];
    return [[NSNumber alloc] initWithLongLong:(int64_t)(negative ? 0 - value : value)];
}
static id read_real(TqListReader *reader) {
    char text[512];
    size_t length = read_text(reader, text, sizeof text);
    const char *word = text + (*text == '-' || *text == '+');
    double value;
    if (!strcasecmp(word, "nan")) {
        value = __builtin_nan("");
    } else if (!strcasecmp(word, "inf") || !strcasecmp(word, "infinity")) {
        value = *text == '-' ? -__builtin_inf() : __builtin_inf();
    } else {
        /* Digits first, since strtod also takes other words. */
        const char *at = word;
        while ((*at >= '0' && *at <= '9') || (*at && strchr(".eE+-", *at)))
            at++;
        char *end;
        value = strtod_l(text, &end, TqCLocale());
        if (*at || !*word || *end || length >= sizeof text)
            return FAIL("a real that is no number");
    }
    return [[NSNumber alloc] initWithDouble:value];
}
static id read_date(TqListReader *reader) {
    char text[32];
    int f[6];
    read_text(reader, text, sizeof text);
    static const char pattern[] = "0000-00-00T00:00:00Z";
    bool good = strlen(text) == sizeof pattern - 1;
    for (size_t i = 0; good && i < sizeof pattern - 1; i++)
        good = pattern[i] == '0' ? text[i] >= '0' && text[i] <= '9' : text[i] == pattern[i];
    if (!good || sscanf(text, "%4d-%2d-%2dT%2d:%2d:%2d", f, f + 1, f + 2, f + 3, f + 4, f + 5) != 6)
        return FAIL("a date that is not of the form %s", "2001-01-01T00:00:00Z");
    return TqListDate(TqSecondsOf(f[0], f[1] < 1 ? 1 : f[1], f[2], f[3], f[4], f[5]));
}
static id read_base64(TqListReader *reader) {
    const uint8_t *end = memchr(reader->at, '<', (size_t)(reader->end - reader->at));
    if (!end)
        return FAIL("the data ends in the middle of the list");
    uint8_t *bytes = malloc((size_t)(end - reader->at) + 1);
    if (!bytes)
        TqFail("no memory for the data of a property list");
    CFIndex count = 0;
    uint32_t held = 0;
    int bits = 0;
    for (; reader->at < end && *reader->at != '='; reader->at++) {
        uint8_t c = *reader->at;
        int value = c >= 'A' && c <= 'Z' ? c - 'A' : c >= 'a' && c <= 'z' ? c - 'a' + 26 : c >= '0' && c <= '9' ? c - '0' + 52
                    : c == '+' ? 62 : c == '/' ? 63 : -1;
        if (value < 0)
            continue;
        held = held << 6 | (uint32_t)value;
        bits += 6;
        if (bits >= 8)
            bytes[count++] = (uint8_t)(held >> (bits -= 8));
    }
    reader->at = end;
    id data = TqListData(reader, bytes, count);
    free(bytes);
    return data;
}

static id read_element(TqListReader *reader);

static id read_xml_array(TqListReader *reader) {
    NSMutableArray *array = [[NSMutableArray alloc] init];
    while (skip_misc(reader) && !begins(reader, "</")) {
        id value = read_element(reader);
        if (!value)
            break;
        [array addObject:value];
        [value release];
    }
    return TqListArray(reader, array);
}
static id read_xml_dictionary(TqListReader *reader) {
    NSMutableDictionary *dictionary = [[NSMutableDictionary alloc] init];
    while (skip_misc(reader) && !begins(reader, "</")) {
        Tag tag;
        if (!read_tag(reader, &tag))
            break;
        if (strcmp(tag.name, "key")) {
            (void)FAIL("an element %s in a dictionary where a key must be", tag.name);
            break;
        }
        id key = read_xml_string(reader, &tag), value = nil;
        if (key && (tag.empty || read_close(reader, "key")) && skip_misc(reader))
            value = begins(reader, "</") ? FAIL("a key without a value") : read_element(reader);
        if (value)
            [dictionary setObject:value forKey:key];
        [key release];
        [value release];
        if (!value)
            break;
    }
    NSNumber *number = [dictionary count] == 1 ? [dictionary objectForKey:@"CF$UID"] : nil;
    if ([number isKindOfClass:[NSNumber class]] && !*reader->failure) {
        [number retain];
        [dictionary release];
        id reference = TqArchiveReferenceMake([number unsignedIntValue]);
        [number release];
        return reference;
    }
    return TqListDictionary(reader, dictionary);
}

static id read_element(TqListReader *reader) {
    Tag tag;
    if (!read_tag(reader, &tag))
        return nil;
    if (++reader->depth > TqDeepest)
        return FAIL("containers in more than %d others", TqDeepest);
    static const char *const names[] = {"string", "integer", "real", "true", "false", "date", "data", "array", "dict"};
    size_t kind = 0;
    while (kind < 9 && strcmp(tag.name, names[kind]))
        kind++;
    if (kind == 9)
        return FAIL("an unknown element %s", tag.name);
    if (tag.empty && (kind == 1 || kind == 2 || kind == 5 || kind == 6))
        return FAIL("an empty element %s", tag.name);
    id value = nil;
    switch (kind) {
    case 0:
        value = read_xml_string(reader, &tag);
        if (!value)
            (void)FAIL("a string that is not in the encoding of the list");
        break;
    case 1: value = read_integer(reader); break;
    case 2: value = read_real(reader); break;
    case 3: value = [[NSNumber alloc] initWithBool:YES]; break;
    case 4: value = [[NSNumber alloc] initWithBool:NO]; break;
    case 5: value = read_date(reader); break;
    case 6: value = read_base64(reader); break;
    case 7: value = tag.empty ? TqListArray(reader, [[NSMutableArray alloc] init]) : read_xml_array(reader); break;
    case 8: value = tag.empty ? TqListDictionary(reader, [[NSMutableDictionary alloc] init]) : read_xml_dictionary(reader); break;
    }
    reader->depth--;
    if (value && !*reader->failure && (tag.empty || read_close(reader, tag.name)))
        return value;
    [value release];
    return nil;
}

id TqListReadXML(TqListReader *reader) {
    if (!skip_misc(reader))
        return nil;
    if (!begins(reader, "<plist"))
        return read_element(reader);
    Tag tag;
    if (!read_tag(reader, &tag) || !skip_misc(reader))
        return nil;
    if (tag.empty || begins(reader, "</"))
        return FAIL("the list is empty");
    id value = read_element(reader);
    if (value && skip_misc(reader) && (begins(reader, "</") ? read_close(reader, "plist") : (bool)FAIL("a second object in the list")))
        return value;
    [value release];
    return nil;
}

/* ---- The old text */

static bool skip_blank(TqListReader *reader) {
    for (;;) {
        while (reader->at < reader->end && (*reader->at == ' ' || (*reader->at >= '\t' && *reader->at <= '\r') || begins(reader, "\xE2\x80\xA8") || begins(reader, "\xE2\x80\xA9")))
            reader->at += *reader->at == 0xE2 ? 3 : 1;
        if (begins(reader, "//")) {
            while (reader->at < reader->end && *reader->at != '\n' && *reader->at != '\r')
                reader->at++;
        } else if (begins(reader, "/*")) {
            reader->at += 2;
            skip_past(reader, "*/");
        } else {
            return reader->at < reader->end;
        }
    }
}

static bool is_plain(uint8_t c) {
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || (c && strchr("_$/:.-", c));
}

static id read_quoted(TqListReader *reader) {
    uint8_t mark = *reader->at++;
    TQ_UNITS(text);
    const uint8_t *from = reader->at;
    for (;;) {
        if (reader->at >= reader->end)
            return FAIL("a string has no end");
        uint8_t c = *reader->at;
        if (c != mark && c != '\\') {
            reader->at++;
            continue;
        }
        if (reader->at > from) {
            CFStringRef part = CFStringCreateWithBytes(NULL, from, reader->at - from, kCFStringEncodingUTF8, false);
            if (!part)
                return FAIL("a string that is not in the encoding of the list");
            TqReader units;
            TqReaderOpen(&units, part);
            TqUnitsPutRange(&text, &units, CFRangeMake(0, units.length));
            CFRelease(part);
        }
        reader->at++;
        if (c == mark)
            break;
        if (reader->at >= reader->end)
            return FAIL("a string has no end");
        c = *reader->at++;
        uint32_t value = 0;
        if (c >= '0' && c <= '7') {
            value = (uint32_t)c - '0';
            for (int i = 0; i < 2 && reader->at < reader->end && *reader->at >= '0' && *reader->at <= '7'; i++)
                value = value * 8 + *reader->at++ - '0';
            uint8_t byte = (uint8_t)value;
            CFStringRef one = CFStringCreateWithBytes(NULL, &byte, 1, kCFStringEncodingNextStepLatin, false);
            value = one ? CFStringGetCharacterAtIndex(one, 0) : 0xFFFD;
            if (one)
                CFRelease(one);
        } else if (c == 'U') {
            for (int i = 0; i < 4 && reader->at < reader->end; i++) {
                uint8_t d = *reader->at;
                int digit = d >= '0' && d <= '9' ? d - '0' : (d | 32) >= 'a' && (d | 32) <= 'f' ? (d | 32) - 'a' + 10 : -1;
                if (digit < 0)
                    break;
                value = value * 16 + (uint32_t)digit;
                reader->at++;
            }
        } else {
            static const char names[] = "abfnrtv", values[] = "\a\b\f\n\r\t\v";
            const char *name = c ? strchr(names, c) : NULL;
            if (c >= 0x80) { /* a longer character is itself */
                from = reader->at - 1;
                continue;
            }
            value = name ? (uint32_t)values[name - names] : c;
        }
        *TqUnitsRoom(&text, 1) = (UniChar)value; /* half of a pair may be alone here */
        text.length++;
        from = reader->at;
    }
    CFStringRef string = TqStringCreateText(NULL, &text);
    if (!(reader->options & kCFPropertyListMutableContainersAndLeaves))
        return (id)string;
    id copy = [(NSString *)string mutableCopy];
    CFRelease(string);
    return copy;
}
static id read_old_string(TqListReader *reader) {
    if (*reader->at == '"' || *reader->at == '\'')
        return read_quoted(reader);
    const uint8_t *from = reader->at;
    while (reader->at < reader->end && is_plain(*reader->at))
        reader->at++;
    if (reader->at == from)
        return FAIL("an unexpected character 0x%02X", *from);
    return TqListString(reader, from, reader->at - from, kCFStringEncodingUTF8);
}

static id read_old(TqListReader *reader);

/* Up to the brace, or to the end of a strings file. */
static id read_pairs(TqListReader *reader, bool braces) {
    NSMutableDictionary *dictionary = [[NSMutableDictionary alloc] init];
    while (skip_blank(reader) && *reader->at != '}') {
        id key = read_old_string(reader), value = nil;
        if (key && !skip_blank(reader)) {
            (void)FAIL("no semicolon");
        } else if (key && *reader->at == ';') {
            value = [key retain];
        } else if (key && *reader->at == '=') {
            reader->at++;
            value = skip_blank(reader) ? read_old(reader) : FAIL("a key without a value");
        } else if (key) {
            (void)FAIL("neither = nor a semicolon after a key");
        }
        if (value && (!skip_blank(reader) || *reader->at != ';')) {
            [value release];
            value = FAIL("no semicolon");
        }
        reader->at += value != nil;
        if (value)
            [dictionary setObject:value forKey:key];
        [key release];
        [value release];
        if (!value)
            break;
    }
    if (!*reader->failure && (reader->at < reader->end) != braces)
        (void)FAIL("braces that are not in pairs");
    if (!*reader->failure)
        return TqListDictionary(reader, dictionary);
    [dictionary release];
    return nil;
}
static id read_old_array(TqListReader *reader) {
    NSMutableArray *array = [[NSMutableArray alloc] init];
    while (skip_blank(reader) && *reader->at != ')') {
        id value = read_old(reader);
        if (!value)
            break;
        [array addObject:value];
        [value release];
        if (!skip_blank(reader) || *reader->at != ',')
            break;
        reader->at++;
    }
    if (!*reader->failure && skip_blank(reader) && *reader->at == ')')
        return TqListArray(reader, array);
    [array release];
    return FAIL("no comma, or no end of an array");
}
static id read_old_data(TqListReader *reader) {
    NSMutableData *data = [NSMutableData data];
    int high = -1;
    for (reader->at++; reader->at < reader->end; reader->at++) {
        uint8_t c = *reader->at;
        if (c == '>' && high < 0) {
            reader->at++;
            return TqListData(reader, [data bytes], (CFIndex)[data length]);
        }
        if (is_space(c) && high < 0)
            continue;
        int digit = c >= '0' && c <= '9' ? c - '0' : (c | 32) >= 'a' && (c | 32) <= 'f' ? (c | 32) - 'a' + 10 : -1;
        if (digit < 0)
            break;
        if (high >= 0) {
            uint8_t byte = (uint8_t)(high << 4 | digit);
            [data appendBytes:&byte length:1];
        }
        high = high < 0 ? digit : -1;
    }
    return FAIL("data that is not in hexadecimal digits");
}
static id read_old(TqListReader *reader) {
    if (++reader->depth > TqDeepest)
        return FAIL("containers in more than %d others", TqDeepest);
    id value;
    switch (*reader->at) {
    case '{':
    case '(': {
        bool pairs = *reader->at++ == '{';
        value = pairs ? read_pairs(reader, true) : read_old_array(reader);
        reader->at += value != nil;
        break;
    }
    case '<': value = read_old_data(reader); break;
    default: value = read_old_string(reader);
    }
    reader->depth--;
    return value;
}

id TqListReadOld(TqListReader *reader) {
    if (!skip_blank(reader))
        return TqListDictionary(reader, [[NSMutableDictionary alloc] init]);
    const uint8_t *start = reader->at;
    id value = read_old(reader);
    if (!value || !skip_blank(reader))
        return value;
    bool strings = [value isKindOfClass:[NSString class]] && (*reader->at == '=' || *reader->at == ';');
    [value release];
    if (!strings)
        return FAIL("something after the end of the list");
    reader->at = start;
    return read_pairs(reader, false);
}

/* ---- Which form */

/* The text in UTF-8, with nothing before it. */
static NSData *in_utf8(NSData *data) {
    const uint8_t *bytes = [data bytes];
    NSUInteger length = [data length];
    CFStringEncoding encoding = kCFStringEncodingUTF8;
    if (length >= 3 && !memcmp(bytes, "\xEF\xBB\xBF", 3))
        return [data subdataWithRange:NSMakeRange(3, length - 3)];
    if (length >= 2 && (!memcmp(bytes, "\xFF\xFE", 2) || !memcmp(bytes, "\xFE\xFF", 2))) {
        encoding = length >= 4 && bytes[0] == 0xFF && !bytes[2] && !bytes[3] ? kCFStringEncodingUTF32 : kCFStringEncodingUTF16;
    } else if (length >= 5 && !memcmp(bytes, "<?xml", 5)) {
        const uint8_t *end = memmem(bytes, length, "?>", 2), *found = end ? memmem(bytes, (size_t)(end - bytes), "encoding", 8) : NULL;
        if (!found)
            return data;
        for (found += 8; found < end && *found != '"' && *found != '\''; found++)
            ;
        const uint8_t *close = found < end ? memchr(found + 1, *found, (size_t)(end - found - 1)) : NULL;
        if (!close)
            return data;
        CFStringRef name = CFStringCreateWithBytes(NULL, found + 1, close - found - 1, kCFStringEncodingASCII, false);
        encoding = name ? CFStringConvertIANACharSetNameToEncoding(name) : kCFStringEncodingInvalidId;
        if (name)
            CFRelease(name);
        if (encoding == kCFStringEncodingInvalidId)
            return nil;
    }
    if (encoding == kCFStringEncodingUTF8)
        return data;
    CFStringRef text = CFStringCreateWithBytes(NULL, bytes, (CFIndex)length, encoding, true);
    NSData *result = text ? [(NSData *)CFStringCreateExternalRepresentation(NULL, text, kCFStringEncodingUTF8, 0) autorelease] : nil;
    if (text)
        CFRelease(text);
    return result;
}

/* Only digits and blanks before the end of the tag. */
static bool is_old_data(const TqListReader *reader) {
    for (const uint8_t *at = reader->at + 1; at < reader->end; at++) {
        if (*at == '>')
            return true;
        if (!is_space(*at) && !((*at >= '0' && *at <= '9') || ((*at | 32) >= 'a' && (*at | 32) <= 'f')))
            return false;
    }
    return false;
}

id TqListRead(NSData *data, CFOptionFlags options, CFPropertyListFormat *format, CFErrorRef *error) {
    TqListReader reader = {.options = options};
    CFPropertyListFormat form = kCFPropertyListBinaryFormat_v1_0;
    id list = nil;
    @autoreleasepool {
        NSUInteger length = [data length];
        if (!length) {
            TqListFail(&reader, "There is no data.");
        } else if (length >= 7 && !memcmp([data bytes], "bplist0", 7)) {
            reader.bytes = reader.at = [data bytes];
            reader.end = reader.bytes + length;
            list = TqListReadBinary(&reader);
            if (list && *reader.failure) {
                [list release];
                list = nil;
            }
        }
        if (length && !list) {
            reader = (TqListReader){.options = options}; /* a damaged binary list may be text that begins like one */
            NSData *text = in_utf8(data);
            reader.bytes = reader.at = [text bytes];
            reader.end = reader.bytes + [text length];
            while (reader.at < reader.end && is_space(*reader.at))
                reader.at++;
            bool xml = reader.at < reader.end && *reader.at == '<' && !is_old_data(&reader);
            form = xml ? kCFPropertyListXMLFormat_v1_0 : kCFPropertyListOpenStepFormat;
            list = !text ? TqListFail(&reader, "The text is in another encoding than it says.") : xml ? TqListReadXML(&reader) : TqListReadOld(&reader);
        }
        if (!list)
            TqListFail(&reader, "The list is damaged.");
    }
    if (list && *reader.failure) {
        [list release];
        list = nil;
    }
    if (list && format)
        *format = form;
    if (!list && error)
        *error = (CFErrorRef)[[NSError alloc] initWithDomain:NSCocoaErrorDomain code:kCFPropertyListReadCorruptError
                                                    userInfo:@{NSDebugDescriptionErrorKey : [NSString stringWithUTF8String:reader.failure]}];
    return list;
}
