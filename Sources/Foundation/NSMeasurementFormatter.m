/* SPDX-License-Identifier: BSD-2-Clause */
/* Measurements as texts: the unit by the options, the words by ICU, the number by the number formatter (docs/lld/formatters.md §7). */
#import <Foundation/Foundation.h>

#include <math.h>
#include <string.h>

#include "TqArchive.h"
#include "TqFormatData.h"
#include "TqUnit.h"

typedef enum { Metric, States, Kingdom } Region;

static Region region_of(NSLocale *locale) {
    NSString *system = [locale objectForKey:NSLocaleMeasurementSystem];
    return [system isEqual:@"U.S."] ? States : [system isEqual:@"U.K."] ? Kingdom : Metric;
}

/* What a region measures a kind in, without a natural scale. A kind that is not here keeps a unit that has a name. */
static const struct {
    const char *kind, *metric, *states, *kingdom;
} customary[] = {
    {"Length", "kilometers", "miles", "miles"},
    {"Mass", "kilograms", "poundsMass", NULL},
    {"Volume", "liters", "gallons", "liters"},
    {"Temperature", "celsius", "fahrenheit", "celsius"},
    {"Speed", "kilometersPerHour", "milesPerHour", "milesPerHour"},
    {"Energy", "kilocalories", "kilocalories", "kilocalories"},
    {"Duration", "seconds", "seconds", "seconds"},
    {"Pressure", "hectopascals", "inchesOfMercury", "millibars"},
    {"FuelEfficiency", "litersPer100Kilometers", "milesPerGallon", "milesPerImperialGallon"},
    {"ConcentrationMass", "gramsPerLiter", "gramsPerLiter", "gramsPerLiter"},
};

/* Steps of a natural scale: each unit from an amount of the base unit on. The first holds for all that is less. */
typedef struct {
    const char *unit;
    double from;
} Step;
typedef struct {
    const char *kind;
    int regions;       /* bits by Region */
    int imperial;      /* only for units of the empire, or only for others; -1 for all */
    Step steps[10];
} Scale;
#define IN(REGION) (1 << (REGION))
enum { Everywhere = IN(Metric) | IN(States) | IN(Kingdom) };
static const Scale scales[] = {
    {"Length", IN(Metric), -1, {{"millimeters", 0}, {"meters", 0.001}, {"kilometers", 1000}}},
    {"Length", IN(States) | IN(Kingdom), -1, {{"inches", 0}, {"feet", 1.9812}, {"yards", 274.32}, {"miles", 804.672}}},
    {"Area", Everywhere, 0, {{"squareCentimeters", 0}, {"squareMeters", 0.001}, {"squareKilometers", 1000}}},
    {"Area", Everywhere, 1, {{"squareInches", 0}, {"squareFeet", 0.5 * 0.09290304}, {"squareYards", 900 * 0.09290304}, {"squareMiles", 27880000 * 0.09290304}}},
    {"Mass", IN(Metric), -1, {{"grams", 0}, {"kilograms", 0.001}}},
    {"Mass", IN(States), -1, {{"ounces", 0}, {"poundsMass", 0.4082328}, {"shortTons", 453.592}}},
    {"Volume", IN(Metric) | IN(Kingdom), -1, {{"centiliters", 0}, {"liters", 0.001}, {"kiloliters", 1000}}},
    {"Volume", IN(States), -1, {{"fluidOunces", 0}, {"cups", 0.12}, {"quarts", 1.92}, {"gallons", 3.6}}},
    {"Energy", Everywhere, -1, {{"calories", 0}, {"kilocalories", 4184}}},
    {"Frequency", Everywhere, -1, {{"millihertz", 0}, {"hertz", 0.001}, {"kilohertz", 1000}}},
    {"Power", Everywhere, -1, {{"milliwatts", 0}, {"watts", 0.001}, {"kilowatts", 1000}}},
    {"ElectricCurrent", Everywhere, -1, {{"milliamperes", 0}, {"amperes", 0.001}, {"kiloamperes", 1000}}},
    {"ElectricPotentialDifference", Everywhere, -1, {{"millivolts", 0}, {"volts", 0.001}, {"kilovolts", 1000}}},
    {"ElectricResistance", Everywhere, -1, {{"milliohms", 0}, {"ohms", 0.001}, {"kiloohms", 1000}}},
    {"Duration", Everywhere, -1, {{"seconds", 0}, {"minutes", 60}, {"hours", 3600}}},
    {"Pressure", IN(Metric) | IN(Kingdom), -1, {{"newtonsPerMetersSquared", 0}, {"kilopascals", 1000}}},
    {"InformationStorage", Everywhere, -1,
     {{"bytes", 0}, {"kilobytes", 999.5}, {"megabytes", 999.5e3}, {"gigabytes", 999.95e6}, {"terabytes", 999.995e9}, {"petabytes", 999.995e12},
      {"exabytes", 999.995e15}, {"zettabytes", 999.995e18}, {"yottabytes", 999.995e21}}},
};

