/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/predicates.md §2, §4 */
#include <math.h>
#include <stdlib.h>
#include <string.h>

#include "TqPredicate.h"
#include "TqRuntime.h"

/* ---- §4: the functions */

typedef id (*Compute)(NSArray *arguments);

static bool is_whole(id value) { return [value isKindOfClass:[NSNumber class]] && !strchr("df", *[value objCType]); }
static NSNumber *number(id value) {
    if ([value isKindOfClass:[NSNumber class]])
        return value;
    TqRaise(TqInvalidArgument, "incompatible parameters passed to mathematical function");
}
static id arg(NSArray *arguments, NSUInteger i) {
    id value = [arguments objectAtIndex:i];
    return value == [NSNull null] ? nil : value;
}
/* The members of a collection, or the arguments themselves. */
static id<NSFastEnumeration> members(NSArray *arguments) {
    id first = [arguments count] == 1 ? arg(arguments, 0) : arguments;
    if (!first)
        return @[];
    return [first respondsToSelector:@selector(countByEnumeratingWithState:objects:count:)] ? first : arguments;
}
static NSArray *numbers(NSArray *arguments) {
    NSMutableArray *all = [NSMutableArray array];
    for (id each in members(arguments))
        if (each != [NSNull null])
            [all addObject:number(each)];
    return [all sortedArrayUsingSelector:@selector(compare:)];
}

#define REAL(NAME, EXPRESSION)                                                                      \
    static id NAME(NSArray *arguments) {                                                            \
        id value = arg(arguments, 0);                                                               \
        if (!value)                                                                                 \
            return nil;                                                                             \
        double x = [number(value) doubleValue];                                                     \
        return [NSNumber numberWithDouble:EXPRESSION];                                              \
    }
REAL(f_sqrt, sqrt(x))
REAL(f_log, log10(x))
REAL(f_ln, log(x))
REAL(f_exp, exp(x))
#define KEEPS(NAME, EXPRESSION, WHOLE)                                                              \
    static id NAME(NSArray *arguments) {                                                            \
        id value = arg(arguments, 0);                                                               \
        if (!value)                                                                                 \
            return nil;                                                                             \
        double x = [number(value) doubleValue];                                                     \
        long long n = [value longLongValue];                                                        \
        return is_whole(value) ? [NSNumber numberWithLongLong:WHOLE] : [NSNumber numberWithDouble:EXPRESSION]; \
    }
KEEPS(f_floor, floor(x), n)
KEEPS(f_ceiling, ceil(x), n)
KEEPS(f_trunc, trunc(x), n)
KEEPS(f_abs, fabs(x), n < 0 ? -n : n)

/* Whole numbers wrap around instead of overflowing. */
#define TWO(NAME, WHOLE, EXPRESSION)                                                                \
    static id NAME(NSArray *arguments) {                                                            \
        id p = arg(arguments, 0), q = arg(arguments, 1);                                            \
        if (!p || !q)                                                                               \
            return nil;                                                                             \
        if (is_whole(number(p)) && is_whole(number(q))) {                                           \
            unsigned long long a = [p unsignedLongLongValue], b = [q unsignedLongLongValue];        \
            return [NSNumber numberWithLongLong:(long long)(WHOLE)];                                \
        }                                                                                           \
        double a = [p doubleValue], b = [q doubleValue];                                            \
        return [NSNumber numberWithDouble:EXPRESSION];                                              \
    }
static unsigned long long divide(unsigned long long a, unsigned long long b, bool rest) {
    long long p = (long long)a, q = (long long)b;
    if (!q)
        return 0;
    if (q == -1) /* the least number has no opposite */
        return rest ? 0 : 0 - a;
    return (unsigned long long)(rest ? p % q : p / q);
}
TWO(f_add, a + b, a + b)
TWO(f_subtract, a - b, a - b)
TWO(f_multiply, a * b, a * b)
TWO(f_divide, divide(a, b, false), a / b)
TWO(f_modulus, divide(a, b, true), fmod(a, b))
TWO(f_and, a & b, (double)((long long)a & (long long)b))
TWO(f_or, a | b, (double)((long long)a | (long long)b))
TWO(f_xor, a ^ b, (double)((long long)a ^ (long long)b))
static unsigned long long shift(unsigned long long a, unsigned long long b, bool left) { return b > 63 ? 0 : left ? a << b : a >> b; }
TWO(f_left, shift(a, b, true), (double)shift((unsigned long long)(long long)a, (unsigned long long)(long long)b, true))
TWO(f_right, shift(a, b, false), (double)shift((unsigned long long)(long long)a, (unsigned long long)(long long)b, false))
static id f_power(NSArray *arguments) {
    id p = arg(arguments, 0), q = arg(arguments, 1);
    return p && q ? [NSNumber numberWithDouble:pow([number(p) doubleValue], [number(q) doubleValue])] : nil;
}
static id f_complement(NSArray *arguments) {
    id value = arg(arguments, 0);
    return value ? [NSNumber numberWithLongLong:~[number(value) longLongValue]] : nil;
}

