/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSVALUETRANSFORMER_H
#define FOUNDATION_NSVALUETRANSFORMER_H

#import <Foundation/NSObject.h>

@class NSArray<ObjectType>, NSString;

typedef NSString *NSValueTransformerName;
FOUNDATION_EXPORT NSValueTransformerName const NSNegateBooleanTransformerName;
FOUNDATION_EXPORT NSValueTransformerName const NSIsNilTransformerName;
FOUNDATION_EXPORT NSValueTransformerName const NSIsNotNilTransformerName;
FOUNDATION_EXPORT NSValueTransformerName const NSUnarchiveFromDataTransformerName;
FOUNDATION_EXPORT NSValueTransformerName const NSKeyedUnarchiveFromDataTransformerName;
FOUNDATION_EXPORT NSValueTransformerName const NSSecureUnarchiveFromDataTransformerName;

TQ_PUBLIC_CLASS
@interface NSValueTransformer : NSObject
+ (void)setValueTransformer:(NSValueTransformer *)transformer forName:(NSValueTransformerName)name;
+ (NSValueTransformer *)valueTransformerForName:(NSValueTransformerName)name;
+ (NSArray<NSValueTransformerName> *)valueTransformerNames;
+ (Class)transformedValueClass;
+ (BOOL)allowsReverseTransformation;
- (id)transformedValue:(id)value;
- (id)reverseTransformedValue:(id)value;
@end

#endif
