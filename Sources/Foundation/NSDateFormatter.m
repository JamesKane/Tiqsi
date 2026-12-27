/* SPDX-License-Identifier: BSD-2-Clause */
/* NSDateFormatter over CFDateFormatter (docs/lld/formatters.md §4). */
#import <Foundation/Foundation.h>

#include "TqArchive.h"
#include "TqDateFormatter.h"

static _Atomic NSUInteger default_behavior = NSDateFormatterBehavior10_4;

/* What an archive has under NS.attributes besides the styles, the locale and the format. */
static NSDictionary *archived_keys(void) {
#define PAIR(NAME, KEY) @ #NAME : (id)kCFDateFormatter##KEY
    return @{
        PAIR(lenient, IsLenient), PAIR(timeZone, TimeZone), PAIR(calendar, Calendar), PAIR(AMSymbol, AMSymbol), PAIR(PMSymbol, PMSymbol),
        PAIR(twoDigitStartDate, TwoDigitStartDate), PAIR(defaultDate, DefaultDate), PAIR(gregorianStartDate, GregorianStartDate),
        PAIR(doesRelativeDateFormatting, DoesRelativeDateFormattingKey), PAIR(eraSymbols, EraSymbols), PAIR(longEraSymbols, LongEraSymbols),
        PAIR(monthSymbols, MonthSymbols), PAIR(shortMonthSymbols, ShortMonthSymbols), PAIR(veryShortMonthSymbols, VeryShortMonthSymbols),
        PAIR(standaloneMonthSymbols, StandaloneMonthSymbols), PAIR(shortStandaloneMonthSymbols, ShortStandaloneMonthSymbols),
        PAIR(veryShortStandaloneMonthSymbols, VeryShortStandaloneMonthSymbols), PAIR(weekdaySymbols, WeekdaySymbols),
        PAIR(shortWeekdaySymbols, ShortWeekdaySymbols), PAIR(veryShortWeekdaySymbols, VeryShortWeekdaySymbols),
        PAIR(standaloneWeekdaySymbols, StandaloneWeekdaySymbols), PAIR(shortStandaloneWeekdaySymbols, ShortStandaloneWeekdaySymbols),
        PAIR(veryShortStandaloneWeekdaySymbols, VeryShortStandaloneWeekdaySymbols), PAIR(quarterSymbols, QuarterSymbols),
        PAIR(shortQuarterSymbols, ShortQuarterSymbols), PAIR(standaloneQuarterSymbols, StandaloneQuarterSymbols),
        PAIR(shortStandaloneQuarterSymbols, ShortStandaloneQuarterSymbols)
    };
}

@implementation NSDateFormatter

+ (NSDateFormatterBehavior)defaultFormatterBehavior { return default_behavior; }
+ (void)setDefaultFormatterBehavior:(NSDateFormatterBehavior)behavior { default_behavior = behavior; }

