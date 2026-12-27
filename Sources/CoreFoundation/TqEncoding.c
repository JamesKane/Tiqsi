/* SPDX-License-Identifier: BSD-2-Clause */
/* The size of a value by its encoding, as the compiler's @encode writes it. */
#include <stdlib.h>
#include <string.h>

#include "TqNumbers.h"

static const char *skip_name(const char *at, char close) {
    while (*at && *at != '=' && *at != close)
        at++;
    return *at == '=' ? at + 1 : at;
}

/* The place after a type of which nothing else is asked, as what a pointer points to: its fields may have no known size. */
static const char *skip_type(const char *at) {
    while (*at && strchr("rnNoORVAj^", *at))
        at++;
    int depth = 0;
    do {
        switch (*at) {
        case 0: return NULL;
        case '{': case '(': case '[': case '<': depth++; break;
        case '}': case ')': case ']': case '>': depth--; break;
        case '"':
            at = strchr(at + 1, '"');
            if (!at)
                return NULL;
            break;
        }
        at++;
        if (!depth && at[-1] == '@' && (*at == '"' || *at == '?')) /* an object of a class, or a block */
            return *at == '"' ? skip_type(at) : at[1] == '<' ? skip_type(at + 1) : at + 1;
        if (!depth && at[-1] == 'b')
            while (*at >= '0' && *at <= '9')
                at++;
    } while (depth > 0);
    return at;
}

/* Reads one type, and gives the place after it, or NULL. */
static const char *read_type(const char *at, size_t *size, size_t *alignment) {
#define IS(type) (*size = sizeof(type), *alignment = _Alignof(type), at + 1)
    while (*at && strchr("rnNoORVA", *at)) /* const, in, inout, out, bycopy, byref, oneway, atomic */
        at++;
    switch (*at) {
    case 'c': case 'C': case 'B': return IS(char);
    case 's': case 'S': return IS(short);
    case 'i': case 'I': case 'l': case 'L': return IS(int); /* the compiler writes q for a long of 64 bits */
    case 'q': case 'Q': return IS(long long);
    case 't': case 'T': return IS(__int128);
    case 'f': return IS(float);
    case 'd': return IS(double);
    case 'D': return IS(long double);
    case '*': case '#': case ':': return IS(void *);
    case 'v': *size = 0, *alignment = 1; return at + 1;
    case '?': return IS(void *);
    case '@':
        (void)IS(void *);
        if (at[1] == '?' && at[2] == '<') { /* a block with its own signature */
            int depth = 0;
            for (at += 2; *at; at++) {
                depth += *at == '<' ? 1 : *at == '>' ? -1 : 0;
                if (!depth)
                    return at + 1;
            }
            return NULL;
        }
        if (at[1] == '?')
            return at + 2;
        if (at[1] == '"') {
            const char *end = strchr(at + 2, '"');
            return end ? end + 1 : NULL;
        }
        return at + 1;
    case '^': {
        (void)IS(void *);
        return skip_type(at + 1);
    }
    case '[': {
        char *element;
        unsigned long count = strtoul(at + 1, &element, 10);
        const char *end = read_type(element, size, alignment);
        if (!end || *end != ']' || __builtin_mul_overflow(*size, count, size))
            return NULL;
        return end + 1;
    }
    case '{':
    case '(': {
        bool is_union = *at == '(';
        char close = is_union ? ')' : '}';
        size_t total = 0, widest = 1, bits = 0;
        for (at = skip_name(at + 1, close); *at && *at != close;) {
            if (*at == '"') { /* a field's name, which the encoding of an instance variable has */
                at = strchr(at + 1, '"');
                if (!at)
                    return NULL;
                at++;
                continue;
            }
            size_t field, fields_alignment;
            if (*at == 'b' && !is_union) { /* taken for a part of an unsigned int, since the encoding does not say */
                bits += strtoul(at + 1, (char **)&at, 10);
                widest = widest < 4 ? 4 : widest;
                continue;
            }
            total += (bits + 7) / 8, bits = 0;
            at = read_type(at, &field, &fields_alignment);
            if (!at)
                return NULL;
            if (fields_alignment > widest)
                widest = fields_alignment;
            if (is_union)
                total = field > total ? field : total;
            else
                total = (total + fields_alignment - 1) / fields_alignment * fields_alignment + field;
        }
        if (!*at)
            return NULL;
        total += (bits + 7) / 8;
        *size = (total + widest - 1) / widest * widest;
        *alignment = widest;
        return at + 1;
    }
    default: return NULL; /* a bit-field alone too */
    }
#undef IS
}

const char *TqEncodingEnd(const char *type, size_t *size, size_t *alignment) {
    return read_type(type, size, alignment);
}

bool TqEncodingSize(const char *type, size_t *size, size_t *alignment) {
    *size = 0, *alignment = 1;
    if (!type)
        return false;
    if (!*type)
        return true;
    const char *end = read_type(type, size, alignment);
    return end && !*end;
}
