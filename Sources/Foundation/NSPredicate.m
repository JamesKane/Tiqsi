/* SPDX-License-Identifier: BSD-2-Clause */
/* docs/lld/predicates.md §2, §3 */
#include <objc/message.h>

#include "TqPattern.h"
#include "TqPredicate.h"
#include "TqRuntime.h"

@interface TqValuePredicate : NSPredicate {
@public
    BOOL _value;
}
@end
@interface TqBlockPredicate : NSPredicate {
@public
    BOOL (^_block)(id, NSDictionary *);
}
@end

@implementation NSPredicate

+ (NSPredicate *)predicateWithFormat:(NSString *)format argumentArray:(NSArray *)arguments {
    return TqReadPredicate(format, (TqArguments){.array = arguments ? arguments : @[]});
}
+ (NSPredicate *)predicateWithFormat:(NSString *)format, ... {
    va_list list;
    va_start(list, format);
    NSPredicate *made = TqReadPredicate(format, (TqArguments){.list = &list});
    va_end(list);
    return made;
}
+ (NSPredicate *)predicateWithFormat:(NSString *)format arguments:(va_list)arguments {
    va_list list;
    va_copy(list, arguments);
    NSPredicate *made = TqReadPredicate(format, (TqArguments){.list = &list});
    va_end(list);
    return made;
}
+ (NSPredicate *)predicateWithValue:(BOOL)value {
    TqValuePredicate *made = [[[TqValuePredicate alloc] init] autorelease];
    made->_value = value;
    return made;
}
+ (NSPredicate *)predicateWithBlock:(BOOL (^)(id, NSDictionary<NSString *, id> *))block {
    TqBlockPredicate *made = [[[TqBlockPredicate alloc] init] autorelease];
    made->_block = [block copy];
    return made;
}

- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}
- (NSString *)predicateFormat { return @""; }
- (NSString *)description { return [self predicateFormat]; }
- (instancetype)predicateWithSubstitutionVariables:(NSDictionary *)variables { return (id)[self tq_with:variables]; }
- (NSPredicate *)tq_with:(NSDictionary *)variables {
    (void)variables;
    return self;
}
- (BOOL)evaluateWithObject:(id)object { return [self evaluateWithObject:object substitutionVariables:nil]; }
- (BOOL)evaluateWithObject:(id)object substitutionVariables:(NSDictionary *)variables {
    (void)object, (void)variables;
    TqRaise(TqInvalidArgument, "*** -[%s evaluateWithObject:substitutionVariables:]: a subclass must do this", class_getName([self class]));
}
- (void)allowEvaluation { _tq_locked = NO; }
- (BOOL)isEqual:(id)other {
    return self == other || ([other isKindOfClass:[NSPredicate class]] && [self class] == [other class] &&
                             [[self predicateFormat] isEqualToString:[other predicateFormat]]);
}
- (NSUInteger)hash { return [[self predicateFormat] hash]; }

@end

@implementation TqValuePredicate
- (NSArray *)tq_archivedNames { return @[_value ? @"NSTruePredicate" : @"NSFalsePredicate", @"NSPredicate", @"NSObject"]; }
- (NSString *)predicateFormat { return _value ? @"TRUEPREDICATE" : @"FALSEPREDICATE"; }
- (BOOL)evaluateWithObject:(id)object substitutionVariables:(NSDictionary *)variables {
    (void)object, (void)variables;
    return _value;
}
@end
@implementation TqBlockPredicate
- (void)dealloc {
    [_block release];
    [super dealloc];
}
- (NSString *)predicateFormat { return [NSString stringWithFormat:@"BLOCKPREDICATE(%p)", (void *)_block]; }
- (BOOL)evaluateWithObject:(id)object substitutionVariables:(NSDictionary *)variables { return _block(object, variables); }
@end

static void check(NSPredicate *self) {
    if (self->_tq_locked)
        TqRaise((CFStringRef)NSInternalInconsistencyException, "the predicate is from a secure archive, and -allowEvaluation was not sent to it");
}

/* ---- Several */

@implementation NSCompoundPredicate

