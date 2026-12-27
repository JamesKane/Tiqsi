/* SPDX-License-Identifier: BSD-2-Clause */
/* The one format engine (docs/lld/format-strings.md). */
#import <Foundation/NSString.h>

#include <ctype.h>
#include <locale.h>
#include <stdio.h>
#include <stdlib.h>
#if defined(__APPLE__) || defined(__FreeBSD__)
#include <xlocale.h>
#endif

#import <Foundation/NSArray.h>
#import <Foundation/NSDictionary.h>
#import <Foundation/NSLocale.h>
#import <Foundation/NSSet.h>
#import <Foundation/NSValue.h>
#include <objc/runtime.h>

#include "TqFormatData.h"
#include "TqLocale.h"

enum { Left = 1, Plus = 2, Space = 4, Alternate = 8, Zero = 16 };
enum { InPlace = 16, MostArguments = 1024 };
enum { Variable = 'V' }; /* %#@name@, with rules */

typedef enum { None, Int, Long, LongDouble, Double, Pointer } Kind;

typedef struct {
    CFIndex start, length;           /* the text before it */
    char conversion;                 /* 0 at the end of the format */
    char size;                       /* 'H' for hh, 'h', 'l' for all of 64 bits, 'L' or 0 */
    uint8_t flags;
    int argument, width_argument, precision_argument; /* from 0, -1 for none */
    int width, precision;            /* -1 for none */
    CFIndex name, name_length;       /* of the variable, for a conversion Variable */
} Piece;

typedef union {
    long long integer;
    double real;
    long double long_real;
    const void *pointer;
} Argument;

typedef struct {
    Piece *pieces, inside[InPlace];
    int count, capacity;
    Kind kinds_inside[InPlace], *kinds;
    Argument arguments_inside[InPlace], *arguments;
    int argument_count;
    bool has_variables; /* names that were left as text */
} Format;

static void end_format(Format *format) {
    if (format->pieces != format->inside)
        free(format->pieces);
    if (format->kinds != format->kinds_inside)
        free(format->kinds);
    if (format->arguments != format->arguments_inside)
        free(format->arguments);
}

static void add_piece(Format *format, const Piece *piece) {
    if (format->count == format->capacity) {
        bool inside = format->pieces == format->inside;
        Piece *moved = realloc(inside ? NULL : format->pieces, (size_t)format->capacity * 2 * sizeof *moved);
        if (!moved)
            TqFail("no memory for a format");
        if (inside)
            memcpy(moved, format->inside, sizeof format->inside);
        format->pieces = moved;
        format->capacity *= 2;
    }
    format->pieces[format->count++] = *piece;
}

/* The decimal number at *index, or -1. */
static int number(TqReader *reader, CFIndex *index) {
    int value = -1;
    for (; *index < reader->length; ++*index) {
        UniChar c = TqRead(reader, *index);
        if (c < '0' || c > '9')
            break;
        value = value < 0 ? c - '0' : value > 100000000 ? value : value * 10 + (c - '0');
    }
    return value;
}

/* The argument that a * takes: *12$, or the next. */
static int star(TqReader *reader, CFIndex *index, int *next) {
    CFIndex after = ++*index;
    int named = number(reader, &after);
    if (named > 0 && after < reader->length && TqRead(reader, after) == '$') {
        *index = after + 1;
        return named - 1;
    }
    return (*next)++;
}