static id f_count(NSArray *arguments) {
    id value = arg(arguments, 0);
    return [NSNumber numberWithUnsignedInteger:[value respondsToSelector:@selector(count)] ? [value count] : value ? [arguments count] : 0];
}
static id f_sum(NSArray *arguments) {
    id sum = [NSNumber numberWithInt:0];
    for (id each in numbers(arguments))
        sum = f_add(@[sum, each]);
    return sum;
}
static id f_average(NSArray *arguments) {
    NSArray *all = numbers(arguments);
    return [all count] ? [NSNumber numberWithDouble:[f_sum(@[all]) doubleValue] / (double)[all count]] : [NSNumber numberWithInt:0];
}
static id most(NSArray *arguments, NSComparisonResult wanted) {
    id best = nil;
    for (id each in members(arguments))
        if (each != [NSNull null] && (!best || [each compare:best] == wanted))
            best = each;
    return best;
}
static id f_max(NSArray *arguments) { return most(arguments, NSOrderedDescending); }
static id f_min(NSArray *arguments) { return most(arguments, NSOrderedAscending); }
static id f_median(NSArray *arguments) {
    NSArray *all = numbers(arguments);
    NSUInteger count = [all count];
    if (!count)
        return nil;
    if (count % 2)
        return [all objectAtIndex:count / 2];
    return [NSNumber numberWithDouble:([[all objectAtIndex:count / 2 - 1] doubleValue] + [[all objectAtIndex:count / 2] doubleValue]) / 2];
}
static id f_mode(NSArray *arguments) {
    NSMutableArray *best = [NSMutableArray array];
    NSUInteger times = 0, run = 0;
    id last = nil;
    for (NSNumber *each in numbers(arguments)) {
        run = [each isEqual:last] ? run + 1 : 1;
        last = each;
        if (run > times)
            [best removeAllObjects], times = run;
        if (run == times)
            [best addObject:each];
    }
    return best;
}
static id f_deviation(NSArray *arguments) {
    NSArray *all = numbers(arguments);
    double mean = [f_average(@[all]) doubleValue], sum = 0;
    for (NSNumber *each in all)
        sum += ([each doubleValue] - mean) * ([each doubleValue] - mean);
    return [NSNumber numberWithDouble:[all count] ? sqrt(sum / (double)[all count]) : 0];
}
static uint32_t dice(void) {
    static unsigned short state[3];
    static bool begun;
    if (!begun)
        begun = true, state[0] = (unsigned short)CFAbsoluteTimeGetCurrent(), state[1] = (unsigned short)(uintptr_t)&state;
    return (uint32_t)nrand48(state);
}
static id f_random(NSArray *arguments) {
    (void)arguments;
    return [NSNumber numberWithDouble:(double)dice() / 2147483648.0];
}
static id f_random_below(NSArray *arguments) {
    long long below = [number(arg(arguments, 0)) longLongValue];
    return [NSNumber numberWithLongLong:below > 0 ? dice() % below : 0];
}
static id f_now(NSArray *arguments) {
    (void)arguments;
    return [NSDate date];
}
static NSString *text(id value) {
    if (value && ![value isKindOfClass:[NSString class]])
        TqRaise(TqInvalidArgument, "incompatible parameters passed to string function");
    return value;
}
static id f_uppercase(NSArray *arguments) { return [text(arg(arguments, 0)) uppercaseString]; }
static id f_lowercase(NSArray *arguments) { return [text(arg(arguments, 0)) lowercaseString]; }
static id f_canonical(NSArray *arguments) {
    return [text(arg(arguments, 0)) stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch locale:nil];
}
static id f_length(NSArray *arguments) { return [NSNumber numberWithUnsignedInteger:[text(arg(arguments, 0)) length]]; }
static id f_same(NSArray *arguments) { return arg(arguments, 0); }
static id f_distance(NSArray *arguments) {
    (void)arguments;
    TqRaise((CFStringRef)NSInternalInconsistencyException, "Can't calculate distance unless CLLocation is linked.");
}
static id f_cast(NSArray *arguments) { return TqCastObject(arg(arguments, 0), arg(arguments, 1)); }
static id f_object(NSArray *arguments) {
    id from = arg(arguments, 0), index = arg(arguments, 1);
    if (!from)
        return nil;
    if ([from isKindOfClass:[NSDictionary class]])
        return [from objectForKey:index];
    if ([index isEqual:@"FIRST"])
        return [from firstObject];
    if ([index isEqual:@"LAST"])
        return [from lastObject];
    if ([index isEqual:@"SIZE"])
        return f_count(@[from]);
    return [from objectAtIndex:[number(index) unsignedIntegerValue]];
}

