/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSCOMPOUNDPREDICATE_H
#define FOUNDATION_NSCOMPOUNDPREDICATE_H

#import <Foundation/NSPredicate.h>

typedef NS_ENUM(NSUInteger, NSCompoundPredicateType) {
    NSNotPredicateType = 0,
    NSAndPredicateType,
    NSOrPredicateType
};

TQ_PUBLIC_CLASS
@interface NSCompoundPredicate : NSPredicate {
@package
    NSArray *_tq_parts;
    NSUInteger _tq_type;
}
- (instancetype)initWithType:(NSCompoundPredicateType)type subpredicates:(NSArray<NSPredicate *> *)subpredicates;
@property (readonly) NSCompoundPredicateType compoundPredicateType;
@property (readonly, copy) NSArray *subpredicates;
+ (NSCompoundPredicate *)andPredicateWithSubpredicates:(NSArray<NSPredicate *> *)subpredicates;
+ (NSCompoundPredicate *)orPredicateWithSubpredicates:(NSArray<NSPredicate *> *)subpredicates;
+ (NSCompoundPredicate *)notPredicateWithSubpredicate:(NSPredicate *)predicate;
@end

#endif