/* Reads the conversion after a per cent sign. False if it is none; index is then unchanged. */
static bool read_conversion(TqReader *reader, CFIndex *place, int *next, Piece *piece) {
    CFIndex index = *place;
    int taken = *next;
#define NOW (index < reader->length ? TqRead(reader, index) : 0)
    piece->argument = piece->width_argument = piece->precision_argument = piece->width = piece->precision = -1;
    piece->flags = 0;
    piece->size = 0;
    int named = -1;
    CFIndex after = index;
    int first = number(reader, &after);
    if (first > 0 && after < reader->length && TqRead(reader, after) == '$') {
        named = first - 1;
        index = after + 1;
    }
    for (;; index++) {
        UniChar c = NOW;
        int flag = c == '-' ? Left : c == '+' ? Plus : c == ' ' ? Space : c == '#' ? Alternate : c == '0' ? Zero : 0;
        if (!flag)
            break;
        piece->flags |= flag;
    }
    if (NOW == '*')
        piece->width_argument = star(reader, &index, &taken);
    else
        piece->width = number(reader, &index);
    if (NOW == '.') {
        index++;
        if (NOW == '*') {
            piece->precision_argument = star(reader, &index, &taken);
        } else {
            piece->precision = number(reader, &index);
            if (piece->precision < 0)
                piece->precision = 0;
        }
    }
    switch (NOW) {
    case 'h': index++; piece->size = 'h'; if (NOW == 'h') { index++; piece->size = 'H'; } break;
    case 'l': index++; piece->size = 'l'; if (NOW == 'l') index++; break;
    case 'q': case 'z': case 't': case 'j': index++; piece->size = 'l'; break;
    case 'L': index++; piece->size = 'L'; break;
    }
    UniChar c = NOW;
#undef NOW
    if (c == 0 || c > 0x7F || !strchr("diuxXoDUOfFeEgGaA@sScCpn%", (char)c))
        return false;
    /* A sign with anything before it is no conversion. */
    if (c == '%' && index != *place)
        return false;
    piece->conversion = (char)c;
    if (c != '%')
        piece->argument = named >= 0 ? named : taken++;
    if (piece->argument >= MostArguments || piece->width_argument >= MostArguments
        || piece->precision_argument >= MostArguments)
        return false;
    *next = taken;
    *place = index + 1;
    return true;
}

enum { NotVariable, Known, Unknown, Unended, Wrong };
/* What is after a per cent sign, if that is #@ or 1$#@: a name of letters, digits and _, and @. *place is then moved past it, but for Wrong.
   Only one that the rules know takes an argument. */
static int read_variable(TqReader *reader, CFIndex *place, int *next, NSDictionary *rules, Piece *piece) {
    CFIndex index = *place, after = index;
    int named = number(reader, &after);
    if (named > 0 && after < reader->length && TqRead(reader, after) == '$')
        index = after + 1;
    else
        named = 0;
    if (index + 1 >= reader->length || TqRead(reader, index) != '#' || TqRead(reader, index + 1) != '@')
        return NotVariable;
    CFIndex name = index + 2, end = name;
    for (; end < reader->length; end++) {
        UniChar c = TqRead(reader, end);
        if (c > 0x7F || !(isalnum(c) || c == '_'))
            break;
    }
    if (end == reader->length) {
        *place = end;
        return Unended;
    }
    if (TqRead(reader, end) != '@')
        return Wrong;
    *place = end + 1;
    CFStringRef key = rules ? TqStringCreateRange(NULL, reader, CFRangeMake(name, end - name)) : NULL;
    bool known = key && [rules objectForKey:(id)key] != nil;
    if (key)
        CFRelease(key);
    if (!known || (named ? named : *next + 1) > MostArguments)
        return Unknown;
    piece->conversion = Variable;
    piece->argument = named ? named - 1 : (*next)++;
    piece->width_argument = piece->precision_argument = piece->width = piece->precision = -1;
    piece->name = name;
    piece->name_length = end - name;
    return Known;
}

/* The first argument without a number is next. */
static void read_format(Format *format, TqReader *reader, NSDictionary *rules, int next) {
    CFIndex start = 0;
    for (CFIndex index = 0; index < reader->length;) {
        if (TqRead(reader, index) != '%') {
            index++;
            continue;
        }
        Piece piece = {.start = start, .length = index - start};
        CFIndex after = index + 1;
        int variable = read_variable(reader, &after, &next, rules, &piece);
        if (variable == Unknown) {
            index = after; /* text */
            format->has_variables = true;
            continue;
        }
        if (variable == Known) {
            add_piece(format, &piece);
        } else if (variable == NotVariable && read_conversion(reader, &after, &next, &piece)) {
            add_piece(format, &piece);
        } else {
            /* Only the sign is left out. */
            add_piece(format, &(Piece){.start = start, .length = index - start, .conversion = '\n', .argument = -1,
                                       .width_argument = -1, .precision_argument = -1});
        }
        start = index = after;
    }
    add_piece(format, &(Piece){.start = start, .length = reader->length - start, .argument = -1, .width_argument = -1,
                               .precision_argument = -1});
}

