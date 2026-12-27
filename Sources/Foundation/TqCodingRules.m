/* SPDX-License-Identifier: BSD-2-Clause */
/* Predicates and expressions in archives, whose kinds have the names that Apple's have there (docs/lld/keyed-archives.md §2, §6). */
#include "TqArchive.h"
#include "TqPredicate.h"
#include "TqRuntime.h"

/* ---- What compares, which is an object of its own there */

@interface TqPredicateOperator : NSObject <NSSecureCoding> {
@public
    NSUInteger _type, _modifier, _options;
    SEL _selector;
}
@end
@implementation TqPredicateOperator
static bool has_flags(NSUInteger type) {
    return (type >= NSMatchesPredicateOperatorType && type <= NSInPredicateOperatorType) || type == NSContainsPredicateOperatorType;
}
- (NSArray *)tq_archivedNames {
    switch (_type) {
    case NSEqualToPredicateOperatorType:
    case NSNotEqualToPredicateOperatorType: return @[@"NSEqualityPredicateOperator", @"NSPredicateOperator", @"NSObject"];
    case NSMatchesPredicateOperatorType: return @[@"NSMatchingPredicateOperator", @"NSStringPredicateOperator", @"NSPredicateOperator", @"NSObject"];
    case NSLikePredicateOperatorType:
        return @[@"NSLikePredicateOperator", @"NSMatchingPredicateOperator", @"NSStringPredicateOperator", @"NSPredicateOperator", @"NSObject"];
    case NSBeginsWithPredicateOperatorType:
    case NSEndsWithPredicateOperatorType: return @[@"NSSubstringPredicateOperator", @"NSStringPredicateOperator", @"NSPredicateOperator", @"NSObject"];
    case NSInPredicateOperatorType:
    case NSContainsPredicateOperatorType: return @[@"NSInPredicateOperator", @"NSPredicateOperator", @"NSObject"];
    case NSCustomSelectorPredicateOperatorType: return @[@"NSCustomPredicateOperator", @"NSPredicateOperator", @"NSObject"];
    case NSBetweenPredicateOperatorType: return @[@"NSBetweenPredicateOperator", @"NSPredicateOperator", @"NSObject"];
    default: return @[@"NSComparisonPredicateOperator", @"NSPredicateOperator", @"NSObject"];
    }
}
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    [coder encodeInteger:(NSInteger)_modifier forKey:@"NSModifier"];
    [coder encodeInteger:(NSInteger)_type forKey:@"NSOperatorType"];
    if (has_flags(_type))
        [coder encodeInteger:(NSInteger)_options forKey:@"NSFlags"];
    else if (_type <= NSNotEqualToPredicateOperatorType)
        [coder encodeInteger:(NSInteger)_options forKey:@"NSOptions"];
    if (_type <= NSGreaterThanOrEqualToPredicateOperatorType)
        [coder encodeInteger:(NSInteger)_type forKey:@"NSVariant"];
    else if (_type <= NSNotEqualToPredicateOperatorType)
        [coder encodeBool:_type == NSNotEqualToPredicateOperatorType forKey:@"NSNegate"];
    else if (_type == NSBeginsWithPredicateOperatorType || _type == NSEndsWithPredicateOperatorType)
        [coder encodeInteger:_type == NSEndsWithPredicateOperatorType forKey:@"NSPosition"];
    else if (_type == NSCustomSelectorPredicateOperatorType)
        [coder encodeObject:NSStringFromSelector(_selector) forKey:@"NSSelectorName"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    self = [self init];
    _modifier = (NSUInteger)[coder decodeIntegerForKey:@"NSModifier"];
    _type = (NSUInteger)[coder decodeIntegerForKey:@"NSOperatorType"];
    _options = (NSUInteger)[coder decodeIntegerForKey:has_flags(_type) ? @"NSFlags" : @"NSOptions"];
    bool good = _modifier <= NSAnyPredicateModifier &&
                (_type <= NSCustomSelectorPredicateOperatorType || _type == NSContainsPredicateOperatorType || _type == NSBetweenPredicateOperatorType);
    if (_type == NSCustomSelectorPredicateOperatorType) {
        NSString *name = TqDecode(coder, [NSString class], @"NSSelectorName");
        _selector = name ? NSSelectorFromString(name) : NULL;
        good = good && _selector;
    }
    if (!good) {
        TqDamaged(coder, @"the operator of a predicate is not known");
        [self release];
        return nil;
    }
    return self;
}
@end

