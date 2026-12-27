/* SPDX-License-Identifier: BSD-2-Clause */
/* The reader of formats (docs/lld/predicates.md §1). First the text becomes a list of words, each with its argument if it has one; then
   that is read by recursive descent, and may be read again from an earlier place. */
#include <stdlib.h>
#include <string.h>

#include "TqPredicate.h"

typedef enum { End, Name, Number, Text, Value, KeyPath, Variable, Sign } Kind;
typedef struct {
    Kind kind;
    char sign[4];
    id value; /* a name, a number, a text or an argument. The pool holds it */
} Word;
typedef struct {
    Word *words;
    size_t count, room, place;
    int depth;
} Reader;
enum { Deepest = 200 };

/* ---- Words */

static void add(Reader *reader, Kind kind, id value, const char *sign) {
    if (reader->count == reader->room)
        reader->words = realloc(reader->words, (reader->room = reader->room * 2 + 32) * sizeof *reader->words);
    Word *word = &reader->words[reader->count++];
    memset(word, 0, sizeof *word);
    word->kind = kind;
    word->value = [[value retain] autorelease];
    if (sign)
        strncpy(word->sign, sign, 3);
}
static bool begins_name(unichar c) { return (c | 32) >= 'a' && (c | 32) <= 'z' && c < 128 ? true : c == '_' || c >= 0x80; }
static bool is_digit(unichar c) { return c >= '0' && c <= '9'; }
static int hex_digit(unichar c) { return is_digit(c) ? c - '0' : c < 128 && (c | 32) >= 'a' && (c | 32) <= 'f' ? (c | 32) - 'a' + 10 : -1; }

static id next_object(TqArguments *arguments, NSUInteger *used) {
    if (arguments->list)
        return va_arg(*arguments->list, id);
    if (*used >= [arguments->array count])
        TqRaise((CFStringRef)NSInternalInconsistencyException, "Insufficient arguments for conversion characters specified in format string.");
    id value = [arguments->array objectAtIndex:(*used)++];
    return value;
}

/* A conversion after its %. False if there is none like it. */
static bool conversion(Reader *reader, const unichar *text, NSUInteger length, NSUInteger *at, TqArguments *arguments, NSUInteger *used) {
    NSUInteger i = *at;
    int longs = 0, shorts = 0;
    while (i < length && (is_digit(text[i]) || text[i] == '.' || text[i] == '-' || text[i] == '+'))
        i++;
    for (; i < length && (text[i] == 'l' || text[i] == 'h' || text[i] == 'q' || text[i] == 'z' || text[i] == 't' || text[i] == 'j'); i++)
        text[i] == 'h' ? shorts++ : longs++;
    if (i >= length)
        return false;
    unichar c = text[i];
    *at = i + 1;
    if (c == '@' || c == 'K') {
        add(reader, c == '@' ? Value : KeyPath, next_object(arguments, used), NULL);
        return true;
    }
    if (c >= 128 || !strchr("dDiuUxXoOcCfFeEgGaAsS", c))
        return false;
    if (!arguments->list) {
        add(reader, Value, next_object(arguments, used), NULL);
        return true;
    }
    va_list *list = arguments->list;
    id value;
    if (strchr("fFeEgGaA", c))
        value = [NSNumber numberWithDouble:va_arg(*list, double)];
    else if (c == 's') {
        const char *bytes = va_arg(*list, const char *);
        value = bytes ? [NSString stringWithUTF8String:bytes] : nil;
    } else if (c == 'S') {
        const unichar *units = va_arg(*list, const unichar *);
        NSUInteger count = 0;
        while (units && units[count])
            count++;
        value = units ? [NSString stringWithCharacters:units length:count] : nil;
    } else if (longs || c == 'D' || c == 'U' || c == 'O') {
        long long number = va_arg(*list, long long);
        value = strchr("uUxXoO", c) ? [NSNumber numberWithUnsignedLongLong:(unsigned long long)number] : [NSNumber numberWithLongLong:number];
    } else {
        int number = va_arg(*list, int);
        value = shorts > 1 ? [NSNumber numberWithChar:(char)number] : shorts ? [NSNumber numberWithShort:(short)number]
                : strchr("uxXo", c)                                           ? [NSNumber numberWithUnsignedInt:(unsigned)number]
                                                                              : [NSNumber numberWithInt:number];
    }
    add(reader, Value, value, NULL);
    return true;
}