static const struct {
    const char *name, *sign; /* sign for one that stands between its arguments */
    Compute compute;
} functions[] = {
    {"add:to:", "+", f_add}, {"from:subtract:", "-", f_subtract}, {"multiply:by:", "*", f_multiply}, {"divide:by:", "/", f_divide},
    {"modulus:by:", NULL, f_modulus}, {"raise:toPower:", "**", f_power}, {"bitwiseAnd:with:", "&", f_and}, {"bitwiseOr:with:", "|", f_or},
    {"bitwiseXor:with:", "^", f_xor}, {"leftshift:by:", "<<", f_left}, {"rightshift:by:", ">>", f_right}, {"onesComplement:", NULL, f_complement},
    {"sum:", NULL, f_sum}, {"count:", NULL, f_count}, {"min:", NULL, f_min}, {"max:", NULL, f_max}, {"average:", NULL, f_average},
    {"median:", NULL, f_median}, {"mode:", NULL, f_mode}, {"stddev:", NULL, f_deviation}, {"sqrt:", NULL, f_sqrt}, {"log:", NULL, f_log},
    {"ln:", NULL, f_ln}, {"exp:", NULL, f_exp}, {"floor:", NULL, f_floor}, {"ceiling:", NULL, f_ceiling}, {"abs:", NULL, f_abs},
    {"trunc:", NULL, f_trunc}, {"random", NULL, f_random}, {"random:", NULL, f_random_below}, {"now", NULL, f_now}, {"uppercase:", NULL, f_uppercase},
    {"lowercase:", NULL, f_lowercase}, {"canonical:", NULL, f_canonical}, {"length:", NULL, f_length}, {"noindex:", NULL, f_same},
    {"distanceToLocation:fromLocation:", NULL, f_distance}, {"castObject:toType:", NULL, f_cast}, {"objectFrom:withIndex:", NULL, f_object},
};
enum { Functions = sizeof functions / sizeof *functions };
static int function_at(NSString *name) {
    const char *text = [name UTF8String];
    for (int i = 0; i < Functions && text; i++)
        if (!strcmp(functions[i].name, text))
            return i;
    return -1;
}
NSString *TqFunctionNamed(NSString *name, NSUInteger count) {
    if (count && [name rangeOfString:@":"].location == NSNotFound)
        name = [name stringByAppendingString:@":"];
    /* One that has a single parameter takes any number, as max(a, b). */
    return function_at(name) >= 0 ? name : nil;
}