static Kind kind_of(const Piece *piece) {
    switch (piece->conversion) {
    case 'd': case 'i': case 'u': case 'x': case 'X': case 'o':
    case 'D': case 'U': case 'O': return piece->size == 'l' ? Long : Int;
    case 'c': case 'C': return Int;
    case '@': case 's': case 'S': case 'p': case 'n': return Pointer;
    case '%': return None;
    default: return piece->size == 'L' ? LongDouble : Double;
    }
}

static void note(Format *format, int argument, Kind kind) {
    if (argument >= 0 && format->kinds[argument] == None)
        format->kinds[argument] = kind;
}

static void take(Format *format, int count, va_list arguments);
/* arguments is of the type that a va_list has as a parameter: its fetching is seen by no one else. */
static void fetch(Format *format, va_list arguments) {
    int count = 0;
    for (int i = 0; i < format->count; i++) {
        const Piece *piece = &format->pieces[i];
        int most = piece->argument > piece->width_argument ? piece->argument : piece->width_argument;
        if (piece->precision_argument > most)
            most = piece->precision_argument;
        if (most >= count)
            count = most + 1;
    }
    if (count > InPlace) {
        format->kinds = calloc((size_t)count, sizeof *format->kinds);
        format->arguments = calloc((size_t)count, sizeof *format->arguments);
        if (!format->kinds || !format->arguments)
            TqFail("no memory for %d arguments", count);
    }
    format->argument_count = count;
    for (int i = 0; i < format->count; i++) {
        const Piece *piece = &format->pieces[i];
        note(format, piece->width_argument, Int);
        note(format, piece->precision_argument, Int);
        note(format, piece->argument, kind_of(piece));
    }
    take(format, count, arguments);
}
static void take(Format *format, int count, va_list arguments) {
    for (int i = 0; i < count; i++)
        switch (format->kinds[i]) {
        case Long: format->arguments[i].integer = va_arg(arguments, long long); break;
        case Double: format->arguments[i].real = va_arg(arguments, double); break;
        case LongDouble: format->arguments[i].long_real = va_arg(arguments, long double); break;
        case Pointer: format->arguments[i].pointer = va_arg(arguments, const void *); break;
        default: format->arguments[i].integer = va_arg(arguments, int); break;
        }
}

/* ---- Writing */

static void pad(TqUnits *text, CFIndex count, UniChar with) {
    for (; count > 0; count--)
        TqUnitsPut(text, with);
}

/* A number by the C library, in the C locale (§5 there). */
static void put_number(TqUnits *text, const Piece *piece, int width, int precision, unsigned flags,
                       const Argument *argument, Kind kind, TqLocale *locale) {
    char format[24], small[512], *at = format, *result = small;
    bool real = strchr("fFeEgGaA", piece->conversion) != NULL;
    if (locale && !strchr("fFeEgGdiu", piece->conversion))
        locale = NULL;
    size_t field = 0;
    if (locale && !(flags & Zero && precision < 0 && !(flags & Left))) { /* else it is filled with zeros, before the grouping */
        field = (size_t)width;
        width = 0;
    }
    *at++ = '%';
    if (flags & Left) *at++ = '-';
    if (flags & Plus) *at++ = '+';
    if (flags & Space) *at++ = ' ';
    if (flags & Alternate) *at++ = '#';
    if (flags & Zero) *at++ = '0';
    *at++ = '*';
    if (precision >= 0) {
        *at++ = '.';
        *at++ = '*';
    }
    if (kind == LongDouble)
        *at++ = 'L';
    else if (!real) {
        *at++ = 'l';
        *at++ = 'l';
    }
    *at++ = piece->conversion;
    *at = 0;
    locale_t before = uselocale(TqCLocale());
    size_t size = sizeof small;
    int length;
    for (;;) {
#define PRINT(VALUE)                                                                                \
    (precision >= 0 ? snprintf(result, size, format, width, precision, VALUE) : snprintf(result, size, format, width, VALUE))
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wformat-nonliteral"
        length = kind == LongDouble ? PRINT(argument->long_real) : real ? PRINT(argument->real) : PRINT(argument->integer);
#pragma clang diagnostic pop
#undef PRINT
        if (length < 0 || (size_t)length < size || result != small)
            break;
        size = (size_t)length + 1;
        result = malloc(size);
        if (!result)
            TqFail("no memory for a number of %d characters", length);
    }
    uselocale(before);
    if (length > 0 && locale) {
        TqPutNumberInLocale(text, result, (size_t)length, field, flags & Left, locale);
    } else if (length > 0) {
        UniChar *units = TqUnitsRoom(text, length);
        for (int i = 0; i < length; i++)
            units[i] = (uint8_t)result[i];
        text->length += length;
    }
    if (result != small)
        free(result);
}