+ (NSCompoundPredicate *)andPredicateWithSubpredicates:(NSArray *)parts {
    return [[[self alloc] initWithType:NSAndPredicateType subpredicates:parts] autorelease];
}
+ (NSCompoundPredicate *)orPredicateWithSubpredicates:(NSArray *)parts {
    return [[[self alloc] initWithType:NSOrPredicateType subpredicates:parts] autorelease];
}
+ (NSCompoundPredicate *)notPredicateWithSubpredicate:(NSPredicate *)part {
    return [[[self alloc] initWithType:NSNotPredicateType subpredicates:part ? @[part] : @[]] autorelease];
}
- (instancetype)initWithType:(NSCompoundPredicateType)type subpredicates:(NSArray *)parts {
    if ((self = [super init]))
        _tq_type = type, _tq_parts = [parts copy];
    return self;
}
- (void)dealloc {
    [_tq_parts release];
    [super dealloc];
}
- (NSCompoundPredicateType)compoundPredicateType { return _tq_type; }
- (NSArray *)subpredicates { return _tq_parts; }
- (NSUInteger)hash {
    NSUInteger hash = _tq_type + [_tq_parts count] * 31;
    for (NSPredicate *each in _tq_parts)
        if (![each isKindOfClass:[NSCompoundPredicate class]]) /* which could be this one, out of an archive */
            hash = hash * 17 + [each hash];
    return hash;
}
- (void)allowEvaluation {
    [super allowEvaluation];
    for (NSPredicate *each in _tq_parts)
        [each allowEvaluation];
}

- (NSString *)predicateFormat {
    if (![_tq_parts count])
        return _tq_type == NSOrPredicateType ? @"FALSEPREDICATE" : @"TRUEPREDICATE";
    NSMutableArray *texts = [NSMutableArray array];
    for (NSPredicate *each in _tq_parts) {
        bool inner = [each isKindOfClass:[NSCompoundPredicate class]] && ([_tq_parts count] > 1 || _tq_type == NSNotPredicateType) &&
                     ([[(NSCompoundPredicate *)each subpredicates] count] > 1 || [(NSCompoundPredicate *)each compoundPredicateType] == NSNotPredicateType);
        [texts addObject:inner ? [NSString stringWithFormat:@"(%@)", [each predicateFormat]] : [each predicateFormat]];
    }
    if (_tq_type == NSNotPredicateType)
        return [@"NOT " stringByAppendingString:[texts objectAtIndex:0]];
    return [texts componentsJoinedByString:_tq_type == NSAndPredicateType ? @" AND " : @" OR "];
}
- (NSPredicate *)tq_with:(NSDictionary *)variables {
    NSMutableArray *parts = [NSMutableArray array];
    for (NSPredicate *each in _tq_parts)
        [parts addObject:[each predicateWithSubstitutionVariables:variables]];
    NSCompoundPredicate *made = [[[[self class] alloc] initWithType:_tq_type subpredicates:parts] autorelease];
    made->_tq_locked = _tq_locked;
    return made;
}
- (BOOL)evaluateWithObject:(id)object substitutionVariables:(NSDictionary *)variables {
    check(self);
    bool stops_at = _tq_type == NSOrPredicateType;
    if (_tq_type == NSNotPredicateType)
        return ![[_tq_parts firstObject] evaluateWithObject:object substitutionVariables:variables];
    for (NSPredicate *each in _tq_parts)
        if ((bool)[each evaluateWithObject:object substitutionVariables:variables] == stops_at)
            return stops_at;
    return !stops_at;
}
@end

/* ---- §3 */

static const struct {
    NSPredicateOperatorType type;
    const char *text;
} operators[] = {{NSLessThanPredicateOperatorType, "<"}, {NSLessThanOrEqualToPredicateOperatorType, "<="}, {NSGreaterThanPredicateOperatorType, ">"},
    {NSGreaterThanOrEqualToPredicateOperatorType, ">="}, {NSEqualToPredicateOperatorType, "=="}, {NSNotEqualToPredicateOperatorType, "!="},
    {NSMatchesPredicateOperatorType, "MATCHES"}, {NSLikePredicateOperatorType, "LIKE"}, {NSBeginsWithPredicateOperatorType, "BEGINSWITH"},
    {NSEndsWithPredicateOperatorType, "ENDSWITH"}, {NSInPredicateOperatorType, "IN"}, {NSContainsPredicateOperatorType, "CONTAINS"},
    {NSBetweenPredicateOperatorType, "BETWEEN"}, {2000, "UTI-CONFORMS-TO"}, {2001, "UTI-EQUALS"}};

enum { ByLocale = 8 }; /* an option that has no public name */

