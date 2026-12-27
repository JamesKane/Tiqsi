/* SPDX-License-Identifier: BSD-2-Clause */
/* Sizes of files and of memory (docs/lld/formatters.md §6). */
#import <Foundation/Foundation.h>

#include <math.h>

#include "TqArchive.h"

static const char *const units[] = {"bytes", "KB", "MB", "GB", "TB", "PB", "EB", "ZB", "YB"};
enum { Units = sizeof units / sizeof *units };

/* The number in the current locale. */
static NSString *number_text(double value, int least, int most) {
    NSNumberFormatter *formatter = [[NSNumberFormatter alloc] init];
    [formatter setNumberStyle:NSNumberFormatterDecimalStyle];
    [formatter setRoundingMode:NSNumberFormatterRoundHalfUp];
    [formatter setMinimumFractionDigits:(NSUInteger)least];
    [formatter setMaximumFractionDigits:(NSUInteger)most];
    NSString *text = [formatter stringFromNumber:@(value)];
    [formatter release];
    return text;
}
static NSString *bytes_text(long long count) { return [NSNumberFormatter localizedStringFromNumber:@(count) numberStyle:NSNumberFormatterDecimalStyle]; }

/* Decimals of a number in the unit. */
static int decimals(int unit, double size, bool adaptive) {
    if (!unit)
        return 0;
    if (adaptive)
        return unit == 1 ? 0 : unit == 2 ? 1 : 2;
    return size >= 100 ? 0 : size >= 10 ? 1 : 2;
}
static double rounded(double size, int places) {
    double shift = pow(10, places);
    return round(size * shift) / shift;
}

@implementation NSByteCountFormatter

@synthesize allowedUnits = _allowedUnits, countStyle = _countStyle, allowsNonnumericFormatting = _allowsNonnumericFormatting, includesUnit = _includesUnit,
            includesCount = _includesCount, includesActualByteCount = _includesActualByteCount, adaptive = _adaptive,
            zeroPadsFractionDigits = _zeroPadsFractionDigits, formattingContext = _formattingContext;

- (instancetype)init {
    if ((self = [super init]))
        _allowsNonnumericFormatting = _includesUnit = _includesCount = _adaptive = YES;
    return self;
}
/* An archive has none of what was set, as on a Mac. */
- (instancetype)initWithCoder:(NSCoder *)coder {
    (void)coder;
    return [self init];
}
- (id)copyWithZone:(NSZone *)zone {
    NSByteCountFormatter *copy = [super copyWithZone:zone];
    copy->_allowedUnits = _allowedUnits;
    copy->_countStyle = _countStyle;
    copy->_allowsNonnumericFormatting = _allowsNonnumericFormatting;
    copy->_includesUnit = _includesUnit;
    copy->_includesCount = _includesCount;
    copy->_includesActualByteCount = _includesActualByteCount;
    copy->_adaptive = _adaptive;
    copy->_zeroPadsFractionDigits = _zeroPadsFractionDigits;
    copy->_formattingContext = _formattingContext;
    return copy;
}

- (NSString *)stringFromByteCount:(long long)count {
    double step = _countStyle == NSByteCountFormatterCountStyleMemory || _countStyle == NSByteCountFormatterCountStyleBinary ? 1024 : 1000;
    double size = fabs((double)count);
    NSUInteger allowed = _allowedUnits & NSByteCountFormatterUseAll;
    int unit = 0;
    while (unit + 1 < Units && rounded(size, decimals(unit, size, _adaptive)) >= step)
        size /= step, unit++;
    if (allowed) {
        /* The largest that is allowed and no larger, else the smallest that is allowed. */
#define MAY(UNIT) (allowed >> (UNIT) & 1 || ((UNIT) == Units - 1 && allowed >> 8))
        int chosen = unit;
        while (chosen >= 0 && !MAY(chosen))
            chosen--;
        if (chosen < 0)
            for (chosen = unit; !MAY(chosen);)
                chosen++;
        unit = chosen;
        size = fabs((double)count) / pow(step, unit);
    }
    bool zero = !count && _allowsNonnumericFormatting, with_count = _includesCount || !_includesUnit, with_unit = _includesUnit || !_includesCount;
    int places = decimals(unit, size, _adaptive);
    if (!count && _allowsNonnumericFormatting)
        unit = allowed != NSByteCountFormatterUseBytes; /* Zero KB */
    NSString *number = zero && with_unit ? @"Zero" : !unit ? bytes_text(count) : number_text(count < 0 ? -size : size, _zeroPadsFractionDigits ? places : 0, places);
    NSString *name = !unit && (count == 1 || count == -1) ? @"byte" : @(units[unit]);
    if (!with_unit)
        return number;
    if (!with_count)
        return !count && _allowsNonnumericFormatting ? @"bytes" : name;
    NSString *text = [NSString stringWithFormat:@"%@ %@", number, name];
    if (_includesActualByteCount && unit && !zero)
        text = [text stringByAppendingFormat:@" (%@ bytes)", bytes_text(count)];
    return text;
}
- (NSString *)stringForObjectValue:(id)object { return [object isKindOfClass:[NSNumber class]] ? [self stringFromByteCount:[object longLongValue]] : nil; }
- (BOOL)getObjectValue:(id *)object forString:(NSString *)string errorDescription:(NSString **)error {
    (void)object, (void)string;
    if (error)
        *error = nil;
    return NO;
}
- (NSString *)stringFromMeasurement:(NSMeasurement *)measurement {
    double bytes = [[measurement measurementByConvertingToUnit:[NSUnitInformationStorage bytes]] doubleValue];
    return [self stringFromByteCount:bytes >= 9.2e18 ? INT64_MAX : bytes <= -9.2e18 ? INT64_MIN : isnan(bytes) ? 0 : (long long)bytes];
}
+ (NSString *)stringFromByteCount:(long long)count countStyle:(NSByteCountFormatterCountStyle)style {
    NSByteCountFormatter *formatter = [[[self alloc] init] autorelease];
    [formatter setCountStyle:style];
    return [formatter stringFromByteCount:count];
}
+ (NSString *)stringFromMeasurement:(NSMeasurement *)measurement countStyle:(NSByteCountFormatterCountStyle)style {
    NSByteCountFormatter *formatter = [[[self alloc] init] autorelease];
    [formatter setCountStyle:style];
    return [formatter stringFromMeasurement:measurement];
}

@end
