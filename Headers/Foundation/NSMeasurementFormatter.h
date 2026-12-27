/* SPDX-License-Identifier: BSD-2-Clause */
#ifndef FOUNDATION_NSMEASUREMENTFORMATTER_H
#define FOUNDATION_NSMEASUREMENTFORMATTER_H

#import <Foundation/NSFormatter.h>
#import <Foundation/NSLocale.h>
#import <Foundation/NSMeasurement.h>
#import <Foundation/NSNumberFormatter.h>

typedef NS_OPTIONS(NSUInteger, NSMeasurementFormatterUnitOptions) {
    NSMeasurementFormatterUnitOptionsProvidedUnit = (1UL << 0),
    NSMeasurementFormatterUnitOptionsNaturalScale = (1UL << 1),
    NSMeasurementFormatterUnitOptionsTemperatureWithoutUnit = (1UL << 2)
};

TQ_PUBLIC_CLASS
@interface NSMeasurementFormatter : NSFormatter <NSSecureCoding> {
  @package
    NSLocale *_locale;
    NSNumberFormatter *_numberFormatter;
    NSMeasurementFormatterUnitOptions _unitOptions;
    NSFormattingUnitStyle _unitStyle;
    BOOL _tq_given;
}
@property NSMeasurementFormatterUnitOptions unitOptions;
@property NSFormattingUnitStyle unitStyle;
@property (copy) NSLocale *locale;
@property (copy) NSNumberFormatter *numberFormatter;
- (NSString *)stringFromMeasurement:(NSMeasurement *)measurement;
- (NSString *)stringFromUnit:(NSUnit *)unit;
@end

#endif