static bool is_text(id object) { return [object isKindOfClass:[NSString class]]; }
static bool is_collection(id object) {
    return [object isKindOfClass:[NSArray class]] || [object isKindOfClass:[NSSet class]] || [object isKindOfClass:[NSOrderedSet class]];
}
static NSStringCompareOptions search_options(NSUInteger options) {
    return (options & NSCaseInsensitivePredicateOption ? NSCaseInsensitiveSearch : 0) | (options & NSDiacriticInsensitivePredicateOption ? NSDiacriticInsensitiveSearch : 0) |
           (options & NSNormalizedPredicateOption ? NSLiteralSearch : 0);
}
static NSComparisonResult order(id a, id b, NSUInteger options) {
    if (options && is_text(a) && is_text(b))
        return [a compare:b options:search_options(options) range:NSMakeRange(0, [a length]) locale:options & ByLocale ? [NSLocale currentLocale] : nil];
    return [a compare:b];
}
static bool same(id a, id b, NSUInteger options) {
    if (!a || !b)
        return a == b;
    return options && is_text(a) && is_text(b) ? order(a, b, options) == NSOrderedSame : [a isEqual:b];
}
static bool has(id collection, id member, NSUInteger options) {
    if ([collection isKindOfClass:[NSDictionary class]])
        collection = [collection allValues];
    else if (!is_collection(collection))
        TqRaise(TqInvalidArgument, "Can't use in/contains operator with collection %s (not a collection)", [[collection description] UTF8String]);
    if (!options || !is_text(member))
        return [collection containsObject:member];
    for (id each in collection)
        if (same(each, member, options))
            return true;
    return false;
}

/* A pattern with * and ? as a regular expression. */
static NSString *from_wildcards(NSString *pattern) {
    NSMutableString *result = [NSMutableString string];
    NSUInteger length = [pattern length];
    for (NSUInteger i = 0; i < length; i++) {
        unichar c = [pattern characterAtIndex:i];
        if (c == '\\' && i + 1 < length)
            c = [pattern characterAtIndex:++i];
        else if (c == '*' || c == '?') {
            [result appendString:c == '*' ? @".*" : @"."];
            continue;
        }
        [result appendString:[NSRegularExpression escapedPatternForString:[NSString stringWithCharacters:&c length:1]]];
    }
    return result;
}
static bool matches(id string, id pattern, NSUInteger options, bool wildcards) {
    if (!string || !pattern)
        return false;
    if (!is_text(string) || !is_text(pattern))
        TqRaise(TqInvalidArgument, "Can't do regex matching on object %s.", [[is_text(string) ? pattern : string description] UTF8String]);
    if (options & NSDiacriticInsensitivePredicateOption) {
        string = [string stringByFoldingWithOptions:NSDiacriticInsensitiveSearch locale:nil];
        pattern = [pattern stringByFoldingWithOptions:NSDiacriticInsensitiveSearch locale:nil];
    }
    NSString *expression = wildcards ? from_wildcards(pattern) : pattern;
    const char *error = "";
    unsigned how = (options & NSCaseInsensitivePredicateOption ? TqPatternIgnoresCase : 0) | (wildcards ? TqPatternAllLines : 0);
    TqPattern *whole = TqPatternCopyCached((CFStringRef)[NSString stringWithFormat:@"(?:%@)\\z", expression], how, &error);
    if (!whole)
        TqRaise((CFStringRef)NSInternalInconsistencyException, "Can't do regex matching, reason: Can't open pattern %s (string %s, pattern %s, case %d, canon %d)", error,
                [string UTF8String], [pattern UTF8String], options & NSCaseInsensitivePredicateOption ? 1 : 0, options & NSDiacriticInsensitivePredicateOption ? 1 : 0);
    CFRange found = TqPatternFind(whole, (CFStringRef)string, CFRangeMake(0, (CFIndex)[string length]), TqMatchAnchored);
    TqPatternRelease(whole);
    return found.location != kCFNotFound;
}

