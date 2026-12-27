/* SPDX-License-Identifier: BSD-2-Clause */
/* The one file that knows libffi (docs/lld/forwarding.md §1). */
#include "TqCall.h"

#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#ifdef __APPLE__
#include <ffi/ffi.h>
#else
#include <ffi.h>
#endif

#include "TqNumbers.h"

#define QUALIFIERS "rnNoORV"

static const char *plain(const char *type) {
    while (*type && strchr(QUALIFIERS, *type))
        type++;
    return type;
}

/* ---- What libffi is told of a type. What is made here is kept for ever. */

static ffi_type *type_of(const char *at);

typedef struct {
    ffi_type **items;
    size_t count;
} Members;

static bool add(Members *members, ffi_type *type, size_t times) {
    ffi_type **items = type ? realloc(members->items, (members->count + times + 1) * sizeof *items) : NULL;
    if (!items)
        return false;
    members->items = items;
    while (times-- > 0)
        items[members->count++] = type;
    items[members->count] = NULL;
    return true;
}

static const char *after(const char *at) {
    size_t size, alignment;
    return TqEncodingEnd(at, &size, &alignment);
}

/* 'f' or 'd' if there is nothing else in it, or 0. */
static char only_kind(const char *at) {
    at = plain(at);
    if (*at == 'f' || *at == 'd')
        return *at;
    if (*at == '[')
        return only_kind(at + 1 + strspn(at + 1, "0123456789"));
    if (*at != '{' && *at != '(')
        return 0;
    char close = *at == '{' ? '}' : ')', kind = 0;
    at += strcspn(at, *at == '{' ? "=}" : "=)");
    if (*at == '=')
        at++;
    while (*at && *at != close) {
        if (*at == '"') {
            at = strchr(at + 1, '"') + 1;
            continue;
        }
        char each = only_kind(at);
        if (!each || (kind && kind != each))
            return 0;
        kind = each;
        at = after(at);
    }
    return kind;
}

static bool add_union(Members *members, const char *at) {
    size_t size, alignment;
    TqEncodingEnd(at, &size, &alignment);
    char kind = only_kind(at);
    ffi_type *type = kind == 'f' ? &ffi_type_float : kind == 'd' ? &ffi_type_double : alignment >= 8 ? &ffi_type_uint64
        : alignment == 4 ? &ffi_type_uint32 : alignment == 2 ? &ffi_type_uint16 : &ffi_type_uint8;
    return size && add(members, type, size / type->size);
}

static bool add_members(Members *members, const char *at) {
    at += strcspn(at, "=}");
    if (*at == '=')
        at++;
    while (*at && *at != '}') {
        if (*at == '"') {
            at = strchr(at + 1, '"') + 1;
            continue;
        }
        const char *each = plain(at);
        size_t times = 1;
        while (*each == '[') {
            times *= strtoul(each + 1, (char **)&each, 10);
            each = plain(each);
        }
        if (*each == '(') {
            for (size_t i = 0; i < times; i++)
                if (!add_union(members, each))
                    return false;
        } else if (times && !add(members, type_of(each), times))
            return false;
        at = after(at);
    }
    return true;
}

static ffi_type *type_of(const char *at) {
    at = plain(at);
    switch (*at) {
    case 'c': return &ffi_type_sint8;
    case 'C': case 'B': return &ffi_type_uint8;
    case 's': return &ffi_type_sint16;
    case 'S': return &ffi_type_uint16;
    case 'i': case 'l': return &ffi_type_sint32;
    case 'I': case 'L': return &ffi_type_uint32;
    case 'q': return &ffi_type_sint64;
    case 'Q': return &ffi_type_uint64;
    case 'f': return &ffi_type_float;
    case 'd': return &ffi_type_double;
    case 'D': return &ffi_type_longdouble;
    case '@': case '#': case ':': case '*': case '^': case '?': return &ffi_type_pointer;
    case 'v': return &ffi_type_void;
    case '{': {
        Members members = {0};
        ffi_type *type = calloc(1, sizeof *type);
        if (!type || !add_members(&members, at) || !members.count) {
            free(members.items);
            free(type);
            return NULL;
        }
        type->type = FFI_TYPE_STRUCT;
        type->elements = members.items;
        return type;
    }
    default: return NULL;
    }
}

/* ---- Shapes */

static void prepare(TqCallShape *shape) {
    ffi_type **types = calloc(shape->count + 1, sizeof *types);
    ffi_cif *cif = calloc(1, sizeof *cif);
    ffi_type *result = type_of(shape->parts[0].type);
    bool known = types && cif && result;
    for (unsigned i = 0; known && i < shape->count; i++)
        known = (types[i] = type_of(shape->parts[i + 1].type)) && types[i] != &ffi_type_void;
    if (known && ffi_prep_cif(cif, FFI_DEFAULT_ABI, shape->count, result, types) == FFI_OK) {
        shape->prepared = cif;
        return;
    }
    free(types);
    free(cif);
}

#ifdef __x86_64__
enum { INTEGER_REGISTERS = 6 };
#else
enum { INTEGER_REGISTERS = 8 };
#endif

