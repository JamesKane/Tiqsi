/* SPDX-License-Identifier: BSD-2-Clause */
/* JSON, read and written as UTF-8 (docs/designs/storage.md §9). */
#import <Foundation/Foundation.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "TqInternal.h"

enum { Deepest = 512 };

/* ---- Reading */

typedef struct {
    const char *bytes;
    size_t length, place;
    int depth;
    NSJSONReadingOptions options;
    bool new_syntax; /* JSON5 */
    const char *fault;
    size_t fault_at;
} Reader;

static int at(const Reader *reader) { return reader->place < reader->length ? (unsigned char)reader->bytes[reader->place] : -1; }
static int after(const Reader *reader, size_t by) { return reader->place + by < reader->length ? (unsigned char)reader->bytes[reader->place + by] : -1; }
static id fail(Reader *reader, const char *fault, size_t place) {
    if (!reader->fault)
        reader->fault = fault, reader->fault_at = place;
    return nil;
}
static id fail_here(Reader *reader, const char *fault) { return fail(reader, at(reader) < 0 ? "Unexpected end of file" : fault, reader->place); }

static void skip(Reader *reader) {
    for (;;) {
        int c = at(reader);
        if (c == ' ' || c == '\t' || c == '\n' || c == '\r' || (reader->new_syntax && (c == '\v' || c == '\f')))
            reader->place++;
        else if (reader->new_syntax && c == 0xC2 && after(reader, 1) == 0xA0)
            reader->place += 2;
        else if (reader->new_syntax && c == '/' && after(reader, 1) == '/')
            while (at(reader) >= 0 && at(reader) != '\n' && at(reader) != '\r')
                reader->place++;
        else if (reader->new_syntax && c == '/' && after(reader, 1) == '*') {
            size_t from = reader->place;
            for (reader->place += 2; !(at(reader) == '*' && after(reader, 1) == '/'); reader->place++)
                if (at(reader) < 0) {
                    fail(reader, "Unterminated comment", from);
                    return;
                }
            reader->place += 2;
        } else
            return;
    }
}

static int hex_digit(int c) { return c >= '0' && c <= '9' ? c - '0' : (c | 32) >= 'a' && (c | 32) <= 'f' ? (c | 32) - 'a' + 10 : -1; }
/* So many digits at the place, or -1. */
static long hex_digits(const Reader *reader, size_t from, int count) {
    long value = 0;
    for (int i = 0; i < count; i++) {
        int digit = from + (size_t)i < reader->length ? hex_digit((unsigned char)reader->bytes[from + (size_t)i]) : -1;
        if (digit < 0)
            return -1;
        value = value * 16 + digit;
    }
    return value;
}
static size_t put_utf8(char *to, unsigned long c) {
    if (c < 0x80)
        return to[0] = (char)c, 1;
    if (c < 0x800)
        return to[0] = (char)(0xC0 | c >> 6), to[1] = (char)(0x80 | (c & 63)), 2;
    if (c < 0x10000)
        return to[0] = (char)(0xE0 | c >> 12), to[1] = (char)(0x80 | (c >> 6 & 63)), to[2] = (char)(0x80 | (c & 63)), 3;
    return to[0] = (char)(0xF0 | c >> 18), to[1] = (char)(0x80 | (c >> 12 & 63)), to[2] = (char)(0x80 | (c >> 6 & 63)), to[3] = (char)(0x80 | (c & 63)), 4;
}