/* Horsepower and what is alike in all regions stays. */
static bool stays(const TqUnitRow *row, Region region) {
    if (!strcmp(row->kind, "Mass"))
        return region == Kingdom && row->specifier != TqNoSpecifier;
    return !strcmp(row->selector, "horsepower");
}
static bool is_imperial(const TqUnitRow *row) {
    static const char *const names[] = {"squareInches", "squareFeet", "squareYards", "squareMiles", "acres", "inches", "feet", "yards", "miles", "fathoms", "furlongs",
                                        "ounces", "poundsMass", "stones", "shortTons", "slugs", "cubicInches", "cubicFeet", "cubicYards", "cubicMiles", "acreFeet",
                                        "bushels", "teaspoons", "tablespoons", "fluidOunces", "cups", "pints", "quarts", "gallons"};
    for (size_t i = 0; i < sizeof names / sizeof *names; i++)
        if (!strcmp(names[i], row->selector))
            return true;
    return false;
}

static NSUnit *natural_unit(NSMeasurement *measurement, const TqUnitRow *row, Region region) {
    Class class = [[measurement unit] class];
    double base = [[(NSDimension *)[measurement unit] converter] baseUnitValueFromValue:[measurement doubleValue]];
    if (stays(row, region))
        return [measurement unit];
    if (!strcmp(row->kind, "InformationStorage") && strstr(row->selector, "bits") && row->specifier != TqNoSpecifier && base < 1)
        return [measurement unit];
    for (size_t i = 0; i < sizeof scales / sizeof *scales; i++) {
        const Scale *scale = &scales[i];
        if (strcmp(scale->kind, row->kind) || !(scale->regions & IN(region)) || (scale->imperial >= 0 && scale->imperial != is_imperial(row)))
            continue;
        const char *unit = scale->steps[0].unit;
        for (int k = 1; k < 10 && scale->steps[k].unit; k++)
            /* A thousandth itself is still in the smaller unit, any other step in the larger. The amount has been through a factor, hence a little more
               or less. */
            if (base >= scale->steps[k].from * (scale->steps[k].from == 0.001 ? 1 + 1e-12 : 1 - 1e-12))
                unit = scale->steps[k].unit;
        return TqUnitNamed(class, unit);
    }
    return nil;
}
static NSUnit *customary_unit(NSUnit *unit, const TqUnitRow *row, Region region) {
    if (stays(row, region))
        return unit;
    for (size_t i = 0; i < sizeof customary / sizeof *customary; i++)
        if (!strcmp(customary[i].kind, row->kind)) {
            const char *name = region == States ? customary[i].states : region == Kingdom ? customary[i].kingdom : customary[i].metric;
            if (name)
                return TqUnitNamed([unit class], name);
        }
    return row->specifier == TqNoSpecifier ? [[unit class] baseUnit] : unit;
}

/* What archives have in the place of the locale and the options. */
@interface NSUnitFormatter : NSFormatter <NSSecureCoding> {
  @package
    NSLocale *_locale;
    NSUInteger _options;
}
@end
@implementation NSUnitFormatter
- (void)dealloc {
    [_locale release];
    [super dealloc];
}
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:_locale forKey:@"NS.locale"];
    [coder encodeInteger:(NSInteger)_options forKey:@"NS.unitOptions"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init])) {
        _locale = [TqDecode(coder, [NSLocale class], @"NS.locale") retain];
        _options = (NSUInteger)[coder decodeIntegerForKey:@"NS.unitOptions"];
    }
    return self;
}
@end

@implementation NSMeasurementFormatter