static void put_text(TqUnits *text, const TqUnits *part, int width, unsigned flags) {
    CFIndex space = width - part->length;
    if (!(flags & Left))
        pad(text, space, ' ');
    memcpy(TqUnitsRoom(text, part->length), part->units, (size_t)part->length * sizeof(UniChar));
    text->length += part->length;
    if (flags & Left)
        pad(text, space, ' ');
}

static void put_ascii(TqUnits *text, const char *characters) {
    while (*characters)
        TqUnitsPut(text, (uint8_t)*characters++);
}

static void put_bytes(TqUnits *text, const char *bytes, int width, int precision, unsigned flags) {
    TQ_UNITS(part);
    if (!bytes) {
        put_ascii(&part, "(null)");
    } else {
        size_t length = precision >= 0 ? strnlen(bytes, (size_t)precision) : strlen(bytes);
        CFStringRef string = TqDecode(NULL, (const uint8_t *)bytes, (CFIndex)length, CFStringGetSystemEncoding(), TqMarkIsText);
        if (string) {
            TqReader reader;
            TqReaderOpen(&reader, string);
            TqUnitsPutRange(&part, &reader, CFRangeMake(0, reader.length));
            CFRelease(string);
        }
    }
    put_text(text, &part, width, flags);
}

const char TqPlainDescriptions;

static void put_object(TqUnits *text, id object, CFTypeRef locale) {
    NSString *string = !object ? @"(null)"
        : locale != &TqPlainDescriptions && [object respondsToSelector:@selector(descriptionWithLocale:)] ? [object descriptionWithLocale:(id)locale]
        : [object description];
    if (!string)
        return;
    TqReader reader;
    TqReaderOpen(&reader, (CFStringRef)string);
    TqUnitsPutRange(text, &reader, CFRangeMake(0, reader.length));
}