id TqCastObject(id object, NSString *type) {
    Class class = NSClassFromString(type);
    if (!class)
        TqRaise(TqInvalidArgument, "Don't know how to cast to %s", [type UTF8String]);
    if (!object || [object isKindOfClass:class])
        return object;
    if (class == [NSString class])
        return [object isKindOfClass:[NSNumber class]] ? [object stringValue] : [object description];
    if (class == [NSNumber class]) {
        if ([object isKindOfClass:[NSDate class]])
            return [NSNumber numberWithDouble:[object timeIntervalSinceReferenceDate]];
        NSScanner *scanner = [NSScanner scannerWithString:text(object)];
        long long whole;
        double real;
        if ([scanner scanLongLong:&whole] && [scanner isAtEnd])
            return [NSNumber numberWithLongLong:whole];
        [scanner setScanLocation:0];
        return [scanner scanDouble:&real] ? [NSNumber numberWithDouble:real] : nil;
    }
    if (class == [NSDate class])
        return [NSDate dateWithTimeIntervalSinceReferenceDate:[number(object) doubleValue]];
    if (class == [NSUUID class])
        return [[[NSUUID alloc] initWithUUIDString:text(object)] autorelease];
    if (class == [NSArray class] && [object respondsToSelector:@selector(allObjects)])
        return [object allObjects];
    if (class == [NSSet class] && [object isKindOfClass:[NSArray class]])
        return [NSSet setWithArray:object];
    TqRaise(TqInvalidArgument, "Don't know how to cast %s to %s", object_getClassName(object), [type UTF8String]);
}

/* ---- Making them */

@implementation NSExpression