- (instancetype)init {
    if ((self = [super init])) {
        _unitStyle = NSFormattingUnitStyleMedium;
        _locale = [[NSLocale currentLocale] retain];
        _numberFormatter = [[NSNumberFormatter alloc] init];
        [_numberFormatter setNumberStyle:NSNumberFormatterDecimalStyle];
    }
    return self;
}
- (void)dealloc {
    [_locale release];
    [_numberFormatter release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone {
    NSMeasurementFormatter *copy = [super copyWithZone:zone];
    [copy setLocale:_locale];
    [copy setNumberFormatter:_numberFormatter];
    copy->_tq_given = _tq_given;
    copy->_unitOptions = _unitOptions;
    copy->_unitStyle = _unitStyle;
    return copy;
}

- (NSMeasurementFormatterUnitOptions)unitOptions { return _unitOptions; }
- (void)setUnitOptions:(NSMeasurementFormatterUnitOptions)options { _unitOptions = options; }
- (NSFormattingUnitStyle)unitStyle { return _unitStyle; }
- (void)setUnitStyle:(NSFormattingUnitStyle)style { _unitStyle = style; }
- (NSLocale *)locale { return _locale; }
- (void)setLocale:(NSLocale *)locale {
    locale = locale ? [locale copy] : [[NSLocale currentLocale] retain];
    [_locale release];
    _locale = locale;
    if (!_tq_given)
        [_numberFormatter setLocale:locale];
}
- (NSNumberFormatter *)numberFormatter { return _numberFormatter; }
- (void)setNumberFormatter:(NSNumberFormatter *)formatter {
    formatter = formatter ? [formatter copy] : [[NSNumberFormatter alloc] init];
    [_numberFormatter release];
    _numberFormatter = formatter;
    _tq_given = YES;
}

static TqMeasureWidth width_of(NSFormattingUnitStyle style) {
    return style == NSFormattingUnitStyleShort ? TqMeasureShort : style == NSFormattingUnitStyleLong ? TqMeasureLong : TqMeasureMedium;
}

- (NSString *)stringFromMeasurement:(NSMeasurement *)measurement {
    if (!measurement)
        return nil;
    const TqUnitRow *row = TqRowOfUnit([measurement unit]);
    bool bare = _unitOptions & NSMeasurementFormatterUnitOptionsTemperatureWithoutUnit && row && !strcmp(row->kind, "Temperature");
    bool food = false; /* a kilocalorie of the United States */
    if (row && !bare) {
        Region region = region_of(_locale);
        NSUnit *unit = nil;
        if (_unitOptions & NSMeasurementFormatterUnitOptionsNaturalScale)
            unit = natural_unit(measurement, row, !(_unitOptions & NSMeasurementFormatterUnitOptionsProvidedUnit) ? region : is_imperial(row) ? States : Metric);
        if (!unit)
            unit = _unitOptions & NSMeasurementFormatterUnitOptionsProvidedUnit ? [measurement unit] : customary_unit([measurement unit], row, region);
        measurement = [measurement measurementByConvertingToUnit:unit];
        row = TqRowOfUnit([measurement unit]);
        /* CLDR has no names for the most of the empire's measures; they are given in those of the United States, as on a Mac. */
        if (row && !strncmp(row->selector, "imperial", 8) && strcmp(row->selector, "imperialGallons")) {
            NSString *name = [NSString stringWithFormat:@"%c%s", row->selector[8] | 0x20, row->selector + 9];
            measurement = [measurement measurementByConvertingToUnit:TqUnitNamed([unit class], [name isEqual:@"fluidounces"] ? "fluidOunces" : [name UTF8String])];
            row = TqRowOfUnit([measurement unit]);
        }
        food = region == States && !strcmp(row ? row->kind : "", "Energy") &&
               !(_unitOptions & (NSMeasurementFormatterUnitOptionsProvidedUnit | NSMeasurementFormatterUnitOptionsNaturalScale));
    }
    double value = [measurement doubleValue];
    NSString *number = [_numberFormatter stringFromNumber:@(value)];
    if (bare && _unitStyle != NSFormattingUnitStyleLong)
        return [number stringByAppendingString:@"°"];
    CFRange range;
    NSString *text = nil;
    if (row && *row->name)
        text = [(NSString *)TqDataCopyMeasure([[_locale localeIdentifier] UTF8String], bare ? "degree" : food ? "foodcalorie" : row->name, width_of(_unitStyle), value,
                                              (int)MIN([_numberFormatter maximumFractionDigits], 15u), &range) autorelease];
    if (!text || !number)
        return [NSString stringWithFormat:@"%@ %@", number, [[measurement unit] symbol]];
    return [text stringByReplacingCharactersInRange:NSMakeRange((NSUInteger)range.location, (NSUInteger)range.length) withString:number];
}
- (NSString *)stringFromUnit:(NSUnit *)unit {
    const TqUnitRow *row = TqRowOfUnit(unit);
    CFRange range;
    NSString *text = nil;
    if (row && *row->name)
        text = [(NSString *)TqDataCopyMeasure([[_locale localeIdentifier] UTF8String], row->name,
                                              _unitStyle == NSFormattingUnitStyleShort ? TqMeasureShort : TqMeasureLong, 0, 0, &range) autorelease];
    if (!text)
        return [unit symbol];
    text = [text stringByReplacingCharactersInRange:NSMakeRange((NSUInteger)range.location, (NSUInteger)range.length) withString:@""];
    return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
}
- (NSString *)stringForObjectValue:(id)object { return [object isKindOfClass:[NSMeasurement class]] ? [self stringFromMeasurement:object] : nil; }
- (BOOL)getObjectValue:(id *)object forString:(NSString *)string errorDescription:(NSString **)error {
    (void)object, (void)string;
    if (error)
        *error = nil;
    return NO;
}

/* ---- Archives. What a Mac writes is a formatter of units with the locale and the options. */

+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSUnitFormatter *inner = [[NSUnitFormatter alloc] init];
    inner->_locale = [_locale retain];
    inner->_options = _unitOptions;
    [coder encodeObject:inner forKey:@"NS.unitFormatter"];
    [inner release];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    if (!(self = [self init]))
        return nil;
    NSUnitFormatter *inner = TqDecode(coder, [NSUnitFormatter class], @"NS.unitFormatter");
    if (inner) {
        [self setLocale:inner->_locale];
        _unitOptions = inner->_options;
    }
    return self;
}

@end
