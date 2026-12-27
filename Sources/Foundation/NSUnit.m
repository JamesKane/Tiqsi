/* SPDX-License-Identifier: BSD-2-Clause */
/* Units, their converters and measurements (docs/lld/formatters.md §7). */
#import <Foundation/Foundation.h>

#include <objc/runtime.h>
#include <pthread.h>
#include <string.h>

#include "TqArchive.h"
#include "TqUnit.h"

/* ---- Converters */

@implementation NSUnitConverter
- (double)baseUnitValueFromValue:(double)value { return value; }
- (double)valueFromBaseUnitValue:(double)value { return value; }
@end

@implementation NSUnitConverterLinear
- (instancetype)initWithCoefficient:(double)coefficient { return [self initWithCoefficient:coefficient constant:0]; }
- (instancetype)initWithCoefficient:(double)coefficient constant:(double)constant {
    if ((self = [super init]))
        _coefficient = coefficient, _constant = constant;
    return self;
}
- (double)coefficient { return _coefficient; }
- (double)constant { return _constant; }
- (double)baseUnitValueFromValue:(double)value { return value * _coefficient + _constant; }
- (double)valueFromBaseUnitValue:(double)value { return (value - _constant) / _coefficient; }
- (BOOL)isEqual:(id)other {
    return other == self || ([other isKindOfClass:[NSUnitConverterLinear class]] && [other coefficient] == _coefficient && [other constant] == _constant);
}
- (NSUInteger)hash { return [@(_coefficient) hash] ^ [@(_constant) hash]; }
- (NSString *)description {
    return [NSString stringWithFormat:@"<%s: %p> coefficient = %f, constant = %f", object_getClassName(self), (void *)self, _coefficient, _constant];
}
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    [coder encodeDouble:_coefficient forKey:@"NS.coefficient"];
    [coder encodeDouble:_constant forKey:@"NS.constant"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    return [self initWithCoefficient:[coder decodeDoubleForKey:@"NS.coefficient"] constant:[coder decodeDoubleForKey:@"NS.constant"]];
}
@end

/* A value that is divided into a number, both ways. In archives it is Apple's of this name. */
@interface NSUnitConverterReciprocal : NSUnitConverter <NSSecureCoding> {
    double _reciprocal;
}
- (instancetype)initWithReciprocal:(double)reciprocal;
@end
@implementation NSUnitConverterReciprocal
- (instancetype)initWithReciprocal:(double)reciprocal {
    if ((self = [super init]))
        _reciprocal = reciprocal;
    return self;
}
- (double)baseUnitValueFromValue:(double)value { return _reciprocal / value; }
- (double)valueFromBaseUnitValue:(double)value { return _reciprocal / value; }
- (BOOL)isEqual:(id)other {
    return other == self || ([other isKindOfClass:[NSUnitConverterReciprocal class]] && ((NSUnitConverterReciprocal *)other)->_reciprocal == _reciprocal);
}
- (NSUInteger)hash { return [@(_reciprocal) hash]; }
- (NSString *)description { return [NSString stringWithFormat:@"<%s: %p> reciprocal = %f", object_getClassName(self), (void *)self, _reciprocal]; }
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    [coder encodeDouble:_reciprocal forKey:@"NS.reciprocalValue"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    return [self initWithReciprocal:[coder decodeDoubleForKey:@"NS.reciprocalValue"]];
}
@end

/* ---- Units */

