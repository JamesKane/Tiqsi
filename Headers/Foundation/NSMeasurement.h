/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSMEASUREMENT_H
#define FOUNDATION_NSMEASUREMENT_H

#import <Foundation/NSObject.h>
#import <Foundation/NSUnit.h>

TQ_PUBLIC_CLASS
@interface NSMeasurement<UnitType : NSUnit *> : NSObject <NSCopying, NSSecureCoding> {
  @package
    UnitType _unit;
    double _doubleValue;
}
@property (readonly, copy) UnitType unit;
@property (readonly) double doubleValue;
- (instancetype)init NS_UNAVAILABLE;
- (instancetype)initWithDoubleValue:(double)doubleValue unit:(UnitType)unit;
- (BOOL)canBeConvertedToUnit:(NSUnit *)unit;
- (NSMeasurement *)measurementByConvertingToUnit:(NSUnit *)unit;
- (NSMeasurement<UnitType> *)measurementByAddingMeasurement:(NSMeasurement<UnitType> *)measurement;
- (NSMeasurement<UnitType> *)measurementBySubtractingMeasurement:(NSMeasurement<UnitType> *)measurement;
@end

#endif
