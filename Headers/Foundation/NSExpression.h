/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSEXPRESSION_H
#define FOUNDATION_NSEXPRESSION_H

#include <stdarg.h>

#import <Foundation/NSObject.h>

@class NSArray<ObjectType>, NSMutableDictionary, NSPredicate, NSString;

typedef NS_ENUM(NSUInteger, NSExpressionType) {
    NSConstantValueExpressionType = 0,
    NSEvaluatedObjectExpressionType,
    NSVariableExpressionType,
    NSKeyPathExpressionType,
    NSFunctionExpressionType,
    NSUnionSetExpressionType,
    NSIntersectSetExpressionType,
    NSMinusSetExpressionType,
    NSSubqueryExpressionType = 13,
    NSAggregateExpressionType = 14,
    NSAnyKeyExpressionType = 15,
    NSBlockExpressionType = 19,
    NSConditionalExpressionType = 20
};

TQ_PUBLIC_CLASS
@interface NSExpression : NSObject <NSCopying> {
@package
    NSUInteger _tq_type;
    id _tq_operand; /* what a key path or a function is asked of, or one of two expressions */
    id _tq_other;
    id _tq_value; /* a constant, a name, or a block */
    NSArray *_tq_arguments;
    NSPredicate *_tq_predicate;
    BOOL _tq_locked;
}
+ (NSExpression *)expressionWithFormat:(NSString *)expressionFormat argumentArray:(NSArray *)arguments;
+ (NSExpression *)expressionWithFormat:(NSString *)expressionFormat, ...;
+ (NSExpression *)expressionWithFormat:(NSString *)expressionFormat arguments:(va_list)argList;
+ (NSExpression *)expressionForConstantValue:(id)obj;
+ (NSExpression *)expressionForEvaluatedObject;
+ (NSExpression *)expressionForVariable:(NSString *)string;
+ (NSExpression *)expressionForKeyPath:(NSString *)keyPath;
+ (NSExpression *)expressionForFunction:(NSString *)name arguments:(NSArray *)parameters;
+ (NSExpression *)expressionForFunction:(NSExpression *)target selectorName:(NSString *)name arguments:(NSArray *)parameters;
+ (NSExpression *)expressionForAggregate:(NSArray<NSExpression *> *)subexpressions;
+ (NSExpression *)expressionForUnionSet:(NSExpression *)left with:(NSExpression *)right;
+ (NSExpression *)expressionForIntersectSet:(NSExpression *)left with:(NSExpression *)right;
+ (NSExpression *)expressionForMinusSet:(NSExpression *)left with:(NSExpression *)right;
+ (NSExpression *)expressionForSubquery:(NSExpression *)expression usingIteratorVariable:(NSString *)variable predicate:(NSPredicate *)predicate;
+ (NSExpression *)expressionForAnyKey;
+ (NSExpression *)expressionForBlock:(id (^)(id evaluatedObject, NSArray<NSExpression *> *expressions, NSMutableDictionary *context))block
                           arguments:(NSArray<NSExpression *> *)arguments;
+ (NSExpression *)expressionForConditional:(NSPredicate *)predicate trueExpression:(NSExpression *)trueExpression
                           falseExpression:(NSExpression *)falseExpression;
- (instancetype)initWithExpressionType:(NSExpressionType)type;
@property (readonly) NSExpressionType expressionType;
/* Each raises if the expression is not of its type. */
@property (readonly, retain) id constantValue;
@property (readonly, copy) NSString *keyPath;
@property (readonly, copy) NSString *function;
@property (readonly, copy) NSString *variable;
@property (readonly, copy) NSExpression *operand;
@property (readonly, copy) NSArray<NSExpression *> *arguments;
@property (readonly, retain) id collection;
@property (readonly, copy) NSPredicate *predicate;
@property (readonly, copy) NSExpression *leftExpression;
@property (readonly, copy) NSExpression *rightExpression;
@property (readonly, copy) NSExpression *trueExpression;
@property (readonly, copy) NSExpression *falseExpression;
@property (readonly, copy) id (^expressionBlock)(id, NSArray<NSExpression *> *, NSMutableDictionary *);
- (id)expressionValueWithObject:(id)object context:(NSMutableDictionary *)context;
- (void)allowEvaluation;
@end

@interface NSExpression (NSCoding) <NSSecureCoding>
@end

#endif