@implementation NSUnit
+ (instancetype)new { TqRaise((CFStringRef)NSGenericException, "a unit is made with its symbol, and not by +new"); }
- (instancetype)init {
    [self release];
    TqRaise((CFStringRef)NSGenericException, "a unit is made with its symbol, and not by -init");
}
- (instancetype)initWithSymbol:(NSString *)symbol {
    if ((self = [super init]))
        _symbol = [symbol copy];
    return self;
}
- (void)dealloc {
    [_symbol release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}
- (NSString *)symbol { return _symbol; }
- (BOOL)isEqual:(id)other {
    return other == self || ([other isKindOfClass:[NSUnit class]] && object_getClass(other) == object_getClass(self) &&
                             (_symbol == [other symbol] || [_symbol isEqual:[other symbol]]));
}
- (NSUInteger)hash { return [_symbol hash]; }
- (NSString *)description { return [NSString stringWithFormat:@"<%s: %p> %@", object_getClassName(self), (void *)self, _symbol]; }
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    [coder encodeObject:_symbol forKey:@"NS.symbol"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSString *symbol = TqDecode(coder, [NSString class], @"NS.symbol");
    if (symbol)
        return [self initWithSymbol:symbol];
    [self release];
    return TqDamaged(coder, @"a unit has no symbol");
}
@end

#define TQ_UNIT(KIND, SELECTOR, SYMBOL, FACTOR, CONSTANT, SPECIFIER, NAME) {#KIND, #SELECTOR, SYMBOL, FACTOR, CONSTANT, SPECIFIER, NAME},
static const TqUnitRow rows[] = {
#include "TqUnits.h"
};
#undef TQ_UNIT
enum { Rows = sizeof rows / sizeof *rows };

NSDimension *TqUnitNamed(Class class, const char *selector) {
    static NSDimension *made[Rows];
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    const char *kind = class_getName(class);
    /* A program's subclass has the units of the class above it. */
    while (class && strncmp(kind, "NSUnit", 6))
        kind = class_getName(class = class_getSuperclass(class));
    for (int i = 0; class && i < Rows; i++) {
        if (strcmp(rows[i].kind, kind + 6) || strcmp(rows[i].selector, selector))
            continue;
        pthread_mutex_lock(&lock);
        NSDimension *unit = made[i];
        if (!unit) {
            NSUnitConverter *converter = rows[i].factor != 0 ? [[NSUnitConverterLinear alloc] initWithCoefficient:rows[i].factor constant:rows[i].constant]
                                                             : [[NSUnitConverterReciprocal alloc] initWithReciprocal:rows[i].constant];
            unit = made[i] = [[class alloc] initWithSymbol:@(rows[i].symbol) converter:converter];
            unit->_tq_row = &rows[i];
            [converter release];
        }
        pthread_mutex_unlock(&lock);
        return unit;
    }
    return nil;
}
const TqUnitRow *TqRowOfUnit(NSUnit *unit) { return [unit isKindOfClass:[NSDimension class]] ? ((NSDimension *)unit)->_tq_row : NULL; }

@implementation NSDimension
- (instancetype)initWithSymbol:(NSString *)symbol { return [self initWithSymbol:symbol converter:nil]; }
- (instancetype)initWithSymbol:(NSString *)symbol converter:(NSUnitConverter *)converter {
    if ((self = [super initWithSymbol:symbol]))
        _converter = [converter retain];
    return self;
}
- (void)dealloc {
    [_converter release];
    [super dealloc];
}
- (NSUnitConverter *)converter { return _converter; }
+ (instancetype)baseUnit { TqRaise(TqInvalidArgument, "+baseUnit is for each kind of unit, and %s has none of its own", class_getName(self)); }
- (BOOL)isEqual:(id)other {
    return other == self || ([super isEqual:other] && (_converter == [other converter] || [_converter isEqual:[other converter]]));
}
- (NSUInteger)hash { return [super hash]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    const TqUnitRow *row = _tq_row;
    if (row)
        [coder encodeInteger:row->specifier forKey:@"NS.specifier"];
    [coder encodeObject:_converter forKey:@"NS.converter"];
}
+ (BOOL)supportsSecureCoding { return YES; }
- (instancetype)initWithCoder:(NSCoder *)coder {
    if (!(self = [super initWithCoder:coder]))
        return nil;
    _converter = [TqDecodeAny(coder, @[ [NSUnitConverterLinear class], [NSUnitConverterReciprocal class] ], @"NS.converter") retain];
    NSInteger specifier = [coder containsValueForKey:@"NS.specifier"] ? [coder decodeIntegerForKey:@"NS.specifier"] : TqNoSpecifier;
    const char *kind = class_getName([self class]);
    for (int i = 0; i < Rows && !strncmp(kind, "NSUnit", 6); i++)
        if (!strcmp(rows[i].kind, kind + 6) && (specifier == TqNoSpecifier || rows[i].specifier == specifier) && !strcmp(rows[i].symbol, [_symbol UTF8String]) &&
            rows[i].factor != 0 && [_converter isEqual:[TqUnitNamed([self class], rows[i].selector) converter]]) {
            _tq_row = &rows[i];
            break;
        }
    return self;
}
@end

#define TQ_NAMED(NAME) + (id)NAME { return TqUnitNamed(self, #NAME); }

@implementation NSUnitAcceleration
+ (instancetype)baseUnit { return (id)TqUnitNamed(self, "metersPerSecondSquared"); }
TQ_NAMED(metersPerSecondSquared)
TQ_NAMED(gravity)
@end

@implementation NSUnitAngle
+ (instancetype)baseUnit { return (id)TqUnitNamed(self, "degrees"); }
TQ_NAMED(degrees)
TQ_NAMED(arcMinutes)
TQ_NAMED(arcSeconds)
TQ_NAMED(radians)
TQ_NAMED(gradians)
TQ_NAMED(revolutions)
@end

@implementation NSUnitArea
+ (instancetype)baseUnit { return (id)TqUnitNamed(self, "squareMeters"); }
TQ_NAMED(squareMeters)
TQ_NAMED(squareMegameters)
TQ_NAMED(squareKilometers)
TQ_NAMED(squareCentimeters)
TQ_NAMED(squareMillimeters)
TQ_NAMED(squareMicrometers)
TQ_NAMED(squareNanometers)
TQ_NAMED(squareInches)
TQ_NAMED(squareFeet)
TQ_NAMED(squareYards)
TQ_NAMED(squareMiles)
TQ_NAMED(acres)
TQ_NAMED(ares)
TQ_NAMED(hectares)
@end

@implementation NSUnitConcentrationMass
+ (instancetype)baseUnit { return (id)TqUnitNamed(self, "gramsPerLiter"); }
TQ_NAMED(gramsPerLiter)
TQ_NAMED(milligramsPerDeciliter)
+ (NSUnitConcentrationMass *)millimolesPerLiterWithGramsPerMole:(double)grams {
    NSUnitConverter *converter = [[[NSUnitConverterLinear alloc] initWithCoefficient:grams / 1000] autorelease];
    return [[[self alloc] initWithSymbol:@"mmol/L" converter:converter] autorelease];
}
@end

@implementation NSUnitDispersion
+ (instancetype)baseUnit { return (id)TqUnitNamed(self, "partsPerMillion"); }
TQ_NAMED(partsPerMillion)
@end

@implementation NSUnitDuration
+ (instancetype)baseUnit { return (id)TqUnitNamed(self, "seconds"); }
TQ_NAMED(seconds)
TQ_NAMED(hours)
TQ_NAMED(minutes)
TQ_NAMED(milliseconds)
TQ_NAMED(microseconds)
TQ_NAMED(nanoseconds)
TQ_NAMED(picoseconds)
@end

@implementation NSUnitElectricCharge
+ (instancetype)baseUnit { return (id)TqUnitNamed(self, "coulombs"); }
TQ_NAMED(coulombs)
TQ_NAMED(megaampereHours)
TQ_NAMED(kiloampereHours)
TQ_NAMED(ampereHours)
TQ_NAMED(milliampereHours)
TQ_NAMED(microampereHours)
@end

@implementation NSUnitElectricCurrent
+ (instancetype)baseUnit { return (id)TqUnitNamed(self, "amperes"); }
TQ_NAMED(amperes)
TQ_NAMED(megaamperes)
TQ_NAMED(kiloamperes)
TQ_NAMED(milliamperes)
TQ_NAMED(microamperes)
@end

@implementation NSUnitElectricPotentialDifference
+ (instancetype)baseUnit { return (id)TqUnitNamed(self, "volts"); }
TQ_NAMED(volts)
TQ_NAMED(megavolts)
TQ_NAMED(kilovolts)
TQ_NAMED(millivolts)
TQ_NAMED(microvolts)
@end

@implementation NSUnitElectricResistance
+ (instancetype)baseUnit { return (id)TqUnitNamed(self, "ohms"); }
TQ_NAMED(ohms)
TQ_NAMED(megaohms)
TQ_NAMED(kiloohms)
TQ_NAMED(milliohms)
TQ_NAMED(microohms)
@end

@implementation NSUnitEnergy
+ (instancetype)baseUnit { return (id)TqUnitNamed(self, "joules"); }
TQ_NAMED(joules)
TQ_NAMED(kilojoules)
TQ_NAMED(kilocalories)
TQ_NAMED(calories)
TQ_NAMED(kilowattHours)
@end

@implementation NSUnitFrequency
+ (instancetype)baseUnit { return (id)TqUnitNamed(self, "hertz"); }
TQ_NAMED(hertz)
TQ_NAMED(terahertz)
TQ_NAMED(gigahertz)
TQ_NAMED(megahertz)
TQ_NAMED(kilohertz)
TQ_NAMED(millihertz)
TQ_NAMED(microhertz)
TQ_NAMED(nanohertz)
TQ_NAMED(framesPerSecond)
@end

@implementation NSUnitFuelEfficiency
+ (instancetype)baseUnit { return (id)TqUnitNamed(self, "litersPer100Kilometers"); }
TQ_NAMED(litersPer100Kilometers)
TQ_NAMED(milesPerImperialGallon)
TQ_NAMED(milesPerGallon)
@end

@implementation NSUnitIlluminance
+ (instancetype)baseUnit { return (id)TqUnitNamed(self, "lux"); }
TQ_NAMED(lux)
@end

@implementation NSUnitInformationStorage
+ (instancetype)baseUnit { return (id)TqUnitNamed(self, "bytes"); }
TQ_NAMED(bytes)
TQ_NAMED(bits)
TQ_NAMED(nibbles)
TQ_NAMED(yottabytes)
TQ_NAMED(zettabytes)
TQ_NAMED(exabytes)
TQ_NAMED(petabytes)
TQ_NAMED(terabytes)
TQ_NAMED(gigabytes)
TQ_NAMED(megabytes)
TQ_NAMED(kilobytes)
TQ_NAMED(yottabits)
TQ_NAMED(zettabits)
TQ_NAMED(exabits)
TQ_NAMED(petabits)
TQ_NAMED(terabits)
TQ_NAMED(gigabits)
TQ_NAMED(megabits)
TQ_NAMED(kilobits)
TQ_NAMED(yobibytes)
TQ_NAMED(zebibytes)
TQ_NAMED(exbibytes)
TQ_NAMED(pebibytes)
TQ_NAMED(tebibytes)
TQ_NAMED(gibibytes)
TQ_NAMED(mebibytes)
TQ_NAMED(kibibytes)
TQ_NAMED(yobibits)
TQ_NAMED(zebibits)
TQ_NAMED(exbibits)
TQ_NAMED(pebibits)
TQ_NAMED(tebibits)
TQ_NAMED(gibibits)
TQ_NAMED(mebibits)
TQ_NAMED(kibibits)
@end

@implementation NSUnitLength
+ (instancetype)baseUnit { return (id)TqUnitNamed(self, "meters"); }
TQ_NAMED(meters)
TQ_NAMED(megameters)
TQ_NAMED(kilometers)
TQ_NAMED(hectometers)
TQ_NAMED(decameters)
TQ_NAMED(decimeters)
TQ_NAMED(centimeters)
TQ_NAMED(millimeters)
TQ_NAMED(micrometers)
TQ_NAMED(nanometers)
TQ_NAMED(picometers)
TQ_NAMED(inches)
TQ_NAMED(feet)
TQ_NAMED(yards)
TQ_NAMED(miles)
TQ_NAMED(scandinavianMiles)
TQ_NAMED(lightyears)
TQ_NAMED(nauticalMiles)
TQ_NAMED(fathoms)
TQ_NAMED(furlongs)
TQ_NAMED(astronomicalUnits)
TQ_NAMED(parsecs)
@end

@implementation NSUnitMass
+ (instancetype)baseUnit { return (id)TqUnitNamed(self, "kilograms"); }
TQ_NAMED(kilograms)
TQ_NAMED(grams)
TQ_NAMED(decigrams)
TQ_NAMED(centigrams)
TQ_NAMED(milligrams)
TQ_NAMED(micrograms)
TQ_NAMED(nanograms)
TQ_NAMED(picograms)
TQ_NAMED(ounces)
TQ_NAMED(poundsMass)
TQ_NAMED(stones)
TQ_NAMED(metricTons)
TQ_NAMED(shortTons)
TQ_NAMED(carats)
TQ_NAMED(ouncesTroy)
TQ_NAMED(slugs)
@end

@implementation NSUnitPower
+ (instancetype)baseUnit { return (id)TqUnitNamed(self, "watts"); }
TQ_NAMED(watts)
TQ_NAMED(terawatts)
TQ_NAMED(gigawatts)
TQ_NAMED(megawatts)
TQ_NAMED(kilowatts)
TQ_NAMED(milliwatts)
TQ_NAMED(microwatts)
TQ_NAMED(nanowatts)
TQ_NAMED(picowatts)
TQ_NAMED(femtowatts)
TQ_NAMED(horsepower)
@end

@implementation NSUnitPressure
+ (instancetype)baseUnit { return (id)TqUnitNamed(self, "newtonsPerMetersSquared"); }
TQ_NAMED(newtonsPerMetersSquared)
TQ_NAMED(gigapascals)
TQ_NAMED(megapascals)
TQ_NAMED(kilopascals)
TQ_NAMED(hectopascals)
TQ_NAMED(inchesOfMercury)
TQ_NAMED(bars)
TQ_NAMED(millibars)
TQ_NAMED(millimetersOfMercury)
TQ_NAMED(poundsForcePerSquareInch)
@end

@implementation NSUnitSpeed
+ (instancetype)baseUnit { return (id)TqUnitNamed(self, "metersPerSecond"); }
TQ_NAMED(metersPerSecond)
TQ_NAMED(kilometersPerHour)
TQ_NAMED(milesPerHour)
TQ_NAMED(knots)
@end

@implementation NSUnitTemperature
+ (instancetype)baseUnit { return (id)TqUnitNamed(self, "kelvin"); }
TQ_NAMED(kelvin)
TQ_NAMED(celsius)
TQ_NAMED(fahrenheit)
@end

@implementation NSUnitVolume
+ (instancetype)baseUnit { return (id)TqUnitNamed(self, "liters"); }
TQ_NAMED(liters)
TQ_NAMED(megaliters)
TQ_NAMED(kiloliters)
TQ_NAMED(deciliters)
TQ_NAMED(centiliters)
TQ_NAMED(milliliters)
TQ_NAMED(cubicKilometers)
TQ_NAMED(cubicMeters)
TQ_NAMED(cubicDecimeters)
TQ_NAMED(cubicCentimeters)
TQ_NAMED(cubicMillimeters)
TQ_NAMED(cubicInches)
TQ_NAMED(cubicFeet)
TQ_NAMED(cubicYards)
TQ_NAMED(cubicMiles)
TQ_NAMED(acreFeet)
TQ_NAMED(bushels)
TQ_NAMED(teaspoons)
TQ_NAMED(tablespoons)
TQ_NAMED(fluidOunces)
TQ_NAMED(cups)
TQ_NAMED(pints)
TQ_NAMED(quarts)
TQ_NAMED(gallons)
TQ_NAMED(imperialTeaspoons)
TQ_NAMED(imperialTablespoons)
TQ_NAMED(imperialFluidOunces)
TQ_NAMED(imperialPints)
TQ_NAMED(imperialQuarts)
TQ_NAMED(imperialGallons)
TQ_NAMED(metricCups)
@end

/* ---- Measurements */

@implementation NSMeasurement
- (instancetype)init {
    [self release];
    TqRaise((CFStringRef)NSGenericException, "a measurement is made with a number and a unit");
}
- (instancetype)initWithDoubleValue:(double)value unit:(NSUnit *)unit {
    if (![unit isKindOfClass:[NSUnit class]]) {
        [self release];
        TqRaise(TqInvalidArgument, "a measurement is made with a unit");
    }
    if ((self = [super init])) {
        _doubleValue = value;
        _unit = [unit copy];
    }
    return self;
}
- (void)dealloc {
    [_unit release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone {
    (void)zone;
    return [self retain];
}
- (NSUnit *)unit { return _unit; }
- (double)doubleValue { return _doubleValue; }
- (BOOL)isEqual:(id)other {
    return other == self || ([other isKindOfClass:[NSMeasurement class]] && [other doubleValue] == _doubleValue && [_unit isEqual:[other unit]]);
}
- (NSUInteger)hash { return [@(_doubleValue) hash] ^ [_unit hash]; }
- (NSString *)description {
    return [NSString stringWithFormat:@"<%s: %p> value: %f unit: %@", object_getClassName(self), (void *)self, _doubleValue, [_unit symbol]];
}

/* The kind of a unit: the class with its base. Nil for a unit that is no dimension. */
static Class kind_of(NSUnit *unit) {
    if (![unit isKindOfClass:[NSDimension class]])
        return Nil;
    return [unit class];
}
- (BOOL)canBeConvertedToUnit:(NSUnit *)unit {
    return [_unit isEqual:unit] || (kind_of(unit) && ([unit isKindOfClass:kind_of(_unit)] || [_unit isKindOfClass:kind_of(unit)]));
}
static double in_base(NSMeasurement *measurement) { return [[(NSDimension *)[measurement unit] converter] baseUnitValueFromValue:[measurement doubleValue]]; }

- (NSMeasurement *)measurementByConvertingToUnit:(NSUnit *)unit {
    if (![self canBeConvertedToUnit:unit])
        TqRaise(TqInvalidArgument, "a measurement in %s cannot be converted to %s", object_getClassName(_unit), unit ? object_getClassName(unit) : "nil");
    if ([_unit isEqual:unit])
        return [[self retain] autorelease];
    double value = [[(NSDimension *)unit converter] valueFromBaseUnitValue:in_base(self)];
    return [[[NSMeasurement alloc] initWithDoubleValue:value unit:unit] autorelease];
}
- (NSMeasurement *)tq_with:(NSMeasurement *)other sign:(int)sign {
    if ([_unit isEqual:[other unit]])
        return [[[NSMeasurement alloc] initWithDoubleValue:_doubleValue + sign * [other doubleValue] unit:_unit] autorelease];
    if (!other || ![self canBeConvertedToUnit:[other unit]])
        TqRaise(TqInvalidArgument, "measurements in %s and %s have no sum", object_getClassName(_unit), other ? object_getClassName([other unit]) : "nil");
    return [[[NSMeasurement alloc] initWithDoubleValue:in_base(self) + sign * in_base(other) unit:[[_unit class] baseUnit]] autorelease];
}
- (NSMeasurement *)measurementByAddingMeasurement:(NSMeasurement *)other { return [self tq_with:other sign:1]; }
- (NSMeasurement *)measurementBySubtractingMeasurement:(NSMeasurement *)other { return [self tq_with:other sign:-1]; }

+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    [coder encodeDouble:_doubleValue forKey:@"NS.value"];
    [coder encodeObject:_unit forKey:@"NS.unit"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSUnit *unit = TqDecode(coder, [NSUnit class], @"NS.unit");
    if (unit)
        return [self initWithDoubleValue:[coder decodeDoubleForKey:@"NS.value"] unit:unit];
    [self release];
    return TqDamaged(coder, @"a measurement has no unit");
}
@end