static bool compare(id a, id b, NSPredicateOperatorType type, NSUInteger options) {
    switch ((NSUInteger)type) {
    case NSEqualToPredicateOperatorType:
        return same(a, b, options);
    case NSNotEqualToPredicateOperatorType:
        return !same(a, b, options);
    case NSLessThanPredicateOperatorType:
        return a && b && order(a, b, options) < 0;
    case NSLessThanOrEqualToPredicateOperatorType:
        return a && b && order(a, b, options) <= 0;
    case NSGreaterThanPredicateOperatorType:
        return a && b && order(a, b, options) > 0;
    case NSGreaterThanOrEqualToPredicateOperatorType:
        return a && b && order(a, b, options) >= 0;
    case NSMatchesPredicateOperatorType:
        return matches(a, b, options, false);
    case NSLikePredicateOperatorType:
        return matches(a, b, options, true);
    case NSBetweenPredicateOperatorType:
        if (![b isKindOfClass:[NSArray class]] || [b count] != 2)
            TqRaise(TqInvalidArgument, "Can't use between operator with rhs %s (not an array)", [[b description] UTF8String]);
        return a && order(a, [b objectAtIndex:0], options) >= 0 && order(a, [b objectAtIndex:1], options) <= 0;
    case NSInPredicateOperatorType: { /* the other way round */
        id kept = a;
        a = b, b = kept;
    }
        __attribute__((fallthrough));
    case NSContainsPredicateOperatorType:
        if (!a || !b)
            return false;
        if (!is_text(a))
            return has(a, b, options);
        __attribute__((fallthrough));
    case NSBeginsWithPredicateOperatorType:
    case NSEndsWithPredicateOperatorType: {
        if (!a || !b)
            return false;
        if (!is_text(a) || !is_text(b))
            TqRaise(TqInvalidArgument, "Can't do a substring operation with something that isn't a string (lhs = %s rhs = %s)", [[a description] UTF8String],
                    [[b description] UTF8String]);
        NSStringCompareOptions how = search_options(options);
        if (type == NSBeginsWithPredicateOperatorType || type == NSEndsWithPredicateOperatorType)
            how |= NSAnchoredSearch | (type == NSEndsWithPredicateOperatorType ? NSBackwardsSearch : 0);
        return [a rangeOfString:b options:how range:NSMakeRange(0, [a length]) locale:options & ByLocale ? [NSLocale currentLocale] : nil].length > 0;
    }
    default: /* types of data, by their names */
        return is_text(a) && is_text(b) && [a caseInsensitiveCompare:b] == NSOrderedSame;
    }
}

@implementation NSComparisonPredicate

+ (NSComparisonPredicate *)predicateWithLeftExpression:(NSExpression *)left rightExpression:(NSExpression *)right
                                              modifier:(NSComparisonPredicateModifier)modifier type:(NSPredicateOperatorType)type
                                               options:(NSComparisonPredicateOptions)options {
    return [[[self alloc] initWithLeftExpression:left rightExpression:right modifier:modifier type:type options:options] autorelease];
}
+ (NSComparisonPredicate *)predicateWithLeftExpression:(NSExpression *)left rightExpression:(NSExpression *)right customSelector:(SEL)selector {
    return [[[self alloc] initWithLeftExpression:left rightExpression:right customSelector:selector] autorelease];
}
- (instancetype)initWithLeftExpression:(NSExpression *)left rightExpression:(NSExpression *)right modifier:(NSComparisonPredicateModifier)modifier
                                  type:(NSPredicateOperatorType)type options:(NSComparisonPredicateOptions)options {
    if ((self = [super init])) {
        _tq_left = [left retain];
        _tq_right = [right retain];
        _tq_modifier = modifier;
        _tq_operator = type;
        _tq_options = options;
    }
    return self;
}
- (instancetype)initWithLeftExpression:(NSExpression *)left rightExpression:(NSExpression *)right customSelector:(SEL)selector {
    if ((self = [self initWithLeftExpression:left rightExpression:right modifier:NSDirectPredicateModifier type:NSCustomSelectorPredicateOperatorType options:0]))
        _tq_selector = selector;
    return self;
}
- (void)dealloc {
    [_tq_left release];
    [_tq_right release];
    [super dealloc];
}
- (NSPredicateOperatorType)predicateOperatorType { return _tq_operator; }
- (NSComparisonPredicateModifier)comparisonPredicateModifier { return _tq_modifier; }
- (NSExpression *)leftExpression { return _tq_left; }
- (NSExpression *)rightExpression { return _tq_right; }
- (SEL)customSelector { return _tq_selector; }
- (NSComparisonPredicateOptions)options { return _tq_options; }
- (NSUInteger)hash { return _tq_operator * 131 + _tq_modifier + [_tq_left hash] * 3 + [_tq_right hash]; }
- (void)allowEvaluation {
    [super allowEvaluation];
    [_tq_left allowEvaluation];
    [_tq_right allowEvaluation];
}