static NSString *quoted(const unichar *text, NSUInteger length, NSUInteger *at) {
    unichar quote = text[(*at)++];
    NSMutableString *result = [NSMutableString string];
    for (NSUInteger i = *at; i < length; i++) {
        unichar c = text[i];
        if (c == quote) {
            *at = i + 1;
            return result;
        }
        if (c == '\\' && i + 1 < length) {
            c = text[++i];
            int digits = c == 'x' ? 2 : c == 'u' ? 4 : 0, value = 0;
            const char *names = "nrtbfav", *found = c < 128 ? strchr(names, c) : NULL;
            if (digits) {
                for (; digits; digits--) {
                    int digit = i + 1 < length ? hex_digit(text[i + 1]) : -1;
                    if (digit < 0)
                        return nil;
                    value = value * 16 + digit, i++;
                }
                c = (unichar)value;
            } else if (found)
                c = (unichar)"\n\r\t\b\f\a\v"[found - names];
        }
        [result appendString:[NSString stringWithCharacters:&c length:1]];
    }
    return nil;
}

static id number(const unichar *text, NSUInteger length, NSUInteger *at) {
    NSUInteger i = *at;
    if (text[i] == '0' && i + 1 < length && text[i + 1] < 128 && strchr("xXbBoO", text[i + 1])) {
        int base = (text[i + 1] | 32) == 'x' ? 16 : (text[i + 1] | 32) == 'b' ? 2 : 8;
        unsigned long long value = 0;
        NSUInteger from = i += 2;
        for (int digit; i < length && (digit = hex_digit(text[i])) >= 0 && digit < base; i++)
            value = value * (unsigned)base + (unsigned)digit;
        if (i == from)
            return nil;
        *at = i;
        return [NSNumber numberWithLongLong:(long long)value];
    }
    char digits[128];
    size_t count = 0;
    bool real = false;
    for (; i < length && count < sizeof digits - 1; i++) {
        unichar c = text[i];
        if (is_digit(c))
            ;
        else if (c == '.' && !real && i + 1 < length && is_digit(text[i + 1]))
            real = true;
        else if ((c | 32) == 'e' && c < 128 &&
                 (i + 1 < length && (is_digit(text[i + 1]) || ((text[i + 1] == '-' || text[i + 1] == '+') && i + 2 < length && is_digit(text[i + 2]))))) {
            real = true;
            digits[count++] = 'e';
            if (!is_digit(text[i + 1]))
                digits[count++] = (char)text[++i];
            continue;
        } else
            break;
        digits[count++] = (char)c;
    }
    digits[count] = 0;
    *at = i;
    return real || count > 18 ? [NSNumber numberWithDouble:TqRealFrom(digits)] : [NSNumber numberWithLongLong:atoll(digits)];
}