static NSExpression *make(NSExpressionType type, id value) {
    NSExpression *made = [[[NSExpression alloc] initWithExpressionType:type] autorelease];
    made->_tq_value = [value retain];
    return made;
}
- (instancetype)initWithExpressionType:(NSExpressionType)type {
    if ((self = [super init]))
        _tq_type = type;
    return self;
}
- (void)dealloc {
    [_tq_operand release];
    [_tq_other release];
    [_tq_value release];
    [_tq_arguments release];
    [_tq_predicate release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}

+ (NSExpression *)expressionWithFormat:(NSString *)format argumentArray:(NSArray *)arguments {
    return TqReadExpression(format, (TqArguments){.array = arguments ? arguments : @[]});
}
+ (NSExpression *)expressionWithFormat:(NSString *)format, ... {
    va_list list;
    va_start(list, format);
    NSExpression *made = TqReadExpression(format, (TqArguments){.list = &list});
    va_end(list);
    return made;
}
+ (NSExpression *)expressionWithFormat:(NSString *)format arguments:(va_list)arguments {
    va_list list;
    va_copy(list, arguments);
    NSExpression *made = TqReadExpression(format, (TqArguments){.list = &list});
    va_end(list);
    return made;
}

+ (NSExpression *)expressionForConstantValue:(id)object { return make(NSConstantValueExpressionType, object); }
+ (NSExpression *)expressionForEvaluatedObject { return make(NSEvaluatedObjectExpressionType, nil); }
+ (NSExpression *)expressionForVariable:(NSString *)name { return make(NSVariableExpressionType, [[name copy] autorelease]); }
+ (NSExpression *)expressionForKeyPath:(NSString *)path {
    if (![path isKindOfClass:[NSString class]])
        TqRaise(TqInvalidArgument, "Invalid parameter not satisfying: [keyPath isKindOfClass:[NSString class]]");
    return [self tq_keyPath:path of:nil];
}
+ (NSExpression *)tq_keyPath:(NSString *)path of:(NSExpression *)operand {
    NSExpression *made = make(NSKeyPathExpressionType, [[path copy] autorelease]);
    made->_tq_operand = [operand retain];
    return made;
}
+ (NSExpression *)tq_symbol:(NSString *)name {
    NSExpression *made = make(NSConstantValueExpressionType, name);
    made->_tq_other = [@"symbol" retain];
    return made;
}
+ (NSExpression *)expressionForFunction:(NSString *)name arguments:(NSArray *)arguments {
    if (function_at(name) < 0)
        TqRaise(TqInvalidArgument, "Unable to parse function name '%s' into supported selector (%s) ", [name UTF8String], [name UTF8String]);
    NSExpression *made = make(NSFunctionExpressionType, [[name copy] autorelease]);
    made->_tq_arguments = [arguments ? arguments : @[] copy];
    return made;
}
+ (NSExpression *)expressionForFunction:(NSExpression *)target selectorName:(NSString *)name arguments:(NSArray *)arguments {
    NSExpression *made = make(NSFunctionExpressionType, [[name copy] autorelease]);
    made->_tq_operand = [target retain];
    made->_tq_arguments = [arguments ? arguments : @[] copy];
    return made;
}
+ (NSExpression *)expressionForAggregate:(NSArray *)parts {
    NSExpression *made = make(NSAggregateExpressionType, nil);
    made->_tq_arguments = [parts copy];
    return made;
}
static NSExpression *of_two(NSExpressionType type, NSExpression *left, NSExpression *right) {
    NSExpression *made = make(type, nil);
    made->_tq_operand = [left retain];
    made->_tq_other = [right retain];
    return made;
}
+ (NSExpression *)expressionForUnionSet:(NSExpression *)left with:(NSExpression *)right { return of_two(NSUnionSetExpressionType, left, right); }
+ (NSExpression *)expressionForIntersectSet:(NSExpression *)left with:(NSExpression *)right { return of_two(NSIntersectSetExpressionType, left, right); }
+ (NSExpression *)expressionForMinusSet:(NSExpression *)left with:(NSExpression *)right { return of_two(NSMinusSetExpressionType, left, right); }
+ (NSExpression *)expressionForSubquery:(NSExpression *)collection usingIteratorVariable:(NSString *)variable predicate:(NSPredicate *)predicate {
    NSExpression *made = make(NSSubqueryExpressionType, [[variable copy] autorelease]);
    made->_tq_operand = [collection retain];
    made->_tq_predicate = [predicate retain];
    return made;
}
+ (NSExpression *)expressionForAnyKey { return make(NSAnyKeyExpressionType, nil); }
+ (NSExpression *)expressionForBlock:(id (^)(id, NSArray<NSExpression *> *, NSMutableDictionary *))block arguments:(NSArray *)arguments {
    NSExpression *made = make(NSBlockExpressionType, [[block copy] autorelease]);
    made->_tq_arguments = [arguments copy];
    return made;
}
+ (NSExpression *)expressionForConditional:(NSPredicate *)predicate trueExpression:(NSExpression *)yes falseExpression:(NSExpression *)no {
    NSExpression *made = of_two(NSConditionalExpressionType, yes, no);
    made->_tq_predicate = [predicate retain];
    return made;
}

/* ---- What they are */

static _Noreturn void not_its_own(NSExpression *self, SEL _cmd) {
    TqRaise(TqInvalidArgument, "*** -[%s %s]: an expression of type %lu has none", class_getName([self class]), sel_getName(_cmd), (unsigned long)self->_tq_type);
}
#define ONLY(TYPES, VALUE)                                                                          \
    NSExpressionType type = _tq_type;                                                               \
    if (!(TYPES))                                                                                   \
        not_its_own(self, _cmd);                                                                    \
    return VALUE
- (NSExpressionType)expressionType { return _tq_type; }
- (id)constantValue { ONLY(type == NSConstantValueExpressionType, _tq_value); }
- (NSString *)keyPath { ONLY(type == NSKeyPathExpressionType, _tq_value); }
- (NSString *)variable { ONLY(type == NSVariableExpressionType || type == NSSubqueryExpressionType, _tq_value); }
- (NSString *)function {
    ONLY(type == NSFunctionExpressionType || type == NSKeyPathExpressionType,
         type == NSFunctionExpressionType ? _tq_value : [_tq_value rangeOfString:@"."].length ? @"valueForKeyPath:" : @"valueForKey:");
}
- (NSExpression *)operand {
    ONLY(type == NSFunctionExpressionType || type == NSKeyPathExpressionType, _tq_operand ? _tq_operand : [NSExpression expressionForEvaluatedObject]);
}
- (NSArray *)arguments {
    ONLY(type == NSFunctionExpressionType || type == NSBlockExpressionType || type == NSKeyPathExpressionType,
         type == NSKeyPathExpressionType ? @[[NSExpression expressionForConstantValue:_tq_value]] : _tq_arguments);
}
- (id)collection { ONLY(type == NSAggregateExpressionType || type == NSSubqueryExpressionType, type == NSAggregateExpressionType ? _tq_arguments : _tq_operand); }
- (NSPredicate *)predicate { ONLY(type == NSSubqueryExpressionType || type == NSConditionalExpressionType, _tq_predicate); }
- (NSExpression *)leftExpression { ONLY(type >= NSUnionSetExpressionType && type <= NSMinusSetExpressionType, _tq_operand); }
- (NSExpression *)rightExpression { ONLY(type >= NSUnionSetExpressionType && type <= NSMinusSetExpressionType, _tq_other); }
- (NSExpression *)trueExpression { ONLY(type == NSConditionalExpressionType, _tq_operand); }
- (NSExpression *)falseExpression { ONLY(type == NSConditionalExpressionType, _tq_other); }
- (id (^)(id, NSArray<NSExpression *> *, NSMutableDictionary *))expressionBlock { ONLY(type == NSBlockExpressionType, _tq_value); }
- (void)allowEvaluation {
    _tq_locked = NO;
    [_tq_operand allowEvaluation];
    if (_tq_type != NSConstantValueExpressionType)
        [_tq_other allowEvaluation];
    [_tq_predicate allowEvaluation];
    for (NSExpression *each in _tq_arguments)
        [each allowEvaluation];
}

- (BOOL)isEqual:(id)other {
    if (self == other)
        return YES;
    if (![other isKindOfClass:[NSExpression class]])
        return NO;
    NSExpression *that = other;
#define SAME(PART) (PART == that->PART || [PART isEqual:that->PART])
    return _tq_type == that->_tq_type && SAME(_tq_value) && SAME(_tq_operand) && SAME(_tq_other) && SAME(_tq_arguments) && SAME(_tq_predicate);
}
/* Not of what is within: an archive can hold a predicate that is within itself. */
- (NSUInteger)hash {
    bool plain = [_tq_value isKindOfClass:[NSString class]] || [_tq_value isKindOfClass:[NSNumber class]];
    return _tq_type * 31 + (plain ? [_tq_value hash] : 0) + [_tq_operand expressionType] * 7 + [_tq_arguments count];
}

/* ---- Their value */

static NSSet *set_of(id value) {
    if (!value)
        return [NSSet set];
    if ([value isKindOfClass:[NSSet class]])
        return value;
    if ([value isKindOfClass:[NSArray class]])
        return [NSSet setWithArray:value];
    if ([value isKindOfClass:[NSOrderedSet class]])
        return [value set];
    TqRaise(TqInvalidArgument, "Can't evaluate set expression; the operand %s is no collection", [[value description] UTF8String]);
}
static NSArray *values(NSArray *expressions, id object, NSMutableDictionary *context) {
    NSMutableArray *all = [NSMutableArray array];
    for (NSExpression *each in expressions) {
        id value = [each expressionValueWithObject:object context:context];
        [all addObject:value ? value : [NSNull null]];
    }
    return all;
}
static id send(id target, NSString *name, NSArray *arguments) {
    SEL selector = NSSelectorFromString(name);
    if (!target)
        return nil;
    NSMethodSignature *signature = [target methodSignatureForSelector:selector];
    if (!signature)
        [target doesNotRecognizeSelector:selector];
    if ([signature numberOfArguments] != [arguments count] + 2 || *[signature methodReturnType] != '@')
        TqRaise(TqInvalidArgument, "Can't evaluate function: %s takes other arguments than objects, or returns none", [name UTF8String]);
    NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:signature];
    [invocation setSelector:selector];
    for (NSUInteger i = 0; i < [arguments count]; i++) {
        id value = arg(arguments, i);
        if (*[signature getArgumentTypeAtIndex:i + 2] != '@')
            TqRaise(TqInvalidArgument, "Can't evaluate function: %s takes other arguments than objects, or returns none", [name UTF8String]);
        [invocation setArgument:&value atIndex:(NSInteger)i + 2];
    }
    [invocation invokeWithTarget:target];
    id result = nil;
    [invocation getReturnValue:&result];
    return result;
}