- (NSString *)predicateFormat {
    const char *sign = _tq_selector ? sel_getName(_tq_selector) : "";
    for (size_t i = 0; i < sizeof operators / sizeof *operators; i++)
        if (operators[i].type == _tq_operator)
            sign = operators[i].text;
    char options[8] = "";
    size_t length = 0;
    if (_tq_options & 15) {
        options[length++] = '[';
        for (int i = 0; i < 4; i++)
            if (_tq_options & 1u << i)
                options[length++] = "cdnl"[i];
        options[length++] = ']';
        options[length] = 0;
    }
    return [NSString stringWithFormat:@"%s%@ %s%s %@", _tq_modifier == NSAllPredicateModifier ? "ALL " : _tq_modifier == NSAnyPredicateModifier ? "ANY " : "",
                                      _tq_left, sign, options, _tq_right];
}
- (NSPredicate *)tq_with:(NSDictionary *)variables {
    NSComparisonPredicate *made = [[[[self class] alloc] initWithLeftExpression:[_tq_left tq_with:variables] rightExpression:[_tq_right tq_with:variables]
                                                                       modifier:_tq_modifier type:_tq_operator options:_tq_options] autorelease];
    made->_tq_selector = _tq_selector;
    made->_tq_locked = _tq_locked;
    return made;
}

- (bool)tq_compare:(id)a to:(id)b {
    if (_tq_operator != NSCustomSelectorPredicateOperatorType)
        return compare(a, b, _tq_operator, _tq_options);
    return a && ((BOOL (*)(id, SEL, id))(void *)objc_msgSend)(a, _tq_selector, b);
}
- (BOOL)evaluateWithObject:(id)object substitutionVariables:(NSDictionary *)variables {
    check(self);
    NSMutableDictionary *context = variables ? [[variables mutableCopy] autorelease] : nil;
    id left = [_tq_left expressionValueWithObject:object context:context], right = [_tq_right expressionValueWithObject:object context:context];
    if (_tq_modifier == NSDirectPredicateModifier)
        return [self tq_compare:left to:right];
    if (!left)
        return NO;
    if (!is_collection(left))
        TqRaise(TqInvalidArgument, "The left hand side for an ALL or ANY operator must be either an NSArray or an NSSet.");
    bool stops_at = _tq_modifier == NSAnyPredicateModifier;
    for (id each in left)
        if ([self tq_compare:each == [NSNull null] ? nil : each to:right] == stops_at)
            return stops_at;
    return !stops_at;
}

@end

/* ---- Filtering */

static NSIndexSet *indexes(id list, NSPredicate *predicate) {
    if (!predicate)
        TqRaise(TqInvalidArgument, "nil is not a valid predicate for filtering");
    NSMutableIndexSet *found = [NSMutableIndexSet indexSet];
    NSUInteger i = 0;
    for (id each in list) {
        if ([predicate evaluateWithObject:each])
            [found addIndex:i];
        i++;
    }
    return found;
}
static NSMutableIndexSet *others(id list, NSPredicate *predicate) {
    NSMutableIndexSet *rest = [NSMutableIndexSet indexSetWithIndexesInRange:NSMakeRange(0, [list count])];
    [rest removeIndexes:indexes(list, predicate)];
    return rest;
}
@implementation NSArray (NSPredicateSupport)
- (NSArray *)filteredArrayUsingPredicate:(NSPredicate *)predicate { return [self objectsAtIndexes:indexes(self, predicate)]; }
@end
@implementation NSMutableArray (NSPredicateSupport)
- (void)filterUsingPredicate:(NSPredicate *)predicate { [self removeObjectsAtIndexes:others(self, predicate)]; }
@end
@implementation NSOrderedSet (NSPredicateSupport)
- (NSOrderedSet *)filteredOrderedSetUsingPredicate:(NSPredicate *)predicate {
    return [NSOrderedSet orderedSetWithArray:[self objectsAtIndexes:indexes(self, predicate)]];
}
@end
@implementation NSMutableOrderedSet (NSPredicateSupport)
- (void)filterUsingPredicate:(NSPredicate *)predicate { [self removeObjectsAtIndexes:others(self, predicate)]; }
@end
@implementation NSSet (NSPredicateSupport)
- (NSSet *)filteredSetUsingPredicate:(NSPredicate *)predicate {
    NSArray *all = [self allObjects];
    return [NSSet setWithArray:[all objectsAtIndexes:indexes(all, predicate)]];
}
@end
@implementation NSMutableSet (NSPredicateSupport)
- (void)filterUsingPredicate:(NSPredicate *)predicate { [self setSet:[self filteredSetUsingPredicate:predicate]]; }
@end