static bool split(Reader *reader, NSString *format, TqArguments *arguments) {
    NSUInteger length = [format length], used = 0;
    unichar *text = [[NSMutableData dataWithLength:length * sizeof(unichar) + 2] mutableBytes];
    [format getCharacters:text range:NSMakeRange(0, length)];
    for (NSUInteger i = 0; i < length;) {
        unichar c = text[i];
        if (c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == 0xA0) {
            i++;
        } else if (c == '"' || c == '\'') {
            NSString *value = quoted(text, length, &i);
            if (!value)
                return false;
            add(reader, Text, value, NULL);
        } else if (is_digit(c) || (c == '.' && i + 1 < length && is_digit(text[i + 1]) && !(reader->count && reader->words[reader->count - 1].kind == Name))) {
            id value = number(text, length, &i);
            if (!value)
                return false;
            add(reader, Number, value, NULL);
        } else if (c == '%') {
            i++;
            if (!conversion(reader, text, length, &i, arguments, &used))
                return false;
        } else if (begins_name(c) || ((c == '$' || c == '#' || c == '@') && i + 1 < length && begins_name(text[i + 1]))) {
            NSUInteger from = i++;
            while (i < length && (begins_name(text[i]) || is_digit(text[i])))
                i++;
            if (c == '$' || c == '#')
                from++;
            NSString *name = [NSString stringWithCharacters:text + from length:i - from];
            if (!strcasecmp([name UTF8String], "UTI")) /* a word with lines in it */
                while (i < length && (begins_name(text[i]) || text[i] == '-'))
                    name = [NSString stringWithCharacters:text + from length:++i - from];
            else if (i < length && text[i] == ':') /* a function by its whole name */
                while (i < length && (begins_name(text[i]) || is_digit(text[i]) || text[i] == ':'))
                    name = [NSString stringWithCharacters:text + from length:++i - from];
            add(reader, c == '$' ? Variable : c == '#' ? KeyPath : Name, name, NULL);
        } else {
            static const char *const signs[] = {"==", "!=", "<>", "<=", ">=", "=<", "=>", "&&", "||", "**", "<<", ">>", ":="};
            char sign[4] = {(char)c, 0};
            for (size_t k = 0; k < sizeof signs / sizeof *signs; k++)
                if (i + 1 < length && c == (unichar)signs[k][0] && text[i + 1] == (unichar)signs[k][1])
                    strcpy(sign, signs[k]);
            if (c >= 128 || !strchr("=!<>&|*+-/^~()[]{},.:", c))
                return false;
            add(reader, Sign, nil, sign);
            i += strlen(sign);
        }
    }
    add(reader, End, nil, NULL);
    return true;
}

/* ---- Reading. nil is a fault, wherever it was. */

static Word *here(Reader *reader) { return &reader->words[reader->place]; }
static bool sign(Reader *reader, const char *text) {
    bool found = here(reader)->kind == Sign && !strcmp(here(reader)->sign, text);
    reader->place += found;
    return found;
}
static bool is_name(const Word *word, const char *text) { return word->kind == Name && !strcasecmp([word->value UTF8String], text); }
static bool name(Reader *reader, const char *text) {
    bool found = is_name(here(reader), text);
    reader->place += found;
    return found;
}

static NSPredicate *read_or(Reader *reader);
static NSExpression *read_expression(Reader *reader);

static NSArray *read_list(Reader *reader, const char *end) {
    NSMutableArray *all = [NSMutableArray array];
    if (sign(reader, end))
        return all;
    do {
        NSExpression *each = read_expression(reader);
        if (!each)
            return nil;
        [all addObject:each];
    } while (sign(reader, ","));
    return sign(reader, end) ? all : nil;
}
static id constant_of(NSExpression *expression, Class class) {
    if ([expression expressionType] != NSConstantValueExpressionType)
        return nil;
    id value = [expression constantValue];
    return !class || [value isKindOfClass:class] ? value : nil;
}

static NSExpression *read_call(Reader *reader, NSString *called) {
    if (!strcasecmp([called UTF8String], "SUBQUERY")) {
        NSExpression *collection = read_expression(reader);
        if (!collection || !sign(reader, ",") || here(reader)->kind != Variable)
            return nil;
        NSString *variable = reader->words[reader->place++].value;
        NSPredicate *predicate = sign(reader, ",") ? read_or(reader) : nil;
        return predicate && sign(reader, ")") ? [NSExpression expressionForSubquery:collection usingIteratorVariable:variable predicate:predicate] : nil;
    }
    if (!strcasecmp([called UTF8String], "TERNARY")) {
        NSPredicate *predicate = read_or(reader);
        NSExpression *yes = predicate && sign(reader, ",") ? read_expression(reader) : nil;
        NSExpression *no = yes && sign(reader, ",") ? read_expression(reader) : nil;
        return no && sign(reader, ")") ? [NSExpression expressionForConditional:predicate trueExpression:yes falseExpression:no] : nil;
    }
    NSArray *arguments = read_list(reader, ")");
    if (!arguments)
        return nil;
    NSUInteger count = [arguments count];
    if (!strcasecmp([called UTF8String], "FUNCTION")) {
        NSString *selector = count > 1 ? constant_of([arguments objectAtIndex:1], [NSString class]) : nil;
        return selector ? [NSExpression expressionForFunction:[arguments objectAtIndex:0] selectorName:selector
                                                    arguments:[arguments subarrayWithRange:NSMakeRange(2, count - 2)]]
                        : nil;
    }
    if (!strcasecmp([called UTF8String], "CAST")) {
        NSString *type = count == 2 ? constant_of([arguments objectAtIndex:1], [NSString class]) : nil;
        if (!type)
            return nil;
        NSExpression *value = [arguments objectAtIndex:0];
        return [value expressionType] == NSConstantValueExpressionType ? [NSExpression expressionForConstantValue:TqCastObject([value constantValue], type)]
                                                                       : [NSExpression expressionForFunction:@"castObject:toType:" arguments:arguments];
    }
    NSString *function = TqFunctionNamed(called, count);
    if (!function) {
        NSString *tried = count == 1 && [called rangeOfString:@":"].location == NSNotFound ? [called stringByAppendingString:@":"] : called;
        TqRaise(TqInvalidArgument, "Unable to parse function name '%s' into supported selector (%s) ", [tried UTF8String], [tried UTF8String]);
    }
    return [NSExpression expressionForFunction:function arguments:arguments];
}