/* ---- Predicates */

#define NOTHING(TEXT)                                                                               \
    do {                                                                                            \
        TqDamaged(coder, TEXT);                                                                     \
        [self release];                                                                             \
        return nil;                                                                                 \
    } while (0)

/* All of one class, or nil. */
static NSArray *array_of(NSCoder *coder, Class class, NSString *key) {
    NSArray *array = TqDecodeAny(coder, @[[NSArray class], class], key);
    if (![array isKindOfClass:[NSArray class]])
        return nil;
    for (id each in array)
        if (![each isKindOfClass:class])
            return nil;
    return array;
}

@implementation NSPredicate (NSCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    if (![self respondsToSelector:@selector(tq_archivedNames)])
        TqRaise(TqInvalidArgument, "a predicate with a block cannot be encoded");
}
- (instancetype)initWithCoder:(NSCoder *)coder { NOTHING(@"a predicate is of no kind that is known"); }
@end

/* The two that are constant have classes there, which make ours. */
@interface TqTruePredicate : NSPredicate
@end
@implementation TqTruePredicate
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithCoder:(NSCoder *)coder {
    (void)coder;
    [self release];
    return (id)[[NSPredicate predicateWithValue:YES] retain];
}
@end
@interface TqFalsePredicate : NSPredicate
@end
@implementation TqFalsePredicate
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithCoder:(NSCoder *)coder {
    (void)coder;
    [self release];
    return (id)[[NSPredicate predicateWithValue:NO] retain];
}
@end