/* Takes the text, which has a zero after each type. */
static TqCallShape *make_shape(char *text, unsigned count) {
    TqCallShape *shape = calloc(1, sizeof *shape);
    TqCallPart *parts = calloc(count, sizeof *parts);
    if (!shape || !parts)
        TqFail("no memory for a method's signature");
    size_t place = 0, integers = 0, reals = 0, stack = 0;
    const char *at = text;
    for (unsigned i = 0; i < count; i++) {
        size_t alignment;
        TqCallPart *part = &parts[i];
        part->type = at;
        TqEncodingSize(at, &part->size, &alignment);
        const char *kind = plain(at);
        part->kind = kind[0] == '@' && kind[1] == '?' ? 'b' : kind[0];
        part->place = place;
        place += (part->size + 15) / 16 * 16;
        bool real = part->kind == 'f' || part->kind == 'd';
#ifdef __x86_64__
        if (i && (part->size > 16 || part->kind == 'D')) { /* always in memory */
            stack += (part->size + 15) / 16 * 16;
            at += strlen(at) + 1;
            continue;
        }
#endif
        if (i && (real ? reals++ >= 8 : (integers += (part->size + 7) / 8) > INTEGER_REGISTERS)) {
#if defined(__APPLE__) && defined(__arm64__)
            stack = (stack + alignment - 1) / alignment * alignment + part->size; /* they are packed there */
#else
            stack += (part->size + 7) / 8 * 8;
#endif
        }
        at += strlen(at) + 1;
    }
    shape->count = count - 1;
    shape->parts = parts;
    shape->block = place;
    if (count > 1)
        shape->frame = 224 + (stack + 7) / 8 * 8;
    prepare(shape);
    return shape;
}

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static TqCallShape *shapes[256];

TqCallShape *TqCallShapeFor(const char *types, const char **fault) {
    size_t length = strlen(types), filled = 0;
    char *text = malloc(3 * length + 2), *joined = text + 2 * length + 1; /* the types with a zero after each, and without */
    if (!text)
        TqFail("no memory for a method's signature");
    unsigned count = 0, hash = 5381;
    *fault = NULL;
    for (const char *at = types; *at;) {
        const char *kind = plain(at), *end = *kind == 'A' || *kind == '(' ? NULL : after(at);
        if (!end) {
            *fault = at;
            free(text);
            return NULL;
        }
        size_t held = (size_t)(end - at);
        memcpy(text + filled + count, at, held);
        text[filled + count + held] = 0;
        memcpy(joined + filled, at, held);
        filled += held;
        count++;
        for (; at < end; at++)
            hash = hash * 33 + (unsigned char)*at;
        if (*at == '+' || *at == '-')
            at++;
        while (*at >= '0' && *at <= '9')
            at++;
    }
    joined[filled] = 0;
    if (!count) {
        free(text);
        return NULL;
    }
    pthread_mutex_lock(&lock);
    TqCallShape **place = &shapes[hash % 256], *found = *place;
    while (found && strcmp(found->types, joined))
        found = found->next;
    if (!found) {
        found = make_shape(text, count);
        found->types = joined;
        found->next = *place;
        *place = found;
        text = NULL;
    }
    pthread_mutex_unlock(&lock);
    free(text);
    return found;
}

/* ---- Calling and catching */

/* A result that is shorter than a register takes a whole one. */
static bool is_short(char kind) { return kind && strchr("cCBsSiIlL", kind); }

bool TqCallMake(const TqCallShape *shape, void (*function)(void), void *result, void **arguments) {
    if (!shape->prepared)
        return false;
    if (is_short(shape->parts[0].kind)) {
        ffi_arg whole = 0;
        ffi_call(shape->prepared, function, &whole, arguments);
        memcpy(result, &whole, shape->parts[0].size); /* the low bytes: both instruction sets are little-endian */
    } else
        ffi_call(shape->prepared, function, result, arguments);
    return true;
}

typedef struct {
    const TqCallShape *shape;
    TqCallHandler handler;
    const void *context;
} Caught;

static void caught(ffi_cif *cif, void *result, void **arguments, void *info) {
    (void)cif;
    const Caught *mine = info;
    char kind = mine->shape->parts[0].kind;
    if (!is_short(kind)) {
        mine->handler(mine->shape, mine->context, result, arguments);
        return;
    }
    union { signed char c; unsigned char C; short s; unsigned short S; int i; unsigned I; } value = {0};
    mine->handler(mine->shape, mine->context, &value, arguments);
    switch (kind) {
    case 'c': *(ffi_sarg *)result = value.c; break;
    case 'C': case 'B': *(ffi_arg *)result = value.C; break;
    case 's': *(ffi_sarg *)result = value.s; break;
    case 'S': *(ffi_arg *)result = value.S; break;
    case 'i': case 'l': *(ffi_sarg *)result = value.i; break;
    default: *(ffi_arg *)result = value.I; break;
    }
}

void (*TqCallCatch(const TqCallShape *shape, TqCallHandler handler, const void *context))(void) {
    void *code = NULL;
    Caught *mine = shape->prepared ? malloc(sizeof *mine) : NULL;
    ffi_closure *closure = mine ? ffi_closure_alloc(sizeof *closure, &code) : NULL;
    if (!closure) {
        free(mine);
        return NULL;
    }
    *mine = (Caught){shape, handler, context};
    if (ffi_prep_closure_loc(closure, shape->prepared, caught, mine, code) != FFI_OK) {
        ffi_closure_free(closure);
        free(mine);
        return NULL;
    }
    return (void (*)(void))code;
}