static NSExpression *read_primary(Reader *reader) {
    Word *word = here(reader);
    reader->place++;
    switch (word->kind) {
    case Number:
    case Text:
    case Value:
        if ([word->value isKindOfClass:[NSExpression class]])
            return word->value;
        return [NSExpression expressionForConstantValue:word->value];
    case KeyPath:
        return word->value ? [NSExpression expressionForKeyPath:[word->value description]] : nil;
    case Variable:
        return [NSExpression expressionForVariable:word->value];
    case Sign:
        reader->place--;
        if (sign(reader, "(")) {
            NSExpression *inner = read_expression(reader);
            return inner && sign(reader, ")") ? inner : nil;
        }
        if (sign(reader, "{")) {
            NSArray *parts = read_list(reader, "}");
            return parts ? [NSExpression expressionForAggregate:parts] : nil;
        }
        return nil;
    case Name: {
        if (sign(reader, "("))
            return read_call(reader, word->value);
        static const char *const words[] = {"SELF", "NIL", "NULL", "TRUE", "YES", "FALSE", "NO"};
        for (int i = 0; i < 7; i++)
            if (is_name(word, words[i]))
                return i == 0 ? [NSExpression expressionForEvaluatedObject] : [NSExpression expressionForConstantValue:i < 3 ? nil : [NSNumber numberWithBool:i < 5]];
        if (is_name(word, "ANYKEY"))
            return [NSExpression expressionForAnyKey];
        static const char *const reserved[] = {"AND", "OR", "NOT", "IN", "LIKE", "MATCHES", "CONTAINS", "BEGINSWITH", "ENDSWITH", "BETWEEN", "ANY", "ALL",
                                               "SOME", "NONE", "TRUEPREDICATE", "FALSEPREDICATE"};
        for (size_t i = 0; i < sizeof reserved / sizeof *reserved; i++)
            if (is_name(word, reserved[i]))
                return nil;
        return [NSExpression expressionForKeyPath:word->value];
    }
    case End:
        reader->place--;
        return nil;
    }
    return nil;
}

static NSExpression *read_postfix(Reader *reader) {
    NSExpression *left = read_primary(reader);
    while (left) {
        if (sign(reader, ".")) {
            Word *word = here(reader);
            if (word->kind != Name && word->kind != KeyPath)
                return nil;
            reader->place++;
            NSString *key = [word->value description];
            if ([left expressionType] == NSEvaluatedObjectExpressionType)
                left = [NSExpression expressionForKeyPath:key];
            else if ([left expressionType] == NSKeyPathExpressionType)
                left = [NSExpression tq_keyPath:[NSString stringWithFormat:@"%@.%@", [left keyPath], key] of:left->_tq_operand];
            else
                left = [NSExpression tq_keyPath:key of:left];
        } else if (sign(reader, "[")) {
            NSExpression *index = nil;
            static const char *const words[] = {"FIRST", "LAST", "SIZE"};
            for (int i = 0; i < 3 && !index; i++)
                if (name(reader, words[i]))
                    index = [NSExpression tq_symbol:[NSString stringWithUTF8String:words[i]]];
            if (!index)
                index = read_expression(reader);
            left = index && sign(reader, "]") ? [NSExpression expressionForFunction:@"objectFrom:withIndex:" arguments:@[left, index]] : nil;
        } else
            break;
    }
    return left;
}