- (instancetype)init {
    if ((self = [super init]))
        _tq_date = CFDateFormatterCreate(NULL, NULL, 0, 0);
    return self;
}
- (void)dealloc {
    if (_tq_date)
        CFRelease(_tq_date);
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone {
    NSDateFormatter *copy = [super copyWithZone:zone];
    CFRelease(copy->_tq_date);
    copy->_tq_date = TqDateFormatterCopy(_tq_date);
    copy->_tq_behavior = _tq_behavior;
    copy->_tq_context = _tq_context;
    copy->_tq_calendar_dates = _tq_calendar_dates;
    return copy;
}

/* ---- Archives */

- (void)encodeWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    NSMutableDictionary *attributes = [NSMutableDictionary dictionary];
    NSString *format = [self dateFormat];
    NSDateFormatter *plain = [[NSDateFormatter alloc] init];
    [plain setLocale:[self locale]];
    [plain setDateStyle:[self dateStyle]];
    [plain setTimeStyle:[self timeStyle]];
    [plain setTimeZone:[self timeZone]];
    attributes[@"formatterBehavior"] = @(_tq_behavior ? _tq_behavior : default_behavior);
    attributes[@"locale"] = [self locale];
    if ([self dateStyle])
        attributes[@"dateStyle"] = @([self dateStyle]);
    if ([self timeStyle])
        attributes[@"timeStyle"] = @([self timeStyle]);
    if (![format isEqual:[plain dateFormat]])
        attributes[@"dateFormat"] = format;
    NSDictionary *names = archived_keys();
    for (NSString *name in names) {
        id value = [(id)CFDateFormatterCopyProperty(_tq_date, (CFStringRef)names[name]) autorelease];
        id usual = [(id)CFDateFormatterCopyProperty(plain->_tq_date, (CFStringRef)names[name]) autorelease];
        if (value && ![value isEqual:usual])
            attributes[name] = value;
    }
    [plain release];
    [coder encodeObject:attributes forKey:@"NS.attributes"];
    [coder encodeObject:format forKey:@"NS.format"];
    [coder encodeBool:[self isLenient] forKey:@"NS.natural"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    TqNeedKeys(coder, self);
    if (!(self = [super initWithCoder:coder]))
        return nil;
    _tq_date = CFDateFormatterCreate(NULL, NULL, 0, 0);
    NSDictionary *attributes = TqDecodeAny(coder, @[ [NSDictionary class], [NSString class], [NSNumber class], [NSLocale class], [NSTimeZone class],
                                                     [NSCalendar class], [NSDate class], [NSArray class] ], @"NS.attributes");
    NSString *format = TqDecode(coder, [NSString class], @"NS.format");
    if (![attributes isKindOfClass:[NSDictionary class]]) {
        [self setDateFormat:format];
        return self;
    }
#define NUMBER(NAME) ([attributes[NAME] isKindOfClass:[NSNumber class]] ? [attributes[NAME] unsignedIntegerValue] : 0)
    _tq_behavior = NUMBER(@"formatterBehavior");
    if ([attributes[@"locale"] isKindOfClass:[NSLocale class]])
        [self setLocale:attributes[@"locale"]];
    TqDateFormatterSetStyles(_tq_date, (CFIndex)NUMBER(@"dateStyle"), (CFIndex)NUMBER(@"timeStyle"));
    NSDictionary *names = archived_keys();
    for (NSString *name in names) {
        id value = attributes[name];
        /* Of the kind that the property has, or it is left out. */
        Class kind = [name hasSuffix:@"Symbols"] ? [NSArray class] : [name hasSuffix:@"Symbol"] ? [NSString class] : [name hasSuffix:@"Date"] ? [NSDate class]
                   : [name isEqual:@"timeZone"] ? [NSTimeZone class] : [name isEqual:@"calendar"] ? [NSCalendar class] : [NSNumber class];
        if (![value isKindOfClass:kind])
            continue;
        if (kind == [NSArray class])
            for (id each in value)
                if (![each isKindOfClass:[NSString class]])
                    value = nil;
        CFDateFormatterSetProperty(_tq_date, (CFStringRef)names[name], kind == [NSNumber class] ? (id)([value boolValue] ? kCFBooleanTrue : kCFBooleanFalse) : value);
    }
    if ([attributes[@"dateFormat"] isKindOfClass:[NSString class]])
        [self setDateFormat:attributes[@"dateFormat"]];
    return self;
}

/* ---- Texts and dates */

- (NSString *)stringFromDate:(NSDate *)date {
    return date ? [(NSString *)CFDateFormatterCreateStringWithAbsoluteTime(NULL, _tq_date, [date timeIntervalSinceReferenceDate]) autorelease] : nil;
}
- (NSString *)stringForObjectValue:(id)object { return [object isKindOfClass:[NSDate class]] ? [self stringFromDate:object] : nil; }

- (BOOL)getObjectValue:(id *)object forString:(NSString *)string range:(NSRange *)range error:(NSError **)error {
    CFRange within = range ? CFRangeMake((CFIndex)range->location, (CFIndex)range->length) : CFRangeMake(0, (CFIndex)[string length]);
    CFAbsoluteTime time;
    if (!string || !CFDateFormatterGetAbsoluteTimeFromString(_tq_date, (CFStringRef)string, &within, &time)) {
        if (error)
            *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFormattingError userInfo:string ? @{@"NSInvalidValue" : string} : @{}];
        return NO;
    }
    if (range)
        *range = NSMakeRange((NSUInteger)within.location, (NSUInteger)within.length);
    if (object)
        *object = [NSDate dateWithTimeIntervalSinceReferenceDate:time];
    return YES;
}
- (NSDate *)dateFromString:(NSString *)string {
    NSRange range = NSMakeRange(0, [string length]);
    NSDate *date = nil;
    return [self getObjectValue:&date forString:string range:&range error:NULL] && range.length == [string length] ? date : nil;
}
- (BOOL)getObjectValue:(id *)object forString:(NSString *)string errorDescription:(NSString **)error {
    NSDate *date = [self dateFromString:string];
    if (date) {
        if (object)
            *object = date;
        return YES;
    }
    if (error)
        *error = [NSString stringWithFormat:@"\u201C%@\u201D is no date in the form that is expected.", string];
    return NO;
}
- (NSAttributedString *)attributedStringForObjectValue:(id)object withDefaultAttributes:(NSDictionary *)attributes {
    NSString *string = [self stringForObjectValue:object];
    return string ? [[[NSAttributedString alloc] initWithString:string attributes:attributes] autorelease] : nil;
}