- (id)expressionValueWithObject:(id)object context:(NSMutableDictionary *)context {
    if (_tq_locked)
        TqRaise((CFStringRef)NSInternalInconsistencyException, "the expression is from a secure archive, and -allowEvaluation was not sent to it");
    switch ((NSExpressionType)_tq_type) {
    case NSConstantValueExpressionType:
        return _tq_value;
    case NSEvaluatedObjectExpressionType:
        return object;
    case NSVariableExpressionType: {
        id value = [context objectForKey:_tq_value];
        if (!value)
            TqRaise(TqInvalidArgument, "Can't get value for '%s' in bindings %s.", [_tq_value UTF8String], [[context ? context : @{} description] UTF8String]);
        return value == [NSNull null] ? nil : value;
    }
    case NSKeyPathExpressionType:
        return [_tq_operand ? [_tq_operand expressionValueWithObject:object context:context] : object valueForKeyPath:_tq_value];
    case NSFunctionExpressionType: {
        NSArray *arguments = values(_tq_arguments, object, context);
        if (_tq_operand)
            return send([_tq_operand expressionValueWithObject:object context:context], _tq_value, arguments);
        return functions[function_at(_tq_value)].compute(arguments);
    }
    case NSAggregateExpressionType:
        return values(_tq_arguments, object, context);
    case NSUnionSetExpressionType:
    case NSIntersectSetExpressionType:
    case NSMinusSetExpressionType: {
        NSMutableSet *result = [[set_of([_tq_operand expressionValueWithObject:object context:context]) mutableCopy] autorelease];
        NSSet *other = set_of([_tq_other expressionValueWithObject:object context:context]);
        if (_tq_type == NSUnionSetExpressionType)
            [result unionSet:other];
        else if (_tq_type == NSIntersectSetExpressionType)
            [result intersectSet:other];
        else
            [result minusSet:other];
        return result;
    }
    case NSSubqueryExpressionType: {
        id collection = [_tq_operand expressionValueWithObject:object context:context];
        NSMutableDictionary *inner = [NSMutableDictionary dictionaryWithDictionary:context];
        NSMutableArray *found = [NSMutableArray array];
        for (id each in collection) {
            [inner setObject:each forKey:_tq_value];
            if ([_tq_predicate evaluateWithObject:object substitutionVariables:inner])
                [found addObject:each];
        }
        return found;
    }
    case NSAnyKeyExpressionType:
        not_its_own(self, _cmd);
    case NSBlockExpressionType:
        return ((id (^)(id, NSArray *, NSMutableDictionary *))_tq_value)(object, _tq_arguments, context);
    case NSConditionalExpressionType:
        return [[_tq_predicate evaluateWithObject:object substitutionVariables:context] ? _tq_operand : _tq_other expressionValueWithObject:object context:context];
    }
    return nil;
}