static NSExpression *read_unary(Reader *reader) {
    if (++reader->depth > Deepest)
        return nil;
    NSExpression *result;
    if (sign(reader, "-")) {
        result = read_unary(reader);
        NSNumber *value = result ? constant_of(result, [NSNumber class]) : nil;
        if (value)
            result = [NSExpression expressionForConstantValue:strchr("df", *[value objCType]) ? [NSNumber numberWithDouble:-[value doubleValue]]
                                                                                              : [NSNumber numberWithLongLong:-[value longLongValue]]];
        else if (result)
            result = [NSExpression expressionForFunction:@"multiply:by:" arguments:@[[NSExpression expressionForConstantValue:[NSNumber numberWithInt:-1]], result]];
    } else if (sign(reader, "~")) {
        result = read_unary(reader);
        if (result)
            result = [NSExpression expressionForFunction:@"onesComplement:" arguments:@[result]];
    } else
        result = read_postfix(reader);
    reader->depth--;
    return result;
}

/* Operators that stand between two operands, the loosest first. */
static NSExpression *read_level(Reader *reader, int level) {
    static const struct { int level; const char *sign; NSString *function; } between[] = {
        {0, "+", @"add:to:"}, {0, "-", @"from:subtract:"}, {1, "&", @"bitwiseAnd:with:"}, {1, "|", @"bitwiseOr:with:"}, {1, "^", @"bitwiseXor:with:"},
        {1, "<<", @"leftshift:by:"}, {1, ">>", @"rightshift:by:"}, {2, "*", @"multiply:by:"}, {2, "/", @"divide:by:"}, {3, "**", @"raise:toPower:"}};
    if (level > 3)
        return read_unary(reader);
    NSExpression *left = read_level(reader, level + 1);
    while (left) {
        NSString *function = nil;
        for (size_t i = 0; i < sizeof between / sizeof *between && !function; i++)
            if (between[i].level == level && sign(reader, between[i].sign))
                function = between[i].function;
        if (!function)
            break;
        NSExpression *right = read_level(reader, level + 1);
        left = right ? [NSExpression expressionForFunction:function arguments:@[left, right]] : nil;
    }
    return left;
}
static NSExpression *read_expression(Reader *reader) {
    if (++reader->depth > Deepest)
        return nil;
    NSExpression *result = read_level(reader, 0);
    if (result) {
        NSExpression *right;
        if (name(reader, "UNION"))
            result = (right = read_level(reader, 0)) ? [NSExpression expressionForUnionSet:result with:right] : nil;
        else if (name(reader, "INTERSECT"))
            result = (right = read_level(reader, 0)) ? [NSExpression expressionForIntersectSet:result with:right] : nil;
        else if (name(reader, "MINUS"))
            result = (right = read_level(reader, 0)) ? [NSExpression expressionForMinusSet:result with:right] : nil;
    }
    reader->depth--;
    return result;
}