static void write_piece(TqUnits *text, const Piece *piece, Format *format, CFTypeRef locale, TqLocale *in) {
    int width = piece->width, precision = piece->precision;
    unsigned flags = piece->flags;
    if (piece->width_argument >= 0)
        width = (int)format->arguments[piece->width_argument].integer;
    if (piece->precision_argument >= 0)
        precision = (int)format->arguments[piece->precision_argument].integer;
    if (piece->width_argument >= 0 && width < 0) {
        flags |= Left;
        width = width == INT_MIN ? INT_MAX : -width;
    }
    if (width < 0)
        width = 0;
    Argument none = {0}, value = piece->argument >= 0 ? format->arguments[piece->argument] : none;
    Kind kind = piece->argument >= 0 ? format->kinds[piece->argument] : None;
    Piece plain = *piece;
    switch (piece->conversion) {
    case '%': TqUnitsPut(text, '%'); return;
    case '\n': case 'n': case 0: return;
    case '@': put_object(text, kind == Pointer ? (id)value.pointer : nil, locale); return;
    case 's': /* also %ls, whose characters a Mac does not read as wide ones */
        put_bytes(text, kind == Pointer ? value.pointer : NULL, width, precision, flags);
        return;
    case 'S': {
        TQ_UNITS(part);
        const UniChar *units = kind == Pointer ? value.pointer : NULL;
        if (!units)
            put_ascii(&part, "(null)");
        else
            for (int i = 0; (precision < 0 || i < precision) && units[i]; i++)
                TqUnitsPut(&part, units[i]);
        put_text(text, &part, width, flags);
        return;
    }
    case 'c':
        value.integer = (uint8_t)value.integer;
        if (value.integer == 0 || (piece->size == 'l' && value.integer > 0x7F)) {
            /* It ends the text that the C library would write. */
            if (value.integer == 0 && !(flags & Left))
                pad(text, width - 1, ' ');
            return;
        }
        /* fall through */
    case 'C': {
        TQ_UNITS(part);
        TqUnitsPut(&part, (UniChar)value.integer);
        put_text(text, &part, width, flags);
        return;
    }
    case 'p':
        plain.conversion = 'x';
        if (!value.pointer) {
            TQ_UNITS(part);
            put_ascii(&part, "0x0");
            put_text(text, &part, width, flags);
            return;
        }
        value.integer = (long long)(uintptr_t)value.pointer;
        put_number(text, &plain, width, precision, flags | Alternate, &value, Long, in);
        return;
    case 'D': plain.conversion = 'd'; break;
    case 'U': plain.conversion = 'u'; break;
    case 'O': plain.conversion = 'o'; break;
    }
    if (strchr("fFeEgGaA", piece->conversion)) {
        if (kind == Double || kind == LongDouble) {
            put_number(text, piece, width, precision, flags, &value, kind, in);
        } else {
            value.real = 0;
            put_number(text, piece, width, precision, flags, &value, Double, in);
        }
        return;
    }
    bool is_signed = plain.conversion == 'd' || plain.conversion == 'i';
    switch (piece->size) {
    case 'H': value.integer = is_signed ? (signed char)value.integer : (long long)(unsigned char)value.integer; break;
    case 'h': value.integer = is_signed ? (short)value.integer : (long long)(unsigned short)value.integer; break;
    case 'l': break;
    default: value.integer = is_signed ? (int)value.integer : (long long)(unsigned)value.integer;
    }
    put_number(text, &plain, width, precision, flags, &value, Long, in);
}

static void begin_format(Format *format) {
    *format = (Format){.capacity = InPlace};
    format->pieces = format->inside;
    format->kinds = format->kinds_inside;
    format->arguments = format->arguments_inside;
}

/* ---- Words that follow a number (§10) */

static const char rules_key;
enum { Deepest = 16, MostParts = 1000 };

typedef struct {
    NSDictionary *rules;
    Kind *kinds;
    Argument *arguments;
    int count;
    CFTypeRef locale;
    TqLocale *in;
    const char *language;
    int parts;
} Plural;

CFStringRef TqCreatePluralFormat(CFDictionaryRef entry) {
    NSDictionary *rules = (NSDictionary *)entry;
    NSString *format = [rules objectForKey:@"NSStringLocalizedFormatKey"];
    bool good = [format isKindOfClass:[NSString class]];
    for (NSString *name in rules) {
        NSDictionary *variable = [rules objectForKey:name];
        if (variable == (id)format)
            continue;
        if (![variable isKindOfClass:[NSDictionary class]])
            good = false;
        else
            for (NSString *key in variable)
                if (![[variable objectForKey:key] isKindOfClass:[NSString class]])
                    good = false;
    }
    if (!good)
        TqRaise(TqInvalidArgument, "an entry of a .stringsdict is not a format with its variables");
    /* One string for each, since equal strings of a list may be one object. */
    TqReader reader;
    TqReaderOpen(&reader, (CFStringRef)format);
    TQ_UNITS(text);
    TqUnitsPutRange(&text, &reader, CFRangeMake(0, reader.length));
    CFStringRef made = TqStringCreateText(NULL, &text);
    objc_setAssociatedObject((id)made, &rules_key, rules, OBJC_ASSOCIATION_RETAIN);
    return made;
}

