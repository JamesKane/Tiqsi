/* SPDX-License-Identifier: BSD-2-Clause */
/* NSNumberFormatter: a record of what was set, and a format that is made from it (docs/lld/formatters.md §2, §3). The record's keys are the names
   of the properties, which archives have too. */
#import <Foundation/Foundation.h>

#include <math.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#include "TqArchive.h"
#include "TqFormatData.h"

#define FORMAT ((TqNumberFormat *)_tq_format)
#define LOCK ((pthread_mutex_t *)_tq_lock)

static _Atomic NSUInteger default_behavior = NSNumberFormatterBehavior10_4;

typedef enum { Own, Text, Setting, Pattern, Increment } Kind;
typedef struct {
    const char *name;
    Kind kind;
    int code;
    char type; /* s a string, n a number, a attributes, l a locale */
} Property;
/* What is Own is kept here and ICU knows nothing of it. */
static const Property known_settings[] = {
    {"numberStyle", Own, 0, 'n'}, {"locale", Own, 0, 'l'}, {"generatesDecimalNumbers", Own, 0, 'n'}, {"formatterBehavior", Own, 0, 'n'},
    {"allowsFloats", Own, 0, 'n'}, {"zeroSymbol", Own, 0, 's'}, {"nilSymbol", Own, 0, 's'}, {"positiveInfinitySymbol", Own, 0, 's'},
    {"negativeInfinitySymbol", Own, 0, 's'}, {"minimum", Own, 0, 'n'}, {"maximum", Own, 0, 'n'}, {"partialStringValidationEnabled", Own, 0, 'n'},
    {"formattingContext", Own, 0, 'n'}, {"localizesFormat", Own, 0, 'n'}, {"multiplier", Own, 0, 'n'},
    {"textAttributesForNegativeValues", Own, 0, 'a'}, {"textAttributesForPositiveValues", Own, 0, 'a'}, {"textAttributesForZero", Own, 0, 'a'},
    {"textAttributesForNil", Own, 0, 'a'}, {"textAttributesForNotANumber", Own, 0, 'a'}, {"textAttributesForPositiveInfinity", Own, 0, 'a'},
    {"textAttributesForNegativeInfinity", Own, 0, 'a'},
    {"negativeFormat", Pattern, 1, 's'}, {"positiveFormat", Pattern, 0, 's'}, {"roundingIncrement", Increment, 0, 'n'},
    {"decimalSeparator", Text, TqNumberPoint, 's'}, {"currencyDecimalSeparator", Text, TqNumberCurrencyPoint, 's'},
    {"groupingSeparator", Text, TqNumberGroup, 's'}, {"currencyGroupingSeparator", Text, TqNumberCurrencyGroup, 's'},
    {"notANumberSymbol", Text, TqNumberNaN, 's'}, {"positivePrefix", Text, TqNumberPositivePrefix, 's'},
    {"positiveSuffix", Text, TqNumberPositiveSuffix, 's'}, {"negativePrefix", Text, TqNumberNegativePrefix, 's'},
    {"negativeSuffix", Text, TqNumberNegativeSuffix, 's'}, {"currencyCode", Text, TqNumberCurrencyCode, 's'},
    {"currencySymbol", Text, TqNumberCurrencySymbol, 's'}, {"internationalCurrencySymbol", Text, TqNumberInternationalSymbol, 's'},
    {"percentSymbol", Text, TqNumberPercent, 's'}, {"perMillSymbol", Text, TqNumberPerMill, 's'}, {"minusSign", Text, TqNumberMinus, 's'},
    {"plusSign", Text, TqNumberPlus, 's'}, {"exponentSymbol", Text, TqNumberExponent, 's'}, {"paddingCharacter", Text, TqNumberPad, 's'},
    {"alwaysShowsDecimalSeparator", Setting, TqNumberPointAlways, 'n'}, {"usesGroupingSeparator", Setting, TqNumberGroups, 'n'},
    {"groupingSize", Setting, TqNumberGroupSize, 'n'}, {"secondaryGroupingSize", Setting, TqNumberOtherGroupSize, 'n'},
    {"formatWidth", Setting, TqNumberWidth, 'n'}, {"paddingPosition", Setting, TqNumberPadPlace, 'n'}, {"roundingMode", Setting, TqNumberRounding, 'n'},
    {"minimumIntegerDigits", Setting, TqNumberLeastWhole, 'n'}, {"maximumIntegerDigits", Setting, TqNumberMostWhole, 'n'},
    {"minimumFractionDigits", Setting, TqNumberLeastFraction, 'n'}, {"maximumFractionDigits", Setting, TqNumberMostFraction, 'n'},
    {"lenient", Setting, TqNumberLenient, 'n'}, {"usesSignificantDigits", Setting, TqNumberSignificant, 'n'},
    {"minimumSignificantDigits", Setting, TqNumberLeastSignificant, 'n'}, {"maximumSignificantDigits", Setting, TqNumberMostSignificant, 'n'},
};
static const Property *property_of(NSString *name) {
    const char *text = [name UTF8String];
    for (size_t i = 0; i < sizeof known_settings / sizeof *known_settings; i++)
        if (!strcmp(known_settings[i].name, text))
            return &known_settings[i];
    return NULL;
}