static bool read_operator(Reader *reader, NSUInteger *type, NSUInteger *options) {
    static const struct { const char *text; NSUInteger type; } signs[] = {{"=", 4}, {"==", 4}, {"!=", 5}, {"<>", 5}, {"<", 0}, {"<=", 1}, {"=<", 1}, {">", 2}, {">=", 3},
        {"=>", 3}}, words[] = {{"MATCHES", 6}, {"LIKE", 7}, {"BEGINSWITH", 8}, {"ENDSWITH", 9}, {"IN", 10}, {"CONTAINS", 99}, {"BETWEEN", 100},
        {"UTI-CONFORMS-TO", 2000}, {"UTI-EQUALS", 2001}};
    bool found = false;
    for (size_t i = 0; i < sizeof signs / sizeof *signs && !found; i++)
        if ((found = sign(reader, signs[i].text)))
            *type = signs[i].type;
    for (size_t i = 0; i < sizeof words / sizeof *words && !found; i++)
        if ((found = name(reader, words[i].text)))
            *type = words[i].type;
    *options = 0;
    if (!found || !sign(reader, "["))
        return found;
    if (here(reader)->kind != Name)
        return false;
    for (const char *c = [here(reader)->value UTF8String]; *c; c++) {
        const char *known = strchr("cdnl", *c | 32);
        if (known)
            *options |= 1u << (known - "cdnl");
    }
    reader->place++;
    return sign(reader, "]");
}
static NSPredicate *read_comparison(Reader *reader) {
    NSUInteger modifier = NSDirectPredicateModifier, type = 0, options;
    bool negated = false;
    if (name(reader, "ANY") || name(reader, "SOME"))
        modifier = NSAnyPredicateModifier;
    else if (name(reader, "ALL"))
        modifier = NSAllPredicateModifier;
    else if (name(reader, "NONE"))
        modifier = NSAnyPredicateModifier, negated = true;
    NSExpression *left = read_expression(reader);
    if (!left || !read_operator(reader, &type, &options))
        return nil;
    NSExpression *right = read_expression(reader);
    if (!right)
        return nil;
    NSPredicate *made = [NSComparisonPredicate predicateWithLeftExpression:left rightExpression:right modifier:modifier type:type options:options];
    return negated ? [NSCompoundPredicate notPredicateWithSubpredicate:made] : made;
}

static NSPredicate *read_not(Reader *reader) {
    if (++reader->depth > Deepest)
        return nil;
    NSPredicate *result = nil;
    if (name(reader, "NOT") || sign(reader, "!")) {
        result = read_not(reader);
        if (result)
            result = [NSCompoundPredicate notPredicateWithSubpredicate:result];
    } else if (name(reader, "TRUEPREDICATE") || name(reader, "FALSEPREDICATE")) {
        result = [NSPredicate predicateWithValue:is_name(here(reader) - 1, "TRUEPREDICATE")];
    } else {
        size_t place = reader->place;
        int depth = reader->depth;
        if (sign(reader, "(")) {
            result = read_or(reader);
            if (result && !sign(reader, ")"))
                result = nil;
        }
        if (!result) { /* it was the parenthesis of an expression, or none */
            reader->place = place;
            reader->depth = depth;
            result = read_comparison(reader);
        }
    }
    reader->depth--;
    return result;
}
static NSPredicate *read_several(Reader *reader, bool of_and) {
    NSMutableArray *parts = [NSMutableArray array];
    do {
        NSPredicate *each = of_and ? read_not(reader) : read_several(reader, true);
        if (!each)
            return nil;
        [parts addObject:each];
    } while (of_and ? name(reader, "AND") || sign(reader, "&&") : name(reader, "OR") || sign(reader, "||"));
    if ([parts count] == 1)
        return [parts objectAtIndex:0];
    return of_and ? [NSCompoundPredicate andPredicateWithSubpredicates:parts] : [NSCompoundPredicate orPredicateWithSubpredicates:parts];
}
static NSPredicate *read_or(Reader *reader) { return read_several(reader, false); }

static void end_reader(Reader *reader) { free(reader->words); }
static id read_format(NSString *format, TqArguments arguments, bool predicate) {
    Reader reader __attribute__((cleanup(end_reader))) = {0};
    id result = nil;
    if (!format)
        TqRaise(TqInvalidArgument, "Cannot parse a nil or empty predicate format");
    if (split(&reader, format, &arguments))
        result = predicate ? (id)read_or(&reader) : (id)read_expression(&reader);
    if (!result || here(&reader)->kind != End)
        TqRaise(TqInvalidArgument, "Unable to parse the format string \"%s\"", [format UTF8String]);
    return result;
}
NSPredicate *TqReadPredicate(NSString *format, TqArguments arguments) { return read_format(format, arguments, true); }
NSExpression *TqReadExpression(NSString *format, TqArguments arguments) { return read_format(format, arguments, false); }