+ (NSString *)localizedStringFromDate:(NSDate *)date dateStyle:(NSDateFormatterStyle)date_style timeStyle:(NSDateFormatterStyle)time_style {
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    TqDateFormatterSetStyles(formatter->_tq_date, (CFIndex)date_style, (CFIndex)time_style);
    NSString *string = [formatter stringFromDate:date];
    [formatter release];
    return string;
}
+ (NSString *)dateFormatFromTemplate:(NSString *)template options:(NSUInteger)options locale:(NSLocale *)locale {
    if (!template)
        return nil;
    return [(NSString *)CFDateFormatterCreateDateFormatFromTemplate(NULL, (CFStringRef)template, options, (CFLocaleRef)locale) autorelease];
}
- (void)setLocalizedDateFormatFromTemplate:(NSString *)template {
    [self setDateFormat:[NSDateFormatter dateFormatFromTemplate:template options:0 locale:[self locale]]];
}

/* ---- What may be set */

- (NSString *)dateFormat { return [(NSString *)TqDateFormatterCopyFormat(_tq_date) autorelease]; }
- (void)setDateFormat:(NSString *)format { CFDateFormatterSetFormat(_tq_date, (CFStringRef)format); }
- (NSDateFormatterStyle)dateStyle { return (NSDateFormatterStyle)CFDateFormatterGetDateStyle(_tq_date); }
- (void)setDateStyle:(NSDateFormatterStyle)style { TqDateFormatterSetStyles(_tq_date, (CFIndex)style, CFDateFormatterGetTimeStyle(_tq_date)); }
- (NSDateFormatterStyle)timeStyle { return (NSDateFormatterStyle)CFDateFormatterGetTimeStyle(_tq_date); }
- (void)setTimeStyle:(NSDateFormatterStyle)style { TqDateFormatterSetStyles(_tq_date, CFDateFormatterGetDateStyle(_tq_date), (CFIndex)style); }
- (NSLocale *)locale { return [[(NSLocale *)CFDateFormatterGetLocale(_tq_date) retain] autorelease]; }
- (void)setLocale:(NSLocale *)locale { TqDateFormatterSetLocale(_tq_date, (CFLocaleRef)locale); }
- (NSDateFormatterBehavior)formatterBehavior { return _tq_behavior; }
- (void)setFormatterBehavior:(NSDateFormatterBehavior)behavior { _tq_behavior = behavior; }
- (NSFormattingContext)formattingContext { return _tq_context; }
- (void)setFormattingContext:(NSFormattingContext)context { _tq_context = context; }
- (BOOL)generatesCalendarDates { return _tq_calendar_dates; }
- (void)setGeneratesCalendarDates:(BOOL)generates { _tq_calendar_dates = generates; }