/* Where a pattern's part for negative numbers begins: behind the first semicolon that is not quoted. */
static NSUInteger second_part(NSString *pattern) {
    bool quoted = false;
    for (NSUInteger i = 0; i < [pattern length]; i++) {
        unichar unit = [pattern characterAtIndex:i];
        if (unit == '\'')
            quoted = !quoted;
        else if (unit == ';' && !quoted)
            return i + 1;
    }
    return NSNotFound;
}
/* One of the two parts. */
static NSString *part_of(NSString *pattern, int which) {
    NSUInteger second = second_part(pattern);
    if (second == NSNotFound)
        return pattern; /* negative numbers have a sign, which no pattern says */
    return which ? [pattern substringFromIndex:second] : [pattern substringToIndex:second - 1];
}

static bool is_whole(NSNumber *number) {
    char type = *[number objCType];
    return type != 'f' && type != 'd';
}
static bool fits_multiplier(NSNumber *number) {
    double value = [number doubleValue];
    return value == trunc(value) && fabs(value) <= INT32_MAX && value != 0;
}

@implementation NSNumberFormatter

+ (NSNumberFormatterBehavior)defaultFormatterBehavior { return default_behavior; }
+ (void)setDefaultFormatterBehavior:(NSNumberFormatterBehavior)behavior { default_behavior = behavior; }