/* The variable of the piece, and the conversion of its number. nil if it has no rule or no such conversion. */
static NSDictionary *variable_of(const Plural *plural, TqReader *reader, const Piece *piece, Piece *conversion) {
    NSString *name = [(id)TqStringCreateRange(NULL, reader, CFRangeMake(piece->name, piece->name_length)) autorelease];
    NSDictionary *variable = [plural->rules objectForKey:name];
    NSString *type = [variable objectForKey:@"NSStringFormatValueTypeKey"];
    if (![type length] || ![[variable objectForKey:@"NSStringFormatSpecTypeKey"] isEqual:@"NSStringPluralRuleType"])
        return nil;
    TqReader types;
    TqReaderOpen(&types, (CFStringRef)type);
    CFIndex place = 0;
    int next = 0;
    return read_conversion(&types, &place, &next, conversion) && place == types.length && conversion->conversion != '%' ? variable : nil;
}
static void note_plural(Plural *plural, int argument, Kind kind) {
    if (argument < 0)
        return;
    if (plural->kinds[argument] == None)
        plural->kinds[argument] = kind;
    if (argument >= plural->count)
        plural->count = argument + 1;
}
/* What kinds of arguments the text and all that may stand in it take. seen has each variable with its argument. */
static bool note_text(Plural *plural, NSString *string, int next, NSMutableSet *seen) {
    __attribute__((cleanup(end_format))) Format format;
    begin_format(&format);
    TqReader reader;
    TqReaderOpen(&reader, (CFStringRef)string);
    read_format(&format, &reader, plural->rules, next);
    for (int i = 0; i < format.count; i++) {
        const Piece *piece = &format.pieces[i];
        note_plural(plural, piece->width_argument, Int);
        note_plural(plural, piece->precision_argument, Int);
        if (piece->conversion != Variable) {
            note_plural(plural, piece->argument, kind_of(piece));
            continue;
        }
        Piece conversion;
        NSDictionary *variable = variable_of(plural, &reader, piece, &conversion);
        if (!variable)
            return false;
        note_plural(plural, piece->argument, kind_of(&conversion));
        NSString *mark = [NSString stringWithFormat:@"%p %d", (void *)variable, piece->argument];
        if ([seen containsObject:mark])
            continue;
        if ([seen count] == MostParts)
            return false;
        [seen addObject:mark];
        for (NSString *key in @[@"zero", @"one", @"two", @"few", @"many", @"other"])
            if ([variable objectForKey:key] && !note_text(plural, [variable objectForKey:key], piece->argument, seen))
                return false;
    }
    return true;
}
static bool amount_of(const Plural *plural, const Piece *conversion, int argument, double *amount) {
    Argument value = plural->arguments[argument];
    Kind kind = plural->kinds[argument];
    if (kind != kind_of(conversion))
        return false;
    bool is_signed = strchr("diD", conversion->conversion) != NULL;
    switch (kind) {
    case Double: *amount = value.real; return true;
    case LongDouble: *amount = (double)value.long_real; return true;
    case Long: *amount = is_signed ? (double)value.integer : (double)(unsigned long long)value.integer; return true;
    case Int: *amount = is_signed ? (int)value.integer : (double)(unsigned)value.integer; return true;
    default:
        if (conversion->conversion != '@' || ![(id)value.pointer isKindOfClass:[NSNumber class]])
            return false;
        *amount = [(NSNumber *)value.pointer doubleValue];
        return true;
    }
}
static bool put_plural(TqUnits *text, Plural *plural, NSString *string, int next, int depth) {
    if (depth == Deepest || ++plural->parts > MostParts)
        return false;
    __attribute__((cleanup(end_format))) Format format;
    begin_format(&format);
    TqReader reader;
    TqReaderOpen(&reader, (CFStringRef)string);
    read_format(&format, &reader, plural->rules, next);
    /* The arguments are not its own. */
    format.kinds = plural->kinds;
    format.arguments = plural->arguments;
    bool good = true;
    for (int i = 0; good && i < format.count; i++) {
        const Piece *piece = &format.pieces[i];
        TqUnitsPutRange(text, &reader, CFRangeMake(piece->start, piece->length));
        if (piece->conversion != Variable) {
            write_piece(text, piece, &format, plural->locale, plural->in);
            continue;
        }
        Piece conversion;
        double amount = 0;
        NSDictionary *variable = variable_of(plural, &reader, piece, &conversion);
        good = variable && amount_of(plural, &conversion, piece->argument, &amount);
        if (!good)
            break;
        /* The word for zero holds in every language. */
        NSString *words = amount == 0 ? [variable objectForKey:@"zero"] : nil;
        if (!words) {
            NSString *kind = [(id)TqDataCopyPlural(plural->language, amount) autorelease];
            words = kind ? [variable objectForKey:kind] : nil;
        }
        if (!words)
            words = [variable objectForKey:@"other"];
        good = words && put_plural(text, plural, words, piece->argument, depth + 1);
    }
    format.kinds = format.kinds_inside;
    format.arguments = format.arguments_inside;
    return good;
}
static void format_plural(TqUnits *text, NSString *string, NSDictionary *rules, CFTypeRef locale, va_list arguments) {
    bool good = false;
    Format all = {.kinds = calloc(MostArguments, sizeof(Kind)), .arguments = calloc(MostArguments, sizeof(Argument))};
    if (!all.kinds || !all.arguments)
        TqFail("no memory for %d arguments", MostArguments);
    @autoreleasepool {
        NSLocale *named = locale && locale != &TqPlainDescriptions && [(id)locale isKindOfClass:[NSLocale class]] ? (NSLocale *)locale : [NSLocale currentLocale];
        Plural plural = {.rules = rules, .kinds = all.kinds, .arguments = all.arguments, .locale = locale,
                         .in = locale == &TqPlainDescriptions ? NULL : TqLocaleOf(locale), .language = [[named localeIdentifier] UTF8String]};
        if (note_text(&plural, string, 0, [NSMutableSet set])) {
            take(&all, plural.count, arguments);
            good = put_plural(text, &plural, string, 0, 0);
        }
    }
    free(all.kinds);
    free(all.arguments);
    if (!good) {
        text->length = 0;
        put_ascii(text, "(null)");
    }
}