- (NSExpression *)tq_with:(NSDictionary *)variables {
    if (_tq_type == NSVariableExpressionType) {
        id value = [variables objectForKey:_tq_value];
        if (!value)
            return self;
        return [value isKindOfClass:[NSExpression class]] ? value : [NSExpression expressionForConstantValue:value == [NSNull null] ? nil : value];
    }
    NSExpression *made = make(_tq_type, _tq_value);
    made->_tq_operand = [[_tq_operand tq_with:variables] retain];
    made->_tq_other = [[_tq_other tq_with:variables] retain];
    made->_tq_predicate = [[_tq_predicate tq_with:variables] retain];
    if (_tq_arguments) {
        NSMutableArray *all = [NSMutableArray array];
        for (NSExpression *each in _tq_arguments)
            [all addObject:[each tq_with:variables]];
        made->_tq_arguments = [all copy];
    }
    return made;
}

/* ---- §2: their text */

static NSString *constant_text(id value) {
    if (!value)
        return @"nil";
    if ([value isKindOfClass:[NSString class]]) {
        NSString *escaped = [[value stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"] stringByReplacingOccurrencesOfString:@"\"" withString:@"\\\""];
        return [NSString stringWithFormat:@"\"%@\"", escaped];
    }
    if ([value isKindOfClass:[NSNumber class]])
        return CFGetTypeID((CFTypeRef)value) == CFBooleanGetTypeID() ? ([value boolValue] ? @"1" : @"0") : [value description];
    if ([value isKindOfClass:[NSDate class]])
        return [NSString stringWithFormat:@"CAST(%f, \"NSDate\")", [value timeIntervalSinceReferenceDate]];
    if ([value isKindOfClass:[NSArray class]] || [value isKindOfClass:[NSSet class]] || [value isKindOfClass:[NSOrderedSet class]]) {
        NSMutableArray *parts = [NSMutableArray array];
        for (id each in value)
            [parts addObject:constant_text(each)];
        return [NSString stringWithFormat:@"{%@}", [parts componentsJoinedByString:@", "]];
    }
    return [value description];
}
static bool is_word(NSString *text) {
    static const char *const words[] = {"AND", "OR", "NOT", "IN", "LIKE", "MATCHES", "CONTAINS", "BEGINSWITH", "ENDSWITH", "BETWEEN", "ANY", "ALL",
        "SOME", "NONE", "NIL", "NULL", "TRUE", "FALSE", "YES", "NO", "SELF", "TRUEPREDICATE", "FALSEPREDICATE", "FIRST", "LAST", "SIZE", "CAST",
        "SUBQUERY", "FUNCTION", "TERNARY"};
    for (size_t i = 0; i < sizeof words / sizeof *words; i++)
        if (!strcasecmp([text UTF8String], words[i]))
            return true;
    return false;
}
static NSString *path_text(NSString *path) {
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *each in [path componentsSeparatedByString:@"."])
        [parts addObject:is_word(each) ? [@"#" stringByAppendingString:each] : each];
    return [parts componentsJoinedByString:@"."];
}
- (NSString *)tq_inner {
    if (_tq_type == NSFunctionExpressionType && !_tq_operand && [_tq_arguments count] == 2 && functions[function_at(_tq_value)].sign)
        return [NSString stringWithFormat:@"(%@)", self];
    return [self description];
}
static NSString *list_text(NSArray *parts) {
    NSMutableArray *texts = [NSMutableArray array];
    for (NSExpression *each in parts)
        [texts addObject:[each description]];
    return [texts componentsJoinedByString:@", "];
}
- (NSString *)description {
    switch ((NSExpressionType)_tq_type) {
    case NSConstantValueExpressionType:
        return constant_text(_tq_value);
    case NSEvaluatedObjectExpressionType:
        return @"SELF";
    case NSVariableExpressionType:
        return [@"$" stringByAppendingString:_tq_value];
    case NSKeyPathExpressionType:
        return _tq_operand ? [NSString stringWithFormat:@"%@.%@", [_tq_operand tq_inner], path_text(_tq_value)] : path_text(_tq_value);
    case NSFunctionExpressionType: {
        if (_tq_operand) {
            NSString *rest = [_tq_arguments count] ? [@" , " stringByAppendingString:list_text(_tq_arguments)] : @"";
            return [NSString stringWithFormat:@"FUNCTION(%@, \"%@\"%@)", _tq_operand, _tq_value, rest];
        }
        id first = [_tq_arguments firstObject], last = [_tq_arguments lastObject];
        const char *sign = functions[function_at(_tq_value)].sign;
        if (sign && [_tq_arguments count] == 2)
            return [NSString stringWithFormat:@"%@ %s %@", [first tq_inner], sign, [last tq_inner]];
        if ([_tq_value isEqualToString:@"onesComplement:"])
            return [@"~" stringByAppendingString:[first tq_inner]];
        if ([_tq_value isEqualToString:@"castObject:toType:"])
            return [NSString stringWithFormat:@"CAST(%@, %@)", first, last];
        if ([_tq_value isEqualToString:@"objectFrom:withIndex:"]) {
            NSString *index = [last description];
            for (NSString *each in @[@"FIRST", @"LAST", @"SIZE"])
                if ([last expressionType] == NSConstantValueExpressionType && [[last constantValue] isEqual:each])
                    index = each;
            return [NSString stringWithFormat:@"%@[%@]", [first tq_inner], index];
        }
        return [NSString stringWithFormat:@"%@(%@)", _tq_value, list_text(_tq_arguments)];
    }
    case NSAggregateExpressionType:
        return [NSString stringWithFormat:@"{%@}", list_text(_tq_arguments)];
    case NSUnionSetExpressionType:
        return [NSString stringWithFormat:@"%@ UNION %@", [_tq_operand tq_inner], [_tq_other tq_inner]];
    case NSIntersectSetExpressionType:
        return [NSString stringWithFormat:@"%@ INTERSECT %@", [_tq_operand tq_inner], [_tq_other tq_inner]];
    case NSMinusSetExpressionType:
        return [NSString stringWithFormat:@"%@ MINUS %@", [_tq_operand tq_inner], [_tq_other tq_inner]];
    case NSSubqueryExpressionType:
        return [NSString stringWithFormat:@"SUBQUERY(%@, $%@, %@)", _tq_operand, _tq_value, [_tq_predicate predicateFormat]];
    case NSAnyKeyExpressionType:
        return @"ANYKEY";
    case NSBlockExpressionType:
        return [NSString stringWithFormat:@"BLOCK(%p, %@)", (void *)_tq_value, _tq_arguments];
    case NSConditionalExpressionType:
        return [NSString stringWithFormat:@"TERNARY(%@, %@, %@)", [_tq_predicate predicateFormat], _tq_operand, _tq_other];
    }
    return [super description];
}

@end