#define OBJECT(CLASS, GET, SET, KEY)                                                                                 \
    -(CLASS)GET { return [(CLASS)CFDateFormatterCopyProperty(_tq_date, kCFDateFormatter##KEY) autorelease]; }        \
    -(void)SET : (CLASS)value { CFDateFormatterSetProperty(_tq_date, kCFDateFormatter##KEY, value); }
#define FLAG(GET, SET, KEY)                                                                                          \
    -(BOOL)GET { return [[(id)CFDateFormatterCopyProperty(_tq_date, kCFDateFormatter##KEY) autorelease] boolValue]; } \
    -(void)SET : (BOOL)value { CFDateFormatterSetProperty(_tq_date, kCFDateFormatter##KEY, value ? kCFBooleanTrue : kCFBooleanFalse); }

FLAG(isLenient, setLenient, IsLenient)
FLAG(doesRelativeDateFormatting, setDoesRelativeDateFormatting, DoesRelativeDateFormattingKey)
OBJECT(NSTimeZone *, timeZone, setTimeZone, TimeZone)
OBJECT(NSCalendar *, calendar, setCalendar, Calendar)
OBJECT(NSDate *, twoDigitStartDate, setTwoDigitStartDate, TwoDigitStartDate)
OBJECT(NSDate *, defaultDate, setDefaultDate, DefaultDate)
OBJECT(NSDate *, gregorianStartDate, setGregorianStartDate, GregorianStartDate)
OBJECT(NSString *, AMSymbol, setAMSymbol, AMSymbol)
OBJECT(NSString *, PMSymbol, setPMSymbol, PMSymbol)
OBJECT(NSArray *, eraSymbols, setEraSymbols, EraSymbols)
OBJECT(NSArray *, longEraSymbols, setLongEraSymbols, LongEraSymbols)
OBJECT(NSArray *, monthSymbols, setMonthSymbols, MonthSymbols)
OBJECT(NSArray *, shortMonthSymbols, setShortMonthSymbols, ShortMonthSymbols)
OBJECT(NSArray *, veryShortMonthSymbols, setVeryShortMonthSymbols, VeryShortMonthSymbols)
OBJECT(NSArray *, standaloneMonthSymbols, setStandaloneMonthSymbols, StandaloneMonthSymbols)
OBJECT(NSArray *, shortStandaloneMonthSymbols, setShortStandaloneMonthSymbols, ShortStandaloneMonthSymbols)
OBJECT(NSArray *, veryShortStandaloneMonthSymbols, setVeryShortStandaloneMonthSymbols, VeryShortStandaloneMonthSymbols)
OBJECT(NSArray *, weekdaySymbols, setWeekdaySymbols, WeekdaySymbols)
OBJECT(NSArray *, shortWeekdaySymbols, setShortWeekdaySymbols, ShortWeekdaySymbols)
OBJECT(NSArray *, veryShortWeekdaySymbols, setVeryShortWeekdaySymbols, VeryShortWeekdaySymbols)
OBJECT(NSArray *, standaloneWeekdaySymbols, setStandaloneWeekdaySymbols, StandaloneWeekdaySymbols)
OBJECT(NSArray *, shortStandaloneWeekdaySymbols, setShortStandaloneWeekdaySymbols, ShortStandaloneWeekdaySymbols)
OBJECT(NSArray *, veryShortStandaloneWeekdaySymbols, setVeryShortStandaloneWeekdaySymbols, VeryShortStandaloneWeekdaySymbols)
OBJECT(NSArray *, quarterSymbols, setQuarterSymbols, QuarterSymbols)
OBJECT(NSArray *, shortQuarterSymbols, setShortQuarterSymbols, ShortQuarterSymbols)
OBJECT(NSArray *, standaloneQuarterSymbols, setStandaloneQuarterSymbols, StandaloneQuarterSymbols)
OBJECT(NSArray *, shortStandaloneQuarterSymbols, setShortStandaloneQuarterSymbols, ShortStandaloneQuarterSymbols)

@end