void TqFormat(CFMutableStringRef result, CFStringRef string, CFTypeRef locale, va_list arguments) {
    __attribute__((cleanup(end_format))) Format format;
    begin_format(&format);
    TqReader reader;
    TqReaderOpen(&reader, string);
    read_format(&format, &reader, nil, 0);
    if (format.has_variables) {
        NSDictionary *rules = objc_getAssociatedObject((id)string, &rules_key);
        if (rules) {
            TQ_UNITS(words);
            format_plural(&words, (NSString *)string, rules, locale, arguments);
            TqStringAppendText(result, &words);
            return;
        }
    }
    fetch(&format, arguments);
    TQ_UNITS(text);
    TqLocale *in = locale == &TqPlainDescriptions ? NULL : TqLocaleOf(locale);
    for (int i = 0; i < format.count; i++) {
        const Piece *piece = &format.pieces[i];
        TqUnitsPutRange(&text, &reader, CFRangeMake(piece->start, piece->length));
        write_piece(&text, piece, &format, locale, in);
    }
    TqStringAppendText(result, &text);
}

static void release(CFMutableStringRef *string) {
    if (*string)
        CFRelease(*string);
}

CFStringRef TqCreateWithFormat(CFAllocatorRef allocator, CFTypeRef locale, CFStringRef format, va_list arguments) {
    __attribute__((cleanup(release))) CFMutableStringRef made = TqMutableStringCreate(NULL, 0);
    TqFormat(made, format, locale, arguments);
    TqReader reader;
    TqReaderOpen(&reader, made);
    return TqStringCreateRange(allocator, &reader, CFRangeMake(0, reader.length));
}