@interface NSCompoundPredicate (TqCoding)
@end
@implementation NSCompoundPredicate (TqCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    [coder encodeInteger:(NSInteger)_tq_type forKey:@"NSCompoundPredicateType"];
    [coder encodeObject:_tq_parts forKey:@"NSSubpredicates"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSInteger type = [coder decodeIntegerForKey:@"NSCompoundPredicateType"];
    NSArray *parts = array_of(coder, [NSPredicate class], @"NSSubpredicates");
    if (!parts || type < 0 || type > (NSInteger)NSOrPredicateType || (type == (NSInteger)NSNotPredicateType && [parts count] != 1))
        NOTHING(@"a compound predicate has no parts, or is of no kind that is known");
    self = [self initWithType:(NSCompoundPredicateType)type subpredicates:parts];
    _tq_locked = [coder requiresSecureCoding];
    return self;
}
@end

@interface NSComparisonPredicate (TqCoding)
@end
@implementation NSComparisonPredicate (TqCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    TqPredicateOperator *operator = [[[TqPredicateOperator alloc] init] autorelease];
    operator->_type = _tq_operator;
    operator->_modifier = _tq_modifier;
    operator->_options = _tq_options;
    operator->_selector = _tq_selector;
    [coder encodeObject:_tq_left forKey:@"NSLeftExpression"];
    [coder encodeObject:_tq_right forKey:@"NSRightExpression"];
    [coder encodeObject:operator forKey:@"NSPredicateOperator"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSExpression *left = TqDecode(coder, [NSExpression class], @"NSLeftExpression"), *right = TqDecode(coder, [NSExpression class], @"NSRightExpression");
    TqPredicateOperator *operator = TqDecode(coder, [TqPredicateOperator class], @"NSPredicateOperator");
    if (!left || !right || !operator)
        NOTHING(@"a comparison has not two sides and an operator");
    self = [self initWithLeftExpression:left rightExpression:right modifier:operator->_modifier type:operator->_type options:operator->_options];
    _tq_selector = operator->_selector;
    _tq_locked = [coder requiresSecureCoding];
    return self;
}
@end

/* ---- Expressions */

enum { KeyPathSpecifier = 10, Symbol = 11 };
#define UTILITIES @"_NSPredicateUtilities"

/* The path of a key path, which is an expression of its own there. */
static NSExpression *specifier(NSString *path) {
    NSExpression *made = [[[NSExpression alloc] initWithExpressionType:(NSExpressionType)KeyPathSpecifier] autorelease];
    made->_tq_value = [path copy];
    return made;
}
/* What a function that is not a method of an object is asked of. */
static NSExpression *utilities(void) { return [NSExpression expressionForConstantValue:(id)[TqPredicateOperator class]]; }

@implementation NSExpression (NSCoding)
+ (BOOL)supportsSecureCoding { return YES; }
- (NSArray *)tq_archivedNames {
    NSString *kind;
    switch ((int)_tq_type) {
    case NSConstantValueExpressionType: kind = _tq_other ? @"NSSymbolicExpression" : @"NSConstantValueExpression"; break;
    case NSEvaluatedObjectExpressionType: kind = @"NSSelfExpression"; break;
    case NSVariableExpressionType: kind = @"NSVariableExpression"; break;
    case NSKeyPathExpressionType: return @[@"NSKeyPathExpression", @"NSFunctionExpression", @"NSExpression", @"NSObject"];
    case NSFunctionExpressionType: kind = @"NSFunctionExpression"; break;
    case NSUnionSetExpressionType:
    case NSIntersectSetExpressionType:
    case NSMinusSetExpressionType: kind = @"NSSetExpression"; break;
    case KeyPathSpecifier: kind = @"NSKeyPathSpecifierExpression"; break;
    case NSSubqueryExpressionType: kind = @"NSSubqueryExpression"; break;
    case NSAggregateExpressionType: kind = @"NSAggregateExpression"; break;
    case NSAnyKeyExpressionType: kind = @"NSAnyKeyExpression"; break;
    case NSConditionalExpressionType: kind = @"NSTernaryExpression"; break;
    default: TqRaise(TqInvalidArgument, "an expression with a block cannot be encoded");
    }
    return @[kind, @"NSExpression", @"NSObject"];
}
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    bool symbol = _tq_type == NSConstantValueExpressionType && _tq_other;
    [coder encodeInteger:symbol ? Symbol : (NSInteger)_tq_type forKey:@"NSExpressionType"];
    switch ((int)_tq_type) {
    case NSConstantValueExpressionType:
        if (symbol)
            [coder encodeObject:_tq_value forKey:@"NSToken"];
        else if (_tq_value == (id)[TqPredicateOperator class])
            [coder encodeObject:UTILITIES forKey:@"NSConstantValueClassName"];
        else if (!_tq_value || class_isMetaClass(object_getClass(_tq_value)))
            [coder encodeObject:_tq_value ? NSStringFromClass(_tq_value) : nil forKey:@"NSConstantValueClassName"];
        else
            [coder encodeObject:_tq_value forKey:@"NSConstantValue"];
        break;
    case NSVariableExpressionType: [coder encodeObject:_tq_value forKey:@"NSVariable"]; break;
    case KeyPathSpecifier: [coder encodeObject:_tq_value forKey:@"NSKeyPath"]; break;
    case NSKeyPathExpressionType:
        [coder encodeObject:[self function] forKey:@"NSSelectorName"];
        [coder encodeObject:[self operand] forKey:@"NSOperand"];
        [coder encodeObject:@[specifier(_tq_value)] forKey:@"NSArguments"];
        break;
    case NSFunctionExpressionType:
        [coder encodeObject:_tq_value forKey:@"NSSelectorName"];
        [coder encodeObject:_tq_operand ? _tq_operand : utilities() forKey:@"NSOperand"];
        [coder encodeObject:_tq_arguments forKey:@"NSArguments"];
        break;
    case NSUnionSetExpressionType:
    case NSIntersectSetExpressionType:
    case NSMinusSetExpressionType:
        [coder encodeObject:_tq_operand forKey:@"NSLeftExpression"];
        [coder encodeObject:_tq_other forKey:@"NSRightExpression"];
        break;
    case NSSubqueryExpressionType:
        [coder encodeObject:_tq_operand forKey:@"NSExpression"];
        [coder encodeObject:_tq_value forKey:@"NSVariable"];
        [coder encodeObject:_tq_predicate forKey:@"NSSubpredicate"];
        break;
    case NSAggregateExpressionType: [coder encodeObject:_tq_arguments forKey:@"NSCollection"]; break;
    case NSConditionalExpressionType:
        [coder encodeObject:_tq_predicate forKey:@"NSPredicate"];
        [coder encodeObject:_tq_operand forKey:@"NSTrueExpression"];
        [coder encodeObject:_tq_other forKey:@"NSFalseExpression"];
        break;
    default: break;
    }
}
static NSExpression *read_expression(NSCoder *coder) {
#define PART(KEY) TqDecode(coder, [NSExpression class], KEY)
#define TEXT(KEY) TqDecode(coder, [NSString class], KEY)
    switch ([coder decodeIntForKey:@"NSExpressionType"]) {
    case NSConstantValueExpressionType: {
        if ([coder containsValueForKey:@"NSConstantValueClassName"]) {
            NSString *name = TEXT(@"NSConstantValueClassName");
            return [name isEqualToString:UTILITIES] ? utilities() : [NSExpression expressionForConstantValue:name ? (id)NSClassFromString(name) : nil];
        }
        NSArray *classes = @[[NSString class], [NSNumber class], [NSDate class], [NSData class], [NSNull class], [NSArray class], [NSSet class],
                             [NSOrderedSet class], [NSDictionary class], [NSURL class], [NSUUID class]];
        return [NSExpression expressionForConstantValue:[coder requiresSecureCoding] ? TqDecodeAny(coder, classes, @"NSConstantValue")
                                                                                     : [coder decodeObjectForKey:@"NSConstantValue"]];
    }
    case NSEvaluatedObjectExpressionType: return [NSExpression expressionForEvaluatedObject];
    case NSVariableExpressionType: {
        NSString *name = TEXT(@"NSVariable");
        return name ? [NSExpression expressionForVariable:name] : nil;
    }
    case KeyPathSpecifier: {
        NSString *path = TEXT(@"NSKeyPath");
        return path ? specifier(path) : nil;
    }
    case Symbol: {
        NSString *token = TEXT(@"NSToken");
        return token ? [NSExpression tq_symbol:token] : nil;
    }
    case NSKeyPathExpressionType:
    case NSFunctionExpressionType: {
        NSString *name = TEXT(@"NSSelectorName");
        NSExpression *operand = PART(@"NSOperand");
        NSArray *arguments = array_of(coder, [NSExpression class], @"NSArguments");
        if (!name || !operand || !arguments)
            return nil;
        NSExpression *first = [arguments count] == 1 ? [arguments objectAtIndex:0] : nil;
        if (first && first->_tq_type == KeyPathSpecifier && ([name isEqualToString:@"valueForKey:"] || [name isEqualToString:@"valueForKeyPath:"]))
            return [NSExpression tq_keyPath:first->_tq_value of:operand->_tq_type == NSEvaluatedObjectExpressionType ? nil : operand];
        if (operand->_tq_type == NSConstantValueExpressionType && operand->_tq_value == (id)[TqPredicateOperator class]) {
            NSString *known = TqFunctionNamed(name, 0);
            return known ? [NSExpression expressionForFunction:known arguments:arguments] : nil;
        }
        return [NSExpression expressionForFunction:operand selectorName:name arguments:arguments];
    }
    case NSUnionSetExpressionType:
    case NSIntersectSetExpressionType:
    case NSMinusSetExpressionType: {
        int type = [coder decodeIntForKey:@"NSExpressionType"];
        NSExpression *left = PART(@"NSLeftExpression"), *right = PART(@"NSRightExpression");
        if (!left || !right)
            return nil;
        return type == NSUnionSetExpressionType ? [NSExpression expressionForUnionSet:left with:right] :
               type == NSIntersectSetExpressionType ? [NSExpression expressionForIntersectSet:left with:right] : [NSExpression expressionForMinusSet:left with:right];
    }
    case NSSubqueryExpressionType: {
        NSExpression *collection = PART(@"NSExpression");
        NSString *name = TEXT(@"NSVariable");
        NSPredicate *predicate = TqDecode(coder, [NSPredicate class], @"NSSubpredicate");
        return collection && name && predicate ? [NSExpression expressionForSubquery:collection usingIteratorVariable:name predicate:predicate] : nil;
    }
    case NSAggregateExpressionType: {
        NSArray *parts = array_of(coder, [NSExpression class], @"NSCollection");
        return parts ? [NSExpression expressionForAggregate:parts] : nil;
    }
    case NSAnyKeyExpressionType: return [NSExpression expressionForAnyKey];
    case NSConditionalExpressionType: {
        NSPredicate *predicate = TqDecode(coder, [NSPredicate class], @"NSPredicate");
        NSExpression *yes = PART(@"NSTrueExpression"), *no = PART(@"NSFalseExpression");
        return predicate && yes && no ? [NSExpression expressionForConditional:predicate trueExpression:yes falseExpression:no] : nil;
    }
    default: return nil;
    }
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSExpression *made = [read_expression(coder) retain];
    [self release];
    if (!made)
        return TqDamaged(coder, @"an expression has not its parts, or is of no kind that is known");
    made->_tq_locked = [coder requiresSecureCoding];
    return made;
}
@end

/* ---- Names */

Class TqClassOfArchivedName(NSString *name) {
    static NSDictionary *classes;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableDictionary *all = [NSMutableDictionary dictionary];
        for (NSString *each in @[@"NSConstantValueExpression", @"NSSymbolicExpression", @"NSSelfExpression", @"NSVariableExpression", @"NSKeyPathExpression",
                                 @"NSFunctionExpression", @"NSSetExpression", @"NSKeyPathSpecifierExpression", @"NSSubqueryExpression", @"NSAggregateExpression",
                                 @"NSAnyKeyExpression", @"NSTernaryExpression"])
            [all setObject:(id)[NSExpression class] forKey:each];
        for (NSString *each in @[@"NSEqualityPredicateOperator", @"NSMatchingPredicateOperator", @"NSLikePredicateOperator", @"NSSubstringPredicateOperator",
                                 @"NSInPredicateOperator", @"NSCustomPredicateOperator", @"NSBetweenPredicateOperator", @"NSComparisonPredicateOperator"])
            [all setObject:(id)[TqPredicateOperator class] forKey:each];
        [all setObject:(id)[TqTruePredicate class] forKey:@"NSTruePredicate"];
        [all setObject:(id)[TqFalsePredicate class] forKey:@"NSFalsePredicate"];
        [all setObject:(id)[NSTextCheckingResult class] forKey:@"NSSimpleRegularExpressionCheckingResult"];
        [all setObject:(id)[NSTextCheckingResult class] forKey:@"NSExtendedRegularExpressionCheckingResult"];
        [all setObject:(id)[NSURLQueryItem class] forKey:@"_NSSwiftURLQueryItem"];
        classes = [all copy];
    });
    return [classes objectForKey:name];
}
