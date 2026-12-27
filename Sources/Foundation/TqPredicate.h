/* SPDX-License-Identifier: BSD-2-Clause */
/* What expressions, predicates and the reader of their formats know of each other (docs/lld/predicates.md). */
#ifndef TQ_PREDICATE_H
#define TQ_PREDICATE_H

#import <Foundation/Foundation.h>
#include <stdbool.h>

#include "TqInternal.h"

/* Where the values for %@ and the others come from: an array, or a list of C. */
typedef struct {
    NSArray *array;
    va_list *list;
} TqArguments;
NSPredicate *TqReadPredicate(NSString *format, TqArguments arguments);
NSExpression *TqReadExpression(NSString *format, TqArguments arguments);

@interface NSExpression (Tq)
/* A key path from an expression, or a function whose first argument may be a name like add:to:. */
+ (NSExpression *)tq_keyPath:(NSString *)path of:(NSExpression *)operand;
/* FIRST, LAST or SIZE, as an index: a constant that archives tell from a string. */
+ (NSExpression *)tq_symbol:(NSString *)name;
- (NSExpression *)tq_with:(NSDictionary *)variables;
/* As it stands within another operation. */
- (NSString *)tq_inner;
@end
@interface NSPredicate (Tq)
- (NSPredicate *)tq_with:(NSDictionary *)variables;
@end

/* The name with its colons for a name in a format and so many arguments, or nil if there is no such function. */
NSString *TqFunctionNamed(NSString *name, NSUInteger count);
id TqCastObject(id object, NSString *type);

#endif