/* Strings are never mutable: NSJSONReadingMutableLeaves does nothing on a Mac either. */
static NSString *make_string(Reader *reader, const char *bytes, size_t length, size_t from) {
    NSString *made = [[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding];
    return made ? made : fail(reader, "Unable to convert data to string", from);
}

/* Retained, as all that these answer. */
static NSString *read_string(Reader *reader) {
    size_t from = reader->place++;
    char quote = reader->bytes[from];
    size_t end = reader->place;
    bool plain = true;
    for (;; end++) { /* a string without escapes is taken as it is */
        int c = end < reader->length ? (unsigned char)reader->bytes[end] : -1;
        if (c < 0)
            return fail(reader, "Unterminated string", from);
        if (c == quote)
            break;
        if (c == '\\') {
            plain = false;
            end++;
        } else if (c < 0x20)
            return fail(reader, "Unescaped control character", end);
    }
    if (plain) {
        NSString *made = make_string(reader, reader->bytes + from + 1, end - from - 1, from);
        reader->place = end + 1;
        return made;
    }
    char *text = malloc(end - from + 4), *to = text; /* no escape is shorter than what it stands for */
    while (reader->place < end) {
        char c = reader->bytes[reader->place++];
        if (c != '\\') {
            *to++ = c;
            continue;
        }
        size_t escape = reader->place - 1;
        c = reader->bytes[reader->place++];
        static const char names[] = "bfnrt", values[] = "\b\f\n\r\t";
        const char *known = c ? strchr(names, c) : NULL;
        const char *fault = NULL;
        if (known)
            *to++ = values[known - names];
        else if (c == '"' || c == '\\' || c == '/' || (reader->new_syntax && c == '\''))
            *to++ = c;
        else if (c == 'u') {
            long first = hex_digits(reader, reader->place, 4);
            reader->place += 4;
            if (first < 0) {
                fault = "Unterminated string";
                escape = from;
            } else if (first >= 0xDC00 && first <= 0xDFFF)
                fault = "Unable to convert hex escape sequence (no high character) to UTF8-encoded character.";
            else if (first >= 0xD800 && first <= 0xDBFF) {
                long second = at(reader) == '\\' && after(reader, 1) == 'u' ? hex_digits(reader, reader->place + 2, 4) : -1;
                if (second < 0)
                    fault = "Unexpected end of file during string parse (expected low-surrogate code point but did not find one).";
                else if (second < 0xDC00 || second > 0xDFFF)
                    fault = "Unable to convert unicode escape sequence (no low-surrogate code point) to UTF8-encoded character.";
                else {
                    to += put_utf8(to, 0x10000 + ((unsigned long)(first - 0xD800) << 10) + (unsigned long)(second - 0xDC00));
                    reader->place += 6;
                }
            } else
                to += put_utf8(to, (unsigned long)first);
        } else if (reader->new_syntax && c == 'x' && hex_digits(reader, reader->place, 2) >= 0) {
            to += put_utf8(to, (unsigned long)hex_digits(reader, reader->place, 2));
            reader->place += 2;
        } else if (reader->new_syntax && c == '0' && !(at(reader) >= '0' && at(reader) <= '9'))
            *to++ = 0;
        else if (reader->new_syntax && (c == '\n' || c == '\r'))
            *to++ = c; /* the end of the line stays, as on a Mac */
        else
            fault = "Invalid escape sequence";
        if (fault) {
            free(text);
            return fail(reader, fault, escape);
        }
    }
    NSString *made = make_string(reader, text, (size_t)(to - text), from);
    free(text);
    reader->place = end + 1;
    return made;
}

static bool word(Reader *reader, const char *text) {
    size_t length = strlen(text);
    if (reader->length - reader->place < length || memcmp(reader->bytes + reader->place, text, length))
        return false;
    reader->place += length;
    return true;
}
static bool is_digit(int c) { return c >= '0' && c <= '9'; }

static id read_number(Reader *reader) {
    size_t from = reader->place;
    bool negative = at(reader) == '-';
    if (negative || (reader->new_syntax && at(reader) == '+'))
        reader->place++;
    if (reader->new_syntax) {
        if (word(reader, "Infinity"))
            return [[NSNumber alloc] initWithDouble:negative ? -INFINITY : INFINITY];
        if (word(reader, "NaN"))
            return [[NSNumber alloc] initWithDouble:NAN];
        if (at(reader) == '0' && (after(reader, 1) | 32) == 'x' && hex_digit(after(reader, 2)) >= 0) {
            unsigned long long value = 0;
            for (reader->place += 2; hex_digit(at(reader)) >= 0; reader->place++) {
                if (value >> 60)
                    return fail(reader, "Number is too large", from);
                value = value << 4 | (unsigned)hex_digit(at(reader));
            }
            return negative ? [[NSNumber alloc] initWithLongLong:(long long)(0 - value)]
                   : value > INT64_MAX ? [[NSNumber alloc] initWithUnsignedLongLong:value]
                                       : [[NSNumber alloc] initWithLongLong:(long long)value];
        }
    }
    bool real = false, large = false;
    unsigned long long value = 0;
    size_t digits = reader->place;
    for (; is_digit(at(reader)); reader->place++) {
        unsigned digit = (unsigned)at(reader) - '0';
        if (value > (UINT64_MAX - digit) / 10)
            large = true;
        value = value * 10 + digit;
    }
    size_t count = reader->place - digits;
    if (!count && !(reader->new_syntax && at(reader) == '.' && is_digit(after(reader, 1))))
        return fail(reader, "Number with minus sign but no digits", reader->place);
    if (count > 1 && reader->bytes[digits] == '0')
        return fail(reader, "Number with leading zero", digits + 1);
    if (at(reader) == '.') {
        reader->place++;
        if (is_digit(at(reader)))
            real = true;
        else if (!reader->new_syntax)
            return fail(reader, "Number with decimal point but no additional digits", reader->place);
        while (is_digit(at(reader)))
            reader->place++;
    }
    if ((at(reader) | 32) == 'e' && at(reader) >= 0) {
        reader->place++;
        if (at(reader) == '-' || at(reader) == '+')
            reader->place++;
        if (!is_digit(at(reader)))
            return fail(reader, "Number with 'e' but no additional digits", reader->place);
        while (is_digit(at(reader)))
            reader->place++;
        real = true;
    }
    if (!real && !large && (!negative || value <= (unsigned long long)INT64_MAX + 1))
        return negative || value <= INT64_MAX ? [[NSNumber alloc] initWithLongLong:negative ? (long long)(0 - value) : (long long)value]
                                              : [[NSNumber alloc] initWithUnsignedLongLong:value];
    char small[64], *text = reader->place - from < sizeof small ? small : malloc(reader->place - from + 1);
    memcpy(text, reader->bytes + from, reader->place - from);
    text[reader->place - from] = 0;
    double result = TqRealFrom(text);
    if (text != small)
        free(text);
    return isfinite(result) ? [[NSNumber alloc] initWithDouble:result] : fail(reader, "Number wound up as NaN", from);
}

static id read_value(Reader *reader);

static id read_array(Reader *reader) {
    NSMutableArray *list = [[NSMutableArray alloc] init];
    reader->place++;
    for (;;) {
        skip(reader);
        if (at(reader) == ']')
            break;
        id value = read_value(reader);
        if (!value)
            goto fault;
        [list addObject:value];
        [value release];
        skip(reader);
        if (at(reader) == ',')
            reader->place++;
        else if (at(reader) != ']') {
            fail_here(reader, "Badly formed array");
            goto fault;
        }
    }
    reader->place++;
    if (reader->options & NSJSONReadingMutableContainers)
        return list;
    NSArray *fixed = [list copy];
    [list release];
    return fixed;
fault:
    [list release];
    return nil;
}

/* A name without quotes, as JSON5 has them. */
static NSString *read_name(Reader *reader) {
    size_t from = reader->place;
    for (int c; (c = at(reader)) >= 0 && (c == '$' || c == '_' || c >= 0x80 || (c | 32) >= 'a') && ((c | 32) <= 'z' || c >= 0x80 || c == '_');)
        for (reader->place++; is_digit(at(reader)); reader->place++)
            ;
    return reader->place > from ? make_string(reader, reader->bytes + from, reader->place - from, from) : nil;
}

/* Without braces if the text itself is the dictionary. */
static id read_dictionary(Reader *reader, bool braces) {
    NSMutableDictionary *table = [[NSMutableDictionary alloc] init];
    reader->place += braces;
    for (;;) {
        skip(reader);
        if (at(reader) == (braces ? '}' : -1))
            break;
        size_t from = reader->place;
        NSString *key = at(reader) == '"' || (reader->new_syntax && at(reader) == '\'') ? read_string(reader) : reader->new_syntax ? read_name(reader) : nil;
        if (!key) {
            fail(reader, at(reader) < 0 ? "Unexpected end of file" : "No string key for value in object", from);
            goto fault;
        }
        skip(reader);
        id value = nil;
        if (at(reader) == ':') {
            reader->place++;
            skip(reader);
            value = read_value(reader);
        } else
            fail_here(reader, "No value for key in object");
        if (value && ![table objectForKey:key]) /* of two the first counts */
            [table setObject:value forKey:key];
        [key release];
        [value release];
        if (!value)
            goto fault;
        skip(reader);
        if (at(reader) == ',')
            reader->place++;
        else if (at(reader) != (braces ? '}' : -1)) {
            fail_here(reader, "Badly formed object");
            goto fault;
        }
    }
    reader->place += braces;
    if (reader->options & NSJSONReadingMutableContainers)
        return table;
    NSDictionary *fixed = [table copy];
    [table release];
    return fixed;
fault:
    [table release];
    return nil;
}

static id read_value(Reader *reader) {
    int c = at(reader);
    size_t from = reader->place;
    if (reader->fault)
        return nil;
    if (c == '[' || c == '{') {
        if (reader->depth > Deepest)
            return fail(reader, "Too many nested arrays or dictionaries", from);
        reader->depth++;
        id value = c == '[' ? read_array(reader) : read_dictionary(reader, true);
        reader->depth--;
        return value;
    }
    if (c == '"' || (reader->new_syntax && c == '\''))
        return read_string(reader);
    if (c == '-' || is_digit(c) || (reader->new_syntax && (c == '+' || c == '.' || c == 'I' || c == 'N')))
        return read_number(reader);
    if (c == 't')
        return word(reader, "true") ? (id)kCFBooleanTrue : fail(reader, "Something looked like a 'true' but wasn't", from);
    if (c == 'f')
        return word(reader, "false") ? (id)kCFBooleanFalse : fail(reader, "Something looked like a 'false' but wasn't", from);
    if (c == 'n')
        return word(reader, "null") ? [NSNull null] : fail(reader, "Something looked like a 'null' but wasn't", from);
    return fail_here(reader, "Invalid value");
}

/* UTF-8, as the text is or made from it: by its mark, or by where the zeros are in its first four bytes, of which two are ASCII. */
static NSData *in_utf8(NSData *data) {
    const unsigned char *b = [data bytes];
    NSUInteger length = [data length], mark = 0;
    NSStringEncoding encoding = NSUTF8StringEncoding;
    if (length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF)
        mark = 3;
    else if (length >= 4 && b[0] == 0xFF && b[1] == 0xFE && !b[2] && !b[3])
        encoding = NSUTF32LittleEndianStringEncoding, mark = 4;
    else if (length >= 4 && !b[0] && !b[1] && b[2] == 0xFE && b[3] == 0xFF)
        encoding = NSUTF32BigEndianStringEncoding, mark = 4;
    else if (length >= 2 && b[0] == 0xFF && b[1] == 0xFE)
        encoding = NSUTF16LittleEndianStringEncoding, mark = 2;
    else if (length >= 2 && b[0] == 0xFE && b[1] == 0xFF)
        encoding = NSUTF16BigEndianStringEncoding, mark = 2;
    else if (length >= 4 && b[0] && !b[1] && !b[2] && !b[3])
        encoding = NSUTF32LittleEndianStringEncoding;
    else if (length >= 4 && !b[0] && !b[1] && !b[2] && b[3])
        encoding = NSUTF32BigEndianStringEncoding;
    else if (length >= 2 && b[0] && !b[1])
        encoding = NSUTF16LittleEndianStringEncoding;
    else if (length >= 2 && !b[0] && b[1])
        encoding = NSUTF16BigEndianStringEncoding;
    if (encoding == NSUTF8StringEncoding)
        return mark ? [data subdataWithRange:NSMakeRange(mark, length - mark)] : data;
    NSString *text = [[[NSString alloc] initWithBytes:b + mark length:length - mark encoding:encoding] autorelease];
    return [text dataUsingEncoding:NSUTF8StringEncoding];
}

static NSError *cocoa_error(NSInteger code, NSString *what, id index) {
    NSMutableDictionary *info = [NSMutableDictionary dictionaryWithObject:what forKey:NSDebugDescriptionErrorKey];
    if (index)
        [info setObject:index forKey:@"NSJSONSerializationErrorIndex"];
    return [NSError errorWithDomain:NSCocoaErrorDomain code:code userInfo:info];
}

@implementation NSJSONSerialization

+ (id)JSONObjectWithData:(NSData *)data options:(NSJSONReadingOptions)options error:(NSError **)error {
    if (!data)
        TqRaise(TqInvalidArgument, "data parameter is nil");
    data = in_utf8(data);
    if (![data length]) {
        if (error)
            *error = cocoa_error(NSPropertyListReadCorruptError, @"Unable to parse empty data.", nil);
        return nil;
    }
    Reader reader = {.bytes = [data bytes], .length = [data length], .options = options, .new_syntax = options & NSJSONReadingJSON5Allowed};
    skip(&reader);
    int first = at(&reader);
    id value = nil;
    if (first < 0 && !reader.fault && !(options & NSJSONReadingTopLevelDictionaryAssumed))
        fail(&reader, "JSON text did not have any content", reader.place);
    else if (options & NSJSONReadingTopLevelDictionaryAssumed && first != '{')
        value = read_dictionary(&reader, false);
    else if (first != '[' && first != '{' && !(options & NSJSONReadingFragmentsAllowed))
        fail(&reader, "JSON text did not start with array or object and option to allow fragments not set.", reader.place);
    else
        value = read_value(&reader);
    if (value) {
        skip(&reader);
        if (at(&reader) >= 0 || reader.fault) {
            fail(&reader, "Garbage at end", reader.place);
            [value release];
            value = nil;
        }
    }
    if (value)
        return [value autorelease];
    if (error) {
        size_t line = 1, start = 0;
        for (size_t i = 0; i < reader.fault_at && i < reader.length; i++)
            if (reader.bytes[i] == '\n')
                line++, start = i + 1;
        *error = cocoa_error(NSPropertyListReadCorruptError,
                             [NSString stringWithFormat:@"%s around line %zu, column %zu.", reader.fault, line, reader.fault_at - start],
                             [NSNumber numberWithUnsignedInteger:reader.fault_at]);
    }
    return nil;
}

+ (id)JSONObjectWithStream:(NSInputStream *)stream options:(NSJSONReadingOptions)options error:(NSError **)error {
    if ([stream streamStatus] == NSStreamStatusNotOpen || [stream streamStatus] == NSStreamStatusClosed)
        TqRaise(TqInvalidArgument, "*** +[NSJSONSerialization JSONObjectWithStream:options:error:]: stream is not open for reading");
    NSMutableData *data = [NSMutableData data];
    uint8_t bytes[4096];
    for (;;) {
        NSInteger count = [stream read:bytes maxLength:sizeof bytes];
        if (count < 0) {
            if (error)
                *error = [stream streamError];
            return nil;
        }
        if (!count)
            break;
        [data appendBytes:bytes length:(NSUInteger)count];
    }
    return [self JSONObjectWithData:data options:options error:error];
}

/* ---- Writing */

typedef struct {
    NSMutableData *data;
    NSJSONWritingOptions options;
    NSUInteger depth;
    bool broken; /* a string that UTF-8 has not */
} Writer;

static void put(Writer *writer, const char *text) { [writer->data appendBytes:text length:strlen(text)]; }
static void new_line(Writer *writer) {
    if (writer->options & NSJSONWritingPrettyPrinted) {
        put(writer, "\n");
        for (NSUInteger i = 0; i < writer->depth; i++)
            put(writer, "  ");
    }
}
static void write_string(Writer *writer, NSString *string) {
    NSData *data = [string dataUsingEncoding:NSUTF8StringEncoding];
    if (!data) {
        writer->broken = true;
        return;
    }
    const char *bytes = [data bytes];
    NSUInteger length = [data length], plain = 0;
    put(writer, "\"");
    for (NSUInteger i = 0; i < length; i++) {
        unsigned char c = (unsigned char)bytes[i];
        char escape[8];
        static const char names[] = "btn\0fr";
        if (c == '"' || c == '\\' || (c == '/' && !(writer->options & NSJSONWritingWithoutEscapingSlashes)))
            snprintf(escape, sizeof escape, "\\%c", c);
        else if (c >= 8 && c <= 13 && c != 11)
            snprintf(escape, sizeof escape, "\\%c", names[c - 8]);
        else if (c < 0x20)
            snprintf(escape, sizeof escape, "\\u%04x", c);
        else
            continue;
        [writer->data appendBytes:bytes + plain length:i - plain];
        put(writer, escape);
        plain = i + 1;
    }
    [writer->data appendBytes:bytes + plain length:length - plain];
    put(writer, "\"");
}
static void write_number(Writer *writer, NSNumber *number) {
    char text[64], type = *[number objCType];
    if (CFGetTypeID((CFTypeRef)number) == CFBooleanGetTypeID()) {
        put(writer, [number boolValue] ? "true" : "false");
        return;
    }
    if (type == 'd' || type == 'f') {
        double value = [number doubleValue];
        if (isnan(value) || isinf(value))
            TqRaise(TqInvalidArgument, "Invalid number value (%s) in JSON write", isnan(value) ? "NaN" : "infinite");
        snprintf(text, sizeof text, "%.17g", value);
        for (char *c = text; *c; c++)
            if (*c == ',') /* the C library's locale has nothing to say here */
                *c = '.';
    } else if (type == 'Q' || type == 'L')
        snprintf(text, sizeof text, "%llu", [number unsignedLongLongValue]);
    else
        snprintf(text, sizeof text, "%lld", [number longLongValue]);
    put(writer, text);
}
static NSInteger by_name(id a, id b, void *locale) {
    return [a compare:b options:NSCaseInsensitiveSearch | NSNumericSearch | NSWidthInsensitiveSearch | NSForcedOrderingSearch
                range:NSMakeRange(0, [a length])
               locale:locale];
}
static void write_value(Writer *writer, id value) {
    if (writer->depth > Deepest)
        TqRaise(TqInvalidArgument, "Too many nested arrays or dictionaries in JSON write");
    if ([value isKindOfClass:[NSString class]])
        write_string(writer, value);
    else if ([value isKindOfClass:[NSNumber class]])
        write_number(writer, value);
    else if (value == [NSNull null])
        put(writer, "null");
    else if ([value isKindOfClass:[NSArray class]] || [value isKindOfClass:[NSDictionary class]]) {
        bool table = [value isKindOfClass:[NSDictionary class]], first = true;
        put(writer, table ? "{" : "[");
        writer->depth++;
        id each_of = value;
        if (table) {
            each_of = [value allKeys];
            for (id key in each_of)
                if (![key isKindOfClass:[NSString class]])
                    TqRaise(TqInvalidArgument, "Invalid (non-string) key in JSON dictionary");
            if (writer->options & NSJSONWritingSortedKeys)
                each_of = [each_of sortedArrayUsingFunction:by_name context:[NSLocale systemLocale]];
        }
        for (id each in each_of) {
            if (!first)
                put(writer, ",");
            first = false;
            new_line(writer);
            if (table) {
                write_string(writer, each);
                put(writer, writer->options & NSJSONWritingPrettyPrinted ? " : " : ":");
            }
            write_value(writer, table ? [value objectForKey:each] : each);
        }
        if (first && writer->options & NSJSONWritingPrettyPrinted)
            put(writer, "\n"); /* an empty one has an empty line */
        writer->depth--;
        new_line(writer);
        put(writer, table ? "}" : "]");
    } else
        TqRaise(TqInvalidArgument, "Invalid type in JSON write (%s)", object_getClassName(value));
}

+ (NSData *)dataWithJSONObject:(id)object options:(NSJSONWritingOptions)options error:(NSError **)error {
    if (!object)
        TqRaise(TqInvalidArgument, "*** +[NSJSONSerialization dataWithJSONObject:options:error:]: value parameter is nil");
    if (!(options & NSJSONWritingFragmentsAllowed) && ![object isKindOfClass:[NSArray class]] && ![object isKindOfClass:[NSDictionary class]])
        TqRaise(TqInvalidArgument, "*** +[NSJSONSerialization dataWithJSONObject:options:error:]: Invalid top-level type in JSON write");
    Writer writer = {.data = [NSMutableData data], .options = options};
    write_value(&writer, object);
    if (!writer.broken)
        return writer.data;
    if (error)
        *error = cocoa_error(NSPropertyListWriteInvalidError, @"A string failed to convert to UTF8", nil);
    return nil;
}
+ (NSInteger)writeJSONObject:(id)object toStream:(NSOutputStream *)stream options:(NSJSONWritingOptions)options error:(NSError **)error {
    if ([stream streamStatus] == NSStreamStatusNotOpen || [stream streamStatus] == NSStreamStatusClosed)
        TqRaise(TqInvalidArgument, "*** +[NSJSONSerialization writeJSONObject:toStream:options:error:]: stream is not open for writing");
    NSData *data = [self dataWithJSONObject:object options:options error:error];
    const uint8_t *bytes = [data bytes];
    for (NSUInteger done = 0; done < [data length];) {
        NSInteger count = [stream write:bytes + done maxLength:[data length] - done];
        if (count <= 0) {
            if (error)
                *error = [stream streamError];
            return 0;
        }
        done += (NSUInteger)count;
    }
    return (NSInteger)[data length];
}

static bool is_valid(id value, int depth) {
    if (depth > Deepest)
        return false;
    if ([value isKindOfClass:[NSString class]])
        return [value canBeConvertedToEncoding:NSUTF8StringEncoding];
    if (value == [NSNull null])
        return true;
    if ([value isKindOfClass:[NSNumber class]])
        return isfinite([value doubleValue]);
    if ([value isKindOfClass:[NSArray class]]) {
        for (id each in value)
            if (!is_valid(each, depth + 1))
                return false;
        return true;
    }
    if (![value isKindOfClass:[NSDictionary class]])
        return false;
    for (id key in value)
        if (![key isKindOfClass:[NSString class]] || !is_valid([value objectForKey:key], depth + 1))
            return false;
    return true;
}
+ (BOOL)isValidJSONObject:(id)object {
    return ([object isKindOfClass:[NSArray class]] || [object isKindOfClass:[NSDictionary class]]) && is_valid(object, 0);
}

@end