- (instancetype)init {
    if ((self = [super init])) {
        _tq_lock = malloc(sizeof(pthread_mutex_t));
        if (!_tq_lock)
            TqFail("no memory for a formatter");
        pthread_mutex_init(LOCK, NULL);
        _tq_set = [[NSMutableDictionary alloc] init];
        _tq_order = [[NSMutableArray alloc] init];
    }
    return self;
}
- (void)dealloc {
    TqNumberFormatClose(FORMAT);
    pthread_mutex_destroy(LOCK);
    free(_tq_lock);
    [_tq_set release];
    [_tq_order release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone {
    NSNumberFormatter *copy = [super copyWithZone:zone];
    pthread_mutex_lock(LOCK);
    [copy->_tq_set setDictionary:_tq_set];
    [copy->_tq_order setArray:_tq_order];
    pthread_mutex_unlock(LOCK);
    return copy;
}

/* ---- With the lock */

- (NSUInteger)tq_style { return [_tq_set[@"numberStyle"] unsignedIntegerValue]; }
/* Of rules, not of a pattern. */
- (BOOL)tq_hasRules {
    NSUInteger style = [self tq_style];
    return style == NSNumberFormatterSpellOutStyle || style == NSNumberFormatterOrdinalStyle || style == NSNumberFormatterCurrencyPluralStyle;
}
- (void)tq_apply:(NSString *)name value:(id)value {
    const Property *property = property_of(name);
    switch (property->kind) {
    case Own:
        break;
    case Text:
        TqNumberFormatSetText(FORMAT, (TqNumberText)property->code, (CFStringRef)value);
        break;
    case Setting:
        if (property->code == TqNumberLeastSignificant || property->code == TqNumberMostSignificant)
            TqNumberFormatSet(FORMAT, TqNumberSignificant, 1);
        if (property->code == TqNumberLeastSignificant && !_tq_set[@"maximumSignificantDigits"])
            TqNumberFormatSet(FORMAT, TqNumberMostSignificant, 999);
        TqNumberFormatSet(FORMAT, (TqNumberSetting)property->code, [value longValue]);
        if (property->code == TqNumberGroups && [value boolValue] && !TqNumberFormatGet(FORMAT, TqNumberGroupSize))
            TqNumberFormatSet(FORMAT, TqNumberGroupSize, 3);
        break;
    case Increment:
        TqNumberFormatSetIncrement(FORMAT, [value doubleValue]);
        break;
    case Pattern: {
        NSString *pattern = value;
        if (property->code) {
            NSString *now = [(NSString *)TqNumberFormatCopyPattern(FORMAT) autorelease];
            /* A pattern that is the same for both has its sign from the locale. */
            pattern = part_of(now ? now : @"#", 0);
            if (![pattern isEqual:value])
                pattern = [NSString stringWithFormat:@"%@;%@", pattern, value];
        }
        TqNumberFormatSetPattern(FORMAT, (CFStringRef)pattern);
        break;
    }
    }
}
- (void)tq_open {
    if (_tq_format)
        return;
    NSLocale *locale = _tq_set[@"locale"] ? _tq_set[@"locale"] : [NSLocale currentLocale];
    const char *name = [[locale localeIdentifier] UTF8String];
    _tq_format = TqNumberFormatOpen(name, (int)MIN([self tq_style], 99u));
    if (!_tq_format)
        _tq_format = TqNumberFormatOpen(name, 0);
    if (!_tq_format)
        TqFail("ICU has no format for numbers in the locale %s", name);
    if ([self tq_hasRules])
        return;
    /* The code first: it brings a symbol and digits, which others may replace. */
    if (_tq_set[@"currencyCode"])
        [self tq_apply:@"currencyCode" value:_tq_set[@"currencyCode"]];
    for (NSString *key in _tq_order)
        if (![key isEqual:@"currencyCode"])
            [self tq_apply:key value:_tq_set[key]];
    NSNumber *multiplier = _tq_set[@"multiplier"];
    if (multiplier)
        TqNumberFormatSet(FORMAT, TqNumberMultiplier, fits_multiplier(multiplier) ? [multiplier longValue] : 1);
}

/* ---- What may be set */

- (void)tq_set:(NSString *)name to:(id)value {
    value = [value copy];
    pthread_mutex_lock(LOCK);
    [_tq_order removeObject:name];
    if (value) {
        [_tq_order addObject:name];
        _tq_set[name] = value;
    } else {
        [_tq_set removeObjectForKey:name];
    }
    TqNumberFormatClose(FORMAT);
    _tq_format = NULL;
    pthread_mutex_unlock(LOCK);
    [value release];
}
- (id)tq_own:(NSString *)name {
    pthread_mutex_lock(LOCK);
    id value = [[_tq_set[name] retain] autorelease];
    pthread_mutex_unlock(LOCK);
    return value;
}
- (NSString *)tq_text:(NSString *)name {
    const Property *property = property_of(name);
    pthread_mutex_lock(LOCK);
    NSString *value = [[_tq_set[name] retain] autorelease];
    if (!value && ![self tq_hasRules]) {
        [self tq_open];
        if (property->kind == Pattern) {
            NSString *pattern = [(NSString *)TqNumberFormatCopyPattern(FORMAT) autorelease];
            value = pattern ? part_of(pattern, property->code) : nil;
        } else {
            value = [(NSString *)TqNumberFormatCopyText(FORMAT, (TqNumberText)property->code) autorelease];
        }
    }
    pthread_mutex_unlock(LOCK);
    return value;
}
- (NSUInteger)tq_setting:(NSString *)name {
    const Property *property = property_of(name);
    pthread_mutex_lock(LOCK);
    long value = [_tq_set[name] longValue];
    if (![self tq_hasRules]) {
        [self tq_open];
        value = TqNumberFormatGet(FORMAT, (TqNumberSetting)property->code);
        if ((property->code == TqNumberLeastSignificant || property->code == TqNumberMostSignificant) &&
            !TqNumberFormatGet(FORMAT, TqNumberSignificant))
            value = -1;
    }
    pthread_mutex_unlock(LOCK);
    return (NSUInteger)value;
}

#define TEXT(GET, SET)                                    \
    -(NSString *)GET { return [self tq_text:@ #GET]; }    \
    -(void)SET : (NSString *)value { [self tq_set:@ #GET to:value]; }
TEXT(negativeFormat, setNegativeFormat)
TEXT(positiveFormat, setPositiveFormat)
TEXT(decimalSeparator, setDecimalSeparator)
TEXT(currencyDecimalSeparator, setCurrencyDecimalSeparator)
TEXT(groupingSeparator, setGroupingSeparator)
TEXT(currencyGroupingSeparator, setCurrencyGroupingSeparator)
TEXT(notANumberSymbol, setNotANumberSymbol)
TEXT(positivePrefix, setPositivePrefix)
TEXT(positiveSuffix, setPositiveSuffix)
TEXT(negativePrefix, setNegativePrefix)
TEXT(negativeSuffix, setNegativeSuffix)
TEXT(currencySymbol, setCurrencySymbol)
TEXT(internationalCurrencySymbol, setInternationalCurrencySymbol)
TEXT(percentSymbol, setPercentSymbol)
TEXT(perMillSymbol, setPerMillSymbol)
TEXT(minusSign, setMinusSign)
TEXT(plusSign, setPlusSign)
TEXT(exponentSymbol, setExponentSymbol)
TEXT(paddingCharacter, setPaddingCharacter)

/* A format that is not of money has no code in ICU; the locale's is given. */
- (NSString *)currencyCode {
    NSString *code = [self tq_text:@"currencyCode"];
    pthread_mutex_lock(LOCK);
    bool rules = [self tq_hasRules];
    pthread_mutex_unlock(LOCK);
    return rules || [code length] ? code : [[self locale] objectForKey:NSLocaleCurrencyCode];
}
- (void)setCurrencyCode:(NSString *)code { [self tq_set:@"currencyCode" to:code]; }

#define OWN(TYPE, GET, SET)                             \
    -(TYPE)GET { return [self tq_own:@ #GET]; }         \
    -(void)SET : (TYPE)value { [self tq_set:@ #GET to:value]; }
OWN(NSString *, zeroSymbol, setZeroSymbol)
OWN(NSNumber *, minimum, setMinimum)
OWN(NSNumber *, maximum, setMaximum)
OWN(NSDictionary *, textAttributesForNegativeValues, setTextAttributesForNegativeValues)
OWN(NSDictionary *, textAttributesForPositiveValues, setTextAttributesForPositiveValues)
OWN(NSDictionary *, textAttributesForZero, setTextAttributesForZero)
OWN(NSDictionary *, textAttributesForNil, setTextAttributesForNil)
OWN(NSDictionary *, textAttributesForNotANumber, setTextAttributesForNotANumber)
OWN(NSDictionary *, textAttributesForPositiveInfinity, setTextAttributesForPositiveInfinity)
OWN(NSDictionary *, textAttributesForNegativeInfinity, setTextAttributesForNegativeInfinity)

#define USUAL(TYPE, GET, SET, VALUE)                    \
    -(TYPE)GET {                                        \
        TYPE value = [self tq_own:@ #GET];              \
        return value ? value : VALUE;                   \
    }                                                   \
    -(void)SET : (TYPE)value { [self tq_set:@ #GET to:value]; }
USUAL(NSLocale *, locale, setLocale, [NSLocale currentLocale])
USUAL(NSString *, nilSymbol, setNilSymbol, @"")
USUAL(NSString *, positiveInfinitySymbol, setPositiveInfinitySymbol, @"+\u221E")
USUAL(NSString *, negativeInfinitySymbol, setNegativeInfinitySymbol, @"-\u221E")

- (NSNumber *)multiplier {
    NSNumber *own = [self tq_own:@"multiplier"];
    if (own)
        return own;
    pthread_mutex_lock(LOCK);
    [self tq_open];
    long value = [self tq_hasRules] ? 0 : TqNumberFormatGet(FORMAT, TqNumberMultiplier);
    pthread_mutex_unlock(LOCK);
    return value && value != 1 ? @(value) : nil;
}
- (void)setMultiplier:(NSNumber *)multiplier { [self tq_set:@"multiplier" to:multiplier]; }

- (NSNumber *)roundingIncrement {
    NSNumber *own = [self tq_own:@"roundingIncrement"];
    if (own)
        return own;
    pthread_mutex_lock(LOCK);
    [self tq_open];
    double value = [self tq_hasRules] ? 0 : TqNumberFormatIncrement(FORMAT);
    pthread_mutex_unlock(LOCK);
    return @(value);
}
- (void)setRoundingIncrement:(NSNumber *)increment { [self tq_set:@"roundingIncrement" to:increment]; }

#define COUNT(TYPE, GET, SET, NAME)                                 \
    -(TYPE)GET { return (TYPE)[self tq_setting:@ #NAME]; }          \
    -(void)SET : (TYPE)value { [self tq_set:@ #NAME to:@((NSInteger)value)]; }
#define FLAG(GET, SET, NAME)                                        \
    -(BOOL)GET { return [self tq_setting:@ #NAME] != 0; }           \
    -(void)SET : (BOOL)value { [self tq_set:@ #NAME to:@(value)]; }
COUNT(NSUInteger, groupingSize, setGroupingSize, groupingSize)
COUNT(NSUInteger, secondaryGroupingSize, setSecondaryGroupingSize, secondaryGroupingSize)
COUNT(NSUInteger, formatWidth, setFormatWidth, formatWidth)
COUNT(NSNumberFormatterPadPosition, paddingPosition, setPaddingPosition, paddingPosition)
COUNT(NSNumberFormatterRoundingMode, roundingMode, setRoundingMode, roundingMode)
COUNT(NSUInteger, minimumIntegerDigits, setMinimumIntegerDigits, minimumIntegerDigits)
COUNT(NSUInteger, maximumIntegerDigits, setMaximumIntegerDigits, maximumIntegerDigits)
COUNT(NSUInteger, minimumFractionDigits, setMinimumFractionDigits, minimumFractionDigits)
COUNT(NSUInteger, maximumFractionDigits, setMaximumFractionDigits, maximumFractionDigits)
COUNT(NSUInteger, minimumSignificantDigits, setMinimumSignificantDigits, minimumSignificantDigits)
COUNT(NSUInteger, maximumSignificantDigits, setMaximumSignificantDigits, maximumSignificantDigits)
FLAG(alwaysShowsDecimalSeparator, setAlwaysShowsDecimalSeparator, alwaysShowsDecimalSeparator)
FLAG(usesGroupingSeparator, setUsesGroupingSeparator, usesGroupingSeparator)
FLAG(isLenient, setLenient, lenient)
FLAG(usesSignificantDigits, setUsesSignificantDigits, usesSignificantDigits)

#define KEPT(TYPE, GET, SET, NAME, VALUE)                           \
    -(TYPE)GET {                                                    \
        NSNumber *value = [self tq_own:@ #NAME];                    \
        return value ? (TYPE)[value integerValue] : VALUE;          \
    }                                                               \
    -(void)SET : (TYPE)value { [self tq_set:@ #NAME to:@((NSInteger)value)]; }
KEPT(NSNumberFormatterStyle, numberStyle, setNumberStyle, numberStyle, NSNumberFormatterNoStyle)
KEPT(NSNumberFormatterBehavior, formatterBehavior, setFormatterBehavior, formatterBehavior, NSNumberFormatterBehaviorDefault)
KEPT(NSFormattingContext, formattingContext, setFormattingContext, formattingContext, NSFormattingContextUnknown)
KEPT(BOOL, generatesDecimalNumbers, setGeneratesDecimalNumbers, generatesDecimalNumbers, NO)
KEPT(BOOL, allowsFloats, setAllowsFloats, allowsFloats, YES)
KEPT(BOOL, isPartialStringValidationEnabled, setPartialStringValidationEnabled, partialStringValidationEnabled, NO)
KEPT(BOOL, localizesFormat, setLocalizesFormat, localizesFormat, YES)

- (BOOL)hasThousandSeparators { return [self usesGroupingSeparator]; }
- (void)setHasThousandSeparators:(BOOL)value { [self setUsesGroupingSeparator:value]; }
- (NSString *)thousandSeparator { return [self groupingSeparator]; }
- (void)setThousandSeparator:(NSString *)separator { [self setGroupingSeparator:separator]; }

- (NSString *)format {
    NSString *zero = [self zeroSymbol];
    return [NSString stringWithFormat:@"%@;%@;%@", [self positiveFormat], zero ? zero : [self stringFromNumber:@0], [self negativeFormat]];
}
- (void)setFormat:(NSString *)format {
    NSUInteger second = second_part(format);
    if (second == NSNotFound) {
        [self setPositiveFormat:format];
        [self setNegativeFormat:[@"-" stringByAppendingString:format ? format : @""]];
        return;
    }
    NSString *rest = [format substringFromIndex:second];
    NSUInteger third = second_part(rest);
    [self setPositiveFormat:[format substringToIndex:second - 1]];
    [self setNegativeFormat:third == NSNotFound ? rest : [rest substringFromIndex:third]];
    if (third != NSNotFound)
        [self setZeroSymbol:[rest substringToIndex:third - 1]];
}

/* ---- Numbers to texts */

- (NSString *)stringFromNumber:(NSNumber *)number {
    if (!number)
        return nil;
    double real = [number doubleValue];
    if (isnan(real))
        return [self notANumberSymbol] ? [self notANumberSymbol] : @"NaN";
    if (isinf(real))
        return real > 0 ? [self positiveInfinitySymbol] : [self negativeInfinitySymbol];
    pthread_mutex_lock(LOCK);
    NSString *zero = _tq_set[@"zeroSymbol"];
    CFStringRef result;
    if (real == 0 && zero) {
        result = CFRetain((CFStringRef)zero);
    } else {
        [self tq_open];
        NSNumber *multiplier = _tq_set[@"multiplier"];
        if (multiplier && !fits_multiplier(multiplier))
            result = TqNumberFormatCopyReal(FORMAT, real * [multiplier doubleValue]);
        else if (!is_whole(number))
            result = TqNumberFormatCopyReal(FORMAT, real);
        else if (*[number objCType] == 'Q' && [number unsignedLongLongValue] > INT64_MAX)
            result = TqNumberFormatCopyDigits(FORMAT, [[number stringValue] UTF8String]);
        else
            result = TqNumberFormatCopyWhole(FORMAT, [number longLongValue]);
    }
    pthread_mutex_unlock(LOCK);
    return [(NSString *)result autorelease];
}
- (NSString *)stringForObjectValue:(id)object {
    if (!object)
        return [self nilSymbol];
    return [object isKindOfClass:[NSNumber class]] ? [self stringFromNumber:object] : nil;
}
+ (NSString *)localizedStringFromNumber:(NSNumber *)number numberStyle:(NSNumberFormatterStyle)style {
    NSNumberFormatter *formatter = [[self alloc] init];
    [formatter setNumberStyle:style];
    NSString *result = [formatter stringFromNumber:number];
    [formatter release];
    return result;
}
- (NSAttributedString *)attributedStringForObjectValue:(id)object withDefaultAttributes:(NSDictionary *)attributes {
    NSString *string = [self stringForObjectValue:object];
    if (!string)
        return nil;
    double value = object ? [object doubleValue] : 0;
    NSDictionary *own = !object ? [self textAttributesForNil] : isnan(value) ? [self textAttributesForNotANumber]
                      : isinf(value) ? (value > 0 ? [self textAttributesForPositiveInfinity] : [self textAttributesForNegativeInfinity])
                      : value == 0 && [self textAttributesForZero] ? [self textAttributesForZero]
                      : value < 0 ? [self textAttributesForNegativeValues] : [self textAttributesForPositiveValues];
    NSMutableDictionary *all = [NSMutableDictionary dictionaryWithDictionary:attributes ? attributes : @{}];
    if (own)
        [all addEntriesFromDictionary:own];
    return [[[NSAttributedString alloc] initWithString:string attributes:all] autorelease];
}

/* ---- Texts to numbers */

/* From *place on. nil if there is no number. */
- (NSNumber *)tq_read:(const unichar *)units length:(NSUInteger)length place:(NSUInteger *)place {
    pthread_mutex_lock(LOCK);
    [self tq_open];
    NSNumber *multiplier = _tq_set[@"multiplier"];
    bool plain = [self tq_hasRules] || TqNumberFormatGet(FORMAT, TqNumberMultiplier) == 1;
    CFIndex at = (CFIndex)*place, whole_at = at;
    double real;
    int64_t whole;
    NSNumber *result = nil;
    if (TqNumberFormatReadReal(FORMAT, units, (CFIndex)length, &at, &real) && at > (CFIndex)*place && isfinite(real)) {
        if (multiplier && !fits_multiplier(multiplier) && [multiplier doubleValue] != 0)
            real /= [multiplier doubleValue], plain = false;
        /* What was divided is whole again if it can be, but for zero. */
        if (!plain && real && real == trunc(real) && fabs(real) < 0x1p53)
            result = [NSNumber numberWithLongLong:(long long)real];
        else if (plain && real == trunc(real) && fabs(real) <= 0x1p63 && ([self tq_hasRules] || (TqNumberFormatReadWhole(FORMAT, units, (CFIndex)length, &whole_at, &whole) && whole_at == at)))
            result = [NSNumber numberWithLongLong:[self tq_hasRules] ? (long long)real : whole];
        else
            result = @(real);
        *place = (NSUInteger)at;
    }
    pthread_mutex_unlock(LOCK);
    return result;
}
static bool is_space(unichar unit) { return unit == ' ' || (unit >= 9 && unit <= 13) || unit == 0xA0 || unit == 0x202F; }

- (BOOL)getObjectValue:(id *)object forString:(NSString *)string range:(NSRange *)range error:(NSError **)error {
    NSRange within = range ? *range : NSMakeRange(0, [string length]);
    NSUInteger length = [string length], place = 0;
    NSNumber *number = nil;
    if (within.location <= length) {
        within.length = MIN(within.length, length - within.location);
        unichar *units = malloc((within.length + 1) * sizeof *units);
        if (!units)
            TqFail("no memory for a text of %lu units", (unsigned long)within.length);
        [string getCharacters:units range:within];
        number = [self tq_read:units length:within.length place:&place];
        for (NSUInteger skip = 0; !number && skip < within.length && is_space(units[skip]);) {
            place = ++skip;
            number = [self tq_read:units length:within.length place:&place];
        }
        free(units);
    }
    double value = [number doubleValue];
    NSNumber *least = [self minimum], *most = [self maximum];
    if (!number || (least && value < [least doubleValue]) || (most && value > [most doubleValue]) || (![self allowsFloats] && value != trunc(value))) {
        if (error)
            *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFormattingError userInfo:string ? @{@"NSInvalidValue" : string} : @{}];
        return NO;
    }
    if (range)
        *range = NSMakeRange(within.location, place);
    if (object)
        *object = number;
    return YES;
}
/* The whole text; YES with nil if that is what it says. */
- (BOOL)tq_get:(NSNumber **)number from:(NSString *)string {
    *number = nil;
    if (![string length] || [string isEqual:[self nilSymbol]])
        return string != nil;
    if ([string isEqual:[self zeroSymbol]]) {
        if ([[self minimum] doubleValue] > 0 || ([self maximum] && [[self maximum] doubleValue] < 0))
            return NO;
        *number = @0;
    }
    if ([string isEqual:[self positiveInfinitySymbol]])
        *number = @(INFINITY);
    else if ([string isEqual:[self negativeInfinitySymbol]])
        *number = @(-INFINITY);
    if (*number)
        return YES;
    if ([string isEqual:[self notANumberSymbol]])
        return NO;
    NSRange range = NSMakeRange(0, [string length]);
    if (![self getObjectValue:number forString:string range:&range error:NULL])
        return NO;
    for (NSUInteger i = range.length; i < [string length]; i++)
        if (!is_space([string characterAtIndex:i])) {
            *number = nil;
            return NO;
        }
    return YES;
}
- (NSNumber *)numberFromString:(NSString *)string {
    NSNumber *number;
    [self tq_get:&number from:string];
    return number;
}
- (BOOL)getObjectValue:(id *)object forString:(NSString *)string errorDescription:(NSString **)error {
    NSNumber *number;
    if (![self tq_get:&number from:string]) {
        if (error)
            *error = [NSString stringWithFormat:@"\u201C%@\u201D is no number in the form that is expected.", string];
        return NO;
    }
    if (object)
        *object = number;
    return YES;
}
- (BOOL)isPartialStringValid:(NSString *)partial newEditingString:(NSString **)replacement errorDescription:(NSString **)error {
    if (replacement)
        *replacement = nil;
    if (error)
        *error = nil;
    id object;
    return ![self isPartialStringValidationEnabled] || [self getObjectValue:&object forString:partial errorDescription:error];
}

/* ---- Archives. The older keys are for readers that know no others. */

- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    pthread_mutex_lock(LOCK);
    NSMutableDictionary *attributes = [NSMutableDictionary dictionaryWithDictionary:_tq_set];
    pthread_mutex_unlock(LOCK);
    if (![attributes[@"formatterBehavior"] integerValue])
        attributes[@"formatterBehavior"] = @(default_behavior);
    attributes[@"allowsFloats"] = @([self allowsFloats]);
    attributes[@"nilSymbol"] = [self nilSymbol];
    attributes[@"positiveInfinitySymbol"] = [self positiveInfinitySymbol];
    attributes[@"negativeInfinitySymbol"] = [self negativeInfinitySymbol];
    [coder encodeObject:attributes forKey:@"NS.attributes"];
    [coder encodeObject:[self positiveFormat] forKey:@"NS.positiveformat"];
    [coder encodeObject:[self negativeFormat] forKey:@"NS.negativeformat"];
    [coder encodeObject:[self decimalSeparator] forKey:@"NS.decimal"];
    [coder encodeObject:[self groupingSeparator] forKey:@"NS.thousand"];
    [coder encodeBool:[self allowsFloats] forKey:@"NS.allowsfloats"];
    [coder encodeBool:[self usesGroupingSeparator] forKey:@"NS.hasthousands"];
    [coder encodeBool:[self localizesFormat] forKey:@"NS.localized"];
}
static bool is_kind(id value, char type) {
    return [value isKindOfClass:type == 's' ? [NSString class] : type == 'n' ? [NSNumber class] : type == 'l' ? [NSLocale class] : [NSDictionary class]];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    if (!(self = [self init]))
        return nil;
    NSDictionary *attributes = TqDecodeAny(coder, @[ [NSDictionary class], [NSString class], [NSNumber class], [NSLocale class] ], @"NS.attributes");
    if (![attributes isKindOfClass:[NSDictionary class]])
        return self;
    /* The table's order is the one in which they take effect: formats, texts, then the digits. */
    for (size_t i = 0; i < sizeof known_settings / sizeof *known_settings; i++) {
        NSString *name = @(known_settings[i].name);
        id value = attributes[name];
        if (is_kind(value, known_settings[i].type))
            [self tq_set:name to:value];
    }
    return self;
}

@end
